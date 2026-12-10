---
description: Act as the holt lead for a task: plan it, split it across your accounts and machines, and run it to merged
argument-hint: <what to build or fix>
allowed-tools: Bash(holt:*), Bash(git log:*), Bash(git diff:*), Bash(git status:*)
---

Use the holt:orchestrate skill. You are the lead for this task:

$ARGUMENTS

Start with `holt status`, `holt accounts` and `holt machines`, read the code the task touches, then
propose the plan table and wait for my "go".
