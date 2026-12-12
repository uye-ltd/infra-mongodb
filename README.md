# infra-mongodb

MongoDB 8.0 for the UYE infrastructure: a single-node replica set, authenticated, reachable only
over the `mongo-net` Docker network, deployed by the infra-ansible executor
(`infra-ansible/roles/uye_deploy`; mongod itself via `playbooks/mongodb.yml`).

This repository contains no passwords, and none are stored in GitHub Secrets. Production passwords
live in root-owned files under `/etc/uye-deploy/secrets/` (`mongodb.env`, `mongodb-users.env`),
seeded by Ansible.

---

## How it fits together

```
                push to main
                     │
                     ▼
        CI: validate → buildx build → push GHCR → cosign sign
                     │
                     ▼
  infra-ansible executor (on the server)
        │                                  │
        │ verifies signature + revision    │ every cycle
        ▼                                  ▼
  recreates `mongo-backup`           reconciles MongoDB users from the
  (mongod is NOT touched)            spec snapshots and secret files
```

`mongod` is deliberately excluded from automatic deployment. A database that restarts on every push
to `main` is a database that drops connections for reasons unrelated to the database. Version
upgrades are an operator action: `infra-ansible/playbooks/mongodb.yml -e mongodb_upgrade=true`.

Two services, one image:

| Service        | Role                                   | Executor-managed |
|----------------|----------------------------------------|------------------|
| `mongodb`      | `mongod --replSet rs0 --auth`          | no               |
| `mongo-backup` | periodic `mongodump` to a named volume | **yes**          |

---

## Server setup

Run `infra-ansible/playbooks/mongodb.yml` (it seeds the secret files, copies the compose file and
user specs, and starts mongod). The release executor then manages `mongo-backup` and users. The
GHCR package must be public. Never build images on the server.

---

## Connecting an application

1. Create the user spec:

   ```bash
   ./scripts/new-db-user.sh orders-api --db orders --role readWrite
   git add mongodb/users/orders-api.json && git commit -m "add orders-api db user" && git push
   ```

   On its next run infra-ansible copies the spec and seeds the password
   (`MONGO_USER_ORDERS_API` in `/etc/uye-deploy/secrets/mongodb-users.env`); the executor then
   creates the user.

2. Join the network in the app's compose file:

   ```yaml
   networks:
     mongo-net:
       external: true
   ```

3. Connect. The operator hands the app its password from the server secret file:

   ```
   mongodb://orders-api:<password>@mongodb:27017/orders?replicaSet=rs0&authSource=orders
   ```

`replicaSet=rs0` is what enables transactions, change streams, and `retryWrites`. `authSource` is
the database the user was created in — the spec's `db` field.

### Rotating a password

Change the value in `mongodb-users.env` through infra-ansible; the executor reasserts it on the
user at its next cycle.

Passwords must match `[A-Za-z0-9._~-]`: the executor interpolates them into a JavaScript literal
and rejects anything that could break out of it.

---

## Users are declarative

`mongodb/users/*.json` is the desired state. The executor reconciles on every cycle: it creates
each user if absent, or updates its roles and password if present.

```json
{
  "user": "orders-api",
  "db": "orders",
  "roles": [{ "role": "readWrite", "db": "orders" }]
}
```

The **filename stem must equal the `user` field**; it determines the password key. CI enforces
this.

The executor never drops users. To remove one, delete the spec file *and* run `db.dropUser()` by hand.

---

## Backups

`mongo-backup` runs `mongodump` on a loop (daily by default) into the `mongo-backups` named volume,
pruning archives older than `BACKUP_RETENTION_DAYS`. Tune both in `docker/.env`.

```bash
make backups                                              # list archives
make restore ARCHIVE=mongo-20260709T031500Z.archive.gz DROP=--drop
```

`restore.sh` asks for confirmation, then restores **data only**: it passes
`--nsExclude admin.system.users --nsExclude admin.system.roles`. A full-cluster archive contains the
credential collections, and restoring them would silently revert every password to its dump-time
value — including root's, potentially locking you out with a credential nothing on disk knows.
Identities belong to the server secret files; backups carry data.

Without `DROP=--drop`, `mongorestore` merges into existing data, which is rarely what you want from
a full archive.

> The volume lives on a single host. Copy archives off-box for real disaster recovery.

---

## Local development

Passwords come from `docker/.env` (gitignored).

```bash
make build                      # build the wrapper image locally
make seed-root                  # generate a root password into docker/.env
make up && make init
make shell
```

Tear down with `make down` (add `-v` via
`docker compose -f docker/docker-compose.yml down -v` to drop the data and keyfile volumes).

---

## Operations reference

| Command | Effect |
|---|---|
| `make up` | generate the keyfile if absent, then `compose up -d` |
| `make down` | stop both services |
| `make status` | `compose ps` plus an authenticated `rs.status()` |
| `make init` | one-time `rs.initiate()`; idempotent |
| `make seed-root` | local dev: generate the root password into `docker/.env` |
| `make upgrade` | local dev: pull the image and restart **mongod** |
| `make logs` | follow mongod logs |
| `make shell` | authenticated `mongosh` |

### Reaching MongoDB from your laptop

Nothing is published on the host, so this takes two hops. On the server, publish the container port
temporarily:

```bash
docker run --rm -d --name mongo-tunnel --network mongo-net \
  -p 127.0.0.1:27017:27017 alpine/socat \
  tcp-listen:27017,fork,reuseaddr tcp-connect:mongodb:27017
```

From your laptop:

```bash
ssh -L 27017:127.0.0.1:27017 <user>@<server>
```

Then point Compass or `mongosh` at:

```
mongodb://root:<pw>@localhost:27017/?directConnection=true
```

`directConnection=true` matters. Without it the driver reads the replica-set config, learns the sole
member is `mongodb:27017`, and tries to reconnect to a hostname that does not resolve on your
laptop. Remove the tunnel afterwards: `docker rm -f mongo-tunnel`.

---

## Troubleshooting

**`mongod` exits immediately, logging `security.keyFile is required`** — the keyfile volume is
empty. Run `make keyfile`, then `make up`.

**`make status` says "replica set not initiated"** — run `make init`. It is idempotent.

**Apps cannot resolve `mongodb`** — the app's compose file is missing the external `mongo-net`
network, or this stack was never started (it is what creates the network).

**Auth fails for every user right after a restore** — you restored with an older `restore.sh` that
did not exclude `admin.system.users`. The executor reasserts user passwords on its next cycle; if
root itself is wrong, read it from `/etc/uye-deploy/secrets/mongodb.env` on the server.

---

## Licence

See [LICENSE](LICENSE).
