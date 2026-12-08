#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DESC="Active ZAP full scan (official Docker image). Slow; use staging only."
REBUILD_DESC="Pull the latest ZAP image"
EXAMPLE_EXTRA="-m 10 -j -T 60"
SUPPORTS_HEADERS=0

source "$SCRIPT_DIR/lib/common.sh"

parse_args "$@"
require_docker

IMAGE="ghcr.io/zaproxy/zaproxy:stable"
ensure_pulled_image "$IMAGE"

chmod a+w "$OUT_DIR"
rc=0

docker run --rm -v "$OUT_DIR":/zap/wrk/:rw -t "$IMAGE" \
  zap-full-scan.py -t "$TARGET" -r zap-full.html -J zap-full.json \
  ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"} || rc=$?

echo "ZAP full-scan reports in: $OUT_DIR (exit code $rc)"
exit 0