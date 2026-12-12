#!/usr/bin/env bash
# Declare a new MongoDB application user: write the user spec into mongodb/users/. No password
# is generated here. After the spec is merged and copied to the server, infra-ansible seeds the
# password into /etc/uye-deploy/secrets/mongodb-users.env on its next run and the executor
# creates the user. This script never touches mongod itself.
#
# Usage:
#   ./scripts/new-db-user.sh my-app                 # readWrite on db "my-app"
#   ./scripts/new-db-user.sh my-app --db orders --role read
set -euo pipefail

NAME="${1:-}"
[ -n "$NAME" ] || { echo "Usage: $0 <user-name> [--db <database>] [--role <role>]" >&2; exit 1; }
shift

# The filename stem must equal the spec's "user" field; it also names the password key
# (MONGO_USER_<UPPER_SNAKE of the filename>) in mongodb-users.env.
case "$NAME" in
  -h|--help) echo "Usage: $0 <user-name> [--db <database>] [--role <role>]"; exit 0 ;;
  -*|*-|*[!a-z0-9-]*) echo "Error: user name must be kebab-case (a-z, 0-9, inner hyphens)." >&2; exit 1 ;;
esac

DB="$NAME"
ROLE="readWrite"
while [ $# -gt 0 ]; do
  case "$1" in
    --db)   DB="$2";   shift 2 ;;
    --role) ROLE="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SPEC="${REPO_ROOT}/mongodb/users/${NAME}.json"
[ -e "$SPEC" ] && { echo "Error: $SPEC already exists." >&2; exit 1; }

cat > "$SPEC" <<JSON
{
  "user": "${NAME}",
  "db": "${DB}",
  "roles": [
    { "role": "${ROLE}", "db": "${DB}" }
  ]
}
JSON

echo "==> wrote ${SPEC#"$REPO_ROOT"/}"
echo ""
echo "Next:"
echo "  1. git add mongodb/users/${NAME}.json && git commit && git push"
echo "  2. Run the infra-ansible mongodb playbook: it copies the spec and seeds the password in"
echo "     /etc/uye-deploy/secrets/mongodb-users.env; the executor creates the user."
echo "  3. Hand the app its password from that server file. It connects with:"
echo "       mongodb://${NAME}:<password>@mongodb:27017/${DB}?replicaSet=rs0&authSource=${DB}"
echo "     (join the external 'mongo-net' network in the app's compose file)"
