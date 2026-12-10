# holt commands for the lead

| Command | Does |
|---|---|
| `holt status [--all] [--json]` | the board: every open task, its status, account, machine, model, age |
| `holt accounts` | every account: machine, signed in, plan, 5h/7d usage, sign-in end date |
| `holt usage [--refresh]` | usage per account, with reset time and how old the numbers are |
| `holt machines` | every machine: reachable, slots, running jobs, free RAM, load, power |
| `holt route [KIND]` | the model/effort table |
| `holt task new "Title" --brief-file - [--owns G] [--test CMD] [--kind K] [--depends tA,tB]` | add a task; prints its id |
| `holt task show tN` / `brief tN [--file F]` / `set tN KEY VALUE` / `drop tN` | read or change a task |
| `holt spawn tN --as ACCOUNT [--on M] [--model M] [--effort E] [--force] [--no-downgrade]` | start a worker |
| `holt wait [tN...] [--all] [--notify] [--timeout S]` | block until a worker needs you (run in background) |
| `holt result tN` | report, commits, diff stat, files outside scope |
| `holt logs tN [-f] [-n N] [--raw]` | what the worker did, step by step |
| `holt send tN "message"` | answer or give a fix list; resumes its conversation |
| `holt verify tN` | run the done-test in the worker's worktree |
| `holt merge tN [--skip-test] [--clean] [--force]` | test, then merge the worker's branch into yours |
| `holt clean tN \| --merged [--discard]` | remove worktree, branch and job |
| `holt cancel tN` | stop a running worker |
| `holt attach tN` | open the worker's conversation interactively (user, not you) |
