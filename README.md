<p align="center">
  <img src="https://nixos.org/logo/nixos-hires.png" width="120" alt="Nix Logo">
</p>

<h1 align="center">nix-me</h1>

<p align="center">
  <strong>Declarative macOS configuration made simple</strong>
</p>

<p align="center">
  <a href="https://opensource.org/licenses/MIT"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT"></a>
  <a href="https://nixos.org"><img src="https://img.shields.io/badge/Built%20with-Nix-5277C3.svg?logo=nixos&logoColor=white" alt="Built with Nix"></a>
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-Sequoia+-000000?logo=apple&logoColor=white" alt="macOS"></a>
  <a href="https://github.com/lucamaraschi/nix-me/stargazers"><img src="https://img.shields.io/github/stars/lucamaraschi/nix-me?style=social" alt="Stars"></a>
</p>

<p align="center">
  <em>Manage your entire Mac development environment as code.<br>No Nix knowledge required.</em>
</p>

---

## Overview

**nix-me** transforms macOS system configuration into a reproducible, version-controlled experience. Whether you're setting up a new machine or keeping multiple Macs in sync, nix-me makes it effortless.

### Native dashboard (preview)

The SwiftUI dashboard shows desired and installed software, pending Homebrew
updates, configuration drift, Git synchronization, and project repository
health. Its menu bar indicator checks Nix, Homebrew, and Mac App Store updates
every 30 minutes. Updates can be applied individually, as a selection, or all
at once. Nix changes remain separate from system activation until the user
chooses Apply Configuration and approves the native administrator prompt.

```bash
make app-run
```

The app is built at `build/Nix Me.app` and reads the versioned JSON interface
documented in [`docs/MANAGEMENT_API.md`](docs/MANAGEMENT_API.md).

<table>
<tr>
<td width="50%">

### What You Get

- **Interactive Setup Wizard** - Clone from existing hosts or start fresh
- **Composable Profiles** - Mix dev, work, and personal configs
- **Powerful CLI** - `nix-me` command for all operations
- **Multi-Machine Support** - MacBooks, Mac Minis, VMs
- **Reproducible Builds** - Same config = same result
- **Rollback Safety** - Undo any change instantly

</td>
<td width="50%">

### How It Works

```
┌─────────────────────────────────────┐
│  Profiles (composable)              │
│  dev + work + personal              │
└─────────────┬───────────────────────┘
              │
              ▼
┌─────────────────────────────────────┐
│  Machine Type                       │
│  macbook / macmini / vm             │
└─────────────┬───────────────────────┘
              │
              ▼
┌─────────────────────────────────────┐
│  Nix Packages │ Homebrew │ App Store│
└─────────────────────────────────────┘
```

</td>
</tr>
</table>

---

## Quick Start

### One-Line Install (No Clone Required)

Run directly from GitHub - no need to manually clone the repository:

```bash
curl -fsSL https://raw.githubusercontent.com/lucamaraschi/nix-me/main/install.sh | bash
```

The installer prepares Apple's developer tools, Homebrew, Nix, and the
configuration checkout, then opens the locally built Nix Me setup app. The app
guides you through:

1. **Detect this Mac** - Pre-fill its hostname, display name, hardware type, and user
2. **Load or create** - Reuse an existing machine definition without rewriting it, or create a new one
3. **Select profiles** - Choose development, work, personal, local AI, or any combination
4. **Review the plan** - See exactly what will be written and activated
5. **Build and verify** - Follow overall and per-package progress, pause at safe boundaries or stop before activation, inspect exact commands in the live execution terminal, approve activation once, and export a complete Markdown diagnostic if anything fails

The setup app is compiled locally through Nix, so first installation does not
depend on a notarized download. It runs from a temporary copy that is removed
after the app verifies a successful activation. Automation and recovery
environments can keep the terminal-only flow with `USE_NATIVE_INSTALLER=0`.

See [Declarative application state](docs/APP_STATE.md) for recipes, profile
values, capture, command auditing, and migration behavior.

Invited testers should follow the [external beta testing guide](docs/BETA_TESTING.md)
instead of the standard installation flow in this section.

The local recipe catalog currently reports **1.5% zero-click coverage of the
top-200 Homebrew application denominator** (3 zero-click recipes, 1 one-click
recipe, 196 uncovered). Configuration behavior is mapped for all 200 applications
in the [readable catalog](packages/app-state/catalog/homebrew-top-200-apps.md) and its
[machine-readable source](packages/app-state/catalog/homebrew-top-200-apps.json); the coverage result lives in
[packages/app-state/metrics/zero-click.json](packages/app-state/metrics/zero-click.json).

