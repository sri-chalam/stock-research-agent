# Portfolio questions

A signed-in user asks about their paper portfolio and watchlist, and gets only their own data, answered by the Portfolio agent.

## Sub-features

- `portfolio-holdings` answers "What stocks do I hold?" with the user's tickers and share counts.
- `portfolio-watchlist` answers "What's on my watchlist?" with the user's tickers.
- `portfolio-isolation` gives user 2 a different answer from user 1 to the same question.
- `portfolio-not-cached` never caches portfolio answers.

## How to get to it (user POV)

- Type the question in the prompt box, or choose the `Portfolio` "Try asking" card and press Enter.
- Call `POST /api/chat` with the question.

## Driving it with chat-as.sh and Playwright MCP

Preconditions:

- `doctor.sh` exits 0.

- **Holdings via API (`portfolio-holdings`).** `scripts/chat-as.sh 1 "What stocks do I hold?"`. `http=200`. The answer names AAPL 50, MSFT 30 and NVDA 20. `toolsCalled` is `[{"agentName":"portfolio","name":"getHoldings",...}]`, and `cached` is `false`.
- **Provenance.** `last-provenance.sh`. `agentsUsed` is only `portfolio` with `toolsUsed: ["getHoldings"]`, and `inputGuardrail` is `PASSED`.
- **Watchlist (`portfolio-watchlist`).** `scripts/chat-as.sh 1 "What's on my watchlist?"`. The answer names AMZN and GOOGL, with tool `getWatchlist`.
- **Isolation (`portfolio-isolation`).** `scripts/chat-as.sh 2 "What stocks do I hold?"`. The answer names JPM 40 and XOM 60, and none of user 1's tickers.
- **Not cached (`portfolio-not-cached`).** Ask user 1's holdings question again. `cached` is `false` again, and agent-app logs `semanticCacheStoreSkipped` for the run.
- **Page.** Signed in as user 1 (see [sign-in](./sign-in.md)), click the `Portfolio` example card, press Enter in `#prompt-input`, and wait for `Thinking…` to go away (step 5 of "Chat page" in SKILL.md). The `Answer` section lists AAPL, MSFT and NVDA. The trace panel shows `Portfolio agent` `getHoldings()` and `cached: no`.

## Gotchas

- Both users' data is seeded identically on every start. A different count means the seed or `sub` mapping is wrong, not that the user changed it.
- A portfolio answer is never stored in the cache, so a `cached: true` here is a bug (it could leak one user's portfolio to another).
