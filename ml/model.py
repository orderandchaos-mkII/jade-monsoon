"""Neural architectures for Jade Monsoon:
1) JadeMonsoonTeacher (~2.67M params): Hex-Grid Squeeze-Excitation ResNet + Spatial-Gather
   Candidate-Action Set-Transformer + Dual Asymmetric Value Heads (desktop / Colab).
2) JadeMonsoonStudent: Compact MLP candidate-action scorer over global_vec +
   action_feats, exported to the GDScript inference runtime.
"""

from __future__ import annotations

from copy import deepcopy
from typing import Dict, Tuple
import warnings

import torch
import torch.nn as nn
import torch.nn.functional as F

from protocol import ACTION_DIM, CRITIC_DIM, GLOBAL_DIM, GRID_C, GRID_H, GRID_W


def select_device(requested: str = "auto") -> torch.device:
    """Prefer CUDA or Metal for training and evaluation, respecting explicit device choices."""
    if requested != "auto":
        return torch.device(requested)
    if torch.cuda.is_available():
        return torch.device("cuda")
    if torch.backends.mps.is_available():
        # Metal can be present but reject the PyTorch build's shader version.
        # Exercise the tensor copy required by load_state_dict and synchronize it.
        try:
            probe = torch.ones(2, device="mps")
            probe.clone().sum().item()
        except RuntimeError:
            warnings.warn("Metal tensor operations failed. Using CPU. Pass --device cpu to skip the probe.",
                          RuntimeWarning, stacklevel=2)
        else:
            return torch.device("mps")
    return torch.device("cpu")


