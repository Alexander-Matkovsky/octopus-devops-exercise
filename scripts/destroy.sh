#!/usr/bin/env bash
# Tear everything down, including the DB volume, so the next provision starts from scratch.
set -euo pipefail
cd "$(dirname "$0")/.."
DOCKER="docker"; docker info >/dev/null 2>&1 || DOCKER="sudo docker"
$DOCKER compose down -v --remove-orphans
