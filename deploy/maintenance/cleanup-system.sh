#!/usr/bin/env bash
# Remove system junk that is safe to delete. Run on a server with:
#   sudo bash cleanup-system.sh
# Leaves user files, application data and the running kernel alone.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo." >&2; exit 1; }

JOURNAL_MAX="${JOURNAL_MAX:-200M}"
before=$(df --output=used -B1M / | tail -1)

echo "== Packages nothing needs any more"
DEBIAN_FRONTEND=noninteractive apt-get autoremove --purge -y

echo "== Downloaded package files"
apt-get clean

echo "== System logs over $JOURNAL_MAX"
journalctl --vacuum-size="$JOURNAL_MAX"

echo "== Old snap versions"
if command -v snap >/dev/null; then
    # Snap keeps the previous version of each app after an update ("disabled")
    snap list --all | awk '/disabled/ {print $1, $3}' | while read -r name rev; do
        snap remove "$name" --revision="$rev"
    done
fi

echo "== Package sources for software that isn't installed"
# Jenkins' repository has an expired key and breaks apt-get update
if [ -f /etc/apt/sources.list.d/jenkins.list ] && ! dpkg-query -W -f '${Status}' jenkins 2>/dev/null | grep -q "ok installed"; then
    rm -f /etc/apt/sources.list.d/jenkins.list
    echo "Removed the Jenkins source (Jenkins is not installed)"
fi

after=$(df --output=used -B1M / | tail -1)
echo
echo "Freed about $(( (before - after) )) MB."
df -h /
if [ -f /var/run/reboot-required ]; then
    echo
    echo "A reboot is pending (new kernel installed). Old kernels can be removed after it:"
    echo "reboot, then run this script again."
fi
