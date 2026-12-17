#!/usr/bin/env python3
import argparse
import copy
import fcntl
import json
import os
import re
import subprocess
import sys
import time

POLL_START = 20.0
POLL_MAX = 60.0
QUIET_AFTER = 600.0
QUIET_POLL_MAX = 300.0
MAX_LIFE = 24 * 60 * 60
SILENT_STOP = 3 * 24 * 60 * 60
ERROR_CAP = 300.0
ERROR_LIMIT = 8

SECRET_RE = re.compile(
    r"\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,})\b"
)
URL_RE = re.compile(r"^https?://github\.com/([^/]+)/([^/]+)/pull/(\d+)(?:[/?#].*)?$")

FAILED_CONCLUSIONS = {
    "failure",
    "timed_out",
    "cancelled",
    "action_required",
    "startup_failure",
    "stale",
}


class GhError(Exception):
    pass


def redact(value):
    if isinstance(value, str):
        return SECRET_RE.sub("[redacted]", value)
    if isinstance(value, list):
        return [redact(item) for item in value]
    if isinstance(value, dict):
        return {key: redact(item) for key, item in value.items()}
    return value


def run_gh(args):
    command = os.environ.get("BABYSIT_GH", "gh")
    try:
        proc = subprocess.run(
            [command, *args], capture_output=True, text=True, check=False
        )
    except OSError as error:
        raise GhError(f"cannot run {command}: {error}") from error
    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout or "").strip()
        detail = redact(detail.splitlines()[-1] if detail else "")
        raise GhError(detail or f"gh exited {proc.returncode}")
    return proc.stdout


def gh_json(args):
    output = run_gh(args)
    try:
        return json.loads(output)
    except ValueError as error:
        raise GhError(f"invalid JSON from gh: {error}") from error


def api_get(path):
    return gh_json(["api", path])


def api_list(path):
    pages = gh_json(["api", "--paginate", "--slurp", path])
    if not isinstance(pages, list):
        return []
    items = []
    for page in pages:
        if isinstance(page, list):
            items.extend(page)
    return items


def api_keyed(path, key):
    pages = gh_json(["api", "--paginate", "--slurp", path])
    if not isinstance(pages, list):
        return []
    items = []
    for page in pages:
        if isinstance(page, dict):
            items.extend(page.get(key, []))
    return items


def repo_from_cwd():
    return gh_json(["repo", "view", "--json", "nameWithOwner"])["nameWithOwner"]


def pr_url_from_cwd():
    return gh_json(["pr", "view", "--json", "url"])["url"]


def resolve_target(target, repo):
    if target is None:
        target = pr_url_from_cwd()
    match = URL_RE.match(target.strip())
    if match:
        return f"{match.group(1)}/{match.group(2)}", int(match.group(3))
    hash_match = re.match(r"^([^/#\s]+/[^/#\s]+)#(\d+)$", target.strip())
    if hash_match:
        return hash_match.group(1), int(hash_match.group(2))
    if target.strip().isdigit():
        return repo or repo_from_cwd(), int(target.strip())
    raise SystemExit(f"babysit: unsupported PR target: {target}")


def local_commit(sha):
    if not sha:
        return False
    proc = subprocess.run(
        ["git", "cat-file", "-e", f"{sha}^{{commit}}"],
        capture_output=True,
        text=True,
        check=False,
    )
    return proc.returncode == 0


def commit_info(repo, sha):
    try:
        data = api_get(f"repos/{repo}/commits/{sha}")
    except GhError:
        return {}
    message = (data.get("commit", {}).get("message") or "").splitlines()
    author = data.get("author") or {}
    return {
        "author": author.get("login"),
        "name": data.get("commit", {}).get("author", {}).get("name"),
        "message": message[0] if message else None,
    }


def comment_event(kind, item):
    user = item.get("user") or {}
    event = {
        "type": "comment",
        "kind": kind,
        "id": item.get("id"),
        "author": user.get("login"),
        "association": item.get("author_association"),
        "body": item.get("body"),
        "url": item.get("html_url"),
        "createdAt": item.get("created_at") or item.get("submitted_at"),
    }
    if kind == "review_comment":
        event["path"] = item.get("path")
        event["line"] = item.get("line") or item.get("original_line")
        event["inReplyTo"] = item.get("in_reply_to_id")
    return event


def review_event(item):
    user = item.get("user") or {}
    return {
        "type": "review",
        "id": item.get("id"),
        "author": user.get("login"),
        "association": item.get("author_association"),
        "state": item.get("state"),
        "body": item.get("body"),
        "url": item.get("html_url"),
        "submittedAt": item.get("submitted_at"),
    }


