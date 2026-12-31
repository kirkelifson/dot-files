# Brewfile - Homebrew packages for macOS
# Install with: brew bundle --file=Brewfile
# Check what's missing: brew bundle check
# Clean up unlisted packages: brew bundle cleanup

# --- Taps ---
tap "coursier/formulas"
tap "terraform-linters/tap"

# --- Core CLI Tools ---
brew "coreutils"        # GNU core utilities (gdate, gls, etc.)
brew "rsync"            # openrsync replacement: incremental syncs, resumable transfers
brew "fd"               # Fast find alternative
brew "fzf"              # Fuzzy finder
brew "tree-sitter-cli"  # Compiles nvim treesitter parsers
brew "grep"             # GNU grep (macOS grep is BSD)
brew "htop"             # Interactive process viewer
brew "btop"             # Resource monitor (prettier htop)
brew "jq"               # JSON processor
brew "ncdu"             # Disk usage analyzer
brew "ripgrep"          # Fast grep (rg)
brew "tree"             # Directory listing as tree
brew "watch"            # Run commands periodically
brew "wget"             # HTTP fetcher
brew "entr"             # Run commands on file changes
brew "dos2unix"         # Line ending conversion
brew "p7zip"            # 7zip archive support
brew "gawk"             # GNU awk
brew "cloc"             # Count lines of code
brew "bat"              # cat with syntax highlighting
brew "eza"              # Modern ls replacement (git integration, icons)
brew "zoxide"           # Smarter cd that learns your directories
brew "tlrc"             # tldr client - simplified man pages
brew "hyperfine"        # Command-line benchmarking
brew "duf"              # Modern df replacement
brew "curlie"           # curl with httpie-style output
brew "bandwhich"        # Bandwidth monitor by process/connection

# --- Shell & Terminal ---
brew "fish"             # Fish shell
brew "tmux"             # Terminal multiplexer
brew "mosh"             # Mobile shell (persistent SSH)

# --- Git & Version Control ---
brew "git"
brew "git-lfs"
brew "gh"               # GitHub CLI
brew "lazygit"          # Terminal UI for git
brew "git-delta"        # Syntax-highlighting pager for diffs (core.pager)
brew "git-absorb"       # Auto-fixup commits onto the right parent

# --- CI / Linters ---
brew "shellcheck"       # Bash linter, used by .github/workflows/lint.yml
brew "actionlint"       # GitHub Actions workflow linter

# --- Editors ---
brew "vim"
brew "neovim"

# --- Ruby / Rails ---
brew "vips"             # Image processing (Rails ActiveStorage)
brew "imagemagick"      # Image manipulation
brew "postgresql@18"    # PostgreSQL database
brew "redis"            # Key-value store

# --- Languages & Runtimes ---
# Rust itself is NOT listed here — mise (.config/mise/config.toml) is the
# single source of truth for it on both macOS and Linux. A brew formula here
# would install a second, competing rustc/cargo.
# elixir is managed by mise
brew "crystal"
brew "ghc"              # Haskell compiler
brew "cabal-install"    # Haskell build tool / package manager
brew "haskell-language-server" # Haskell LSP
brew "ghidra"           # Reverse engineering (formula, was a cask until ~2025)
brew "sbcl"             # Common Lisp
brew "minimal-racket"   # Racket/Scheme
brew "lua"              # Lua interpreter
brew "luarocks"         # Lua package manager
brew "coursier/formulas/coursier"  # Scala/JVM launcher
brew "openjdk"          # Java runtime
brew "pipx"             # Python CLI tool installer
brew "uv"               # Fast Python package/venv manager

# --- Go Tooling ---
brew "gopls"            # Go LSP
brew "golangci-lint"    # Go meta-linter
brew "delve"            # Go debugger (dlv)

# --- C / C++ Tooling ---
brew "ninja"            # Fast build system (used by many CMake projects)
brew "gdb"              # Debugger (macOS requires codesigning to attach: https://sourceware.org/gdb/wiki/PermissionsDarwin)
brew "clang-format"     # C/C++ formatter

# --- Node / Frontend ---
brew "pnpm"             # Fast, disk-efficient Node package manager

