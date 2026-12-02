# 01: Playwright MCP for GUI checks as a test user

**What to build:** Claude tests the chat page the way a user does. Through a Playwright MCP server running in Docker, it signs in with the real WorkOS AuthKit sign-in as Claude test user 1 or 2, asks a question, and reads the answer and the trace panel. The test users' emails and passwords never appear in the transcript. API checks stay with `chat-as.sh`; this covers the GUI only.

**Blocked by:** None (can start immediately)

**Status:** done

## Decisions

- Playwright MCP runs as an always-on compose service that shares agent-app's network, so the browser opens the app at `http://localhost:8080`: the WorkOS redirect address, and a secure context for PKCE. Claude Code reaches it over HTTP through a checked-in `.mcp.json`. Rebuilding agent-app means recreating the Playwright service.
- Credentials come from the git-ignored `.env.claude`, mounted as Playwright MCP's secrets file. Claude types the secret names; the server fills in the values and masks them in tool output. The values also stay in `~/.zshenv` for `workos-token.sh`.
- Each MCP session starts with a clean browser profile (isolated), so every test goes through the real sign-in.
- Only an allowlist of origins loads: the app, WorkOS and AuthKit, jsDelivr, and Google Fonts. This is a guard rail, not a security boundary: it doesn't check redirects.
- Screenshots go to a git-ignored output folder on the host and are not returned to the model, because they show the real email in the pixels. The OAuth `code` URL parameter is redacted.
- Secret-file guard: the AGENTS.md rule says never print `.env`, `.env.claude`, `.tokens/` or any secret value (read only variable names), and project permission settings deny reading those files.
- The sign-in screenshot is named `successful-sign-in-user<n>-<ISO 8601 basic UTC>.png`.
- AGENTS.md has a short "Test the chat page in a browser" section (sign-in, screenshot, asking a question, waiting for the answer, reading the result). No project skill.

## Acceptance criteria

- [x] After `docker compose up -d --build` and a Claude Code restart, the Playwright tools are available in Claude Code.
- [x] Claude signs in at `http://localhost:8080` as test user 1 by typing the secret names, and the page shows the signed-in account.
- [x] "What stocks do I hold?" shows user 1's holdings, and the trace panel shows Portfolio agent → `getHoldings`.
- [x] After signing out and in as test user 2, the same question shows user 2's holdings.
- [x] A screenshot named `successful-sign-in-user<n>-<timestamp>.png` is saved in the output folder for each user.
- [x] No email or password value appears in the transcript.
- [x] A request to an origin outside the allowlist is blocked.

## Comments

- 2026-11-29: Verified with Playwright MCP v0.0.86. Over raw MCP calls: user 1 saw AAPL 50, MSFT 30 and NVDA 20, and user 2 saw JPM 40 and XOM 60, each with Portfolio agent → `getHoldings()` and `cached: no`. `https://example.com` failed with `ERR_BLOCKED_BY_CLIENT`. On the AuthKit page, only WorkOS's Sentry telemetry was blocked, and sign-in still worked. After the Claude Code restart, a sign-in as user 1 through the real Playwright tools passed, and its screenshot was saved.
