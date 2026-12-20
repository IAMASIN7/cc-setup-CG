# Claude Code + ChatGPT Codex - Setup (Ubuntu / Linux)

One-command installer for Claude Code, ChatGPT Codex and a full coding toolkit on Ubuntu.
It's the Linux twin of the [Windows setup](../README.md): same tools, same `cc` shortcut, same Claude defaults.

**Works on:** Ubuntu 22.04 or newer, and Ubuntu-based systems like **NVIDIA DGX OS**.
**CPU:** both regular PCs (x86_64) and **ARM64** machines such as the **HP ZGX Fury** and **ZGX Nano** (NVIDIA Grace / GB10).

## Quick Start

1. Open a **Terminal** (press `Ctrl` + `Alt` + `T`)
2. Paste this command and press Enter:

```bash
curl -fsSL https://raw.githubusercontent.com/IAMASIN7/cc-setup-CG/main/linux/install.sh | bash
```

> Fresh Ubuntu Desktop sometimes doesn't have `curl` yet. If you see `curl: command not found`, use this instead:
>
> ```bash
> wget -qO- https://raw.githubusercontent.com/IAMASIN7/cc-setup-CG/main/linux/install.sh | bash
> ```

3. Type your password **once** when asked (that's the Linux version of the Windows "Yes" prompt)
4. Wait for it to finish. It checks itself at the end and shows a PASS / FAIL list
5. Open a **new** terminal and type **`cc`** to launch Claude Code, or **`codex`** for ChatGPT Codex

Run it as your normal user. **Don't** put `sudo` in front: your Claude settings belong in your own home folder, and the script asks for the password itself when it needs it.

## What Gets Installed

| Tool | Purpose | ARM64 (ZGX)? |
|------|---------|:---:|
| Git | Version control | Yes |
| Node.js (LTS) | JavaScript runtime (from NodeSource) | Yes |
| Python 3 + pip + venv | Python runtime. `python` and `python3` both work | Yes |
| GitHub CLI (`gh`) | GitHub from the terminal (GitHub's official repo) | Yes |
| uv | Fast Python package manager | Yes |
| jq | Command-line JSON processor | Yes |
| VS Code | Code editor, plus the **Claude Code** and **ChatGPT/Codex** extensions | Yes |
| Claude Code CLI | Claude in your terminal (official installer, updates itself) | Yes |
| Claude Desktop (beta) | The Claude app: Chat, Cowork and Code | Yes |
| Codex CLI | ChatGPT's coding agent in your terminal | Yes |

Every tool above has an official ARM64 Linux build, so nothing is left out on the ZGX machines.

**Differences from Windows, and why:**

- **No PowerShell 7 or Windows Terminal.** Linux already has a good shell (bash) and terminal, so there's nothing to add.
- **No Git Bash fix.** That was a Windows-only workaround; Claude Code uses bash directly on Linux.
- **New: Claude Desktop and Codex CLI.** The Linux setup also installs the Claude desktop app (Linux beta) and OpenAI's Codex CLI, so both Claude and ChatGPT are ready to go.

## What Gets Configured

Same defaults as Windows:

- **`cc`** - launches Claude Code in auto mode, in whatever folder you're in
- **`ccb`** - launches Claude Code in bypass mode (auto-approves everything, no safety prompts)
- **Auto mode ON by default** - `permissions.defaultMode = "auto"` in `~/.claude/settings.json`
- **xhigh reasoning by default** - `effortLevel = "xhigh"` (see [Ultracode](../README.md#ultracode))
- **Custom status line** - the same stats bar as Windows (see [Status line](../README.md#status-line))
- **Team plugins** - the same 8 plugins as Windows, plus agent teams turned on
- `~/.local/bin` added to your PATH, and `npm install -g` set up to work **without** sudo

### Why `cc` works a little differently on Linux

On Linux, `cc` is also the name of the **C compiler**. Build tools (make, pip, CUDA builds) call it behind the scenes. If we replaced it, those builds would quietly break.

So the installer adds `cc` as a **shortcut you type**, not a program on the system:

- When **you** type `cc` in a terminal, you get Claude Code
- When a **build tool** or script calls `cc`, it still gets the real compiler
- Need the compiler yourself? Type `gcc`, or `command cc`

The shortcuts live in a clearly marked block at the end of `~/.bashrc` (and `~/.zshrc` if you use zsh).

### Settings are merged, not replaced

The installer **adds** its settings to `~/.claude/settings.json` and keeps anything else you've set. Before the first change it saves a copy as `settings.json.before-cc-setup`.

It never touches `~/.claude.json`, which is where Claude Code keeps your sign-in and project history.

## Signing In

- **Claude Code:** type `cc`. A browser opens to sign in with your Claude account (first time only).
- **Codex (ChatGPT):** type `codex` and choose **Sign in with ChatGPT**.
- **Claude Desktop:** open **Claude** from your app launcher and sign in.

**Working over SSH (no browser on that machine)?** Claude and Codex print a sign-in link. Open it on your laptop or phone, sign in, and paste back the code if it asks for one.

## Optional Switches

Skip parts you don't want by putting a switch in front of `bash`:

| Switch | What it skips |
|--------|---------------|
| `SKIP_VSCODE=1` | VS Code and its extensions |
| `SKIP_DESKTOP=1` | Claude Desktop app |
| `SKIP_CODEX=1` | ChatGPT Codex CLI |

Example, for a ZGX Nano you only reach over SSH:

```bash
curl -fsSL https://raw.githubusercontent.com/IAMASIN7/cc-setup-CG/main/linux/install.sh | SKIP_DESKTOP=1 SKIP_VSCODE=1 bash
```

On a machine with no desktop (GUI) at all, the Claude Desktop app is skipped automatically.

## Manual Setup (Alternative)

If you'd rather not pipe a script from the internet:

1. Download this repository as a ZIP and extract it (or `git clone` it)
2. Open a terminal in the extracted folder
3. Run: `bash linux/install.sh`

## Verifying Installation

Run anytime:

```bash
bash linux/verify.sh
```

## Troubleshooting

### "cc: command not found" or `cc` runs the compiler
Open a **new** terminal (or run `source ~/.bashrc`). The shortcut loads when a terminal starts.

### Something failed during install
Every step writes details to `~/.cache/cc-setup/install.log`. The installer keeps going when one tool fails, so you can fix that one thing and simply re-run it.

### Claude Code didn't install
Run the official installer by hand:

```bash
curl -fsSL https://claude.ai/install.sh | bash
```

### Claude Desktop: Cowork says it needs KVM
The installer adds you to the `kvm` group when your machine supports it. Log out and back in once for that to take effect.

### Corporate proxy / firewall
Ask IT to allow: `claude.ai`, `downloads.claude.ai`, `chatgpt.com`, `deb.nodesource.com`, `cli.github.com`, `astral.sh`, `packages.microsoft.com`, `marketplace.visualstudio.com`

## Re-running

Safe to run any time. Installed tools are detected and skipped, your status line edits are kept, and the shortcut block is replaced rather than duplicated. Re-running does put the three Claude defaults (auto mode, xhigh reasoning, plugins) back if you changed them.

## Uninstalling the shortcuts

Open `~/.bashrc` in any editor and delete the block between `# >>> cc-setup` and `# <<< cc-setup`.
