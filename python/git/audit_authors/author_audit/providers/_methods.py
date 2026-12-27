from __future__ import annotations

from pathlib import Path
import sys
from typing import Protocol

from author_audit.providers.urls import UrlProvider

__all__ = ["Provider", "get_provider"]


class Provider(Protocol):
    """Contract every host implementation satisfies.

    list_repositories() returns dicts with:
      full_name, clone_url, version
    and optionally: private, provider, owner, name.
    `version` changes whenever the repo's content changes
    (GitHub: pushed_at; URL list: hash of `git ls-remote`).
    """

    def list_repositories(self, cache, only: list[str] | None = None) -> list[dict]: ...

    def git_env(self, repository: dict | None = None) -> dict: ...


def get_provider(
    cfg: dict, token: str | None = None, urls_file: Path | None = None
) -> Provider:
    if urls_file is not None:
        return UrlProvider(cfg, urls_file)

    name = cfg.get("provider", "github")
    if name == "github":
        from .github import GitHubProvider

        return GitHubProvider(cfg, token)

    sys.exit(f"Unknown provider: {name}")
