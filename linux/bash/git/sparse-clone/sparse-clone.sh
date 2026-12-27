#!/usr/bin/env bash
set -euo pipefail

############################################################################################
# Guided sparse clones of git repositories.                                                #
#                                                                                          #
# Wraps the git partial-clone + sparse-checkout flow, prompting for any missing inputs.    #
#                                                                                          #
# Turns this series of commands...                                                         #
#   git clone --no-checkout --filter=blob:none --sparse -b BRANCH REPO DEST                #
#   git -C DEST sparse-checkout set path1 path2/path3 path2/path4/path5                    #
#   git -C DEST checkout BRANCH                                                            #
#                                                                                          #
# ...into a series of prompts, with automation around the steps in between.                #
#                                                                                          #
# Run this script with -h or --help to see usage instructions.                             #
############################################################################################

PROG="${0##*/}"
REPO=""
DESTINATION=""
BRANCH=""
SPARSE_PATHS=()
CREATED_DESTINATION=0

## Remove a partially created clone if the script fails after creating it
cleanup() {
  local status=$?
  if [[ $status -ne 0 && $CREATED_DESTINATION -eq 1 && -n "$DESTINATION" ]]; then
    echo "[ERROR] Failed; removing partial clone: $DESTINATION" >&2
    rm -rf -- "$DESTINATION"
  fi
}
trap cleanup EXIT

errexit() {
  echo "[ERROR] $*" >&2
  exit 1
}

usage() {
  cat << EOF
Usage:
  ${PROG} [OPTIONS]

Options:
  -r, --repo         URL     Git repository URL
  -d, --destination  DIR     Local clone destination (default: repository name)
  -b, --branch       BRANCH  Branch to check out (default: the remote's default branch)
  -p, --path         PATH    Sparse checkout directory (repeatable)
  -h, --help                 Display this help message

Examples:
  ${PROG} \\
    -r git@github.com:user/repo.git \\
    -d my-repo -b main \\
    -p path1 \\
    -p path2/path3

  ## Script will prompt for destination, branch, and path(s) to check out
  ${PROG} -r git@github.com:user/repo.git
EOF
}

## Require a value after an option
require_arg() {
  [[ $2 -ge 2 ]] || errexit "Missing value for $1."
}

## Prompt only when stdin is a terminal
prompt() {
  [[ -t 0 ]] || errexit "$2 not provided and input is not a terminal."
  local reply
  read -r -p "$1" reply
  printf '%s' "$reply"
}

## Strip leading ./ and trailing slashes
normalize_path() {
  local p="$1"
  while [[ "$p" == ./* ]]; do p="${p#./}"; done
  while [[ "$p" == */ ]]; do p="${p%/}"; done
  printf '%s' "$p"
}

## Parse command-line arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    -r | --repo)
      require_arg "$1" $#
      REPO="$2"
      shift 2
      ;;
    -d | --destination)
      require_arg "$1" $#
      DESTINATION="$2"
      shift 2
      ;;
    -b | --branch)
      require_arg "$1" $#
      BRANCH="$2"
      shift 2
      ;;
    -p | --path)
      require_arg "$1" $#
      SPARSE_PATHS+=("$2")
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "[ERROR] Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

## Verify Git is installed
command -v git > /dev/null 2>&1 || errexit "Git is not installed."

## Repository URL
if [[ -z "$REPO" ]]; then
  REPO="$(prompt "Repository URL: " "Repository URL")"
fi
[[ -n "$REPO" ]] || errexit "Repository URL is required."

## Destination (defaults to the repository name)
if [[ -z "$DESTINATION" ]]; then
  default_dest="$(basename "${REPO%/}" .git)"
  DESTINATION="$(prompt "Local clone destination [${default_dest}]: " "Destination")"
  DESTINATION="${DESTINATION:-$default_dest}"
fi
[[ -n "$DESTINATION" ]] || errexit "Destination is required."

## Fail early if the destination exists
[[ ! -e "$DESTINATION" ]] || errexit "Destination already exists: $DESTINATION"

## Branch (blank means the remote's default branch)
if [[ -z "$BRANCH" ]]; then
  BRANCH="$(prompt "Branch [remote default]: " "Branch")"
fi

## Sparse paths: one per line, so paths may contain spaces
if [[ ${#SPARSE_PATHS[@]} -eq 0 ]]; then
  echo
  echo "Enter sparse checkout directories, one per line."
  echo "Press ENTER on an empty line when finished."

  while true; do
    path_input="$(prompt "Path: " "Sparse checkout paths")"
    [[ -z "$path_input" ]] && break
    SPARSE_PATHS+=("$path_input")
  done
fi

## Normalize paths and drop empties
NORMALIZED_PATHS=()
for p in "${SPARSE_PATHS[@]}"; do
  p="$(normalize_path "$p")"
  [[ -n "$p" ]] && NORMALIZED_PATHS+=("$p")
done
SPARSE_PATHS=("${NORMALIZED_PATHS[@]}")

[[ ${#SPARSE_PATHS[@]} -gt 0 ]] || errexit "At least one sparse checkout path is required."

## Display configuration
echo
echo "=================================="
echo " Sparse Git Clone Configuration"
echo "=================================="
echo "Repository:  $REPO"
echo "Destination: $DESTINATION"
echo "Branch:      ${BRANCH:-<remote default>}"
echo "Paths:"
printf '  - %s\n' "${SPARSE_PATHS[@]}"
echo "=================================="
echo

## Clone (partial + sparse, no checkout yet)
echo "[1/3] Cloning repository"

clone_args=(--no-checkout --filter=blob:none --sparse)
[[ -n "$BRANCH" ]] && clone_args+=(-b "$BRANCH")

CREATED_DESTINATION=1
git clone "${clone_args[@]}" -- "$REPO" "$DESTINATION"

## Resolve the branch name if none was given
if [[ -z "$BRANCH" ]]; then
  BRANCH="$(git -C "$DESTINATION" symbolic-ref --short HEAD)"
fi

echo

## Configure sparse checkout paths (read from stdin to be safe with odd names)
echo "[2/3] Configuring sparse checkout paths"

printf '%s\n' "${SPARSE_PATHS[@]}" | git -C "$DESTINATION" sparse-checkout set --cone --stdin

echo

## Check out the branch
echo "[3/3] Checking out branch: $BRANCH"

git -C "$DESTINATION" checkout "$BRANCH"

CREATED_DESTINATION=0

## Print summary
echo
echo "=================================="
echo " Sparse clone completed"
echo "=================================="
echo "Local path: $(cd "$DESTINATION" && pwd)"
echo "Branch:     $BRANCH"
echo "Paths:"
printf '  - %s\n' "${SPARSE_PATHS[@]}"
echo