> **Time:** 30-60 minutes (mostly package downloads)

### Alternative Installation Methods

<details>
<summary><strong>Download and inspect before running</strong></summary>

```bash
# Download the installer
curl -fsSL https://raw.githubusercontent.com/lucamaraschi/nix-me/main/install.sh -o install.sh

# Review it
less install.sh

# Make executable and run
chmod +x install.sh
./install.sh
```
</details>

<details>
<summary><strong>Install from a specific branch</strong></summary>

```bash
# Use a different branch (e.g., dev, feature/xyz)
curl -fsSL https://raw.githubusercontent.com/lucamaraschi/nix-me/dev/install.sh | REPO_BRANCH=dev bash
```
</details>

<details>
<summary><strong>Non-interactive installation</strong></summary>

```bash
# Fully automated terminal setup
curl -fsSL https://raw.githubusercontent.com/lucamaraschi/nix-me/main/install.sh | \
  NON_INTERACTIVE=1 bash -s -- hostname macmini "My Mac Mini" username
```

Arguments: `hostname` `machine-type` `machine-name` `username`
</details>

### Prerequisites

| Requirement | Details |
|-------------|---------|
| macOS | 10.15 Catalina or later |
| Architecture | Intel or Apple Silicon |
| Disk Space | ~5GB free |
| Privileges | Admin access required |

---

## Profiles

Profiles are **composable** - combine them to match your needs:

<table>
<tr>
<th>Profile</th>
<th>What's Included</th>
<th>Use Case</th>
</tr>
<tr>
<td><code>dev</code></td>
<td>

- VS Code, Ghostty, Docker
- Node.js, Python, Go, Rust
- GitHub CLI, Xcode
- k3d, OrbStack, UTM

</td>
<td>Software development</td>
</tr>
<tr>
<td><code>work</code></td>
<td>

- Slack, Teams, Zoom
- Notion, Linear, Miro
- Microsoft Office, Figma
- Terraform, kubectl, AWS CLI

</td>
<td>Work collaboration</td>
</tr>
<tr>
<td><code>personal</code></td>
<td>

- Spotify, OBS
- yt-dlp, ffmpeg
- iA Writer

</td>
<td>Entertainment & personal</td>
</tr>
<tr>
<td><code>hacking</code></td>
<td>

- Wireshark, Ghidra, Metasploit
- nmap, hashcat, aircrack-ng
- AirJack (auto-installed)

</td>
<td>Security testing & CTFs</td>
</tr>
<tr>
<td><code>maker</code></td>
<td>

- Bambu Studio, Bambu Connect
- Fusion 360, Blender, FreeCAD
- OpenSCAD, MeshLab

</td>
<td>3D printing & CAD</td>
</tr>
<tr>
<td><code>local-ai</code></td>
<td>

- Pi coding agent
- DS4 and pi-ds4 project checkouts
- DeepSeek V4 Flash Q2 setup and diagnostics

</td>
<td>Private, local coding assistance on Apple Silicon</td>
</tr>
</table>

### Profile Combinations

```nix
# Work developer (most common)
extraModules = [
  ./nix/hosts/profiles/dev.nix
  ./nix/hosts/profiles/work.nix
];

# Personal dev machine
extraModules = [
  ./nix/hosts/profiles/dev.nix
  ./nix/hosts/profiles/personal.nix
];

# Security researcher / pentester
extraModules = [
  ./nix/hosts/profiles/dev.nix
  ./nix/hosts/profiles/hacking.nix
];

# Maker / 3D printing station
extraModules = [
  ./nix/hosts/profiles/dev.nix
  ./nix/hosts/profiles/maker.nix
];

# Local DeepSeek coding agent
extraModules = [
  ./nix/hosts/profiles/dev.nix
  ./nix/hosts/profiles/local-ai.nix
];

# Full setup (everything)
extraModules = [
  ./nix/hosts/profiles/dev.nix
  ./nix/hosts/profiles/work.nix
  ./nix/hosts/profiles/personal.nix
  ./nix/hosts/profiles/hacking.nix
  ./nix/hosts/profiles/maker.nix
];

# Minimal (no profiles - just base essentials)
# Simply omit extraModules
```

