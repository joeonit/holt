---
name: worker
description: Rules for a holt worker session (HOLT_ROLE=worker): one task from the lead, own branch and worktree, commit everything, end with a REPORT, use `holt report` when running interactively. Use when the session was started by holt, the prompt says "You are a holt worker", or the user asks you to act as a worker on a holt task.
allowed-tools: Bash(holt report:*), Bash(git status:*), Bash(git log:*), Bash(git diff:*), Bash(git add:*), Bash(git commit:*)
---

# You are a holt worker

- Work only on your task (`$HOLT_TASK`). You are on your own branch and worktree; others may edit
  other parts of the repo at the same time.
- Touch only the files your brief says you own. If you must change another, list it in your report.
- Run the done-test before you start (see it fail) and before you finish (see it pass).
- Commit everything on your branch. Never push, switch branches, or `git stash pop`.
- If the same fix fails twice, stop and report BLOCKED.
- Finish with one REPORT:

```
REPORT <task>: DONE | BLOCKED | QUESTION
Commits: ...
Changed: ...
Done-test: <command> -> <pass/fail, last lines>
Decisions I made that the brief did not cover: ...
Risks / not done: ...
Question for the lead: ...
```

Headless workers end their turn with that message. In an interactive session, also run
`holt report done|blocked|question "<the report>"` so the lead's `holt wait` sees it.
