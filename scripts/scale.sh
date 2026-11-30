#!/usr/bin/env bash
# Scale the Node.js app horizontally and let the load balancer pick up the change.
# Usage: scripts/scale.sh 4
set -euo pipefail
cd "$(dirname "$0")/.."
DOCKER="docker"; docker info >/dev/null 2>&1 || DOCKER="sudo docker"
N="${1:?usage: scripts/scale.sh <number of app replicas>}"
case "$N" in ''|*[!0-9]*|0) echo "replicas must be a positive integer" >&2; exit 1 ;; esac

$DOCKER compose up -d --scale "app=$N" --no-recreate --wait --wait-timeout 120
$DOCKER compose exec -T lb nginx -s reload       # re-resolve "app" to the new set of IPs
sed -i.bak "s/^APP_REPLICAS=.*/APP_REPLICAS=$N/" .env && rm -f .env.bak   # keep it on re-provision
echo "app now runs $N replicas behind the load balancer:"
$DOCKER compose ps app --format '  {{.Name}}  {{.Status}}'
