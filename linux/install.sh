#!/usr/bin/env bash
# ============================================================
#  Claude Code + ChatGPT Codex - One-Line Installer (Ubuntu / Linux)
#  Usage:
#    curl -fsSL https://raw.githubusercontent.com/IAMASIN7/cc-setup-CG/main/linux/install.sh | bash
#
#  Works on Ubuntu 22.04+ and Ubuntu-based systems such as NVIDIA DGX OS,
#  on both x86_64 (amd64) and ARM64 (e.g. HP ZGX Fury / ZGX Nano, GB10).
#
#  Run it as your normal user (NOT with sudo). It asks for your password
#  once, then installs everything, configures Claude, and verifies itself.
#
#  Optional switches (put them in front of "bash"):
#    SKIP_VSCODE=1    don't install VS Code
#    SKIP_DESKTOP=1   don't install the Claude Desktop app (beta)
#    SKIP_CODEX=1     don't install the ChatGPT Codex CLI
#  Example:
#    curl -fsSL .../linux/install.sh | SKIP_DESKTOP=1 bash
# ============================================================

# Everything lives inside main(), which is called on the very last line.
# That way bash has read the whole script before anything runs, which keeps
# 'curl | bash' safe even if a tool we call reads from standard input.

# shellcheck disable=SC2088  # '~' in messages is for display only
set -u

REPO_RAW="${CC_SETUP_RAW:-https://raw.githubusercontent.com/IAMASIN7/cc-setup-CG/main}"
LOG_DIR="$HOME/.cache/cc-setup"
LOG_FILE="$LOG_DIR/install.log"
LOCAL_BIN="$HOME/.local/bin"
CLAUDE_DIR="$HOME/.claude"
SETTINGS="$CLAUDE_DIR/settings.json"
TOTAL_STEPS=16

# Folder this script lives in (empty when piped through 'curl | bash').
SCRIPT_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

# ==============================================================
#  Helpers (same look as the Windows installer)
# ==============================================================

if [ -t 1 ]; then
    C_CYAN=$'\e[36m'; C_YELLOW=$'\e[33m'; C_GREEN=$'\e[32m'
    C_RED=$'\e[31m';  C_GRAY=$'\e[90m';   C_RESET=$'\e[0m'
else
    C_CYAN=""; C_YELLOW=""; C_GREEN=""; C_RED=""; C_GRAY=""; C_RESET=""
fi

banner() {
    echo ""
    echo "  ${C_CYAN}====================================================${C_RESET}"
    echo "  ${C_CYAN} Claude Code + Codex - Full Setup (Linux / apt)${C_RESET}"
    echo "  ${C_CYAN}====================================================${C_RESET}"
    echo ""
}
step() { echo ""; echo "  ${C_YELLOW}[$1/$TOTAL_STEPS] $2${C_RESET}"; }
ok()   { echo "        ${C_GREEN}[OK] $*${C_RESET}"; }
skip() { echo "        ${C_GRAY}[--] $*${C_RESET}"; }
warn() { echo "        ${C_RED}[!!] $*${C_RESET}"; }
info() { echo "        $*"; }

have() { command -v "$1" >/dev/null 2>&1; }

# Run a command quietly, sending its output to the log file.
# (Standard input is passed through, so 'curl ... | quiet sh' works.)
# Returns the command's exit code.
quiet() {
    echo "" >>"$LOG_FILE"
    echo "### $(date '+%F %T')  $*" >>"$LOG_FILE"
    "$@" >>"$LOG_FILE" 2>&1
}

apt_install() {
    quiet sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q "$@" </dev/null
}

apt_update() {
    quiet sudo DEBIAN_FRONTEND=noninteractive apt-get update -q </dev/null
}

# First line of '<cmd> --version', for display.
version_of() {
    local out
    out="$("$@" 2>/dev/null </dev/null | head -n 1)"
    echo "${out:-installed}"
}

# Fetch a file that ships next to this script: copy it from the checkout
# when we have one, otherwise download it from GitHub.
fetch_repo_file() {
    local rel="$1" dest="$2"
    if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/$rel" ]; then
        cp "$SCRIPT_DIR/$rel" "$dest"
    else
        local path="${rel#../}"
        if [ "$path" = "$rel" ]; then path="linux/$rel"; fi
        curl -fsSL "$REPO_RAW/$path" -o "$dest"
    fi
}

