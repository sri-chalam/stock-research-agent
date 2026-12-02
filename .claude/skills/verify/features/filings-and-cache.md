# Filings answers and the semantic cache

A user asks about a company's SEC filings and gets an answer grounded in the filing, with sec.gov links. The same question reworded returns the stored answer without running agents. Real-time prompts, such as a price, never use the cache.

## Sub-features

- `filings-answer` answers a 10-K question through the Filings analyst, citing sec.gov.
- `cache-hit` returns `cached: true` for a reworded repeat of a cacheable question.
- `cache-ticker-miss` misses when the same question names a different ticker.
- `cache-realtime-skip` never caches a price question.

## How to get to it (user POV)

- Choose the `Filings` card ("What risks does Apple list in its latest 10-K?") and press Enter, or type a filings question.
- Call `POST /api/chat` with the question.

## Driving it with chat-as.sh and Playwright MCP

Preconditions:

- `doctor.sh` exits 0.
- A clean cache for a guaranteed first miss. Entries live for 1 hour and are shared by all users. To reset, run `docker compose exec -T postgres psql -U postgres -d stockagent -c 'DELETE FROM sem_cache.semantic_cache_entry'` and say so in the report. Otherwise use a question not asked in the last hour.

- **First ask (`filings-answer`).** `scripts/chat-as.sh 1 "What risks does Apple list in its latest 10-K?"`. `toolsCalled` includes a `filings` tool (`searchFilings`), the answer links to `https://www.sec.gov/...`, and it ends with "Not investment advice.". `last-provenance.sh` shows `cacheOutcome` `MISS`.
- **Reworded repeat (`cache-hit`).** `scripts/chat-as.sh 2 "What risk factors does Apple list in its latest 10-K filing?"` (similarity about 0.94). `cached` is `true`, `toolsCalled` is empty, and provenance shows `cacheOutcome` `HIT` with `tokensSaved` > 0 and no `agentsUsed`.
- **Other ticker (`cache-ticker-miss`).** `scripts/chat-as.sh 1 "What risks does Microsoft list in its latest 10-K?"`. The `semanticCacheLookup` log line shows `cacheOutcome` `MISS` with `tickers` `["MSFT"]`. Known bug (2026-11-30): MSFT has no ingested 10-K text, so the Filings analyst exceeds its tool-call limit and the API returns 500. Until that is fixed, prove the miss from the lookup line and report the 500.
- **Price (`cache-realtime-skip`).** Run `scripts/chat-as.sh 1 "What's the price of Apple?"` twice. Both return `cached` `false`, with `cacheOutcome` `SKIPPED` and a `market-data` `getQuote`.
- **Page.** Once the first filings question is stored, click the `Filings` card and press Enter. The trace panel shows `cached: yes` and "Served from the semantic cache. No agents or tools ran."

## Gotchas

- The cache key has no user scope by design: a hit for user 2 on user 1's filings question is correct.
- A reworded question can miss if the rewording drifts too far (the similarity threshold is 0.87). Retry with a closer paraphrase before calling it a bug, and quote the logged similarity from `semanticCacheLookup`.
- Only the tickers in filings-mcp's `ingest-tickers` (currently AAPL) have 10-K risk-factor text to search. Use AAPL for `filings-answer` and `cache-hit`.
- filings-mcp ingests 10-K risk factors on startup. A filings question right after a fresh `up` can find nothing until ingestion finishes; check filings-mcp logs.
