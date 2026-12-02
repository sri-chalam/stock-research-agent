# 01: A 10-K question about a ticker with no ingested filing text returns 500

**What to build:** a user who asks about the risk factors of a company whose 10-K text is not ingested (any ticker except AAPL today, for example "What risks does Microsoft list in its latest 10-K?") gets a plain answer saying the filing text isn't available, instead of an HTTP 500. The answer can still use `listFilings` and `getCompanyFacts`, which work for every configured ticker.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

## Found by

`/verify` on 2026-11-30, `filings-and-cache` → `cache-ticker-miss`. Reproduced twice.

- `POST /api/chat` returned `{"status":500,"errorCode":"INTERNAL_ERROR"}`.
- agent-app logged `exceptionHandled` with `AgentInvocationException` from `FilingsAgent.answer`, caused by `RuntimeException: Something is wrong, exceeded 4 tool calling round trips (maxToolCallingRoundTrips)`.
- `toolExecuted` lines show the Filings analyst calling `searchFilings` for MSFT with different queries, plus `listFilings`, until the limit. Every call succeeded but found nothing, because filings-mcp ingests only the tickers in `ingest-tickers` (AAPL).
- The semantic cache behaved correctly: `semanticCacheLookup` logged `MISS` with tickers `["MSFT"]`.

## Likely fix

`searchFilings` returns a model-readable message (MCP-5) when a ticker has no ingested chunks, for example "No 10-K risk-factor text is ingested for MSFT; only AAPL is searchable", so the agent stops searching. Also decide whether running out of tool rounds in any specialist should become a graceful answer instead of a 500.

## Acceptance criteria

- [ ] `scripts/chat-as.sh 1 "What risks does Microsoft list in its latest 10-K?"` returns `http=200` with an answer saying the risk-factor text isn't available, and no 500.
- [ ] `toolsCalled` shows at most one `searchFilings` call for MSFT.
- [ ] An AAPL risk-factor question still answers from `searchFilings` with sec.gov links.
- [ ] A JUnit test covers `searchFilings` for a configured but uningested ticker.
- [ ] The verify feature map's `cache-ticker-miss` step drops its "Known bug" note and checks `cached: false` on the response again.
