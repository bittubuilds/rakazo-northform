#!/usr/bin/env bash
# Start Rakazo inside a GitHub Codespace, so no server is needed.
#
#   bash codespaces-start.sh
#
# Run it WITHOUT sudo: sudo throws away CODESPACE_NAME, and the script needs
# that to build your public codespace URL. It uses sudo itself for the parts
# that need root.
#
# Optional: pass settings straight through to the installer, e.g.
#   bash codespaces-start.sh --model-provider groq --model <model-id> --model-key-file /tmp/model.key
#   bash codespaces-start.sh --enable-whatsapp --whatsapp-env-file /tmp/whatsapp.env
#
# Everything after the script name is handed to install-rakazo.sh unchanged.
set -euo pipefail

cd "$(dirname "$0")"

# Find the codespace name. `sudo` strips the environment, so also look in the
# files Codespaces keeps on disk.
find_codespace_name() {
  if [ -n "${CODESPACE_NAME:-}" ]; then
    printf '%s' "$CODESPACE_NAME"
    return 0
  fi
  for f in /workspaces/.codespaces/shared/.env /workspaces/.codespaces/shared/env; do
    [ -r "$f" ] || continue
    name=$(grep -m1 '^CODESPACE_NAME=' "$f" 2>/dev/null | cut -d= -f2- | tr -d '"'"'"' \r')
    if [ -n "$name" ]; then
      printf '%s' "$name"
      return 0
    fi
  done
  return 1
}

CODESPACE=$(find_codespace_name || true)
FORWARD_DOMAIN="${GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN:-app.github.dev}"

if [ -z "$CODESPACE" ]; then
  echo "Could not read the codespace name." >&2
  echo "Run this script WITHOUT sudo, from the repo folder:" >&2
  echo "    bash codespaces-start.sh" >&2
  echo "If that still fails, pass the name yourself (in a normal shell):" >&2
  echo "    sudo bash codespaces-start.sh --domain \"\$CODESPACE_NAME-5173.app.github.dev\"" >&2
  echo "On a real server instead, use:  sudo bash install-rakazo.sh --domain your.domain" >&2
  exit 1
fi

ORIGIN="https://${CODESPACE}-5173.${FORWARD_DOMAIN}"

run_root() {
  if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi
}

# The container's Docker daemon starts a little after the codespace does. Wait
# for it instead of failing, otherwise the automatic start aborts on first boot.
docker_ready() { run_root docker info >/dev/null 2>&1; }

if ! docker_ready; then
  echo "==> Waiting for Docker inside the codespace (up to 2 minutes)"
  for _ in $(seq 1 60); do
    docker_ready && break
    sleep 2
  done
fi

if ! docker_ready; then
  echo "!! Docker never came up in this codespace." >&2
  echo "   Reload the window (Ctrl+Shift+P -> Developer: Reload Window)" >&2
  echo "   and run  bash codespaces-start.sh  again." >&2
  exit 1
fi
echo "==> Docker is ready"

echo "==> Codespace public origin: ${ORIGIN}"
echo "==> Installing Rakazo. Expect a few minutes while the images download."

# --no-caddy: Codespaces already serves HTTPS on the forwarded port, and there
# is no systemd in here to run a Caddy service.
run_root bash install-rakazo.sh --domain "$ORIGIN" --no-caddy "$@"

# Rakazo's own install-images.sh can rewrite .env with loopback defaults, which
# makes the browser's real address fail with "Invalid origin". Force it back.
echo "==> Making sure the public origin is ${ORIGIN}"
if [ -f /opt/rakazo/.env ]; then
  run_root sed -i \
    -e "s#^BETTER_AUTH_URL=.*#BETTER_AUTH_URL=${ORIGIN}#" \
    -e "s#^WEB_ORIGIN=.*#WEB_ORIGIN=${ORIGIN}#" \
    -e "s#^API_URL=.*#API_URL=${ORIGIN}#" \
    -e "s#^RAKAZO_HOST=.*#RAKAZO_HOST=${CODESPACE}-5173.${FORWARD_DOMAIN}#" \
    /opt/rakazo/.env
  # The VS Code 'Simple Browser' tab opens the app at http://localhost:5173, so
  # its origin is loopback, not the public codespace URL. Trust both.
  extra_origins="http://localhost:5173,http://127.0.0.1:5173"
  if grep -q '^RAKAZO_EXTRA_AUTH_ORIGINS=' /opt/rakazo/.env; then
    run_root sed -i "s#^RAKAZO_EXTRA_AUTH_ORIGINS=.*#RAKAZO_EXTRA_AUTH_ORIGINS=${extra_origins}#" /opt/rakazo/.env
  else
    printf 'RAKAZO_EXTRA_AUTH_ORIGINS=%s\n' "$extra_origins" | run_root tee -a /opt/rakazo/.env >/dev/null
  fi
  compose_files=(-f docker-compose.images.yml)
  [ -f /opt/rakazo/docker-compose.override.yml ] && compose_files+=(-f docker-compose.override.yml)
  ( cd /opt/rakazo && run_root docker compose "${compose_files[@]}" up -d ) || true
fi

echo
echo "==> Waiting for the web app on port 5173"
for _ in $(seq 1 90); do
  if curl -fsS -o /dev/null http://127.0.0.1:5173/ 2>/dev/null; then
    echo "==> Rakazo is answering on port 5173"
    break
  fi
  sleep 4
done

echo
echo "=================================================================="
echo " Rakazo is running. To open it:"
echo "   1. Open the Ports tab (next to Terminal)."
echo "   2. Find port 5173, then click 'Open in Browser'."
echo "   3. That URL is your Rakazo:"
echo "        ${ORIGIN}"
echo
echo " First visit: sign up with your email. That account is the owner."
echo " Then Settings -> Models to add a free model key."
echo " If the browser shows 502, the images are still starting: wait a"
echo " minute, then reload. Check with:  sudo docker ps"
echo " Reminder: a codespace stops when idle, so this is for using and"
echo " testing now, not for 24/7 running."
echo "  404039.  404039."
echo "=================================================================="
