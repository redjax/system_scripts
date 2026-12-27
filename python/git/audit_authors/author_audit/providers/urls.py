from __future__ import annotations

import hashlib
import logging
import os
from pathlib import Path
import re
import subprocess
from urllib.parse import urlsplit

from author_audit import gitops

log = logging.getLogger(__name__)

__all__ = ["parse_repo_url", "UrlProvider"]

_SCP_RE = re.compile(r"^(?:(?P<user>[^@/\s]+)@)?(?P<host>[^:/\s]+):(?!//)(?P<path>.+)$")
_INLINE_COMMENT = re.compile(r"\s+#.*$")


def parse_repo_url(url: str) -> tuple[str, str, str]:
    """Return (host, owner, name) for ssh/scp-style/http(s) git URLs."""
    url = url.strip()

    if "://" in url:
        u = urlsplit(url)

        if u.scheme not in ("http", "https", "ssh", "git"):
            raise ValueError(f"unsupported scheme: {u.scheme}")

        host, path = u.hostname, u.path

    else:
        m = _SCP_RE.match(url)

        if not m:
            raise ValueError("not a recognizable git URL")

        host, path = m["host"], m["path"]

    path = path.strip("/")

    if path.endswith(".git"):
        path = path[:-4]

    parts = [p for p in path.split("/") if p]

    if not host or len(parts) < 2:
        raise ValueError("expected host and owner/repo path")

    return host.lower(), "/".join(parts[:-1]), parts[-1]


class UrlProvider:
    def __init__(self, cfg: dict, urls_file: Path):
        self.cfg = cfg.get("urls", {})
        self.urls_file = urls_file

    ## Discovery
    def list_repositories(self, cache, only=None) -> list[dict]:
        repos, seen = [], set()

        for lineno, raw in enumerate(self.urls_file.read_text().splitlines(), 1):
            line = raw.strip()

            if not line or line.startswith("#"):
                continue

            line = _INLINE_COMMENT.sub("", line).strip()

            try:
                host, owner, name = parse_repo_url(line)
            except ValueError as e:
                log.error("%s:%d: skipping %r (%s)", self.urls_file, lineno, line, e)
                continue

            full_name = f"{host}/{owner}/{name}"

            if full_name.casefold() in seen:
                continue

            seen.add(full_name.casefold())

            if only and not any(
                n.casefold() in full_name.casefold() or n.casefold() in line.casefold()
                for n in only
            ):
                continue

            repo = {
                "full_name": full_name,
                "clone_url": line,
                "private": None,  # unknown without a host API
                "provider": host,
                "owner": owner,
                "name": name,
                "version": None,
            }

            if cache.enabled:
                repo["version"] = self._version(repo)

            repos.append(repo)

        return repos

    def _version(self, repo: dict) -> str | None:
        """Hash of `git ls-remote` output: changes whenever any ref moves."""
        try:
            out = subprocess.run(
                ["git", "ls-remote", repo["clone_url"]],
                env=self.git_env(repo),
                check=True,
                capture_output=True,
                text=True,
                timeout=60,
            ).stdout

        except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as e:
            log.debug("ls-remote failed for %s: %s", repo["full_name"], e)

            return None

        return hashlib.sha256(out.encode()).hexdigest()

    ## Auth
    def git_env(self, repository: dict | None = None) -> dict:
        if not repository or not repository["clone_url"].startswith(
            ("http://", "https://")
        ):
            return gitops.base_env()

        conf = self.cfg.get("tokens", {}).get(repository["provider"])
        token = os.environ.get(conf["env"]) if conf else None

        if not token:
            return gitops.base_env()

        u = urlsplit(repository["clone_url"])
        base = f"{u.scheme}://{u.hostname}{':' + str(u.port) if u.port else ''}/"

        return gitops.auth_env(base, conf.get("username", "git"), token)
