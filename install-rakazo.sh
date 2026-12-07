#!/usr/bin/env bash
# Install Rakazo (self-hosted) on a fresh Ubuntu 22.04+ server.
#
#   sudo bash install-rakazo.sh --domain app.example.com
#
# WhatsApp: PAUSED for now. The whole integration stays in this script and is
# switched off unless you ask for it, so it is ready whenever the number is.
# Nothing is deleted by leaving it off. To turn it on later:
#   sudo bash install-rakazo.sh --domain app.example.com --enable-whatsapp \
#     --whatsapp-env-file /root/whatsapp.env
#
# Optional, to set the deployment model (needed before a PUBLIC WhatsApp number
# will answer strangers — open-signup messaging only starts when the
# environment itself has a model):
#     --model-provider openrouter --model <model-id> --model-key-file /root/model.key
#
# --no-caddy : set the public origin but do not install or run Caddy. Use this
#              when something else already terminates HTTPS, for example a
#              GitHub Codespace.
#
# Run it as root on the server. Safe to re-run.
set -euo pipefail

DOMAIN=""
WA_TOKEN=""
WA_PHONE_ID=""
WA_APP_SECRET=""
WA_VERIFY=""
WA_ENV_FILE=""
WA_PUBLIC=0
WA_ENABLE=0   # WhatsApp is off by default; --enable-whatsapp turns it on
MODEL_PROVIDER=""
MODEL_ID=""
MODEL_KEY_FILE=""
NO_CADDY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --domain) DOMAIN="${2:-}"; shift 2 ;;
    --domain=*) DOMAIN="${1#*=}"; shift ;;
    --whatsapp-env-file) WA_ENV_FILE="${2:-}"; shift 2 ;;
    --whatsapp-env-file=*) WA_ENV_FILE="${1#*=}"; shift ;;
    --whatsapp-token) WA_TOKEN="${2:-}"; shift 2 ;;
    --whatsapp-phone-id) WA_PHONE_ID="${2:-}"; shift 2 ;;
    --whatsapp-app-secret) WA_APP_SECRET="${2:-}"; shift 2 ;;
    --whatsapp-verify-token) WA_VERIFY="${2:-}"; shift 2 ;;
    --whatsapp-public) WA_PUBLIC=1; shift ;;
    --enable-whatsapp) WA_ENABLE=1; shift ;;
    --model-provider) MODEL_PROVIDER="${2:-}"; shift 2 ;;
    --model) MODEL_ID="${2:-}"; shift 2 ;;
    --model-key-file) MODEL_KEY_FILE="${2:-}"; shift 2 ;;
    --no-caddy) NO_CADDY=1; shift ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

# Paused: ignore WhatsApp options instead of half-configuring the deployment,
# and leave any credentials file untouched so it can be used later.
if [ "$WA_ENABLE" -eq 0 ] && { [ -n "$WA_TOKEN" ] || [ -n "$WA_PHONE_ID" ] \
  || [ -n "$WA_APP_SECRET" ] || [ -n "$WA_VERIFY" ] || [ -n "$WA_ENV_FILE" ] \
  || [ "$WA_PUBLIC" -eq 1 ]; }; then
  echo "!! WhatsApp is paused in this deployment, so the --whatsapp-* options are ignored."
  echo "   Your files were not touched. Re-run with --enable-whatsapp when you want it live."
  WA_TOKEN=""; WA_PHONE_ID=""; WA_APP_SECRET=""; WA_VERIFY=""; WA_ENV_FILE=""; WA_PUBLIC=0
fi

if [ "$(id -u)" -ne 0 ]; then
  echo "Run this as root:  sudo bash install-rakazo.sh --domain app.example.com"
  exit 1
fi

RAKAZO_DIR=/opt/rakazo
ENV_FILE="$RAKAZO_DIR/.env"
RAKAZO_TAG=v0.20.0   # pin a stable release; latest also works

# Set KEY=VALUE in .env without sed (tokens contain / | & and would corrupt sed).
set_env() {
  local key="$1" value="$2" tmp
  tmp="$(mktemp)"
  awk -v k="$key" -v v="$value" '
    BEGIN { done = 0 }
    index($0, k "=") == 1 { print k "=" v; done = 1; next }
    { print }
    END { if (!done) print k "=" v }
  ' "$ENV_FILE" > "$tmp"
  mv -- "$tmp" "$ENV_FILE"
}

