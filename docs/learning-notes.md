# Learning Notes

Short points worth remembering: how things work and what tripped us up. Design decisions go in [ADRs](adr/); this file is for quick refreshers.

## Gradle

- `buildSrc` holds shared build plugins. Gradle compiles it before the other modules and makes its plugins available to them. See [buildSrc/](../buildSrc/).
  - `stockagent.java-conventions`: Java 25 toolchain, UTF-8, Spotless, JUnit. Used by every module.
  - `stockagent.spring-app`: the above plus Spring Boot and its BOM. Used by `agent-app` and `market-data-mcp`.
  - A module opts in with one line: `id("stockagent.spring-app")`.
- Third-party Gradle plugins (Spring Boot, Spotless) are added as `dependencies` in [buildSrc/build.gradle.kts](../buildSrc/build.gradle.kts). The convention plugins can then apply them by `id(...)` with no version.
- buildSrc does not see the root version catalog automatically. [buildSrc/settings.gradle.kts](../buildSrc/settings.gradle.kts) loads `../gradle/libs.versions.toml` as `libs`.
- App libraries (starter-web, LangChain4j) are declared in each module's own `build.gradle.kts`, not in buildSrc.
- Gradle runs a module's tests from that module's directory, so `Path.of("src/main/java")` in a test means that module's sources.
- Start each app with its own command in its own terminal: `./gradlew :agent-app:bootRun` and `./gradlew :market-data-mcp:bootRun`. A plain `./gradlew bootRun` starts only the first app: Gradle runs one task at a time by default and `bootRun` never finishes. `--parallel` would start both but mix their logs in one terminal.

## Spring config

- Two files named `classpath:application.yml` on one classpath are not merged; one hides the other. Shared settings go in a differently named file, here [common.yml](../common/src/main/resources/common.yml), and each app pulls it in with `spring.config.import: classpath:common.yml`.
- An imported file wins over the file that imports it. A key in `common.yml` overrides the same key in an app's `application.yml`.
- `${spring.application.name}` in `common.yml` resolves per app, so one logging block gives each app its own `service` value.

## Spring Boot apps

- A `@SpringBootApplication` class cannot be `final` because Spring subclasses `@Configuration` classes. The "final + private constructor" rule for entry points doesn't apply to it.
- Component scanning starts at the application class's package. `agent-app` (`info.saagar.stockagent`) finds `info.saagar.stockagent.common` on its own. `market-data-mcp` (`info.saagar.stockagent.marketdata`) needs `scanBasePackages` to find it. See [MarketDataMcpApplication](../market-data-mcp/src/main/java/info/saagar/stockagent/marketdata/MarketDataMcpApplication.java).

- Both apps set `server.address: 127.0.0.1`, so they listen on IPv4 loopback only. Call them at `http://127.0.0.1:<port>`, not `localhost`. Some clients (Postman and other Node-based tools) resolve `localhost` to IPv6 `::1` and fail with `ECONNREFUSED ::1:8080`; curl falls back to IPv4, so it hides the problem.

## MCP

- `langchain4j-community-mcp-server` ships only a stdio transport. `market-data-mcp` serves it over HTTP through its own `POST /mcp` controller. See [ADR 0010](adr/0010-mcp-transport-spring-mvc-controller.md).
- JSON-RPC ids must be numbers. With a string id such as `"id":"1"`, the library treats the message as a notification and sends no reply.
- The server is stateless, so a direct `curl` to `/mcp` can call `tools/list` or `tools/call` without calling `initialize` first.
- The LangChain4j MCP client sends `ping` as its health check, and `McpServer` doesn't answer it, so the controller answers `ping` itself.
- agent-app pins MCP protocol version `2025-11-25`. Without the pin, the client sends a `server/discover` probe, which our servers don't support.
- When a tool throws, the library turns the exception into an `isError: true` result and doesn't log it. Log the failure where it happens (for example `finnhubCallFailed` in the Finnhub client).
- agent-app fails to start when an MCP server is unreachable. Start `market-data-mcp` and `filings-mcp` first.
- Finnhub's hosted MCP server supports only per-user OAuth for Claude and ChatGPT, so agent-app can't use it. It's still useful in Claude Desktop for exploration. See [ADR 0009](adr/0009-own-market-data-mcp-instead-of-finnhub-hosted-mcp.md).

