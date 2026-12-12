.PHONY: up down build logs status keyfile init seed-root upgrade backups restore shell

COMPOSE = docker compose -f docker/docker-compose.yml

# `up` never regenerates an existing keyfile, so it is safe to depend on.
up: keyfile
	$(COMPOSE) up -d

down:
	$(COMPOSE) down

build:
	$(COMPOSE) build --pull

logs:
	$(COMPOSE) logs -f mongodb

status:
	@$(COMPOSE) ps
	@./scripts/status.sh

keyfile:
	./scripts/keyfile.sh

# Local development: generate a root password into docker/.env.
seed-root:
	./scripts/seed-root.sh

# One-time: rs.initiate(). Idempotent.
init:
	./scripts/init-mongo.sh

# Local development: deliberate mongod restart onto the current image. On the server mongod is
# upgraded only through infra-ansible (playbooks/mongodb.yml -e mongodb_upgrade=true).
upgrade:
	$(COMPOSE) pull mongodb
	$(COMPOSE) up -d --no-deps mongodb

backups:
	./scripts/restore.sh --list

# Usage: make restore ARCHIVE=mongo-20260709T031500Z.archive.gz DROP=--drop
restore:
	./scripts/restore.sh $(ARCHIVE) $(DROP)

# Authenticated mongosh in the running container.
shell:
	@set -a; . docker/.env; set +a; \
	docker exec -it -e U="$$MONGO_ROOT_USERNAME" -e P="$$MONGO_ROOT_PASSWORD" mongodb \
		bash -c 'exec mongosh -u "$$U" -p "$$P" --authenticationDatabase admin'