# Add a third-party apt repository safely: the signing key is downloaded
# (and optionally checked) BEFORE anything is written, so a failed download
# never leaves a half-configured repo that breaks 'apt update' later.
#   add_apt_repo <key-url> <key-path> <list-file> <list-content> [dearmor] [fingerprint]
add_apt_repo() {
    local url="$1" key="$2" list="$3" content="$4" dearmor="${5:-}" fpr="${6:-}"
    local tmp; tmp="$(mktemp)"
    if ! curl -fsSL "$url" -o "$tmp" 2>>"$LOG_FILE" || [ ! -s "$tmp" ]; then
        rm -f "$tmp"; return 1
    fi
    if [ "$dearmor" = "dearmor" ]; then
        gpg --dearmor <"$tmp" >"$tmp.gpg" 2>>"$LOG_FILE" && mv "$tmp.gpg" "$tmp" || { rm -f "$tmp" "$tmp.gpg"; return 1; }
    fi
    if [ -n "$fpr" ] && ! gpg --show-keys --with-colons "$tmp" 2>/dev/null | grep -q "$fpr"; then
        echo "Key fingerprint mismatch for $url" >>"$LOG_FILE"
        rm -f "$tmp"; return 1
    fi
    sudo install -D -o root -g root -m 644 "$tmp" "$key" && rm -f "$tmp" || { rm -f "$tmp"; return 1; }
    printf '%s\n' "$content" | sudo tee "$list" >/dev/null && apt_update
}

# Write (or replace) a marked block in a shell startup file so re-running
# the installer never adds duplicates.
write_block() {
    local file="$1" body="$2"
    local start="# >>> cc-setup (Claude Code shortcuts) >>>"
    local end="# <<< cc-setup (Claude Code shortcuts) <<<"
    touch "$file"
    if grep -qF "$start" "$file"; then
        # Remove the old block, keep everything else.
        local tmp; tmp="$(mktemp)"
        awk -v s="$start" -v e="$end" '
            $0 == s {skip=1; next}
            $0 == e {skip=0; next}
            !skip {print}
        ' "$file" >"$tmp" && cat "$tmp" >"$file"
        rm -f "$tmp"
    fi
    printf '\n%s\n%s\n%s\n' "$start" "$body" "$end" >>"$file"
}

# Merge a JSON fragment into ~/.claude/settings.json without losing
# anything already in it. A backup is kept the first time we touch it.
merge_settings() {
    local fragment="$1" tmp
    mkdir -p "$CLAUDE_DIR"
    if [ -s "$SETTINGS" ] && ! jq empty "$SETTINGS" >/dev/null 2>&1; then
        local bad
        bad="$SETTINGS.broken-$(date +%Y%m%d-%H%M%S)"
        mv "$SETTINGS" "$bad"
        warn "Existing settings.json was not valid JSON - moved it to $bad"
    fi
    [ -s "$SETTINGS" ] || echo '{}' >"$SETTINGS"
    tmp="$(mktemp)"
    if jq --argjson add "$fragment" '. * $add' "$SETTINGS" >"$tmp"; then
        cat "$tmp" >"$SETTINGS"
        rm -f "$tmp"
        return 0
    fi
    rm -f "$tmp"
    return 1
}

# ==============================================================
#  Steps
# ==============================================================

