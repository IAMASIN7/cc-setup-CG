#!/usr/bin/env bash
# ============================================================
#  Claude Code + Codex - Post-Install Verification (Linux)
#  Runs automatically at the end of install.sh, or manually anytime:
#    bash linux/verify.sh
# ============================================================

# shellcheck disable=SC2088  # '~' in messages is for display only
set -u

AFTER_INSTALL=0
[ "${1:-}" = "--after-install" ] && AFTER_INSTALL=1

LOCAL_BIN="$HOME/.local/bin"
CLAUDE_DIR="$HOME/.claude"
SETTINGS="$CLAUDE_DIR/settings.json"

# Tools installed into ~/.local/bin are checked even if this terminal
# was opened before the installer added that folder to PATH.
case ":$PATH:" in *":$LOCAL_BIN:"*) ;; *) export PATH="$LOCAL_BIN:$PATH" ;; esac

if [ -t 1 ]; then
    C_CYAN=$'\e[36m'; C_YELLOW=$'\e[33m'; C_GREEN=$'\e[32m'
    C_RED=$'\e[31m';  C_GRAY=$'\e[90m';   C_RESET=$'\e[0m'
else
    C_CYAN=""; C_YELLOW=""; C_GREEN=""; C_RED=""; C_GRAY=""; C_RESET=""
fi

ALL_PASSED=1
pass()  { printf "  ${C_GREEN}[PASS]  %-18s %s${C_RESET}\n" "$1" "${2:-}"; }
fail()  { printf "  ${C_RED}[FAIL]  %-18s %s${C_RESET}\n" "$1" "${2:-}"; ALL_PASSED=0; }
wwarn() { printf "  ${C_YELLOW}[WARN]  %-18s %s${C_RESET}\n" "$1" "${2:-}"; }
wskip() { printf "  ${C_GRAY}[ -- ]  %-18s %s${C_RESET}\n" "$1" "${2:-}"; }

if [ "$AFTER_INSTALL" -eq 0 ]; then
    echo ""
    echo "  ${C_CYAN}====================================================${C_RESET}"
    echo "  ${C_CYAN} Claude Code + Codex - Verifying Installation${C_RESET}"
    echo "  ${C_CYAN}====================================================${C_RESET}"
fi
echo ""

# --- Tools -----------------------------------------------------------
# name | command | required? (1 = FAIL if missing, 0 = WARN) | skip switch
check_tool() {
    local name="$1" cmd="$2" required="$3" skipvar="${4:-}"
    if [ -n "$skipvar" ] && [ "${!skipvar:-0}" = "1" ]; then
        wskip "$name" "skipped ($skipvar=1)"
        return
    fi
    if command -v "$cmd" >/dev/null 2>&1; then
        local ver
        ver="$("$cmd" --version 2>/dev/null </dev/null | head -n 1)"
        pass "$name" "${ver:-installed}"
    elif [ "$required" = "1" ]; then
        fail "$name" "not found on PATH"
    else
        wwarn "$name" "not found on PATH"
    fi
}

check_tool "Git"          git     1
check_tool "Node.js"      node    1
check_tool "npm"          npm     1
check_tool "Python"       python3 1
check_tool "GitHub CLI"   gh      1
check_tool "uv"           uv      1
check_tool "jq"           jq      1
check_tool "VS Code"      code    0 SKIP_VSCODE
check_tool "Claude CLI"   claude  1
check_tool "Codex CLI"    codex   0 SKIP_CODEX

if [ "${SKIP_DESKTOP:-0}" = "1" ]; then
    wskip "Claude Desktop" "skipped (SKIP_DESKTOP=1)"
elif dpkg -s claude-desktop >/dev/null 2>&1; then
    pass "Claude Desktop" "$(dpkg-query -W -f='${Version}' claude-desktop 2>/dev/null) (beta)"
else
    wskip "Claude Desktop" "not installed (optional - needs a desktop/GUI)"
fi

# --- Configuration ---------------------------------------------------
echo ""

# Shortcuts: they are shell functions, so ask a fresh interactive shell.
if bash -ic 'type cc ccb' 2>/dev/null </dev/null | grep -q 'claude'; then
    pass "Shortcuts" "'cc' and 'ccb' are available in new terminals"
else
    fail "Shortcuts" "'cc' / 'ccb' not set up in ~/.bashrc - re-run the installer"
fi

# ~/.local/bin on PATH for new terminals
if bash -ic 'echo "$PATH"' 2>/dev/null </dev/null | tr ':' '\n' | grep -qx "$LOCAL_BIN"; then
    pass "PATH" "~/.local/bin is on PATH in new terminals"
else
    fail "PATH" "~/.local/bin is not on PATH in new terminals"
fi

