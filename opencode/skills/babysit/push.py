#!/usr/bin/env python3
import argparse
import json
import re
import subprocess
import sys

URL_RE = re.compile(r"^https?://github\.com/([^/]+)/([^/]+)/pull/(\d+)(?:[/?#].*)?$")


def gh_json(args):
    proc = subprocess.run(["gh", *args], capture_output=True, text=True, check=False)
    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout or "").strip().splitlines()
        raise SystemExit(f"babysit push: gh failed: {detail[-1] if detail else proc.returncode}")
    try:
        return json.loads(proc.stdout)
    except ValueError as error:
        raise SystemExit(f"babysit push: invalid JSON from gh: {error}") from error


def resolve_repo(target, repo_flag):
    if target is None:
        raise SystemExit("babysit push: give the PR URL or number")
    match = URL_RE.match(target.strip())
    if match:
        return f"{match.group(1)}/{match.group(2)}", target.strip()
    if not target.strip().isdigit():
        raise SystemExit(f"babysit push: unsupported PR target: {target}")
    repo = repo_flag or gh_json(["repo", "view", "--json", "nameWithOwner"])["nameWithOwner"]
    return repo, f"https://github.com/{repo}/pull/{target.strip()}"


def git(*args, capture=False):
    proc = subprocess.run(
        ["git", *args],
        capture_output=capture,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout or "").strip()
        raise SystemExit(f"babysit push: git {' '.join(args)} failed: {detail}")
    return proc.stdout.strip() if capture else ""


def main():
    parser = argparse.ArgumentParser(description="Push HEAD to the PR head branch.")
    parser.add_argument("target", help="PR number or URL")
    parser.add_argument("--repo", help="owner/name when target is a number")
    args = parser.parse_args()

    repo, url = resolve_repo(args.target, args.repo)
    origin_repo = gh_json(["repo", "view", "--json", "nameWithOwner"])["nameWithOwner"]
    if origin_repo != repo:
        raise SystemExit(f"babysit push: origin is {origin_repo}, PR repo is {repo}")

    push_url = git("remote", "get-url", "--push", "origin", capture=True)
    path = re.split(r"[/:]", push_url.removesuffix("/").removesuffix(".git"))[-2:]
    if "/".join(path).lower() != repo.lower():
        raise SystemExit(f"babysit push: origin pushes to {push_url}, PR repo is {repo}")

    pr = gh_json(
        [
            "pr",
            "view",
            url,
            "--json",
            "headRefName,headRefOid,baseRefName,isCrossRepository,headRepositoryOwner,headRepository",
        ]
    )
    head_branch = pr.get("headRefName") or ""
    base_branch = pr.get("baseRefName") or ""
    head_owner = ((pr.get("headRepositoryOwner") or {}).get("login") or "").lower()
    repo_owner, repo_name = repo.split("/", 1)
    head_repo = (pr.get("headRepository") or {}).get("name") or ""
    if (
        pr.get("isCrossRepository")
        or head_owner != repo_owner.lower()
        or (head_repo and head_repo.lower() != repo_name.lower())
    ):
        raise SystemExit("babysit push: fork PR: ask the owner before pushing")

    repo_view = gh_json(["repo", "view", repo, "--json", "defaultBranchRef"])
    default_branch = ((repo_view.get("defaultBranchRef") or {}).get("name") or "")
    protected = {value for value in (base_branch, default_branch, "main", "master") if value}
    if not head_branch or head_branch in protected or head_branch.startswith("-"):
        raise SystemExit(f"babysit push: refusing protected head branch {head_branch!r}")

    ref = f"refs/heads/{head_branch}"
    git("check-ref-format", ref)
    if git("rev-parse", "--is-inside-work-tree", capture=True) != "true":
        raise SystemExit("babysit push: run inside the PR worktree")
    git("cat-file", "-e", "HEAD^{commit}")
    subprocess.run(["git", "push", "origin", f"HEAD:{ref}"], check=True)
    print(f"pushed HEAD to {ref}")


if __name__ == "__main__":
    sys.exit(main())
