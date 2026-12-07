# Rakazo for Northform — deployment package

Everything needed to run one Rakazo instance as Northform's only business operator, reachable from its own dashboard.

**WhatsApp is switched off for now.** The integration, its settings and its runbook stay in this package so it can be turned on later — nothing WhatsApp-related is applied by default, and nothing was deleted.

## Files

- `install-rakazo.sh` — installs Rakazo v0.20.0 on a fresh Ubuntu server, with optional HTTPS and optional deployment model. WhatsApp support is included but **paused** (`--enable-whatsapp` re-enables it).
- `codespaces-start.sh` — one command that brings Rakazo up inside a GitHub Codespace, for when there is no server.
- `.devcontainer/devcontainer.json` — gives a Codespace Ubuntu, Docker and port 5173, and starts Rakazo automatically.
- `northform-bot.md` — the bot's job description. This is what makes Rakazo *Northform's* operator. Its WhatsApp chapter is currently inactive.
- `README.md` — this file.

## What the server needs

- Ubuntu 22.04 or newer, **2 vCPU / 4 GB RAM minimum**, 40 GB disk, Docker (the script installs it).
- A **domain name**. Not needed to start: without one the dashboard is reached over an SSH tunnel. It becomes required when WhatsApp is switched on, because webhooks only work over public HTTPS.
- A model. This is separate from Rakazo and is the only part that can cost money.

## Install

On the server, as root:

```bash
scp install-rakazo.sh northform-bot.md root@SERVER_IP:/root/
ssh root@SERVER_IP
sudo bash /root/install-rakazo.sh --domain app.yourdomain.com
```

Then, inside the app: sign up (that account is the owner), connect a model, create the bot, paste `northform-bot.md`.

Or clone the whole package on the server instead:

```bash
git clone https://github.com/bittubuilds/rakazo-northform.git /root/rakazo-northform
cd /root/rakazo-northform
sudo bash install-rakazo.sh --domain app.yourdomain.com
```

## No server? Run it in GitHub Codespaces

The repo ships a devcontainer, so a Codespace already has Ubuntu, Docker and port 5173 prepared.

1. Use this link, or open the repo, press the green **Code** button, choose the **Codespaces** tab, then **Create codespace on main**:

   <https://codespaces.new/bittubuilds/rakazo-northform>

2. Wait for the codespace to build. It starts Rakazo by itself; the terminal shows `==> Starting Rakazo (this runs automatically)...`.
3. If you ever need to start it by hand, in the codespace terminal:

   ```bash
   bash codespaces-start.sh
   ```

   **Without `sudo`** — sudo throws away `CODESPACE_NAME`, and the script needs it to build your public URL. The script uses sudo itself where it needs root.

4. Wait for `Rakazo is answering on port 5173`. The first run pulls Postgres, the API, the worker and the web app, so give it several minutes.
5. The browser should open port **5173** on its own. Otherwise open the **Ports** tab, click port **5173**, then **Open in Browser**. That URL is Rakazo.

A 502 in the browser means the tunnel is up but the app is not answering yet: either it is still starting, or the install stopped with an error. Check `sudo docker ps` and read the terminal.

The start script reads `CODESPACE_NAME` to work out the public URL, passes it to the installer as `--domain`, and adds `--no-caddy` because Codespaces serves HTTPS itself and there is no systemd inside the container.

Free-plan limits, so there are no surprises: about 60 hours of a 2-core machine per month, and a codespace shuts down after roughly 30 minutes of inactivity. That makes this a good way to use and test Rakazo today, not a 24/7 home. When you want it always on, the same installer runs on any small Ubuntu server.

**The Codespaces route has not yet completed a full launch.** The devcontainer and the start script were written after the installer was tested on a real server, so the first working launch may still need a fix. If it fails, the terminal output is the thing to report.

## Choosing the model

