# Brief template

The worker reads only this (plus holt's standing worker rules: own branch, commit everything,
REPORT format). Write it so a capable engineer who has never seen the conversation can finish
without asking.

```text
Objective (one sentence):
  <what must be true when the worker is done>

Why:
  <the user-visible reason; one or two lines>

Decided already (don't revisit):
  - <interfaces, names, data shapes, libraries, style>; see <file or commit>

Start here:
  - <files and functions to read first>
  - reproduces with: <command or steps>, if it's a bug

Out of scope:
  - <tempting things not to do>

Budget:
  about <N> minutes of work. Over budget, or the same fix failing twice: report BLOCKED.
```

Give the owned files with `--owns` and the done-test with `--test` on `holt task new`: holt puts
them in the worker's rules, and `holt result` flags edits outside the owned files.

A good done-test is one command that exits 0 only when the work is right:
`uv run pytest tests/auth -q`, `npm test -- auth`, `go test ./auth/...`. Not "it looks right".
