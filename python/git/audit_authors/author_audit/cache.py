from __future__ import annotations

import hashlib
import json
import logging
from pathlib import Path
import sqlite3
import time

log = logging.getLogger(__name__)


class Cache:
    """SQLite-backed HTTP response cache and per-repo scan cache."""

    def __init__(self, cfg: dict, token: str):
        c = cfg["cache"]
        self.enabled = c["enabled"]
        self.refresh = c.get("refresh", False)
        self.ttl = c["repo_list_ttl"]
        self.ns = hashlib.sha256(token.encode()).hexdigest()[:12]  # per-account keys

        if not self.enabled:
            return

        path = Path(c["path"])
        path.parent.mkdir(parents=True, exist_ok=True)
        self.db = sqlite3.connect(path)
        self.db.executescript(
            """
            CREATE TABLE IF NOT EXISTS http (
                key TEXT PRIMARY KEY, etag TEXT, body TEXT,
                next_url TEXT, fetched_at REAL);
            CREATE TABLE IF NOT EXISTS scans (
                repo TEXT PRIMARY KEY, version TEXT, data TEXT);
            """
        )

    ## HTTP layer
    def get_page(self, session, url, headers, params):
        key = f"{self.ns}|{url}|{json.dumps(params, sort_keys=True)}"
        row = None

        if self.enabled and not self.refresh:
            row = self.db.execute(
                "SELECT etag, body, next_url, fetched_at FROM http WHERE key=?", (key,)
            ).fetchone()

            if row and time.time() - row[3] < self.ttl:
                log.debug("cache hit (fresh): %s", url)

                return json.loads(row[1]), row[2]

        h = dict(headers)

        if row and row[0]:
            h["If-None-Match"] = row[0]

        r = session.get(url, headers=h, params=params, timeout=30)

        if r.status_code == 304 and row:
            log.debug("304 revalidated: %s", url)
            body, next_url = json.loads(row[1]), row[2]

        else:
            r.raise_for_status()

            body = r.json()
            next_url = r.links.get("next", {}).get("url")

            if self.enabled and r.headers.get("etag"):
                self.db.execute(
                    "INSERT OR REPLACE INTO http VALUES (?,?,?,?,?)",
                    (key, r.headers["etag"], json.dumps(body), next_url, time.time()),
                )

                self.db.commit()

                return body, next_url

        if self.enabled and row:  # bump timestamp after a 304
            self.db.execute(
                "UPDATE http SET fetched_at=? WHERE key=?", (time.time(), key)
            )

            self.db.commit()

        return body, next_url

    ## Per-repository scan layer
    def get_scan(self, repo, version):
        if not self.enabled or self.refresh or not version:
            return None

        row = self.db.execute(
            "SELECT version, data FROM scans WHERE repo=?", (repo,)
        ).fetchone()

        return json.loads(row[1]) if row and row[0] == version else None

    def put_scan(self, repo, version, data):
        if self.enabled and version:
            self.db.execute(
                "INSERT OR REPLACE INTO scans VALUES (?,?,?)",
                (repo, version, json.dumps(data)),
            )

            self.db.commit()

    def close(self):
        if self.enabled:
            self.db.close()
