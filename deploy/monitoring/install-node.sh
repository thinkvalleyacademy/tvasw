#!/bin/bash
# Installs node_exporter (server health metrics) on a server. Run on every server, with sudo:
#   sudo bash install-node.sh
# Metrics are served on port 9100, reachable over Tailscale only.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with sudo"; exit 1; }
OWNER="${SUDO_USER:-root}"   # may write extra metrics into the textfile folder

# Services to watch if they exist on this server (missing ones are ignored)
UNITS='(ollama|mysql|postgresql@.*|traefik|cloudflared|llm-chat-app|tailscaled|docker|grafana-server|prometheus|prometheus-alertmanager|prometheus-blackbox-exporter)\.service'

apt-get update -qq || echo "Note: some package sources failed to update (see above); continuing with the ones that work."
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends prometheus-node-exporter > /dev/null

install -d -m 755 -o "$OWNER" -g "$OWNER" /var/lib/node-exporter-textfile
cat > /etc/default/prometheus-node-exporter <<EOF
# Written by install-node.sh
ARGS="--web.listen-address=:9100 --collector.systemd --collector.systemd.unit-include=$UNITS --collector.textfile.directory=/var/lib/node-exporter-textfile"
EOF
systemctl enable -q prometheus-node-exporter
systemctl restart prometheus-node-exporter

# Firewall: Tailscale only for node_exporter, and for the website backend metrics port on H81
if command -v ufw > /dev/null && ufw status | grep -q "Status: active"; then
  ufw allow in on tailscale0 to any port 9100 proto tcp comment 'node_exporter (monitoring)' > /dev/null
  if [ -d "/home/$OWNER/apps/tvasw" ]; then
    ufw allow in on tailscale0 to any port 9464 proto tcp comment 'tvasw backend metrics (monitoring)' > /dev/null
  fi
  echo "Firewall:"; ufw status verbose | grep -E "^Default|9100|9464"
else
  echo "WARNING: ufw is not active, so port 9100 is open to the whole network. Turn on a firewall."
fi

sleep 2
if curl -fsS -m 5 http://127.0.0.1:9100/metrics | grep -q '^node_systemd_unit_state'; then
  echo "node_exporter is running. Watched services found:"
  curl -fsS http://127.0.0.1:9100/metrics | grep '^node_systemd_unit_state{.*state="active"' | sed -E 's/.*name="([^"]+)".* ([01])$/  \1 active=\2/'
else
  echo "node_exporter did not start: journalctl -u prometheus-node-exporter -n 30"; exit 1
fi
