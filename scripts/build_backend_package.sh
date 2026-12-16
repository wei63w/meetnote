#!/usr/bin/env bash
# Build MeetNote backend packages: Docker image + Python wheel.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BACKEND="$ROOT/backend"
DIST="$ROOT/dist/backend"
VERSION="${MEETNOTE_VERSION:-0.2.0}"
IMAGE="${MEETNOTE_IMAGE:-meetnote-backend}:${VERSION}"

mkdir -p "$DIST"

echo "==> Python wheel (${VERSION})"
cd "$BACKEND"
# Keep pyproject version in sync when overridden.
if [[ -f pyproject.toml ]]; then
  python3 - <<PY
from pathlib import Path
import re
path = Path("pyproject.toml")
text = path.read_text(encoding="utf-8")
text2 = re.sub(r'(?m)^version = ".*"$', f'version = "${VERSION}"', text, count=1)
if text2 != text:
    path.write_text(text2, encoding="utf-8")
    print(f"pyproject.toml version -> ${VERSION}")
PY
fi

python3 -m pip install -q build
python3 -m build --outdir "$DIST"
ls -lh "$DIST"/*.whl "$DIST"/*.tar.gz 2>/dev/null || true

echo "==> Docker image (${IMAGE})"
if ! docker info >/dev/null 2>&1; then
  echo "Docker daemon not running — skipped image build."
  echo "Start Docker Desktop, then re-run this script (wheel already built)."
else
  docker build -t "$IMAGE" -t "meetnote-backend:latest" "$BACKEND"
  docker save "$IMAGE" -o "$DIST/meetnote-backend-${VERSION}.tar"
  ls -lh "$DIST/meetnote-backend-${VERSION}.tar"
fi

cat <<EOF

Backend packages under dist/backend/:
  - meetnote_backend-*.whl / .tar.gz   # pip install ./dist/backend/*.whl
  - meetnote-backend-${VERSION}.tar    # docker load -i ... (when Docker built)

Run wheel:
  pip install dist/backend/meetnote_backend-${VERSION}-py3-none-any.whl
  MEETNOTE_ACCESS_TOKEN=dev-token meetnote-backend

Run image (after Docker build):
  docker run --rm -p 8000:8000 \\
    -e MEETNOTE_ACCESS_TOKEN=dev-token \\
    -v "\$PWD/backend/data:/data" \\
    ${IMAGE}

Or Compose:
  cd deploy && docker compose up --build
EOF
