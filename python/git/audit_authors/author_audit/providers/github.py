from __future__ import annotations

from author_audit import gitops

import niquests

__all__ = ["GitHubProvider"]


class GitHubProvider:
    def __init__(self, cfg: dict, token: str):
        self.cfg = cfg["github"]
        self.token = token

    def _headers(self) -> dict:
        return {
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {self.token}",
            "X-GitHub-Api-Version": "2022-11-28",
        }

    @staticmethod
    def _normalize(repo: dict) -> dict:
        return {
            "full_name": repo["full_name"],
            "name": repo["name"],
            "owner": repo["owner"]["login"],
            "provider": "github",
            "clone_url": repo["clone_url"],
            "private": repo["private"],
            "version": repo.get("pushed_at"),
        }

    def list_repositories(self, cache, only=None) -> list[dict]:
        gh = self.cfg
        headers = self._headers()

        with niquests.Session() as session:
            if only:
                raw = []

                for name in only:
                    body, _ = cache.get_page(
                        session, f"{gh['api_url']}/repos/{name}", headers, None
                    )

                    raw.append(body)

                return [self._normalize(r) for r in raw]

            params = {
                "visibility": gh["visibility"],
                "affiliation": ",".join(gh["affiliation"]),
                "per_page": gh["per_page"],
            }

            url, raw = f"{gh['api_url']}/user/repos", []

            while url:
                batch, url = cache.get_page(session, url, headers, params)
                raw.extend(batch)
                params = None

        excluded = set(gh["exclude"])

        return [
            self._normalize(r)
            for r in raw
            if r["full_name"] not in excluded and r["name"] not in excluded
        ]

    def git_env(self, repository: dict | None = None) -> dict:
        return gitops.auth_env(self.cfg["git_host"], "x-access-token", self.token)
