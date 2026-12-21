#!/usr/bin/env bash
set -euo pipefail

THIS_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(realpath -m "${THIS_DIR}/../..")"

if ! command -v tokei > /dev/null 2>&1; then
  echo "[ERROR] Tokei is not installed" >&2
  echo "[INFO] Install with: mise use -g tokei" >&2
  exit 1
fi

tokei "${REPO_ROOT}" "$@"
