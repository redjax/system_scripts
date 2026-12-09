#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DESC="Active ZAP full scan (official Docker image). Slow; use staging only."
REBUILD_DESC="Pull the latest ZAP image"
EXAMPLE_EXTRA="-m 10 -j -T 60"
SUPPORTS_HEADERS=0
DEFAULT_FORMAT=xml
SUPPORTED_FORMATS="xml json html"

source "$SCRIPT_DIR/lib/common.sh"

parse_args "$@"
require_docker

IMAGE="ghcr.io/zaproxy/zaproxy:stable"
ensure_pulled_image "$IMAGE"

rc=0

ZAP_HEADER=()
if [[ -n "${SCAN_BYPASS_TOKEN:-}" ]]; then
  ZAP_HEADER=(-z "-config replacer.full_list(0).description=scan-bypass \
-config replacer.full_list(0).enabled=true \
-config replacer.full_list(0).matchtype=REQ_HEADER \
-config replacer.full_list(0).matchstr=X-Scan-Bypass \
-config replacer.full_list(0).regex=false \
-config replacer.full_list(0).replacement=$SCAN_BYPASS_TOKEN")
fi

init_output zap-full

case "$OUTPUT_FORMAT" in
  xml)  ZAP_FMT_FLAG=-x ;;
  json) ZAP_FMT_FLAG=-J ;;
  html) ZAP_FMT_FLAG=-r ;;
esac

REPORT="$(report_name zap-full "$OUTPUT_FORMAT")"

docker run --rm -v "$TOOL_DIR":/zap/wrk/:rw -t "$IMAGE" \
  zap-full-scan.py -t "$TARGET" "$ZAP_FMT_FLAG" "$REPORT" \
  ${ZAP_HEADER[@]+"${ZAP_HEADER[@]}"} \
  ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"} || rc=$?

echo "ZAP full-scan report: $TOOL_DIR/$REPORT (exit code $rc)"
exit 0
