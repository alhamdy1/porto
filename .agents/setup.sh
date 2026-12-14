#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR"

# Ensure non-interactive bash shells load PATH updates from ~/.bashrc
if [ -f "$HOME/.bashrc" ]; then
  sed -i '/case \$- in/,/esac/d' "$HOME/.bashrc" 2>/dev/null || true
fi

# Ensure zip/unzip are available for packaging Colab input batches
if ! command -v zip >/dev/null 2>&1 || ! command -v unzip >/dev/null 2>&1; then
  sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq zip unzip
fi

# Create repo-local virtual environment and install Studio Master v4.4 + Colab CLI dependencies
if [ ! -x "$REPO_DIR/.venv/bin/python" ]; then
  python3 -m venv "$REPO_DIR/.venv"
fi

"$REPO_DIR/.venv/bin/pip" install --disable-pip-version-check -q \
  numpy \
  opencv-python-headless \
  Pillow \
  scikit-image \
  onnxruntime \
  google-colab-cli \
  keyrings.alt \
  kaggle \
  six

PATH_LINE="export PATH=\"$REPO_DIR/.venv/bin:\$PATH\""
touch "$HOME/.bashrc"
grep -qxF "$PATH_LINE" "$HOME/.bashrc" || echo "$PATH_LINE" >> "$HOME/.bashrc"

# Pre-fetch ONNX models into .models/ (gitignored) for local verification/CPU workflows
mkdir -p "$REPO_DIR/.models"
"$REPO_DIR/.venv/bin/python" - <<'PY'
import shutil
import urllib.request
from pathlib import Path

models_dir = Path(".models")
model_specs = {
    "face_detection_yunet_2023mar.onnx": (
        "https://github.com/opencv/opencv_zoo/raw/main/models/face_detection_yunet/face_detection_yunet_2023mar.onnx",
        150_000,
    ),
    "bisenet_resnet_34.onnx": (
        "https://huggingface.co/facefusion/models-3.0.0/resolve/main/bisenet_resnet_34.onnx",
        80_000_000,
    ),
    "codeformer.onnx": (
        "https://huggingface.co/facefusion/models-3.0.0/resolve/main/codeformer.onnx",
        300_000_000,
    ),
    "realesrgan_x4plus.onnx": (
        "https://huggingface.co/othytenk/realesrgan-x4plus/resolve/main/realesrgan_x4plus.onnx",
        50_000_000,
    ),
}

for fname, (url, min_bytes) in model_specs.items():
    dst = models_dir / fname
    if dst.exists() and dst.stat().st_size >= min_bytes:
        continue
    tmp = dst.with_suffix(".tmp")
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=180) as resp, open(tmp, "wb") as f:
        shutil.copyfileobj(resp, f, length=1024 * 1024)
    if tmp.stat().st_size < min_bytes:
        raise RuntimeError(f"Downloaded {fname} is unexpectedly small: {tmp.stat().st_size} bytes")
    tmp.replace(dst)
    print(f"[MODEL OK] {fname} ({dst.stat().st_size / 1e6:.1f} MB)", flush=True)
PY

# Quick sanity check
"$REPO_DIR/.venv/bin/python" -m py_compile "$REPO_DIR/studio/studio_pasfoto_v44_colab.py"
"$REPO_DIR/.venv/bin/colab" version >/dev/null
echo "[env-setup] Studio Master v4.4 environment ready."
