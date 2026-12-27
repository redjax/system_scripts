# Invoke-SparseClone

A guided PowerShell wrapper around Git's partial clone and [`sparse-checkout`](https://git-scm.com/docs/git-sparse-checkout) flow. It clones a repository but only checks out the directories you choose, and it prompts for any inputs you don't pass as parameters.

## Description

The script wraps these lengthy commands:

```powershell
git clone --no-checkout --filter=blob:none --sparse -b <branch> <repo> <destination>
git -C <destination> sparse-checkout set <path1> <path2> ...
git -C <destination> checkout <branch>
```

Because it uses `--filter=blob:none`, file contents are only downloaded for the paths you select.

## Requirements

- PowerShell 5.1 or later (Windows PowerShell or PowerShell 7+ on Windows, macOS, or Linux)
- Git with `sparse-checkout` support (`2.25` or later)

## Usage

```powershell
.\Invoke-SparseClone.ps1 `
    [-Repository <string>] `
    [-Destination <string>] `
    [-Branch <string>] `
    [-SparsePath <string[]>] `
    [-WhatIf] `
    [-Verbose]
```

| Parameter | Description |
| --- | --- |
| `-Repository URL` | Git repository URL (aliases: `-Repo`, `-Url`) |
| `-Destination DIR` | Local clone destination (default: repository name; alias: `-Dest`) |
| `-Branch BRANCH` | Branch to check out (default: the remote's default branch) |
| `-SparsePath PATH[]` | One or more directories to include in the sparse checkout (alias: `-Path`) |
| `-WhatIf` | Show what would happen without cloning anything |
| `-Verbose` | Show each step and the Git commands being run |

Any missing repository, destination, branch, or path is prompted for interactively. Prompts need an interactive session, so in scheduled tasks or CI, pass every value as a parameter.

Built-in help is available with:

```powershell
Get-Help .\Invoke-SparseClone.ps1 -Full
```

## Examples

Fully specified:

```powershell
.\Invoke-SparseClone.ps1 `
  -Repository git@github.com:user/repo.git `
  -Destination my-repo -Branch main `
  -SparsePath path1, path2/path3
```

Interactive, which prompts for everything except the repository:

```powershell
.\Invoke-SparseClone.ps1 -Repository git@github.com:user/repo.git -Verbose
```

At the path prompt, enter one directory per line. Press ENTER on an empty line to finish.

Capture the result and move into the new clone:

```powershell
$clone = .\Invoke-SparseClone.ps1 -Repository git@github.com:user/repo.git -SparsePath path1
Set-Location $clone.Path
```

## Output

On success, the script returns an object with these properties:

- `Repository`: the repository URL
- `Path`: the full path to the new clone
- `Branch`: the branch that was checked out
- `SparsePath`: the directories included in the sparse checkout

## Notes

- Paths must be directories (cone mode). Files in the repository root are always included.
- Backslashes in paths are converted to `/`, and leading `./` and trailing `/` are stripped.
- The script stops with an error if the destination already exists.
- If a step fails after the clone starts, the script removes the partial clone it created.
- If script execution is blocked, run it with `powershell -ExecutionPolicy Bypass -File .\Invoke-SparseClone.ps1` or adjust your execution policy.
- Once cloned, the repository works like any other: commit, `fetch`, `pull`, `push`, and switch branches. Switching branches only updates the paths in your sparse checkout.
- To change the selection later, run `git sparse-checkout set <paths>` to replace it, or `git sparse-checkout add <paths>` to extend it. Use `git sparse-checkout disable` to restore the full working tree.