def check_failed_event(run, sha):
    app = run.get("app") or {}
    return {
        "type": "check_failed",
        "kind": "check_run",
        "id": run.get("id"),
        "name": run.get("name"),
        "conclusion": run.get("conclusion"),
        "app": app.get("slug"),
        "url": run.get("details_url") or run.get("html_url"),
        "sha": sha,
    }


def commit_status_failed_event(status, sha):
    return {
        "type": "check_failed",
        "kind": "commit_status",
        "name": status.get("context"),
        "conclusion": status.get("state"),
        "description": status.get("description"),
        "url": status.get("target_url"),
        "sha": sha,
    }


def bucket_for_run(run):
    conclusion = (run.get("conclusion") or "").lower()
    if run.get("status") != "completed":
        return None
    if conclusion == "success":
        return "success"
    if conclusion == "skipped":
        return "skipped"
    if conclusion == "neutral":
        return "neutral"
    if conclusion == "cancelled":
        return "cancelled"
    if conclusion in FAILED_CONCLUSIONS:
        return "failure"
    return "other"


def bucket_for_status(status):
    state = (status.get("state") or "").lower()
    if state == "success":
        return "success"
    if state in ("failure", "error"):
        return "failure"
    if state == "pending":
        return None
    return "other"


def apply_snapshot(state, repo, number, emit):
    events = []
    pr = api_get(f"repos/{repo}/pulls/{number}")
    new_state = "merged" if pr.get("merged") else str(pr.get("state", "")).lower()
    old_state = state.get("state")
    if emit and old_state is not None and new_state != old_state:
        if new_state == "merged":
            merged_by = (pr.get("merged_by") or {}).get("login")
            events.append({"type": "merged", "mergedBy": merged_by})
        elif new_state == "closed":
            events.append({"type": "closed"})
    state["state"] = new_state
    state["prTitle"] = pr.get("title")
    state["base"] = (pr.get("base") or {}).get("ref")
    state["baseSha"] = (pr.get("base") or {}).get("sha")

    raw_mergeable = pr.get("mergeable_state") or "unknown"
    if raw_mergeable == "unknown":
        mergeable_state = state.get("mergeableState") or "unknown"
    else:
        mergeable_state = raw_mergeable
    conflicting = mergeable_state in ("dirty", "conflicting")
    was_conflicting = bool(state.get("conflicting"))
    if emit and new_state == "open" and conflicting and not was_conflicting:
        events.append(
            {
                "type": "conflict",
                "mergeableState": mergeable_state,
                "base": state.get("base"),
            }
        )
    state["mergeableState"] = mergeable_state
    state["conflicting"] = conflicting and new_state == "open"

    head = (pr.get("head") or {}).get("sha")
    old_head = state.get("head")
    if old_head and head and head != old_head:
        own_push = local_commit(head)
        if emit and not own_push:
            info = commit_info(repo, head)
            events.append(
                {
                    "type": "push",
                    "old": old_head,
                    "new": head,
                    "author": info.get("author") or info.get("name"),
                    "message": info.get("message"),
                    "url": f"https://github.com/{repo}/commit/{head}",
                }
            )
        state["head"] = head
        state["checks"] = {}
        state["statuses"] = {}
        state["checksSummaryEmitted"] = False
    elif head:
        state["head"] = head

    if head:
        runs = api_keyed(
            f"repos/{repo}/commits/{head}/check-runs?per_page=100", "check_runs"
        )
        seen_checks = state.get("checks") or {}
        next_checks = {}
        saw_change = False
        counts = {
            "total": 0,
            "success": 0,
            "failure": 0,
            "skipped": 0,
            "neutral": 0,
            "cancelled": 0,
            "other": 0,
        }
        any_active = False
        for run in runs:
            key = str(run.get("id"))
            status = run.get("status")
            conclusion = run.get("conclusion") or ""
            signature = f"{status}:{conclusion}"
            old_signature = seen_checks.get(key)
            next_checks[key] = signature
            if old_signature != signature:
                saw_change = True
            bucket = bucket_for_run(run)
            counts["total"] += 1
            if bucket is None:
                any_active = True
            else:
                counts[bucket] += 1
                if (
                    emit
                    and bucket in ("failure", "cancelled")
                    and old_signature != signature
                ):
                    events.append(check_failed_event(run, head))
        state["checks"] = next_checks

        combined = api_get(f"repos/{repo}/commits/{head}/status")
        statuses = combined.get("statuses") or []
        seen_statuses = state.get("statuses") or {}
        next_statuses = {}
        for status in statuses:
            context = str(status.get("context"))
            state_value = status.get("state") or ""
            signature = (
                f"{state_value}:{status.get('target_url') or ''}:"
                f"{status.get('description') or ''}"
            )
            old_signature = seen_statuses.get(context)
            next_statuses[context] = signature
            if old_signature != signature:
                saw_change = True
            bucket = bucket_for_status(status)
            counts["total"] += 1
            if bucket is None:
                any_active = True
            else:
                counts[bucket] += 1
                if emit and bucket == "failure" and old_signature != signature:
                    events.append(commit_status_failed_event(status, head))
        state["statuses"] = next_statuses

        if emit:
            if counts["total"] > 0 and not any_active:
                if not state.get("checksSummaryEmitted") or saw_change:
                    events.append({"type": "checks", "sha": head, "counts": counts})
                    state["checksSummaryEmitted"] = True
            elif any_active:
                state["checksSummaryEmitted"] = False
        elif counts["total"] > 0 and not any_active:
            state["checksSummaryEmitted"] = True
        else:
            state["checksSummaryEmitted"] = False

    issue_comments = api_list(
        f"repos/{repo}/issues/{number}/comments?per_page=100"
    )
    issue_cursor = int(state.get("issueCommentCursor") or 0)
    for item in sorted(issue_comments, key=lambda value: value.get("id", 0)):
        if item.get("id", 0) > issue_cursor:
            if emit:
                events.append(comment_event("issue", item))
            issue_cursor = max(issue_cursor, item.get("id", 0))
    state["issueCommentCursor"] = issue_cursor

    review_comments = api_list(
        f"repos/{repo}/pulls/{number}/comments?per_page=100"
    )
    review_comment_cursor = int(state.get("reviewCommentCursor") or 0)
    for item in sorted(review_comments, key=lambda value: value.get("id", 0)):
        if item.get("id", 0) > review_comment_cursor:
            if emit:
                events.append(comment_event("review_comment", item))
            review_comment_cursor = max(review_comment_cursor, item.get("id", 0))
    state["reviewCommentCursor"] = review_comment_cursor

    reviews = api_list(f"repos/{repo}/pulls/{number}/reviews?per_page=100")
    review_cursor = int(state.get("reviewCursor") or 0)
    for item in sorted(reviews, key=lambda value: value.get("id", 0)):
        if item.get("id", 0) > review_cursor:
            if emit:
                events.append(review_event(item))
            review_cursor = max(review_cursor, item.get("id", 0))
    state["reviewCursor"] = review_cursor
    state["counts"] = {
        "issueComments": len(issue_comments),
        "reviewComments": len(review_comments),
        "reviews": len(reviews),
    }

    return events, pr