### Runtime flow of a chat request

```
ChatController → agent.chat(prompt)                        (AiServices proxy)
  → McpToolProvider → McpClient → POST /mcp  tools/list   (first request only, then cached; allowlist filter applied)
  → Claude gets prompt + tool specs, replies "call getQuote(AAPL)"
  → McpClient → POST /mcp  tools/call
      → McpController → McpServer.handle → MarketDataTools.getQuote → Finnhub
  → tool result back to Claude → final answer → ChatController
```

- No project code calls `/mcp`. LangChain4j's `StreamableHttpMcpTransport` (inside `DefaultMcpClient`, built in [McpClientConfig](../agent-app/src/main/java/info/saagar/stockagent/config/McpClientConfig.java)) sends every request.
- The agent interface has no tool code. Claude picks the tool; the `AiServices` proxy runs it through the MCP client and loops until Claude returns text.
- `DefaultMcpClient` caches the tool list (`cacheToolList` defaults to `true`). `McpToolProvider` asks for it on every request, but only the first one reaches the server. A restart of agent-app is the only way to pick up tool changes, since our stateless servers can't send `notifications/tools/list_changed`.
- Outside chat requests, the client sends `initialize` at agent-app startup and `ping` as a health check.
- `McpController` routing: it answers `ping` itself, wraps `tools/call` in `handleToolCall` (logging), and passes everything else to `McpServer.handle`.
- `McpServer.handle` switches on `method`: `initialize` → `handleInitialize`, `tools/list` → `handleListTools`, `tools/call` → `handleCallTool` (invokes the `@Tool` method), anything else → "Method not found" error. A message with no numeric `id` returns `null`, so the controller replies `202 Accepted`.

## Agents (langchain4j-agentic)

- `AgenticServices.agentBuilder` has no `afterToolExecution` hook, which `AiServices` has. To observe tool calls, implement `AgentListener` (`afterAgentToolExecution`) instead.
- Attach each listener once, on the Supervisor. If its `inheritedBySubagents()` returns `true`, it also gets every specialist's agent and tool events, so you don't register it on each specialist. `ToolExecutionLogger` (logs `toolExecuted`) and `AgentProvenanceListener` (records the agents and tools for `answerProvenance`) work this way.
- In `beforeAgentInvocation`, `agent.parent() == null` means the Supervisor itself. Any other agent is a specialist.
- Each run gets a fresh agentic scope with a random `memoryId`. `AgentProvenanceListener` keys each run's records by it.
- The Supervisor calls specialists one at a time. Its planner picks one agent, reads that agent's answer, then picks the next one or finishes. A filings question and a quote question don't depend on each other, so they could run in parallel. That would need a parallel agent, which always calls every agent it holds.
- `supervisorAgent.invokeWithAgenticScope(...)` runs the whole flow: planning, specialist calls and tool calls. It returns a `ResultWithAgenticScope`:
  - `result()`: the final answer.
  - `agenticScope()`: the run's shared context. It holds the run's `memoryId` and the values agents read and write (for example, the `request` the planner hands a specialist).
- In `ChatController`, the code after `invokeWithAgenticScope` calls no agents. It only reads what the listener recorded and builds the `toolsCalled` list for the response.

## Supervisor

Built in [SupervisorAgentConfig](../agent-app/src/main/java/info/saagar/stockagent/config/SupervisorAgentConfig.java) with `AgenticServices.supervisorBuilder()` (`langchain4j-agentic` `1.23.0-beta33`). Source of the behaviour below: `SupervisorPlanner`, `PlannerAgent` and `ResponseAgent` in that module.

### The planner loop

