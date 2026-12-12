#!/usr/bin/env bash
# Entrypoint for the `mongo-backup` sidecar.
#
# Loops forever: mongodump the whole cluster to a gzipped archive in /backups, then prune
# archives older than BACKUP_RETENTION_DAYS. /backups is a named volume — this service is
# executor-managed and therefore must never carry a host bind mount (see docker-compose.yml).
set -euo pipefail

: "${MONGO_ROOT_USERNAME:?MONGO_ROOT_USERNAME required}"
: "${MONGO_ROOT_PASSWORD:?MONGO_ROOT_PASSWORD required}"

MONGO_HOST="${MONGO_HOST:-mongodb:27017}"
BACKUP_DIR="${BACKUP_DIR:-/backups}"
BACKUP_INTERVAL_SECONDS="${BACKUP_INTERVAL_SECONDS:-86400}"
BACKUP_RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-7}"

log() { printf '%s [backup] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }

# mongodump takes credentials on argv, which exposes them in this container's process list.
# A --config file keeps the password out of argv entirely. tmpfs-backed, mode 600.
CONFIG_FILE="$(mktemp)"
chmod 600 "$CONFIG_FILE"
trap 'rm -f "$CONFIG_FILE"' EXIT
printf 'password: %s\n' "$MONGO_ROOT_PASSWORD" > "$CONFIG_FILE"

mkdir -p "$BACKUP_DIR"

log "starting: host=${MONGO_HOST} interval=${BACKUP_INTERVAL_SECONDS}s retention=${BACKUP_RETENTION_DAYS}d"

while true; do
  stamp="$(date -u +%Y%m%dT%H%M%SZ)"
  archive="${BACKUP_DIR}/mongo-${stamp}.archive.gz"

  log "dumping to $(basename "$archive")"
  if mongodump \
      --host "$MONGO_HOST" \
      --username "$MONGO_ROOT_USERNAME" \
      --config "$CONFIG_FILE" \
      --authenticationDatabase admin \
      --archive="$archive" \
      --gzip \
      --quiet; then
    log "dump ok ($(du -h "$archive" | cut -f1))"
  else
    # Don't exit: a transient failure (mongod restarting, election in progress) must not
    # kill the sidecar and stop all future backups. restart: unless-stopped would recover,
    # but a crash loop obscures the next successful run in the logs.
    log "ERROR: dump failed; removing partial archive and retrying next cycle"
    rm -f "$archive"
  fi

  # -mtime +N is "strictly older than N days"; with N=7 a daily cycle keeps 7 usable archives.
  deleted=$(find "$BACKUP_DIR" -maxdepth 1 -name 'mongo-*.archive.gz' \
    -mtime "+${BACKUP_RETENTION_DAYS}" -print -delete | wc -l | tr -d ' ')
  [ "$deleted" -gt 0 ] && log "pruned ${deleted} archive(s) older than ${BACKUP_RETENTION_DAYS}d"

  sleep "$BACKUP_INTERVAL_SECONDS"
done