| Option | Cost | Unlimited? | Works on a small free server? |
|---|---|---|---|
| Local model via Ollama | £0 forever | Yes | **No.** A 2-core box cannot process Rakazo's ~10k-token opening prompt in reasonable time |
| Groq free tier | £0, no card | No — ~1,000 requests and 200k tokens per day | Yes, fast |
| Google Gemini free tier | £0, no card | No — per-project daily caps | Yes |
| OpenRouter `:free` models | £0, no card | No — 50 requests/day (1,000 after a one-off $10) | Yes |

A local model is the only genuinely unlimited free option, and it needs roughly a 16-core / 32–64 GB machine to be usable at all. On a free 2-core VM, use a free API tier.

To use a local model, add to `/opt/rakazo/.env` and re-run the installer:

```env
RAKAZO_LOCAL_MODELS=qwen3:4b-instruct
RAKAZO_LOCAL_MODELS_URL=http://<host-lan-ip>:11434/v1
RAKAZO_LOCAL_CONTEXT_WINDOW=32768
PI_DEFAULT_PROVIDER=local
PI_DEFAULT_MODEL=qwen3:4b-instruct
PI_DEFAULT_CREDENTIALS=host
```

`127.0.0.1` will not work inside the containers — use the host's LAN IP and start Ollama with `OLLAMA_HOST=0.0.0.0:11434`.

## WhatsApp — paused, kept for later

**Current state: off.** The installer only configures WhatsApp when it is given `--enable-whatsapp`; without it, every `--whatsapp-*` option is ignored, any credentials file is left untouched, and any WhatsApp settings already in `/opt/rakazo/.env` are commented out (not deleted). There is no active WhatsApp number, no Meta webhook and no open-signup messaging on this deployment today.

Everything below is the plan for when it is switched on. Run the installer again with `--enable-whatsapp` to bring it back exactly as described.

### The good news

Rakazo has a **native WhatsApp Business Cloud adapter**. It is not a bolt-on: the same bot, memory and records serve the dashboard and WhatsApp. Nothing else needs to be built, and no second agent exists.

It turns on when these four values are in `/opt/rakazo/.env` and reach **both** the `api` and `worker` containers:

```env
WHATSAPP_ACCESS_TOKEN=
WHATSAPP_PHONE_NUMBER_ID=
WHATSAPP_APP_SECRET=
WHATSAPP_VERIFY_TOKEN=
```

The webhook lives at `/api/v1/messaging/webhook/whatsapp`. For our Caddy setup that is `https://your-domain/api/v1/messaging/webhook/whatsapp`; the signature header `X-Hub-Signature-256` must reach the API untouched, so never put a login or password in front of that path.

WhatsApp is **direct messages only** — Rakazo rejects groups, and it cannot enter group chats.

### What a public consultation number needs

This is the part that surprises people. By default Rakazo links a chat app to **one existing account**: you send a link code from your own phone and only your messages reach the bot. A stranger messaging the business number gets nothing.

To let prospects start conversations themselves you must also set:

```env
MESSAGING_OPEN_SIGNUP=true
```

Unknown senders then get their own chat-only account automatically. Two consequences:

- **Every prospect's runs bill the deployment's model key.** One viral message or one determined person can exhaust a free daily quota. There is no per-sender budget in Rakazo.
- Open-signup messaging only starts **if the environment itself has a model**, so the key must be in `.env`, not just added in Settings. That is why the installer has `--model-provider`, `--model` and `--model-key-file`.

Keep `SIGNUPS_ENABLED=false` regardless: that closes web sign-ups while leaving WhatsApp open.

### Full command

```bash
sudo bash /root/install-rakazo.sh --domain app.yourdomain.com \
  --enable-whatsapp \
  --model-provider openrouter --model <a:free-model-id> --model-key-file /root/model.key \
  --whatsapp-env-file /root/whatsapp.env --whatsapp-public
```

`--enable-whatsapp` is what actually switches it on; the other `--whatsapp-*` options do nothing without it. `whatsapp.env` holds the four `WHATSAPP_*` lines; the script reads it and deletes it. `--whatsapp-public` sets `MESSAGING_OPEN_SIGNUP=true`. Omit it for the owner-only setup.

