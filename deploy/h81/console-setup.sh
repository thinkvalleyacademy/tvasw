#!/bin/bash
# Turn on console.thinkvalleysoftwares.in on H81 (run from your Mac after deploy.sh).
# Saves the Google client ID and admin emails, and adds the address to the tunnel.
# Safe to run again, for example to change the admin emails.
set -euo pipefail

SERVER="${SERVER:-tva-pd@100.114.88.64}"
CONSOLE_HOST="console.thinkvalleysoftwares.in"

read -rp "Google OAuth client ID (ends with .apps.googleusercontent.com): " CLIENT_ID
[[ "$CLIENT_ID" =~ ^[0-9A-Za-z-]+\.apps\.googleusercontent\.com$ ]] || { echo "That doesn't look like a Google client ID." >&2; exit 1; }
read -rp "Console admin Google emails, comma-separated: " ADMINS
[[ "$ADMINS" =~ ^[^[:space:]]+@[^[:space:]]+$ ]] || { echo "Enter at least one email, without spaces." >&2; exit 1; }

ssh "$SERVER" bash -s -- "$CLIENT_ID" "$ADMINS" "$CONSOLE_HOST" <<'REMOTE'
set -euo pipefail
umask 077
CLIENT_ID="$1"; ADMINS="$2"; HOST="$3"

cd ~/apps/tvasw
for entry in "TVASW_CONSOLE_GOOGLECLIENTID=$CLIENT_ID" "TVASW_CONSOLE_ADMINEMAILS=$ADMINS"; do
  key="${entry%%=*}"
  grep -v "^$key=" backend.env > backend.env.new || true
  echo "$entry" >> backend.env.new
  mv backend.env.new backend.env
done
systemctl --user restart tvasw-backend
echo "Backend restarted with the console settings."

# Route the console address to the frontend, before the tunnel's catch-all rule
cd ~/.cloudflared
if grep -q "hostname: $HOST\$" tvasw.yml; then
  echo "Tunnel already serves $HOST."
else
  cp -a tvasw.yml "tvasw.yml.bak-$(date +%Y%m%d%H%M%S)"
  python3 - "$HOST" <<'PY'
import sys
host, path = sys.argv[1], 'tvasw.yml'
text = open(path).read()
catch_all = "  - service: http_status:404"
if catch_all not in text:
    sys.exit("tvasw.yml has no catch-all rule; add the console hostname by hand")
entry = f"  - hostname: {host}\n    service: http://127.0.0.1:4080\n"
open(path, 'w').write(text.replace(catch_all, entry + catch_all, 1))
PY
  cloudflared --config tvasw.yml tunnel ingress validate </dev/null
  systemctl --user restart tvasw-tunnel
  echo "Tunnel now serves $HOST."
fi

for i in $(seq 30); do
  curl -sf -m 3 http://127.0.0.1:8080/api/console/auth/config >/dev/null && break
  sleep 2
done
echo "Backend says: $(curl -s -m 5 http://127.0.0.1:8080/api/console/auth/config)"
ID=$(grep -oE '"TunnelID":"[^"]+' tvasw.json | cut -d'"' -f4)
echo
echo "Last step, in the Cloudflare dashboard (DNS for thinkvalleysoftwares.in), if not done yet:"
echo "  Type CNAME   Name console   Target $ID.cfargotunnel.com   Proxied (orange cloud)"
REMOTE

echo
echo "Then open https://$CONSOLE_HOST/"