preflight() {
    step 1 "Running pre-flight checks..."

    # 1a. Normal user, not root
    if [ "$(id -u)" -eq 0 ]; then
        warn "Please run this as your normal user, not with sudo or as root."
        info "Claude settings are per-user, so they must land in YOUR home folder."
        info "The installer will ask for your password when it needs it."
        exit 1
    fi
    ok "Running as $(id -un)"

    # 1b. Ubuntu / Debian with apt
    if ! have apt-get || ! have dpkg; then
        warn "This installer needs an Ubuntu or Debian based system (apt)."
        exit 1
    fi
    local os_name="Linux" os_ver=""
    if [ -r /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        os_name="${PRETTY_NAME:-$NAME}"
        os_ver="${VERSION_ID:-}"
    fi
    ok "OS: $os_name"
    if [ -r /etc/dgx-release ]; then
        ok "NVIDIA DGX OS detected"
    fi
    if [ "${ID:-}" = "ubuntu" ] && [ -n "$os_ver" ] && [ "${os_ver%%.*}" -lt 22 ] 2>/dev/null; then
        warn "Ubuntu $os_ver is older than 22.04 - some tools (Claude Desktop) need 22.04 or newer."
    fi

    # 1c. CPU architecture
    ARCH="$(dpkg --print-architecture)"
    case "$ARCH" in
        amd64) ok "CPU: x86_64 (amd64)" ;;
        arm64) ok "CPU: ARM64 (aarch64) - e.g. NVIDIA Grace / GB10" ;;
        *)     warn "CPU architecture '$ARCH' is not supported by this installer (needs amd64 or arm64)."
               exit 1 ;;
    esac

    # 1d. One password prompt, then keep sudo alive for the whole run
    if ! have sudo; then
        warn "sudo is not installed. Ask your administrator to install it, then try again."
        exit 1
    fi
    info "Asking for your password once (needed for system installs)..."
    if ! sudo -v; then
        warn "Could not get administrator (sudo) rights. Is your user allowed to use sudo?"
        exit 1
    fi
    ( while true; do sudo -n true 2>/dev/null; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) &
    SUDO_KEEPALIVE_PID=$!
    trap 'kill "$SUDO_KEEPALIVE_PID" 2>/dev/null' EXIT
    ok "Administrator access granted"

    # 1e. curl (a fresh Ubuntu Desktop ships wget but not curl)
    if ! have curl; then
        info "Installing curl..."
        apt_update
        apt_install curl ca-certificates || { warn "Could not install curl - see $LOG_FILE"; exit 1; }
    fi

    # 1f. Internet (any reply counts - some sites answer scripts with 403)
    if curl -sS --max-time 15 -o /dev/null https://github.com 2>/dev/null \
        || curl -sS --max-time 15 -o /dev/null https://claude.ai 2>/dev/null; then
        ok "Internet connection available"
    else
        warn "No internet connection detected! Check your network and try again."
        exit 1
    fi
    info "Detailed log: $LOG_FILE"
}

install_base() {
    step 2 "Checking base tools (curl, gpg, unzip)..."
    info "Refreshing package lists..."
    apt_update || warn "apt-get update reported a problem - see $LOG_FILE"
    if apt_install curl ca-certificates gnupg unzip; then
        ok "Base tools ready"
    else
        warn "Could not install base tools - see $LOG_FILE"
    fi
    sudo install -d -m 0755 /etc/apt/keyrings
}

install_git() {
    step 3 "Checking Git..."
    if have git; then
        skip "Git already installed ($(version_of git --version))"
    elif apt_install git; then
        ok "Git installed ($(version_of git --version))"
    else
        warn "Failed to install Git - see $LOG_FILE"
    fi
}

install_node() {
    step 4 "Checking Node.js (LTS) + npm..."
    local major=0
    if have node; then
        major="$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
    fi
    if [ "$major" -ge 20 ] 2>/dev/null; then
        skip "Node.js already installed ($(version_of node --version))"
    else
        if [ "$major" -gt 0 ] 2>/dev/null; then
            info "Node.js $(node --version) is too old - upgrading to the current LTS..."
        else
            info "Installing Node.js LTS from NodeSource..."
        fi
        local setup; setup="$(mktemp)"
        if curl -fsSL https://deb.nodesource.com/setup_lts.x -o "$setup" 2>>"$LOG_FILE" \
            && quiet sudo -E bash "$setup" && apt_install nodejs; then
            ok "Node.js installed ($(version_of node --version))"
        else
            warn "NodeSource install failed - falling back to Ubuntu's own Node.js package"
            if apt_install nodejs npm; then
                warn "Installed Ubuntu's Node.js $(node --version) - older than the LTS, but it works"
            else
                warn "Failed to install Node.js - see $LOG_FILE"
            fi
        fi
        rm -f "$setup"
    fi

    # Let 'npm install -g' work WITHOUT sudo by installing into ~/.local.
    if have npm; then
        local prefix; prefix="$(npm config get prefix 2>/dev/null)"
        if [ "$prefix" = "/usr" ] || [ "$prefix" = "/usr/local" ]; then
            npm config set prefix "$HOME/.local" >/dev/null 2>&1 \
                && ok "npm global installs go to ~/.local (no sudo needed)"
        fi
    fi
}

