# Using PostgreSQL on H81

How to create databases and users, and connect from pgAdmin or an app.
For server setup and backups, see [README.md](README.md).

| | |
|---|---|
| Host | `100.114.88.64` (H81's Tailscale address) |
| Port | `5432` |
| Version | PostgreSQL 18 |
| Reachable from | H81 itself, and devices on our Tailscale network that have been given access |

Opening `http://100.114.88.64:5432` in a browser doesn't work and isn't meant
to: PostgreSQL isn't a website. Use pgAdmin, DBeaver, `psql` or your app.

## Create a database and its user

Log in to H81 as yourself (e.g. `kumarvijay`). No database password is needed there:

```bash
psql -d postgres
```

```sql
CREATE ROLE bazarloop LOGIN PASSWORD 'a-long-random-password';
CREATE DATABASE bazarloop OWNER bazarloop;
```

**Use lowercase names.** PostgreSQL turns unquoted names into lowercase:
`CREATE ROLE Bazarloop` creates `bazarloop`. If you then log in as `Bazarloop`
you get *password authentication failed*.

**Pick a password of letters and digits only** (long and random). Characters
like `@`, `:`, `/` or `#` break connection URLs unless encoded (`@` → `%40`).

Each app should have its own user and its own database.

### Other useful commands

```sql
\l                                            -- list databases
\du                                           -- list users
\c bazarloop                                  -- switch to a database
\dt                                           -- list tables in it
\q                                            -- quit

ALTER ROLE bazarloop PASSWORD 'new-password'; -- change a password
ALTER ROLE bazarloop CONNECTION LIMIT 20;     -- cap connections

-- a read-only user for reports
CREATE ROLE bazarloop_read LOGIN PASSWORD '...';
GRANT CONNECT ON DATABASE bazarloop TO bazarloop_read;
\c bazarloop
GRANT USAGE ON SCHEMA public TO bazarloop_read;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO bazarloop_read;
ALTER DEFAULT PRIVILEGES FOR ROLE bazarloop IN SCHEMA public GRANT SELECT ON TABLES TO bazarloop_read;

-- delete a database and its user (permanent!)
DROP DATABASE bazarloop;
DROP ROLE bazarloop;
```

To use pgAdmin with your own `kumarvijay` login, first give it a password:
`\password kumarvijay`.

## Connect from pgAdmin

1. Make sure Tailscale is on and signed in on your laptop.
2. In pgAdmin: right-click **Servers → Register → Server**.
3. **General** tab: any name, e.g. `H81`.
4. **Connection** tab:
   - Host name/address: `100.114.88.64`
   - Port: `5432`
   - Maintenance database: `bazarloop` (lowercase)
   - Username: `bazarloop` (lowercase)
   - Password: the user's password
   - Role: **leave empty**
5. **Parameters** tab: SSL mode `prefer` or `disable` (Tailscale already encrypts the connection).
6. **Save**.

## Connect from an app

```
postgresql://bazarloop:<password>@100.114.88.64:5432/bazarloop
```

An app running on H81 itself should use `127.0.0.1` instead of `100.114.88.64`.

Keep the password in the app's `.env` file, never in code or chat.

## Troubleshooting

| Error | Cause and fix |
|---|---|
| `password authentication failed for user "Bazarloop"` | Name has capitals. Use `bazarloop`, and clear pgAdmin's Role field. Otherwise the password is wrong: reset it on H81 |
| `pg_hba.conf rejects connection ... user "postgres"` | The `postgres` admin can't log in over the network. Use your own user |
| Connection times out | Tailscale is off on your laptop, the address is wrong (H81 is `100.114.88.64`), or your Tailscale account hasn't been given access to port 5432 |
| `database "..." does not exist` | Check the name with `\l` on H81: names are lowercase |
| Browser shows `ERR_EMPTY_RESPONSE` | Normal: PostgreSQL isn't a web page |

## Backups

All databases are backed up every night (around 02:30 IST), encrypted, to a
separate server. Backups are kept for 30 days. To get data back, ask the admin
and give the database name and the date and time you need it from.
