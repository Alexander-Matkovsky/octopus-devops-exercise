#!/usr/bin/env bash
# Provision the whole stack from scratch on any Linux host (or macOS with Docker).
# Idempotent: safe to run again; it rebuilds and converges to the declared state.
set -euo pipefail
cd "$(dirname "$0")/.."

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
SUDO=""; [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null && SUDO="sudo"

install_docker() {
  log "Docker not found - installing"
  # shellcheck disable=SC1091
  . /etc/os-release
  case "${ID:-}" in
    amzn)  # Amazon Linux: Docker from the distro repo, Compose plugin from its release
      $SUDO dnf install -y docker
      $SUDO mkdir -p /usr/local/lib/docker/cli-plugins
      $SUDO curl -fsSL "https://github.com/docker/compose/releases/latest/download/docker-compose-linux-$(uname -m)" \
        -o /usr/local/lib/docker/cli-plugins/docker-compose
      $SUDO chmod +x /usr/local/lib/docker/cli-plugins/docker-compose ;;
    ubuntu|debian|raspbian|fedora|centos|rhel)  # Docker's official install script
      curl -fsSL https://get.docker.com | $SUDO sh ;;
    *)
      echo "Unsupported distro '${ID:-unknown}': install Docker + the Compose plugin, then re-run." >&2; exit 1 ;;
  esac
  $SUDO systemctl enable --now docker 2>/dev/null || true
}

command -v docker >/dev/null || install_docker
DOCKER="docker"; docker info >/dev/null 2>&1 || DOCKER="$SUDO docker"
$DOCKER compose version >/dev/null

if [ ! -f .env ]; then
  log "Creating .env with random credentials"
  rand() { LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24; }
  sed -e "s/^MONGO_ROOT_PASSWORD=.*/MONGO_ROOT_PASSWORD=$(rand)/" \
      -e "s/^MONGO_APP_PASSWORD=.*/MONGO_APP_PASSWORD=$(rand)/" .env.example > .env
  chmod 600 .env
fi

# Settings passed in the environment (e.g. by CI or the cloud VM) override .env
set_env() { grep -q "^$1=" .env && sed -i.bak "s|^$1=.*|$1=$2|" .env || echo "$1=$2" >> .env; rm -f .env.bak; }
for var in HTTP_PORT APP_REPLICAS APP_IMAGE; do
  if [ -n "${!var:-}" ]; then set_env "$var" "${!var}"; fi
done

# If a prebuilt image is given (CI pushes one to GHCR), deploy that exact artifact;
# otherwise, or if it can't be pulled, build from source.
BUILD="--build"
if grep -q '^APP_IMAGE=' .env; then
  log "Pulling prebuilt app image $(grep '^APP_IMAGE=' .env | cut -d= -f2)"
  if $DOCKER compose pull app; then BUILD="--no-build"; else echo "Pull failed - building from source"; fi
fi

log "Starting containers (waits until every health check passes)"
$DOCKER compose up -d $BUILD --remove-orphans --wait --wait-timeout 180
# nginx resolves the app replicas at start/reload; reload in case their number changed
$DOCKER compose exec -T lb nginx -s reload

log "Running smoke tests"
./scripts/smoke-test.sh

log "Checking the security design"
./scripts/security-check.sh

log "Topology"
./scripts/topology.sh
