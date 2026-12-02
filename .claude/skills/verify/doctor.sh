#!/usr/bin/env bash
# Read-only check that the local Docker stack is worth driving. Prints one line per check and
# exits non-zero if any check fails. Never prints a secret value: variables are checked by name.
#
# Usage: .claude/skills/verify/doctor.sh
set -uo pipefail
cd "$(dirname "$0")/../../.."

failures=0
pass() { printf 'ok    %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; failures=$((failures + 1)); }
warn() { printf 'warn  %s\n' "$1"; }

for service in postgres market-data-mcp filings-mcp portfolio-mcp agent-app playwright-mcp; do
  state=$(docker compose ps --format '{{.State}}' "$service" 2>/dev/null)
  if [ "$state" = "running" ]; then pass "$service running"; else fail "$service not running (${state:-absent})"; fi
done

for port in 8080 8081 8082 8084; do
  status=$(curl -s -m 5 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/actuator/health")
  if [ "$status" = "200" ]; then pass "health :$port"; else fail "health :$port returned ${status}"; fi
done

mcp_status=$(curl -s -m 5 -o /dev/null -w '%{http_code}' -X POST http://127.0.0.1:8931/mcp \
  -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"doctor","version":"1"}}}')
if [ "$mcp_status" = "200" ]; then pass "playwright-mcp answers on :8931"; else fail "playwright-mcp on :8931 returned ${mcp_status} (recreate it after an agent-app rebuild)"; fi

for variable in WORKOS_CLIENT_ID WORKOS_API_KEY CLAUDE_TEST_USER_1_EMAIL CLAUDE_TEST_USER_1_PASSWORD \
  CLAUDE_TEST_USER_2_EMAIL CLAUDE_TEST_USER_2_PASSWORD; do
  if [ -n "${!variable:-}" ]; then pass "env $variable set"; else fail "env $variable not set"; fi
done

for variable in CLAUDE_TEST_USER_1_EMAIL CLAUDE_TEST_USER_1_PASSWORD CLAUDE_TEST_USER_2_EMAIL CLAUDE_TEST_USER_2_PASSWORD; do
  if cut -d= -f1 .env.claude 2>/dev/null | grep -qx "$variable"; then pass ".env.claude has $variable"; else fail ".env.claude lacks $variable"; fi
done

for user_number in 1 2; do
  if scripts/workos-token.sh "$user_number" >/dev/null 2>&1; then pass "WorkOS token for test user $user_number"; else fail "WorkOS sign-in failed for test user $user_number"; fi
done

# A source file newer than the running container's image means the change under test is not deployed.
for service in agent-app market-data-mcp filings-mcp portfolio-mcp; do
  image=$(docker compose images -q "$service" 2>/dev/null | head -1)
  [ -n "$image" ] || continue
  built=$(docker image inspect -f '{{.Created}}' "$image")
  newer=$(find "$service/src" common/src -type f -newermt "$built" 2>/dev/null | head -1)
  if [ -n "$newer" ]; then warn "$service image older than $newer: rebuild before verifying"; else pass "$service image current"; fi
done

exit "$failures"
