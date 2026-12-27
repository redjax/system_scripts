# Git Author Audit

Python package/script for auditing the author and committer identities in Git repositories. It finds commits made under the wrong name or email, so you know
which repositories need a history rewrite.

The tool is read-only. It clones each repository as a temporary mirror, reads the history, and reports.

## Requirements

- Python 3.11+
- `git` on your PATH
- [uv](https://docs.astral.sh/uv/) (recommended) or a virtualenv with the
  dependencies from [`pyproject.toml`](./pyproject.toml) or [`requirements.txt`](./requirements.txt)
- For GitHub discovery: a personal access token with API read access, exported to the environment variable: `GITHUB_TOKEN`

## Quick start

```bash
export GITHUB_TOKEN=ghp_xxxxxxxx

uv run audit.py --list-repositories      # see what would be scanned
uv run audit.py --show-identities        # scan everything
```

Running from another directory:

```bash
uv run \
    --project /path/to/audit_authors \
    /path/to/audit_authors/audit.py \
    -c /path/to/audit_authors/config.yml \
    --show-identities \
    --csv
```

Relative paths in the config (`reports/`, `cache/`) resolve against the directory you run from.

## Usage

```bash
# Specific repositories (repeatable or comma-separated)
uv run audit.py -r owner/repo
uv run audit.py -r owner/repo1,owner/repo2

# Only show problems
uv run audit.py --unmatched-only --show-identities

# Scan a list of repository URLs
uv run audit.py --urls-file repos.txt

# CSV of identities, parallel clones, custom config
uv run audit.py --csv
uv run audit.py -j 8
uv run audit.py -c path/to/config.yml
```

### Repos.txt file

You can create a `repos.txt` with URL per line and pass it into the app with `--urls-file /path/to/repos.txt` to tell the scanner which URLs to check.

Example `repos.txt`:

```text
git@github.com:username/repo-name
https://gitlab.com/username/repo
ssh://git@codeberg.org/username/repo.git
```

## CLI Options

> [!NOTE]
> Run `uv run audit.py --help` for all options.

| Option | Purpose |
| --- | --- |
| `-c, --config` | Path to the YAML config |
| `-r, --repo` | Limit to specific repositories (or URL substrings with `--urls-file`) |
| `--urls-file` | Scan repository URLs from a file |
| `-j, --jobs` | Parallel clones (overrides `scan.workers`) |
| `--list-repositories` | List repositories without cloning |
| `--unmatched-only` | Report only identities outside the allowlist |
| `--identities-only` | Report identity statistics only |
| `--show-identities` | Print a table of identities found |
| `--csv [PATH]` | Write a CSV of identities |
| `-o, --output` | Write the report to an exact path |
| `--no-cache` / `--refresh` | Bypass the cache / ignore and rewrite it |
| `--show-config` | Print the effective configuration |
| `-v` / `-q` | Verbose / quiet logging |

## Configuration

Copy [`example.config.yml`](./example.config.yml) to `config.yml` and edit it. The main sections:

- `github`: API URL, token variable, visibility, affiliation, exclusions
- `urls.tokens`: per-host tokens for HTTPS URLs used with `--urls-file`
- `audit.allowed_authors`: name/email glob pairs that count as valid
- `git`: clone timeout and blobless (partial) clones
- `scan.workers`: number of parallel clones
- `output`: report directory, filename, mode, per-repository layout, CSV
- `cache`: SQLite cache path and repository-list TTL

Every author and committer identity must match at least one entry in `allowed_authors`. Patterns are globs; escape literal brackets, for example `renovate[[]bot]`. Run the app with `--show-config` to see the merged result.

## Output

By default each repository gets its own report:

```text
reports/<provider>/<owner>/<repo>/<timestamp>-author-audit.json
```

Set `output.per_repo: false` for one combined report. `output.mode` can be `timestamped`, `overwrite` or `merged` (merged requires `per_repo: false`).

Each report lists the allowed authors, ref coverage, every identity with commit counts, and the commits whose author or committer is not allowed.

Exit codes:
  - `0` success
  - `1` every repository failed
  - `130` interrupted (partial reports are still written).
