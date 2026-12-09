#!/bin/bash
# Installs the monitoring server (Prometheus, Alertmanager, blackbox exporter, Grafana). Run on tvadev, with sudo,
# from the folder holding these files:
#   sudo bash install-monitor.sh
# Safe to run again after changing a config file here: it copies the configs and reloads.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with sudo"; exit 1; }
cd "$(dirname "$0")"
GRAFANA_PORT=3030

# Packages: Prometheus parts from Ubuntu, Grafana from Grafana's own repository
if ! command -v grafana-server > /dev/null && [ ! -x /usr/sbin/grafana-server ]; then
  install -d -m 755 /etc/apt/keyrings
  curl -fsSL https://apt.grafana.com/gpg.key | gpg --dearmor --yes -o /etc/apt/keyrings/grafana.gpg
  echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" > /etc/apt/sources.list.d/grafana.list
fi
apt-get update -qq || echo "Note: some package sources failed to update (see above); continuing with the ones that work."
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  prometheus prometheus-alertmanager prometheus-blackbox-exporter grafana > /dev/null

# Prometheus: local only, keep 90 days of history
install -d -m 755 /etc/prometheus/rules /etc/prometheus/templates
install -m 644 prometheus.yml /etc/prometheus/prometheus.yml
install -m 644 alerts.yml /etc/prometheus/rules/alerts.yml
install -m 644 blackbox.yml /etc/prometheus/blackbox.yml
install -m 644 telegram.tmpl /etc/prometheus/templates/telegram.tmpl
promtool check config /etc/prometheus/prometheus.yml > /dev/null
echo 'ARGS="--config.file=/etc/prometheus/prometheus.yml --storage.tsdb.path=/var/lib/prometheus/metrics2 --storage.tsdb.retention.time=90d --web.listen-address=127.0.0.1:9090"' > /etc/default/prometheus
echo 'ARGS="--config.file=/etc/prometheus/alertmanager.yml --storage.path=/var/lib/prometheus/alertmanager --web.listen-address=127.0.0.1:9093 --cluster.listen-address="' > /etc/default/prometheus-alertmanager
echo 'ARGS="--web.listen-address=127.0.0.1:9115 --config.file=/etc/prometheus/blackbox.yml"' > /etc/default/prometheus-blackbox-exporter
bash ./alerts-setup.sh render

# Grafana: port 3030 (3000 is taken), admin password generated once, no sign-up, no usage reporting
install -d -m 755 /etc/systemd/system/grafana-server.service.d
cat > /etc/systemd/system/grafana-server.service.d/override.conf <<EOF
[Service]
Environment=GF_SERVER_HTTP_PORT=$GRAFANA_PORT
Environment=GF_SECURITY_ADMIN_PASSWORD__FILE=/etc/grafana/admin_password
Environment=GF_USERS_ALLOW_SIGN_UP=false
Environment=GF_AUTH_ANONYMOUS_ENABLED=false
Environment=GF_ANALYTICS_REPORTING_ENABLED=false
Environment=GF_ANALYTICS_CHECK_FOR_UPDATES=false
Environment=GF_ANALYTICS_CHECK_FOR_PLUGIN_UPDATES=false
Environment=GF_NEWS_NEWS_FEED_ENABLED=false
EOF
if [ ! -s /etc/grafana/admin_password ]; then
  install -m 640 -o root -g grafana /dev/null /etc/grafana/admin_password
  openssl rand -base64 18 | tr -d '/+=\n' > /etc/grafana/admin_password
  NEW_GRAFANA_PASSWORD=1
fi
install -d -m 755 /etc/grafana/provisioning/datasources /etc/grafana/provisioning/dashboards /var/lib/grafana/dashboards
install -m 644 grafana/datasource.yml /etc/grafana/provisioning/datasources/prometheus.yml
install -m 644 grafana/dashboards.yml /etc/grafana/provisioning/dashboards/thinkvalley.yml
install -m 644 grafana/dashboards/*.json /var/lib/grafana/dashboards/

# Ready-made "Node Exporter Full" dashboard (grafana.com 1860) for per-server detail
if [ ! -s /var/lib/grafana/dashboards/node-exporter-full.json ]; then
  curl -fsSL https://grafana.com/api/dashboards/1860/revisions/latest/download \
    | sed -e 's/\${DS_PROMETHEUS}/prometheus/g' -e 's/\${ds_prometheus}/prometheus/g' \
    > /var/lib/grafana/dashboards/node-exporter-full.json || echo "Could not download Node Exporter Full; skipping."
fi
chown -R grafana:grafana /var/lib/grafana/dashboards

# Firewall: Grafana over Tailscale only
if command -v ufw > /dev/null && ufw status | grep -q "Status: active"; then
  ufw allow in on tailscale0 to any port $GRAFANA_PORT proto tcp comment 'Grafana (monitoring)' > /dev/null
else
  echo "WARNING: ufw is not active, so Grafana is open to the whole network."
fi

systemctl daemon-reload
for s in prometheus prometheus-alertmanager prometheus-blackbox-exporter grafana-server prometheus-node-exporter; do
  systemctl enable -q "$s"
  systemctl restart "$s"
done

# Grafana needs up to a minute to start on older hardware
for i in $(seq 30); do curl -fsS -m 2 -o /dev/null "http://127.0.0.1:$GRAFANA_PORT/api/health" 2> /dev/null && break; sleep 2; done
# Set the admin password explicitly on a fresh install (the environment setting is not always applied)
if [ "${NEW_GRAFANA_PASSWORD:-0}" = 1 ]; then
  (cd / && sudo -u grafana /usr/sbin/grafana cli --homepath /usr/share/grafana --config /etc/grafana/grafana.ini \
    admin reset-admin-password --password-from-stdin < /etc/grafana/admin_password > /dev/null)
fi
for check in "Prometheus http://127.0.0.1:9090/-/ready" "Alertmanager http://127.0.0.1:9093/-/ready" \
             "Blackbox http://127.0.0.1:9115/metrics" "Grafana http://127.0.0.1:$GRAFANA_PORT/api/health"; do
  set -- $check
  curl -fsS -m 5 -o /dev/null "$2" && echo "OK   $1" || echo "FAIL $1 (journalctl -u ... -n 30)"
done
TS_IP=$(tailscale ip -4 2> /dev/null | head -1)
echo
echo "Grafana: http://${TS_IP:-<tailscale-ip>}:$GRAFANA_PORT  (user: admin)"
echo "Password: sudo cat /etc/grafana/admin_password"
echo "Next: sudo bash alerts-setup.sh telegram"
