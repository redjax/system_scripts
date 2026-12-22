#!/usr/bin/env bash

#################################################################################
# Software Inventory                                                            #
#                                                                               #
# Generate a deduplicated Software Bill of Materials (SBOM) for                 #
# the current machine by finding packages installed by popular                  #
# package managers.                                                             #
#                                                                               #
# Run with --help for usage.                                                    #
#                                                                               #
# Supported package managers:                                                   #
#   - dnf                                                                       #
#   - apt                                                                       #
#   - pacman                                                                    #
#   - Homebrew                                                                  #
#   - flatpak                                                                   #
#   - snap                                                                      #
#   - cargo                                                                     #
#   - go                                                                        #
#   - pipx                                                                      #
#   - uv                                                                        #
#   - npm                                                                       #
#   - pnpm                                                                      #
#   - mise                                                                      #
#                                                                               #
# Also searches common bin paths like ~/.local/bin, ~/bin, /usr/local/bin, etc. #
#                                                                               #
# You can configure the scan by placing one or both of the files below in the   #
# ${XDG_CONFIG_HOME:-~/.config}/software-inventory/ path:                       #
#   - dnf-baseline.txt: Package names to treat as "base" (hidden from results   #
#       unless -a is given).                                                    #
#   - aliases.json: Extra name aliases, e.g. {"awscli": "aws"}                  #
#################################################################################
set -uo pipefail

PROG="${0##*/}"
FORMAT=text OUTFILE="" ALL=false
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/software-inventory"
BASELINE_FILE="$CONF_DIR/dnf-baseline.txt"
ALIAS_FILE="$CONF_DIR/aliases.json"

## Package manager names shown in help, in display order
PKG_MANAGERS=(dnf apt pacman brew flatpak snap cargo go pipx uv npm pnpm mise manual)

## Map user-facing name/alias to an internal collector id
declare -A MANAGER_MAP=(
  [dnf]="dnf"
  [apt]="apt"
  [pacman]="pacman"
  [brew]="brew_formulae brew_casks"
  [homebrew]="brew_formulae brew_casks"
  [brew_formulae]="brew_formulae" [formulae]="brew_formulae"
  [brew_casks]="brew_casks" [casks]="brew_casks"
  [flatpak]="flatpak"
  [snap]="snap"
  [cargo]="cargo"
  [go]="go"
  [pipx]="pipx"
  [uv]="uv_tools uv_python"
  [uv_tools]="uv_tools"
  [uv_python]="uv_python"
  [npm]="npm_global" [npm_global]="npm_global"
  [pnpm]="pnpm_global" [pnpm_global]="pnpm_global"
  [mise]="mise"
  [manual]="manual_bins" [manual_bins]="manual_bins"
)

## Internal collector ids. empty = run all
declare -A SELECTED=()

errexit() {
  echo "$PROG: $*" >&2
  echo "Try '$PROG --help' for usage." >&2

  exit 2
}

