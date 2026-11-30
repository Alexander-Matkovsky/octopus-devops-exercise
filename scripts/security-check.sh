#!/usr/bin/env bash
# Checks the running stack against its security design, so the claims in the
# README are tested on every CI run instead of only written down.
set -euo pipefail
cd "$(dirname "$0")/.."
DOCKER="docker"; docker info >/dev/null 2>&1 || DOCKER="sudo docker"
PROJECT=apples
failures=0
pass() { printf '  \033[32mPASS\033[0m %s\n' "$*"; }
fail() { printf '  \033[31mFAIL\033[0m %s\n' "$*"; failures=$((failures + 1)); }
ids() { $DOCKER ps -q --filter "label=com.docker.compose.project=$PROJECT" --filter "label=com.docker.compose.service=$1"; }
field() { $DOCKER inspect -f "$2" "$1"; }
name_of() { local n; n="$(field "$1" '{{.Name}}')"; echo "${n#/}"; }
expect() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (got '$2', want '$3')"; fi; }

echo "Security checks:"
expect "backend network is internal (no internet, no host access)" \
  "$($DOCKER network inspect -f '{{.Internal}}' "${PROJECT}_backend")" true

for c in $(ids mongo) $(ids app); do
  expect "$(name_of "$c") publishes no port to the host" "$($DOCKER port "$c" | wc -l | tr -d ' ')" 0
done

for c in $(ids app); do
  n="$(name_of "$c")"
  user="$(field "$c" '{{.Config.User}}')"
  expect "$n runs as a non-root user" "$([ -n "$user" ] && [ "$user" != root ] && echo yes || echo no)" yes
  expect "$n has a read-only root filesystem" "$(field "$c" '{{.HostConfig.ReadonlyRootfs}}')" true
  expect "$n drops all Linux capabilities" "$(field "$c" '{{.HostConfig.CapDrop}}')" "[ALL]"
  dbuser="$(field "$c" '{{range .Config.Env}}{{println .}}{{end}}' | sed -n 's|^MONGO_URL=mongodb://\([^:]*\):.*|\1|p')"
  expect "$n connects to MongoDB as the least-privilege app user" "$dbuser" apples_app
done

for c in $(ids lb); do
  expect "$(name_of "$c") has a read-only root filesystem" "$(field "$c" '{{.HostConfig.ReadonlyRootfs}}')" true
done

for c in $(ids lb) $(ids app) $(ids mongo); do
  n="$(name_of "$c")"
  expect "$n cannot gain new privileges" "$(field "$c" '{{.HostConfig.SecurityOpt}}')" "[no-new-privileges:true]"
  expect "$n has a memory limit" "$([ "$(field "$c" '{{.HostConfig.Memory}}')" -gt 0 ] && echo yes || echo no)" yes
done

if [ "$failures" -gt 0 ]; then echo "$failures security check(s) failed"; exit 1; fi
echo "All security checks passed"
