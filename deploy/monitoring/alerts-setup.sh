#!/bin/bash
# Alert delivery settings for Alertmanager on the monitoring server. Run with sudo:
#   sudo bash alerts-setup.sh telegram       # connect a Telegram bot (asks for the token)
#   sudo bash alerts-setup.sh healthchecks   # set the Healthchecks.io ping URL (outside check)
#   sudo bash alerts-setup.sh test           # send a test alert
#   sudo bash alerts-setup.sh render         # rewrite alertmanager.yml from the saved settings
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with sudo"; exit 1; }

ETC=/etc/prometheus
TOKEN_FILE=$ETC/telegram_token
CHAT_FILE=$ETC/telegram_chat_id
HC_FILE=$ETC/healthchecks_url

secret() { install -m 640 -o root -g prometheus /dev/null "$1"; printf '%s' "$2" > "$1"; }

render() {
  local tg="" hc="" default=blackhole
  if [ -s "$TOKEN_FILE" ] && [ -s "$CHAT_FILE" ]; then
    default=telegram
    tg=$(cat <<EOF
  - name: telegram
    telegram_configs:
      - bot_token_file: $TOKEN_FILE
        chat_id: $(cat "$CHAT_FILE")
        parse_mode: HTML
        message: '{{ template "tg.message" . }}'
        send_resolved: true
  - name: telegram-info
    telegram_configs:
      - bot_token_file: $TOKEN_FILE
        chat_id: $(cat "$CHAT_FILE")
        parse_mode: HTML
        message: '{{ template "tg.message" . }}'
        send_resolved: false
EOF
)
  fi
  local watchdog=blackhole info=$default
  [ "$default" = telegram ] && info=telegram-info
  if [ -s "$HC_FILE" ]; then
    watchdog=healthchecks
    hc=$(cat <<EOF
  - name: healthchecks
    webhook_configs:
      - url_file: $HC_FILE
        send_resolved: false
EOF
)
  fi

  cat > $ETC/alertmanager.yml.new <<EOF
# Written by alerts-setup.sh: edit that script, not this file
route:
  receiver: $default
  group_by: [alertname, instance]
  group_wait: 30s
  group_interval: 5m
  repeat_interval: 6h
  routes:
    - matchers: ['alertname="Watchdog"']
      receiver: $watchdog
      group_wait: 0s
      group_interval: 1m
      repeat_interval: 1m
    - matchers: ['severity="info"']
      receiver: $info
      repeat_interval: 24h

# While a server is down, skip the other alerts about that server
inhibit_rules:
  - source_matchers: ['alertname="ServerDown"']
    target_matchers: ['alertname!="ServerDown"']
    equal: [instance]

templates:
  - $ETC/templates/*.tmpl

receivers:
  - name: blackhole
$tg
$hc
EOF
  chown root:prometheus $ETC/alertmanager.yml.new
  chmod 640 $ETC/alertmanager.yml.new
  amtool check-config $ETC/alertmanager.yml.new > /dev/null
  mv $ETC/alertmanager.yml.new $ETC/alertmanager.yml
  systemctl reload-or-restart prometheus-alertmanager
  echo "Alert delivery: default=$default, watchdog=$watchdog"
}

case "${1:-}" in
  telegram)
    echo "1. In Telegram, open @BotFather, send /newbot and follow the steps."
    echo "2. Open your new bot and send it any message (for example: hi)."
    read -rsp "3. Paste the bot token here (hidden): " token; echo
    [[ "$token" =~ ^[0-9]+:[A-Za-z0-9_-]{30,}$ ]] || { echo "That does not look like a bot token."; exit 1; }
    updates=$(curl -fsS "https://api.telegram.org/bot$token/getUpdates") || { echo "Telegram rejected the token."; exit 1; }
    chat=$(printf '%s' "$updates" | python3 -c 'import json,sys; r=json.load(sys.stdin)["result"]; print(r[-1]["message"]["chat"]["id"] if r and "message" in r[-1] else "")')
    [ -n "$chat" ] || { echo "No message found. Send your bot a message in Telegram, then run this again."; exit 1; }
    secret "$TOKEN_FILE" "$token"
    printf '%s' "$chat" > "$CHAT_FILE"
    render
    curl -fsS -o /dev/null "https://api.telegram.org/bot$token/sendMessage" \
      --data-urlencode "chat_id=$chat" --data-urlencode "text=✅ Thinkvalley monitoring is connected. Alerts will arrive here."
    echo "Done. Check Telegram for the confirmation message."
    ;;
  healthchecks)
    echo "Create a free check at https://healthchecks.io (Period 5 minutes, Grace 5 minutes)"
    echo "and add your Telegram or email there as its notification method."
    read -rp "Paste the ping URL (https://hc-ping.com/...): " url
    [[ "$url" =~ ^https://hc-ping\.com/[A-Za-z0-9/_-]+$ ]] || { echo "That does not look like a Healthchecks.io ping URL."; exit 1; }
    secret "$HC_FILE" "$url"
    curl -fsS -m 10 -o /dev/null "$url" && echo "Ping sent."
    render
    ;;
  test)
    amtool alert add TestAlert severity=warning instance=test \
      --annotation=summary="Test alert from Thinkvalley monitoring" \
      --annotation=description="If you can read this, alerts work. It resolves in about 5 minutes." \
      --end="$(date -u -d '+5 min' +%Y-%m-%dT%H:%M:%SZ)" --alertmanager.url=http://127.0.0.1:9093
    echo "Test alert sent; it should arrive within a minute."
    ;;
  render) render ;;
  *) sed -n '2,6p' "$0"; exit 1 ;;
esac
