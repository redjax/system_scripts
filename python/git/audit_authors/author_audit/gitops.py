from __future__ import annotations

import base64
import os
import subprocess

################
# Environments #
################


def base_env() -> dict:
    """Non-interactive git environment (no password or ssh prompts)."""
    env = os.environ.copy()

    env["GIT_TERMINAL_PROMPT"] = "0"
    env.setdefault("GIT_SSH_COMMAND", "ssh -o BatchMode=yes")

    return env


def auth_env(base_url: str, username: str, token: str) -> dict:
    """base_env() plus an HTTP basic-auth header scoped to base_url."""
    env = base_env()

    base = base_url.rstrip("/") + "/"
    creds = base64.b64encode(f"{username}:{token}".encode()).decode()

    env.update(
        {
            "GIT_CONFIG_COUNT": "1",
            "GIT_CONFIG_KEY_0": f"http.{base}.extraheader",
            "GIT_CONFIG_VALUE_0": f"AUTHORIZATION: basic {creds}",
        }
    )

    return env


############
# Commands #
############


def run_git(args, cwd=None, env=None):
    return subprocess.run(
        ["git", *args], cwd=cwd, env=env, check=True, capture_output=True, text=True
    )


def clone_mirror(clone_url, destination, env):
    run_git(["clone", "--mirror", "--quiet", clone_url, str(destination)], env=env)


def get_refs(path):
    refs = run_git(
        ["for-each-ref", "--format=%(refname)"], cwd=path
    ).stdout.splitlines()

    branches = [r for r in refs if r.startswith("refs/heads/")]
    tags = [r for r in refs if r.startswith("refs/tags/")]
    other = [r for r in refs if r not in set(branches) | set(tags)]

    return {"branches": branches, "tags": tags, "other_refs": other}


def get_commits(path):
    fmt = "%H%x1f%an%x1f%ae%x1f%cn%x1f%ce%x1f%aI%x1f%cI"

    out = run_git(
        ["--no-pager", "log", "--all", "-z", f"--format={fmt}"], cwd=path
    ).stdout

    commits = []

    for record in out.split("\0"):
        if not record:
            continue

        f = record.split("\x1f")

        if len(f) != 7:
            raise ValueError(f"Unexpected commit record: {f}")

        sha, an, ae, cn, ce, ad, cd = f

        commits.append(
            {
                "sha": sha,
                "author": {"name": an, "email": ae, "date": ad},
                "committer": {"name": cn, "email": ce, "date": cd},
            }
        )

    return commits