# Turn a setting off by commenting it out, so paused features keep their name and
# can be re-enabled later instead of being deleted. Docker/Rakazo ignore comments.
disable_env() {
  local key="$1" tmp
  [ -f "$ENV_FILE" ] || return 0
  tmp="$(mktemp)"
  awk -v k="$key" '
    index($0, k "=") == 1 { print "# " $0; next }
    { print }
  ' "$ENV_FILE" > "$tmp"
  mv -- "$tmp" "$ENV_FILE"
}

# Read the WhatsApp credentials from a key=value file, then remove the file so
# the secrets do not linger. Keep it out of version control.
if [ "$WA_ENABLE" -eq 1 ] && [ -n "$WA_ENV_FILE" ]; then
  if [ ! -f "$WA_ENV_FILE" ]; then
    echo "No such file: $WA_ENV_FILE" >&2
    exit 1
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    case "$line" in
      WHATSAPP_ACCESS_TOKEN=*) WA_TOKEN="${line#*=}" ;;
      WHATSAPP_PHONE_NUMBER_ID=*) WA_PHONE_ID="${line#*=}" ;;
      WHATSAPP_APP_SECRET=*) WA_APP_SECRET="${line#*=}" ;;
      WHATSAPP_VERIFY_TOKEN=*) WA_VERIFY="${line#*=}" ;;
    esac
  done < "$WA_ENV_FILE"
  rm -f -- "$WA_ENV_FILE"
  echo "==> Read WhatsApp credentials from file and deleted it"
fi

echo "==> Docker"
if ! command -v docker >/dev/null 2>&1; then
  curl -fsSL https://get.docker.com | sh
fi
# Start Docker only on a normal systemd host. Inside a container (Codespaces,
# devcontainers) Docker is already running and systemd is not present.
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl enable --now docker
fi
docker compose version >/dev/null

echo "==> Java-free prerequisites"
apt-get update -qq
apt-get install -y -qq curl openssl ca-certificates >/dev/null

echo "==> Fetching the Rakazo installer"
mkdir -p "$RAKAZO_DIR"
cd "$RAKAZO_DIR"
if [ ! -f install-images.sh ]; then
  curl -fsSLO "https://raw.githubusercontent.com/elie222/rakazo/${RAKAZO_TAG}/infra/compose/install-images.sh"
fi

if [ ! -f .env ]; then
  echo "==> Preparing .env (secrets generated locally, never sent anywhere)"
  RAKAZO_IMAGE_TAG="$RAKAZO_TAG" bash install-images.sh --prepare-only
else
  echo "==> Keeping existing .env"
fi

# Public origin: the app refuses any address it was not told about.
if [ -n "$DOMAIN" ]; then
  ORIGIN="https://${DOMAIN}"
  sed -i "s#^BETTER_AUTH_URL=.*#BETTER_AUTH_URL=${ORIGIN}#" .env
  sed -i "s#^WEB_ORIGIN=.*#WEB_ORIGIN=${ORIGIN}#" .env
  sed -i "s#^API_URL=.*#API_URL=${ORIGIN}#" .env
  grep -q '^RAKAZO_HOST=' .env \
    && sed -i "s#^RAKAZO_HOST=.*#RAKAZO_HOST=${DOMAIN}#" .env \
    || echo "RAKAZO_HOST=${DOMAIN}" >> .env
fi

# A local model on CPU needs a long, patient timeout. Harmless with hosted models.
grep -q '^MODEL_STREAM_TIMEOUT_MS=' .env || cat >> .env <<'EOF'

# Slow-model patience (only matters for local Ollama/LM Studio models on CPU)
MODEL_STREAM_TIMEOUT_MS=1800000
MODEL_STREAM_IDLE_TIMEOUT_MS=1800000
EOF

