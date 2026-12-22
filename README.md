# SshuttleBar

**English** · [Български](README.bg.md)

A tiny macOS menu bar app (think of a VPN icon) that starts and stops
[sshuttle](https://github.com/sshuttle/sshuttle) tunnels to your saved servers.

sshuttle is a "poor man's VPN" over SSH: no server-side setup, no root on the
remote host, just an SSH account. SshuttleBar puts it one click away.

<p align="center"><img src="AppIcon.png" width="128" alt="SshuttleBar icon"></p>

## Features

- Lives in the menu bar only (no Dock icon).
- Save any number of servers, connect with one click, switch between them.
- Per-server settings: subnets to route, DNS forwarding, excluded subnets,
  SSH key, and extra sshuttle arguments.
- Native macOS dialogs for the sudo password and for SSH passwords or
  host-key confirmations (no Terminal needed).
- Live log window with copy-to-clipboard.
- Optional launch at login.
- Clean shutdown: disconnecting sends Ctrl-C to sshuttle so it restores the
  firewall and DNS settings.

> **Note:** the user interface is currently in Bulgarian.

## Requirements

- macOS 13 (Ventura) or later
- Xcode Command Line Tools: `xcode-select --install`
- sshuttle: `brew install sshuttle`

## Build and install

```bash
git clone https://github.com/KDev-Technologies/SSHutleBar.git
cd SSHutleBar
./build.sh install
```

`./build.sh` alone builds a universal (Apple Silicon + Intel) app into
`build/SshuttleBar.app`. With `install` it also copies the app to
`/Applications` and launches it. An icon appears at the top right of the
screen.

No Xcode project is needed: the build uses `swiftc` from the Command Line
Tools directly.

## Download a build

GitHub Actions builds the app on every push. Open the
[Build workflow](https://github.com/KDev-Technologies/SSHutleBar/actions/workflows/build.yml),
pick the latest successful run and download `SshuttleBar.zip` from
**Artifacts** (you need to be signed in to GitHub). Move the app to
`/Applications`, then remove the quarantine flag, because the app is only
ad-hoc signed:

```bash
xattr -dr com.apple.quarantine /Applications/SshuttleBar.app
```

To start a build by hand, use **Run workflow** on the same page.

## Menu bar icon

| Icon | State |
|---|---|
| 🌐 network | Disconnected |
| ⟳ arrows | Connecting |
| 🛡 shield with lock | Connected |
| ⚠︎ triangle | Error (details in the log window) |

## Usage

- **Manage servers…** (⌘,) opens the server list where you add, edit,
  duplicate and delete servers. Changes are saved automatically to
  `~/Library/Application Support/SshuttleBar/servers.json`.
- Click a server in the menu to connect. If you are already connected to
  another server, SshuttleBar switches over.
- **Disconnect** (⌘D) stops the tunnel and restores network settings.
- **Log…** (⌘L) shows sshuttle's output.
- **Launch at login** starts SshuttleBar automatically after you log in.

### Server fields

| Field | Meaning |
|---|---|
| Host | Hostname or IP. A `Host` alias from `~/.ssh/config` also works. |
| User | SSH user. Leave empty to use `~/.ssh/config`. |
| SSH port | Default 22. |
| Subnets | What goes through the tunnel. `0/0` means all traffic, or e.g. `10.0.0.0/8 192.168.5.0/24`. |
| DNS | Also send DNS queries through the server (`--dns`). |
| Exclude | Subnets that must NOT go through the tunnel, e.g. your local network (`-x`). |
| SSH key | Path to a private key. Leave empty to use ssh-agent and `~/.ssh/config`. |
| Extra arguments | Passed to sshuttle as-is, e.g. `--no-latency-control`. |

The editor shows the exact `sshuttle` command that will run.

## Passwords

sshuttle needs `sudo` to set up firewall rules, so macOS asks for your Mac
password when you connect. If SSH needs a password or asks you to confirm a
new host key, a dialog appears for that too. Passwords are never stored.

Optionally, to skip the sudo password every time:

```bash
sshuttle --sudoers-no-modify | sudo tee /etc/sudoers.d/sshuttle
sudo chmod 440 /etc/sudoers.d/sshuttle
```

Review the output before you save it. The rule applies to that specific
sshuttle path.

## Files

| Path | Contents |
|---|---|
| `~/Library/Application Support/SshuttleBar/servers.json` | Saved servers |
| `~/Library/Application Support/SshuttleBar/askpass.sh` | Helper that shows password dialogs |
| `~/Library/Application Support/SshuttleBar/sshuttle.pid` | PID of the running tunnel, used to stop a leftover tunnel after a crash |

## Troubleshooting

- **"sshuttle not found"**: install it with `brew install sshuttle`, or set the
  path manually in the general settings (gear icon in the server window).
- **Stuck on "Connecting"**: open the log. A password dialog may be hidden
  behind another window.
- **"App is damaged" or "unidentified developer"** for a downloaded build: the
  app is only ad-hoc signed. Build it from source, or run
  `xattr -dr com.apple.quarantine /Applications/SshuttleBar.app`.

## Project layout

```
Sources/
  App.swift      App entry point, menu bar scene, windows, login item
  Models.swift   Server model and JSON storage
  Tunnel.swift   Runs sshuttle, parses its output, password helper
  Views.swift    Menu, server editor, settings and log windows
build.sh         Build script (universal binary, icon, ad-hoc signing)
Info.plist       App bundle metadata
AppIcon.png      1024×1024 source icon
```

## License

[MIT](LICENSE)
