#!/usr/bin/env bash
set -euo pipefail

echo "[INFO] Running prek against all files"

prek -a

echo "[INFO] Checking for modifications"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "::error::prek modified files. Run 'prek -a' locally and commit the changes."
  git status --short
  git diff
  exit 1
fi

echo "[INFO] All prek checks passed. No files modified."
