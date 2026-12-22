#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DESC="Crawl and fuzz scan with Wapiti (built locally from source, run in Docker)"
REBUILD_DESC="Re-clone the repo and rebuild the image without cache"
EXAMPLE_EXTRA="--scope folder --module sql,xss"
SUPPORTS_HEADERS=1
DEFAULT_FORMAT=json
SUPPORTED_FORMATS="json html xml txt csv"

source "$SCRIPT_DIR/lib/common.sh"

parse_args "$@"
require_docker

WAPITI_HEADER=()
for h in ${HEADERS[@]+"${HEADERS[@]}"}; do
  WAPITI_HEADER+=(-H "$h")
done

IMAGE="local/wapiti"
ensure_git_image "$IMAGE" https://github.com/wapiti-scanner/wapiti.git wapiti

init_output wapiti
REPORT="$(report_name wapiti "$OUTPUT_FORMAT")"

docker run --rm "${USER_ARGS[@]}" -v "$TOOL_DIR":/out "$IMAGE" \
  -u "$TARGET" -f "$OUTPUT_FORMAT" -o "/out/$REPORT" \
  ${WAPITI_HEADER[@]+"${WAPITI_HEADER[@]}"} \
  ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}

echo "Wapiti report: $TOOL_DIR/$REPORT"
