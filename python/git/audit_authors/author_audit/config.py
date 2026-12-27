from __future__ import annotations

import os
from pathlib import Path
import sys

import yaml

OUTPUT_MODES = ("timestamped", "overwrite", "merged")

__all__ = ["load_config"]


def load_config(path: str) -> dict:
    path = Path(str(path)).expanduser()

    if not path.is_file():
        sys.exit(f"Config file not found: {path}")

    with path.open() as f:
        cfg = yaml.safe_load(f) or {}

    for section in ("audit", "output"):
        if section not in cfg:
            sys.exit(f"Config is missing the '{section}' section: {path}")

    if not cfg["audit"].get("allowed_authors"):
        sys.exit("audit.allowed_authors must contain at least one entry")

    cfg.setdefault("provider", "github")
    cfg.setdefault("urls", {}).setdefault("tokens", {})

    gh = cfg.setdefault("github", {})
    gh.setdefault("api_url", "https://api.github.com")
    gh.setdefault("git_host", "https://github.com/")
    gh.setdefault("token_env", "GITHUB_TOKEN")
    gh.setdefault("per_page", 100)
    gh.setdefault("visibility", "all")
    gh.setdefault("affiliation", ["owner", "collaborator", "organization_member"])
    gh.setdefault("exclude", [])

    cfg["audit"].setdefault("case_sensitive_name", False)
    cfg["audit"].setdefault("case_sensitive_email", False)

    out = cfg["output"]
    out.setdefault("directory", "reports")
    out.setdefault("filename", "author-audit.json")
    out.setdefault("mode", "timestamped")
    out.setdefault("per_repo", True)
    out.setdefault("repo_path", "{provider}/{owner}/{repo}")

    csv_cfg = out.setdefault("csv", {})
    csv_cfg.setdefault("enabled", False)
    csv_cfg.setdefault("filename", "author-audit-identities.csv")
    csv_cfg.setdefault("path", None)

    if out["mode"] not in OUTPUT_MODES:
        sys.exit(f"Unknown output.mode: {out['mode']} (expected one of {OUTPUT_MODES})")

    if out["per_repo"] and out["mode"] == "merged":
        sys.exit("output.mode 'merged' requires output.per_repo: false")

    cache = cfg.setdefault("cache", {})
    cache.setdefault("enabled", True)
    cache.setdefault("path", ".cache/audit.sqlite")
    cache.setdefault("repo_list_ttl", 3600)

    git = cfg.setdefault("git", {})
    git.setdefault("timeout", 900)          # seconds per clone; 0 or null = no limit
    git.setdefault("partial_clone", True)   # --filter=blob:none

    scan = cfg.setdefault("scan", {})
    scan.setdefault("workers", 4)    # parallel clones; 1 = sequential

    return cfg


def get_token(cfg: dict) -> str:
    var = cfg["github"]["token_env"]
    token = os.environ.get(var)

    if not token:
        sys.exit(f"Environment variable {var} is not set")

    return token


def apply_cli_overrides(cfg: dict, args) -> dict:
    if args.output:
        out = Path(args.output)
        cfg["output"]["directory"] = str(out.parent)
        cfg["output"]["filename"] = out.name
        cfg["output"]["mode"] = "overwrite"
        cfg["output"]["per_repo"] = False

    if args.csv is not None:
        cfg["output"]["csv"]["enabled"] = True

        if args.csv != "auto":
            cfg["output"]["csv"]["path"] = args.csv

    if args.no_cache:
        cfg["cache"]["enabled"] = False

    cfg["cache"]["refresh"] = args.refresh

    return cfg