def baseline_summary(state):
    checks = state.get("checks") or {}
    return {
        "type": "baseline",
        "repo": state["repo"],
        "pr": state["pr"],
        "state": state["state"],
        "title": state.get("prTitle"),
        "base": state.get("base"),
        "head": state.get("head"),
        "mergeableState": state.get("mergeableState"),
        "counts": {
            **(state.get("counts") or {}),
            "checkRuns": len(checks),
            "statuses": len(state.get("statuses") or {}),
        },
    }


def state_dir_path():
    configured = os.environ.get("BABYSIT_STATE_DIR")
    if configured:
        return os.path.expanduser(configured)
    base = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    return os.path.join(base, "babysit")


def save_state(path, state):
    tmp = f"{path}.tmp.{os.getpid()}"
    with open(tmp, "w", encoding="utf-8") as handle:
        json.dump(state, handle, indent=2, sort_keys=True)
        handle.write("\n")
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)


def print_event(event):
    print(json.dumps(redact(event), ensure_ascii=False), flush=True)


def rate_limit_delay(message, remaining):
    if "rate limit" not in message.lower():
        return None
    try:
        data = api_get("rate_limit")
        core = (data.get("resources") or {}).get("core") or {}
        reset = float(core.get("reset") or 0)
        wait = max(1.0, reset - time.time() + 2.0)
        return min(wait, max(1.0, remaining))
    except GhError:
        return min(300.0, max(1.0, remaining))


