#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DESC="Crawl and fuzz scan with Wapiti (built locally from source, run in Docker)"
REBUILD_DESC="Re-clone the repo and rebuild the image without cache"

source "$SCRIPT_DIR/lib/common.sh"

parse_args "$@"
require_docker

IMAGE="local/wapiti"
ensure_git_image "$IMAGE" https://github.com/wapiti-scanner/wapiti.git wapiti

mkdir -p "$OUT_DIR/wapiti"

docker run --rm "${USER_ARGS[@]}" -v "$OUT_DIR/wapiti":/out "$IMAGE" \
  -u "$TARGET" -f html -o /out

echo "Wapiti report: $OUT_DIR/wapiti"