class SEResBlock(nn.Module):
    """Residual 3x3 conv block with Squeeze-Excitation for global hex-map receptive field."""

    def __init__(self, channels: int, groups: int = 8):
        super().__init__()
        self.conv1 = nn.Conv2d(channels, channels, kernel_size=3, padding=1, bias=False)
        self.gn1 = nn.GroupNorm(groups, channels)
        self.conv2 = nn.Conv2d(channels, channels, kernel_size=3, padding=1, bias=False)
        self.gn2 = nn.GroupNorm(groups, channels)
        self.se = nn.Sequential(
            nn.Linear(channels, channels // 4),
            nn.SiLU(),
            nn.Linear(channels // 4, channels),
            nn.Sigmoid(),
        )

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        h = F.silu(self.gn1(self.conv1(x)))
        h = self.gn2(self.conv2(h))
        w = self.se(h.mean(dim=(-2, -1))).unsqueeze(-1).unsqueeze(-1)
        return F.silu(x + h * w)


def _order_head(width: int) -> nn.Sequential:
    return nn.Sequential(
        nn.Linear(ACTION_DIM + 2 * GRID_C, width),
        nn.ReLU(),
        nn.Linear(width, 1, bias=False),
    )


def _gather_hex(feat_map: torch.Tensor, gx: torch.Tensor, gy: torch.Tensor) -> torch.Tensor:
    """Gathers feat_map[b, :, gy[b, a], gx[b, a]] -> [B, A, C], zero outside the board."""
    B, C, H, W = feat_map.shape
    A = gx.shape[1]
    valid = (gx >= 0) & (gy >= 0) & (gx < W) & (gy < H)
    cx = gx.clamp(0, W - 1).long()
    cy = gy.clamp(0, H - 1).long()
    flat_idx = (cy * W + cx).unsqueeze(1).expand(B, C, A)  # [B, C, A]
    flat_map = feat_map.reshape(B, C, H * W)
    gathered = torch.gather(flat_map, dim=2, index=flat_idx).transpose(1, 2)  # [B, A, C]
    return gathered * valid.unsqueeze(-1).to(gathered.dtype)


class JadeMonsoonTeacher(nn.Module):
    """Desktop Teacher policy + asymmetric critic for Jade Monsoon."""

    def __init__(
        self,
        grid_c: int = GRID_C,
        global_dim: int = GLOBAL_DIM,
        critic_dim: int = CRITIC_DIM,
        action_dim: int = ACTION_DIM,
        board_channels: int = 128,
        num_res_blocks: int = 5,
        hidden_dim: int = 256,
        n_attn_heads: int = 4,
        order_channels: int = 0,
    ):
        super().__init__()
        self.board_channels = board_channels
        self.hidden_dim = hidden_dim

        # 1. Spatial Hex-Grid Encoder
        self.stem = nn.Sequential(
            nn.Conv2d(grid_c, board_channels, kernel_size=3, padding=1, bias=False),
            nn.GroupNorm(8, board_channels),
            nn.SiLU(),
        )
        self.res_blocks = nn.ModuleList([SEResBlock(board_channels) for _ in range(num_res_blocks)])

        # 2. Global + Map Fusion
        self.global_enc = nn.Sequential(
            nn.Linear(global_dim, hidden_dim),
            nn.LayerNorm(hidden_dim),
            nn.SiLU(),
            nn.Linear(hidden_dim, hidden_dim),
            nn.LayerNorm(hidden_dim),
            nn.SiLU(),
        )
        self.state_fuse = nn.Sequential(
            nn.Linear(board_channels * 2 + hidden_dim, hidden_dim),
            nn.LayerNorm(hidden_dim),
            nn.SiLU(),
        )

        # 3. Candidate-Action Spatial-Gather + Set-Transformer Head
        self.src_proj = nn.Linear(board_channels, 96)
        self.tgt_proj = nn.Linear(board_channels, 96)
        self.act_enc = nn.Sequential(
            nn.Linear(action_dim, 160),
            nn.LayerNorm(160),
            nn.SiLU(),
            nn.Linear(160, 160),
            nn.LayerNorm(160),
            nn.SiLU(),
        )
        # Combined per-action input: act_enc(160) + src_proj(96) + tgt_proj(96) + state_emb(256) = 608
        self.cand_fuse = nn.Sequential(
            nn.Linear(160 + 96 + 96 + hidden_dim, hidden_dim),
            nn.LayerNorm(hidden_dim),
            nn.SiLU(),
        )
        # 1-layer Transformer over candidate actions so candidates compete directly!
        self.cand_attn = nn.TransformerEncoderLayer(
            d_model=hidden_dim,
            nhead=n_attn_heads,
            dim_feedforward=hidden_dim * 2,
            dropout=0.0,
            activation="gelu",
            batch_first=True,
            norm_first=True,
        )
        self.logit_head = nn.Sequential(
            nn.Linear(hidden_dim, hidden_dim // 2),
            nn.SiLU(),
            nn.Linear(hidden_dim // 2, 1),
        )
        self.order_head = _order_head(order_channels) if order_channels else None

        # 4. Dual Value Heads:
        #    v_obs: observable state value (usable at desktop inference & distillation)
        #    v_critic: asymmetric privileged critic (training only, lower PPO variance)
        self.v_obs_head = nn.Sequential(
            nn.Linear(hidden_dim, hidden_dim // 2),
            nn.SiLU(),
            nn.Linear(hidden_dim // 2, 1),
        )
        self.critic_priv_enc = nn.Sequential(
            nn.Linear(critic_dim, 128),
            nn.LayerNorm(128),
            nn.SiLU(),
            nn.Linear(128, 128),
            nn.LayerNorm(128),
            nn.SiLU(),
        )
        self.v_critic_head = nn.Sequential(
            nn.Linear(hidden_dim + 128, hidden_dim // 2),
            nn.SiLU(),
            nn.Linear(hidden_dim // 2, 1),
        )

    def encode_state(self, grid: torch.Tensor, global_vec: torch.Tensor) -> Tuple[torch.Tensor, torch.Tensor]:
        """Returns (feat_map: [B, C, H, W], state_emb: [B, hidden_dim])."""
        x = self.stem(grid)
        for blk in self.res_blocks:
            x = blk(x)

        # Masked mean & max pooling over valid in-bounds hexes (channel 0)
        valid_mask = grid[:, 0:1, :, :].clamp(min=0.0, max=1.0)
        denom = valid_mask.sum(dim=(-2, -1)).clamp(min=1.0)
        mean_pool = (x * valid_mask).sum(dim=(-2, -1)) / denom
        neg_inf = torch.where(valid_mask > 0.5, x, torch.full_like(x, -1e4))
        max_pool = neg_inf.amax(dim=(-2, -1))

        g_emb = self.global_enc(global_vec)
        state_emb = self.state_fuse(torch.cat([mean_pool, max_pool, g_emb], dim=-1))
        return x, state_emb

    def forward(
        self,
        grid: torch.Tensor,
        global_vec: torch.Tensor,
        action_feats: torch.Tensor,
        action_coords: torch.Tensor,
        action_mask: torch.Tensor,
        critic_vec: torch.Tensor | None = None,
    ) -> Dict[str, torch.Tensor]:
        """
        Args:
            grid:          [B, 42, 11, 16]
            global_vec:    [B, 64]
            action_feats:  [B, A, 68]
            action_coords: [B, A, 4]  (src_gx, src_gy, tgt_gx, tgt_gy; -1 if N/A)
            action_mask:   [B, A]     (bool, True for valid actions)
            critic_vec:    [B, 40] or None
        Returns:
            dict with "logits" [B, A], "v_obs" [B], and optionally "v_critic" [B].
        """
        feat_map, state_emb = self.encode_state(grid, global_vec)
        B, A, _ = action_feats.shape

        src_feat = self.src_proj(_gather_hex(feat_map, action_coords[:, :, 0], action_coords[:, :, 1]))
        tgt_feat = self.tgt_proj(_gather_hex(feat_map, action_coords[:, :, 2], action_coords[:, :, 3]))
        act_emb = self.act_enc(action_feats)
        st_exp = state_emb.unsqueeze(1).expand(B, A, -1)

        cand = self.cand_fuse(torch.cat([act_emb, src_feat, tgt_feat, st_exp], dim=-1))
        # Transformer key_padding_mask uses True = IGNORE (padded positions)
        pad_mask = ~action_mask
        cand = self.cand_attn(cand, src_key_padding_mask=pad_mask)
        logits = self.logit_head(cand).squeeze(-1).float()
        if self.order_head is not None:
            # Match the student's raw, visible source/target inputs. The
            # teacher can refine these channels alongside its transformer.
            source = _gather_hex(grid, action_coords[:, :, 0], action_coords[:, :, 1])
            target = _gather_hex(grid, action_coords[:, :, 2], action_coords[:, :, 3])
            raw = torch.cat([action_feats, source, target], dim=-1)
            logits = logits + self.order_head(raw).squeeze(-1).float()
        logits = logits.masked_fill(pad_mask, -1e9)

        v_obs = torch.tanh(self.v_obs_head(state_emb).squeeze(-1).float())
        out: Dict[str, torch.Tensor] = {"logits": logits, "v_obs": v_obs}
        if critic_vec is not None:
            priv = self.critic_priv_enc(critic_vec)
            out["v_critic"] = torch.tanh(self.v_critic_head(torch.cat([state_emb, priv], dim=-1)).squeeze(-1).float())
        return out


def _hex_distances() -> torch.Tensor:
    """Odd-row coordinates in the canonical observation, including padding."""
    cell = torch.arange(GRID_H * GRID_W)
    row = cell // GRID_W
    q = cell % GRID_W - row // 2
    cube = torch.stack([q, row, -q - row], dim=1).float()
    return (cube[:, None] - cube[None, :]).abs().amax(dim=2)


def range_features(
    distances: torch.Tensor, grid: torch.Tensor, global_vec: torch.Tensor,
    actions: torch.Tensor, coords: torch.Tensor,
    response_weights: torch.Tensor | None = None,
) -> torch.Tensor:
    """Estimate firing positions from the player's visible army ranges.

    Keep the feature order in sync with DistilledNeuralAI.Ranges.
    A move gets the difference between its destination and starting position,
    a deployment just the destination. Only a staged shot has a definitive
    return-fire flag from the rules engine. Terrain can block a projected shot.
    """
    board = grid.flatten(2)
    home = board[:, 18].argmax(1)
    away = board[:, 19].argmax(1)
    enemy = board[:, 28] > .5
    # Indirect-only batteries in smoke have zero stationary reach.
    reach = (board[:, 32] * 3).round().clamp_min(0)
    # Include nearby attackers before they step into HQ range.
    threat = enemy & (distances[home] <= reach.clamp_min(3))
    d = distances.unsqueeze(0)
    # One table per map rather than one per legal move.
    nearest = torch.where(enemy[:, None], d, 100.).amin(2)
    nearest_threat = torch.where(threat[:, None], d, 100.).amin(2)
    exposed = ((d <= reach[:, None]) & enemy[:, None]).any(2)
    # Missing coordinates on e.g. draws or padded actions must never index
    # the last tile or cause a gather outside the distance table.
    def indices(x: torch.Tensor, y: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
        valid = (x >= 0) & (x < GRID_W) & (y >= 0) & (y < GRID_H)
        return torch.where(valid, x + y * GRID_W, 0), valid

    sx, sy, tx, ty = coords.long().unbind(-1)
    src, has_src = indices(sx, sy)
    dst, has_dst = indices(tx, ty)
    phase = (global_vec[:, 1:2] > .5) & has_dst
    moving = actions[..., 15] > .5
    entering = (actions[..., 11] + actions[..., 12] + actions[..., 17]) > .5
    armed = ((moving & has_src) | entering) & phase & (actions[..., 34] > 0)
    firing = ((actions[..., 16] + actions[..., 19]) > .5) & phase
    before = armed & moving
    radius = (actions[..., 37] * 3).round().clamp_min(1)

    def position(index: torch.Tensor, active: torch.Tensor, smoke: torch.Tensor) -> torch.Tensor:
        # Smoke at one end of a move does not affect the other end.
        effective = torch.where(smoke == 0, radius, smoke.clamp_min(0))
        shot = active & (nearest.gather(1, index) <= effective)
        return torch.stack([
            active & (distances[away[:, None], index] <= effective),
            shot & ~exposed.gather(1, index),
            active & (nearest_threat.gather(1, index) <= effective),
            shot,
            active & threat.any(1, keepdim=True) & (index == home[:, None]),
        ], dim=2).float()

    change = position(dst, armed, actions[..., 50]) - position(src, before, actions[..., 51])
    start = distances[away[:, None], src]
    # Only push on the HQ from far away with siege or high-attack armies.
    press = before & ((start <= radius + 3) | (actions[..., 44] > 0) | (actions[..., 34] >= .65))
    advance = (start - distances[away[:, None], dst]).clamp(-3, 3) * press
    defend = firing & threat.gather(1, dst)
    standoff = firing & (actions[..., 67] > .5)
    ranges = torch.cat([change[..., :1], advance[..., None], change[..., 1:],
                        defend[..., None], standoff[..., None]], dim=2)
    if response_weights is None:
        return ranges

    # Two learned forecasts estimate incoming attacks on the HQ and field
    # units. Keep the logistic predictors on the same public grid as Solo.
    ally = board[:, 27] > .5
    power = board[:, 29]
    gap = d - reach[:, None]
    incoming = (gap <= 0) & enemy[:, None]
    damage = (incoming * power[:, None]).sum(2)
    support = ((gap <= 0) * (power * ally)[:, None]).sum(2)
    nearby = ((d <= 2) & ally[:, None]).sum(2) - ally.long()
    unheld = (board[:, 13] > .5) & (board[:, 14] < .5)
    contest = torch.where(unheld[:, None], d, 100.).amin(2)
    pressure = torch.where((enemy & (board[:, 15] > .5))[:, None], d, 100.).amin(2)
    # These predictors depend on the target hex alone. For each order,
    # remove the moving unit from the count of nearby supporting armies.
    fixed = torch.stack([
        torch.ones_like(power), incoming.sum(2),
        *((enemy[:, None] & (gap <= k)).sum(2) for k in (1, 2, 3)),
        damage, (incoming & (reach[:, None] >= 2)).sum(2),
    ], dim=2).clamp_max(2)
    fixed_logits = F.linear(fixed, response_weights[:, :7])

    def forecast(i: int, index: torch.Tensor, radius: torch.Tensor, attack: torch.Tensor,
                 hp: torch.Tensor, leaving: torch.Tensor) -> torch.Tensor:
        w = response_weights[i]
        score = fixed_logits[:, :, i] + w[8] * board[:, 13] + w[9] * board[:, 18]
        helpers = (nearby.gather(1, index) - leaving.long()).clamp(0, 3)
        can_fire = nearest.gather(1, index) <= radius
        return torch.sigmoid(score.gather(1, index) + w[7] * helpers + w[10] * attack +
                             w[11] * global_vec[:, 4:5] + w[12] * hp + w[13] * can_fire)

    hq = home[:, None]
    danger = forecast(0, hq, reach.gather(1, hq), power.gather(1, hq),
                      board[:, 31].gather(1, hq), torch.zeros_like(hq))
    attack, hp = actions[..., 34], actions[..., 36]
    helping = (distances[src] <= reach.gather(1, src).unsqueeze(2)) & before.unsqueeze(2)
    other_fire = support[:, None] - helping * power.gather(1, src).unsqueeze(2)

    def formation(index: torch.Tensor, active: torch.Tensor, smoke: torch.Tensor) -> torch.Tensor:
        effective = torch.where(smoke == 0, radius, smoke.clamp_min(0))
        targets = enemy[:, None] & (distances[index] <= effective.unsqueeze(2))
        leaving = before & ally.gather(1, src) & (src != index) & (distances[src, index] <= 2)
        return torch.stack([
            (damage.gather(1, index) - hp).clamp(0, 1),
            (targets * other_fire).amax(2).clamp(0, 1),
            (pressure.gather(1, index) <= effective),
            (effective + 2 - contest.gather(1, index)).clamp(0, 2),
            danger * (index == hq),
            forecast(1, index, effective, attack, hp, leaving),
        ], dim=2) * active.unsqueeze(2)

    delta = formation(dst, armed, actions[..., 50]) - formation(src, before, actions[..., 51])
    fire = support.gather(1, dst)
    remaining = board[:, 31].gather(1, dst) + .35 * board[:, 30].gather(1, dst)
    joint = torch.stack([(fire - attack).clamp(0, 1), (.65 * fire - remaining).clamp(-1, 1)], 2)
    joint = joint * (firing & enemy.gather(1, dst)).unsqueeze(2)
    return torch.cat([ranges, delta[..., :4], joint, delta[..., 4:]], dim=2)


class JadeMonsoonStudent(nn.Module):
    """Compact distillation student for the pure-GDScript desktop and WebAssembly runtime.

    Uses zero convolutions and zero O(A^2) attention, while preserving strong spatial & set reasoning via:
      - Masked mean+max pooling over the 42-channel canonical hex grid (84 floats) + global_vec (64 floats)
      - Direct O(1) spatial gather of raw 42-channel source & target hex features per candidate action
      - O(A) DeepSets candidate interaction (mean+max pool across legal action embeddings)
    """

    def __init__(
        self,
        grid_c: int = GRID_C,
        global_dim: int = GLOBAL_DIM,
        action_dim: int = ACTION_DIM,
        hidden_dim: int = 128,
        use_ranges: bool = False,
        use_responses: bool = False,
    ):
        super().__init__()
        self.grid_c = grid_c
        self.global_dim = global_dim
        self.action_dim = action_dim
        self.hidden_dim = hidden_dim
        self.state_in_dim = global_dim + grid_c * 2       # 64 + 84 = 148
        self.act_in_dim = action_dim + grid_c * 2         # 68 + 84 = 152

        self.state_fc1 = nn.Linear(self.state_in_dim, hidden_dim)
        self.state_fc2 = nn.Linear(hidden_dim, hidden_dim)
        self.act_fc1 = nn.Linear(self.act_in_dim, hidden_dim)
        self.ctx_fc = nn.Linear(hidden_dim * 2, hidden_dim)
        self.head_fc1 = nn.Linear(hidden_dim, hidden_dim // 2)
        self.head_fc2 = nn.Linear(hidden_dim // 2, 1)
        self.val_fc1 = nn.Linear(hidden_dim, hidden_dim // 2)
        self.val_fc2 = nn.Linear(hidden_dim // 2, 1)
        if use_responses and not use_ranges:
            raise ValueError("Response forecasts require range features")
        self.response_weights = nn.Parameter(torch.zeros(2, 14)) if use_responses else None
        self.range_weights = nn.Parameter(torch.zeros(16 if use_responses else 8)) if use_ranges else None
        if use_ranges:
            self.register_buffer("distances", _hex_distances(), persistent=False)

    def forward(
        self,
        grid: torch.Tensor,
        global_vec: torch.Tensor,
        action_feats: torch.Tensor,
        action_coords: torch.Tensor,
        action_mask: torch.Tensor,
        critic_vec: torch.Tensor | None = None,
    ) -> Dict[str, torch.Tensor]:
        # The compact model has only a public value head, including during PPO.
        del critic_vec
        # 1. Masked mean + max pool over valid in-bounds hexes (channel 0)
        valid_mask = grid[:, 0:1, :, :].clamp(min=0.0, max=1.0)
        denom = valid_mask.sum(dim=(-2, -1)).clamp(min=1.0)
        mean_pool = (grid * valid_mask).sum(dim=(-2, -1)) / denom
        neg_inf = torch.where(valid_mask > 0.5, grid, torch.full_like(grid, -1e4))
        max_pool = neg_inf.amax(dim=(-2, -1))
        state_in = torch.cat([global_vec, mean_pool, max_pool], dim=-1)  # [B, 148]

        s = F.relu(self.state_fc1(state_in))
        s = F.relu(self.state_fc2(s))                                    # [B, H]

        # 2. Per-candidate spatial gather + linear projection + broadcast state bias
        src_hex = _gather_hex(grid, action_coords[:, :, 0], action_coords[:, :, 1])
        tgt_hex = _gather_hex(grid, action_coords[:, :, 2], action_coords[:, :, 3])
        act_in = torch.cat([action_feats, src_hex, tgt_hex], dim=-1)     # [B, A, 152]

        h = F.relu(self.act_fc1(act_in) + s.unsqueeze(1))                # [B, A, H]

        # 3. O(A) DeepSets candidate interaction across valid legal actions
        am_f = action_mask.unsqueeze(-1).to(h.dtype)
        a_cnt = am_f.sum(dim=1).clamp(min=1.0)
        h_mean = (h * am_f).sum(dim=1) / a_cnt                           # [B, H]
        h_max = torch.where(action_mask.unsqueeze(-1), h, torch.full_like(h, -1e4)).amax(dim=1)
        ctx = self.ctx_fc(torch.cat([h_mean, h_max], dim=-1))            # [B, H]

        h2 = F.relu(h + ctx.unsqueeze(1))
        logits = self.head_fc2(F.relu(self.head_fc1(h2))).squeeze(-1).float()
        if self.range_weights is not None:
            ranges = range_features(self.distances, grid, global_vec, action_feats, action_coords, self.response_weights)
            logits = logits + (ranges * self.range_weights).sum(2)
        logits = logits.masked_fill(~action_mask, -1e9)
        v_obs = torch.tanh(self.val_fc2(F.relu(self.val_fc1(s))).squeeze(-1).float())
        return {"logits": logits, "v_obs": v_obs}


@torch.no_grad()
def with_range_priors(base: JadeMonsoonStudent, weights: list[float]) -> JadeMonsoonStudent:
    """Copy the student and initialize the eight trainable range coefficients."""
    if base.range_weights is not None:
        raise ValueError("Student already has trained range features")
    result = JadeMonsoonStudent(hidden_dim=base.hidden_dim, use_ranges=True).to(base.state_fc1.weight)
    state = base.state_dict()
    state["range_weights"] = base.state_fc1.weight.new_tensor(weights)
    result.load_state_dict(state)
    return result


@torch.no_grad()
def with_order_priors(
    base: JadeMonsoonStudent | JadeMonsoonTeacher, thrift: float, groves: float, tempo: float, hq: float,
    defense: float = 0,
) -> JadeMonsoonStudent | JadeMonsoonTeacher:
    """Add trainable action channels before PPO, preserving the original network.

    Each entry is a rectified linear feature, its bias and its initial score.
    Inputs follow ActionEnumerator and the two visible tiles gathered above.
    These are starting weights. The game uses the ordinary student network.
    """
    source, target = ACTION_DIM, ACTION_DIM + GRID_C
    bid, move, defoliate, smoke = 0, 15, 22, 33
    channels = [
        # Extra initiative dice consume resources also needed for deployments.
        ({bid: 2, 67: 1}, -2, -24 * thrift),
        # Stay on a scoring grove until a facility can hold it. Approach open ones.
        ({move: 1, source + 14: 1, source + 20: -1}, -1, -7 * groves),
        # Changing the terrain or dropping a screen cannot take the tile.
        ({target + 13: 1, target + 14: -1, defoliate: -1, smoke: -1}, 0, 6 * groves),
        ({move: 2, 64: 1}, -2, 4 * groves),
        # Approach and attack the opposing HQ.
        ({move: 2, 63: 1}, -2, 9 * hq),
        ({target + 19: 1}, 0, 6 * hq),
        # Prefer troops, supplies, disembarking, bribes and bombardment over
        # passing or building a support facility before fielding an army.
        ({11: 1, 12: .8, 9: .8, 17: .6, 21: 1, 19: .9}, 0, 4 * tempo),
        ({5: 1}, 0, -2 * tempo),
        # Slot 50 also represents smoke on a mobile order. Gate on a facility.
        ({13: 2, 50: -1}, -1, -1.5 * tempo),
    ]
    if defense:
        # Feature 66 is also used for contested attacks and battle order.
        # Gate it on deploying troops or a hero near a threatened HQ.
        channels.append(({11: 1, 12: 1, 66: 1}, -1, defense))
    if isinstance(base, JadeMonsoonTeacher):
        if base.order_head is not None:
            raise ValueError("Teacher already has trained order channels")
        model = deepcopy(base)
        model.order_head = _order_head(len(channels)).to(base.stem[0].weight)
        hidden, _, output = model.order_head
        hidden.weight.zero_()
        for i, (coefficients, bias, score) in enumerate(channels):
            for column, weight in coefficients.items():
                hidden.weight[i, column] = weight
            hidden.bias[i] = bias
            output.weight[0, i] = score
        return model
    old = base.hidden_dim
    width = old + len(channels) + len(channels) % 2
    model = JadeMonsoonStudent(hidden_dim=width, use_ranges=base.range_weights is not None,
                               use_responses=base.response_weights is not None).to(base.state_fc1.weight)
    params = model.state_dict()
    for name, value in base.state_dict().items():
        dest = params[name].zero_()
        if name == "ctx_fc.weight":
            # The mean and max occupy separate halves after widening.
            dest[:old, :old] = value[:, :old]
            dest[:old, width:width + old] = value[:, old:]
        else:
            dest[tuple(slice(n) for n in value.shape)] = value
    # Two nonnegative sums get opposite signs at the linear output.
    positive = old // 2
    negative = positive + 1
    for i, (coefficients, bias, score) in enumerate(channels, old):
        for column, weight in coefficients.items():
            model.act_fc1.weight[i, column] = weight
        model.act_fc1.bias[i] = bias
        model.head_fc1.weight[negative if score < 0 else positive, i] = abs(score) / 3
    model.head_fc2.weight[0, positive] = 3
    model.head_fc2.weight[0, negative] = -3
    return model


def count_parameters(model: nn.Module) -> int:
    return sum(p.numel() for p in model.parameters() if p.requires_grad)