usage() {
  cat << EOF
Usage: $PROG [OPTIONS]

Build a deduplicated inventory of user-installed software (SBOM) across package managers.

Options:
  -m, --pkg-manager  LIST    Only inventory these package managers. LIST can be a comma-separated list of package managers,
                             or can be a repeated input (\`-m apt,homebrew\` or \`-m apt -m homebrew\`).
                             Default: every supported manager found on this machine.
  -f, --format       FORMAT  How to display the results. Options: text (default), json, cyclonedx.
  -o, --output       FILE    Write results to FILE (i.e. \`./YYYYmmddHHMM_\$HOSTNAME_sbom.json\`).
  -a, --all                  Include hidden entries (OS defaults that are normally filtered, or paths hidden in ${CONF_DIR}).
  -l, --list-managers        Print supported package managers and exit
  -h, --help                 Show this help and exit

Supported package managers:
  $(printf '%s ' "${PKG_MANAGERS[@]}")
  Aliases: homebrew=brew, formulae, casks, uv_tools, uv_python, npm_global, pnpm_global, manual_bins
  Notes:   'brew' covers formulae + casks; 'uv' covers tools + pythons; 'manual' scans ~/.local/bin, ~/bin, /usr/local/bin, /opt/bin.

Examples:
  $PROG                                   # everything
  $PROG -m mise,dnf,homebrew              # three managers
  $PROG -m mise -m dnf -f json -o inv.json
  $PROG --pkg-manager=cargo,go --format=cyclonedx

Config (${CONF_DIR}/):
  dnf-baseline.txt   Package names to treat as "base" (hidden unless -a)
  aliases.json       Extra name aliases, e.g. {"awscli": "aws"}
EOF
}

list_managers() {
  printf '%s\n' "${PKG_MANAGERS[@]}"
}

## Ensure option $1 has a usable value in $2
require_arg() {
  [[ $# -ge 2 && -n "$2" && "$2" != -* ]] || errexit "option '$1' requires a value"
}

## Parse a comma-separated list, validate each entry, record collector ids
add_managers() {
  local raw="$1" item key id
  local -a items

  IFS=',' read -ra items <<< "$raw"

  for item in "${items[@]}"; do
    key="${item//[[:space:]]/}"
    key="${key,,}"

    [[ -n "$key" ]] || continue

    if [[ -z "${MANAGER_MAP[$key]+x}" ]]; then
      errexit "unsupported package manager: '$item' (supported: ${PKG_MANAGERS[*]})"
    fi

    for id in ${MANAGER_MAP[$key]}; do
      SELECTED[$id]=1
    done
  done
}

## Parse arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    -m | --pkg-manager | --pkg-managers)
      require_arg "$@"
      add_managers "$2"

      shift 2
      ;;
    --pkg-manager=* | --pkg-managers=*)
      ## Handle --arg=value syntax
      add_managers "${1#*=}"

      shift
      ;;
    -f | --format)
      require_arg "$@"
      ## Lowercase format value
      FORMAT="${2,,}"

      shift 2
      ;;
    --format=*)
      ## Handle --arg=value syntax
      FORMAT="${1#*=}"
      ## Lowercase format value
      FORMAT="${FORMAT,,}"

      shift
      ;;
    -o | --output)
      require_arg "$@"
      OUTFILE="$2"

      shift 2
      ;;
    --output=*)
      ## Handle --arg=value syntax
      OUTFILE="${1#*=}"

      shift
      ;;
    -a | --all)
      ALL=true

      shift
      ;;
    --list-managers)
      list_managers

      exit 0
      ;;
    -h | --help)
      usage

      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*)
      errexit "unknown option: $1"
      ;;
    *)
      errexit "unexpected argument: $1"
      ;;
  esac
done

[[ $# -eq 0 ]] || errexit "unexpected argument: $1"

## Parse format value
case "$FORMAT" in
  text | json | cyclonedx)
    ## Valid value detected
    ;;
  *)
    errexit "invalid format: '$FORMAT' (expected text, json, or cyclonedx)"
    ;;
esac

[[ -z "$OUTFILE" || "$OUTFILE" != */* || -w "${OUTFILE%/*}" ]] ||
  errexit "cannot write to: $OUTFILE"

## Detect program/package manager is installed
has() {
  command -v "$1" &> /dev/null
}

has jq || {
  echo "jq is required" >&2
  exit 1
}

## Create temporary paths
RECORDS="$(mktemp)"
STATUS="$(mktemp)"
## Remove temporary paths on exit
trap 'rm -f "$RECORDS" "$STATUS"' EXIT

##############
# Collectors #
##############

## TSV columns: name, version, source, detail, flag, sha256

## Gather packages installed with dnf
collect_dnf() {
  local t0 t name evr repo flag
  declare -A itime

  t0="$(rpm -q --qf '%{INSTALLTIME}' filesystem 2> /dev/null)"
  t0="${t0:-0}"

  while IFS=$'\t' read -r name t; do itime[$name]="$t"; done \
    < <(rpm -qa --qf '%{NAME}\t%{INSTALLTIME}\n' 2> /dev/null)

  dnf repoquery --userinstalled --qf '%{name}\t%{evr}\t%{from_repo}\n' 2> /dev/null |
    sort -u |
    while IFS=$'\t' read -r name evr repo; do
      [[ -n "$name" ]] || continue

      flag=late

      ((${itime[$name]:-0} - t0 < 3600)) && flag=early

      printf '%s\t%s\t%s\t\t%s\n' "$name" "$evr" "$repo" "$flag"
    done
}

## Gather packages installed with apt
collect_apt() {
  apt-mark showmanual 2> /dev/null | xargs -r dpkg-query -W -f='${Package}\t${Version}\t\t\n' 2> /dev/null | sort
}

## Gather packages installed with pacman on ark
collect_pacman() {
  pacman -Qe 2> /dev/null | awk '{print $1 "\t" $2}'
}

## Gather packages installed with homebrew
collect_brew_formulae() {
  brew leaves 2> /dev/null | xargs -r brew list --formula --versions 2> /dev/null | awk '{print $1 "\t" $NF}'
}

## Gather configured homebrew casks
collect_brew_casks() {
  brew list --cask --versions 2> /dev/null | awk '{print $1 "\t" $NF}'
}

## Gather installed flatpaks
collect_flatpak() {
  flatpak list --app --columns=application,version,origin,name 2> /dev/null
}

## Gather installed snaps
collect_snap() {
  snap list 2> /dev/null | awk 'NR>1 {print $1 "\t" $2 "\t" $5 "\t" $4}'
}

## Gather packages installed with Rust's Cargo package manager
collect_cargo() {
  cargo install --list 2> /dev/null | awk '
    /^[^[:space:]]/ {
      v=$2; sub(/:$/, "", v); src=""
      if (match($0, /\(.*\)/)) src=substr($0, RSTART+1, RLENGTH-2)
      print $1 "\t" v "\t" src
    }'
}

## Gather packages installed with go
collect_go() {
  local dir f

  dir="$(go env GOBIN 2> /dev/null)"

  if [[ -z "$dir" ]]; then
    dir="$(go env GOPATH 2> /dev/null)"
    dir="${dir%%:*}/bin"
  fi

  [[ -d "$dir" ]] || return 0

  for f in "$dir"/*; do
    [[ -f "$f" && -x "$f" ]] || continue

    ## source = module, detail = main package path
    go version -m "$f" 2> /dev/null | awk -v n="$(basename "$f")" '
      $1=="path" {p=$2}
      $1=="mod"  {m=$2; v=$3}
      END { if (p) print n "\t" v "\t" m "\t" p }'
  done
}

## Gather packages installed with Python's pipx
collect_pipx() {
  pipx list --json 2> /dev/null | jq -r '
    .venvs | to_entries[] |
    [.key, (.value.metadata.main_package.package_version // ""),
     (.value.metadata.main_package.package_or_url // "")] | @tsv'
}

## Gather tools installed by uv
collect_uv_tools() {
  uv tool list 2> /dev/null | awk '/^[^-[:space:]]/ {print $1 "\t" $2}'
}

## Gather Python versions managed by uv
collect_uv_python() {
  uv python list --only-installed --output-format json 2> /dev/null | jq -r '
    .[] | select((.path // "") | test("/uv/python/")) |
    ["python", .version, (.path // ""), (.implementation // "")] | @tsv'
}

## Gather tools installed with mise
collect_mise() {
  mise ls --json 2> /dev/null | jq -r '
    to_entries[] | .key as $t | .value[] |
    [$t, (.version // ""), (.source.path? // ""), (.requested_version // ""),
     (if .active then "active" else "inactive" end)] | @tsv'
}

## Gather packages and tools installed with npm
collect_npm() {
  npm ls -g --depth=0 --json 2> /dev/null | jq -r '
    (.dependencies // {}) | to_entries[] | [.key, (.value.version // "")] | @tsv'
}

## Gather packages and tools installed with pnpm
collect_pnpm() {
  pnpm ls -g --depth=0 --json 2> /dev/null | jq -r '
    .[] | (.dependencies // {}) | to_entries[] | [.key, (.value.version // "")] | @tsv'
}

## Discover and gather binaries in common paths, like ~/bin, /usr/local/bin, etc
collect_manual() {
  local dir real f seen=" " sha

  for dir in "$HOME/.local/bin" "$HOME/bin" /usr/local/bin /opt/bin; do
    [[ -d "$dir" ]] || continue

    real="$(readlink -f "$dir")"
    [[ "$seen" == *" $real "* ]] && continue

    seen+="$real "

    find "$dir" -maxdepth 1 \( -type f -o -type l \) -executable -print0 2> /dev/null |
      sort -z |
      while IFS= read -r -d '' f; do
        sha="$(sha256sum -- "$f" 2> /dev/null | cut -d' ' -f1)"
        printf '%s\t\t%s\t%s\t\t%s\n' "$(basename "$f")" "$dir" \
          "$([[ -L "$f" ]] && readlink "$f")" "$sha"
      done
  done
}

##########
# Runner #
##########

## Convert TSV lines on stdin into NDJSON (one JSON object per line).
to_ndjson() {
  jq -Rc --arg m "$1" '
    def n: if . == null or . == "" then null else . end;
    split("\t") | select((.[0] // "") != "") |
    {manager: $m, name: .[0], version: (.[1] | n), source: (.[2] | n),
     detail: (.[3] | n), flag: (.[4] | n), sha: (.[5] | n)}'
}

run_collector() {
  local id="$1" cmd="$2" fn="$3"

  ## Not selected: skip silently
  if ((${#SELECTED[@]} > 0)) && [[ -z "${SELECTED[$id]+x}" ]]; then
    return 0
  fi

  if has "$cmd"; then
    "$fn" | to_ndjson "$id" >> "$RECORDS"
    jq -nc --arg m "$id" '{manager:$m, status:"collected"}' >> "$STATUS"
  else
    ((${#SELECTED[@]} > 0)) && echo "$PROG: warning: '$cmd' requested but not installed" >&2
    jq -nc --arg m "$id" --arg c "$cmd" \
      '{manager:$m, status:"skipped", reason:"\($c) not installed"}' >> "$STATUS"
  fi
}

## Run all collectors
collect_all() {
  run_collector dnf dnf collect_dnf
  run_collector apt apt-mark collect_apt
  run_collector pacman pacman collect_pacman
  run_collector brew_formulae brew collect_brew_formulae
  run_collector brew_casks brew collect_brew_casks
  run_collector flatpak flatpak collect_flatpak
  run_collector snap snap collect_snap
  run_collector cargo cargo collect_cargo
  run_collector go go collect_go
  run_collector pipx pipx collect_pipx
  run_collector uv_tools uv collect_uv_tools
  run_collector uv_python uv collect_uv_python
  run_collector npm_global npm collect_npm
  run_collector pnpm_global pnpm collect_pnpm
  run_collector mise mise collect_mise
  run_collector manual_bins find collect_manual
}

###############
# JQ Programs #
###############

## Turns the raw per-collector records ($r, from RECORDS) into the final inventory JSON.
#  Normalizes names, hides noise, classifies each package as application/library/base,
#  groups installs of the same name across managers, and attaches a summary.
#
# Inputs (--arg/--argjson):
#   $r records, $s collector statuses, $base dnf baseline names,
#   $al name aliases, $owned/$noise/$libre regexes, $showall (-a),
#   $distro_id/$distro_ver, $host/$user/$ts metadata.
read -r -d '' JQ_BUILD << 'JQ' || true
def norm: if .manager == "mise"
          then .name |= (sub("^[a-z0-9_-]+:"; "") | sub("^.*/"; ""))
          else . end;

def suppressed:
  .manager == "manual_bins"
  and (((.detail // "") | test($owned)) or (.name | test($noise)));

def mkpurl:
  .manager as $mg
  | ((.version // "")
     | (if $mg == "go" then . else sub("^v"; "") end)
     | gsub(":"; "%3A")) as $v
  | (if   .manager == "dnf" then "pkg:rpm/\($distro_id)/\(.name)"
     elif .manager == "uv_tools" or .manager == "pipx" then "pkg:pypi/\(.name | ascii_downcase)"
     elif .manager == "npm_global" or .manager == "pnpm_global" then "pkg:npm/\(.name)"
     elif .manager == "cargo" then "pkg:cargo/\(.name)"
     elif .manager == "go" and .source then "pkg:golang/\(.source)"
     else "pkg:generic/\(.name)" end)
    + (if $v != "" then "@\($v)" else "" end)
    + (if .manager == "dnf" then "?distro=\($distro_id)-\($distro_ver)" else "" end);

($base | split("\n") | map(select(. != "")) | reduce .[] as $n ({}; .[$n] = true)) as $bl
| [ $r[] | norm | .name |= ($al[.] // .) ] as $recs
| [ $recs[] | select(suppressed) ] as $sup
| [ $recs[] | select(suppressed | not)
    | . + { kind:
        (if .manager != "dnf" then "application"
         elif $bl[.name] then "base"
         elif .flag == "early" then "base"
         elif ((.name | test($libre)) and ((.source // "") | IN("baseos","appstream","crb","")))
           then "library"
         else "application" end) } ] as $kept
| ($kept | group_by(.name) | map(
    (unique_by([.manager, .version, .source, .detail])) as $g
    | ([$kept[] | select(.name == $g[0].name) | .kind] | unique) as $k
    | {
        name: $g[0].name,
        kind: (if ($k | index("application")) != null then "application"
               elif ($k | index("library")) != null then "library"
               else "base" end),
        installs: [ $g[]
                    | {manager, version, source, target: .detail,
                       active: (.flag != "inactive"), sha256: .sha, purl: mkpurl}
                    | with_entries(select(.value != null)) ]
      }
    | .managers = ([.installs[].manager] | unique)
    | .duplicate = ((.managers | length) > 1)
    | .versions = ([.installs[] | select(.active) | .version // empty] | unique)
    | .inactive_versions = ([.installs[] | select(.active | not) | .version // empty] | unique)
  )) as $all
| ($all | map(select($showall or .kind == "application"))) as $vis
| {
    generated_at: $ts, host: $host, user: $user,
    skipped: [ $s[] | select(.status == "skipped") | .manager ],
    summary: {
      components: ($vis | length),
      installs: ([$vis[].installs[]] | length),
      hidden: {
        base:    ($all | map(select(.kind == "base"    and ($showall | not))) | length),
        library: ($all | map(select(.kind == "library" and ($showall | not))) | length)
      },
      by_manager: ([$vis[].installs[].manager] | group_by(.) | map({key: .[0], value: length}) | from_entries),
      multi_manager: ($vis | map(select(.duplicate)) | length),
      inactive_installs: ([$vis[].installs[] | select(.active | not)] | length),
      suppressed_manual: ($sup | length)
    },
    components: $vis
  }
JQ

## Converts the inventory JSON from JQ_BUILD into a CycloneDX 1.5 SBOM.
#  The host machine is the top-level (device) component. Needs $uuid.
read -r -d '' JQ_CDX << 'JQ' || true
{
  bomFormat: "CycloneDX", specVersion: "1.5",
  serialNumber: "urn:uuid:\($uuid)", version: 1,
  metadata: {timestamp: .generated_at,
             component: {type: "device", name: .host, "bom-ref": "host:\(.host)"}},
  components: [
    .components[] as $c | $c.installs[] |
    ({type: (if $c.kind == "library" then "library" else "application" end),
      "bom-ref": ([.manager, $c.name, (.version // ""), (.source // "")] | join(":")),
      name: $c.name}
     + (if .version then {version: .version} else {} end)
     + {purl: .purl}
     + (if .sha256 then {hashes: [{alg: "SHA-256", content: .sha256}]} else {} end)
     + {properties:
         ([{name: "inventory:manager", value: .manager}]
          + (if .source then [{name: "inventory:source", value: .source}] else [] end)
          + (if .target then [{name: "inventory:target", value: .target}] else [] end)
          + (if .active then [] else [{name: "inventory:status", value: "inactive"}] end))})
  ]
}
JQ

## Renders inventory JSON as human-readable, tab-separated text.
#  Run with `jq -r`. Output is piped through `column -t` for alignment when available.
#
#  Output: a header and summary, the component table, then sections for tools
#  installed via multiple managers, inactive versions (cleanup candidates),
#  and unmanaged binaries.
read -r -d '' JQ_TEXT << 'JQ' || true
def row:
  "\(.name)\t\(.managers | join("+"))\t\((.versions | join(", ")) as $v | if $v == "" then "-" else $v end)";
"Software inventory — \(.user)@\(.host) — \(.generated_at)",
"\(.summary.components) components, \(.summary.installs) installs (hidden: \(.summary.hidden.base) base, \(.summary.hidden.library) library; suppressed \(.summary.suppressed_manual) owned/noise binaries)",
"By manager: " + (.summary.by_manager | to_entries | map("\(.key)=\(.value)") | join(", ")),
(if (.skipped | length) > 0 then "Skipped (not installed): " + (.skipped | join(", ")) else empty end),
"",
"## Components",
"NAME\tSOURCES\tVERSIONS",
(.components[] | row),
"",
"## Installed via multiple managers",
"NAME\tINSTALLS",
(.components[] | select(.duplicate)
  | "\(.name)\t" + ([.installs[] | "\(.manager):\(.version // "-")"] | join("  "))),
"",
"## Inactive versions (cleanup candidates)",
"NAME\tVERSIONS",
(.components[] | select((.inactive_versions | length) > 0)
  | "\(.name)\t\(.inactive_versions | join(", "))"),
"",
"## Unmanaged binaries",
"NAME\tDIR\tTARGET",
(.components[] as $c | $c.installs[] | select(.manager == "manual_bins")
  | "\($c.name)\t\(.source)\t\(.target // "-")")
JQ

###########################
# Build and Render Report #
###########################

## Build JSON report
build_json() {
  local distro_id distro_ver aliases="{\"awscli\":\"aws\"}" base_arg=/dev/null

  ## Read the distro ID (e.g. "fedora") from /etc/os-release
  distro_id="$(
    . /etc/os-release 2> /dev/null
    echo "${ID:-linux}"
  )"

  ## Detect OS version (e.g. "44"); empty if unavailable.
  #   e.g. ?distro=fedora-44.
  distro_ver="$(
    . /etc/os-release 2> /dev/null
    echo "${VERSION_ID:-}"
  )"

  ## If the user has an aliases file, merge it over the defaults.
  [[ -f "$ALIAS_FILE" ]] && aliases="$(jq -c --argjson d "$aliases" '$d + .' "$ALIAS_FILE")"
  ## Use the baseline file if it exists; otherwise keep /dev/null (empty).
  [[ -f "$BASELINE_FILE" ]] && base_arg="$BASELINE_FILE"

  ## Run the JQ_BUILD program. -n means no stdin input; all data is passed in
  #  as variables that the program reads as $name.
  #    --arg      passes a string
  #    --argjson  passes parsed JSON (booleans, objects)
  #    --rawfile  passes a file's contents as one string
  #    --slurpfile passes a file's JSON values as an array
  jq -n \
    --arg host "$(hostname)" --arg user "${USER:-$(id -un)}" --arg ts "$(date -u +%FT%TZ)" \
    --arg distro_id "$distro_id" --arg distro_ver "$distro_ver" \
    --arg owned '(/uv/tools/|/uv/python/|/node_modules/|/mise/|/Cellar/|/\.linuxbrew/)' \
    --arg noise '(\.so(\.[0-9]+)*$|^(NOTICE|LICENSE|README)|\.(txt|md|json|xml)$)' \
    --arg libre '(-(libs|common|data|filesystem|fonts|langpacks?.*)$|^lib|^python3-|^hunspell|^google-noto|^langpacks-)' \
    --argjson showall "$ALL" --argjson al "$aliases" \
    --rawfile base "$base_arg" \
    --slurpfile r "$RECORDS" --slurpfile s "$STATUS" \
    "$JQ_BUILD"
}

main() {
  echo
  echo "Generating SBOM from available package managers"
  echo

  collect_all

  local json

  json="$(build_json)" || {
    echo "failed to build inventory" >&2
    exit 1
  }

  case "$FORMAT" in
    json)
      printf '%s\n' "$json"
      ;;
    cyclonedx)
      printf '%s\n' "$json" | jq --arg uuid "$(cat /proc/sys/kernel/random/uuid 2> /dev/null || uuidgen)" "$JQ_CDX"
      ;;
    text)
      if has column; then
        printf '%s\n' "$json" | jq -r "$JQ_TEXT" | column -t -s $'\t'
      else
        printf '%s\n' "$json" | jq -r "$JQ_TEXT"
      fi
      ;;
  esac
}

## Run
if [[ -n "$OUTFILE" ]]; then
  main | tee "$OUTFILE"
else
  main
fi
