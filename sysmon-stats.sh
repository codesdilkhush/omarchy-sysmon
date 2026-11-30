#!/bin/bash
# Stats collector for the codesdilkhush.sysmon Omarchy bar widget.
#
#   sysmon-stats.sh                 full sample (panel open): everything below
#   sysmon-stats.sh --lite          bar-only sample: skips the process list
#   sysmon-stats.sh kill PID [TERM|KILL] [NAME]
#                                   signal a process and report the result as a
#                                   desktop notification
#
# Every value is gathered into a variable first and the JSON object is printed
# once at the end, so a failing tool (missing lspci, no ss, ...) can only blank
# its own field; it can never truncate the output and freeze the panel.
# Plain POSIX awk only, so it runs under gawk and mawk alike.

export LC_ALL=C

STATE_DIR="${XDG_RUNTIME_DIR:-/tmp}/codesdilkhush.sysmon"
mkdir -p "$STATE_DIR" 2>/dev/null || STATE_DIR="/tmp"

json_str() {
  local s="${1-}"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="$(printf '%s' "$s" | tr -d '\000-\037')"
  printf '"%s"' "$s"
}

num() {
  if [[ "${1-}" =~ ^-?[0-9]+([.][0-9]+)?$ ]]; then printf '%s' "$1"; else printf '%s' "${2:-0}"; fi
}

read_int() {
  local v=""
  [[ -r "$1" ]] && v="$(cat "$1" 2>/dev/null)"
  num "$v" "${2:-0}"
}

notify() {
  command -v notify-send >/dev/null 2>&1 || return 0
  notify-send -a "System Monitor" -u "$1" "$2" "$3" 2>/dev/null || true
}

# --------------------------------------------------------------------------- #
# kill subcommand
# --------------------------------------------------------------------------- #
if [[ "${1-}" == "kill" ]]; then
  pid="${2-}"
  sig="${3:-TERM}"
  name="${4:-Process}"
  [[ "$pid" =~ ^[0-9]+$ ]] || { notify critical "Couldn't end process" "Invalid PID: $pid"; exit 64; }
  [[ "$sig" == "KILL" ]] || sig="TERM"

  if ! err="$(kill -s "$sig" "$pid" 2>&1)"; then
    case "$err" in
      *"not permitted"*) why="It belongs to another user (e.g. root). Use sudo or btop." ;;
      *"No such process"*) why="It had already exited." ;;
      *) why="${err#*: }" ;;
    esac
    notify critical "Couldn't end $name ($pid)" "$why"
    exit 1
  fi

  if [[ "$sig" == "KILL" ]]; then
    notify low "Force killed $name" "PID $pid"
    exit 0
  fi
  # SIGTERM can be ignored or take a while; report what actually happened.
  for _ in 1 2 3 4 5 6; do
    kill -0 "$pid" 2>/dev/null || { notify low "Ended $name" "PID $pid"; exit 0; }
    sleep 0.5
  done
  notify normal "$name is still running" "PID $pid ignored the request to quit. Use Force Kill."
  exit 0
fi

MODE="full"
[[ "${1-}" == "--lite" ]] && MODE="lite"

now_ms="$(date +%s%3N)"

# --------------------------------------------------------------------------- #
# CPU, memory, load
# --------------------------------------------------------------------------- #
read -r cpu_idle cpu_total < <(awk 'NR==1 { t=0; for (i=2; i<=NF; i++) t += $i; print $5 + $6, t; exit }' /proc/stat 2>/dev/null)

