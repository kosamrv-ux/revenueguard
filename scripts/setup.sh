#!/usr/bin/env bash
# =============================================================================
# RevenueGuard — Development Environment Setup
# =============================================================================
# Run this once after cloning the repository.
# Usage: bash scripts/setup.sh
# =============================================================================

set -euo pipefail

CYAN='\033[36m'
GREEN='\033[32m'
YELLOW='\033[33m'
RED='\033[31m'
BOLD='\033[1m'
RESET='\033[0m'

info()    { echo -e "${CYAN}[setup]${RESET} $*"; }
success() { echo -e "${GREEN}[ok]${RESET} $*"; }
warn()    { echo -e "${YELLOW}[warn]${RESET} $*"; }
error()   { echo -e "${RED}[error]${RESET} $*"; exit 1; }

echo ""
echo -e "${BOLD}RevenueGuard — Development Setup${RESET}"
echo "=============================================="
echo ""

# -----------------------------------------------
# Check prerequisites
# -----------------------------------------------

info "Checking prerequisites..."

if ! command -v docker &>/dev/null; then
  error "Docker is not installed. Install Docker Desktop from https://www.docker.com/products/docker-desktop"
fi

if ! command -v docker compose &>/dev/null; then
  error "Docker Compose v2 is not installed. Update Docker Desktop."
fi

DOCKER_COMPOSE_VERSION=$(docker compose version --short 2>/dev/null || echo "0")
info "Docker Compose version: ${DOCKER_COMPOSE_VERSION}"

if ! command -v git &>/dev/null; then
  error "Git is not installed."
fi

success "Prerequisites OK"

# -----------------------------------------------
# Environment file
# -----------------------------------------------

if [[ -f ".env" ]]; then
  warn ".env already exists — skipping copy. Review .env.example for new variables."
else
  info "Copying .env.example to .env..."
  cp .env.example .env
  success ".env created. Open it and fill in your Stripe and Chargebee keys."
fi

# -----------------------------------------------
# Pull Docker images
# -----------------------------------------------

info "Pulling Docker images (this may take a few minutes on first run)..."
docker compose pull --quiet
success "Docker images pulled"

# -----------------------------------------------
# Start infrastructure services
# -----------------------------------------------

info "Starting infrastructure services (PostgreSQL, Redis, ClickHouse, Kafka)..."
docker compose up -d db redis clickhouse zookeeper kafka

info "Waiting for services to become healthy..."
MAX_WAIT=120
ELAPSED=0
INTERVAL=5

while true; do
  HEALTHY=$(docker compose ps --format json 2>/dev/null | \
    python3 -c "
import sys, json
services = [json.loads(l) for l in sys.stdin if l.strip()]
needed = {'db', 'redis', 'clickhouse', 'kafka'}
healthy = {s['Service'] for s in services if s.get('Health') == 'healthy' or s.get('Status', '').startswith('Up')}
print('yes' if needed.issubset(healthy) else 'no')
" 2>/dev/null || echo "no")

  if [[ "${HEALTHY}" == "yes" ]]; then
    break
  fi

  if [[ ${ELAPSED} -ge ${MAX_WAIT} ]]; then
    error "Services did not become healthy within ${MAX_WAIT}s. Check 'docker compose logs'."
  fi

  info "Waiting for services... (${ELAPSED}s elapsed)"
  sleep ${INTERVAL}
  ELAPSED=$((ELAPSED + INTERVAL))
done

success "Infrastructure services are healthy"

# -----------------------------------------------
# Database setup
# -----------------------------------------------

info "Running database migrations..."
docker compose run --rm api bundle exec rails db:create db:migrate
success "Database migrated"

# -----------------------------------------------
# Kafka topics
# -----------------------------------------------

info "Creating Kafka topics..."
sleep 10  # Kafka needs a few extra seconds after health check

docker compose exec kafka kafka-topics \
  --bootstrap-server localhost:9092 \
  --create --if-not-exists \
  --topic billing.events.v1 \
  --partitions 12 \
  --replication-factor 1 2>/dev/null || warn "Could not create Kafka topics — may already exist"

docker compose exec kafka kafka-topics \
  --bootstrap-server localhost:9092 \
  --create --if-not-exists \
  --topic anomaly.alerts.v1 \
  --partitions 6 \
  --replication-factor 1 2>/dev/null || true

docker compose exec kafka kafka-topics \
  --bootstrap-server localhost:9092 \
  --create --if-not-exists \
  --topic audit.requests.v1 \
  --partitions 3 \
  --replication-factor 1 2>/dev/null || true

success "Kafka topics created"

# -----------------------------------------------
# Seed data
# -----------------------------------------------

info "Loading seed data..."
docker compose run --rm api bundle exec rails db:seed
success "Seed data loaded"

# -----------------------------------------------
# Start full stack
# -----------------------------------------------

info "Starting full development stack..."
docker compose up -d
success "All services started"

# -----------------------------------------------
# Summary
# -----------------------------------------------

echo ""
echo -e "${BOLD}${GREEN}Setup complete!${RESET}"
echo ""
echo "  API:           http://localhost:3000"
echo "  Frontend:      http://localhost:5173"
echo "  ClickHouse:    http://localhost:8123"
echo "  Kafka UI:      http://localhost:9001  (run: docker compose --profile tools up -d kafdrop)"
echo ""
echo "  Login credentials (from seed data):"
echo "    Owner:    admin@demo-acme.io / Password1!"
echo "    Analyst:  analyst@demo-acme.io / Password1!"
echo ""
echo -e "  Run ${CYAN}make help${RESET} for available commands."
echo ""