install_python() {
    step 5 "Checking Python..."
    # python-is-python3 makes the plain 'python' command work (Ubuntu only ships 'python3').
    if have python3 && have python && python3 -c 'import venv, ensurepip' >/dev/null 2>&1; then
        skip "Python already installed ($(version_of python3 --version))"
    elif apt_install python3 python3-pip python3-venv python-is-python3; then
        ok "Python installed ($(version_of python3 --version)) - 'python' and 'python3' both work"
    else
        warn "Failed to install Python - see $LOG_FILE"
    fi
}

install_gh() {
    step 6 "Checking GitHub CLI..."
    if have gh; then
        skip "GitHub CLI already installed ($(version_of gh --version))"
        return
    fi
    info "Adding GitHub's official package repository..."
    local key=/etc/apt/keyrings/githubcli-archive-keyring.gpg
    if ! add_apt_repo https://cli.github.com/packages/githubcli-archive-keyring.gpg "$key" \
            /etc/apt/sources.list.d/github-cli.list \
            "deb [arch=$ARCH signed-by=$key] https://cli.github.com/packages stable main"; then
        warn "Could not reach GitHub's package repository - using Ubuntu's (older) gh package instead"
    fi
    if apt_install gh; then
        ok "GitHub CLI installed ($(version_of gh --version))"
    else
        warn "Failed to install GitHub CLI - see $LOG_FILE"
    fi
}

install_uv() {
    step 7 "Checking uv (Python package manager)..."
    if have uv; then
        skip "uv already installed ($(version_of uv --version))"
        return
    fi
    curl -LsSf https://astral.sh/uv/install.sh 2>>"$LOG_FILE" | UV_NO_MODIFY_PATH=1 quiet sh
    hash -r
    if have uv; then
        ok "uv installed ($(version_of uv --version))"
    else
        warn "Failed to install uv - see $LOG_FILE"
    fi
}

install_jq() {
    step 8 "Checking jq (JSON processor)..."
    if have jq; then
        skip "jq already installed ($(version_of jq --version))"
    elif apt_install jq; then
        ok "jq installed ($(version_of jq --version))"
    else
        warn "Failed to install jq - the Claude settings step needs it. See $LOG_FILE"
    fi
}

install_vscode() {
    step 9 "Checking Visual Studio Code..."
    if [ "${SKIP_VSCODE:-0}" = "1" ]; then
        skip "Skipped (SKIP_VSCODE=1)"
        return
    fi
    if have code; then
        skip "VS Code already installed ($(version_of code --version))"
    else
        info "Adding Microsoft's VS Code package repository..."
        local key=/usr/share/keyrings/microsoft.gpg
        # Skip adding the repo if the user already has one (two copies make apt fail).
        if [ ! -e /etc/apt/sources.list.d/vscode.list ] && [ ! -e /etc/apt/sources.list.d/vscode.sources ]; then
            add_apt_repo https://packages.microsoft.com/keys/microsoft.asc "$key" \
                /etc/apt/sources.list.d/vscode.sources \
                "$(printf 'Types: deb\nURIs: https://packages.microsoft.com/repos/code\nSuites: stable\nComponents: main\nArchitectures: amd64,arm64,armhf\nSigned-By: %s' "$key")" \
                dearmor || warn "Could not reach Microsoft's package repository"
        fi
        # We already added the repo, so tell the package not to add a second copy.
        echo "code code/add-microsoft-repo boolean false" | sudo debconf-set-selections 2>/dev/null
        if apt_install code; then
            ok "VS Code installed"
        else
            warn "Failed to install VS Code - see $LOG_FILE"
            return
        fi
    fi

    # The Claude Code and ChatGPT/Codex extensions for VS Code.
    local ext
    for ext in anthropic.claude-code openai.chatgpt; do
        if code --list-extensions 2>/dev/null | grep -qix "$ext"; then
            skip "VS Code extension $ext already installed"
        elif quiet timeout 180 code --install-extension "$ext" --force </dev/null; then
            ok "VS Code extension $ext installed"
        else
            warn "Could not install VS Code extension $ext (install it later from the Extensions panel)"
        fi
    done
}

prepare_path() {
    step 10 "Preparing PATH (~/.local/bin) for Claude and friends..."
    mkdir -p "$LOCAL_BIN"
    case ":$PATH:" in
        *":$LOCAL_BIN:"*) ;;
        *) export PATH="$LOCAL_BIN:$PATH" ;;
    esac
    ok "$LOCAL_BIN will be on PATH in every new terminal (set up in step 14)"
}

