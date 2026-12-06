# How It Works

A short guide to the main parts of the agent app.

## Request flow

Classifier → input guardrail → semantic cache → Supervisor → output guardrail.

See [ChatController.java](../agent-app/src/main/java/info/saagar/stockagent/controller/ChatController.java).

## Where agents and tools live

- All agents run in `agent-app`. The MCP servers hold only tools and do no LLM reasoning.
- Agent interfaces (with `@SystemMessage`) are in [agent/](../agent-app/src/main/java/info/saagar/stockagent/agent/).
- Agent wiring is in [config/](../agent-app/src/main/java/info/saagar/stockagent/config/): one config class per agent sets its model and tool allowlist, `McpClientConfig` builds the MCP clients, and `SupervisorAgentConfig` builds the Supervisor.
- Tools are `@Tool` methods in each MCP server, served over `POST /mcp`:
  - `market-data-mcp`: [MarketDataTools.java](../market-data-mcp/src/main/java/info/saagar/stockagent/marketdata/tool/MarketDataTools.java)
  - `filings-mcp`: [FilingsTools.java](../filings-mcp/src/main/java/info/saagar/stockagent/filings/tool/FilingsTools.java)
  - `portfolio-mcp`: [PortfolioTools.java](../portfolio-mcp/src/main/java/info/saagar/stockagent/portfolio/tool/PortfolioTools.java)
- Why the split: agents never call data providers directly, and upstream API keys stay inside the MCP servers (spec FR-1, MCP-1).

## Supervisor agent

- The Supervisor is LangChain4j's built-in supervisor agent, from the `langchain4j-agentic` module. No routing code is hand-written.
- It is created with `AgenticServices.supervisorBuilder()` in [SupervisorAgentConfig.java](../agent-app/src/main/java/info/saagar/stockagent/config/SupervisorAgentConfig.java):

```java
return AgenticServices.supervisorBuilder()
    .name("supervisor")
    .chatModel(supervisorChatModel)                         // model set in application.yml
    .subAgents(filingsAgent, marketDataAgent, portfolioAgent)
    .responseStrategy(SupervisorResponseStrategy.SUMMARY)   // the planner merges the answers
    .supervisorContext(supervisorPrompt)                    // prompts/supervisor-v2.txt
    .maxAgentsInvocations(maxSteps)                         // limits agent calls per run
    .output(scope -> researchAnswerGuardrail.validate(...).successfulText())  // output guardrail
    .listener(agentProvenanceListener)
    .build();
```

- It calls three specialist subagents:
  - **Filings analyst** ([FilingsAgent.java](../agent-app/src/main/java/info/saagar/stockagent/agent/FilingsAgent.java)): 10-K, 10-Q and 8-K filings, and XBRL numbers.
  - **Market data agent** ([MarketDataAgent.java](../agent-app/src/main/java/info/saagar/stockagent/agent/MarketDataAgent.java)): quotes, company profiles, news, earnings dates and key metrics.
  - **Portfolio agent** ([PortfolioAgent.java](../agent-app/src/main/java/info/saagar/stockagent/agent/PortfolioAgent.java)): the user's holdings and watchlist.
- How it delegates: a planner LLM reads each subagent's `@Agent(description = ...)` and returns routing JSON that names the next agent and its sub-question. It repeats this until every part of the question has an answer.
- The routing rules are in the prompt, not in code: [supervisor-v2.txt](../agent-app/src/main/resources/prompts/supervisor-v2.txt).

A subagent is an annotated interface:

```java
@Agent(name = "market-data",
       description = "Answers questions about a US-listed stock's current price quote, ...")
@SystemMessage(fromResource = "prompts/market-data-agent-v3.txt")
@UserMessage("{{request}}")
String answer(@V("request") String request);   // the Supervisor's sub-question
```

## Tools come only from MCP servers

- Agents have no local `@Tool` classes. Each agent gets its tools from its own MCP server, filtered by a per-agent allowlist in [application.yml](../agent-app/src/main/resources/application.yml).
- Example from [MarketDataAgentConfig.java](../agent-app/src/main/java/info/saagar/stockagent/config/MarketDataAgentConfig.java):

```java
McpToolProvider.builder()
    .mcpClients(marketDataMcpClient)
    .filterToolNames(agentProperties.forAgent("market-data").allowedTools())
    .build();
```

| Agent | MCP server | Allowed tools |
|---|---|---|
| Filings analyst | `filings-mcp` | `listFilings`, `getCompanyFacts`, `searchFilings` |
| Market data agent | `market-data-mcp` | `getQuote`, `getCompanyProfile`, `getCompanyNews`, `getMarketNews`, `getEarningsCalendar`, `getBasicFinancials` |
| Portfolio agent | `portfolio-mcp` | `getHoldings`, `getWatchlist` |

## Prompt classifier

- The classifier is not an agent. It is one LLM call with structured output that runs before the Supervisor, in [PromptClassifier.java](../agent-app/src/main/java/info/saagar/stockagent/classifier/PromptClassifier.java).
- It returns four fields:

```java
public record Classification(
    FreshnessClass freshness,     // REAL_TIME (never cached) or CACHEABLE
    List<String> tickers,         // "Apple" → AAPL; the cache needs the exact same ticker set
    Boolean injectionSuspected,   // input guardrail → refusal
    Boolean adviceRequest) {}     // input guardrail → refusal
```

- It does not route. It decides whether the semantic cache is used and whether the input guardrail refuses the prompt.
- If the call fails, the freshness class is missing or a ticker is invalid, the prompt is treated as `REAL_TIME` and the cache is skipped. If the guardrail flags are missing, the guardrail fails open and the agents still run.
