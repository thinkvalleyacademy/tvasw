#!/usr/bin/env bash
# Install the Thinkvalley Server Panel (Cockpit with the Thinkvalley theme).
#
# Each person logs in with their own Linux account and only has that
# account's rights. Members of the sudo group get "Administrative access".
# The panel listens on the server's Tailscale address only.
#
#   scp -r deploy/panel <user>@<server>:
#   ssh -t <user>@<server> 'sudo bash panel/install-cockpit.sh'
#
#   sudo bash panel/install-cockpit.sh --theme-only   # re-apply the theme
#   sudo bash panel/install-cockpit.sh --remove-theme # back to Cockpit's look
set -euo pipefail

PORT="${COCKPIT_PORT:-5090}"
HERE="$(cd "$(dirname "$0")" && pwd)"
BRAND_DIR=/usr/share/cockpit/branding/ubuntu
# file in $BRAND_DIR  ->  file in ./branding
THEMED_FILES=(branding.css:branding.css logo.png:logo.png logo-dark.png:logo.png
              favicon.ico:favicon.ico apple-touch-icon.png:apple-touch-icon.png)

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo." >&2; exit 1; }

apply_theme() {
    install -d "$BRAND_DIR"
    for pair in "${THEMED_FILES[@]}"; do
        dst="$BRAND_DIR/${pair%%:*}"
        src="$HERE/branding/${pair##*:}"
        # Divert the packaged file so upgrades don't overwrite the theme
        if [ -z "$(dpkg-divert --list "$dst")" ]; then
            dpkg-divert --quiet --local --rename --divert "$dst.distrib" --add "$dst"
        fi
        rm -f "$dst"
        install -m 0644 "$src" "$dst"
    done
    echo "Theme installed in $BRAND_DIR"
}

remove_theme() {
    for pair in "${THEMED_FILES[@]}"; do
        dst="$BRAND_DIR/${pair%%:*}"
        rm -f "$dst"
        if [ -n "$(dpkg-divert --list "$dst")" ]; then
            dpkg-divert --quiet --local --rename --remove "$dst"
        fi
    done
    echo "Theme removed; Cockpit's default look is back."
}

case "${1:-}" in
    --theme-only)   apply_theme; exit 0 ;;
    --remove-theme) remove_theme; exit 0 ;;
    "") ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
esac

# ---- Packages ---------------------------------------------------------------
. /etc/os-release
apt-get update || echo "WARN: apt-get update reported errors; continuing."

# The file manager (cockpit-files) needs Cockpit 318+. On Ubuntu 24.04 that
# comes from backports, so take the whole Cockpit stack from there if offered.
TARGET=()
# (output saved first: grep -q on a pipe trips pipefail with SIGPIPE)
POLICY="$(apt-cache policy cockpit-ws)"
if grep -q "${VERSION_CODENAME}-backports" <<<"$POLICY"; then
    TARGET=(-t "${VERSION_CODENAME}-backports")
    echo "Using ${VERSION_CODENAME}-backports for Cockpit."
fi
# Upgrade any Cockpit pages already installed together with the core
mapfile -t EXTRA < <(dpkg-query -W -f '${db:Status-Abbrev} ${Package}\n' 'cockpit*' 2>/dev/null \
                     | awk '$1=="ii" {print $2}')
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${TARGET[@]}" \
    cockpit-ws cockpit-system cockpit-bridge cockpit-files "${EXTRA[@]}"

# ---- Listen on Tailscale only -------------------------------------------------
TS_IP="$(tailscale ip -4 2>/dev/null | head -1 || true)"
install -d /etc/systemd/system/cockpit.socket.d
if [ -n "$TS_IP" ]; then
    LISTEN="$TS_IP:$PORT"
    cat > /etc/systemd/system/cockpit.socket.d/listen.conf <<EOF
# Managed by panel/install-cockpit.sh
[Socket]
ListenStream=
ListenStream=$LISTEN
FreeBind=yes
EOF
else
    LISTEN="0.0.0.0:$PORT"
    echo "WARN: no Tailscale address found; listening on all interfaces (firewall must block $PORT)."
    printf '# Managed by panel/install-cockpit.sh\n[Socket]\nListenStream=\nListenStream=%s\n' "$PORT" \
        > /etc/systemd/system/cockpit.socket.d/listen.conf
fi

# ---- Settings ---------------------------------------------------------------
CONF=/etc/cockpit/cockpit.conf
NEW_CONF="$(cat <<'EOF'
# Managed by panel/install-cockpit.sh
[WebService]
LoginTitle = Thinkvalley Server Panel
# Plain HTTP is fine: the panel is only reachable over Tailscale (encrypted)
AllowUnencrypted = true
# No "Other options": the panel only logs in to this server
LoginTo = false

[Session]
# Log out after 30 minutes without activity
IdleTimeout = 30
EOF
)"
if [ -f "$CONF" ] && [ "$(cat "$CONF")" != "$NEW_CONF" ]; then
    cp -a "$CONF" "$CONF.bak-$(date +%Y%m%d%H%M%S)"
fi
printf '%s\n' "$NEW_CONF" > "$CONF"
# root never logs in to the panel
grep -qx root /etc/cockpit/disallowed-users 2>/dev/null || echo root >> /etc/cockpit/disallowed-users

apply_theme

# ---- Firewall -----------------------------------------------------------------
if command -v ufw >/dev/null && grep -q "Status: active" <<<"$(ufw status)"; then
    ufw allow in on tailscale0 to any port "$PORT" proto tcp comment 'cockpit panel (tailscale)' >/dev/null
    echo "Firewall: port $PORT allowed on tailscale0 only."
fi

# ---- Start --------------------------------------------------------------------
systemctl daemon-reload
systemctl enable cockpit.socket >/dev/null 2>&1
systemctl stop cockpit.service 2>/dev/null || true
systemctl restart cockpit.socket

# ---- Checks -------------------------------------------------------------------
ok=1
URL="http://${LISTEN/0.0.0.0/127.0.0.1}"
for _ in $(seq 1 15); do
    code="$(curl -s -o /dev/null -w '%{http_code}' "$URL/" || true)"
    [ "$code" = 200 ] && break
    sleep 1
done
if [ "$code" = 200 ]; then echo "OK   panel answers at $URL"; else echo "FAIL panel at $URL (HTTP $code)"; ok=0; fi
if grep -q "Thinkvalley Server Panel" <<<"$(curl -s "$URL/cockpit/static/branding.css")"; then
    echo "OK   Thinkvalley theme is served"
else
    echo "FAIL theme not served"; ok=0
fi
echo "     Cockpit $(dpkg-query -W -f '${Version}' cockpit-ws)"

echo
echo "Accounts (a password is needed to log in to the panel):"
while IFS=: read -r name _ uid _ _ _ shell; do
    [ "$uid" -ge 1000 ] && [ "$uid" -lt 60000 ] || continue
    case "$shell" in */nologin|*/false) continue ;; esac
    status="$(passwd -S "$name" | awk '{print $2}')"
    role="user"; grep -qw sudo <<<"$(id -nG "$name")" && role="admin"
    if [ "$status" = P ]; then pw="password set"; else pw="NO PASSWORD - run: sudo passwd $name"; fi
    printf '  %-14s %-6s %s\n' "$name" "$role" "$pw"
done < /etc/passwd

[ "$ok" = 1 ] && echo && echo "Open: $URL" || exit 1
