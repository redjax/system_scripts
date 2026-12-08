#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DESC="Web server scan with Nikto (built locally from source, run in Docker)"
REBUILD_DESC="Re-clone the repo and rebuild the image without cache"
EXAMPLE_EXTRA="-Tuning 123 -ssl"
SUPPORTS_HEADERS=0

source "$SCRIPT_DIR/lib/common.sh"

parse_args "$@"
require_docker

IMAGE="local/nikto"
ensure_git_image "$IMAGE" https://github.com/sullo/nikto.git nikto

NIKTO_HEADER=()
[[ -n "${BYPASS_HEADER:-}" ]] && NIKTO_HEADER=(-Add-header "$BYPASS_HEADER")

docker run --rm "${USER_ARGS[@]}" -v "$OUT_DIR":/tmp/out "$IMAGE" \
  -h "$TARGET" -o /tmp/out/nikto.json \
  ${NIKTO_HEADER[@]+"${NIKTO_HEADER[@]}"} \
  ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}

echo "Nikto report: $OUT_DIR/nikto.json"
