# Suggestions

Open improvements for the dot-files repo. Items are removed once verified
done on the machine.

## SSH / Remote Machines

- [ ] **SSH config management** — Add a base `~/.ssh/config` template to the repo with common settings: keepalive intervals, connection multiplexing (`ControlMaster`), agent forwarding defaults. The install script could link or merge it.

## Git

- [ ] **`gitconfig` lacks `includeIf` for machine-specific identity** — `.gitconfig` has your personal email hardcoded. On work machines or shared servers this is awkward. Add an `[includeIf "gitdir:~/work/"]` block pointing to a `~/.gitconfig-work` (not committed) with a different `user.email`. The install script could template it.

- [ ] **Foot-gun git aliases** — `nuke` (force-deletes a branch AND deletes the remote ref in one keystroke) and `change-commits` (history-rewriting `filter-branch`) have no confirmation. Drop them or gate behind a deliberately untypeable name.

## Security / Supply Chain

- [ ] **Pin the curl-piped installers** — Homebrew bootstrap and `mise.run` in `install`, plus the OpenAI/grok/agy installers in `arch/post-install.sh`, all run whatever the URL serves today. Give at least `mise.run` the Sunshine/Plexamp treatment (pinned version/hash via `fetch_pinned_asset`), or record the trust decision next to each.

- [ ] **Pin vim plugin commits** — `setup_vim_packages` clones Sierra/lightline/supertab/vim-gitgutter at HEAD and updates with `git pull &> /dev/null` (update failures silently vanish). Pin commits and stop discarding update output.

## macOS

- [ ] **`gui-env.sh` hardcodes `/opt/homebrew`** — breaks on Intel Macs; derive the prefix (`brew --prefix` with a fallback) instead.

- [ ] **PATH/env triplicated across fish config, gui-env.sh, and `install`** — kept in sync by hand today; add a drift self-check (e.g. gui-env.sh warns when its list disagrees with a marker in `config.fish`).

## CI / Repo Hygiene

- [ ] **Pin GitHub Actions to commit SHAs** — Workflows reference actions by tag (`actions/checkout@v5`). Tags are mutable; pin to full SHAs (Dependabot can keep them updated) so a compromised action repo can't run code in CI with your secrets.
