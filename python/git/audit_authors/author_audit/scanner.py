from __future__ import annotations

import logging
from pathlib import Path
import tempfile

from . import gitops
from .identities import summarize_identities

log = logging.getLogger(__name__)


def scan_repository(repository, cfg, provider, cache, label: str = "") -> dict:
    """Scan one normalized repository dict.

    Required keys: full_name, clone_url, version (change marker, may be None).
    Optional keys: private, provider, owner, name.
    """
    full_name = repository["full_name"]
    version = repository.get("version")

    cached = cache.get_scan(full_name, version)
    if cached:
        log.info("%sUsing cached scan for %s", label, full_name)
        refs, commits = cached["refs"], cached["commits"]

    else:
        log.info("%sScanning %s", label, full_name)

        with tempfile.TemporaryDirectory(prefix="author-audit-") as tmp:
            path = Path(tmp) / "repository.git"

            gitops.clone_mirror(
                repository["clone_url"],
                path,
                provider.git_env(repository),
                timeout=cfg["git"]["timeout"],
                partial=cfg["git"]["partial_clone"],
            )

            refs, commits = gitops.get_refs(path), gitops.get_commits(path)

        cache.put_scan(full_name, version, {"refs": refs, "commits": commits})

    identities = summarize_identities(commits, cfg["audit"])
    allowed = {(i["name"], i["email"]): i["allowed"] for i in identities}

    unmatched = []

    for c in commits:
        a, m = c["author"], c["committer"]
        a_ok = allowed[(a["name"], a["email"])]
        m_ok = allowed[(m["name"], m["email"])]

        if not (a_ok and m_ok):
            unmatched.append({**c, "author_allowed": a_ok, "committer_allowed": m_ok})

    return {
        "repository": full_name,
        "provider": repository.get("provider"),
        "owner": repository.get("owner"),
        "name": repository.get("name"),
        "private": repository.get("private"),
        "coverage": {
            "branch_count": len(refs["branches"]),
            "tag_count": len(refs["tags"]),
            "other_ref_count": len(refs["other_refs"]),
            "branches": refs["branches"],
            "tags": refs["tags"],
            "other_refs": refs["other_refs"],
            "unique_commits_inspected": len(commits),
        },
        "identities": identities,
        "unmatched_commit_count": len(unmatched),
        "unmatched_commits": unmatched,
    }
