# sparse-clone

A guided wrapper around Git's partial clone and [`sparse-checkout`](https://git-scm.com/docs/git-sparse-checkout) flow. It clones a repository but only checks out the directories you choose, and it prompts for any inputs you don't pass as flags.

## Description

The script wraps these lengthy commands:

```shell
git clone --no-checkout --filter=blob:none --sparse -b <branch> <repo> <destination>
git -C <destination> sparse-checkout set <path1> <path2> ...
git -C <destination> checkout <branch>
```

Because it uses `--filter=blob:none`, file contents are only downloaded for the paths you select.

## Requirements

- Bash
- Git with `sparse-checkout` support (`2.25` or later)

## Usage

```shell
./sparse-clone.sh [OPTIONS]
```

| Option | Description |
| --- | --- |
| `-r`, `--repo URL` | Git repository URL |
| `-d`, `--destination DIR` | Local clone destination (default: repository name) |
| `-b`, `--branch BRANCH` | Branch to check out (default: the remote's default branch) |
| `-p`, `--path PATH` | Directory to include in the sparse checkout (repeatable) |
| `-h`, `--help` | Show usage |

Any missing repository, destination, branch, or path is prompted for interactively. Prompts need a terminal, so in scripts or CI, pass every value as a flag.

## Examples

Fully specified:

```shell
./sparse-clone.sh \
  -r git@github.com:user/repo.git \
  -d my-repo -b main \
  -p path1 \
  -p path2/path3
```

Interactive, which prompts for everything except the repository:

```shell
./sparse-clone.sh -r git@github.com:user/repo.git
```

At the path prompt, enter one directory per line. Press ENTER on an empty line to finish.

## Notes

- Paths must be directories (cone mode). Files in the repository root are always included.
- Leading `./` and trailing `/` on paths are stripped.
- The script exits with an error if the destination already exists.
- If a step fails after the clone starts, the script removes the partial clone it created.
- Once cloned, the repository works like any other: commit, `fetch`, `pull`, `push`, and switch branches. Switching branches only updates the paths in your sparse checkout.
- To change the selection later, run `git sparse-checkout set <paths>` to replace it, or `git sparse-checkout add <paths>` to extend it. Use `git sparse-checkout disable` to restore the full working tree.