# --- Deployment model -------------------------------------------------------
# Open-signup messaging (a PUBLIC WhatsApp number that answers strangers) only
# switches on at startup when the environment itself has a model configured.
if [ -n "$MODEL_PROVIDER" ] || [ -n "$MODEL_ID" ]; then
  if [ -z "$MODEL_PROVIDER" ] || [ -z "$MODEL_ID" ]; then
    echo "--model-provider and --model must be given together." >&2
    exit 1
  fi
  set_env PI_DEFAULT_PROVIDER "$MODEL_PROVIDER"
  set_env PI_DEFAULT_MODEL "$MODEL_ID"
  if [ -n "$MODEL_KEY_FILE" ]; then
    if [ ! -f "$MODEL_KEY_FILE" ]; then
      echo "No such file: $MODEL_KEY_FILE" >&2
      exit 1
    fi
    MODEL_KEY="$(tr -d '\r\n' < "$MODEL_KEY_FILE")"
    rm -f -- "$MODEL_KEY_FILE"
    case "$MODEL_PROVIDER" in
      openrouter) set_env OPENROUTER_API_KEY "$MODEL_KEY" ;;
      groq) set_env GROQ_API_KEY "$MODEL_KEY" ;;
      google|gemini) set_env GEMINI_API_KEY "$MODEL_KEY" ;;
      anthropic) set_env ANTHROPIC_API_KEY "$MODEL_KEY" ;;
      deepseek) set_env DEEPSEEK_API_KEY "$MODEL_KEY" ;;
      *) set_env OPENROUTER_API_KEY "$MODEL_KEY" ;;
    esac
    unset MODEL_KEY
  fi
  echo "==> Deployment model set to ${MODEL_PROVIDER} / ${MODEL_ID}"
fi

# --- WhatsApp Business Cloud (PAUSED, kept for later) -----------------------
# Rakazo's own adapter. It mounts only when all four values are present, and it
# is only configured here when --enable-whatsapp is passed.
# DMs only; Rakazo has no WhatsApp group support and no template sending.
if [ "$WA_ENABLE" -eq 1 ] && { [ -n "$WA_TOKEN" ] || [ -n "$WA_PHONE_ID" ] \
  || [ -n "$WA_APP_SECRET" ]; }; then
  if [ -z "$WA_TOKEN" ] || [ -z "$WA_PHONE_ID" ] || [ -z "$WA_APP_SECRET" ]; then
    echo "WHATSAPP_ACCESS_TOKEN, WHATSAPP_PHONE_NUMBER_ID and WHATSAPP_APP_SECRET" >&2
    echo "must all be supplied; Rakazo ignores a partial set." >&2
    exit 1
  fi
  set_env WHATSAPP_ACCESS_TOKEN "$WA_TOKEN"
  set_env WHATSAPP_PHONE_NUMBER_ID "$WA_PHONE_ID"
  set_env WHATSAPP_APP_SECRET "$WA_APP_SECRET"
  if [ -z "$WA_VERIFY" ]; then
    WA_VERIFY="$(openssl rand -hex 24)"
    echo "==> Generated WHATSAPP_VERIFY_TOKEN (reuse this exact value in Meta's webhook form)"
  fi
  set_env WHATSAPP_VERIFY_TOKEN "$WA_VERIFY"
  if [ "$WA_PUBLIC" -eq 1 ]; then
    # Strangers who message the number get a chat-only account, and their runs
    # bill this deployment's model key.
    set_env MESSAGING_OPEN_SIGNUP true
    echo "==> Public WhatsApp enabled: unknown senders may start consultations"
  else
    set_env MESSAGING_OPEN_SIGNUP false
    echo "==> WhatsApp on, but only the linked owner's number reaches the bot"
  fi
else
  # Switched off. Comment the settings out rather than deleting them, so the
  # adapter cannot mount and nothing WhatsApp-related is live.
  for wa_key in WHATSAPP_ACCESS_TOKEN WHATSAPP_PHONE_NUMBER_ID WHATSAPP_APP_SECRET \
                WHATSAPP_VERIFY_TOKEN MESSAGING_OPEN_SIGNUP; do
    disable_env "$wa_key"
  done
  echo "==> WhatsApp is switched off for now (settings kept, commented out in .env)"
  echo "    Turn it back on later with --enable-whatsapp plus the --whatsapp-* options."
fi

echo "==> Starting Rakazo (Postgres + API + worker + web + bot supervisor)"
bash install-images.sh

if [ -n "$DOMAIN" ] && [ "$NO_CADDY" -eq 0 ]; then
  echo "==> HTTPS with Caddy"
  if ! command -v caddy >/dev/null 2>&1; then
    apt-get install -y -qq debian-keyring debian-archive-keyring apt-transport-https >/dev/null
    curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/gpg.key \
      | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
    curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt \
      > /etc/apt/sources.list.d/caddy-stable.list
    apt-get update -qq && apt-get install -y -qq caddy >/dev/null
  fi
  cat > /etc/caddy/Caddyfile <<EOF