read -r mem_used mem_total mem_pct swap_used swap_total swap_pct < <(awk '
/^MemTotal:/ { t = $2 } /^MemAvailable:/ { a = $2 }
/^SwapTotal:/ { st = $2 } /^SwapFree:/ { sf = $2 }
END {
  u = t - a; su = st - sf
  printf "%d %d %.1f %d %d %.1f\n", u/1024, t/1024, (t > 0 ? u/t*100 : 0), su/1024, st/1024, (st > 0 ? su/st*100 : 0)
}' /proc/meminfo 2>/dev/null)

read -r l1 l5 l15 _ < /proc/loadavg 2>/dev/null
threads="$(nproc 2>/dev/null || echo 1)"
cores="$(awk -F: '
/^physical id/ { p = $2 }
/^core id/ { seen[p ":" $2] = 1 }
END { n = 0; for (k in seen) n++; print n }' /proc/cpuinfo 2>/dev/null)"
if ! [[ "$cores" =~ ^[0-9]+$ ]] || (( cores <= 0 )); then cores="$threads"; fi

# --------------------------------------------------------------------------- #
# Temperatures
# --------------------------------------------------------------------------- #
cpu_temp=0
for h in /sys/class/hwmon/hwmon*; do
  hname="$(cat "$h/name" 2>/dev/null)"
  if [[ "$hname" =~ ^(coretemp|k10temp|zenpower|cpu_thermal|acpitz)$ ]]; then
    for t in "$h"/temp*_input; do
      raw="$(read_int "$t")"
      if (( raw > 0 )); then cpu_temp=$(( (raw + 500) / 1000 )); break 2; fi
    done
  fi
done
if (( cpu_temp == 0 )); then
  for z in /sys/class/thermal/thermal_zone*; do
    ztype="$(cat "$z/type" 2>/dev/null)"
    if [[ "$ztype" =~ (x86_pkg_temp|TCPU|cpu) ]]; then
      raw="$(read_int "$z/temp")"
      if (( raw > 0 )); then cpu_temp=$(( (raw + 500) / 1000 )); break; fi
    fi
  done
fi

# --------------------------------------------------------------------------- #
# Disks: / always, /home when it is a separate filesystem
# --------------------------------------------------------------------------- #
read -r disk_used disk_total disk_pct root_dev < <(df -h --output=used,size,pcent,source / 2>/dev/null | awk 'NR==2 { gsub(/%/, "", $3); print $1, $2, $3, $4 }')
home_used="" home_total="" home_pct=0
if [[ -d /home ]]; then
  read -r h_used h_total h_pct h_dev < <(df -h --output=used,size,pcent,source /home 2>/dev/null | awk 'NR==2 { gsub(/%/, "", $3); print $1, $2, $3, $4 }')
  if [[ -n "${h_dev-}" && "$h_dev" != "${root_dev-}" ]]; then
    home_used="$h_used" home_total="$h_total" home_pct="$h_pct"
  fi
fi

# --------------------------------------------------------------------------- #
# GPU
# --------------------------------------------------------------------------- #
gpu_name="" gpu_pct=0 gpu_clock="" gpu_temp=0 gpu_rc6=0 gpu_source="none" gpu_temp_shared=false gpu_asleep=false

# lspci is slow-ish and the answer never changes: cache it for the session.
gpu_name_cache="$STATE_DIR/gpu-name"
if [[ -r "$gpu_name_cache" ]]; then
  gpu_name="$(cat "$gpu_name_cache" 2>/dev/null)"
elif command -v lspci >/dev/null 2>&1; then
  gpu_name="$(lspci -d ::0300 2>/dev/null | sed -E 's/.*: //; s/ \[....:....\]//; s/ \(rev .*\)//' | head -n1)"
  [[ -n "$gpu_name" ]] || gpu_name="$(lspci 2>/dev/null | awk -F': ' '/VGA|3D|Display/ { print $2; exit }')"
  printf '%s' "$gpu_name" > "$gpu_name_cache" 2>/dev/null
fi

# Intel idle residency: i915 (rc6) and xe (gtidle)
for f in /sys/class/drm/card*/gt/gt0/rc6_residency_ms /sys/class/drm/card*/gt_rc6_residency_ms \
         /sys/class/drm/card*/device/tile0/gt0/gtidle/idle_residency_ms; do
  if [[ -r "$f" ]]; then gpu_rc6="$(read_int "$f")"; gpu_source="rc6"; break; fi
done

for f in /sys/class/drm/card*/gt_act_freq_mhz /sys/class/drm/card*/gt/gt0/rps_act_freq_mhz \
         /sys/class/drm/card*/device/tile0/gt0/freq0/act_freq \
         /sys/class/drm/card*/gt_cur_freq_mhz /sys/class/drm/card*/gt/gt0/rps_cur_freq_mhz \
         /sys/class/drm/card*/device/tile0/gt0/freq0/cur_freq; do
  clk="$(read_int "$f")"
  if (( clk > 0 )); then gpu_clock="${clk}MHz"; break; fi
done

# AMD (and some others) report utilisation directly
for f in /sys/class/drm/card*/device/gpu_busy_percent; do
  if [[ -r "$f" ]]; then gpu_pct="$(read_int "$f")"; gpu_source="busy"; break; fi
done

for t in /sys/class/drm/card*/device/hwmon/hwmon*/temp1_input; do
  raw="$(read_int "$t")"
  if (( raw > 0 )); then gpu_temp=$(( (raw + 500) / 1000 )); break; fi
done

# NVIDIA: never wake a runtime-suspended dGPU just to read it (hybrid laptops
# would lose their battery life to the monitor itself).
if command -v nvidia-smi >/dev/null 2>&1; then
  nv_sleeping=false
  for d in /sys/bus/pci/devices/*; do
    if [[ "$(cat "$d/vendor" 2>/dev/null)" == "0x10de" && "$(cat "$d/class" 2>/dev/null)" == 0x03* ]]; then
      [[ "$(cat "$d/power/runtime_status" 2>/dev/null)" == "suspended" ]] && nv_sleeping=true
      break
    fi
  done
  if [[ "$nv_sleeping" == true ]]; then
    gpu_asleep=true
  else
    nv_out="$(timeout 2 nvidia-smi --query-gpu=name,utilization.gpu,clocks.current.graphics,temperature.gpu --format=csv,noheader,nounits 2>/dev/null | head -n1)"
    if [[ -n "$nv_out" ]]; then
      IFS=',' read -r g_name g_util g_clk g_temp <<< "$nv_out"
      gpu_name="$(echo "$g_name" | xargs)"
      gpu_pct="$(num "$(echo "$g_util" | xargs)")"
      g_clk="$(echo "$g_clk" | xargs)"
      [[ "$g_clk" =~ ^[0-9]+$ ]] && gpu_clock="${g_clk}MHz"
      g_temp="$(echo "$g_temp" | xargs)"
      [[ "$g_temp" =~ ^[0-9]+$ ]] && gpu_temp="$g_temp"
      gpu_source="busy"
    fi
  fi
fi
[[ -n "$gpu_name" ]] || gpu_name="GPU"

# Integrated GPU on the CPU package: the package sensor is the best we have.
if (( gpu_temp == 0 && cpu_temp > 0 )) && [[ "$gpu_name" =~ (Intel|Iris|UHD|Arc|Radeon|Vega|APU) ]]; then
  gpu_temp="$cpu_temp"
  gpu_temp_shared=true
fi

# --------------------------------------------------------------------------- #
# Network: counters of the interface that carries the default route only
# (summing every interface double-counts VPN tunnels, docker bridges, veths)
# --------------------------------------------------------------------------- #
net_iface="$(ip route get 1.1.1.1 2>/dev/null | awk '{ for (i=1; i<NF; i++) if ($i == "dev") { print $(i+1); exit } }')"
if [[ -z "$net_iface" || ! -d "/sys/class/net/$net_iface" ]]; then
  net_iface=""
  for n in /sys/class/net/*; do
    b="${n##*/}"
    [[ "$b" =~ ^(lo|docker|veth|br-|virbr|vnet) ]] && continue
    [[ "$(cat "$n/operstate" 2>/dev/null)" == "up" ]] && { net_iface="$b"; break; }
  done