- The Supervisor is a loop around one LLM call, the planner (`PlannerAgent.plan`). Each planner call returns one JSON choice: a specialist agent's name and its arguments, or `done`.
- After a specialist answers, the planner is called again with that answer as `lastResponse`, and picks another specialist or `done`. One prompt can reach several specialist agents, one at a time.
- The planner keeps a chat memory for the run (`CHAT_MEMORY`, a 20-message window, the default). Later planner calls see the earlier specialists' answers too, not just the last one.
- `max-steps: 4` (`maxAgentsInvocations`; library default 10) caps the specialist calls per run. When the cap is hit, the run stops without a `done` call and returns the last specialist's answer, whatever the response strategy.
- The planner's system prompt is the library's own. Our [supervisor-v2](../agent-app/src/main/resources/prompts/supervisor-v2.txt) prompt is only appended to it as the "supervisor context". The planner sees each specialist as a card built from its `@Agent` name, description and arguments, so the description decides the routing.

### What a specialist agent receives

- A specialist gets the planner's sub-question, not the user's prompt. The planner writes `request` as an argument, and the library stores it in the agentic scope, where the specialist's `@V("request")` reads it.
- Risk: the planner rewrites the question and can drop details, for example a fiscal year, a form type or "last 3 years". The specialist can't recover them; it never sees the original prompt. No log line records the sub-question; only the tool arguments in `toolExecuted` hint at it.

### How the answers are merged

The response strategy decides what the run returns once the planner says `done`:

| Strategy | Returns | Extra LLM calls |
|---|---|---|
| `LAST` (library default) | The last specialist's answer only. In a combined question, the first specialist's answer is lost | None |
| `SUMMARY` (ours) | The `response` argument of the planner's `done` choice: the planner's recap of every specialist's answer, from its chat memory | None. The recap rides on the `done` planner call, which runs under every strategy |
| `SCORED` | Builds both, then a `ResponseAgent` call scores each against the user's prompt (0.0 to 1.0) and returns the higher one | One scoring call |

- With `SUMMARY`, the final answer is written by the planner, not by a specialist. A number or citation can change in that rewrite. `supervisor-v2` tells it to keep them exactly; nothing checks it (the Critic was dropped).

### Runtime flow of a combined question

"Apple's revenue for the last 3 fiscal years and its current price":

```
ChatController → supervisorAgent.invokeWithAgenticScope(prompt)   (fresh scope, random memoryId)
  → planner call 1: agents list + prompt            → {filings, request: "Apple's revenue, last 3 fiscal years"}
  → FilingsAgent.answer(request)                   (own LLM loop)
      → getCompanyFacts(AAPL) via filings-mcp → answer with citations
  → planner call 2: lastResponse = filings answer  → {market-data, request: "Current price of Apple (AAPL)"}
  → MarketDataAgent.answer(request)                (own LLM loop)
      → getQuote(AAPL) via market-data-mcp → answer
  → planner call 3: lastResponse = price answer    → {done, response: merged recap}
  → SUMMARY returns the recap → ChatController reads AgentProvenanceListener → answerProvenance
```

- A single-specialist question makes two planner calls (pick, then `done`); this one makes three.

### Cost of the Supervisor's extra calls

One run per prompt on Compose, all agents on `claude-haiku-5-5`, from ticket 02 (`answerProvenance`). Tokens are input / output. Single runs, so rough numbers.

| Prompt | `supervisor` | Specialist agents | Total | Duration |
|---|---|---|---|---|
| "List Microsoft's recent 10-K filings" | 2,501 / 600 | 4,084 / 593 | 6,585 / 1,193 | 6,061 ms |
| "Price of Apple" | 2,070 / 337 | 3,661 / 160 | 5,731 / 497 | 5,783 ms |
| Revenue + current price (combined) | 3,886 / 528 | 8,737 / 515 | 12,623 / 1,043 | 9,657 ms |

- The Supervisor is 31–38% of each run's input tokens. Most of it is fixed: the library's planner prompt, our supervisor context and the agent cards are sent on every planner call.
- With `SUMMARY`, the Supervisor writes the final answer, so its output tokens match or beat the specialists'.
- Planner calls run in series with the specialists, so each one adds a full LLM round trip to the run. `answerProvenance` logs only the run's total duration, not time per agent.
- A quote bypass (FR-5) would remove the Supervisor's calls from "Price of Apple"-type prompts. It is deferred: in Iteration 4 these prompts are classified `REAL_TIME`, skip the semantic cache and still run the Supervisor.

