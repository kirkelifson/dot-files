# Hermes Discord Gateway Setup

How to set up (or re-key) the Hermes Discord bot on a fresh install.
Reference: https://hermes-agent.nousresearch.com/docs/user-guide/messaging/discord

## Prerequisites

- Hermes installed (`curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash`)
- A model provider configured (`hermes setup` / `hermes model`)

## 1. Create the Discord application

1. https://discord.com/developers/applications → **New Application**
2. **Bot** tab: leave **Public Bot** ON, **Require OAuth2 Code Grant** OFF
3. **Bot** tab → Privileged Gateway Intents: enable **Server Members Intent**
   and **Message Content Intent** (both REQUIRED — without Message Content
   Intent Discord refuses the connection and the bot never comes online).
   Save Changes.
4. Note the **Application ID** from General Information (for the invite URL).

## 2. Get the bot token

Bot tab → **Reset Token** → copy immediately (shown only once).
Re-keying an existing install is the same thing: Reset Token, then update
the env file and restart the gateway.

## 3. Invite the bot to your server

    https://discord.com/oauth2/authorize?client_id=YOUR_APP_ID&scope=bot+applications.commands&permissions=309240908864

Permissions integer 309240908864 = view/send/embed/attach/history +
threads + reactions + Connect/Speak (voice). You need Manage Server on
the target server to authorize.

## 4. Configure Hermes

Easiest:

    hermes gateway setup    # pick Discord, paste token

The wizard validates the token live, checks intents, prints the invite
link, and allowlists you as owner.

Manual alternative — `~/.hermes/.env`:

    DISCORD_BOT_TOKEN=<token>
    DISCORD_ALLOWED_USERS=<your Discord user ID>   # Dev Mode → right-click name → Copy User ID
    # DISCORD_HOME_CHANNEL=<channel ID>            # cron/proactive delivery target

Never put these in config.yaml — credentials live in `.env` only.

## 5. Run the gateway as a service

    hermes gateway install    # systemd user unit: hermes-gateway.service
    hermes gateway start
    hermes gateway status

Restart after any .env change: `systemctl --user restart hermes-gateway`

## 6. Verify

- Bot appears online in Discord within a few seconds
- DM it a message (DMs need no @mention; server channels need @mention by default)
- `journalctl --user -u hermes-gateway -f` for logs

## Troubleshooting

- Bot offline + log says "privileged Gateway Intents" → Message Content
  Intent is OFF in the Developer Portal.
- Bot online but ignores you → your user ID is missing from
  `DISCORD_ALLOWED_USERS` (usernames work too; display names do not).
- Logs: `~/.hermes/logs/gateway.log`
