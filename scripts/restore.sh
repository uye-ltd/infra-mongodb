#!/usr/bin/env bash
# Restore a mongodump archive produced by the mongo-backup sidecar.
#
# Archives live in the `infra-mongodb_mongo-backups` named volume, not on the host filesystem,
# so both listing and restoring go through a container that mounts it.
#
# Usage:
#   ./scripts/restore.sh --list
#   ./scripts/restore.sh mongo-20260709T031500Z.archive.gz [--drop]
#
# --drop deletes each collection before restoring it. Without it, mongorestore merges into
# existing data, which is almost never what you want from a full-cluster archive.
set -euo pipefail

BACKUP_VOLUME="${BACKUP_VOLUME:-infra-mongodb_mongo-backups}"
NETWORK="${MONGO_NET:-mongo-net}"
MONGO_HOST="${MONGO_HOST:-mongodb:27017}"
MONGO_IMAGE="${MONGO_IMAGE:-ghcr.io/uye-ltd/mongodb:latest}"
ENV_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/docker/.env"

if [ "${1:-}" = "--list" ]; then
  docker run --rm -v "${BACKUP_VOLUME}:/backups:ro" alpine:3.20 \
    sh -c 'ls -lh /backups/mongo-*.archive.gz 2>/dev/null || echo "no archives yet"'
  exit 0
fi

ARCHIVE="${1:-}"
[ -n "$ARCHIVE" ] || { echo "Usage: $0 --list | $0 <archive> [--drop]" >&2; exit 1; }
DROP=""
[ "${2:-}" = "--drop" ] && DROP="--drop"

[ -f "$ENV_FILE" ] || { echo "Error: $ENV_FILE not found." >&2; exit 1; }
set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a
: "${MONGO_ROOT_PASSWORD:?MONGO_ROOT_PASSWORD is empty in docker/.env}"

echo "==> restoring ${ARCHIVE} into ${MONGO_HOST} ${DROP:+(dropping existing collections)}"
read -r -p "This overwrites live data. Type 'yes' to continue: " confirm
[ "$confirm" = "yes" ] || { echo "aborted"; exit 1; }

# A full-cluster archive contains admin.system.users/roles. Restoring those silently reverts
# every password to its value at dump time — including root's — desynchronizing MongoDB from
# the root-owned secret files and potentially locking you out.
#
# Credentials are seeded by infra-ansible and reconciled by the executor, so a backup has no
# business carrying them. Restore the data; leave the identities alone.
docker run --rm --network "$NETWORK" \
  -v "${BACKUP_VOLUME}:/backups:ro" \
  -e MONGO_HOST_ARG="$MONGO_HOST" \
  -e U="${MONGO_ROOT_USERNAME:-root}" \
  -e P="$MONGO_ROOT_PASSWORD" \
  -e ARCHIVE="$ARCHIVE" \
  -e DROP="$DROP" \
  "$MONGO_IMAGE" \
  bash -c 'exec mongorestore --host "$MONGO_HOST_ARG" -u "$U" -p "$P" \
      --authenticationDatabase admin --gzip --archive="/backups/${ARCHIVE}" ${DROP} \
      --nsExclude "admin.system.users" --nsExclude "admin.system.roles"'

echo "==> restore complete (users/roles left untouched — the executor reasserts them from the server secret files)"
