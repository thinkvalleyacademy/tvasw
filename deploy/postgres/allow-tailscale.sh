#!/usr/bin/env bash
# Let people on the Tailscale network reach PostgreSQL on H81 (port 5432),
# e.g. from pgAdmin on their own laptop. Not reachable from the internet or LAN:
# pg_hba only accepts Tailscale addresses (100.64.0.0/10), password required.
# Who on Tailscale may connect is decided by the Tailscale access rules.
#
#   ssh -t tva-pd@100.114.88.64 'sudo bash postgres/allow-tailscale.sh'
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run with sudo." >&2; exit 1; }

PG_VERSION=18
ETC=/etc/postgresql/$PG_VERSION/main
HBA=$ETC/pg_hba.conf
MARK="# thinkvalley: tailscale"

# Listen on all interfaces so it still works if Tailscale starts after
# PostgreSQL at boot; pg_hba below and the firewall decide who gets in.
# conf.d files load in name order and the last one wins: "zz-" makes this
# override listen_addresses = 'localhost' in thinkvalley.conf.
rm -f "$ETC/conf.d/thinkvalley-tailscale.conf"
cat > "$ETC/conf.d/zz-tailscale.conf" <<'EOF'
# Managed by deploy/postgres/allow-tailscale.sh
listen_addresses = '*'
EOF
chown postgres:postgres "$ETC/conf.d/zz-tailscale.conf"

if ! grep -qF "$MARK" "$HBA"; then
    cp -a "$HBA" "$HBA.before-tailscale"
    cat >> "$HBA" <<EOF

$MARK
host    all             all             100.64.0.0/10           scram-sha-256
host    all             all             fd7a:115c:a1e0::/48     scram-sha-256
EOF
fi

# The superuser must never log in over the network
if ! grep -q "^host.*postgres.*100.64.0.0/10.*reject" "$HBA"; then
    sed -i "/$MARK/a host    all             postgres        100.64.0.0/10           reject" "$HBA"
fi

systemctl restart "postgresql@$PG_VERSION-main"
runuser -u postgres -- pg_isready
ss -ltn | grep ':5432 ' || true

if command -v ufw >/dev/null && ufw status | grep -q "Status: active"; then
    ufw status | grep -qE "tailscale0.*ALLOW|ALLOW.*tailscale0" \
        || ufw allow in on tailscale0 to any port 5432 proto tcp comment 'PostgreSQL over Tailscale'
fi
echo "Done. Connect from a Tailscale device to host 100.114.88.64 port 5432."
