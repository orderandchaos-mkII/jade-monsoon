"""Uploads all .jmbin shards in ml/data/bc_shards to /content/ on a Colab session."""

import glob
import os
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

SESSION = sys.argv[1] if len(sys.argv) > 1 else "jade-monsoon-rl"
COLAB_BIN = os.path.abspath("ml/.venv/bin/colab")
shards = sorted(glob.glob("ml/data/bc_shards/*.jmbin"))
assert shards, "No shards found in ml/data/bc_shards/"


def _upload_one(path: str) -> str:
    fname = os.path.basename(path)
    remote = f"/content/{fname}"
    t0 = time.time()
    r = subprocess.run([COLAB_BIN, "upload", "-s", SESSION, path, remote], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"Upload failed for {fname}: {r.stdout}\n{r.stderr}")
    print(f"  uploaded {fname} ({os.path.getsize(path)/1e6:.1f} MB) in {time.time()-t0:.1f}s", flush=True)
    return remote


t_all = time.time()
print(f"Uploading {len(shards)} shards to session '{SESSION}'...", flush=True)
with ThreadPoolExecutor(max_workers=3) as pool:
    list(pool.map(_upload_one, shards))
print(f"All {len(shards)} shards uploaded in {time.time()-t_all:.1f}s!", flush=True)
