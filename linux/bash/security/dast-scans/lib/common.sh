#!/usr/bin/env bash

CACHE_DIR="${CACHE_DIR:-$HOME/.cache/security-scanners}"
TARGET=""
OUT_DIR="./scan-results"
REBUILD=0

usage() {
  cat <<EOF
$SCRIPT_NAME - $SCRIPT_DESC

Usage: $SCRIPT_NAME -t <url> [-o <dir>] [--rebuild]

Options:
  -t, --target <url>       Target site to scan (required)
  -o, --output-dir <dir>   Directory for results (default: ./scan-results)
      --rebuild            $REBUILD_DESC
  -h, --help               Show this help
EOF
}

errexit() { echo "Error: $*" >&2; exit 1; }

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -h|--help)
        usage
        exit 0
        ;;
      -t|--target)
        [[ $# -ge 2 ]] || errexit "$1 requires a value"
        TARGET="$2"
        shift 2
        ;;
      -o|--output-dir)
        [[ $# -ge 2 ]] || errexit "$1 requires a value"
        OUT_DIR="$2"
        shift 2
        ;;
      --rebuild)
        REBUILD=1
        shift
        ;;
      *)
        usage >&2
        errexit "Unknown option: $1"
        ;;
    esac
  done

  [[ -n "$TARGET" ]] || { usage >&2; errexit "--target is required"; }

  mkdir -p "$OUT_DIR"

  OUT_DIR="$(cd "$OUT_DIR" && pwd)"
}

require_docker() {
  command -v docker >/dev/null 2>&1 || errexit "docker is not installed"

  docker info >/dev/null 2>&1 || errexit "cannot talk to the docker daemon"
}

## Clones and builds only if the image is missing, or if --rebuild was passed.
#  Syntax: ensure_git_image <image-tag> <repo-url> <cache-name>
ensure_git_image() {
  local image="$1" repo_url="$2" name="$3"
  local repo_dir="$CACHE_DIR/$name"

  mkdir -p "$CACHE_DIR"

  if [[ $REBUILD -eq 1 ]]; then
    echo "==> --rebuild: removing cached clone of $name"
    rm -rf "$repo_dir"
  elif docker image inspect "$image" >/dev/null 2>&1; then
    echo "==> Image $image exists, skipping clone and build"
    return 0
  fi

  if [[ -d "$repo_dir/.git" ]]; then
    echo "==> $name already cloned, skipping clone"
  else
    echo "==> Cloning $repo_url"

    rm -rf "$repo_dir"
    git clone --depth 1 "$repo_url" "$repo_dir"
  fi

  echo "==> Building $image"
  local flags=()

  [[ $REBUILD -eq 1 ]] && flags+=(--no-cache)

  docker build ${flags[@]+"${flags[@]}"} -t "$image" "$repo_dir"
}

## Pulls only if the image is missing, or if --rebuild was passed.
#  Syntax: ensure_pulled_image <image>
ensure_pulled_image() {
  local image="$1"

  if [[ $REBUILD -eq 0 ]] && docker image inspect "$image" >/dev/null 2>&1; then
    echo "==> Image $image exists, skipping pull"
  else
    echo "==> Pulling $image"
    docker pull "$image"
  fi
}

## Run containers as the calling user so reports are writable and owned by you.
USER_ARGS=(--user "$(id -u):$(id -g)" -e HOME=/tmp)
