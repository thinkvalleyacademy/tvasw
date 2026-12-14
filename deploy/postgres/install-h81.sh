#!/usr/bin/env bash
# PostgreSQL 18 on H81, with a nightly encrypted backup sent to the OCI server.
#
#   scp -r deploy/postgres tva-pd@100.114.88.64:
#   ssh -t tva-pd@100.114.88.64 \
#     'sudo OCI_HOST=<ip> OCI_HOST_KEY="ssh-ed25519 AAAA..." bash postgres/install-h81.sh'
#   (re-runs on H81 can drop both: they are read from /etc/pg-backup)
#
# Safe to run again. Gives kumarvijay a database login that can create
# databases and users (see README.md). PostgreSQL only listens on this machine.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo." >&2; exit 1; }

PG_VERSION=18
DB_OWNER_USERS=(kumarvijay)          # Linux users who get CREATEDB + CREATEROLE
OCI_USER=pgbackup
# The backup server's address and SSH host key are kept out of this public
# repo. On a re-run they are read from the existing backup.env/known_hosts.
if [ -f /etc/pg-backup/backup.env ] && [ -z "${OCI_HOST:-}" ]; then
    # shellcheck source=/dev/null
    . /etc/pg-backup/backup.env
fi
if [ -f /etc/pg-backup/known_hosts ] && [ -z "${OCI_HOST_KEY:-}" ]; then
    OCI_HOST_KEY="$(awk '{print $2" "$3}' /etc/pg-backup/known_hosts)"
fi
: "${OCI_HOST:?Set OCI_HOST=<backup server IP>}"
: "${OCI_HOST_KEY:?Set OCI_HOST_KEY=\"ssh-ed25519 AAAA...\" (from: ssh-keyscan -t ed25519 <ip>)}"
BACKUP_DIR=/etc/pg-backup
HERE="$(cd "$(dirname "$0")" && pwd)"

# ---- Install --------------------------------------------------------------------
echo "== Installing PostgreSQL $PG_VERSION"
apt-get update || echo "WARN: apt-get update reported errors; continuing."
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    "postgresql-$PG_VERSION" postgresql-client age

# ---- Settings -------------------------------------------------------------------
CONF_DIR="/etc/postgresql/$PG_VERSION/main/conf.d"
install -d -o postgres -g postgres "$CONF_DIR"
cat > "$CONF_DIR/thinkvalley.conf" <<'EOF'
# Managed by deploy/postgres/install-h81.sh
# Only this machine can connect (apps on H81 use localhost)
listen_addresses = 'localhost'
password_encryption = 'scram-sha-256'

# H81 has 15 GB RAM shared with the website, Ollama and other apps
shared_buffers = 1GB
effective_cache_size = 4GB
work_mem = 16MB
maintenance_work_mem = 256MB
max_connections = 100

# Users that kumarvijay creates can be "become" by him, so he can make them
# owners of his databases
createrole_self_grant = 'set, inherit'

# Logs: slow queries and connection problems
log_min_duration_statement = 2s
log_connections = off
log_line_prefix = '%m [%p] %q%u@%d '
EOF
systemctl enable --now "postgresql@$PG_VERSION-main" >/dev/null
systemctl restart "postgresql@$PG_VERSION-main"

for _ in $(seq 30); do
    runuser -u postgres -- pg_isready -q && break
    sleep 1
done
runuser -u postgres -- pg_isready

# ---- Database owners ------------------------------------------------------------
for u in "${DB_OWNER_USERS[@]}"; do
    id "$u" >/dev/null 2>&1 || { echo "WARN: no Linux user $u; skipped" >&2; continue; }
    runuser -u postgres -- psql -v ON_ERROR_STOP=1 -q -v u="$u" <<'SQL'
SELECT format('CREATE ROLE %I LOGIN CREATEDB CREATEROLE', :'u')
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'u') \gexec
SELECT format('ALTER ROLE %I LOGIN CREATEDB CREATEROLE NOSUPERUSER NOREPLICATION NOBYPASSRLS', :'u') \gexec
SELECT format('CREATE DATABASE %I OWNER %I', :'u', :'u')
 WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'u') \gexec
SQL
    echo "== $u can log in to PostgreSQL and create databases and users"
done

# ---- Backup to OCI --------------------------------------------------------------
echo "== Nightly backup to OCI"
install -d -m 700 "$BACKUP_DIR"
if [ ! -f "$BACKUP_DIR/age.key" ]; then
    # Backups are encrypted to this key. Keep a copy of it off H81: without it
    # the backups on OCI can't be restored.
    age-keygen -o "$BACKUP_DIR/age.key" 2>/dev/null
    chmod 600 "$BACKUP_DIR/age.key"
    NEW_AGE_KEY=1
fi
age-keygen -y "$BACKUP_DIR/age.key" > "$BACKUP_DIR/age.pub"
if [ ! -f "$BACKUP_DIR/oci_ed25519" ]; then
    ssh-keygen -q -t ed25519 -N "" -C "pg-backup@h81" -f "$BACKUP_DIR/oci_ed25519"
fi
echo "$OCI_HOST $OCI_HOST_KEY" > "$BACKUP_DIR/known_hosts"
cat > "$BACKUP_DIR/backup.env" <<EOF
OCI_HOST=$OCI_HOST
OCI_USER=$OCI_USER
EOF

install -m 0755 "$HERE/pg-backup-oci" /usr/local/sbin/pg-backup-oci
cat > /etc/systemd/system/pg-backup-oci.service <<'EOF'
[Unit]
Description=Back up PostgreSQL to the OCI server (encrypted)
After=postgresql.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/pg-backup-oci
Nice=10
IOSchedulingClass=idle
EOF
cat > /etc/systemd/system/pg-backup-oci.timer <<'EOF'
[Unit]
Description=Nightly PostgreSQL backup to OCI

[Timer]
OnCalendar=*-*-* 02:30
RandomizedDelaySec=20m
Persistent=true

[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now pg-backup-oci.timer >/dev/null

# ---- Summary --------------------------------------------------------------------
echo
runuser -u postgres -- psql -Atqc "SELECT 'PostgreSQL ' || current_setting('server_version') || ' running, listening on ' || current_setting('listen_addresses')"
echo "Next backup: $(systemctl show pg-backup-oci.timer -p NextElapseUSecRealtime --value)"
echo
echo "Give this public key to the OCI backup setup (it is not secret):"
echo "  $(cat "$BACKUP_DIR/oci_ed25519.pub")"
if [ "${NEW_AGE_KEY:-0}" = 1 ]; then
    echo
    echo "IMPORTANT: copy the backup decryption key somewhere safe off H81"
    echo "(password manager). Without it the OCI backups can't be restored:"
    echo "  sudo cat $BACKUP_DIR/age.key"
fi
