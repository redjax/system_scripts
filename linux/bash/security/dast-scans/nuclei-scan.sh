#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DESC="Template-based scan with Nuclei (built from source so -H keeps '#' in values)
  Extra option: --severity <list>  Comma-separated severities to run
                                   (default: low,medium,high,critical)"
REBUILD_DESC="Re-clone the repo, rebuild the image without cache, refresh templates"
EXAMPLE_EXTRA="-rl 25 -c 10 -tags exposure,misconfig"
SUPPORTS_HEADERS=1
DEFAULT_FORMAT=jsonl
SUPPORTED_FORMATS="jsonl json sarif"

source "$SCRIPT_DIR/lib/common.sh"

SEVERITY="low,medium,high,critical"
PASSTHRU=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --severity)
      [[ $# -ge 2 ]] || errexit "--severity requires a value"
      SEVERITY="$2"
      shift 2
      ;;
    --severity=*)
      SEVERITY="${1#--severity=}"
      shift
      ;;
    --)
      PASSTHRU+=("$@")
      break
      ;;
    *)
      PASSTHRU+=("$1")
      shift
      ;;
  esac
done

SEVERITY="${SEVERITY,,}"
[[ -n "$SEVERITY" ]] || errexit "--severity cannot be empty"

IFS=',' read -ra SEV_LIST <<< "$SEVERITY"
for s in "${SEV_LIST[@]}"; do
  case "$s" in
    info|low|medium|high|critical|unknown) ;;
    *) errexit "invalid severity '$s' (valid: info, low, medium, high, critical, unknown)" ;;
  esac
done

parse_args ${PASSTHRU[@]+"${PASSTHRU[@]}"}
require_docker

NUCLEI_HEADER=()
for h in ${HEADERS[@]+"${HEADERS[@]}"}; do
  NUCLEI_HEADER+=(-H "$h")
done

IMAGE="local/nuclei"
DOCKERFILE="$CACHE_DIR/nuclei.Dockerfile"

mkdir -p "$CACHE_DIR"

cat > "$DOCKERFILE" <<'EOF'
FROM golang:1-bookworm AS build
WORKDIR /src
COPY . .
RUN go build -o /out/nuclei ./cmd/nuclei

FROM debian:bookworm-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates \
 && rm -rf /var/lib/apt/lists/*
COPY --from=build /out/nuclei /usr/local/bin/nuclei
ENTRYPOINT ["nuclei"]
EOF

ensure_git_image "$IMAGE" https://github.com/projectdiscovery/nuclei.git nuclei "$DOCKERFILE"

HOME_DIR="$CACHE_DIR/nuclei-home"
TEMPLATES_IN_CONTAINER="/home/nuclei/nuclei-templates"
mkdir -p "$HOME_DIR"

if [[ $REBUILD -eq 1 ]]; then
  rm -rf "$HOME_DIR/nuclei-templates" "$HOME_DIR/.local/share/nuclei/nuclei-templates"
fi

if [[ -z "$(find "$HOME_DIR/nuclei-templates" -name '*.yaml' -print -quit 2>/dev/null)" ]]; then
  echo "==> Installing nuclei templates"
  docker run --rm --user "$(id -u):$(id -g)" -e HOME=/home/nuclei \
    -v "$HOME_DIR":/home/nuclei "$IMAGE" \
    -ut -ud "$TEMPLATES_IN_CONTAINER"
fi

init_output nuclei
REPORT="$(report_name nuclei "$OUTPUT_FORMAT")"

## Make a test request
if [[ "${NUCLEI_SKIP_PREFLIGHT:-0}" != "1" ]]; then
  echo "==> Preflight: one request through Nuclei with the same headers"

  PRE_OUT="$(docker run --rm --user "$(id -u):$(id -g)" -e HOME=/home/nuclei \
    -v "$HOME_DIR":/home/nuclei "$IMAGE" \
    -u "$TARGET" -id tech-detect -severity info -jsonl -silent -duc -ni \
    -ud "$TEMPLATES_IN_CONTAINER" \
    ${NUCLEI_HEADER[@]+"${NUCLEI_HEADER[@]}"} 2>/dev/null || true)"

  PRE_STATUS="$(grep -oE '"response":"HTTP/[0-9.]+ [0-9]{3}' <<<"$PRE_OUT" \
    | head -1 | grep -oE '[0-9]{3}$' || true)"

  case "$PRE_STATUS" in
    "")
      echo "Warning: preflight got no response from the tech-detect template; cannot confirm access." >&2
      ;;
    401|403|429|503)
      errexit "preflight got HTTP $PRE_STATUS from $TARGET; the scan would be blocked. Fix access first (set NUCLEI_SKIP_PREFLIGHT=1 to override)."
      ;;
    *)
      echo "==> Preflight OK (HTTP $PRE_STATUS)"
      ;;
  esac
fi

case "$OUTPUT_FORMAT" in
  jsonl)
    NUCLEI_OUT=(-jsonl -o "/out/$REPORT")
    ;;
  json)
    NUCLEI_OUT=(-je "/out/$REPORT")
    ;;
  sarif)
    NUCLEI_OUT=(-se "/out/$REPORT")
    ;;
esac

docker run --rm --user "$(id -u):$(id -g)" -e HOME=/home/nuclei \
  -v "$HOME_DIR":/home/nuclei -v "$TOOL_DIR":/out "$IMAGE" \
  -u "$TARGET" -severity "$SEVERITY" \
  -ud "$TEMPLATES_IN_CONTAINER" \
  "${NUCLEI_OUT[@]}" \
  ${NUCLEI_HEADER[@]+"${NUCLEI_HEADER[@]}"} \
  ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}

if [[ -s "$TOOL_DIR/$REPORT" ]]; then
  echo "Nuclei results: $TOOL_DIR/$REPORT"
else
  echo "Nuclei found 0 matches (no report content). Check for blocking before assuming the site is clean."
fi
