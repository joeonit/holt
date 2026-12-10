# Quickstart: this Mac, two Claude accounts, Claude Code Desktop as the lead

About 15 minutes. At the end, a lead session in Claude Code Desktop splits a task between two
workers on your second account and merges their work.

## 1. Install

```bash
brew install jq                       # git comes with the Xcode Command Line Tools
~/holt/bin/holt install
```

This links `holt` into `~/.local/bin`, writes `~/.config/holt/`, and installs the Claude Code plugin
(the `orchestrate` skill, the `/holt:*` commands, the reviewer agent, and a start-up hook). Make
sure `~/.local/bin` is on your `PATH`:

```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
```

## 2. Add your accounts

Your everyday login (`~/.claude`) is `claude:main`. Each additional subscription gets a profile:

```bash
holt account add claude:b
```

It creates `~/.claude-b`, shares your settings, skills and plugins with it, and opens the browser
to sign in. **In the browser, sign in to the account you want for `b`.** Repeat for `c`, `d`, ...
Then add Codex and Antigravity if you use them:

```bash
holt account add codex:main
holt account add agy:main
```

Check:

```bash
holt accounts
holt doctor
```

`holt doctor` warns if two profiles are signed in to the same account (they would share one quota)
or if an `ANTHROPIC_API_KEY` in your shell would override every profile's own login.

## 3. The menu bar

```bash
~/holt/macos/HoltBar/build.sh --install
```

The icon shows running workers (▶), tasks that need you (!) and your busiest Claude account's
5-hour usage. Click it for the full panel. See [menubar.md](menubar.md).

## 4. Your first fleet, from Claude Code Desktop

1. Open your repo in Claude Code Desktop, on your `main` account. That session is the lead.
2. Commit or stash your work first: workers start from your last commit.
3. Type:

   > /holt:lead add input validation to the signup form and write tests for it

4. The lead runs `holt status`, `holt accounts` and `holt machines`, reads the code, and proposes a
   plan like this:

   | Task | Files it owns | Done-test | Account @ machine | Model / effort |
   |---|---|---|---|---|
   | t01 Validation rules | `src/signup/validate.ts` | `npm test -- validate` | claude:b @ local | sonnet / medium |
   | t02 Form error messages | `src/signup/Form.tsx` | `npm test -- Form` | claude:b @ local | sonnet / medium |

5. Say **go** (and whether it may merge on its own). It creates the tasks, spawns the workers, and
   runs `holt wait --notify` in the background. You're notified when a worker needs you, and so is
   the lead.
6. When a worker finishes, the lead reads its report and diff, runs the done-test, asks the
   reviewer agent to look at it, and merges. When it has a question, it answers or asks you.

You can watch at any time: in the menu bar, with `holt dash`, or with `holt logs t01 -f`.

## 5. Doing it by hand

Everything the lead does, you can type yourself:

```bash
holt task new "Validation rules" --owns 'src/signup/validate.ts' --test 'npm test -- validate' --brief-file brief.md
holt spawn t01 --as b
holt wait
holt result t01
holt merge t01 --clean
```

Full reference: [commands.md](commands.md).

## Next

- Add the MacBook Air or a server as workers: [machines.md](machines.md).
- How limits and model choice work: [limits-and-models.md](limits-and-models.md).
- A repo that needs a database or `.env` per worker: hooks, in [architecture.md](architecture.md#hooks).
