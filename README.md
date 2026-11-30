# System Monitor for Omarchy

Real-time CPU and GPU thermals, battery, memory, disk, process manager, and network monitor for the Omarchy status bar and popup panel.

![System Monitor Preview](preview.png)

## Features

- **Bar pill and alerts.** Shows a CPU icon in the bar with an optional inline CPU percentage toggled by right-click, highlights when CPU or GPU usage reaches 85% or higher, and displays a multi-line hover tooltip.
- **Overview tab.** Displays CPU load, cores, threads, and temperature in °C; GPU usage, clock, and temperature for Intel RC6, AMD DRM sysfs, and NVIDIA via `nvidia-smi`; RAM and swap usage; root filesystem (`/`) usage; and battery percentage, status, and wattage in W.
- **Processes tab.** Lists the top 50 user processes sortable by CPU percentage or memory in MB, with a live search filter and inline `SIGTERM` and `SIGKILL` actions.
- **Network tab.** Shows the active interface download and upload rates, session totals, inbound, outbound, and listening socket counts, firewall status (`UFW`, `firewalld`, `nftables`, `iptables`), and per-application connections.
- **TUI monitor launcher.** Detects installed terminal monitors (`btop`, `htop`, `btm`, `top`) and launches or focuses your preferred monitor on click or middle-click.

## Requirements

- Omarchy 4 or later with `omarchy-shell`
- Standard Linux utilities: `bash`, `awk`, `df`, `lspci`, `ip`, `ss`, `ps`, and `systemctl`
- Optional tools: `nvidia-smi` for NVIDIA GPU metrics, and `btop`, `htop`, `btm`, or `top` for the external TUI monitor

## Install

```bash
omarchy plugin add https://github.com/codesdilkhush/omarchy-sysmon --enable
```

To move the widget to another bar section:

```bash
omarchy bar move codesdilkhush.sysmon --section center
```

## Uninstall

```bash
omarchy plugin remove codesdilkhush.sysmon
```

## Controls and IPC

| Action | Mouse | IPC command |
| :--- | :--- | :--- |
| Open or close popup | Left click bar icon | `omarchy-shell codesdilkhush.sysmon toggle` |
| Toggle inline CPU % in bar | Right click bar icon | `omarchy-shell codesdilkhush.sysmon togglePercentage` |
| Launch preferred TUI monitor | Middle click bar icon | `omarchy-shell codesdilkhush.sysmon openSystemMonitor` |
| Switch tab: `0` Overview, `1` Processes, `2` Network | Click tab header | `omarchy-shell codesdilkhush.sysmon setTab 0` |
| Sort processes by `cpu` or `mem` | Click column button | `omarchy-shell codesdilkhush.sysmon sortProcesses cpu` |
| Close popup | Click outside or press `Esc` | `omarchy-shell codesdilkhush.sysmon close` |

Optional Hyprland keybinding in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + SHIFT + M", "System Monitor", "omarchy-shell codesdilkhush.sysmon toggle")
```

## Privacy and local behavior

- All telemetry is collected locally via unprivileged reads in [sysmon-stats.sh](sysmon-stats.sh) using `/proc`, `/sys`, `ss`, `ps`, `df`, `lspci`, and `systemctl is-active`. It makes no network requests and sends no external telemetry.
- Polls every 1 second while the popup is open and every 2 seconds when closed.
- Preferences for inline bar percentage (`showPercentage`) and default TUI monitor (`defaultTop`) are saved in your `~/.config/omarchy/shell.json` widget entry.

## License

[MIT](LICENSE)
