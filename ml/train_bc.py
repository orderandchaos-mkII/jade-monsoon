"""Stage 1: Behavior Cloning + Dual Asymmetric Value Pretraining for JadeMonsoonTeacher."""

from __future__ import annotations

import argparse
import glob
import math
import os
import time
from typing import Dict, List, Tuple

import numpy as np
import torch
import torch.nn.functional as F
from torch.utils.data import DataLoader, Dataset, Sampler

from model import JadeMonsoonStudent, JadeMonsoonTeacher, count_parameters, select_device
from protocol import ACTION_DIM, COORD_DIM, CRITIC_DIM, GLOBAL_DIM, GRID_C, GRID_H, GRID_W, PROTOCOL_VERSION, iter_bc_file


def split_sizes(total: int, validation_fraction: float = 0.08) -> Tuple[int, int]:
    """Keep both subsets nonempty even when the dataset fits in a single batch."""
    if total < 2:
        raise ValueError("Need at least two decisions to create training and validation sets")
    if not 0 < validation_fraction < 1:
        raise ValueError("Validation fraction must be between 0 and 1, exclusive")
    validation = max(1, int(total * validation_fraction))
    return total - validation, validation


class LengthBucketBatchSampler(Sampler[List[int]]):
    """Group by action count to reduce padding. Keep the longest bucket even if partial."""

    def __init__(self, lengths: List[int], batch_size: int, seed: int = 42):
        if batch_size < 1:
            raise ValueError("Batch size must be positive")
        self.lengths = np.asarray(lengths, dtype=np.int32)
        self.batch_size = batch_size
        self.seed = seed
        self.epoch = 0

    def __iter__(self):
        rng = np.random.default_rng(self.seed + self.epoch)
        self.epoch += 1
        # Add small noise so bucket composition varies across epochs while staying tight in length
        noisy_len = self.lengths.astype(np.float32) + rng.uniform(-3.0, 3.0, size=len(self.lengths))
        order = np.argsort(noisy_len, kind="mergesort")
        batches = [order[i : i + self.batch_size].tolist() for i in range(0, len(order), self.batch_size)]
        rng.shuffle(batches)
        yield from batches

    def __len__(self) -> int:
        return (len(self.lengths) + self.batch_size - 1) // self.batch_size


class BCDataset(Dataset):
    """RAM-compact Behavior Cloning dataset storing grids in float16."""

    def __init__(self, records: list):
        n = len(records)
        self.n = n
        self.grids = np.empty((n, GRID_C, GRID_H, GRID_W), dtype=np.float16)
        self.globals = np.empty((n, GLOBAL_DIM), dtype=np.float32)
        self.critics = np.empty((n, CRITIC_DIM), dtype=np.float32)
        self.chosen = np.empty((n,), dtype=np.int64)
        self.outcomes = np.empty((n,), dtype=np.float32)
        self.action_feats: List[np.ndarray] = []
        self.action_coords: List[np.ndarray] = []

        for i, rec in enumerate(records):
            self.grids[i] = rec.grid.astype(np.float16)
            self.globals[i] = rec.global_vec
            self.critics[i] = rec.critic_vec
            self.chosen[i] = rec.chosen_idx
            self.outcomes[i] = rec.outcome
            self.action_feats.append(rec.action_feats.astype(np.float16))
            self.action_coords.append(rec.action_coords.astype(np.int16))

    def __len__(self) -> int:
        return self.n

    def __getitem__(self, idx: int):
        return (
            self.grids[idx],
            self.globals[idx],
            self.critics[idx],
            self.action_feats[idx],
            self.action_coords[idx],
            int(self.chosen[idx]),
            float(self.outcomes[idx]),
        )


def collate_bc(batch: list) -> Dict[str, torch.Tensor]:
    bsz = len(batch)
    max_a = max(item[3].shape[0] for item in batch)

    grids = torch.from_numpy(np.stack([item[0] for item in batch])).float()
    globals_t = torch.from_numpy(np.stack([item[1] for item in batch]))
    critics_t = torch.from_numpy(np.stack([item[2] for item in batch]))
    chosen = torch.tensor([item[5] for item in batch], dtype=torch.long)
    outcomes = torch.tensor([item[6] for item in batch], dtype=torch.float32)

    afeats = np.zeros((bsz, max_a, ACTION_DIM), dtype=np.float32)
    acoords = np.full((bsz, max_a, COORD_DIM), -1, dtype=np.int64)
    amask = np.zeros((bsz, max_a), dtype=np.bool_)

    for i, item in enumerate(batch):
        na = item[3].shape[0]
        afeats[i, :na] = item[3].astype(np.float32)
        acoords[i, :na] = item[4].astype(np.int64)
        amask[i, :na] = True

    return {
        "grid": grids,
        "global_vec": globals_t,
        "critic_vec": critics_t,
        "action_feats": torch.from_numpy(afeats),
        "action_coords": torch.from_numpy(acoords),
        "action_mask": torch.from_numpy(amask),
        "chosen": chosen,
        "outcome": outcomes,
    }


