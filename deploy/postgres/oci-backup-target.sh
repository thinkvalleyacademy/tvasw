#!/usr/bin/env bash
# Prepare the OCI server to receive H81's PostgreSQL backups.
#
#   sudo bash oci-backup-target.sh 'ssh-ed25519 AAAA... pg-backup@h81'
#
# Creates the "pgbackup" user. Its key can only *store* a new backup: it can't
# list, read, change or delete anything, so a break-in on H81 can't destroy
# the existing backups. Backups older than 30 days are removed, always
# keeping the newest 7.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo." >&2; exit 1; }
KEY="${1:?Usage: sudo bash oci-backup-target.sh 'ssh-ed25519 AAAA... pg-backup@h81'}"
[[ "$KEY" =~ ^ssh-ed25519\ [A-Za-z0-9+/=]+(\ .*)?$ ]] || { echo "That isn't an ed25519 public key." >&2; exit 1; }

USER_NAME=pgbackup
HOME_DIR=/home/$USER_NAME
STORE=$HOME_DIR/backups

id "$USER_NAME" >/dev/null 2>&1 || useradd --create-home --shell /bin/bash --comment "PostgreSQL backups from H81" "$USER_NAME"
passwd -l "$USER_NAME" >/dev/null   # key login only
install -d -o "$USER_NAME" -g "$USER_NAME" -m 700 "$STORE"

cat > /usr/local/bin/pg-backup-receive <<'EOF'
#!/usr/bin/env bash
# The only thing H81's backup key may run (forced in authorized_keys)
set -euo pipefail
umask 077
STORE="$HOME/backups"
MAX_BYTES=$((20 * 1024 * 1024 * 1024))   # refuse anything over 20 GB
MIN_FREE_KB=$((2 * 1024 * 1024))         # keep 2 GB free for the system

[ "${SSH_ORIGINAL_COMMAND:-}" = store ] || { echo "error: only 'store' is allowed"; exit 1; }
free_kb=$(df -Pk "$STORE" | awk 'NR==2 {print $4}')
[ "$free_kb" -gt "$MIN_FREE_KB" ] || { echo "error: OCI disk is nearly full"; exit 1; }

name="h81-$(date -u +%Y%m%dT%H%M%SZ).sql.gz.age"
tmp="$STORE/.$name.part"
trap 'rm -f "$tmp"' EXIT
head -c "$((MAX_BYTES + 1))" > "$tmp"
size=$(stat -c %s "$tmp")
[ "$size" -gt 0 ] || { echo "error: empty backup"; exit 1; }
[ "$size" -le "$MAX_BYTES" ] || { echo "error: backup larger than limit"; exit 1; }
mv "$tmp" "$STORE/$name"
trap - EXIT

# Remove backups older than 30 days, but always keep the newest 7
# shellcheck disable=SC2012
ls -1t "$STORE"/h81-*.sql.gz.age 2>/dev/null | tail -n +8 | while read -r f; do
    if [ -n "$(find "$f" -mtime +30)" ]; then rm -f "$f"; fi
done
echo "stored $name $size"
EOF
chmod 755 /usr/local/bin/pg-backup-receive
restorecon -q /usr/local/bin/pg-backup-receive 2>/dev/null || true

install -d -o "$USER_NAME" -g "$USER_NAME" -m 700 "$HOME_DIR/.ssh"
echo "restrict,command=\"/usr/local/bin/pg-backup-receive\" $KEY" > "$HOME_DIR/.ssh/authorized_keys"
chown "$USER_NAME:$USER_NAME" "$HOME_DIR/.ssh/authorized_keys"
chmod 600 "$HOME_DIR/.ssh/authorized_keys"
restorecon -Rq "$HOME_DIR" 2>/dev/null || true

echo "OCI is ready to receive backups in $STORE"
ls -lh "$STORE" | tail -n +2 || true
