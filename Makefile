# =============================================================================
# RevenueGuard — Developer Makefile
# =============================================================================
# Usage: make <target>
# Run `make help` to see all available targets.

.PHONY: help dev dev-bg stop logs build test lint migrate seed \
        shell-api shell-db shell-ch reset-db create-topics \
        ci-test ci-lint docker-build-api docker-build-frontend

# Default target
.DEFAULT_GOAL := help

# Colors
CYAN  := \033[36m
RESET := \033[0m
BOLD  := \033[1m

help: ## Show this help message
	@echo ""
	@echo "$(BOLD)RevenueGuard — Dev Commands$(RESET)"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  $(CYAN)%-20s$(RESET) %s\n", $$1, $$2}'
	@echo ""

# -----------------------------------------------
# Docker dev environment
# -----------------------------------------------

dev: ## Start full dev stack (foreground)
	@echo "Starting RevenueGuard dev stack..."
	docker compose up

dev-bg: ## Start full dev stack (background)
	@echo "Starting RevenueGuard dev stack in background..."
	docker compose up -d
	@echo "API: http://localhost:3000"
	@echo "Frontend: http://localhost:5173"
	@echo "ClickHouse: http://localhost:8123"

stop: ## Stop all containers
	docker compose down

stop-clean: ## Stop containers and remove volumes (WARNING: deletes all data)
	docker compose down -v

logs: ## Tail logs from all containers
	docker compose logs -f

logs-api: ## Tail API logs only
	docker compose logs -f api

logs-consumer: ## Tail Karafka consumer logs only
	docker compose logs -f consumer

logs-sidekiq: ## Tail Sidekiq logs only
	docker compose logs -f sidekiq

# -----------------------------------------------
# Database
# -----------------------------------------------

migrate: ## Run pending database migrations
	docker compose exec api bundle exec rails db:migrate

migrate-status: ## Show migration status
	docker compose exec api bundle exec rails db:migrate:status

seed: ## Load development seed data
	docker compose exec api bundle exec rails db:seed

reset-db: ## Drop, recreate, migrate, and seed the dev database (WARNING: destroys data)
	docker compose exec api bundle exec rails db:drop db:create db:migrate db:seed

rollback: ## Rollback the last migration
	docker compose exec api bundle exec rails db:rollback

# -----------------------------------------------
# Kafka
# -----------------------------------------------

create-topics: ## Create required Kafka topics
	@echo "Creating Kafka topics..."
	docker compose exec kafka kafka-topics \
		--bootstrap-server localhost:9092 \
		--create --if-not-exists \
		--topic billing.events.v1 \
		--partitions 12 \
		--replication-factor 1
	docker compose exec kafka kafka-topics \
		--bootstrap-server localhost:9092 \
		--create --if-not-exists \
		--topic anomaly.alerts.v1 \
		--partitions 6 \
		--replication-factor 1
	docker compose exec kafka kafka-topics \
		--bootstrap-server localhost:9092 \
		--create --if-not-exists \
		--topic audit.requests.v1 \
		--partitions 3 \
		--replication-factor 1
	@echo "Topics created."

list-topics: ## List all Kafka topics
	docker compose exec kafka kafka-topics \
		--bootstrap-server localhost:9092 \
		--list

# -----------------------------------------------
# Testing
# -----------------------------------------------

test: ## Run full test suite (RSpec + frontend Vitest)
	$(MAKE) test-backend
	$(MAKE) test-frontend

test-backend: ## Run Rails RSpec tests
	docker compose exec api bundle exec rspec --format progress

test-frontend: ## Run frontend Vitest tests
	docker compose exec frontend npm run test

test-backend-coverage: ## Run RSpec tests with coverage report
	docker compose exec api bundle exec rspec --format documentation --coverage

# -----------------------------------------------
# Linting
# -----------------------------------------------

lint: ## Run all linters
	$(MAKE) lint-backend
	$(MAKE) lint-frontend

lint-backend: ## Run RuboCop
	docker compose exec api bundle exec rubocop --parallel

lint-backend-fix: ## Run RuboCop with auto-correct
	docker compose exec api bundle exec rubocop -A

lint-frontend: ## Run ESLint + Prettier check
	docker compose exec frontend npm run lint
	docker compose exec frontend npm run format:check

lint-frontend-fix: ## Fix ESLint + Prettier issues
	docker compose exec frontend npm run lint:fix
	docker compose exec frontend npm run format

# -----------------------------------------------
# Shell access
# -----------------------------------------------

shell-api: ## Open Rails console
	docker compose exec api bundle exec rails console

shell-api-bash: ## Open bash shell in API container
	docker compose exec api bash

shell-db: ## Open psql shell
	docker compose exec db psql -U revenueguard -d revenueguard_development

shell-ch: ## Open ClickHouse shell
	docker compose exec clickhouse clickhouse-client --database revenueguard_dev

shell-redis: ## Open Redis CLI
	docker compose exec redis redis-cli

# -----------------------------------------------
# Build
# -----------------------------------------------

build: ## Production build (Docker images)
	$(MAKE) docker-build-api
	$(MAKE) docker-build-frontend

docker-build-api: ## Build production API Docker image
	docker build -t revenueguard-api:latest ./backend

docker-build-frontend: ## Build production frontend Docker image
	docker build -t revenueguard-frontend:latest ./frontend

frontend-build: ## Build frontend static assets
	docker compose exec frontend npm run build

# -----------------------------------------------
# Setup
# -----------------------------------------------

setup: ## Full first-time setup (copy .env.example, start services, migrate, seed)
	@test -f .env || cp .env.example .env && echo ".env created from .env.example — please fill in secrets"
	docker compose pull
	$(MAKE) dev-bg
	@echo "Waiting for services to be healthy..."
	@sleep 20
	$(MAKE) migrate
	$(MAKE) create-topics
	$(MAKE) seed
	@echo ""
	@echo "$(BOLD)Setup complete!$(RESET)"
	@echo "  API:       http://localhost:3000"
	@echo "  Frontend:  http://localhost:5173"
	@echo "  ClickHouse: http://localhost:8123"

# -----------------------------------------------
# CI targets (used in GitHub Actions)
# -----------------------------------------------

ci-test: ## Run tests in CI environment
	bundle exec rspec --format progress --format RspecJunitFormatter --out test-results/rspec.xml

ci-lint: ## Run linting in CI environment
	bundle exec rubocop --parallel --format json --out rubocop-report.json