# --- Infrastructure & DevOps ---
brew "awscli"
brew "aws-vault"        # AWS credential management
brew "terraform-docs"
brew "tfenv"            # Terraform version manager
brew "trivy"            # IaC/container security scanner (tfsec successor, `trivy config`)
brew "direnv"           # Per-directory environment variables
brew "podman"           # Container engine (Docker alternative)
brew "dive"             # Docker image layer explorer
brew "lazydocker"       # Terminal UI for Docker
brew "minikube"         # Local Kubernetes

# --- Networking & Security ---
brew "nmap"             # Network scanner
brew "mtr"              # Traceroute + ping
brew "qrencode"         # QR code generator
brew "gnupg"            # GPG encryption
brew "age"              # Modern file encryption

# --- Search & Analysis ---
brew "ast-grep"         # Structural code search
brew "snitch"           # TODO/FIXME tracker

# --- Media ---
brew "ffmpeg"           # Video/audio processing
brew "yt-dlp"           # Video downloader
brew "graphviz"         # Graph visualization (dot)

# --- AI / LLM ---
# (ollama removed 2026-12-30 — llama.cpp is the local runtime everywhere;
#  llama-pull hits ollama's HTTP registry, no client needed)
cask "antigravity-cli"   # Google Antigravity CLI
# (claude-code cask removed 2026-12-30 — installed via bun-globals on every
#  platform; one channel, no PATH-order shadowing)
brew "llama.cpp"         # local LLM runtime + router (llama-server; OpenAI API)
brew "opencode"          # AI coding agent (uses llama.cpp router via opencode.json)

# --- Other ---
brew "astroterm"        # Terminal astronomy
brew "cmatrix"          # Matrix screensaver
brew "cmake"            # Build system
brew "composer"         # PHP dependency manager
brew "glow"             # Terminal markdown renderer
brew "oha"              # HTTP load testing
brew "termscp"          # Terminal file transfer
brew "weechat"          # IRC client
brew "automake"         # Build tool
brew "qemu"             # Machine emulator
brew "urh"              # Universal Radio Hacker (DEPRECATED upstream repo archived; brew disables 2027-07; alternatives: PentHertz/urh-ng fork, pip install urh)
brew "internetarchive"  # Internet Archive CLI

# --- Casks (GUI Applications) ---
cask "calibre"          # E-book manager
# (codex cask removed 2026-12-30 — installed via bun-globals on every platform)
# ghidra is a formula now (not a cask): `brew "ghidra"` — reverse engineering
cask "gqrx"             # Software defined radio
cask "mitmproxy"        # HTTP proxy for debugging
cask "moonlight"        # GameStream client (stream from the Arch desktop)
cask "keepingyouawake"  # Prevent macOS sleep (menu bar)
cask "neohtop"          # System monitor (GUI)
cask "ngrok"            # Tunnel to localhost
cask "rectangle"        # Window management
cask "terraform-linters/tap/tflint" # Terraform linter (moved out of homebrew-core)
cask "vlc"              # Media player

# --- VS Code Extensions ---
vscode "anthropic.claude-code"
vscode "docker.docker"
vscode "golang.go"
vscode "hashicorp.terraform"
vscode "haskell.haskell"
# justusadam.language-haskell was removed from the marketplace;
# haskell.haskell above is the maintained replacement.
vscode "koichisasada.vscode-rdbg"
vscode "mikestead.dotenv"
vscode "ms-azuretools.vscode-containers"
vscode "ms-kubernetes-tools.vscode-kubernetes-tools"
vscode "ms-python.python"
vscode "ms-vscode-remote.remote-containers"
vscode "ms-vscode-remote.remote-ssh"
vscode "ms-vscode.makefile-tools"
vscode "ms-vscode.remote-explorer"
vscode "ms-vsliveshare.vsliveshare"
vscode "redhat.vscode-yaml"
vscode "rust-lang.rust-analyzer"
vscode "shopify.ruby-lsp"
vscode "eamodio.gitlens"
vscode "github.vscode-github-actions"
vscode "jakebecker.elixir-ls"
vscode "serayuzgur.crates"
vscode "tamasfe.even-better-toml"
vscode "waderyan.gitblame"
