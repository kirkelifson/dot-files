# Hermes backup, restore and LAN TLS

For a new gateway or SSH-only access, use [gateway setup](USAGE.md#gateway-over-ssh).
**`hermes-restore` is a network cutover, not a local import.** It changes
shared OPNsense state and grants SSH access without separate prompts. There
is no offline, local-only or dry-run mode. Skip it unless you administer
both endpoints and intend to move the service.

## Back up the default home

Run [`hermes-backup`](../bin/arch/hermes-backup) as the source user. Stop
writers (including the gateway) first for a consistent database: the script
uses tar, accepts exit 1 and does not take a SQLite snapshot.

```bash
(umask 077; ~/dot-files/bin/arch/hermes-backup)
```

`~/hermes-backup-<timestamp>.tar.gz` is **unencrypted**. It includes
`~/.hermes` settings, `.env`, authentication, sessions, skills, profiles,
cron and memories. Top-level exclusions under `.hermes` are `cache`, `logs`,
`tools`, `installs`, `hermes-agent`, `node_modules` and `state-snapshots`.
It does not follow a custom `HERMES_HOME`. Protect the archive like a key,
transfer it privately and keep the original until recovery is verified.

## Before restoring

Check these **before** invoking [the script](../bin/arch/hermes-restore);
some checks happen only after files or network services have changed.

- Use the regular gateway user on installed Arch, standard `~/.hermes`,
  with [gateway prerequisites](USAGE.md#gateway-over-ssh), Python 3.11+,
  GNU tar, `ip`, `ssh-keyscan`, `~/.local/bin` and `~/.config/systemd/user`.
  Keep the actual checkout at `~/dot-files`. Invoke the **checkout path**,
  not `~/bin/arch/hermes-restore`: it derives the repo from its invocation
  path and the `~/bin` symlink can point that lookup at the wrong directory.
- Use a trusted archive on a fresh target or preserve the existing home and
  units separately. Stop all local writers and retire the previous gateway
  before handover. The guard checks only an active local user
  `hermes-gateway.service`, not manual processes, other profiles or hosts.
- Verify authorization and reachability for the fixed OPNsense API alias
  `opnsense.marg.town` and Kea, Unbound and ACME. The helpers expect `OPNSENSE_API_KEY`
  and `OPNSENSE_API_SECRET` in the **restored** `~/.hermes/.env`. Check the
  selected interface, address, MAC and subnet: the DHCP helper filters by a
  fixed LAN prefix; the certificate helper picks a route's source address.
  These may disagree, especially on multihomed or VPN clients.
- Verify the firewall can reach this account by SFTP on **8631**, and check
  the destination host key independently. Inspect any existing ACME action's
  IP, user, port, key and remote path **before** allowing delivery. Matching
  actions are reused by name, not retargeted; a reinstall can send private
  keys to the previous host. New certificates use `letsencrypt-prod` and
  the first DNS-01 validation. Preserve any other required renewal actions.
- Check access policy first. The bridges listen on **all IPv4 interfaces**;
  the kit's default inbound rules don't grant TCP 8643/8644. Restore doesn't
  change those rules. Keep HTTP upstreams on loopback and use SSH unless
  you explicitly intend to expose TLS on a trusted network. The bridges
  forward bytes; the upstream services must enforce client authentication.

## Authorized cutover only

With `archive` set to the private archive's actual path:

```bash
~/dot-files/bin/arch/hermes-restore "${archive:?set archive first}"
```

1. Downloads and runs the vendor installer if Hermes is absent, then
   extracts over the home **without** conflict checks or rollback. Existing
   files can be overwritten; unrelated files can remain.
2. Links missing [user units](systemd/user/), copies `hermes-tls-bridge`
   and enables both TLS services and reload paths **before** certificate
   delivery. Sets `room_link_url` and `webapp.public_url`, then attempts
   webapp registration (failure is ignored).
3. Runs [`opnsense-dhcp-reserve set`](../bin/arch/opnsense-dhcp-reserve)
   to reserve the inferred IP/MAC/hostname. The standalone helper lists
   reservations with no arguments; `set` and `del` modify Kea.
4. Runs [`opnsense-cert-register`](../bin/arch/opnsense-cert-register):
   creates or repoints the Unbound alias, creates or reuses an SFTP action,
   may append its push identity to `~/.ssh/authorized_keys`, **replaces**
   the certificate's restart actions with this one, signs if needed and
   requests delivery. Restore passes `TLS_NAME`, `TLS_SFTP_PORT=8631`,
   `TLS_CERT_DIR` (the user's `~/.config/hermes-tls`) and
   `TLS_RESTART_UNIT=hermes-tls.service`. Standalone defaults instead use
   port 22, `~/certs/$TLS_NAME` and no restart. Finally, restore runs
   gateway setup if the unit isn't active.

## Check the result

| HTTPS listener | Required loopback upstream | Setting |
|---|---|---|
| `hermes-tls.service` :8643 | API :8642 | `room_link_url` |
| `hermes-webapp-tls.service` :8644 | Webapp :9120 | `webapp.public_url` |

`HERMES_TLS_NAME` changes the URLs and registration name (default service
alias `hermes.marg.town`), **not** the [bridge](../bin/arch/hermes-tls-bridge)
or path units. They look under `~/.config/hermes-tls` and the fixed
`hermes.marg.town/` subdirectory. The bridge picks the `fullchain.pem` +
`key.pem` pair with the newest chain. Don't rely on a custom subdirectory.

Verify the reservation, DNS answer, renewal target and served hostname,
chain and expiry on **both** ports. A pre-existing `.pem` can satisfy the
push check; `try-restart` won't start an inactive unit. Check both services
and reload paths, upstream authentication, webapp registration and gateway
status. Reauthenticate clients and check the model and any [Discord
adapter](HERMES-DISCORD.md). If a step failed, inspect the partial changes
before retrying; a rerun repeats extraction and network writes.
