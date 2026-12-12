# Declarative MongoDB users

One JSON file per user. The infra-ansible executor reconciles snapshots of these against the
running mongod every cycle: it creates the user if absent, and reasserts its roles and password if
present. It never drops users — delete the file *and* run `db.dropUser()` by hand.

**The filename stem must equal the `user` field.** The password key in
`/etc/uye-deploy/secrets/mongodb-users.env` is `MONGO_USER_<UPPER_SNAKE of the filename>`
(`orders-api` becomes `MONGO_USER_ORDERS_API`). CI enforces the match.

Passwords never appear here. Create a spec with:

```bash
./scripts/new-db-user.sh my-app --db orders --role readWrite
```

That only writes the spec file. Commit and push; infra-ansible copies the spec and seeds the
password on its next run, and the executor creates the user. Hand the app its password from the
server secret file.

This directory starts empty on purpose.

A spec looks like this:

```json
{
  "user": "orders-api",
  "db": "orders",
  "roles": [{ "role": "readWrite", "db": "orders" }]
}
```

## Fields

| Field   | Meaning                                                                 |
|---------|-------------------------------------------------------------------------|
| `user`  | Username. Must match the filename stem.                                  |
| `db`    | Database the user is created in. This is also the client's `authSource`. |
| `roles` | Array of `{ role, db }` passed verbatim to `createUser`/`updateUser`.    |
