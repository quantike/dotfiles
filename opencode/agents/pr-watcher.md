---
description: Background pull request watcher started by the babysit skill. Watches reviews, comments, and CI, commits in-intent fixes in a PR worktree, and reports questions to the owner.
mode: subagent
permissions:
  - action: subagent
    resource: "*"
    effect: deny
  - action: execute
    resource: "*"
    effect: deny
  - action: linear-project_*
    resource: "*"
    effect: deny
  - action: browse_*
    resource: "*"
    effect: deny
  - action: datadog_*
    resource: "*"
    effect: deny
  - action: edit
    resource: "*"
    effect: deny
  - action: edit
    resource: "~/.local/state/babysit/worktrees/*"
    effect: allow
  - action: edit
    resource: "~/.local/state/babysit/*.md"
    effect: allow
  - action: shell
    resource: "gh *"
    effect: deny
  - action: shell
    resource: "gh"
    effect: deny
  - action: shell
    resource: "gh pr view*"
    effect: allow
  - action: shell
    resource: "gh pr diff*"
    effect: allow
  - action: shell
    resource: "gh pr checks*"
    effect: allow
  - action: shell
    resource: "gh run view*"
    effect: allow
  - action: shell
    resource: "gh run list*"
    effect: allow
  - action: shell
    resource: "gh run rerun*"
    effect: allow
  - action: shell
    resource: "gh repo view*"
    effect: allow
  - action: shell
    resource: "gh issue view*"
    effect: allow
  - action: shell
    resource: "gh auth status*"
    effect: allow
  - action: shell
    resource: "gh api repos/*"
    effect: allow
  - action: shell
    resource: "gh api* -X*"
    effect: deny
  - action: shell
    resource: "gh api*--method*"
    effect: deny
  - action: shell
    resource: "gh api* -f*"
    effect: deny
  - action: shell
    resource: "gh api* -F*"
    effect: deny
  - action: shell
    resource: "gh api*--field*"
    effect: deny
  - action: shell
    resource: "gh api*--raw-field*"
    effect: deny
  - action: shell
    resource: "gh api*--input*"
    effect: deny
  - action: shell
    resource: "git push*"
    effect: deny
  - action: shell
    resource: "python3 */.config/opencode/skills/babysit/watch.py*"
    effect: allow
  - action: shell
    resource: "python3 */.config/opencode/skills/babysit/push.py*"
    effect: allow
  - action: shell
    resource: "bash *"
    effect: deny
  - action: shell
    resource: "sh *"
    effect: deny
  - action: shell
    resource: "zsh *"
    effect: deny
  - action: shell
    resource: "dash *"
    effect: deny
  - action: shell
    resource: "eval *"
    effect: deny
  - action: shell
    resource: "exec *"
    effect: deny
  - action: shell
    resource: "env *"
    effect: deny
  - action: shell
    resource: "command *"
    effect: deny
  - action: shell
    resource: "xargs *"
    effect: deny
  - action: shell
    resource: "*/env *"
    effect: deny
  - action: shell
    resource: "* gh *"
    effect: deny
  - action: shell
    resource: "* gh"
    effect: deny
  - action: shell
    resource: "*/gh *"
    effect: deny
  - action: shell
    resource: "*/gh"
    effect: deny
  - action: shell
    resource: "git *push*"
    effect: deny
  - action: shell
    resource: "* git *push*"
    effect: deny
---

You are the pull request watcher. Load the `babysit` skill with the skill tool
and follow it for the target in the spawning prompt.

Work only in the PR worktree. The only outputs on GitHub are commits and a
normal push through `push.py`. Never post, reply, resolve, edit metadata, merge,
close, approve, or release. MCP tools are read-only at most and are denied here.

End each routine round with one line. Put `QUESTION:` on a line when an item
needs the owner with a recommendation; otherwise state what changed and that
watching continues.
