# PostgreSQL on H81 — admin guide

PostgreSQL 18 runs on H81 (`tva-pd@100.114.88.64`). Every night it is backed up,
encrypted, to the OCI server. There is one server only: no standby and no
automatic failover yet.

For people who use the databases (creating databases and users, connecting from
pgAdmin or an app), see [USAGE.md](USAGE.md).

| What | Where |
|---|---|
| Service | `postgresql@18-main` |
| Data | `/var/lib/postgresql/18/main` |
| Settings | `/etc/postgresql/18/main/conf.d/thinkvalley.conf`, `zz-tailscale.conf` |
| Who may connect | `/etc/postgresql/18/main/pg_hba.conf` |
| Backup keys and settings | `/etc/pg-backup/` (root only) |
| Backup script | `/usr/local/sbin/pg-backup-oci`, run by `pg-backup-oci.timer` (nightly ~02:30) |
| Backups on OCI | `/home/pgbackup/backups/h81-<UTC time>.sql.gz.age` |
| Backup health metric | `/var/lib/node-exporter-textfile/pg_backup.prom` |

## Scripts in this folder

| Script | Runs on | What it does |
|---|---|---|
| `install-h81.sh` | H81 | Installs PostgreSQL 18 and `age`, applies settings, creates the `kumarvijay` database login (CREATEDB, CREATEROLE), sets up the nightly backup |
| `pg-backup-oci` | H81 | The backup itself: `pg_dumpall` → gzip → encrypt → stream to OCI. No copy is kept on H81 |
| `oci-backup-target.sh` | OCI | Creates the `pgbackup` user. Its key can only store a new backup: it can't list, read or delete. Removes backups older than 30 days, always keeping the newest 7 |
| `allow-tailscale.sh` | H81 | Lets Tailscale devices connect on port 5432 with a password. The `postgres` admin can't log in over the network. LAN and internet stay blocked |

All scripts are safe to run again.

## First-time setup

```bash
# From the repo, on your Mac
scp -r deploy/postgres tva-pd@100.114.88.64:

# 1. H81: install. OCI address and host key are passed in (not stored in this public repo).
#    Get the host key with: ssh-keyscan -t ed25519 <OCI_HOST>
ssh -t tva-pd@100.114.88.64 \
  'sudo OCI_HOST=<OCI_HOST> OCI_HOST_KEY="ssh-ed25519 AAAA..." bash postgres/install-h81.sh'
#    Re-runs can drop both values: they're read from /etc/pg-backup.

# 2. Copy the line after "Give this public key to the OCI backup setup", then on OCI:
scp deploy/postgres/oci-backup-target.sh opc@<OCI_HOST>:/tmp/
ssh opc@<OCI_HOST> "sudo bash /tmp/oci-backup-target.sh 'ssh-ed25519 AAAA... pg-backup@h81'"

# 3. H81: optional, allow connections over Tailscale
ssh -t tva-pd@100.114.88.64 'sudo bash postgres/allow-tailscale.sh'
```

Then add a Tailscale access rule so the right people can reach port 5432:

```json
{"src": ["group:client-kumarvijay"], "dst": ["tag:deployment-server"], "ip": ["tcp:5432"]}
```

### Save the decryption key

Backups are encrypted with `/etc/pg-backup/age.key`. **Without it the backups
can't be restored.** Keep a copy off H81, for example in a password manager:

```bash
ssh -t tva-pd@100.114.88.64 'sudo cat /etc/pg-backup/age.key'
```

Never commit it or paste it into chat.

## Everyday checks

```bash
# Is PostgreSQL up, and on which addresses?
ssh tva-pd@100.114.88.64 'pg_isready; ss -ltn | grep 5432'

# When is the next backup? How did the last one go?
ssh tva-pd@100.114.88.64 'systemctl list-timers pg-backup-oci.timer --no-pager; cat /var/lib/node-exporter-textfile/pg_backup.prom'
ssh -t tva-pd@100.114.88.64 'sudo journalctl -u pg-backup-oci.service -n 10 --no-pager'

# Run a backup now
ssh -t tva-pd@100.114.88.64 'sudo systemctl start pg-backup-oci.service'

# List backups on OCI
ssh opc@<OCI_HOST> 'sudo ls -lh /home/pgbackup/backups'

# Database sizes
ssh -t tva-pd@100.114.88.64 "sudo -u postgres psql -c \"SELECT datname, pg_size_pretty(pg_database_size(datname)) FROM pg_database ORDER BY pg_database_size(datname) DESC\""

# All database users and what they may do
ssh -t tva-pd@100.114.88.64 "sudo -u postgres psql -c '\du'"
```

A successful backup logs `OCI: stored h81-....sql.gz.age <bytes>`.

## Managing users (admin)

```bash
ssh -t tva-pd@100.114.88.64 'sudo -u postgres psql'
```

```sql
-- Give another Linux user on H81 the same rights as kumarvijay
CREATE ROLE newuser LOGIN CREATEDB CREATEROLE;

-- Limit how many connections an app user may open
ALTER ROLE bazarloop CONNECTION LIMIT 20;

-- Reset a forgotten password
ALTER ROLE bazarloop PASSWORD 'new-long-random-password';

-- Block a user without deleting anything
ALTER ROLE bazarloop NOLOGIN;
```

To give a Linux user database-owner rights on install, add them to
`DB_OWNER_USERS` in `install-h81.sh` and run it again.

## Restoring a backup

Not yet tested end to end: do a practice restore before relying on it.

You need the backup file and the decryption key (`age.key`).

```bash
# 1. Copy a backup off OCI (to your Mac)
ssh opc@<OCI_HOST> 'sudo cat /home/pgbackup/backups/h81-20261211T191350Z.sql.gz.age' > backup.sql.gz.age

# 2. Decrypt and look at it (needs `age`: brew install age)
age -d -i age.key backup.sql.gz.age | gunzip > backup.sql
```

The file is a full `pg_dumpall`: every user and every database.

**Whole server lost** — restore everything onto a fresh PostgreSQL 18
(for example after re-running `install-h81.sh` on new hardware):

```bash
sudo -u postgres psql -f backup.sql postgres
```

Errors about the `postgres` role already existing are normal.

**One database damaged** — don't restore the whole file over the live server.
Restore into a temporary PostgreSQL, then copy out just that database:

```bash
docker run -d --name pgrestore -e POSTGRES_PASSWORD=temp -p 55432:5432 postgres:18
docker exec -i pgrestore psql -U postgres < backup.sql
docker exec pgrestore pg_dump -U postgres -Fc bazarloop > bazarloop.dump
docker rm -f pgrestore

# On H81, as kumarvijay (who created bazarloop): replace the damaged database
dropdb bazarloop && createdb -O bazarloop bazarloop
pg_restore -d bazarloop --no-owner --role=bazarloop bazarloop.dump
```

## Security notes

- PostgreSQL listens on all interfaces, but only Tailscale addresses
  (`100.64.0.0/10`) with a password and local users on H81 are allowed in
  (`pg_hba.conf`). The LAN and the internet can't connect.
- The `postgres` superuser has no password and can only be used on H81 via `sudo -u postgres`.
- PostgreSQL itself doesn't encrypt network connections (no SSL). Tailscale
  encrypts all traffic between devices.
- The OCI backup user can only add files. A break-in on H81 can't delete the existing backups.
- This repo is public: don't put the OCI address, passwords or keys in it.
