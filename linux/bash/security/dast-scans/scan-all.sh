#!/usr/bin/env bash
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="${0##*/}"

DOMAINS_FILE=""
SCANNERS="nuclei wapiti zap-baseline zap-full"
OUT_DIR="./scan-results"
SCHEME="https"

usage() {
  cat <<EOF
Run several scanners against every domain in a file.

Usage:
  $SCRIPT_NAME -f <domains.txt> [-s "<scanners>"] [-o <dir>] [--scheme https|http]

Options:
  -f, --file <file>      Text file with one domain or URL per line (# comments allowed)
  -s, --scanners <list>  Space-separated scanners (default: "$SCANNERS")
                         Available: nuclei wapiti zap-baseline zap-full nikto sqlmap
  -o, --output-dir <dir> Results directory (default: ./scan-results)
      --scheme <s>       Scheme added to entries without one (default: https)
  -h, --help             Show this help

SCAN_BYPASS_TOKEN, if exported, is passed to every scanner as a request header, i.e. \`-H X-Scan-Bypass \$SCAN_BYPASS_TOKEN\`.
EOF
}

need_value() {
  [[ $# -ge 2 && -n "$2" ]] || { echo "Error: $1 requires a value" >&2; exit 1; }
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -f|--file)
      DOMAINS_FILE="${2:-}"
      shift 2
      ;;
    -s|--scanners)
      SCANNERS="${2:-}"
      shift 2
      ;;
    -o|--output-dir)
      OUT_DIR="${2:-}"
      shift 2
      ;;
    --scheme)
      SCHEME="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

[[ -n "$DOMAINS_FILE" && -r "$DOMAINS_FILE" ]] || { usage >&2; echo "Error: readable --file is required" >&2; exit 1; }

for s in $SCANNERS; do
  [[ -x "$SCRIPT_DIR/${s}-scan.sh" ]] || { echo "Error: $SCRIPT_DIR/${s}-scan.sh not found or not executable" >&2; exit 1; }
done

mkdir -p "$OUT_DIR/logs"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"

failed=()
total=0

while IFS= read -r raw <&3 || [[ -n "$raw" ]]; do
  line="$(printf '%s' "$raw" | tr -d '\r' | sed 's/#.*//; s/^[[:space:]]*//; s/[[:space:]]*$//')"
  [[ -n "$line" ]] || continue

  url="$line"
  [[ "$url" == *://* ]] || url="$SCHEME://$url"

  slug="${url#*://}"; slug="${slug%%[/?#]*}"; slug="${slug//[^A-Za-z0-9._-]/_}"

  for s in $SCANNERS; do
    total=$((total + 1))
    log="$OUT_DIR/logs/$(date +%Y-%m-%d_%H%M%S)_${slug}-${s}.log"

    echo "=============================================================="
    echo "==> $s  $url  ($(date '+%F %T'))"
    echo "=============================================================="

    "$SCRIPT_DIR/${s}-scan.sh" -t "$url" -o "$OUT_DIR" < /dev/null 2>&1 | tee "$log"
    rc=${PIPESTATUS[0]}

    if [[ $rc -ne 0 ]]; then
      echo "!! $s failed for $url (exit $rc); see $log" >&2
      failed+=("$s:$url")
    fi
  done
done 3< "$DOMAINS_FILE"

echo
echo "Finished $total scan(s); ${#failed[@]} failed."
if [[ ${#failed[@]} -gt 0 ]]; then
  printf '  %s\n' "${failed[@]}"
  exit 1
fi
