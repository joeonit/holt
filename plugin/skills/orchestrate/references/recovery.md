# When things go wrong

| Symptom | What to do |
|---|---|
| `holt merge` says the merge conflicts | It was undone. `holt send tN "rebase on <branch> and resolve conflicts; keep both behaviours"`, wait, merge again. Or merge by hand and `holt task set tN status merged`. |
| Worker left uncommitted files | `holt send tN "commit all your work"`. |
| Status `lost` | The worker's process vanished (reboot, sleep, kill). `holt logs tN` shows how far it got; `holt send tN "continue"` resumes the conversation if it has one, else re-spawn. |
| Status `failed` | `holt logs tN`. Often a missing tool, a bad model name, or a sign-in that expired (`holt doctor`). |
| Status `limited` | The account hit its 5-hour or weekly limit. Tell the user. Resume after the reset (`holt usage` shows it) or re-spawn on an account the user picks. |
| A machine is unreachable | `holt machines`. Asleep, off, or off the tailnet. Its jobs keep running if it is only unreachable; `holt wait` resumes once it is back. |
| `holt spawn` refuses: account near limit | Ask the user which account to use instead, or `--force` if they insist. |
| `holt spawn` refuses: machine full | Wait for a worker to finish, or ask the user to raise its slots in `~/.config/holt/machines`. |
| Worker edited files outside its scope | `holt result` lists them. Decide: accept, or `holt send tN "revert changes to X"`. |
| The user wants to take over a worker | `holt attach tN` (when it is idle) opens the worker's conversation interactively on its account and machine. |
