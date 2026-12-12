#!/usr/bin/env bash
# Print replica-set member states. rs.status() requires clusterMonitor privileges, so this must
# authenticate — an unauthenticated probe errors out and looks identical to "not initiated".
set -uo pipefail

CONTAINER="${MONGO_CONTAINER:-mongodb}"
ENV_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/docker/.env"

if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  echo "(${CONTAINER} is not running — 'make up')"
  exit 0
fi

if [ ! -f "$ENV_FILE" ]; then
  echo "(docker/.env missing — 'make seed-root')"
  exit 0
fi
set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

js='rs.status().members.map(m => "  " + m.name + ": " + m.stateStr).join("\n")'
if ! out=$(docker exec \
      -e U="${MONGO_ROOT_USERNAME:-root}" -e P="${MONGO_ROOT_PASSWORD:-}" -e JS="$js" \
      "$CONTAINER" \
      bash -c 'exec mongosh --quiet -u "$U" -p "$P" --authenticationDatabase admin --eval "$JS"' 2>&1); then
  case "$out" in
    *NotYetInitialized*|*"no replset config"*) echo "(replica set not initiated — 'make init')" ;;
    *"Authentication failed"*)                 echo "(root credentials in docker/.env are wrong — 'make seed-root')" ;;
    *)                                         echo "(could not read replica set status)"; echo "$out" | tail -2 ;;
  esac
  exit 0
fi

echo "replica set rs0:"
echo "$out"