def masked_cross_entropy(logits: torch.Tensor, target: torch.Tensor, mask: torch.Tensor, label_smoothing: float = 0.0) -> torch.Tensor:
    """Cross-entropy with optional label smoothing strictly over valid (unmasked) actions."""
    logp = F.log_softmax(logits, dim=-1)
    nll = -logp.gather(dim=-1, index=target.unsqueeze(-1)).squeeze(-1)
    if label_smoothing <= 0.0:
        return nll.mean()
    mask_f = mask.float()
    valid_cnt = mask_f.sum(dim=-1).clamp(min=1.0)
    safe_logp = torch.where(mask, logp, torch.zeros_like(logp))
    smooth = -safe_logp.sum(dim=-1) / valid_cnt
    return ((1.0 - label_smoothing) * nll + label_smoothing * smooth).mean()


def evaluate_bc(model: JadeMonsoonTeacher | JadeMonsoonStudent, loader: DataLoader, device: torch.device) -> Tuple[float, float, float, float]:
    model.eval()
    total = 0
    correct1 = 0
    correct3 = 0
    ce_sum = 0.0
    val_mse_sum = 0.0
    with torch.no_grad():
        for batch in loader:
            grid = batch["grid"].to(device, non_blocking=True)
            gvec = batch["global_vec"].to(device, non_blocking=True)
            cvec = batch["critic_vec"].to(device, non_blocking=True)
            af = batch["action_feats"].to(device, non_blocking=True)
            ac = batch["action_coords"].to(device, non_blocking=True)
            am = batch["action_mask"].to(device, non_blocking=True)
            chosen = batch["chosen"].to(device, non_blocking=True)
            outcome = batch["outcome"].to(device, non_blocking=True)

            out = model(grid, gvec, af, ac, am, critic_vec=cvec)
            logits = out["logits"].float()
            logp = F.log_softmax(logits, dim=-1)
            ce = -logp.gather(dim=-1, index=chosen.unsqueeze(-1)).squeeze(-1).sum()
            v_mse = F.mse_loss(out["v_obs"].float(), outcome, reduction="sum")

            bsz = chosen.shape[0]
            total += bsz
            ce_sum += float(ce.item())
            val_mse_sum += float(v_mse.item())
            pred1 = logits.argmax(dim=-1)
            correct1 += int((pred1 == chosen).sum().item())
            k = min(3, logits.shape[1])
            top3 = logits.topk(k, dim=-1).indices
            correct3 += int((top3 == chosen.unsqueeze(-1)).any(dim=-1).sum().item())

    return (
        ce_sum / max(1, total),
        100.0 * correct1 / max(1, total),
        100.0 * correct3 / max(1, total),
        val_mse_sum / max(1, total),
    )


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--data-glob", type=str, required=True, help="Glob pattern for .jmbin files")
    p.add_argument("--out", type=str, default="checkpoints/bc_best.pt")
    p.add_argument("--epochs", type=int, default=14)
    p.add_argument("--batch-size", type=int, default=128)
    p.add_argument("--lr", type=float, default=6e-4)
    p.add_argument("--weight-decay", type=float, default=1e-4)
    p.add_argument("--val-frac", type=float, default=0.08)
    p.add_argument("--max-samples", type=int, default=0, help="0 = load all")
    p.add_argument("--board-channels", type=int, default=128)
    p.add_argument("--res-blocks", type=int, default=5)
    p.add_argument("--student", action="store_true", help="Train the compact policy directly for a lightweight PPO run")
    p.add_argument("--hidden-dim", type=int)
    p.add_argument("--seed", type=int, default=42)
    p.add_argument("--device", default="auto", help="auto, cpu, mps, or a CUDA device")
    args = p.parse_args()
    if args.hidden_dim is None:
        args.hidden_dim = 128 if args.student else 256
    if args.epochs < 1 or args.batch_size < 1 or args.max_samples < 0 or args.max_samples == 1:
        p.error("Use positive --epochs and --batch-size, and --max-samples of zero or at least two")
    if not 0 < args.val_frac < 1:
        p.error("--val-frac must be between 0 and 1, exclusive")
    if args.board_channels < 8 or args.board_channels % 8 or args.hidden_dim < 4 or args.hidden_dim % 4:
        p.error("--board-channels must be a positive multiple of 8 and --hidden-dim a positive multiple of 4")

    torch.manual_seed(args.seed)
    np.random.seed(args.seed)
    device = select_device(args.device)
    use_amp = device.type == "cuda"
    amp_dtype = torch.bfloat16 if (use_amp and torch.cuda.is_bf16_supported()) else torch.float16

    paths = sorted(glob.glob(args.data_glob))
    if not paths:
        raise FileNotFoundError(f"No .jmbin files matched {args.data_glob}")

    print(f"[BC] Loading {len(paths)} shard(s) on device={device} (amp={use_amp})...")
    t0 = time.time()
    records = []
    for path in paths:
        for rec in iter_bc_file(path):
            records.append(rec)
            if args.max_samples > 0 and len(records) >= args.max_samples:
                break
        if args.max_samples > 0 and len(records) >= args.max_samples:
            break

    print(f"[BC] Loaded {len(records):,} expert decisions in {time.time() - t0:.1f}s")
    n_train, n_val = split_sizes(len(records), args.val_frac)
    train_ds = BCDataset(records[:n_train])
    val_ds = BCDataset(records[n_train:])
    del records

    train_lengths = [a.shape[0] for a in train_ds.action_feats]
    val_lengths = [a.shape[0] for a in val_ds.action_feats]
    train_sampler = LengthBucketBatchSampler(train_lengths, batch_size=args.batch_size, seed=args.seed)
    val_sampler = LengthBucketBatchSampler(val_lengths, batch_size=args.batch_size * 2, seed=args.seed + 999)

    train_loader = DataLoader(
        train_ds,
        batch_sampler=train_sampler,
        num_workers=0,
        pin_memory=(device.type == "cuda"),
        collate_fn=collate_bc,
    )
    val_loader = DataLoader(
        val_ds,
        batch_sampler=val_sampler,
        num_workers=0,
        pin_memory=(device.type == "cuda"),
        collate_fn=collate_bc,
    )

    if args.student:
        model = JadeMonsoonStudent(hidden_dim=args.hidden_dim).to(device)
        architecture = {"hidden_dim": args.hidden_dim}
    else:
        cfg = {
            "board_channels": args.board_channels,
            "num_res_blocks": args.res_blocks,
            "hidden_dim": args.hidden_dim,
        }
        model = JadeMonsoonTeacher(**cfg).to(device)
        architecture = {"config": cfg}
    print(f"[BC] {type(model).__name__} params: {count_parameters(model):,} | train={n_train:,} val={n_val:,}")

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=args.weight_decay)
    total_steps = args.epochs * len(train_loader)
    warmup = min(total_steps, max(10, int(0.05 * total_steps)))

    def lr_lambda(step: int) -> float:
        if step < warmup:
            return float(step + 1) / float(warmup)
        prog = float(step - warmup) / max(1.0, float(total_steps - warmup))
        return 0.05 + 0.95 * 0.5 * (1.0 + math.cos(math.pi * prog))

    sched = torch.optim.lr_scheduler.LambdaLR(opt, lr_lambda)
    scaler = torch.amp.GradScaler("cuda", enabled=(use_amp and amp_dtype == torch.float16))

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    best_acc = -1.0

    for ep in range(1, args.epochs + 1):
        model.train()
        ep_t0 = time.time()
        ce_sum = 0.0
        val_sum = 0.0
        nb = 0
        for batch in train_loader:
            grid = batch["grid"].to(device, non_blocking=True)
            gvec = batch["global_vec"].to(device, non_blocking=True)
            cvec = batch["critic_vec"].to(device, non_blocking=True)
            af = batch["action_feats"].to(device, non_blocking=True)
            ac = batch["action_coords"].to(device, non_blocking=True)
            am = batch["action_mask"].to(device, non_blocking=True)
            chosen = batch["chosen"].to(device, non_blocking=True)
            outcome = batch["outcome"].to(device, non_blocking=True)

            opt.zero_grad(set_to_none=True)
            with torch.amp.autocast("cuda", enabled=use_amp, dtype=amp_dtype):
                out = model(grid, gvec, af, ac, am, critic_vec=cvec)
                ce = masked_cross_entropy(out["logits"].float(), chosen, am, label_smoothing=0.02)
                v_loss = F.mse_loss(out["v_obs"].float(), outcome)
                if "v_critic" in out:
                    v_loss = v_loss + F.mse_loss(out["v_critic"].float(), outcome)
                loss = ce + 0.5 * v_loss

            scaler.scale(loss).backward()
            scaler.unscale_(opt)
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            scaler.step(opt)
            scaler.update()
            sched.step()

            ce_sum += float(ce.item())
            val_sum += float(v_loss.item())
            nb += 1
            if ep == 1 and nb % 150 == 0:
                print(
                    f"    [ep1 step {nb}/{len(train_loader)}] ce={ce_sum/nb:.3f} v={val_sum/nb:.3f} ({time.time()-ep_t0:.1f}s)",
                    flush=True,
                )

        val_ce, acc1, acc3, val_vmse = evaluate_bc(model, val_loader, device)
        dt = time.time() - ep_t0
        print(
            f"  Epoch {ep:02d}/{args.epochs:02d} ({dt:4.1f}s) | "
            f"train_ce={ce_sum/nb:.3f} train_v={val_sum/nb:.3f} | "
            f"val_ce={val_ce:.3f} top1={acc1:5.1f}% top3={acc3:5.1f}% val_vmse={val_vmse:.3f}"
        )
        if acc1 > best_acc:
            best_acc = acc1
            torch.save(
                {
                    "model_state": model.state_dict(),
                    "protocol_version": PROTOCOL_VERSION,
                    **architecture,
                    "epoch": ep,
                    "val_acc1": acc1,
                    "val_acc3": acc3,
                    "val_ce": val_ce,
                    "val_vmse": val_vmse,
                },
                args.out,
            )

    print(f"[BC] Done! Best val top-1 accuracy: {best_acc:.1f}% -> saved to {args.out}")


if __name__ == "__main__":
    main()