fi
net_rx=0 net_tx=0
if [[ -n "$net_iface" ]]; then
  net_rx="$(read_int "/sys/class/net/$net_iface/statistics/rx_bytes")"
  net_tx="$(read_int "/sys/class/net/$net_iface/statistics/tx_bytes")"
fi

# --------------------------------------------------------------------------- #
# Battery
# --------------------------------------------------------------------------- #
has_battery=false battery_pct=0 battery_status="" battery_power_w="0.0" battery_minutes=-1
for b in /sys/class/power_supply/BAT*; do
  [[ -d "$b" && "$(cat "$b/present" 2>/dev/null || echo 1)" == "1" ]] || continue
  has_battery=true
  battery_pct="$(read_int "$b/capacity")"
  battery_status="$(cat "$b/status" 2>/dev/null || echo Unknown)"
  read -r battery_power_w battery_minutes < <(awk \
    -v pn="$(read_int "$b/power_now")" -v en="$(read_int "$b/energy_now")" -v ef="$(read_int "$b/energy_full")" \
    -v cn="$(read_int "$b/current_now")" -v vn="$(read_int "$b/voltage_now")" \
    -v chn="$(read_int "$b/charge_now")" -v chf="$(read_int "$b/charge_full")" -v st="$battery_status" '
  BEGIN {
    if (pn < 0) pn = -pn; if (cn < 0) cn = -cn
    w = pn > 0 ? pn / 1e6 : cn * vn / 1e12
    mins = -1
    if (pn > 0 && ef > 0) {
      if (st == "Discharging") mins = en / pn * 60
      else if (st == "Charging") mins = (ef - en) / pn * 60
    } else if (cn > 0 && chf > 0) {
      if (st == "Discharging") mins = chn / cn * 60
      else if (st == "Charging") mins = (chf - chn) / cn * 60
    }
    printf "%.1f %d\n", w, (mins > 0 && mins < 6000) ? mins : -1
  }')
  break
done

# --------------------------------------------------------------------------- #
# Firewall (one systemctl call instead of four)
# --------------------------------------------------------------------------- #
fw_name="None" fw_active=false
mapfile -t fw_states < <(systemctl is-active ufw firewalld nftables iptables 2>/dev/null)
fw_units=(UFW firewalld nftables iptables)
for i in 0 1 2 3; do
  if [[ "${fw_states[$i]-}" == "active" ]]; then fw_name="${fw_units[$i]}"; fw_active=true; break; fi
done
if [[ "$fw_active" == false && -r /etc/ufw/ufw.conf ]] && grep -q '^ENABLED=yes' /etc/ufw/ufw.conf 2>/dev/null; then
  fw_name="UFW"; fw_active=true
fi

# --------------------------------------------------------------------------- #
# Friendly application names (shared by sockets and processes)
# --------------------------------------------------------------------------- #
# shellcheck disable=SC2016
AWK_LIB='
function esc(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); gsub(/[\001-\037]/, " ", s); return s }
function friendly_name(p) {
  if (p == "agy") return "Antigravity"
  if (p == "chromium" || p == "chrome" || p == "google-chrome") return "Google Chrome"
  if (p == "firefox") return "Firefox"
  if (p == "spotify") return "Spotify"
  if (p == "discord" || p == "Discord") return "Discord"
  if (p == "slack") return "Slack"
  if (p == "telegram-desktop") return "Telegram"
  if (p == "code" || p == "codium") return "VS Code"
  if (p == "zed") return "Zed"
  if (p == "steam") return "Steam"
  if (p == "foot" || p == "alacritty" || p == "kitty" || p == "ghostty") return "Terminal"
  if (p == "superwhisper" || p == "superwhisper-in" || p == "asr-worker") return "Superwhisper"
  if (p == "quickshell" || p == "qs") return "Omarchy Shell"
  if (p == "omadoc") return "Omarchy Docs"
  if (p == "pipewire" || p == "pipewire-pulse") return "PipeWire"
  if (p == "wireplumber") return "WirePlumber"
  if (p == "systemd-resolve" || p == "systemd-resolved" || p == "NetworkManager") return "NetworkManager"
  if (p == "system" || p == "systemd-oomd") return "System Services"
  return toupper(substr(p, 1, 1)) substr(p, 2)
}'