To pause it again later, re-run the installer without `--enable-whatsapp`: the four `WHATSAPP_*` values and `MESSAGING_OPEN_SIGNUP` are commented out in `.env`, so the adapter stops mounting and replies stop immediately. Nothing is lost.

### Meta's side, in order

1. A **Meta Business portfolio**, a business app, and WhatsApp added to it. Age 18+, business documents and a payment method are all required by Meta — a card must be on file even if you never pay.
2. A **dedicated phone number** that is not already used for the WhatsApp consumer app, verified by SMS or voice, then registered with a six-digit PIN.
3. A **system-user access token** with `whatsapp_business_messaging` and `whatsapp_business_management` — not the temporary dashboard token.
4. The **webhook**: callback URL above, verify token matching `WHATSAPP_VERIFY_TOKEN`, subscribe to `messages`, and make sure the app is subscribed to the business account.
5. In Rakazo: **Settings → Messaging → pick the bot → WhatsApp → send the link code** to the business number from your own phone. This is how your dashboard chat and WhatsApp become one conversation with one memory.

### What it actually costs

Verified December 2026, and it is not zero:

- **Incoming messages: free.** Meta never charges for messages from users to businesses.
- **Replies inside the 24-hour window:** the first **1,000 service messages per month per number are free**, then charged per delivered message. Meta started charging for service messages on 1 October 2026, so "replies are always free" is out of date.
- **Outside that window, only pre-approved templates can be sent**, and each is charged. **Rakazo cannot send templates at all** — the product deliberately does not expose template sending.

That last point shapes the design: Rakazo can only ever *reply*. Follow-ups to a quiet prospect must go by email, or from your own hands. `northform-bot.md` is written to never promise a WhatsApp follow-up for exactly this reason.

### Meta's AI rules — read this before launch

Meta's terms (updated 15 January 2026) restrict **general-purpose AI assistants** to markets where Meta is legally required to allow them: the EEA including Italy, Brazil, and Türkiye. Those restrictions target companies offering an AI assistant *as the product*.

A business using an AI to answer its own enquiries is a normal business bot, and is allowed — provided you keep it incidental to Northform's business, disclose that it is AI, and give a clear route to a human. That is why the bot file confines it to Northform's services and requires handoff. What you must not do is present Rakazo to prospects as a general assistant they can ask anything, or resell it as an AI service on WhatsApp.

Also required by Meta and covered in the bot file: accurate business profile, honoured opt-outs, a privacy notice, and no bulk or unsolicited messaging.

### Test checklist

Nothing below has been run against a live number yet — there is no server and no Meta account. Run it in this order and stop at the first failure:

1. Public GET verification passes in Meta's dashboard.
2. A real message from a phone reaches Rakazo (not just the dashboard's sample event).
3. Rakazo replies to that phone in the same chat.
4. It replies correctly in English, in Hindi, and in Hinglish, matching whichever was used.
5. It completes a full consultation: business, goal, features, timeline, budget, recommendation, next step.
6. The lead appears in `leads.md` with the wa_id, and a second message from the same number updates it rather than duplicating it.
7. Conversation history survives a container restart.
8. Asking for a human produces a handoff and a notification to you.
9. "Stop" or "not interested" is recorded and nothing further is sent.
10. A message after 24 hours of silence fails cleanly with error 131047 rather than silently vanishing.
11. No paid service, trial or top-up was activated anywhere.

## After it works

- Set `SIGNUPS_ENABLED=false` so nobody else can create an account.
- Keep the `ENCRYPTION_KEY` from `.env` somewhere safe, with the database backup.
- Approvals: use **Ask** mode, with purchases always human-approved.

## What is still blocked

- No Meta Business account, business number or verification exists yet (WhatsApp is paused anyway). Meta requires the account holder to be 18+ and will ask for business documents, so this part has to be done by an adult on Northform's behalf — it cannot be created for you.
- No model key, so the bot does not reply yet.
- No approved price list or discount limits, so quotes remain the owner's job.
