#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DESC="SQL injection scan with sqlmap (built locally from source, run in Docker)"
REBUILD_DESC="Re-clone the repo and rebuild the image without cache"
EXAMPLE_EXTRA="--level 2 --risk 1"
SUPPORTS_HEADERS=1

source "$SCRIPT_DIR/lib/common.sh"

parse_args "$@"
require_docker

SQLMAP_HEADER=()
for h in ${HEADERS[@]+"${HEADERS[@]}"}; do
  SQLMAP_HEADER+=(-H "$h")
done

IMAGE="local/sqlmap"
DOCKERFILE="$CACHE_DIR/sqlmap.Dockerfile"

mkdir -p "$CACHE_DIR"

cat > "$DOCKERFILE" <<'EOF'
FROM python:3-slim
ENV PYTHONDONTWRITEBYTECODE=1
COPY . /opt/sqlmap
WORKDIR /opt/sqlmap
ENTRYPOINT ["python", "/opt/sqlmap/sqlmap.py"]
EOF

ensure_git_image "$IMAGE" https://github.com/sqlmapproject/sqlmap.git sqlmap "$DOCKERFILE"

mkdir -p "$OUT_DIR/sqlmap"

docker run --rm "${USER_ARGS[@]}" -v "$OUT_DIR/sqlmap":/out "$IMAGE" \
  -u "$TARGET" --crawl=3 --forms --batch --output-dir=/out \
  ${SQLMAP_HEADER[@]+"${SQLMAP_HEADER[@]}"} \
  ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}

echo "sqlmap results: $OUT_DIR/sqlmap"
