---
name: verify
description: Drive the running Stock Research Agent (Docker Compose stack) as a signed-in WorkOS test user and prove a feature works end to end, through the chat API (scripts/chat-as.sh) or the chat page in a real browser (Playwright MCP). Use before committing any change to agent-app, an MCP server, the chat page or docker-compose.yml, and whenever asked to verify, smoke test or check a feature in the real app.
---

# Verify the Stock Research Agent

Prove a change in the real app, not through unit tests alone: deploy it to the local stack, drive the user path, and report evidence. The feature map in [features/README.md](features/README.md) lists what to drive and the end state that proves each feature. Run this before committing a change.

## Surfaces

- **Chat API** (`POST /api/chat`) through `scripts/chat-as.sh`: the default for agent, tool, cache and guardrail behaviour.
- **Chat page** at `http://localhost:8080` through the Playwright MCP (`mcp__playwright__*` tools): use it for anything the user sees in the page, such as sign-in, the answer, the trace panel or the cached badge.
- Logs: `answerProvenance`, one line per run, says which agents and tools produced the answer. Grafana at `http://localhost:3000` (Loki and Tempo) shows the full logs and traces.

## Launch

The whole stack runs in Docker Compose; there is one shared instance with fixed ports.

```bash
docker compose up -d --build                                     # everything (first run, or many modules changed)
docker compose up -d --build --no-deps <service>                 # deploy one changed app
docker compose up -d --force-recreate --no-deps playwright-mcp   # always after rebuilding agent-app (it shares agent-app's network)
```

Ready when `doctor.sh` passes. agent-app starts last, after Postgres and all three MCP servers are healthy; allow about a minute after a full build.

## Doctor

Run first, and again whenever anything looks off:

```bash
.claude/skills/verify/doctor.sh
```

It checks, without printing secrets, that every service is running and healthy, that Playwright MCP answers on `:8931`, that the test-user variables are set in the environment and in `.env.claude`, that both test users can get a WorkOS token, and that no app's image is older than its source (`warn ... rebuild before verifying`). A warning means the code under test is not deployed: rebuild before driving. If the `mcp__playwright__*` tools are missing in Claude Code, the server was down when the session started; start the stack, then ask the user to restart Claude Code.

## Drive

### Chat API

```bash
scripts/chat-as.sh <1|2> "<prompt>"         # prints the JSON response, then http=<status> time=<s>
.claude/skills/verify/last-provenance.sh    # the latest answerProvenance line: traceId and eventData
curl -H @"$(scripts/workos-token.sh 2)" ...  # any other call as a test user; the script prints a header-file path
```

- Response fields: `answer`, `toolsCalled` (`agentName`, `name`, `arguments`) and `cached`.
- `answerProvenance` `eventData`: `agentsUsed` (agent, `promptId`, `toolsUsed`), `cacheOutcome` (`HIT`, `MISS`, `SKIPPED`), `inputGuardrail` (`PASSED`, `SKIPPED`, `INJECTION`, `ADVICE`), `tokensSaved` on a hit, `modelByAgent`, `tokensByAgent` and `completeExecDurationTimeMs`.
- `workos-token.sh` reuses the token saved in `.tokens/` while it has more than 5 minutes left.

### Chat page (Playwright MCP)

Each MCP session starts signed out with a clean profile. The browser loads only the origins in `--allowed-origins` in docker-compose.yml; add one there if the page gains a CDN.

1. `browser_navigate` to `http://localhost:8080`, then `browser_click` target `#sign-in`.
2. On the WorkOS page, `browser_type` target `input[name=email]` with text `CLAUDE_TEST_USER_<n>_EMAIL` and `submit: true`, then target `input[type=password]` with text `CLAUDE_TEST_USER_<n>_PASSWORD` and `submit: true`. Type the secret **names**. The server fills in the values and shows them as `<secret>…</secret>`. Never type a real value.
3. Signed in: `browser_snapshot` target `#account` shows `<secret>CLAUDE_TEST_USER_<n>_EMAIL</secret>` and a `Sign out` button.
4. Ask: `browser_type` target `#prompt-input` with the prompt and `submit: true`. A "Try asking" card only fills the box: `browser_click` target `.example-prompt:has-text("<prompt>")`, then `browser_press_key` `Enter`.
5. Wait: `browser_wait_for` with `textGone: "Thinking…"` (with the ellipsis; plain `"Thinking"` can return while the answer is still loading). Each call waits at most 30 s, so repeat it for slow answers. If the snapshot in step 6 still shows `Thinking…`, wait again.
6. Read: `browser_snapshot` target `#signed-in` (not `main`: the signed-out hero is a second `main`). The answer is under the `Answer` heading. The `How this answer was made` panel lists each agent → tool and shows `cached: yes` or `cached: no`. Errors appear in `#error-card`.
7. Switch user: `browser_click` target `#sign-out`, then start again at step 1.

## Evidence

- **API:** quote the `chat-as.sh` output (body and `http=` line) and the matching `last-provenance.sh` line in the report.
- **Page:** quote the snapshot of the answer and the trace panel, and save a screenshot with `browser_take_screenshot` (`filename: <feature-id>-user<n>-<UTC from date -u +%Y%m%dT%H%M%SZ>.png`, for example `successful-sign-in-user1-20261129T234926Z.png` after signing in). Screenshots land in `.playwright-output/` (git-ignored). They are not returned to Claude, because they show the real email, so judge the page from snapshots.
- Proof standards:
  - Drive the real user path: the page or `POST /api/chat` with a real WorkOS token. Never use test-only endpoints, fake models or direct database edits.
  - Capture the action and the resulting state. For agent behaviour, that means the answer plus the provenance line, not the answer text alone.
  - Check the side effect behind what's visible: `cacheOutcome` for caching, `agentsUsed` for routing, user 2's data for isolation.
  - Report every feature-map entry point you did not drive as not verified. Never count a different path as proof.

## Cleanup

- `browser_close` at the end of a browser run.
- Leave the stack running: it is the user's shared dev instance. Run `docker compose down` only if the user asks, because it also wipes the database and the logs.
- Keep `.playwright-output/`: it holds the evidence.
- If you cleared the semantic cache (see [filings-and-cache](features/filings-and-cache.md)), say so in the report.

## Rules

- Never print, `cat` or log `.env`, `.env.claude`, `.tokens/`, a token or any secret value. Read only variable names (`cut -d= -f1`).
- The local stack makes real Anthropic, Finnhub and EDGAR calls. Drive the features the change touches, not the whole map every time.
- Don't hide flakiness with sleeps or retries. If a check still fails after three rounds of fixes, stop and bring the user in with the evidence.
- When a check here goes stale or a feature is added, update the feature map in the same change. Prune entries nobody needs.
