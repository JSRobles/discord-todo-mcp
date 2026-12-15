#!/usr/bin/env bash
# Installs or updates the Discord reader MCP server on a Debian/Ubuntu VPS.
# Run from inside the project folder:  sudo ./install.sh
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Run as root: sudo ./install.sh" >&2
  exit 1
fi

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST=/opt/discord-todo-mcp
say() { printf '\n==> %s\n' "$*"; }
ask_yes() { read -r -p "$1 [y/N] " a; [[ "$a" =~ ^[Yy] ]]; }

# 1. Docker
if ! command -v docker >/dev/null 2>&1; then
  say "Docker is not installed."
  ask_yes "Install it with Docker's official script (get.docker.com)?" || { echo "Docker is required."; exit 1; }
  curl -fsSL https://get.docker.com | sh
fi
docker compose version >/dev/null 2>&1 || { echo "The Docker Compose plugin is missing. Install docker-compose-plugin and re-run." >&2; exit 1; }

# 2. Copy the project to /opt (keeps any existing .env)
say "Copying files to $DEST"
mkdir -p "$DEST"
if [ "$SRC" != "$DEST" ]; then
  for f in server.py requirements.txt Dockerfile docker-compose.yml Caddyfile .dockerignore .env.example README.md; do
    cp "$SRC/$f" "$DEST/$f"
  done
fi
cd "$DEST"

# 3. Ports 80/443 must be free unless our own stack already holds them
if ! docker compose ps --status running 2>/dev/null | grep -q caddy; then
  if ss -ltnH '( sport = :80 or sport = :443 )' | grep -q .; then
    echo "Something else is already listening on port 80 or 443:" >&2
    ss -ltnp '( sport = :80 or sport = :443 )' >&2
    echo "Stop it, or see the README for running behind your existing web server. Nothing was changed." >&2
    exit 1
  fi
fi

# 4. Create .env by asking for the secrets (typed input is not echoed or stored in shell history)
if [ -f .env ] && ! ask_yes ".env already exists. Replace it?"; then
  say "Keeping the existing .env"
else
  say "Discord settings"
  read -r -s -p "Bot token (input hidden): " TOKEN; echo
  [ -n "$TOKEN" ] || { echo "Token is required." >&2; exit 1; }
  read -r -p "Server IDs, comma-separated: " SERVERS
  [ -n "$SERVERS" ] || { echo "At least one server ID is required." >&2; exit 1; }
  read -r -p "Only these channel IDs (comma-separated, Enter for all): " CHANNELS

  IP="$(curl -4 -fsS --max-time 5 http://169.254.169.254/hetzner/v1/metadata/public-ipv4 2>/dev/null \
      || curl -4 -fsS --max-time 5 https://api.ipify.org 2>/dev/null || true)"
  DEFAULT_HOST=""
  [ -n "$IP" ] && DEFAULT_HOST="${IP//./-}.sslip.io"
  read -r -p "Public hostname [${DEFAULT_HOST:-none detected}]: " HOST
  HOST="${HOST:-$DEFAULT_HOST}"
  [ -n "$HOST" ] || { echo "A hostname is required." >&2; exit 1; }
  HOST="${HOST#https://}"; HOST="${HOST%%/*}"

  KEY="$(openssl rand -hex 32)"
  umask 077
  {
    printf 'DISCORD_BOT_TOKEN=%s\n' "$TOKEN"
    printf 'SERVER_IDS=%s\n' "$SERVERS"
    printf 'CHANNEL_IDS=%s\n' "$CHANNELS"
    printf 'MCP_API_KEY=%s\n' "$KEY"
    printf 'PUBLIC_HOST=%s\n' "$HOST"
  } > .env
  chmod 600 .env
  unset TOKEN
  NEW_KEY="$KEY"
fi

HOST="$(grep '^PUBLIC_HOST=' .env | cut -d= -f2-)"

# 5. Firewall: only touch ufw if it is already active, and only with permission
if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  if ! ufw status | grep -qE '^443'; then
    ask_yes "ufw is active. Allow ports 80 and 443?" && { ufw allow 80/tcp; ufw allow 443/tcp; }
  fi
fi
echo "Reminder: the Hetzner Cloud Firewall (in the Hetzner console) must also allow inbound TCP 80 and 443."

# 6. Start
say "Building and starting"
docker compose up -d --build

# 7. Check: no key must give 401 over HTTPS (the certificate can take a minute)
say "Waiting for HTTPS on $HOST"
code=000
for _ in $(seq 1 30); do
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "https://$HOST/mcp" || true)"
  [ "$code" = "401" ] && break
  sleep 3
done

if [ "$code" = "401" ]; then
  say "Working. A request without the key was refused (401), as intended."
else
  echo "Got HTTP $code instead of 401. Check DNS, ports 80/443 and: docker compose -f $DEST/docker-compose.yml logs" >&2
fi

cat <<EOT

Add this in Claude: Customize > Connectors > Add custom connector
  URL:             https://$HOST/mcp
  Authentication:  No sign in
  Request header:  authorization
EOT
if [ -n "${NEW_KEY:-}" ]; then
  echo "  Header value:    Bearer $NEW_KEY"
  echo
  echo "That key is shown only now. It is also saved in $DEST/.env (readable by root only)."
else
  echo "  Header value:    Bearer <MCP_API_KEY from $DEST/.env>"
fi
echo
echo "Update later: pull or copy the new files here, then run ./install.sh again and keep the existing .env."