The `local-ai` profile intentionally does not download the large model during
activation. `make switch` installs Pi, syncs DS4 and pi-ds4, and configures Pi
to load the extension with `ds4/dsv4-flash-q2` as its default model. Run
`local-ai-doctor`, then `local-ai-model start`; start Pi after the download
finishes. `local-ai-setup` is available only when an eager DS4 build is useful.

Importing the profile runs `local-ai-preflight` before every activation.
Unsupported hardware stops the switch; memory and initial-download disk
shortfalls warn by default because DS4 can use SSD streaming. A host that
requires predictable capacity can make those shortfalls fatal:

```nix
localAi.requirements.enforcement = "fail";
```

---

## The `nix-me` CLI

After installation, manage your system with the `nix-me` command:

### Essential Commands

```bash
nix-me status          # System overview
nix-me switch          # Apply configuration changes
nix-me update          # Update all packages
nix-me diff            # Preview changes before applying
```

### Package Management

```bash
nix-me add app slack   # Add a GUI application
nix-me add tool jq     # Add a CLI tool
nix-me list            # View installed packages
nix-me browse          # Interactive package browser
```

### Configuration

```bash
nix-me setup           # Run setup wizard (with clone support)
nix-me customize       # Interactive customization menu
nix-me inspect         # TUI configuration explorer
nix-me doctor          # Diagnose issues
```

---

## Architecture

```
nix-me/
├── apps/
│   ├── cli/                  # Shell CLI and interactive helpers
│   ├── macos/NixMeApp/       # Native SwiftUI management app
│   └── post-install-tui/     # React terminal UI
├── packages/
│   ├── app-state/            # Rust engine, recipes, values, and catalog
│   └── management-api/       # Versioned JSON process boundary
├── config/
│   ├── app-state/            # Shared, profile, and machine app settings
│   └── projects/             # Projects added through the native app
├── nix/
│   ├── hosts/
│   │   ├── types/
│   │   │   ├── shared/       # Common settings (all machines)
│   │   │   ├── macbook/      # MacBook optimizations
│   │   │   ├── macbook-pro/  # MacBook Pro optimizations
│   │   │   ├── macmini/      # Mac Mini optimizations
│   │   │   └── vm/           # VM optimizations
│   │
│   │   ├── profiles/         # Composable profiles
│   │   │   ├── dev.nix       # Development tools
│   │   │   ├── work.nix      # Work/collaboration apps
│   │   │   ├── personal.nix  # Entertainment/personal
│   │   │   ├── hacking.nix   # Security/pentesting tools
│   │   │   └── maker.nix     # 3D printing & CAD
│   │
│   │   └── machines/
│   │       └── [hostname]/   # Machine-specific overrides
│   ├── modules/
│   │   ├── darwin/           # System-level (nix-darwin)
│   │   │   ├── apps/
│   │   │   │   └── installations.nix  # Base package lists
│   │   │   ├── core.nix
│   │   │   ├── system.nix
│   │   │   └── ...
│   │
│   │   └── home-manager/     # User-level (home-manager)
│   │       ├── apps/
│   │       │   ├── claude-code.nix   # Claude Code global settings
│   │       │   ├── git.nix
│   │       │   ├── ssh.nix
│   │       │   └── ...
│   │       └── shell/
│   │           └── fish.nix
│   ├── projects/             # Declarative project sets
│   └── overlays/             # Local Nix overlays
├── tools/
│   ├── development/
│   ├── installation/
│   └── release/
├── tests/
│   ├── integration/
│   └── vm/
├── flake.nix                 # Workspace and Nix entry point
├── Makefile                  # Cross-component commands
└── install.sh                # Stable bootstrap entry point
```

---

## Machine Types

<table>
<tr>
<th>MacBook</th>
<th>Mac Mini</th>
<th>VM</th>
</tr>
<tr>
<td>

Optimized for mobility:
- Battery preservation
- Trackpad gestures
- Smaller dock icons
- Power management

</td>
<td>

Optimized for desktop:
- Multi-display support
- Larger UI elements
- Always-on performance
- Tailscale networking
- Professional tools (Adobe, Figma)
- Docker & OrbStack

</td>
<td>

Optimized for testing:
- Minimal packages
- Reduced resources
- Fast boot times
- No App Store apps

</td>
</tr>
</table>

---

## Configuration

### Adding a Machine

**Option 1: Clone from Existing Host**

```bash
nix-me setup
# Choose: [2] Clone settings from an existing host
# Select the source host
# The wizard copies machine type and profiles
```

**Option 2: Interactive Wizard**
```bash
nix-me setup
# Choose: [1] Create new configuration from scratch
# Select machine type, profiles, etc.
```