${DOMAIN} {
	reverse_proxy 127.0.0.1:5173
}
EOF
  systemctl restart caddy
fi

# WhatsApp only works if the containers actually received the values. Compose
# passes a container only the settings it names, so check rather than assume.
if [ "$WA_ENABLE" -eq 1 ] && [ -n "$WA_TOKEN" ]; then
  compose_args=(-f docker-compose.images.yml)
  [ -f docker-compose.override.yml ] && compose_args+=(-f docker-compose.override.yml)
  passed="$(docker compose --env-file "$ENV_FILE" "${compose_args[@]}" config --environment 2>/dev/null \
    | grep -c '^WHATSAPP_ACCESS_TOKEN=' || true)"
  if [ "${passed:-0}" -eq 0 ]; then
    echo
echo " !! WARNING: the containers are NOT receiving WHATSAPP_ACCESS_TOKEN." >&2
    echo "    WhatsApp will not work. Add it back with an override file:" >&2
    echo "    /opt/rakazo/docker-compose.override.yml" >&2
    echo "      services:" >&2
    echo "        api:" >&2
    echo "          environment: [WHATSAPP_ACCESS_TOKEN, WHATSAPP_PHONE_NUMBER_ID," >&2
    echo "            WHATSAPP_APP_SECRET, WHATSAPP_VERIFY_TOKEN, MESSAGING_OPEN_SIGNUP]" >&2
    echo "        worker:" >&2
    echo "          environment: [WHATSAPP_ACCESS_TOKEN, WHATSAPP_PHONE_NUMBER_ID," >&2
    echo "            WHATSAPP_APP_SECRET, WHATSAPP_VERIFY_TOKEN, MESSAGING_OPEN_SIGNUP]" >&2
    echo "    then re-run this script." >&2
  else
    echo "==> WhatsApp credentials reached the containers"
  fi
fi

echo
echo "================================================================"
echo " Rakazo is up."
[ -n "$DOMAIN" ] && echo " Open: https://${DOMAIN}" || echo " Open: http://127.0.0.1:5173 (use an SSH tunnel from your machine:"
[ -n "$DOMAIN" ] || echo "   ssh -N -L 5173:127.0.0.1:5173 root@<server-ip>)"
if [ "$NO_CADDY" -eq 1 ]; then
  echo " No Caddy was installed (--no-caddy). Open port 5173 through whatever"
  echo " proxies HTTPS: in a Codespace, the Ports tab -> 5173 -> Open in Browser."
fi
echo
echo " NEXT STEPS (do these in the app):"
echo " 1. Sign up with your email. That account is the owner."
echo " 2. Settings -> Models -> Add provider -> paste your free model key"
echo "    (Groq / Google / OpenRouter free tier, or a local Ollama URL)."
echo " 3. Create a bot, paste the contents of northform-bot.md as its job."
echo " 4. Settings -> Approvals -> use 'Ask' for anything outbound."
echo " 5. Lock signups: sed -i 's/^SIGNUPS_ENABLED=.*/SIGNUPS_ENABLED=false/' ${RAKAZO_DIR}/.env"
 echo "    then re-run: bash ${RAKAZO_DIR}/install-images.sh"
if [ "$WA_ENABLE" -eq 1 ] && [ -n "$WA_TOKEN" ]; then
  echo
  echo " WHATSAPP — one step left in Meta's dashboard:"
  if [ -n "$DOMAIN" ]; then
    echo "   Callback URL: https://${DOMAIN}/api/v1/messaging/webhook/whatsapp"
  else
    echo "   Callback URL: https://<your-domain>/api/v1/messaging/webhook/whatsapp"
    echo "   (a public HTTPS URL is required; loopback will not work)"
  fi
  echo "   Verify token: the WHATSAPP_VERIFY_TOKEN value in ${ENV_FILE}"
  echo "   Subscribe to the 'messages' field, then send a real message from a phone."
  echo "   In the app: Settings -> Messaging -> pick the bot -> WhatsApp -> send the link code"
  echo "   to the business number from your own phone, so the dashboard and WhatsApp share one bot."
fi

echo
echo " BACK THIS UP NOW: the ENCRYPTION_KEY line in ${RAKAZO_DIR}/.env."
echo " Without it, saved credentials cannot be decrypted."
echo "================================================================"