install_claude() {
    step 11 "Installing Claude Code CLI (official installer)..."
    if have claude; then
        skip "Claude Code CLI already installed ($(version_of claude --version))"
        return
    fi
    info "Downloading and running the official installer from claude.ai..."
    info "This installs the native binary to $LOCAL_BIN (it keeps itself updated)"
    curl -fsSL https://claude.ai/install.sh 2>>"$LOG_FILE" | quiet bash
    hash -r
    if have claude; then
        ok "Claude Code CLI installed ($(version_of claude --version))"
        return
    fi
    # Backup route from Anthropic's docs: the npm package ships the same
    # native binary (linux-x64 and linux-arm64).
    warn "Official installer didn't finish - trying the npm package instead..."
    if have npm && quiet npm install -g @anthropic-ai/claude-code@latest && { hash -r; have claude; }; then
        ok "Claude Code CLI installed via npm ($(version_of claude --version))"
    else
        warn "Could not install Claude Code. Run this yourself later:"
        info "  curl -fsSL https://claude.ai/install.sh | bash"
    fi
}

configure_claude() {
    step 12 "Configuring Claude Code (auto mode, xhigh reasoning, plugins)..."
    if ! have jq; then
        warn "jq is missing, so Claude settings could not be written."
        return
    fi
    if [ -s "$SETTINGS" ] && [ ! -e "$SETTINGS.before-cc-setup" ]; then
        cp "$SETTINGS" "$SETTINGS.before-cc-setup"
        info "Backed up your existing settings to settings.json.before-cc-setup"
    fi

    # All of these live in ~/.claude/settings.json. We MERGE so anything
    # you already set (or Claude saved) is kept. ~/.claude.json is left
    # alone: Claude Code keeps your sign-in and project history there.
    local fragment
    fragment="$(cat <<'JSON'
{
  "effortLevel": "xhigh",
  "permissions": { "defaultMode": "auto" },
  "autoUpdatesChannel": "latest",
  "skipDangerousModePermissionPrompt": true,
  "env": { "CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS": "1" },
  "enabledPlugins": {
    "rust-analyzer-lsp@claude-plugins-official": true,
    "frontend-design@claude-plugins-official": true,
    "context7@claude-plugins-official": true,
    "code-review@claude-plugins-official": true,
    "code-simplifier@claude-plugins-official": true,
    "supabase@claude-plugins-official": true,
    "stripe@claude-plugins-official": true,
    "superpowers@claude-plugins-official": true
  }
}
JSON
)"
    if merge_settings "$fragment"; then
        ok "$SETTINGS updated (defaultMode=auto, effortLevel=xhigh, 8 plugins)"
    else
        warn "Could not update $SETTINGS"
    fi
}

configure_statusline() {
    step 13 "Configuring the Claude Code status line..."
    mkdir -p "$CLAUDE_DIR"
    local dest="$CLAUDE_DIR/statusline.mjs"
    if [ -f "$dest" ]; then
        skip "statusline.mjs already present (keeping your customizations)"
    elif fetch_repo_file "../statusline.mjs" "$dest"; then
        ok "statusline.mjs installed to $dest"
    else
        warn "Could not fetch statusline.mjs - skipping status line setup"
        return
    fi
    local cmd="node \"$dest\""
    if have jq && merge_settings "$(jq -n --arg c "$cmd" '{statusLine: {type: "command", command: $c, padding: 0}}')"; then
        ok "Status line enabled (model, context %, git branch, 5h/7d limits)"
        info "Customize it by editing the CONFIG block in $dest"
    else
        warn "Could not point settings.json at the status line"
    fi
}

