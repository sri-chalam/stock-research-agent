# 02: The Filings analyst's answer is cut off, and the cache serves the cut-off answer

**What to build:** a filings risk-factor question gets a complete answer. If a specialist's reply is ever cut off by its token limit, that answer is not stored in the semantic cache, so other users don't receive it for the next hour.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

## Found by

`/verify` on 2026-11-30, `filings-and-cache` → `filings-answer` and `cache-hit`.

- "What risks does Apple list in its latest 10-K?" (trace `52b811a0d14439233e648a298aa122bf`): the Supervisor's answer said "Its answer was cut off mid-sentence, so the list below is incomplete", and its last bullet ended with "(the answer ends here and the rest of this point is missing)".
- `tokensByAgent.filings.outputTokens` was 1323 across two calls. The Filings analyst's `max-tokens` is 1024, so the final reply most likely hit the limit.
- The run was stored (`MISS`, no failed tool). A reworded question from test user 2 then got the same truncated answer from the cache (`HIT`, trace `ce322c75b48c0be75578939eb85ec070`).

## Likely fix

Two parts:

1. Give the Filings analyst enough output room (raise `max-tokens`, or have its prompt ask for a shorter summary), and check the Supervisor's 4096 budget still exceeds the specialists' combined output.
2. Treat a specialist reply that stopped on the token limit like a failed tool call: log it and skip the cache store.

## Acceptance criteria

- [ ] With an empty cache, the AAPL risk-factor question returns an answer with no cut-off or "incomplete" wording, three times in a row.
- [ ] A specialist reply that ends on the token limit is logged (finish reason in an event) and the cache store is skipped with that reason. Covered by a JUnit test with a fake model.
- [ ] `answerProvenance` still shows `tokensByAgent` for the filings run, and the Supervisor's answer is not truncated.