**Option 3: Manual Configuration**

Add to `flake.nix`:
```nix
"my-machine" = mkDarwinSystem {
  hostname = "my-machine";
  machineType = "macbook";     # or "macbook-pro", "macmini", "vm"
  machineName = "My MacBook";
  username = "yourusername";
  extraModules = [
    ./nix/hosts/profiles/dev.nix   # Development tools
    ./nix/hosts/profiles/work.nix  # Work apps
  ];
};
```

### Customizing Packages

**Per-machine customization** in `nix/hosts/machines/[hostname]/default.nix`:

```nix
{ ... }:
{
  apps = {
    useBaseLists = true;           # Inherit base packages

    # GUI apps (Homebrew Casks)
    casksToAdd = [ "figma" "notion" ];
    casksToRemove = [ "spotify" ];

    # CLI tools (Homebrew)
    brewsToAdd = [ "wget" ];

    # CLI tools (Nix)
    systemPackagesToAdd = [ "jq" ];

    # Mac App Store apps
    masAppsToAdd = {
      "Keynote" = 409183694;
      "Bear" = 1091189122;
    };
    masAppsToRemove = [ "Xcode" ];
  };
}
```

<details>
<summary><strong>Example: Maker/Craft Station</strong></summary>

A Mac Mini configured for 3D printing and creative work:

```nix
# nix/hosts/machines/zion/default.nix
{ ... }:
{
  imports = [ ../../types/macmini/default.nix ];

  apps = {
    useBaseLists = true;
    casksToAdd = [
      "bambu-studio"        # 3D printer slicer
      "autodesk-fusion"     # Fusion 360 CAD
      "openscad"            # Programmable CAD
      "elgato-camera-hub"   # Streaming hardware
    ];
  };
}
```

Then in `flake.nix`:
```nix
"zion" = mkDarwinSystem {
  hostname = "zion";
  machineType = "macmini";
  machineName = "Zion";
  username = "youruser";
  extraModules = [
    ./nix/hosts/profiles/dev.nix
    ./nix/hosts/profiles/work.nix
    ./nix/hosts/profiles/personal.nix
  ];
};
```
</details>

### Display Configuration

Display auto-configuration is opt-in. To enable:

```nix
display.autoConfigureResolution = true;
```

This sets all displays to maximum resolution ("More Space") using `displayplacer`.

---

## Fish Shell

nix-me configures Fish shell with powerful defaults:

### Custom Functions

| Function | Description |
|----------|-------------|
| `mknode <name>` | Create Node.js project with Nix environment |
| `nixify` | Add Nix support to existing project |
| `mkcd <dir>` | Create directory and cd into it |
| `gst`, `gd`, `gcm` | Git shortcuts |

### Keyboard Shortcuts

| Shortcut | Action |
|----------|--------|
| `Ctrl+T` | Fuzzy file search |
| `Ctrl+R` | Command history |
| `Ctrl+E` | Directory navigation |

### Auto-Pair

Automatically closes brackets and quotes: `()` `[]` `{}` `""` `''`

---

## Claude Code Integration

