#!/usr/bin/env bash
# Create the replica-set internal-auth keyfile in its named volume. Idempotent — safe to run
# on every `make up`; regenerating it on an initiated replica set would break member auth.
#
# mongod refuses to start with `--auth --replSet` and no keyFile:
#   BadValue: security.keyFile is required when authorization is enabled with replica sets
#
# It lives in a named volume rather than a bind mount for two reasons: the file must be mode 400
# and owned by the container's mongodb user (uid 999), which host bind mounts make awkward across
# macOS and Linux; and keeping the compose file free of host bind mounts avoids host-path
# resolution problems under a containerised Compose runner.
set -euo pipefail

VOLUME="${KEYFILE_VOLUME:-infra-mongodb-keyfile}"

if docker run --rm -v "${VOLUME}:/k" alpine:3.20 test -s /k/keyfile 2>/dev/null; then
  echo "keyfile already present in volume '${VOLUME}' — leaving it alone"
  exit 0
fi

docker volume create "$VOLUME" >/dev/null

# 756 random bytes -> 1008 base64 chars, inside MongoDB's 6..1024 character limit.
# uid/gid 999 is `mongodb` in the official image.
docker run --rm -v "${VOLUME}:/k" alpine:3.20 sh -euc '
  head -c 756 /dev/urandom | base64 | tr -d "\n" > /k/keyfile
  chmod 400 /k/keyfile
  chown 999:999 /k/keyfile
'

echo "generated keyfile in volume '${VOLUME}'"
