# Thin wrapper around the upstream MongoDB image.
#
# Why wrap it at all: the infra-ansible executor only runs images carrying a cosign signature
# whose OIDC identity matches THIS repo's CI workflow. Upstream docker.io/mongo is not signed
# that way, so we rebuild it here, push to GHCR, and cosign-sign it in ci.yml.
#
# One image serves both services in docker-compose.yml:
#   - `mongodb`     inherits the upstream ENTRYPOINT/CMD unchanged (docker-entrypoint.sh mongod)
#   - `mongo-backup` overrides the entrypoint to /usr/local/bin/backup.sh
# They share every layer on disk, and mongodump is guaranteed to match the server's major
# version — a mismatch there is a real source of subtly corrupt dumps.
#
# The upstream image already ships mongosh AND the database tools (mongodump/mongorestore),
# so nothing needs to be installed. Verified against 8.0: all four binaries are present.
#
# The registry is spelled out so the base image resolves identically on every builder.
FROM docker.io/mongo:8.0.26

COPY backup.sh /usr/local/bin/backup.sh
RUN chmod +x /usr/local/bin/backup.sh

LABEL org.opencontainers.image.source="https://github.com/uye-ltd/infra-mongodb" \
      org.opencontainers.image.title="uye-mongodb" \
      org.opencontainers.image.description="MongoDB for UYE infra, deployed by the infra-ansible executor"
