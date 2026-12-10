# Which account, model and effort

`holt route` prints the table holt uses when a task has a `--kind` and no model. Summary:

| Kind | Vendor | Model | Effort | Use for |
|---|---|---|---|---|
| plan / lead | claude | opus | high | planning, briefs, merging (you) |
| architect | claude | claude-fable-5-2 | high | the hardest design calls; Fable has its own weekly limit |
| implement | claude | sonnet | medium | a well-specified task with a done-test |
| test | claude | sonnet | medium | writing tests |
| refactor | claude | haiku | low | mechanical, repetitive edits |
| search | claude | haiku | low | finding code, reading widely |
| docs | claude | sonnet | low | documentation |
| review | claude | opus | high | correctness review |
| adversarial | codex | default | high | second-vendor review of risky changes |
| debug | claude | opus | high | hard bugs |
| ui | claude | sonnet | medium | UI work (or agy on Gemini Neon) |
| browser | claude | opus | medium | computer use, browser tasks (a machine with the browser role) |
| bulk | agy | default | medium | large mechanical jobs on Google quota |

Rules:
- `max` effort only when the user asks (`--force`): about twice the cost for a few points.
- Limits (configurable in `~/.config/holt/config`): at 75 % of the 5-hour window new Claude
  workers drop to sonnet/medium; at 90 % (5h) or 95 % (7d) holt refuses new work on that account;
  above 80 % weekly, no Fable.
- holt never moves work to another account by itself. When an account is limited, the user picks
  the next one. This keeps the setup within each vendor's terms.
- Codex and agy accounts take `--effort`; their model defaults to the account's own default unless
  you pass `--model`.
