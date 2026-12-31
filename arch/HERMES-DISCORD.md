# Discord on the Hermes gateway

Discord is an optional adapter of the [Arch user gateway](USAGE.md#gateway-over-ssh),
not a second service. Use the same account and default profile. Neither the
[LAN TLS cutover](HERMES-RESTORE.md) nor extra inbound ports are required
for this bot. Check the [upstream Discord guide](https://hermes-agent.nousresearch.com/docs/user-guide/messaging/discord)
for the intents and permissions required by your installed release.

## 1. Create the Discord application

In the [Developer Portal](https://discord.com/developers/applications),
create an application or select the existing one. On **Bot**, review the
privileged intents (Message Content and Server Members). Enable the ones
required by the adapter and save. Don't make a private bot public just to
install it on your own server.

## 2. Get or rotate the token

Use the Bot page to obtain a token. **Reset Token invalidates the old one**;
only reset when creating or rotating credentials. Enter it directly in the
setup wizard or private credential file on the gateway host. Don't paste it
into a command, log or repository. When rotating, skip the invite step.

## 3. Invite the bot

Use the portal's installation link or OAuth2 URL generator with the `bot`
and `applications.commands` scopes. An authorized server manager should
approve only the needed channel permissions (view, send and read history for
basic chat; add files, reactions, threads or voice only as needed). Check
channel overrides. A Discord invite is not a Hermes user allowlist.

## 4. Configure Hermes

Run `hermes --profile default gateway setup` as the gateway user and choose
Discord. Configure a provider with `hermes model` if needed. Verify the
settings rather than assuming the wizard picked the right owner:

- `DISCORD_BOT_TOKEN`: private credential in `~/.hermes/.env`.
- `DISCORD_ALLOWED_USERS`: explicitly restrict access to trusted numeric
  Discord user IDs (Developer Mode → Copy User ID). Check any broader
  allow-all settings too. A permitted user can invoke the agent's tools.
- Optional `DISCORD_HOME_CHANNEL` and `DISCORD_HOME_CHANNEL_THREAD_ID`:
  delivery targets for proactive messages. They don't grant access.

Leave mention requirements in place unless you deliberately configure
`discord.free_response_channels` for specific channels. Review thread
behavior (`discord.free_response_auto_thread`) before enabling it.

## 5. Activate and verify

If not installed, follow [gateway setup](USAGE.md#gateway-over-ssh) once.
For an existing service, wait for active work to finish, then reload the
changed credentials with `systemctl --user restart hermes-gateway.service`.
Check `hermes --profile default gateway status` and the user journal for
the Discord connection. Test a DM from an allowed account and an @mention
in an authorized channel.

If offline, check the token and requested intents. If online but silent,
check the user ID, channel permissions and mention policy. Keep logs private.
