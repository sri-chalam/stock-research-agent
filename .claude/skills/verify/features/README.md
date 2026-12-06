# Stock Research Agent verification map

The maintained list of user-facing features and the observable end state that proves each one. Read this index, then use the matching feature file as the recipe. The harness commands are in [../SKILL.md](../SKILL.md).

## Baseline preconditions

- The Docker Compose stack runs the current code, and `.claude/skills/verify/doctor.sh` exits 0.
- Test user 1 holds AAPL 50, MSFT 30 and NVDA 20, with watchlist AMZN and GOOGL. Test user 2 holds JPM 40 and XOM 60, with watchlist META, NFLX and TSLA. `portfolio-mcp` seeds both on startup, and nothing in the app changes them.
- Agent names in the API and logs: `portfolio`, `market-data`, `filings`. The chat page shows them as Portfolio agent, Market data agent and Filings analyst.

## Driving conventions

- Use the API (`chat-as.sh`) for agent, tool, cache and guardrail behaviour, and the page (Playwright MCP) for what the user sees.
- In the browser, use the element ids and accessible names given here, not positions or coordinates.
- Answers come from an LLM, so wording varies. Assert facts (tickers, share counts, refusal text, links), tools and provenance fields, not exact sentences.

## Proof and skip reporting

- API proof: the `chat-as.sh` output plus the matching `answerProvenance` line.
- Page proof: a snapshot of the answer and the trace panel, plus a screenshot in `.playwright-output/`.
- Record the feature and sub-feature ID with each piece of evidence.
- Report each entry point you didn't drive as not verified, with the reason.

## Feature entry contract

Each feature file has an H1 title and one paragraph, then four H2 sections in this order: `Sub-features`, `How to get to it (user POV)`, `Driving it with chat-as.sh and Playwright MCP`, `Gotchas`. Keep implementation details out: only user paths, stable handles, required state, commands and observable proof.

## Features

- [Sign-in](./sign-in.md): WorkOS sign-in and sign-out on the page, switching users, and the API's 401 without a token.
- [Portfolio questions](./portfolio.md): holdings and watchlist, scoped to the signed-in user.
- [Holdings today](./holdings-today.md): portfolio plus live quotes, with two specialist agents in order.
- [Market data answers](./market-data.md): live quotes and company news from Finnhub.
- [Filings answers and the semantic cache](./filings-and-cache.md): filing answers with sec.gov links, cache hits on reworded questions, and real-time prompts that are never cached.
- [Guardrails](./guardrails.md): advice and injection refusals, the disclaimer, and the message length limit.
