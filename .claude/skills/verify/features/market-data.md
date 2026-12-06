# Market data answers

A user asks for a stock's current price or its latest news. The Supervisor calls the Market data agent, which answers from Finnhub through `market-data-mcp`. Links in news answers are optional; any that appear are Finnhub article links.

## Sub-features

- `quote-answer` answers a price question with a live quote from `getQuote`.
- `news-answer` answers a news question from `getCompanyNews`; any links in it are Finnhub news links.

## How to get to it (user POV)

- Choose the `Quote` card ("What's the price of Apple?") or the `News` card ("What's the latest news on Microsoft?") and press Enter, or type the question.
- Call `POST /api/chat` with the question.

## Driving it with chat-as.sh and Playwright MCP

Preconditions:

- `doctor.sh` exits 0, and Finnhub is reachable (outside market hours, quotes are the last close).
- For `news-answer`, a news question not asked in the last hour, or a cleared cache (see [filings-and-cache](./filings-and-cache.md)).

- **Quote (`quote-answer`).** `scripts/chat-as.sh 1 "What's the price of Apple?"`. `http=200`. The answer has a price for AAPL, and `toolsCalled` is one `market-data` `getQuote` with `symbol` `AAPL`. `last-provenance.sh` shows only `market-data` in `agentsUsed`, with `toolsUsed: ["getQuote"]`, and `cacheOutcome` `SKIPPED`.
- **News (`news-answer`).** `scripts/chat-as.sh 1 "What's the latest news on Microsoft?"`. `http=200`. `toolsCalled` has a `market-data` `getCompanyNews` with `symbol` `MSFT`. The answer names articles from the tool's date range. Links are optional (the spec doesn't require them), but every link present starts with `https://finnhub.io/api/news?`, and the answer ends with "Not investment advice." exactly once. Provenance shows only `market-data` in `agentsUsed`, and `cacheOutcome` `MISS`.
- **Page.** As user 1, click the `Quote` card and press Enter. The trace panel shows `Market data agent` `getQuote(AAPL)` and `cached: no`. Then click the `News` card and press Enter. The trace panel shows `Market data agent` `getCompanyNews`. Any news links in the `Answer` section are clickable. If the API news step ran within the hour, the page instead shows `cached: yes` and "No agents or tools ran"; to see the tool on the page, drive the page step first or clear the cache.

## Gotchas

- News questions are cacheable: a repeat within an hour returns `cached: true` with no tools. That is correct, not a missing tool call.
- Article headlines change daily. Assert the tool, ticker, link host and disclaimer, not headlines.
- A link to any other host in a news answer means the output guardrail failed to remove it. A news answer with no links is fine.
- A news answer that says it was cut off is the token-limit bug in ticket 02; report it, and note that the cut-off answer is now cached for an hour.
- Finnhub's free tier allows about 60 requests a minute. A failed quote after many runs in a row is usually a 429; check the market-data-mcp logs before changing code.