# settings.json: auto mode + xhigh
if [ -f "$SETTINGS" ] && command -v jq >/dev/null 2>&1; then
    mode="$(jq -r '.permissions.defaultMode // empty' "$SETTINGS" 2>/dev/null)"
    effort="$(jq -r '.effortLevel // empty' "$SETTINGS" 2>/dev/null)"
    plugins="$(jq -r '(.enabledPlugins // {}) | length' "$SETTINGS" 2>/dev/null)"
    if [ "$mode" = "auto" ]; then
        pass "Auto mode" "ON by default (settings.json)"
    else
        wwarn "Auto mode" "settings.json exists but defaultMode is '${mode:-unset}'"
    fi
    if [ "$effort" = "xhigh" ]; then
        pass "Reasoning" "xhigh by default"
    else
        wwarn "Reasoning" "effortLevel is '${effort:-unset}'"
    fi
    pass "Plugins" "${plugins:-0} enabled in settings.json"
elif [ -f "$SETTINGS" ]; then
    wwarn "Settings" "settings.json exists (install jq to check its contents)"
else
    fail "Settings" "~/.claude/settings.json not found"
fi

# Status line: exists, is wired up, and actually renders.
STATUS_SCRIPT="$CLAUDE_DIR/statusline.mjs"
if [ -f "$STATUS_SCRIPT" ]; then
    wired=""
    command -v jq >/dev/null 2>&1 && wired="$(jq -r '.statusLine.command // empty' "$SETTINGS" 2>/dev/null)"
    if [ -z "$wired" ]; then
        wwarn "Status line" "statusline.mjs exists but settings.json doesn't use it"
    elif command -v node >/dev/null 2>&1; then
        sample="{\"model\":{\"display_name\":\"Opus\"},\"workspace\":{\"current_dir\":\"$HOME\"},\"context_window\":{\"used_percentage\":10,\"context_window_size\":200000},\"cost\":{}}"
        rendered="$(printf '%s' "$sample" | node "$STATUS_SCRIPT" 2>/dev/null)"
        if [ -n "$rendered" ]; then
            pass "Status line" "renders:"
            echo "            $rendered"
        else
            wwarn "Status line" "script produced no output"
        fi
    else
        wwarn "Status line" "installed, but Node.js is not on PATH yet"
    fi
else
    wwarn "Status line" "not installed - Claude Code still works"
fi

# --- Summary ---------------------------------------------------------
echo ""
if [ "$ALL_PASSED" -eq 1 ]; then
    echo "  ${C_GREEN}====================================================${C_RESET}"
    echo "  ${C_GREEN} ALL CHECKS PASSED - You're ready to go!${C_RESET}"
    echo "  ${C_GREEN}====================================================${C_RESET}"
else
    echo "  ${C_YELLOW}====================================================${C_RESET}"
    echo "  ${C_YELLOW} Some checks failed - see above for details${C_RESET}"
    echo "  ${C_YELLOW} Install log: ~/.cache/cc-setup/install.log${C_RESET}"
    echo "  ${C_YELLOW}====================================================${C_RESET}"
fi

echo ""
echo "  Get started:"
if [ "$AFTER_INSTALL" -eq 1 ]; then
    echo "    ${C_GRAY}1. Open a NEW terminal (or run:  source ~/.bashrc)${C_RESET}"
    echo "    ${C_GRAY}2. Type 'cc' and press Enter to launch Claude Code${C_RESET}"
    echo "    ${C_GRAY}3. A browser opens for sign-in (first time only)${C_RESET}"
    echo "    ${C_GRAY}4. Type 'codex' and choose 'Sign in with ChatGPT'${C_RESET}"
else
    echo "    ${C_GRAY}Type 'cc' to launch Claude Code, 'codex' for ChatGPT Codex${C_RESET}"
fi
echo ""
echo "  Quick reference:"
echo "    ${C_GRAY}cc            Start Claude Code (auto mode)${C_RESET}"
echo "    ${C_GRAY}ccb           Start Claude Code (bypass mode - no prompts at all)${C_RESET}"
echo "    ${C_GRAY}codex         Start ChatGPT Codex${C_RESET}"
echo "    ${C_GRAY}cc -h         Show Claude Code help${C_RESET}"
echo "    ${C_GRAY}gcc           The C compiler (on Linux 'cc' normally means the compiler)${C_RESET}"
echo ""
if [ "$AFTER_INSTALL" -eq 1 ]; then
    echo "  Defaults configured for you:"
    echo "    ${C_GRAY}- Auto mode is ON (auto-approves with safety checks)${C_RESET}"
    echo "    ${C_GRAY}- Reasoning is set to xhigh (deepest persistent level)${C_RESET}"
    echo "    ${C_GRAY}- Status line shows model, context %, git branch, 5h/7d usage${C_RESET}"
    echo "    ${C_GRAY}  (edit the CONFIG block in ~/.claude/statusline.mjs to change it)${C_RESET}"
    echo ""
    echo "  Full 'ultracode' can't be a permanent default. To turn it on"
    echo "  for a whole session, type this inside Claude Code:"
    echo "    ${C_CYAN}/effort ultracode${C_RESET}"
    echo ""
    echo "  Working over SSH with no browser on this machine? When Claude or"
    echo "  Codex shows a sign-in link, open it on any other device."
    echo ""
fi

[ "$ALL_PASSED" -eq 1 ]
