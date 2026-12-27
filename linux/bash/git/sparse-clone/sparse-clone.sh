#!/usr/bin/env bash
set -euo pipefail

############################################################################################
# Guided sparse clones of git repositories.                                                #
#                                                                                          #
# Wraps the git sparse-checkout flow, prompting the user for any missing inputs.           #
#                                                                                          #
# For example, turns this series of commands...                                            #
#   git clone --no-checkout git@github.com:username/repo-name local_clone_path             #
#   cd local_clone_path                                                                    #
#   git sparse-checkout init --cone                                                        #
#   git sparse-checkout set path1 path2/path3 path2/path4/path5                            #
#   git checkout feat/branch-name (or main).                                               #
#                                                                                          #
# ...into a series of prompts for user inputs, and automation around the steps in between. #
#                                                                                          #
# Run this script with -h or --help to see usage instructions.                             #
############################################################################################

REPO=""
DESTINATION=""
BRANCH=""
SPARSE_PATHS=()

CWD="$(pwd)"
trap 'cd "${CWD}"' EXIT

usage() {
  cat << EOF
Usage:
  ${0##*/} [OPTIONS]

Options:
  -r, --repo         URL     Git repository URL
  -d, --destination  DIR     Local clone destination
  -b, --branch       BRANCH  Branch to check out (default: main)
  -p, --path         PATH    Sparse checkout path (repeatable)
  -h, --help                 Display this help message

Examples:
  ${0##*/} \\
    -r git@github.com:user/repo.git \\
    -d my-repo -b main \\
    -p path1 \\
    -p path2/path3

  ## Script will prompt for local directory and path(s) to checkout
  ${0##*/} -r git@github.com:user/repo.git
EOF
}

## Parse command-line arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    -r | --repo)
      [[ $# -ge 2 ]] || {
        echo "[ERROR] Missing repository URL." >&2
        exit 1
      }

      REPO="$2"
      shift 2
      ;;
    -d | --destination)
      [[ $# -ge 2 ]] || {
        echo "[ERROR] Missing destination." >&2
        exit 1
      }

      DESTINATION="$2"
      shift 2
      ;;
    -b | --branch)
      [[ $# -ge 2 ]] || {
        echo "[ERROR] Missing branch." >&2
        exit 1
      }

      BRANCH="$2"
      shift 2
      ;;
    -p | --path)
      [[ $# -ge 2 ]] || {
        echo "[ERROR] Missing sparse path." >&2
        exit 1
      }

      SPARSE_PATHS+=("$2")
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1"
      usage

      exit 1
      ;;
  esac
done

## Verify Git is installed
if ! command -v git &> /dev/null; then
  echo "[ERROR] Git is not installed." >&2
  exit 1
fi

## Prompt for missing repository URL
if [[ -z "$REPO" ]]; then
  read -r -p "Repository URL: " REPO
fi

if [[ -z "$REPO" ]]; then
  echo "[ERROR] Repository URL is required." >&2
  exit 1
fi

## Prompt for missing destination
if [[ -z "$DESTINATION" ]]; then
  read -r -p "Local clone destination: " DESTINATION
fi

if [[ -z "$DESTINATION" ]]; then
  echo "[ERROR] Destination is required." >&2
  exit 1
fi

## Prompt for missing branch
if [[ -z "$BRANCH" ]]; then
  read -r -p "Branch [main]: " BRANCH
  BRANCH="${BRANCH:-main}"
fi

## Prompt for sparse checkout paths if none were provided
if [[ ${#SPARSE_PATHS[@]} -eq 0 ]]; then
  echo
  echo "Enter sparse checkout paths."
  echo "You can enter multiple space-separated paths per line."
  echo "Press ENTER on an empty line when finished."

  while true; do
    read -r -p "Paths: " PATH_INPUT

    [[ -z "$PATH_INPUT" ]] && break

    ## Split space-separated paths into an array
    read -r -a INPUT_PATHS <<< "$PATH_INPUT"

    SPARSE_PATHS+=("${INPUT_PATHS[@]}")
  done
fi

## Require at least one sparse checkout path
if [[ ${#SPARSE_PATHS[@]} -eq 0 ]]; then
  echo "[ERROR] At least one sparse checkout path is required." >&2
  exit 1
fi

## Check destination
if [[ -e "$DESTINATION" ]]; then
  echo "[ERROR] Destination already exists: $DESTINATION"
  exit 1
fi

## Display configuration
echo
echo "=================================="
echo " Sparse Git Clone Configuration"
echo "=================================="
echo "Repository:  $REPO"
echo "Destination: $DESTINATION"
echo "Branch:      $BRANCH"
echo "Paths:"

printf '  - %s\n' "${SPARSE_PATHS[@]}"

echo "=================================="
echo

## Clone repository without checking out files
echo "[1/4] Cloning repository"

git clone --no-checkout "$REPO" "$DESTINATION"

cd "$DESTINATION"

echo

## Initialize sparse checkout
echo "[2/4] Initializing sparse checkout"

git sparse-checkout init --cone

echo

## Configure sparse checkout paths
echo "[3/4] Configuring sparse checkout paths"

git sparse-checkout set "${SPARSE_PATHS[@]}"

echo

## Check out requested branch
echo "[4/4] Checking out branch: $BRANCH"

git checkout "$BRANCH"

## Print summary
echo
echo "=================================="
echo " Sparse clone completed"
echo "=================================="
echo "Local path: $(pwd)"
echo "Branch:     $BRANCH"
echo "Paths:"
printf '  - %s\n' "${SPARSE_PATHS[@]}"
echo
