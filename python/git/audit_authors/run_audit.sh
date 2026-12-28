#!/usr/bin/env bash
set -euo pipefail

##################################################################################
# Launcher script to run the author audit from any directory.                    #
#                                                                                #
# Defaults come from the directory this script lives in (symlinks are followed). #
##################################################################################

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
APP_DIR="$(dirname "$SCRIPT_PATH")"
APP_FILE="${APP_DIR}/audit.py"

DEFAULT_CONFIG="${AUDIT_CONFIG:-${APP_DIR}/config.yml}"
DEFAULT_URLS_FILE="${AUDIT_URLS_FILE:-${APP_DIR}/repos.txt}"

command -v uv >/dev/null 2>&1 || { echo "error: uv is not installed" >&2; exit 127; }

# Optional secrets (GITHUB_TOKEN, ...) kept next to the script. Use chmod 600.
if [[ -f "${APP_DIR}/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "${APP_DIR}/.env"
  set +a
fi

usage() {
  cat <<EOF
Usage: $(basename "$0") [wrapper options] [audit options...]

Wrapper options:
  --no-urls         Do not auto-use ${DEFAULT_URLS_FILE}; scan GitHub instead
  --wrapper-help    Show this help (use --help for the audit tool's options)

Defaults, used unless you pass your own:
  -c/--config       ${DEFAULT_CONFIG}
  --urls-file       ${DEFAULT_URLS_FILE}, only if that file exists

Environment overrides: AUDIT_CONFIG, AUDIT_URLS_FILE
Everything else is passed through to audit.py unchanged.
EOF
}

has_config=false
has_urls=false
no_urls=false
user_args=()

for arg in "$@"; do
  case "$arg" in
    --wrapper-help)
      usage
      exit 0
      ;;
    --no-urls)
      no_urls=true
      continue
      ;;
    -c|-c?*|--conf|--conf*)
      has_config=true
      ;;
    --urls*)
      has_urls=true
      ;;
  esac

  user_args+=("$arg")
done

args=()

$has_config || args+=(-c "$DEFAULT_CONFIG")

if ! $has_urls && ! $no_urls; then
  if [[ -f "$DEFAULT_URLS_FILE" ]]; then
    args+=(--urls-file "$DEFAULT_URLS_FILE")
  elif [[ -n "${AUDIT_URLS_FILE:-}" ]]; then
    echo "warning: AUDIT_URLS_FILE not found: $AUDIT_URLS_FILE" >&2
  fi
fi

exec uv run --project "$APP_DIR" "$APP_FILE" \
  "${args[@]+"${args[@]}"}" "${user_args[@]+"${user_args[@]}"}"
