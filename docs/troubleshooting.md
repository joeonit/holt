# Troubleshooting

Start with:

```bash
holt doctor
```

## Workers

| Symptom | Cause and fix |
|---|---|
| Task `failed` right away | `holt logs tNN`. Usually: the account isn't signed in on that machine (`holt account login`), a model name the CLI doesn't know (`--model`), or the CLI isn't installed there. |
| Task `lost` | The worker process vanished (reboot, sleep, `kill -9`). `holt logs tNN` shows how far it got; `holt send tNN "continue"` resumes the conversation. |
| Task `limited` | The account hit its 5-hour or weekly limit. `holt usage` shows when it resets. Resume then with `holt send tNN "continue"`, or spawn it again on another account **you** choose. |
| Task `input-required` | The worker asked something. `holt result tNN`, then `holt send tNN "answer"`. |
| "quiet 10m" in HoltBar | The worker is thinking, running a long test, or stuck. `holt logs tNN -f`. If stuck, `holt cancel tNN`, then send it a narrower instruction. |
| Worker can't run the tests (permission denied) | Headless workers only run what their permission mode allows. Add the commands to `claude_allowed_tools` (see [limits-and-models.md](limits-and-models.md#permissions-for-headless-workers)). |
| Worker edited files outside its task | `holt result` lists them under "Outside its files". Accept them, or `holt send tNN "revert your changes to X"`. |
| The worker didn't get my latest changes | Workers start from your last **commit**. Commit, then re-spawn. |

## Merging

| Symptom | Fix |
|---|---|
| `merge refused: uncommitted work` | `holt send tNN "commit all your work"`, wait, merge. |
| Conflict | holt undid the merge. `holt send tNN "merge <your branch> into yours and resolve the conflicts"`, wait, merge again. Or merge by hand and `holt task set tNN status merged`. |
| Done-test fails at merge | `holt verify tNN` shows the output. Send the worker the failure. |

## Spawning

| Message | Fix |
|---|---|
| `X is nearly at its limit` | Pick another account (`holt accounts`), wait for the reset, or `--force`. |
| `machine already runs N of N workers` | Wait, or raise its slots in `~/.config/holt/machines`. |
| `depends on tNN, which is not merged yet` | Merge that one first, or `--force`. |
| `has no brief` | `holt task brief tNN --file brief.md` |
| `unknown machine` | `holt machine add` it. |

## Accounts

| Symptom | Fix |
|---|---|
| Two profiles show the same email | One quota shared. Sign one of them out and back in to the right account: `holt account login claude:x`, and pick the right account in the browser. |
| Every profile uses the same account | An `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN` or `CLAUDE_CODE_OAUTH_TOKEN` in your shell overrides the profiles' logins. `holt doctor` shows it; remove it from `~/.zshrc`. |
| Usage shows `?` | No session has run on that account yet, so the CLI hasn't written usage. Use it once. |
| Usage looks old | It's from the account's last session; HoltBar shows its age. `holt usage --refresh` re-reads, but it can't be newer than the last session. |

## Machines

| Symptom | Fix |
|---|---|
| `unreachable` | `ssh <host>` by hand. Asleep, off the network, or Tailscale down. Jobs there keep running and are picked up when it's back. |
| `holt-agent does not run` | `holt machine install <name>`; it needs `bash`, `git` and `jq` there. |
| Version mismatch warning | `holt machine install <name>` after updating holt. |
| Antigravity jobs fail on a remote Mac | They need the login Keychain: start them in the Mac's GUI-session tmux (`--tmux` on `holt machine add`). On the Air, never start tmux from SSH. |
| A machine on battery | Plug it in; a sleeping Mac stops its workers (they become `lost`). |

## HoltBar

| Symptom | Fix |
|---|---|
| "holt not found" | `holt install`, or set the path in HoltBar's settings. |
| Panel shows an error | Run `holt dash` in Terminal to see the full message. |
| No notifications | System Settings → Notifications → Script Editor (HoltBar notifies through `osascript`). |
| "Open at login" fails | Move HoltBar.app to `~/Applications` or `/Applications` (`build.sh --install` does). |

## Starting over on a task

```bash
holt cancel t03; holt clean t03 --discard --yes; holt task set t03 status open; holt spawn t03 --as b
```
