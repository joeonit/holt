---
description: Review a holt worker's result (report, diff, done-test) and recommend merge or a fix list
argument-hint: <task id, e.g. t03>
allowed-tools: Bash(holt:*), Bash(git diff:*), Bash(git log:*), Bash(git show:*)
---

Review holt task $ARGUMENTS as the lead:
1. `holt result $ARGUMENTS`, then read the diff it prints the command for.
2. `holt verify $ARGUMENTS`.
3. Use the holt-reviewer subagent on the diff against the task's brief (`holt task brief $ARGUMENTS`).
4. Recommend: merge, or one numbered fix list I can send with `holt send`. Don't merge yourself.