configure_shortcuts() {
    step 14 "Setting up 'cc' and 'ccb' shortcuts..."
    # On Linux, 'cc' is also the name of the C compiler (/usr/bin/cc), which
    # build tools like make, pip and CUDA builds call behind the scenes.
    # So we do NOT put a 'cc' file on PATH. Instead we add shell functions
    # that only exist when YOU type in a terminal; scripts and build tools
    # still get the real compiler.
    local body
    body="$(cat <<'EOF'
# Added by cc-setup. Re-running the installer replaces this block.
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac
cc()  { command claude --permission-mode auto "$@"; }               # Claude Code, auto mode
ccb() { command claude --dangerously-skip-permissions "$@"; }       # Claude Code, bypass mode
# Need the C compiler instead? Type 'gcc' or 'command cc'.
EOF
)"
    write_block "$HOME/.bashrc" "$body" && ok "~/.bashrc updated"
    if [ -f "$HOME/.zshrc" ] || [ "$(basename "${SHELL:-}")" = "zsh" ]; then
        write_block "$HOME/.zshrc" "$body" && ok "~/.zshrc updated"
    fi
}

install_desktop() {
    step 15 "Checking Claude Desktop app (Linux beta)..."
    if [ "${SKIP_DESKTOP:-0}" = "1" ]; then
        skip "Skipped (SKIP_DESKTOP=1)"
        return
    fi
    if dpkg -s claude-desktop >/dev/null 2>&1; then
        skip "Claude Desktop already installed"
        return
    fi
    if have systemctl && [ "$(systemctl get-default 2>/dev/null)" != "graphical.target" ] \
        && [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        skip "No desktop (GUI) found on this machine - skipping the desktop app"
        return
    fi
    info "Adding Anthropic's Claude Desktop package repository..."
    local key=/usr/share/keyrings/claude-desktop-archive-keyring.asc
    if add_apt_repo https://downloads.claude.ai/claude-desktop/key.asc "$key" \
            /etc/apt/sources.list.d/claude-desktop.list \
            "deb [arch=amd64,arm64 signed-by=$key] https://downloads.claude.ai/claude-desktop/apt/stable stable main" \
            "" 31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE \
        && apt_install claude-desktop; then
        ok "Claude Desktop installed - find 'Claude' in your app launcher"
        # Cowork (inside the desktop app) runs tasks in a small VM and needs the kvm group.
        if [ -e /dev/kvm ] && getent group kvm >/dev/null && ! id -nG | tr ' ' '\n' | grep -qx kvm; then
            sudo usermod -aG kvm "$(id -un)" && info "Added you to the 'kvm' group for Cowork (takes effect after you log out and back in)"
        fi
    else
        warn "Could not install Claude Desktop - see $LOG_FILE (the CLI still works)"
    fi
}

install_codex() {
    step 16 "Checking ChatGPT Codex CLI..."
    if [ "${SKIP_CODEX:-0}" = "1" ]; then
        skip "Skipped (SKIP_CODEX=1)"
        return
    fi
    if have codex; then
        skip "Codex CLI already installed ($(version_of codex --version))"
        return
    fi
    info "Installing OpenAI's Codex CLI (sign in with your ChatGPT account)..."
    if curl -fsSL https://chatgpt.com/codex/install.sh 2>>"$LOG_FILE" | quiet sh && { hash -r; have codex || [ -x "$LOCAL_BIN/codex" ]; }; then
        ok "Codex CLI installed"
    elif have npm && quiet npm install -g @openai/codex; then
        hash -r
        ok "Codex CLI installed (via npm)"
    else
        warn "Could not install Codex CLI - see $LOG_FILE"
    fi
}

run_verify() {
    local tmp=""
    local verify="$SCRIPT_DIR/verify.sh"
    if [ -z "$SCRIPT_DIR" ] || [ ! -f "$verify" ]; then
        tmp="$(mktemp)"
        if curl -fsSL "$REPO_RAW/linux/verify.sh" -o "$tmp"; then
            verify="$tmp"
        else
            warn "Could not download verify.sh - skipping the final check"
            rm -f "$tmp"; return
        fi
    fi
    bash "$verify" --after-install
    [ -n "$tmp" ] && rm -f "$tmp"
}

main() {
    mkdir -p "$LOG_DIR"
    : >"$LOG_FILE"
    banner
    preflight
    install_base
    install_git
    install_node
    install_python
    install_gh
    install_uv
    install_jq
    install_vscode
    prepare_path
    install_claude
    configure_claude
    configure_statusline
    configure_shortcuts
    install_desktop
    install_codex

    echo ""
    echo "  ${C_CYAN}====================================================${C_RESET}"
    echo "  ${C_CYAN} Installation Complete - Verifying...${C_RESET}"
    echo "  ${C_CYAN}====================================================${C_RESET}"
    run_verify
}

main "$@"
