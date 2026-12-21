#!/usr/bin/env bash
set -euo pipefail

THIS_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(realpath -m "${THIS_DIR}/..")"

IMAGE="ghcr.io/renovatebot/renovate:latest"
LOG_LEVEL="info"
RENOVATE_ARGS=()

usage() {
  cat << 'EOF'
Usage: renovate.sh [OPTIONS] [RENOVATE_OPTIONS]

Run Renovate locally using Docker.

Wrapper options:
  --log-level LEVEL   Set Renovate logging level (default: info)
  --image IMAGE       Override Renovate Docker image
  --apply             Request applying updates (not supported locally)
  -h, --help          Show this help

Renovate options:
  Any other arguments are passed directly to Renovate.

Examples:
  renovate.sh
  renovate.sh --log-level debug
  renovate.sh --log-level trace --dry-run=extract
  renovate.sh --dry-run=lookup
  renovate.sh -- --help

EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;

    --log-level)
      if [[ $# -lt 2 ]]; then
        echo "[ERROR] --log-level requires a value" >&2
        exit 1
      fi
      LOG_LEVEL="$2"
      shift 2
      ;;

    --log-level=*)
      LOG_LEVEL="${1#*=}"
      shift
      ;;

    --image)
      if [[ $# -lt 2 ]]; then
        echo "[ERROR] --image requires a value" >&2
        exit 1
      fi
      IMAGE="$2"
      shift 2
      ;;

    --image=*)
      IMAGE="${1#*=}"
      shift
      ;;

    --apply)
      echo "[ERROR] Applying updates is not supported by Renovate's local platform." >&2
      echo "[INFO] Local mode supports extraction and update lookup only." >&2
      exit 1
      ;;

    --)
      shift
      RENOVATE_ARGS+=("$@")
      break
      ;;

    *)
      RENOVATE_ARGS+=("$1")
      shift
      ;;
  esac
done

if ! command -v docker > /dev/null 2>&1; then
  echo "[ERROR] Docker is not installed" >&2
  exit 1
fi

echo "[INFO] Running local Renovate"
echo "[INFO] Repository: ${REPO_ROOT}"
echo "[INFO] Image: ${IMAGE}"
echo "[INFO] Log level: ${LOG_LEVEL}"
echo "[INFO] Dry-run mode: lookup"

if [[ -z "${GITHUB_COM_TOKEN:-}" ]]; then
  echo "[WARN] GITHUB_COM_TOKEN is not set."
  echo "[WARN] Renovate may encounter GitHub API rate limits."
fi

docker run \
  --rm \
  -v "${REPO_ROOT}:/usr/src/app:ro" \
  -w /usr/src/app \
  -e RENOVATE_PLATFORM=local \
  -e LOG_LEVEL="${LOG_LEVEL}" \
  -e GITHUB_COM_TOKEN \
  "${IMAGE}" \
  "${RENOVATE_ARGS[@]}"
