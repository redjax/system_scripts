from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor, as_completed
import logging
from pathlib import Path
import tempfile
from typing import Iterator, NamedTuple

from . import gitops
from .identities import summarize_identities

log = logging.getLogger(__name__)


class ScanOutcome(NamedTuple):
    repository: dict
    result: dict | None = None
    error: Exception | None = None
    cached: bool = False


def fetch_history(repository, cfg, provider):
    """Clone and parse one repository. Safe to run in a worker thread."""
    log.info("Cloning %s", repository["full_name"])

    with tempfile.TemporaryDirectory(prefix="author-audit-") as tmp:
        path = Path(tmp) / "repository.git"

        gitops.clone_mirror(
            repository["clone_url"],
            path,
            provider.git_env(repository),
            timeout=cfg["git"]["timeout"],
            partial=cfg["git"]["partial_clone"],
        )

        return gitops.get_refs(path), gitops.get_commits(path)


def build_result(repository, cfg, refs, commits) -> dict:
    """Turn refs and commits into the per-repository result."""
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
        "repository": repository["full_name"],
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


def _outcome(repository, cfg, refs, commits, cached: bool) -> ScanOutcome:
    try:
        result = build_result(repository, cfg, refs, commits)
    except Exception as error:
        return ScanOutcome(repository, error=error)

    return ScanOutcome(repository, result=result, cached=cached)


def _fetch_all(pending, cfg, provider, workers: int):
    """Yield (repository, (refs, commits), error) as each clone finishes."""
    if workers <= 1 or len(pending) <= 1:
        for repository in pending:
            try:
                history = fetch_history(repository, cfg, provider)
            except Exception as error:
                yield repository, None, error
                continue

            yield repository, history, None

        return

    pool = ThreadPoolExecutor(
        max_workers=min(workers, len(pending)), thread_name_prefix="scan"
    )

    try:
        futures = {pool.submit(fetch_history, r, cfg, provider): r for r in pending}

        for future in as_completed(futures):
            try:
                history = future.result()
            except Exception as error:
                yield futures[future], None, error
                continue

            yield futures[future], history, None
    finally:
        pool.shutdown(wait=False, cancel_futures=True)


def scan_repositories(
    repositories, cfg, provider, cache, workers: int = 1
) -> Iterator[ScanOutcome]:
    """Yield one ScanOutcome per repository, in completion order.

    Cached scans are yielded first. Cache access stays in the calling thread.
    """
    pending = []

    for repository in repositories:
        cached = cache.get_scan(repository["full_name"], repository.get("version"))

        if cached:
            yield _outcome(repository, cfg, cached["refs"], cached["commits"], True)
        else:
            pending.append(repository)

    for repository, history, error in _fetch_all(pending, cfg, provider, workers):
        if error is not None:
            yield ScanOutcome(repository, error=error)
            continue

        refs, commits = history
        cache.put_scan(
            repository["full_name"],
            repository.get("version"),
            {"refs": refs, "commits": commits},
        )

        yield _outcome(repository, cfg, refs, commits, False)
