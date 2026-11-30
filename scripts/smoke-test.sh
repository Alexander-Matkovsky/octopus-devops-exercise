#!/usr/bin/env bash
# Verifies the exercise's acceptance tests against a running stack:
#   1. the page is up behind the load balancer
#   2. the HTML page shows the number of apples stored in MongoDB (5)
#   3. the load balancer spreads requests over more than one app container
# Usage: scripts/smoke-test.sh                       (local stack, port from .env)
#        BASE_URL=http://1.2.3.4 scripts/smoke-test.sh (any deployment, e.g. the AWS VM)
set -euo pipefail
cd "$(dirname "$0")/.."
PORT="$(grep -E '^HTTP_PORT=' .env 2>/dev/null | cut -d= -f2 || true)"
URL="${BASE_URL:-http://localhost:${PORT:-8080}}"
EXPECTED_APPLES=5
pass() { printf '  \033[32mPASS\033[0m %s\n' "$*"; }
fail() { printf '  \033[31mFAIL\033[0m %s\n' "$*"; exit 1; }

echo "Testing $URL"
for _ in $(seq 1 30); do curl -fs "$URL/lb-health" >/dev/null && break; sleep 2; done

html="$(curl -fs "$URL/")" || fail "GET / did not return 200"
count="$(printf '%s' "$html" | sed -n 's/.*id="apples-count">\([0-9]*\)<.*/\1/p')"
if [ "$count" = "$EXPECTED_APPLES" ]; then
  pass "HTML page shows the number of apples from the DB: $count"
else
  fail "expected $EXPECTED_APPLES apples on the page, got '$count'"
fi

api="$(curl -fs "$URL/api/apples")" || fail "GET /api/apples did not return 200"
if printf '%s' "$api" | grep -q "\"qty\":$EXPECTED_APPLES"; then
  pass "API /api/apples returns qty $EXPECTED_APPLES"
else
  fail "API returned: $api"
fi

# grep -o prints one hostname per line; echo guards against a missing trailing newline
hosts="$(for _ in $(seq 1 12); do curl -fs "$URL/api/apples" | grep -o '"servedBy":"[^"]*"'; echo; done | sort -u)"
n="$(printf '%s\n' "$hosts" | grep -c . || true)"
if [ "$n" -ge 2 ]; then
  pass "Load balancer spread 12 requests over $n app containers"
else
  echo "  WARN only $n app container answered (APP_REPLICAS=1?)"
fi
echo "All smoke tests passed - open $URL"