## Portfolio agent and user-scoped tools

```
POST /api/chat  X-User-Id: alice        (validated; invalid → 400)
  → ChatController puts it in the MDC (userId)
  → McpUserHeaders, on the portfolio-mcp client only → X-User-Id on tools/call
  → portfolio-mcp McpController binds PortfolioUser.USER_ID (ScopedValue) → WHERE user_id = :userId
```

- The user ID never enters prompt text, so the model can't name or change it. `getHoldings` and `getWatchlist` take no arguments. Only the `portfolio-mcp` client sends the header, so `market-data-mcp` and `filings-mcp` never see it. In Iteration 5 the token's `sub` replaces the header, and `portfolio-mcp` reads it from the validated JWT instead of trusting a header.
- "How are my holdings doing today?" chains two specialists: the planner calls the Portfolio agent, reads its tickers from `lastResponse`, then calls the Market data agent naming them. Two runs as `alice`, Haiku 5.5:

| Run | Plan | Tokens (in / out) | Duration | Answer |
|---|---|---|---|---|
| 1 | Portfolio, then Market data once with 3 `getQuote` calls | 10,100 / 1,015 | 9,159 ms | All three holdings |
| 2 | Portfolio, then Market data **three times**, one ticker each | 18,880 / 861 | 11,858 ms | NVDA only |

- Run 2 hit `max-steps: 4` (1 + 3 specialist calls), so it stopped without `done` and returned the last specialist's answer. `supervisor-v2` says "naming every ticker", but the planner can still fan out per ticker; nothing enforces one call.
- News agent dropped: it taught no new agentic concept; the news tools stay with the Market data agent.
- Critic dropped: without raw tool outputs it could only check the Supervisor's copy of the numbers, a weak check.

## OAuth (WorkOS AuthKit)

Flow: PKCE sign-in → token → agent-app validates (`agent.chat`) → forwards the same token on every MCP call → each server validates its own permission → `portfolio-mcp` uses `sub` as the user.

- User identity comes from the validated token's `sub`, never a header or prompt text.
- WorkOS puts permissions in a `permissions` array (no `scope`) → `authorities-claim-name: permissions`.
- Permissions come from organization membership; no membership → no permissions → 403.
- No `aud` claim → no audience check; each server's own permission is its boundary.
- `iss` must be copied exactly from a real token; tokens last 5 minutes.
- Standard Spring properties only, so the identity provider can be swapped by config.

Token passthrough (Option A) vs RFC 8693 token exchange:

- Passthrough: one token works on every server, so one leak or one compromised server exposes all of them.
- The MCP spec forbids it: a server must accept only tokens issued for it (else it becomes a confused deputy).
- Token exchange: a short-lived, audience-bound token per server. Accepted Option A here: WorkOS tokens have no `aud`, and it's a demo where all servers are ours.

## Semantic cache

Flow: classify → `REAL_TIME` skips the cache → embed (bge-small, in-process) → lookup (same ticker set, not expired, nearest row) → similarity ≥ 0.87 is a hit: stored answer, no agents → else run the Supervisor → store.

- HNSW: approximate nearest-neighbour search over a graph instead of scanning every row. Trades exact recall for speed.
- pgvector filters (`WHERE`) after the index scan, so a narrow filter on a big table can find nothing.
- `<=>` is cosine distance; similarity = `1 - distance`.
- Ticker filter: "AAPL margins" and "MSFT margins" embed above the threshold.
- Portfolio answers are never stored, instead of keying by user: no cross-user leak, one shared cache.
- A hit still costs the classifier call (~600 tokens) and one embedding (free, in-process).
- Skipped: per-class TTLs, invalidation on a new filing, intent routing.

Threshold calibration (bge-small, chosen 0.87):

