# 02: Specialist answers are cut off by their token limit, and the cache serves the cut-off answer

**What to build:** filings risk-factor and company-news questions get complete answers. If a specialist's reply is ever cut off by its token limit, that answer is not stored in the semantic cache, so other users don't receive it for the next hour.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

## Found by

`/verify` on 2026-11-30, `filings-and-cache` → `filings-answer` and `cache-hit`.

- "What risks does Apple list in its latest 10-K?": the Supervisor's answer said "Its answer was cut off mid-sentence, so the list below is incomplete", and its last bullet ended with "(the answer ends here and the rest of this point is missing)".
- `tokensByAgent.filings.outputTokens` was 1323 across two calls. The Filings analyst's `max-tokens` is 1024, so the final reply most likely hit the limit.
- The run was stored (`MISS`, no failed tool). A reworded question from test user 2 then got the same truncated answer from the cache (`HIT`).

`/verify` on 2026-12-05, `market-data` → `news-answer`.

- "What's the latest news on Microsoft?": the answer said "The agent's response was cut off here… Its response was truncated, so the list is incomplete." `tokensByAgent.market-data.outputTokens` was 1080; the Market data agent's `max-tokens` is 1024. The run was stored (`MISS`), and the repeat question returned the cut-off answer with `cached: true`.
- Two later news runs (AAPL and MSFT) came back complete at 1072 and 1127 output tokens: right at the limit, so truncation depends on that day's articles.
- In the two later runs the agent also called `getMarketNews(general)` for a company-news question, which roughly doubled its reply with unrelated items.

## Likely fix

Three parts:

1. Filings analyst: give it enough output room (raise `max-tokens`, or have its prompt ask for a shorter summary), and check the Supervisor's 4096 budget still exceeds the specialists' combined output.
2. Market data agent: a new prompt, `market-data-agent-v4`, that caps news at a number of articles, not characters (for example "at most 5 articles, one line each: date, source, headline and the key fact"), and calls `getMarketNews` only when the question is about the market in general. Raising `max-tokens` alone is not the fix.
3. Treat a specialist reply that stopped on the token limit like a failed tool call: log it and skip the cache store. This covers every specialist, whatever its prompt.

## Acceptance criteria

- [ ] With an empty cache, the AAPL risk-factor question returns an answer with no cut-off or "incomplete" wording, three times in a row.
- [ ] With an empty cache, "What's the latest news on Microsoft?" and "What's the latest news on Apple?" each return a complete answer with at most 5 articles, `toolsCalled` has only `getCompanyNews`, and `tokensByAgent.market-data.outputTokens` is well under 1024.
- [ ] A specialist reply that ends on the token limit is logged (finish reason in an event) and the cache store is skipped with that reason. Covered by a JUnit test with a fake model.
- [ ] `answerProvenance` still shows `tokensByAgent` for the filings and news runs, with `promptId` `market-data-agent-v4` for the news runs, and the Supervisor's answer is not truncated.
- [ ] `/verify` `filings-and-cache` and `market-data` pass.
