#!/usr/bin/env bash
# Prints agent-app's most recent answerProvenance log line (traceId plus eventData) as one JSON line:
# which agents and tools produced the answer, cache outcome, guardrail result, tokens and duration.
#
# Usage: .claude/skills/verify/last-provenance.sh [since, default 5m]
set -euo pipefail
cd "$(dirname "$0")/../../.."
docker compose logs --no-log-prefix --since "${1:-5m}" agent-app |
  grep '"eventName":"answerProvenance"' | tail -1 | jq -c '{traceId, eventData}'
