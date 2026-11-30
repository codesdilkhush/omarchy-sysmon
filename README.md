# System Monitor for Omarchy

Real-time CPU and GPU thermals, battery, memory, disk, process manager, and network monitor for the Omarchy status bar and popup panel.

![System Monitor Preview](preview.png)

## Features

- **Bar pill and alerts.** Shows a CPU icon in the bar with an optional inline CPU percentage toggled by right-click, highlights when CPU or GPU usage reaches 85% or higher, and displays a multi-line hover tooltip.
- **Overview tab.** Displays CPU load, cores, threads, and temperature in °C; GPU usage, clock, and temperature for Intel (i915 RC6 and the newer `xe` driver), AMD DRM sysfs, and NVIDIA via `nvidia-smi`; RAM and swap usage; `/` and, when it's a separate filesystem, `/home` usage; and battery percentage, status, wattage and time remaining (or time to full).
- **Processes tab.** Lists up to 150 processes sorted by **current** CPU usage (measured between samples from `/proc/PID/stat`, not `ps`'s lifetime average) or memory, with a live search filter. Right-click a row to end (`SIGTERM`) or force-kill (`SIGKILL`) it; the result is reported as a notification, including "already exited", "not permitted" (other user's process) and "ignored the request to quit".
- **Network tab.** Shows download and upload rates and totals for the interface that carries your default route (so VPN tunnels and Docker bridges aren't double-counted), inbound, outbound, and listening socket counts, firewall status (`UFW`, `firewalld`, `nftables`, `iptables`), and per-application connections.
- **Notifications instead of panel text.** The widget never shows message text; it sends notifications when something needs attention, each once, re-armed only after the value recovers:
  - CPU or discrete GPU at 90 °C or more
  - CPU at 90% or more for over a minute (names the top process)
  - RAM at 92% or more (names the largest process)
  - `/` or `/home` 90% full
  - Battery at 15% and 5% while discharging, with time remaining
  - Firewall switched off (or back on)
  - The stats script failing three times in a row, and recovering
  - Mute or unmute these with `omarchy-shell codesdilkhush.sysmon toggleAlerts`.
- **Battery-friendly on hybrid laptops.** A runtime-suspended NVIDIA GPU is shown as *Asleep* and is never woken by `nvidia-smi`.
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
| Mute or unmute alert notifications | | `omarchy-shell codesdilkhush.sysmon toggleAlerts` |
| Close popup | Click outside or press `Esc` | `omarchy-shell codesdilkhush.sysmon close` |

Optional Hyprland keybinding in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + SHIFT + M", "System Monitor", "omarchy-shell codesdilkhush.sysmon toggle")
```

## Privacy and local behavior

- All telemetry is collected locally via unprivileged reads in [sysmon-stats.sh](sysmon-stats.sh) using `/proc`, `/sys`, `ss`, `ps`, `df`, `lspci`, and `systemctl is-active`. It makes no network requests and sends no external telemetry. Alerts use `notify-send`.
- Polls every 1.5 seconds while the popup is open (full sample) and every 3 seconds when closed (a lighter sample without the process list). `lspci` is read once per session and cached in `$XDG_RUNTIME_DIR`.
- If a tool is missing or fails, only its own field is blank; the script always prints valid JSON.
- Preferences for inline bar percentage (`showPercentage`), default TUI monitor (`defaultTop`) and alerts (`alerts`) are saved in your `~/.config/omarchy/shell.json` widget entry.

## License

[MIT](LICENSE)
