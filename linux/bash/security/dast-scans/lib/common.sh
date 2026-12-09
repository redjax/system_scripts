#!/usr/bin/env bash

CACHE_DIR="${CACHE_DIR:-$HOME/.cache/security-scanners}"
TARGET=""
OUT_DIR="./scan-results"
REBUILD=0
HEADERS=()
EXTRA_ARGS=()
HEADER_ARGS=()
SUPPORTS_HEADERS="${SUPPORTS_HEADERS:-0}"
OUTPUT_FORMAT=""
DEFAULT_FORMAT="${DEFAULT_FORMAT:-json}"
SUPPORTED_FORMATS="${SUPPORTED_FORMATS:-json}"
RUN_ID="$(date +%Y-%m-%d_%H%M%S)"

usage() {
  local header_line=""

  if [[ "$SUPPORTS_HEADERS" == "1" ]]; then
    header_line="  -H, --header <h>         Header sent with every request, e.g. \"Authorization: Bearer ...\"
                  (optional; repeatable)"
  fi

  cat <<EOF
$SCRIPT_NAME - $SCRIPT_DESC

Usage: $SCRIPT_NAME -t <url> [-o <dir>] [-f <format>] [--rebuild] [-- <tool options>]

Options:
  -t, --target     <url>   Target site to scan (required)
  -o, --output-dir <dir>   Directory for results (default: ./scan-results)
  -f, --format     <fmt>   Report format: $SUPPORTED_FORMATS (default: $DEFAULT_FORMAT)
      --rebuild            $REBUILD_DESC
${header_line:+$header_line
}  -h, --help               Show this help. To print a tool's help, use '-- --help'
  --                       Pass additional options/arguments through to the tool.

Examples:
  $SCRIPT_NAME -t https://staging.example.com
  $SCRIPT_NAME -t https://staging.example.com -- $EXAMPLE_EXTRA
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
      -f|--format)
        [[ $# -ge 2 ]] || errexit "$1 requires a value"

        OUTPUT_FORMAT="$2"
        shift 2
        ;;
      -H|--header)
        [[ $# -ge 2 ]] || errexit "$1 requires a value"

        HEADERS+=("$2")
        shift 2
        ;;
      --rebuild)
        REBUILD=1
        shift
        ;;
      --)
        shift
        EXTRA_ARGS=("$@")
        break
        ;;
      *)
        usage >&2
        errexit "Unknown option: $1 (put tool options after --)"
        ;;
    esac
  done

  [[ -n "$TARGET" ]] || { usage >&2; errexit "--target is required"; }
  TARGET_SLUG="$(target_slug "$TARGET")"

  OUTPUT_FORMAT="${OUTPUT_FORMAT:-$DEFAULT_FORMAT}"
  if [[ " $SUPPORTED_FORMATS " != *" $OUTPUT_FORMAT "* ]]; then
    errexit "$SCRIPT_NAME supports formats: $SUPPORTED_FORMATS (got '$OUTPUT_FORMAT')"
  fi

  if [[ ${#HEADERS[@]} -gt 0 && "$SUPPORTS_HEADERS" != "1" ]]; then
    echo "Warning: $SCRIPT_NAME does not support --header; ignoring it." >&2
    echo "         Pass tool-specific auth options after -- instead." >&2

    HEADERS=()
  fi

  BYPASS_HEADER=""

  if [[ -n "${SCAN_BYPASS_TOKEN:-}" ]]; then
    BYPASS_HEADER="X-Scan-Bypass: $SCAN_BYPASS_TOKEN"
    if [[ "$SUPPORTS_HEADERS" == "1" ]]; then
      HEADERS+=("$BYPASS_HEADER")
    fi
  fi

  mkdir -p "$OUT_DIR"
  OUT_DIR="$(cd "$OUT_DIR" && pwd)"
}

build_header_args() {
  local flag="$1" h
  HEADER_ARGS=()

  for h in ${HEADERS[@]+"${HEADERS[@]}"}; do
    HEADER_ARGS+=("$flag" "$h")
  done
}

require_docker() {
  command -v docker >/dev/null 2>&1 || errexit "docker is not installed"

  docker info >/dev/null 2>&1 || errexit "cannot talk to the docker daemon"
}

ensure_git_image() {
  local image="$1" repo_url="$2" name="$3" dockerfile="${4:-}"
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

  if [[ $REBUILD -eq 1 ]]; then
    flags+=(--no-cache)
  fi
  if [[ -n "$dockerfile" ]]; then
    flags+=(-f "$dockerfile")
  fi

  docker build ${flags[@]+"${flags[@]}"} -t "$image" "$repo_dir"
}

ensure_pulled_image() {
  local image="$1"

  if [[ $REBUILD -eq 0 ]] && docker image inspect "$image" >/dev/null 2>&1; then
    echo "==> Image $image exists, skipping pull"
  else
    echo "==> Pulling $image"
    docker pull "$image"
  fi
}

init_output() {
  TOOL_DIR="$OUT_DIR/$1"
  mkdir -p "$TOOL_DIR"
  chmod a+w "$TOOL_DIR"
}

target_slug() {
  local s="${1#*://}"
  s="${s%%[/?#]*}"
  echo "${s//[^A-Za-z0-9._-]/_}"
}

report_name() {
  echo "${RUN_ID}_${TARGET_SLUG}-$1.$2"
}

USER_ARGS=(--user "$(id -u):$(id -g)" -e HOME=/tmp)