| Pairs | Similarity |
|---|---|
| Should hit (paraphrases) | 0.890–0.934 |
| Should miss (same ticker, different question) | 0.655–0.848 |
| False hit (one word swapped: 10-K → 10-Q, revenue → net income) | 0.882–0.964 |
| False miss (`AAPL` vs "Apple", heavier rewording) | 0.643–0.854 |

- No threshold separates them all: embeddings barely notice a one-word swap.

## Model choice

- Each agent's model is fixed in config, never picked at runtime. All on Haiku.
- Supervisor moves to Sonnet only if Haiku misroutes or merges badly, worth the extra cost.

Supervisor Haiku vs Sonnet (3 Iteration 3 prompts, cache off, one run each):

| | Haiku | Sonnet |
|---|---|---|
| Routing and answers | Correct | Same |
| Run cost | $0.0009–0.0020 | $0.0072–0.0150 (8–9×) |
| Duration | 5.4–8.9 s | 6.1–9.1 s |

Decision: Supervisor stays on Haiku: same routing and answers at 1/8 the cost.

## Tracing (OpenTelemetry)

- Agent spans nest their LLM and tool calls: the agentic listener's start and end events run on the same thread, so each span can be made current (ADR 0013's risk did not happen).
- `@WithSpan` works without the Java agent attached: it just does nothing. It also needs no Spring proxy.
- Test spans without the agent by injecting an in-memory OTel SDK tracer (`ChatTracingTest`).

## SEC EDGAR

- EDGAR APIs are keyed by the 10-digit zero-padded CIK (e.g. `CIK0000320193.json`), not by ticker. `filings-mcp` configures the CIK for each supported ticker (`filings.tickers` in its `application.yml`) instead of downloading `company_tickers.json`.
- SEC rejects a request with 403 unless its `User-Agent` names the app and gives a contact email. `filings-mcp` reads it from `SEC_USER_AGENT` and fails at startup without it.
- XBRL tags vary by company. Revenue, for example, may be `Revenues`, `RevenueFromContractWithCustomerExcludingAssessedTax` or `SalesRevenueNet`. `getCompanyFacts` hides this behind a small fallback list per metric (`HeadlineMetric`).

## Building with Claude Code

Claude was excellent overall. A few problems kept coming back:

- **Over-engineering.** It often proposed far more than the task needed: extra features and production-grade options for a small task, even though CLAUDE.md says to keep things simple. I had to keep reminding it that this project is for practising and refreshing AI concepts, not for building every feature in full.
- **Commit messages miss the main change.** When asked for a one- or two-line Git commit message for the changes made not committed, it sometimes described a side change instead of the main one. For example, a session that added a new feature got a Git commit message saying the docs were updated.
- **GUI mistakes it couldn't see.** The first chat page had no visible prompt box, and Claude didn't notice. Now Claude checks the page itself through a Playwright MCP server (see below).
- **Let Claude verify its own changes.** Claude couldn't sign in to the app, so it couldn't check a feature end to end. Now it can: see [Agent self-verification](#agent-self-verification).

## Agent self-verification

- **Test users:** two WorkOS test users let Claude sign in like a real user and check a feature end to end, not just through unit tests.
- **Playwright MCP:** Claude uses the chat page in a real browser, so it catches UI mistakes that unit tests can't see. Passwords never reach the model.
- **`verify` skill:** one repeatable recipe, plus a feature map of what proves each feature works, so every session checks a change the same way before committing ([.claude/skills/verify/](../.claude/skills/verify/SKILL.md)).
- **Verify does the E2E checks.** E2E checks matter most in agentic coding because they're hard to fool. The [article](https://claude.dev/blog/how-the-claude-code-team-thinks-about-verification/) ranks them first and packages them as a `verify` skill. No E2E suite is committed: answers come from live LLM and Finnhub calls and change between runs.
- **Payoff:** its first run found two real bugs that the unit tests had missed, an HTTP 500 and a cut-off answer that the cache kept serving.

## Git

- Use `git mv` when moving files; `git log --follow <file>` then shows the history from before the move. This works only once the move is committed.
