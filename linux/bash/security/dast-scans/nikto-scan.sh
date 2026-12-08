#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DESC="Web server scan with Nikto (built locally from source, run in Docker)"
REBUILD_DESC="Re-clone the repo and rebuild the image without cache"

source "$SCRIPT_DIR/lib/common.sh"

parse_args "$@"
require_docker

IMAGE="local/nikto"
ensure_git_image "$IMAGE" https://github.com/sullo/nikto.git nikto

docker run --rm "${USER_ARGS[@]}" -v "$OUT_DIR":/tmp/out "$IMAGE" \
  -h "$TARGET" -o /tmp/out/nikto.json

echo "Nikto report: $OUT_DIR/nikto.json"
