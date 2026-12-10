# Contributing to holt

Thanks for helping. holt is small on purpose: bash for the engine, one Swift file for the menu-bar
app, Markdown for the Claude Code plugin.

## Ground rules

- **Portable bash.** It must run on macOS's built-in bash 3.2 *and* on Linux. That means no
  associative arrays, no `mapfile`, no `${var,,}`, and no `case` inside `$( )`. Guard empty arrays:
  `${a[@]+"${a[@]}"}`. Use flags that BSD and GNU tools share, or branch on both
  (`stat -f %m || stat -c %Y`).
- **Official CLIs and their own logins only.** holt runs `claude`, `codex` and `agy` as they are,
  with each account's own sign-in. Changes that rotate accounts automatically, read credential
  files, or pool subscription logins through a proxy won't be merged.
- **The user picks accounts.** holt may refuse, warn or downgrade the model near a limit, but it
  never moves work to another account by itself.
- **No quota in tests.** The suite uses the stub CLIs in `tests/stubs/`.

## Develop

```bash
tests/test-holt                       # end-to-end, stub CLIs, fake ssh, throwaway HOME
/bin/bash tests/test-holt             # the same under macOS bash 3.2
eval "$(tests/demo /tmp/holt-demo)"   # a demo world to try commands in
macos/HoltBar/build.sh                # build the menu-bar app
claude plugin validate ./plugin       # check the plugin
```

Add a test to `tests/test-holt` for every behaviour you change. The stubs act on markers in the
prompt (`STUB:done`, `STUB:blocked`, `STUB:fail`, `STUB:slow`, `STUB:nocommit`).

## Layout

| Path | What |
|---|---|
| `bin/holt` | the lead-side CLI (dispatcher) |
| `bin/holt-agent` | the machine-side agent: runs and watches jobs |
| `lib/holt/*.sh` | the code, by area (see [docs/architecture.md](docs/architecture.md)) |
| `lib/holt/drivers.sh` | one adapter per vendor CLI; start here to add a vendor |
| `lib/holt/routing.tsv` | kind of work → vendor, model, effort |
| `lib/holt/prompts/worker.md` | the rules every worker receives |
| `plugin/` | the Claude Code plugin (skills, commands, agents, hook) |
| `macos/HoltBar/` | the menu-bar app |
| `tests/` | the test suite, stubs and demo |

## Adding a vendor

In `lib/holt/drivers.sh`, add cases to `driver_known`, `driver_cmd` (first turn and resume),
`driver_session_id`, `driver_final_text`, `driver_cost` and `driver_usage`. Then add a stub in
`tests/stubs/` and a section in `tests/test-holt`. If its sandbox can't commit, add it to the
default of `autocommit_vendors`.

## Pull requests

Small and focused, with the test that proves it. Describe what you ran.
