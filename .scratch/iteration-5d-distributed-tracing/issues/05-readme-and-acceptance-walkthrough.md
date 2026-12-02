# 05: README and full acceptance walk-through

**What to build:** a developer can follow the README to open a chat request's trace in Grafana and see where the 10 seconds go, and Iteration 5d's acceptance criteria are checked against a running stack.

**Blocked by:** 02, 03, 04

**Status:** ready-for-agent

## Decisions

- The README section covers how to open Grafana Explore with the Tempo data source, find a chat trace with TraceQL (for example `{ span.http.route = "/api/chat" }`), and jump between a Loki log line and its trace.
- The README states the scope: Docker Compose only, no `bootRun` and no AWS tracing (ADR 0013).
- Mark Iteration 5d in the README's status table.

## Acceptance criteria

- [ ] All 9 Iteration 5d acceptance criteria in the spec, Section 14, are checked by hand in a running compose stack.
- [ ] The README section exists and its TraceQL examples return traces.
- [ ] The learning notes record one sample chat trace's breakdown: how much of the time goes to LLM calls, tools, Postgres and embeddings.
- [ ] `./gradlew build` passes.

## Progress (paused 2026-11-22)

Done, not committed:
- Spec §14 5d ACs 1–9 checked by hand against the running compose stack, all pass:
  1. Grafana has Loki and Tempo data sources.
  2. "How are my holdings doing today?": one trace across agent-app, portfolio-mcp and market-data-mcp. A combined holdings and AAPL 10-K prompt covered all four apps (52 spans).
  3. Classifier, cache lookup with `embedQuestion`, Supervisor and specialists, LLM calls under their agent, tools on both sides, Postgres, Finnhub: all present.
  4. `searchFilings` → `embedQuery` + `SELECT filings.filing_chunks` on filings-mcp.
  5. `{ span.http.route = "/actuator/health" }` returns 0 traces.
  6. answerProvenance has a 32-hex `traceId` (Loki derived field matches); the Tempo→Loki query returns lines from every app.
  7. Same `traceId` in all four apps' logs.
  8. `./gradlew build` passes.
  9. `agent-app:bootRun` (port 9080) starts with no agent, no ERROR lines, health 200.
- README: "Tracing (Iteration 5d)" section added (the TraceQL examples return traces), current iteration → 5d, status row 16 updated.

Left:
- Learning notes: add the sample trace breakdown below (short bullets).
- Run code review, then set Status.

Sample breakdowns (the categories overlap: tool calls include their upstream and JWKS spans):
- Holdings, 7972 ms: LLM 8 calls 7182 ms (90%); tools 4 calls 633 ms (8%), of which Finnhub 348 ms and WorkOS JWKS 296 ms; Postgres 2 ms; no embeddings (REAL_TIME, cache skipped).
- AAPL cybersecurity 10-K, 11032 ms: LLM 5 calls 10896 ms (99%); `searchFilings` 60 ms; embeddings 29 ms (17 `embedQuestion` + 12 `embedQuery`); Postgres 9 ms.
- Combined, 18372 ms: LLM 11 calls 17421 ms (95%).

Found during the walkthrough (not fixed):
- MSFT is not in `filings.rag.ingest-tickers` (only AAPL). An MSFT 10-K risk question made the Filings analyst call `searchFilings` again and again until it hit `maxToolCallingRoundTrips` (4), which returned a 500 (trace b7f7afff1c25aa73578c8ed74fbb92c3).
- The AAPL cybersecurity answer ended with "[response cut off; the remainder was not returned]". It looks like a specialist hit its max tokens.
