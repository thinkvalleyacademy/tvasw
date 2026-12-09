#!/bin/bash
# Writes website metrics for Prometheus (node_exporter textfile collector), run every minute by tvasw-metrics.timer
set -uo pipefail

DIR=/var/lib/node-exporter-textfile
[ -w "$DIR" ] || exit 0   # monitoring not installed on this server yet
cd ~/apps/tvasw || exit 0

{
  echo '# HELP tvasw_service_active 1 if the website service is running'
  echo '# TYPE tvasw_service_active gauge'
  for unit in tvasw-backend tvasw-frontend tvasw-tunnel; do
    systemctl --user is-active -q "$unit" && v=1 || v=0
    echo "tvasw_service_active{unit=\"$unit\"} $v"
  done

  echo '# HELP tvasw_backup_last_success_timestamp_seconds When the last nightly backup finished'
  echo '# TYPE tvasw_backup_last_success_timestamp_seconds gauge'
  last=$(cat backup/last-success 2>/dev/null)
  newest=$(ls -1d backup/daily/2* 2>/dev/null | tail -1)
  [ -n "$last" ] || { [ -n "$newest" ] && last=$(stat -c %Y "$newest"); }
  echo "tvasw_backup_last_success_timestamp_seconds ${last:-0}"

  echo '# HELP tvasw_inquiries Contact-form inquiries saved so far'
  echo '# TYPE tvasw_inquiries gauge'
  echo "tvasw_inquiries $(node -e 'try{console.log(require(process.argv[1]).length)}catch(e){console.log(0)}' "$PWD/client_queries/queries.json")"
} > "$DIR/tvasw.prom.$$" && mv "$DIR/tvasw.prom.$$" "$DIR/tvasw.prom"
