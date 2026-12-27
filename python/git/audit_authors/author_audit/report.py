from __future__ import annotations

import csv
from datetime import datetime, timezone
import json
from pathlib import Path
import re

_UNSAFE = re.compile(r"[^A-Za-z0-9._-]")

CSV_COLUMNS = (
    "repository",
    "private",
    "role",
    "name",
    "email",
    "allowed",
    "commit_count",
    "first_commit_date",
    "last_commit_date",
    "latest_sha",
)


###########
# Helpers #
###########


def _output_path(directory: Path, filename: str, mode: str, now: datetime) -> Path:
    """Timestamped mode prefixes the filename; other modes use it as-is."""
    if mode == "timestamped":
        return directory / f"{now:%Y%m%d%H%M%S}-{filename}"

    return directory / filename


def write_json_atomic(path: Path, data) -> None:
    tmp = path.with_suffix(path.suffix + ".tmp")

    with tmp.open("w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")

    tmp.replace(path)


def _safe(part: str) -> str:
    """Make one path component filesystem-safe (no separators, no '..')."""
    return _UNSAFE.sub("_", part).strip(".") or "_"


def _csv_safe(value: str) -> str:
    """Stop spreadsheets from evaluating author-controlled text as formulas."""
    return "'" + value if value[:1] in ("=", "+", "-", "@", "\t", "\r") else value


#######################
# Report construction #
#######################


def build_report(
    cfg, repositories, results, errors, statistics, unmatched_only, identities_only
) -> dict:
    identity_report = statistics.report()
    unmatched_identities = [i for i in identity_report if not i["allowed"]]

    report = {
        "summary": {
            "repositories_discovered": len(repositories),
            "repositories_scanned": len(results),
            "repositories_failed": len(errors),
            "unique_identities": len(identity_report),
            "unmatched_identities": len(unmatched_identities),
            "total_unmatched_commits": sum(
                r["unmatched_commit_count"] for r in results
            ),
        },
        "allowed_authors": cfg["audit"]["allowed_authors"],
        "identities": unmatched_identities if unmatched_only else identity_report,
        "errors": errors,
    }

    if not identities_only:
        report["unmatched_identities"] = unmatched_identities
        report["repositories"] = (
            [r for r in results if r["unmatched_commit_count"]]
            if unmatched_only
            else results
        )

    return report


###########
# Writers #
###########


def write_report(cfg: dict, report: dict, now: datetime | None = None) -> Path:
    """Run-level report in the output root (used when per_repo is false)."""
    out = cfg["output"]
    out_dir = Path(out["directory"])
    out_dir.mkdir(parents=True, exist_ok=True)
    now = now or datetime.now(timezone.utc)
    path = _output_path(out_dir, out["filename"], out["mode"], now)

    if out["mode"] != "merged":
        write_json_atomic(path, report)

        return path

    history = {"runs": [], "repositories": {}, "identities": {}}

    if path.exists():
        try:
            with path.open(encoding="utf-8") as f:
                history = json.load(f)
        except json.JSONDecodeError:
            path.replace(path.with_suffix(path.suffix + ".corrupt"))

    stamp = now.isoformat(timespec="seconds")
    history["runs"].append({"timestamp": stamp, **report["summary"]})

    for repo in report.get("repositories", []):
        history["repositories"][repo["repository"]] = {**repo, "last_scanned": stamp}

    for ident in report["identities"]:
        history["identities"][f"{ident['name']} <{ident['email']}>"] = {
            **ident,
            "last_seen": stamp,
        }

    history["allowed_authors"] = report["allowed_authors"]

    write_json_atomic(path, history)

    return path


def repo_report_dir(cfg: dict, result: dict) -> Path:
    owner, _, repo = result["repository"].rpartition("/")

    rel = cfg["output"]["repo_path"].format(
        provider=_safe(result.get("provider") or cfg.get("provider", "github")),
        owner=_safe(result.get("owner") or owner or "_"),
        repo=_safe(result.get("name") or repo),
    )

    return Path(cfg["output"]["directory"]) / rel


def write_repo_report(cfg: dict, result: dict, now: datetime) -> Path:
    """Per-repo report (used when per_repo is true)."""
    out = cfg["output"]

    directory = repo_report_dir(cfg, result)
    directory.mkdir(parents=True, exist_ok=True)

    payload = {
        "scanned_at": now.isoformat(timespec="seconds"),
        "allowed_authors": cfg["audit"]["allowed_authors"],
        **result,
    }

    path = _output_path(directory, out["filename"], out["mode"], now)
    write_json_atomic(path, payload)

    return path


def write_csv(
    cfg: dict, results: list[dict], now: datetime, unmatched_only: bool = False
) -> Path:
    """One combined CSV of identities across every scanned repository."""
    csv_cfg = cfg["output"]["csv"]

    if csv_cfg.get("path"):
        path = Path(csv_cfg["path"]).expanduser()

    else:
        path = _output_path(
            Path(cfg["output"]["directory"]),
            csv_cfg["filename"],
            cfg["output"]["mode"],
            now,
        )

    path.parent.mkdir(parents=True, exist_ok=True)

    rows = [
        {"repository": r["repository"], "private": r["private"], **ident}
        for r in results
        for ident in r["identities"]
        if not (unmatched_only and ident["allowed"])
    ]

    rows.sort(
        key=lambda x: (
            x["allowed"],
            x["repository"].casefold(),
            x["role"],
            x["name"].casefold(),
            x["email"].casefold(),
        )
    )

    with path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=CSV_COLUMNS, extrasaction="ignore")
        writer.writeheader()

        for row in rows:
            row = dict(row)
            row["allowed"] = "yes" if row["allowed"] else "no"
            row["private"] = {True: "yes", False: "no"}.get(row["private"], "unknown")
            row["name"] = _csv_safe(row["name"])
            row["email"] = _csv_safe(row["email"])
            writer.writerow(row)

    return path


###################
# Terminal output #
###################


def print_identities(identities: list[dict]) -> None:
    """Print identities to stdout. Unmatched identities are marked with '!!'."""
    if not identities:
        print("No identities found.")

        return

    rows = [
        (
            "ok" if i["allowed"] else "!!",
            str(i["author_commits"]),
            str(i["committer_commits"]),
            str(i["repository_count"]),
            f"{i['name']} <{i['email']}>",
            ", ".join(i["repositories"]),
        )
        for i in identities
    ]

    headers = ("", "AUTHOR", "COMMITTER", "REPOS", "IDENTITY", "REPOSITORIES")

    widths = [max(len(h), *(len(r[n]) for r in rows)) for n, h in enumerate(headers)]
    widths[-1] = 0  # last column unpadded

    def fmt(row):
        return "  ".join(c.ljust(w) for c, w in zip(row, widths)).rstrip()

    print()
    print(fmt(headers))

    for row in rows:
        print(fmt(row))

    print()
