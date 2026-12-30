# Hermes backup / restore / TLS

How to move Hermes (including the LAN TLS endpoint for group chats) to a
fresh install. The machine hostname may change between installs — everything
here keys off the **service alias** `hermes.marg.town` (override: set
`HERMES_TLS_NAME`), which is re-pointed at the current machine's LAN IP
during restore. Nothing below touches other LAN hosts — everything is
scoped to this machine.

## Layout

- `bin/arch/hermes-backup` — tar `~/.hermes` (config, .env secrets, state.db,
  sessions, skills, profiles, cron, memories) to
  `~/hermes-backup-<date>.tar.gz`. Excludes regenerable state: `cache/`,
  `logs/`, `tools/`, `installs/`, `hermes-agent/`, `node_modules/`,
  `state-snapshots/`. The archive contains
  secrets — guard it like a key.
- `bin/arch/hermes-restore <archive>` — fresh-install path: installs Hermes,
  extracts the home, installs the TLS terminator units from
  `arch/systemd/user/`, re-registers the machine with the OPNsense cert
  pipeline, re-writes `room_link_url`, and (re)installs the gateway service
  via `arch/setup-hermes-gateway.sh`. Refuses to run while a gateway is
  active on the same machine (state.db is live).
- `bin/arch/opnsense-dhcp-reserve` — Kea DHCPv4 reservations on OPNsense:
  bare = list all; `set` reserves this machine's current IP + MAC +
  hostname (idempotent, so a fresh install keeps its address); `set IP
  [MAC] [HOSTNAME]` for explicit ones; `del <ip-or-mac>` removes.
- `bin/arch/opnsense-cert-register` — the idempotent OPNsense half, also
  runnable standalone (configured via `TLS_NAME`/`TLS_SFTP_PORT`/
  `TLS_CERT_DIR`/`TLS_RESTART_UNIT`; `hermes-restore` passes the hermes
  values): finds-or-creates the Unbound override
  (`hermes.marg.town` → this machine's LAN IP), the SFTP push action
  (sshd must listen on **:8631**), the Let's Encrypt cert (reuses the
  `letsencrypt-prod` account and the shared dns01/Cloudflare validation by
  name — no UUIDs or tokens in this repo), wires the push identity into
  `authorized_keys`, signs if needed, pushes the cert here and restarts
  `hermes-tls.service`. Needs `OPNSENSE_API_KEY`/`OPNSENSE_API_SECRET`,
  which ride along inside the backup's `.env`.
- `bin/arch/hermes-tls-bridge [listen upstream]` + `arch/systemd/user/hermes-tls*`,
  `hermes-webapp-tls*` — byte-pipe TLS terminators, no HTTP parsing (SSE and
  websockets pass through). Defaults front the API server: https :8643 →
  127.0.0.1:8642. A second instance fronts the gateway webapp for
  mobile/Desktop clients: https :8644 → 127.0.0.1:9120; `webapp.public_url`
  names that https URL and the Nous Portal OAuth client is registered
  against it (`hermes webapp register`). Reload path units restart both
  terminators when a renewed cert is pushed. `room_link_url` must read
  `https://hermes.marg.town:8643` (room links only accept https
  off-loopback; loopback-only upstreams make the TLS endpoints the only
  network paths — never port-forward the plain-HTTP listeners directly).

## Fresh machine workflow

On the old machine:

    hermes-backup                      # → ~/hermes-backup-<date>.tar.gz
    # copy the archive somewhere safe

On the new machine (Arch kit installed, user has ssh keys):

    git clone <dot-files> ~/dot-files
    ~/dot-files/bin/arch/hermes-restore ~/hermes-backup-<date>.tar.gz

Then: `hermes model` if the provider needs re-picking; browser/desktop
clients must sign in again (cookies do not survive). Bots keep working —
the API key (`API_SERVER_KEY`) travels in `.env`.

## Same-machine idempotency

Every piece is safe to re-run: `opnsense-cert-register` finds existing
objects and no-ops; `hermes-restore` re-extracts the archive and re-links
units (refuse-live guard: set `HERMES_RESTORE_ALLOW_LIVE=1` only when the
archive matches what is running).
