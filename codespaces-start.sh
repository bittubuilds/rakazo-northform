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

echo "==> Codespace public origin: https://${ORIGIN}"
echo "==> Installing Rakazo. Expect a few minutes while the images download."

# --no-caddy: Codespaces already serves HTTPS on the forwarded port, and there
# is no systemd in here to run a Caddy service.
sudo bash install-rakazo.sh --domain "$ORIGIN" --no-caddy "$@"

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
echo " Reminder: a codespace stops when idle, so this is for using and"
echo " testing now, not for 24/7 running."
echo "=================================================================="
