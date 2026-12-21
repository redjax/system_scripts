#!/usr/bin/env bash
set -euo pipefail

THIS_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT=$(realpath -m "${THIS_DIR}/../..")

if ! command -v docker > /dev/null 2>&1; then
  echo "[ERROR] Docker is not installed" >&2
  exit 1
fi

# docker run \
#   --rm \
#   -it \
#   -v "${REPO_ROOT}:/pwd:ro" \
#   --network none \
#   ghcr.io/boyter/scc:master \
#   scc \
#   /pwd

docker run \
  --rm \
  -v "${REPO_ROOT}:/pwd:ro" \
  --network none \
  ghcr.io/boyter/scc:master \
  scc \
  --by-file \
  --sort lines \
  /pwd
