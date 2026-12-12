#!/usr/bin/env bash
# One-time replica-set initiation. Idempotent: exits cleanly if rs0 already has a primary.
#
# The upstream entrypoint creates the root user on a temporary mongod that it starts *without*
# --replSet, so the user exists before the replica set does. That is why this script can
# authenticate as root here, against a not-yet-initiated member.
set -euo pipefail

CONTAINER="${MONGO_CONTAINER:-mongodb}"
MEMBER_HOST="${MONGO_MEMBER_HOST:-mongodb:27017}"
ENV_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/docker/.env"

[ -f "$ENV_FILE" ] || { echo "Error: $ENV_FILE not found — run scripts/seed-root.sh first." >&2; exit 1; }
set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a
: "${MONGO_ROOT_PASSWORD:?MONGO_ROOT_PASSWORD is empty in docker/.env}"
MONGO_ROOT_USERNAME="${MONGO_ROOT_USERNAME:-root}"

mongo_eval() {  # credentials expand inside the container, never in the host's argv
  docker exec -e U="$MONGO_ROOT_USERNAME" -e P="$MONGO_ROOT_PASSWORD" -e JS="$1" "$CONTAINER" \
    bash -c 'exec mongosh --quiet -u "$U" -p "$P" --authenticationDatabase admin --eval "$JS"'
}

echo "==> waiting for mongod to accept connections..."
for _ in $(seq 1 60); do
  docker exec "$CONTAINER" mongosh --quiet --eval 'db.adminCommand("ping").ok' >/dev/null 2>&1 && break
  sleep 2
done

echo "==> checking replica set state..."
# rs.status() throws NotYetInitialized (code 94) before rs.initiate().
state=$(mongo_eval 'try { rs.status().myState } catch (e) { e.code }' | tr -d '\r')

if [ "$state" = "94" ]; then
  echo "==> initiating replica set rs0 with member ${MEMBER_HOST}"
  mongo_eval "rs.initiate({_id:'rs0',members:[{_id:0,host:'${MEMBER_HOST}'}]})"
else
  echo "==> replica set already initiated (myState=${state}) — nothing to do"
fi

echo "==> waiting for PRIMARY..."
for _ in $(seq 1 30); do
  [ "$(mongo_eval 'db.hello().isWritablePrimary' | tr -d '\r')" = "true" ] && {
    echo "==> rs0 has a primary."
    exit 0
  }
  sleep 2
done

echo "Error: replica set did not reach PRIMARY in 60s. Check: docker logs ${CONTAINER}" >&2
exit 1
