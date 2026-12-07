#!/usr/bin/env bash
# Start Rakazo inside a GitHub Codespace, so no server is needed.
#
#   sudo bash codespaces-start.sh
#
# Optional: pass model settings straight through to the installer, e.g.
#   sudo bash codespaces-start.sh --model-provider groq --model <model-id> --model-key-file /tmp/model.key
#   sudo bash codespaces-start.sh --enable-whatsapp --whatsapp-env-file /tmp/whatsapp.env
#
# Everything after the script name is handed to install-rakazo.sh unchanged.
set -euo pipefail

if [ -z "${CODESPACE_NAME:-}" ]; then
  echo "This script is for GitHub Codespaces only (CODESPACE_NAME is not set)." >&2
  echo "On a normal server, run:  sudo bash install-rakazo.sh --domain your.domain" >&2
  exit 1
fi

FORWARD_DOMAIN="${GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN:-app.github.dev}"
ORIGIN="${CODESPACE_NAME}-5173.${FORWARD_DOMAIN}"

cd "$(dirname "$0")"

# The container's Docker daemon starts a little after the codespace does. Wait
# for it instead of failing, otherwise the automatic start aborts on first boot.
docker_ready() { sudo docker info >/dev/null 2>&1; }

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
  echo "   and run  sudo bash codespaces-start.sh  again." >&2
  exit 1
fi
echo "==> Docker is ready"

echo "==> Codespace public origin: https://${ORIGIN}"
echo "==> Installing Rakazo. Expect a few minutes while the images download."

# --no-caddy: Codespaces already serves HTTPS on the forwarded port, and there
# is no systemd in here to run a Caddy service.
sudo bash install-rakazo.sh --domain "$ORIGIN" --no-caddy "$@"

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
echo "        https://${ORIGIN}"
echo
echo " First visit: sign up with your email. That account is the owner."
echo " Then Settings -> Models to add a free model key."
echo " If the browser shows 502, the images are still starting: wait a"
echo " minute, then reload. Check with:  sudo docker ps"
echo " Reminder: a codespace stops when idle, so this is for using and"
echo " testing now, not for 24/7 running."
echo "=================================================================="
