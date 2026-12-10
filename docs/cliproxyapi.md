# CLIProxyAPI and other API proxies (not supported yet)

holt drives each vendor's **official CLI** with that account's own login. It doesn't use API
proxies such as [CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI), and nothing in holt
depends on one. This page explains why, and how one could plug in later.

## Two ways people use such proxies

| Mode | What the proxy holds | Notes |
|---|---|---|
| **API-key mode** | only paid API keys (Anthropic, OpenAI, Gemini) | a plain gateway: one endpoint, spending caps, no subscription terms involved |
| **Subscription mode** | your Claude, ChatGPT or Google *subscription* logins, presented as if from the official CLIs | pooling consumer subscriptions this way is outside most vendors' terms, and it is the pattern behind most publicly reported account suspensions. It can also cost a whole account, not just the pooled access |

Sessions routed through a proxy also lose features that need the vendor's own login, such as Claude
Code's Remote Control and cloud sessions, and reliable usage numbers.

## How it could plug in

As another driver, `cpa:<name>`, next to `claude`, `codex` and `agy`, so nothing else changes:

1. Run the proxy on one machine, **in API-key mode**.
2. Register an account such as `cpa:overflow  box  ANTHROPIC_BASE_URL=http://box:8317`.
3. The driver runs `claude -p` with `ANTHROPIC_BASE_URL` and a proxy key pointing at it.

Contributions welcome: see [CONTRIBUTING.md](../CONTRIBUTING.md).