# --------------------------------------------------------------------------- #
# Sockets: one ss call; no eval of process names
# --------------------------------------------------------------------------- #
conn_in=0 conn_out=0 listen_count=0 net_procs="[]"
if command -v ss >/dev/null 2>&1; then
  sock_out="$(ss -H -tuanp 2>/dev/null | awk "$AWK_LIB"'
  function lport(addr,   n, a) { n = split(addr, a, ":"); return a[n] }
  {
    # Netid State Recv-Q Send-Q Local Peer [Process]
    if ($2 == "LISTEN" || ($1 == "udp" && $2 == "UNCONN")) { if (!(lport($5) in lp)) { lp[lport($5)] = 1; nl++ } ; next }
    if ($2 != "ESTAB") next
    ne++; port[ne] = lport($5); pname[ne] = ""
    if (match($0, /users:\(\("[^"]+"/)) pname[ne] = substr($0, RSTART + 9, RLENGTH - 10)
  }
  END {
    cin = 0; cout = 0; procs = ""
    for (i = 1; i <= ne; i++) {
      isin = (port[i] in lp)
      if (isin) cin++; else cout++
      if (pname[i] == "") continue
      fn = friendly_name(pname[i]); comm[fn] = pname[i]; tot[fn]++
      if (isin) inn[fn]++; else outn[fn]++
    }
    for (fn in tot) {
      item = sprintf("{\"name\": \"%s\", \"comm\": \"%s\", \"conns\": %d, \"out\": %d, \"in\": %d}", esc(fn), esc(comm[fn]), tot[fn], outn[fn] + 0, inn[fn] + 0)
      procs = (procs == "" ? item : procs ", " item)
    }
    printf "%d %d %d\n[%s]\n", cin, cout, nl + 0, procs
  }')"
  if [[ -n "$sock_out" ]]; then
    read -r conn_in conn_out listen_count <<< "$(head -n1 <<< "$sock_out")"
    net_procs="$(sed -n 2p <<< "$sock_out")"
  fi
fi

# --------------------------------------------------------------------------- #
# Processes (full mode only): CPU% is measured between samples from
# /proc/PID/stat, not ps's lifetime average, so "top" means *right now*.
# --------------------------------------------------------------------------- #
top_procs="[]" all_procs="[]" tops_json="[]"
if [[ "$MODE" == "full" ]]; then
  hz="$(getconf CLK_TCK 2>/dev/null || echo 100)"
  state="$STATE_DIR/proc-ticks"
  proc_lines="$(ps -eo pid=,ppid=,user=,rss=,pcpu=,comm= 2>/dev/null | awk -v hz="$hz" -v threads="$threads" -v now="$now_ms" -v state="$state" "$AWK_LIB"'
  BEGIN {
    prev_ts = 0
    while ((getline line < state) > 0) {
      split(line, f, " ")
      if (f[1] == "ts") prev_ts = f[2] + 0; else prev[f[1]] = f[2] + 0
    }
    close(state)
    dt = (prev_ts > 0 && now > prev_ts) ? (now - prev_ts) / 1000.0 : 0
    if (dt > 30) dt = 0          # stale state: fall back to ps averages once
    tmp = state ".tmp"
    print "ts", now > tmp
  }
  {
    pid = $1; ppid = $2; user = $3; rss = $4; pcpu = $5
    comm = $6; for (i = 7; i <= NF; i++) comm = comm " " $i
    if (pid == 2 || ppid == 2) next              # kernel threads

    ticks = -1; sf = "/proc/" pid "/stat"
    if ((getline s < sf) > 0 && match(s, /\)[^)]*$/)) {
      n = split(substr(s, RSTART + 2), g, " ")
      if (n >= 13) ticks = g[12] + g[13]
    }
    close(sf)

    if (ticks >= 0) print pid, ticks > tmp
    if (dt > 0 && ticks >= 0 && (pid in prev) && ticks >= prev[pid])
      cpu = (ticks - prev[pid]) / hz / dt * 100
    else
      cpu = pcpu
    cpu = threads > 0 ? cpu / threads : cpu
    if (cpu > 100) cpu = 100

    printf "%.4f\t{\"pid\": %d, \"user\": \"%s\", \"comm\": \"%s\", \"name\": \"%s\", \"cpu\": %.1f, \"mem\": %.1f}\n", cpu, pid, esc(user), esc(comm), esc(friendly_name(comm)), cpu, rss / 1024.0
  }
  END { close(tmp); system("mv -f \"" tmp "\" \"" state "\"") }' | sort -t "$(printf '\t')" -k1,1 -g -r | head -n 150 | cut -f2-)"
  if [[ -n "$proc_lines" ]]; then
    all_procs="[$(paste -sd, <<< "$proc_lines")]"
    top_procs="[$(head -n3 <<< "$proc_lines" | paste -sd,)]"
  fi

  tops=()
  for cmd in btop htop btm top; do
    command -v "$cmd" >/dev/null 2>&1 && tops+=("\"$cmd\"")
  done
  tops_json="[$(IFS=,; echo "${tops[*]-}")]"
fi

# --------------------------------------------------------------------------- #
# Output: one JSON object, written in one go
# --------------------------------------------------------------------------- #
cat <<EOF
{"mode": $(json_str "$MODE"), "user": $(json_str "$(id -un 2>/dev/null)"), "timestamp_ms": $(num "$now_ms"),
 "cpu_idle": $(num "${cpu_idle-}"), "cpu_total": $(num "${cpu_total-}"),
 "mem_used_mb": $(num "${mem_used-}"), "mem_total_mb": $(num "${mem_total-}"), "mem_pct": $(num "${mem_pct-}"),
 "swap_used_mb": $(num "${swap_used-}"), "swap_total_mb": $(num "${swap_total-}"), "swap_pct": $(num "${swap_pct-}"),
 "load_1": $(num "${l1-}"), "load_5": $(num "${l5-}"), "load_15": $(num "${l15-}"), "cores": $(num "$cores" 1), "threads": $(num "$threads" 1),
 "cpu_temp": $(num "$cpu_temp"),
 "disk_used": $(json_str "${disk_used:-0G}"), "disk_total": $(json_str "${disk_total:-0G}"), "disk_pct": $(num "${disk_pct-}"),
 "home_used": $(json_str "$home_used"), "home_total": $(json_str "$home_total"), "home_pct": $(num "$home_pct"),
 "gpu_name": $(json_str "$gpu_name"), "gpu_pct": $(num "$gpu_pct"), "gpu_clock": $(json_str "$gpu_clock"), "gpu_temp": $(num "$gpu_temp"),
 "gpu_temp_shared": $gpu_temp_shared, "gpu_asleep": $gpu_asleep, "gpu_source": $(json_str "$gpu_source"),
 "gpu_rc6_ms": $(num "$gpu_rc6"), "gpu_timestamp_ms": $(num "$now_ms"),
 "net_iface": $(json_str "$net_iface"), "net_rx_bytes": $(num "$net_rx"), "net_tx_bytes": $(num "$net_tx"),
 "has_battery": $has_battery, "battery_pct": $(num "$battery_pct"), "battery_status": $(json_str "$battery_status"),
 "battery_power_w": $(num "${battery_power_w-}" 0.0), "battery_minutes": $(num "${battery_minutes-}" -1),
 "fw_name": $(json_str "$fw_name"), "fw_active": $fw_active,
 "conn_inbound": $(num "$conn_in"), "conn_outbound": $(num "$conn_out"), "conn_total": $(( $(num "$conn_in") + $(num "$conn_out") )),
 "listen_count": $(num "$listen_count"), "net_procs": ${net_procs:-[]},
 "available_tops": $tops_json, "top_procs": $top_procs, "all_procs": $all_procs}
EOF
