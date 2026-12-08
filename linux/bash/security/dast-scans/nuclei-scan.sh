#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DESC="Template-based scan with Nuclei (official Docker image)"
REBUILD_DESC="Pull the latest image and refresh templates"
EXAMPLE_EXTRA="-rl 25 -c 10 -tags exposure,misconfig"
SUPPORTS_HEADERS=1

source "$SCRIPT_DIR/lib/common.sh"

parse_args "$@"
require_docker

NUCLEI_HEADER=()
for h in ${HEADERS[@]+"${HEADERS[@]}"}; do
  NUCLEI_HEADER+=(-H "$h")
done

IMAGE="projectdiscovery/nuclei:latest"
ensure_pulled_image "$IMAGE"

HOME_DIR="$CACHE_DIR/nuclei-home"

mkdir -p "$HOME_DIR"

[[ $REBUILD -eq 1 ]] && rm -rf "$HOME_DIR/nuclei-templates"

docker run --rm --user "$(id -u):$(id -g)" -e HOME=/home/nuclei \
  -v "$HOME_DIR":/home/nuclei -v "$OUT_DIR":/out "$IMAGE" \
  -u "$TARGET" -severity low,medium,high,critical -jsonl -o /out/nuclei.jsonl \
  ${NUCLEI_HEADER[@]+"${NUCLEI_HEADER[@]}"} \
  ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}

echo "Nuclei results: $OUT_DIR/nuclei.jsonl"
