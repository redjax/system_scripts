#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DESC="Web server scan with Nikto (built locally from source, run in Docker)"
REBUILD_DESC="Re-clone the repo and rebuild the image without cache"
EXAMPLE_EXTRA="-Tuning 123 -ssl"
SUPPORTS_HEADERS=0
DEFAULT_FORMAT=json
SUPPORTED_FORMATS="json xml csv htm txt"

source "$SCRIPT_DIR/lib/common.sh"

parse_args "$@"
require_docker

IMAGE="local/nikto"
ensure_git_image "$IMAGE" https://github.com/sullo/nikto.git nikto

NIKTO_HEADER=()
if [[ -n "${BYPASS_HEADER:-}" ]]; then
  NIKTO_HEADER=(-Add-header "$BYPASS_HEADER")
fi

init_output nikto
REPORT="$(report_name nikto "$OUTPUT_FORMAT")"

docker run --rm "${USER_ARGS[@]}" -v "$TOOL_DIR":/tmp/out "$IMAGE" \
  -h "$TARGET" -o "/tmp/out/$REPORT" \
  ${NIKTO_HEADER[@]+"${NIKTO_HEADER[@]}"} \
  ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}

if [[ -s "$TOOL_DIR/$REPORT" ]]; then
  echo "Nikto report: $TOOL_DIR/$REPORT"
else
  echo "Nikto produced no report; check the output above." >&2
  exit 1
fi
