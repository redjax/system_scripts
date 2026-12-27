from __future__ import annotations

import fnmatch

######################
# Allowlist matching #
######################


def normalize(value: str, case_sensitive: bool) -> str:
    value = value.strip()

    return value if case_sensitive else value.casefold()


def matches_pattern(value: str, pattern: str, case_sensitive: bool) -> bool:
    return fnmatch.fnmatchcase(
        normalize(value, case_sensitive), normalize(pattern, case_sensitive)
    )


def is_allowed(audit_cfg: dict, name: str, email: str) -> bool:
    for rule in audit_cfg["allowed_authors"]:
        if matches_pattern(
            name, rule["name"], audit_cfg["case_sensitive_name"]
        ) and matches_pattern(email, rule["email"], audit_cfg["case_sensitive_email"]):
            return True

    return False


##################################
# Per-repository identity rollup #
##################################


def summarize_identities(commits: list[dict], audit_cfg: dict) -> list[dict]:
    """One entry per (role, name, email) with counts and date range."""
    from datetime import datetime

    allowed_memo: dict[tuple[str, str], bool] = {}
    agg: dict[tuple, dict] = {}

    for c in commits:
        for role in ("author", "committer"):
            p = c[role]
            ident = (p["name"], p["email"])

            if ident not in allowed_memo:
                allowed_memo[ident] = is_allowed(audit_cfg, *ident)

            when = datetime.fromisoformat(p["date"])
            key = (role, *ident)
            e = agg.get(key)

            if e is None:
                agg[key] = {
                    "role": role,
                    "name": p["name"],
                    "email": p["email"],
                    "allowed": allowed_memo[ident],
                    "commit_count": 1,
                    "first_commit_date": p["date"],
                    "last_commit_date": p["date"],
                    "latest_sha": c["sha"],
                    "_first": when,
                    "_last": when,
                }

                continue

            e["commit_count"] += 1

            if when < e["_first"]:
                e["_first"], e["first_commit_date"] = when, p["date"]

            if when > e["_last"]:
                e["_last"], e["last_commit_date"] = when, p["date"]
                e["latest_sha"] = c["sha"]

    out = []

    for e in agg.values():
        e.pop("_first")
        e.pop("_last")
        out.append(e)

    return sorted(
        out,
        key=lambda e: (
            e["allowed"],
            e["role"],
            e["name"].casefold(),
            e["email"].casefold(),
        ),
    )


###############################
# Cross-repository statistics #
###############################


class IdentityStatistics:
    """Merges per-repo identity rollups into global per-identity totals."""

    def __init__(self):
        self.identities: dict[tuple[str, str], dict] = {}

    def add_repository(self, result: dict) -> None:
        for ident in result["identities"]:
            key = (ident["name"], ident["email"])
            entry = self.identities.get(key)

            if entry is None:
                entry = self.identities[key] = {
                    "name": ident["name"],
                    "email": ident["email"],
                    "author_commits": 0,
                    "committer_commits": 0,
                    "repositories": set(),
                    "allowed": ident["allowed"],
                }

            entry[f"{ident['role']}_commits"] += ident["commit_count"]
            entry["repositories"].add(result["repository"])

    def report(self) -> list[dict]:
        results = []

        for ident in self.identities.values():
            item = dict(ident)
            item["repositories"] = sorted(item["repositories"])
            item["repository_count"] = len(item["repositories"])
            results.append(item)

        return sorted(
            results,
            key=lambda i: (i["allowed"], i["name"].casefold(), i["email"].casefold()),
        )
