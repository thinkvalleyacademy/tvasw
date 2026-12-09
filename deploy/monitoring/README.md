# Server and application monitoring

Prometheus, Alertmanager, blackbox exporter and Grafana run on **tvadev**. Every server runs node_exporter. Alerts go to Telegram. Healthchecks.io watches the monitoring itself from outside.

| What | Where | Reachable from |
| --- | --- | --- |
| Grafana dashboards | http://100.101.103.63:3030 (user `admin`) | Tailscale only |
| Prometheus, Alertmanager, blackbox | tvadev 127.0.0.1:9090 / 9093 / 9115 | tvadev only |
| node_exporter | each server, port 9100 | Tailscale only |
| Website backend metrics | H81 port 9464 (`/actuator/prometheus`) | Tailscale only |
| Website service, backup and inquiry metrics | H81 `tvasw-metrics.timer`, written to `/var/lib/node-exporter-textfile` | |

Grafana password: `sudo cat /etc/grafana/admin_password` on tvadev.

## First install

```bash
# From the repo, on the Mac
scp -r deploy/monitoring tvadev01@100.101.103.63:monitoring
scp deploy/monitoring/install-node.sh tva-pd@100.114.88.64:

ssh -t tva-pd@100.114.88.64 'sudo bash install-node.sh'              # H81
ssh -t tvadev01@100.101.103.63 'sudo bash monitoring/install-node.sh'      # tvadev
ssh -t tvadev01@100.101.103.63 'sudo bash monitoring/install-monitor.sh'
ssh -t tvadev01@100.101.103.63 'sudo bash monitoring/alerts-setup.sh telegram'
ssh -t tvadev01@100.101.103.63 'sudo bash monitoring/alerts-setup.sh healthchecks'   # optional, recommended
bash deploy/h81/deploy.sh   # turns on backend metrics and the tvasw-metrics timer
```

## Common changes

- **Add a server:** copy `install-node.sh` to it and run it with sudo. Add its Tailscale IP to the `node` job in `prometheus.yml`, copy the folder to tvadev again, and run `sudo bash monitoring/install-monitor.sh`.
- **Add a website check:** add the URL under the `websites` job in `prometheus.yml`, then copy and rerun as above.
- **Change an alert:** edit `alerts.yml`, then copy and rerun. `promtool` checks the file first and stops if it is invalid.
- **Test alerts:** `sudo bash monitoring/alerts-setup.sh test`.
- **Silence alerts during maintenance:** in Grafana open Alerting > Silences, or on tvadev run `amtool silence add alertname=ServiceStopped --duration=1h --alertmanager.url=http://127.0.0.1:9093`.

## Alerts

Critical (🔴): website down, website API down, server unreachable, disk almost full (under 5%), a watched service stopped, website service stopped, backend not answering.

Warning (🟠): website slow, SSL certificate expiring within 14 days, Ollama down, disk under 15%, memory low, CPU busy, server hot, backend errors, Gemini quota reached or failing, nightly backup missing.

Info (🔵): server restarted, new contact inquiry.

The `Watchdog` alert is always firing and pings Healthchecks.io every minute. If the pings stop because tvadev, the home internet or the power is down, Healthchecks.io notifies you.