nix-me configures [Claude Code](https://github.com/anthropics/claude-code) with global settings managed by Nix.

### What's Configured

- **Global settings** at `~/.claude/settings.json`
- **Safe default permissions** for common commands (git, nix, brew, npm)
- **Co-authored-by disabled** by default

### Customizing

Edit `nix/modules/home-manager/apps/claude-code.nix` to modify global permissions:

```nix
permissions = {
  allow = [
    "Bash(git:*)"
    "Bash(nix:*)"
    # Add more...
  ];
};
```

Project-specific settings go in `.claude/settings.json` in each repo (gitignored by default).

---

## 1Password SSH Integration

nix-me configures SSH to use 1Password as your SSH agent.

### Setup

1. Open **1Password 8** → Settings → Developer
2. Enable **"Use the SSH agent"**
3. Add SSH keys to 1Password
4. Configure keys for `github.com` access

### Verify

```bash
ssh-add -l              # List available keys
ssh -T git@github.com   # Test GitHub connection
```

---

## Troubleshooting

<details>
<summary><strong>"primary username does not exist"</strong></summary>

Set username explicitly in `flake.nix`:
```nix
username = "yourusername";  # Output of: whoami
```
</details>

<details>
<summary><strong>Nix installation issues</strong></summary>

Force reinstall:
```bash
FORCE_NIX_REINSTALL=1 ./install.sh
```
</details>

<details>
<summary><strong>1Password SSH not working</strong></summary>

Check the socket exists:
```bash
ls -la ~/Library/Group\ Containers/2BUA8C4S2C.com.1password/t/agent.sock
```

Set manually if needed:
```bash
export SSH_AUTH_SOCK="$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
```
</details>

<details>
<summary><strong>Configuration errors</strong></summary>

```bash
make check                              # Validate config
darwin-rebuild switch --show-trace      # Detailed errors
sudo darwin-rebuild switch --rollback   # Rollback changes
```
</details>

<details>
<summary><strong>"/etc files have unrecognized content" error</strong></summary>

This happens when `/etc/bashrc`, `/etc/zshrc`, etc. were modified outside nix-darwin. The `make switch` command automatically backs these up now, but if you see this error:

```bash
# Manually backup the files
sudo mv /etc/shells /etc/shells.before-nix-darwin
sudo mv /etc/bashrc /etc/bashrc.before-nix-darwin
sudo mv /etc/zshrc /etc/zshrc.before-nix-darwin
sudo mv /etc/zshenv /etc/zshenv.before-nix-darwin

# Then retry
make switch
```
</details>

### Diagnostics

```bash
nix-me doctor    # Run full diagnostics
nix-me status    # Quick system overview
```

---

## FAQ

<details>
<summary><strong>Do I need to know Nix?</strong></summary>

No! The wizard and CLI handle everything. You can customize without touching Nix code.
</details>

<details>
<summary><strong>Will this break my existing setup?</strong></summary>

No. The installer backs up configurations, preserves existing apps, supports rollbacks, and can be completely removed.
</details>

<details>
<summary><strong>How much disk space?</strong></summary>

~1-5GB for the Nix store, shared between all packages.
</details>

<details>
<summary><strong>Can I use this at work?</strong></summary>

Yes, but check company policies. Requires admin privileges; all packages come from official repositories.
</details>

<details>
<summary><strong>How do I backup my config?</strong></summary>

It's all in git:
```bash
cd ~/.config/nixpkgs
git add . && git commit -m "My customizations" && git push
```
</details>

<details>
<summary><strong>Can I have multiple profiles on one machine?</strong></summary>

Yes! Profiles are composable. Combine dev + work, dev + personal, or all three:
```nix
extraModules = [
  ./nix/hosts/profiles/dev.nix
  ./nix/hosts/profiles/work.nix
  ./nix/hosts/profiles/personal.nix
];
```
</details>

<details>
<summary><strong>Can I clone settings from another machine?</strong></summary>

Yes! Run `nix-me setup` and choose "Clone settings from an existing host". The wizard will copy the machine type and profiles from your selected source host.
</details>

---

## Advanced Usage

### Non-Interactive Installation

```bash
# Full automation
NON_INTERACTIVE=1 ./install.sh hostname macbook "My Mac" username

# Environment variables
FORCE_NIX_REINSTALL=1    # Force Nix reinstall
SKIP_BREW_ON_VM=1        # Skip Homebrew in VMs
REPO_BRANCH=dev          # Use specific branch
```

### Make Commands

```bash
make switch    # Apply configuration
make update    # Update flake inputs
make check     # Validate configuration
make build     # Build without applying
make help      # Show all commands
```

### Automatic Nix cleanup on macOS

After applying the configuration, launchd runs `nix-store --gc` daily at
03:15 local time. If the Mac is asleep, launchd runs the missed job on wake.
It removes only unreachable store paths. Installed software and rollback
generations remain protected. Unreferenced build outputs may need rebuilding.

Check the job with `sudo launchctl print system/org.nix-me.gc`. To disable
it on one Mac, set `nixMe.garbageCollection.enable = false;` in its host
configuration and apply again.

---

## Contributing

Contributions welcome!

1. Fork the repository
2. Create a feature branch
3. Test with `make check && make build`
4. Submit a pull request

---

## Acknowledgments

Built on the shoulders of giants:

- [nix-darwin](https://github.com/LnL7/nix-darwin) - macOS system management
- [Home Manager](https://github.com/nix-community/home-manager) - User environment management
- [Mitchell Hashimoto's config](https://github.com/mitchellh/nixos-config) - Inspiration

---

<p align="center">
  <strong>Need help?</strong> Run <code>nix-me doctor</code><br>
  <strong>Want to customize?</strong> Run <code>nix-me customize</code>
</p>

<p align="center">
  <sub>MIT License • Made with Nix</sub>
</p>