def emit_life_event(state, args):
    now = time.time()
    silent = now - float(state.get("lastActivity") or now)
    if silent >= args.silent_stop:
        print_event(
            {
                "type": "silent",
                "silentSeconds": round(silent),
                "thresholdSeconds": args.silent_stop,
            }
        )
    else:
        print_event(
            {
                "type": "timeout",
                "maxLifeSeconds": args.max_life,
                "silentSeconds": round(silent),
            }
        )


def main():
    parser = argparse.ArgumentParser(description="Watch one pull request.")
    parser.add_argument("target", nargs="?", help="PR number or URL")
    parser.add_argument("--repo", help="owner/name when target is a number")
    parser.add_argument("--state-dir", help="state directory outside the repository")
    parser.add_argument("--init", action="store_true", help="record baseline and exit")
    parser.add_argument("--once", action="store_true", help="poll once and exit")
    parser.add_argument("--max-life", type=float, default=MAX_LIFE, help="seconds")
    parser.add_argument("--poll-start", type=float, default=POLL_START, help="seconds")
    parser.add_argument("--poll-max", type=float, default=POLL_MAX, help="seconds")
    parser.add_argument(
        "--quiet-after", type=float, default=QUIET_AFTER, help="seconds"
    )
    parser.add_argument(
        "--quiet-poll-max", type=float, default=QUIET_POLL_MAX, help="seconds"
    )
    parser.add_argument(
        "--silent-stop", type=float, default=SILENT_STOP, help="seconds"
    )
    args = parser.parse_args()

    repo, number = resolve_target(args.target, args.repo)
    directory = (
        os.path.expanduser(args.state_dir) if args.state_dir else state_dir_path()
    )
    os.makedirs(directory, mode=0o700, exist_ok=True)
    slug = repo.replace("/", "__")
    state_path = os.path.join(directory, f"{slug}__pr-{number}.json")
    lock_path = os.path.join(directory, f"{slug}__pr-{number}.lock")
    lock_fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(lock_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print_event({"type": "error", "message": "another watcher is active"})
        return 3

    loaded = None
    if os.path.exists(state_path):
        with open(state_path, "r", encoding="utf-8") as handle:
            loaded = json.load(handle)

    if args.init or loaded is None:
        state = loaded if loaded is not None and args.init else {
            "repo": repo,
            "pr": number,
        }
        apply_snapshot(state, repo, number, False)
        state["lastActivity"] = time.time()
        save_state(state_path, state)
        if args.init:
            print_event(baseline_summary(state))
            return 0
        if state.get("state") in ("merged", "closed"):
            print_event({"type": state["state"], "baseline": True})
            return 0
        if args.once:
            return 0
    else:
        state = loaded

    deadline = time.monotonic() + max(1.0, args.max_life)
    poll_interval = max(0.05, args.poll_start)
    poll_max = max(poll_interval, args.poll_max)
    quiet_poll_max = max(poll_max, args.quiet_poll_max)
    consecutive_errors = 0

    while True:
        try:
            snapshot = copy.deepcopy(state)
            events, _ = apply_snapshot(snapshot, repo, number, True)
            state = snapshot
            consecutive_errors = 0
        except GhError as error:
            consecutive_errors += 1
            message = str(error)
            remaining = deadline - time.monotonic()
            if consecutive_errors >= ERROR_LIMIT:
                print_event(
                    {
                        "type": "error",
                        "message": message,
                        "consecutiveErrors": consecutive_errors,
                    }
                )
                return 2
            delay = rate_limit_delay(message, remaining)
            if delay is None:
                delay = min(
                    ERROR_CAP,
                    max(1.0, args.poll_start) * (2 ** (consecutive_errors - 1)),
                )
            if remaining <= delay:
                time.sleep(max(0.0, remaining))
                emit_life_event(state, args)
                return 0
            time.sleep(delay)
            continue

        if events:
            state["lastActivity"] = time.time()
            for event in events:
                print_event(event)
            save_state(state_path, state)
            return 0

        save_state(state_path, state)
        if args.once:
            return 0

        remaining = deadline - time.monotonic()
        if remaining <= 0:
            emit_life_event(state, args)
            return 0
        quiet_for = time.time() - float(state.get("lastActivity") or time.time())
        cap = quiet_poll_max if quiet_for >= args.quiet_after else poll_max
        delay = min(poll_interval, remaining)
        time.sleep(max(0.0, delay))
        poll_interval = min(cap, poll_interval * 1.5)
        if time.monotonic() >= deadline:
            emit_life_event(state, args)
            return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except GhError as error:
        print_event({"type": "error", "message": str(error)})
        sys.exit(2)
