from __future__ import annotations

import argparse
from datetime import datetime, timezone
import logging
from pathlib import Path
import sys

from author_audit.cache import Cache
from author_audit.config import apply_cli_overrides, get_token, load_config
from author_audit.identities import IdentityStatistics
from author_audit.providers import get_provider
from author_audit.report import (
    build_report,
    print_identities,
    write_csv,
    write_repo_report,
    write_report,
)
from author_audit.scanner import scan_repositories

import yaml

log = logging.getLogger(__name__)

__all__ = ["start_audit"]


class HelpFormatter(
    argparse.ArgumentDefaultsHelpFormatter, argparse.RawDescriptionHelpFormatter
):
    """Show option defaults and preserve the layout of the examples epilog."""


EXAMPLES = """\
examples:
  List what would be scanned without cloning:
    uv run audit.py --list-repositories

  Scan one or more GitHub repos:
    uv run audit.py -r username/repo-name
    uv run audit.py -r username/repo-name -r username/repo2-name
    uv run audit.py -r username/repo-name,username/repo2-name

  Scan everything your token can access, showing only problems:
    uv run audit.py --unmatched-only --show-identities

  Scan a list of repo URLs (ssh or https):
    uv run audit.py --urls-file repos.txt
    uv run audit.py --urls-file repos.txt -r gitlab.com/username

  Write one combined CSV of all identities found:
    uv run audit.py --csv
    uv run audit.py --csv out/identities.csv

  Use a different config, or write a single report to an exact path:
    uv run audit.py -c path/to/config.yml
    uv run audit.py -o out/report.json

  Skip or bypass the local cache while developing:
    uv run audit.py --no-cache
    uv run audit.py --refresh

  Inspect the merged configuration:
    uv run audit.py --show-config

  Scan with 8 parallel clones, or force sequential:
    uv run audit.py -j 8
    uv run audit.py -j 1

repos.txt format (one URL per line, # starts a comment):
  git@github.com:username/repo-name
  https://gitlab.com/username/repo
  ssh://git@codeberg.org/username/repo.git

environment:
  GITHUB_TOKEN    GitHub API/clone token (name set by github.token_env)
"""

def positive_int(value: str) -> int:
    number = int(value)

    if number < 1:
        raise argparse.ArgumentTypeError("must be 1 or greater")

    return number

def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="audit",
        description="Audit repositories for author and committer identities.",
        epilog=EXAMPLES,
        formatter_class=HelpFormatter,
    )

    p.add_argument(
        "-c", "--config", default="config.yml", help="Path to YAML configuration file"
    )

    p.add_argument(
        "--urls-file",
        metavar="FILE",
        help="Scan repository URLs loaded from the file",
    )

    p.add_argument(
        "-r",
        "--repo",
        action="append",
        dest="repositories",
        help=(
            "GitHub: owner/name. With --urls-file: only URLs containing this text. "
            "Repeatable or comma-separated."
        ),
    )

    p.add_argument(
        "--identities-only",
        action="store_true",
        help="Report identity statistics only",
    )

    p.add_argument(
        "--unmatched-only",
        action="store_true",
        help="Report only identities outside the allowlist",
    )

    p.add_argument(
        "--list-repositories",
        action="store_true",
        help="List repositories without cloning",
    )

    p.add_argument(
        "-o",
        "--output",
        help="Write the report to this exact path",
    )

    p.add_argument(
        "-v", "--verbose", action="store_true", help="Enable verbose logging"
    )

    p.add_argument(
        "-q", "--quiet", action="store_true", help="Suppress informational output"
    )

    p.add_argument(
        "--show-config",
        action="store_true",
        help="Display effective configuration and exit",
    )

    p.add_argument(
        "--no-cache", action="store_true", help="Disable the cache for this run"
    )

    p.add_argument(
        "--refresh", action="store_true", help="Ignore cached data and rewrite it"
    )

    p.add_argument(
        "--show-identities",
        action="store_true",
        help="Print a table of discovered author/committer identities",
    )

    p.add_argument(
        "--csv",
        nargs="?",
        const="auto",
        default=None,
        metavar="PATH",
        help="Write a CSV of identities per scanned repository",
    )

    p.add_argument(
        "-j",
        "--jobs",
        type=positive_int,
        metavar="N",
        help="Number of repositories to clone in parallel (config: scan.workers)",
    )

    return p


