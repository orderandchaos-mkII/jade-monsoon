"""Runs inside Google Colab VM: checks hardware, installs headless Godot 4.8 Linux, extracts bundle, runs selftest."""

import json
import os
import subprocess
import urllib.request
import zipfile

import torch

print(f"PyTorch: {torch.__version__} | CUDA: {torch.cuda.is_available()} | CPUs: {os.cpu_count()}")
if torch.cuda.is_available():
    print(f"GPU: {torch.cuda.get_device_name(0)} ({torch.cuda.get_device_properties(0).total_memory / 1e9:.1f} GB)")

WORK_DIR = "/content/jade_monsoon"
GODOT_DIR = "/content/godot"
os.makedirs(WORK_DIR, exist_ok=True)
os.makedirs(GODOT_DIR, exist_ok=True)

# 1. Extract uploaded project bundle
bundle_path = "/content/jm_bundle.tar.gz"
assert os.path.exists(bundle_path), f"Missing {bundle_path}"
subprocess.run(["tar", "-xzf", bundle_path, "-C", WORK_DIR], check=True)
print(f"Extracted bundle to {WORK_DIR}")

# 2. Download Godot 4.x Linux x86_64 headless binary (prefer 4.8-stable, fall back to latest GitHub release)
godot_bin = None
for fname in os.listdir(GODOT_DIR):
    if "Godot_v" in fname and fname.endswith(".x86_64"):
        godot_bin = os.path.join(GODOT_DIR, fname)
        break

if godot_bin is None:
    candidate_urls = [
        "https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_linux.x86_64.zip",
        "https://github.com/godotengine/godot-builds/releases/download/4.8-stable/Godot_v4.8-stable_linux.x86_64.zip",
    ]
    # Also query GitHub API latest release as fallback
    zip_path = os.path.join(GODOT_DIR, "godot.zip")
    downloaded = False
    for url in candidate_urls:
        try:
            print(f"Trying {url} ...")
            urllib.request.urlretrieve(url, zip_path)
            downloaded = True
            break
        except Exception as e:
            print(f"  not at {url}: {e}")

    if not downloaded:
        print("Querying GitHub API for latest Godot 4.x Linux x86_64 release...")
        req = urllib.request.Request(
            "https://api.github.com/repos/godotengine/godot/releases?per_page=10",
            headers={"User-Agent": "jade-monsoon-trainer"},
        )
        with urllib.request.urlopen(req) as resp:
            releases = json.loads(resp.read().decode())
        for rel in releases:
            for asset in rel.get("assets", []):
                name = asset.get("name", "")
                if name.endswith("linux.x86_64.zip") and "mono" not in name.lower():
                    url = asset["browser_download_url"]
                    print(f"Downloading fallback {name} from {url} ...")
                    urllib.request.urlretrieve(url, zip_path)
                    downloaded = True
                    break
            if downloaded:
                break

    assert downloaded, "Failed to download Godot Linux x86_64 binary"
    with zipfile.ZipFile(zip_path, "r") as zf:
        zf.extractall(GODOT_DIR)
    os.remove(zip_path)
    for fname in os.listdir(GODOT_DIR):
        if fname.endswith(".x86_64"):
            godot_bin = os.path.join(GODOT_DIR, fname)
            os.chmod(godot_bin, 0o755)
            break

assert godot_bin and os.path.exists(godot_bin), "Godot binary not found after extraction"
with open("/content/godot_bin.txt", "w") as f:
    f.write(godot_bin)

ver = subprocess.run([godot_bin, "--version"], capture_output=True, text=True, check=True)
print(f"Godot ready: {godot_bin} -> {ver.stdout.strip()}")


def run_godot(*args: str) -> str:
    res = subprocess.run(
        [godot_bin, "--headless", "--path", WORK_DIR, *args],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=300,
    )
    print(res.stdout, flush=True)
    if res.returncode or "SCRIPT ERROR:" in res.stdout or "ERROR: Failed" in res.stdout:
        raise SystemExit(res.returncode or 1)
    return res.stdout


# A clean upload has no Godot global class cache or imported resources.
run_godot("--import")
output = run_godot("--script", "res://tools/ml_worker.gd", "--", "--mode=selftest", "--games=4", "--preset=blitz")
if "=== SELFTEST PASSED ===" not in output:
    raise SystemExit("Godot worker did not complete the self-test.")
