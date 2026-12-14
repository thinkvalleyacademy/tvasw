#!/usr/bin/env bash
# Security hardening for the Thinkvalley servers. Safe to run again.
#
#   sudo bash harden.sh [--no-printing] [--lock USER]... [--private-home USER]...
#
# Always:
#   - SSH: no password logins, no root login (Tailscale SSH is not affected:
#     it doesn't use these settings or passwords)
#   - fail2ban guards SSH against password guessing
#   - installs pending updates, keeping existing config files
# Options:
#   --no-printing        stop the printing services (CUPS), for servers that never print
#   --lock USER          stop USER from logging in at all; files are kept
#                        (undo: sudo usermod -U -e '' USER)
#   --private-home USER  make USER's home folder readable by that user only
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo." >&2; exit 1; }

NO_PRINTING=0
LOCK=()
PRIVATE=()
while [ $# -gt 0 ]; do
    case "$1" in
        --no-printing)  NO_PRINTING=1 ;;
        --lock)         LOCK+=("${2:?--lock needs a username}"); shift ;;
        --private-home) PRIVATE+=("${2:?--private-home needs a username}"); shift ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

# ---- SSH ----------------------------------------------------------------------
echo "== SSH: key-only logins, no root"
# sshd uses the first value it reads, and sshd_config includes sshd_config.d/*.conf
# near the top, so a file named 00-* wins over the rest
DROPIN=/etc/ssh/sshd_config.d/00-thinkvalley-hardening.conf
install -d /etc/ssh/sshd_config.d
cat > "$DROPIN.new" <<'EOF'
# Managed by deploy/maintenance/harden.sh
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
EOF
if ! grep -qE '^\s*Include\s+/etc/ssh/sshd_config\.d/\*\.conf' /etc/ssh/sshd_config; then
    rm -f "$DROPIN.new"
    echo "WARN: sshd_config doesn't include sshd_config.d; SSH settings not changed." >&2
else
    mv "$DROPIN.new" "$DROPIN"
    if sshd -t; then
        systemctl reload ssh 2>/dev/null || systemctl reload sshd
        echo "SSH now accepts keys only. Open sessions stay connected."
    else
        rm -f "$DROPIN"
        echo "WARN: sshd rejected the new settings; left SSH as it was." >&2
    fi
fi

# ---- Updates ------------------------------------------------------------------
echo "== Installing pending updates"
apt-get update || echo "WARN: apt-get update reported errors; continuing."
# Updating Tailscale restarts it, which would cut this SSH session (Tailscale SSH)
# in the middle of the upgrade. Skip it here; update it separately (see the end).
TS_HELD=0
if dpkg-query -W -f '${Status}' tailscale 2>/dev/null | grep -q "ok installed" \
        && ! apt-mark showhold | grep -qx tailscale; then
    apt-mark hold tailscale >/dev/null && TS_HELD=1
fi
DEBIAN_FRONTEND=noninteractive apt-get -y \
    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold upgrade || echo "WARN: some updates failed; see the messages above." >&2
[ "$TS_HELD" = 1 ] && apt-mark unhold tailscale >/dev/null
TS_UPDATE=""
if apt list --upgradable 2>/dev/null | grep -q '^tailscale/'; then
    TS_UPDATE=1
fi

# ---- fail2ban -----------------------------------------------------------------
echo "== fail2ban for SSH"
if ! command -v fail2ban-server >/dev/null; then
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends fail2ban
fi
if ! grep -qsE '^\s*\[sshd\]' /etc/fail2ban/jail.local /etc/fail2ban/jail.d/*.conf /etc/fail2ban/jail.d/*.local; then
    cat > /etc/fail2ban/jail.d/sshd-thinkvalley.local <<'EOF'
# Managed by deploy/maintenance/harden.sh
[sshd]
enabled  = true
backend  = systemd
maxretry = 5
findtime = 10m
bantime  = 1h
# Never ban this machine or Tailscale addresses
ignoreip = 127.0.0.1/8 ::1 100.64.0.0/10
EOF
fi
systemctl enable fail2ban >/dev/null 2>&1
systemctl restart fail2ban
sleep 2
fail2ban-client status | sed 's/^/  /'

# ---- Printing -----------------------------------------------------------------
if [ "$NO_PRINTING" = 1 ]; then
    echo "== Stopping printing services"
    for unit in cups-browsed.service cups.service cups.socket cups.path; do
        systemctl disable --now "$unit" 2>/dev/null || true
    done
fi

# ---- Accounts -----------------------------------------------------------------
for u in "${LOCK[@]}"; do
    if id "$u" >/dev/null 2>&1; then
        usermod -L -e 1 "$u"   # lock password and expire the account: no login of any kind
        echo "== Locked account $u (undo: sudo usermod -U -e '' $u)"
    else
        echo "WARN: no account named $u" >&2
    fi
done
for u in "${PRIVATE[@]}"; do
    home="$(getent passwd "$u" | cut -d: -f6 || true)"
    if [ -n "$home" ] && [ -d "$home" ]; then
        chmod 750 "$home"
        echo "== $home is now private ($(stat -c %A "$home"))"
    else
        echo "WARN: no home folder for $u" >&2
    fi
done

echo
echo "Done."
if [ -n "$TS_UPDATE" ]; then
    echo "A Tailscale update is waiting. Install it so it survives the SSH session dropping:"
    echo "  sudo systemd-run --unit=tailscale-update apt-get install -y --only-upgrade tailscale"
    echo "Your session may disconnect for a few seconds; reconnect afterwards."
fi
[ -f /var/run/reboot-required ] && echo "A reboot is needed to finish the updates." || true