def parse_args(argv=None) -> argparse.Namespace:
    args = build_parser().parse_args(argv)

    if args.repositories:
        args.repositories = [
            r.strip()
            for item in args.repositories
            for r in item.split(",")
            if r.strip()
        ]

    return args


def setup_logging(verbose: bool, quiet: bool) -> None:
    if verbose:
        level = logging.DEBUG
    elif quiet:
        level = logging.WARNING
    else:
        level = logging.INFO

    logging.basicConfig(level=level, format="%(message)s", stream=sys.stderr)


def run_audit(args, cfg, provider, cache, started) -> int:
    """Discover, scan and report. Returns a process exit code."""
    per_repo = cfg["output"]["per_repo"]

    repositories = provider.list_repositories(cache, args.repositories)
    log.info("Repositories discovered: %d", len(repositories))

    if args.list_repositories:
        for r in repositories:
            print(f"{r['full_name']}{'  (private)' if r['private'] else ''}")

        return 0

    statistics = IdentityStatistics()
    results, errors, written = [], [], []
    interrupted = False
    total = len(repositories)
    workers = args.jobs or cfg["scan"]["workers"]
    done = 0

    if total > 1 and workers > 1:
        log.info("Scanning with up to %d parallel clones", workers)

    try:
        for outcome in scan_repositories(
            repositories, cfg, provider, cache, workers
        ):
            done += 1
            name = outcome.repository["full_name"]
            label = f"[{done}/{total}] {name}"

            if outcome.error is not None:
                log.error("%s: ERROR %s", label, outcome.error)
                errors.append({"repository": name, "error": str(outcome.error)})
                continue

            try:
                result = outcome.result
                statistics.add_repository(result)
                results.append(result)

                if per_repo and not (
                    args.unmatched_only and not result["unmatched_commit_count"]
                ):
                    path = write_repo_report(cfg, result, started)
                    written.append(path)
                    log.debug("  Report: %s", path)

                c = result["coverage"]

                log.info(
                    "%s%s  Branches: %d, Tags: %d, Commits: %d, Unmatched: %d",
                    label,
                    " (cached)" if outcome.cached else "",
                    c["branch_count"],
                    c["tag_count"],
                    c["unique_commits_inspected"],
                    result["unmatched_commit_count"],
                    )
            except Exception as error:
                log.error("%s: ERROR %s", label, error)
                errors.append({"repository": name, "error": str(error)})

    except KeyboardInterrupt:
        interrupted = True
        log.warning(
            "\nInterrupted after %d/%d repositories; writing partial results.",
            done,
            total,
        )

    results.sort(key=lambda r: r["repository"].casefold())
    errors.sort(key=lambda e: e["repository"].casefold())
    written.sort()

    report = build_report(
        cfg,
        repositories,
        results,
        errors,
        statistics,
        unmatched_only=args.unmatched_only,
        identities_only=args.identities_only,
    )

    if args.show_identities:
        print_identities(report["identities"])

    if cfg["output"]["csv"]["enabled"]:
        written.append(write_csv(cfg, results, started, args.unmatched_only))

    if not per_repo:
        written.append(write_report(cfg, report, now=started))

    s = report["summary"]

    log.info("\nAudit complete")
    log.info(
        "Repositories: %d | Identities: %d | Unmatched: %d | Errors: %d",
        s["repositories_scanned"],
        s["unique_identities"],
        s["unmatched_identities"],
        s["repositories_failed"],
    )

    log.info("Reports written: %d", len(written))

    for path in written:
        log.info("  %s", path)

    if interrupted:
        return 130

    return 1 if errors and not results else 0


def start_audit(argv=None) -> None:
    started = datetime.now(timezone.utc)
    args = parse_args(argv)

    setup_logging(args.verbose, args.quiet)

    cfg = apply_cli_overrides(load_config(args.config), args)

    urls_file = Path(args.urls_file).expanduser() if args.urls_file else None

    if urls_file is not None:
        if not urls_file.is_file():
            sys.exit(f"URL list not found: {urls_file}")

        cfg["provider"] = "urls"

    if args.show_config:
        print(yaml.safe_dump(cfg, sort_keys=False))

        return

    token = None if urls_file else get_token(cfg)
    provider = get_provider(cfg, token, urls_file)

    cache = Cache(cfg, token or "urls")

    try:
        code = run_audit(args, cfg, provider, cache, started)
    finally:
        cache.close()

    if code:
        sys.exit(code)


if __name__ == "__main__":
    start_audit()
