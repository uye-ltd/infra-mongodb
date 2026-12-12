#!/usr/bin/env bash
# Local development: generate a MongoDB root password into docker/.env (created from
# docker/.env.example if absent). An existing password is kept.
#
# On the server this is not used: the root credentials live in
# /etc/uye-deploy/secrets/mongodb.env, seeded by infra-ansible (playbooks/mongodb.yml).
#
# Usage:  ./scripts/seed-root.sh
set -euo pipefail

ROOT_USERNAME="${MONGO_ROOT_USERNAME:-root}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${REPO_ROOT}/docker/.env"

[ -f "$ENV_FILE" ] || cp "${REPO_ROOT}/docker/.env.example" "$ENV_FILE"
chmod 600 "$ENV_FILE"

if grep -q '^MONGO_ROOT_PASSWORD=.' "$ENV_FILE"; then
  echo "==> docker/.env already has a root password — keeping it"
  exit 0
fi

# Alphanumeric only, so the value is safe in env files and JavaScript literals.
password="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32 || true)"

tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
awk -v u="$ROOT_USERNAME" -v p="$password" '
  /^MONGO_ROOT_USERNAME=/ { print "MONGO_ROOT_USERNAME=" u; seen_u=1; next }
  /^MONGO_ROOT_PASSWORD=/ { print "MONGO_ROOT_PASSWORD=" p; seen_p=1; next }
  { print }
  END {
    if (!seen_u) print "MONGO_ROOT_USERNAME=" u
    if (!seen_p) print "MONGO_ROOT_PASSWORD=" p
  }
' "$ENV_FILE" > "$tmp"
cat "$tmp" > "$ENV_FILE"   # preserve the existing inode and its 600 mode

echo "==> wrote credentials to docker/.env (mode 600)"
echo "    user: ${ROOT_USERNAME}"
