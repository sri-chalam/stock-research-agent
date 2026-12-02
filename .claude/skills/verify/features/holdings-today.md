# Holdings today

A user asks how their holdings are doing today. The Supervisor calls the Portfolio agent for the holdings, then the Market data agent for a live quote per held ticker, and merges the results.

## Sub-features

- `today-routing` runs the Portfolio agent first, then the Market data agent.
- `today-quotes` gets one `getQuote` per held ticker and no others.

## How to get to it (user POV)

- Choose the `Portfolio + market` card ("How are my holdings doing today?") and press Enter, or type the question.
- Call `POST /api/chat` with the question.

## Driving it with chat-as.sh and Playwright MCP

Preconditions:

- `doctor.sh` exits 0, and Finnhub is reachable (market hours don't matter: outside them, quotes are the last close).

- **Ask (`today-routing`).** `scripts/chat-as.sh 1 "How are my holdings doing today?"`. `http=200`. `toolsCalled` lists `portfolio` `getHoldings` before any `market-data` `getQuote`.
- **Quotes (`today-quotes`).** `toolsCalled` has `getQuote` with `symbol` AAPL, MSFT and NVDA, each exactly once. `last-provenance.sh` shows `agentsUsed` with `portfolio` first, then one `market-data` entry per quote, and `cacheOutcome` `SKIPPED` (real-time).
- **Page.** As user 1, ask the same question. The trace panel shows `Portfolio agent` `getHoldings()`, then `Market data agent` `getQuote ×3`. The answer has a price or percentage move for each ticker, with gains in green and drops in red.

## Gotchas

- Finnhub's free tier allows about 60 requests a minute. An answer saying a quote failed after many runs in a row is usually a 429, not a bug. Check the market-data-mcp logs before changing code.
- A quote for a ticker the user doesn't hold means the agent guessed holdings instead of using `getHoldings`, which is a routing regression.
