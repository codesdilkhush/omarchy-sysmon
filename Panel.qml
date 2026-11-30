import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "codesdilkhush.sysmon"
  ipcTarget: ""
  manageIpc: false

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property bool vertical: root.bar ? root.bar.vertical : false
  readonly property color foreground: root.barForeground
  readonly property color urgentColor: root.bar ? root.bar.urgent : Commons.Color.urgent
  readonly property color accentColor: Commons.Color.accent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
  property bool showPercentage: setting("showPercentage", false) === true
  property string defaultTop: setting("defaultTop", "btop")
  // Threshold notifications (hot CPU/GPU, low battery, full disk/RAM, firewall off, ...)
  property bool alertsEnabled: setting("alerts", true) !== false

  property var availableTops: ["btop"]
  readonly property var advancedTops: availableTops.filter(function(t) { return t !== "top" || availableTops.length === 1 })

  property int currentTab: 0 // 0: Overview, 1: Processes, 2: Network
  property string procSortBy: "cpu" // "cpu" or "mem"
  property bool procSortDesc: true
  property string procSearch: ""

  property string netInterface: ""
  property real prevNetRx: 0
  property real prevNetTx: 0
  property real prevNetTime: 0
  property string netDownStr: "0 B/s"
  property string netUpStr: "0 B/s"
  property string netRxTotalStr: "0 B"
  property string netTxTotalStr: "0 B"

  function formatSpeed(bytesPerSec) {
    if (!bytesPerSec || bytesPerSec <= 0) return "0 B/s"
    if (bytesPerSec >= 1073741824) return (bytesPerSec / 1073741824).toFixed(1) + " GB/s"
    if (bytesPerSec >= 1048576) return (bytesPerSec / 1048576).toFixed(1) + " MB/s"
    if (bytesPerSec >= 1024) return (bytesPerSec / 1024).toFixed(0) + " KB/s"
    return Math.round(bytesPerSec) + " B/s"
  }

  function formatBytes(bytes) {
    if (!bytes || bytes <= 0) return "0 B"
    if (bytes >= 1073741824) return (bytes / 1073741824).toFixed(1) + " GB"
    if (bytes >= 1048576) return (bytes / 1048576).toFixed(1) + " MB"
    if (bytes >= 1024) return (bytes / 1024).toFixed(0) + " KB"
    return Math.round(bytes) + " B"
  }

  function formatProcMem(mb) {
    if (!mb || mb <= 0) return "0 MB"
    if (mb < 10) return mb.toFixed(1) + " MB"
    return Math.round(mb) + " MB"
  }

  function toggleAlerts() {
    alertsEnabled = !alertsEnabled
    root.settings = Object.assign({}, root.settings, { alerts: alertsEnabled })
    if (root.bar && root.bar.shell) root.bar.shell.updateEntryInline(root.moduleName, root.settings)
    root.notify("low", "System Monitor alerts " + (alertsEnabled ? "on" : "off"),
      alertsEnabled ? "You'll be notified about heat, low battery, full disks and more." : "Threshold notifications are muted.")
  }

  function notify(urgency, title, body) {
    Quickshell.execDetached(["notify-send", "-a", "System Monitor", "-u", urgency, title, body])
  }

  function togglePercentage() {
    showPercentage = !showPercentage
    root.settings = Object.assign({}, root.settings, { showPercentage: showPercentage })
    if (root.bar && root.bar.shell) root.bar.shell.updateEntryInline(root.moduleName, root.settings)
  }

  function isAvailable(cmd) {
    return availableTops && availableTops.indexOf(cmd) !== -1
  }

  function getSystemMonitorCmd() {
    if (defaultTop && isAvailable(defaultTop)) {
      return defaultTop
    }
    var preference = ["btop", "htop", "btm", "top"]
    for (var i = 0; i < preference.length; i++) {
      if (isAvailable(preference[i])) return preference[i]
    }
    return availableTops.length > 0 ? availableTops[0] : "btop"
  }
  function getSystemManagerCmd() { return getSystemMonitorCmd() }

  function getSystemMonitorName() {
    var cmd = getSystemMonitorCmd()
    if (cmd === "btm") return "bottom"
    return cmd
  }
  function getSystemManagerName() { return getSystemMonitorName() }

  function getTopLabel(cmd) {
    if (cmd === "btm") return "bottom"
    return cmd
  }

  function getTopIcon(cmd) {
    if (cmd === "htop") return "\uf0ae"
    if (cmd === "btm" || cmd === "bottom") return "\uf1fe"
    if (cmd === "top") return "\uf120"
    return "\uf080" // btop
  }

  function setDefaultTop(cmd) {
    if (!cmd) return
    defaultTop = cmd
    root.settings = Object.assign({}, root.settings, { defaultTop: cmd })
    if (root.bar && root.bar.shell) root.bar.shell.updateEntryInline(root.moduleName, root.settings)
  }

  function launchSystemMonitor(cmd) {
    root.close()
    var target = cmd || getSystemMonitorCmd()
    if (root.bar && typeof root.bar.run === "function") {
      root.bar.run("omarchy launch or focus tui " + target)
    } else {
      Quickshell.execDetached(["omarchy", "launch", "or", "focus", "tui", target])
    }
  }
  function launchSystemManager(cmd) { return launchSystemMonitor(cmd) }

  function openBtop() {
    launchSystemMonitor()
  }

  // The script signals the process and reports the outcome (ended, already
  // gone, not permitted, ignored SIGTERM) as a desktop notification.
  function killProcess(pid, force, name) {
    if (!pid) return
    Quickshell.execDetached([root.statsScript, "kill", String(pid), force ? "KILL" : "TERM", String(name || "Process")])
    killRefreshTimer.restart()
  }

  function getAppIcon(name) {
    var n = (name || "").toLowerCase()
    if (n.indexOf("chrome") !== -1 || n.indexOf("chromium") !== -1) return "\uf268"
    if (n.indexOf("firefox") !== -1) return "\uf269"
    if (n.indexOf("antigravity") !== -1 || n.indexOf("agy") !== -1) return "\uf121"
    if (n.indexOf("terminal") !== -1 || n.indexOf("foot") !== -1 || n.indexOf("kitty") !== -1 || n.indexOf("alacritty") !== -1) return "\uf120"
    if (n.indexOf("spotify") !== -1) return "\uf1bc"
    if (n.indexOf("discord") !== -1) return "\uf392"
    if (n.indexOf("slack") !== -1) return "\uf198"
    if (n.indexOf("steam") !== -1) return "\uf1b6"
    if (n.indexOf("telegram") !== -1) return "\uf2c6"
    if (n.indexOf("code") !== -1 || n.indexOf("zed") !== -1) return "\uf121"
    if (n.indexOf("superwhisper") !== -1) return "\uf130"
    return "\uf0ac"
  }

  Timer {
    id: killRefreshTimer
    interval: 500
    repeat: false
    onTriggered: root.refresh()
  }

  ShellIpc {
    target: root.moduleName
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function togglePercentage(): void { root.togglePercentage() }
    function setTab(tab: int): void { root.currentTab = Math.max(0, Math.min(2, tab)) }
    function toggleAlerts(): void { root.toggleAlerts() }
    function sortProcesses(by: string): void {
      if (by === root.procSortBy) {
        root.procSortDesc = !root.procSortDesc
      } else {
        root.procSortBy = by
        root.procSortDesc = true
      }
    }
    function openSystemMonitor(): void { root.launchSystemMonitor() }
    function openSystemManager(): void { root.launchSystemMonitor() }
    function launch(monitor: string): void { root.launchSystemMonitor(monitor) }
    function setDefault(monitor: string): void { root.setDefaultTop(monitor) }
    function kill(pid: int): void { root.killProcess(pid, false, "PID " + pid) }
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  property int cpuPercent: 0
  property int cpuTemp: 0
  property real prevCpuIdle: 0
  property real prevCpuTotal: 0

  property int gpuPercent: 0
  property int gpuTemp: 0
  property string gpuName: "GPU"
  property string gpuClock: ""
  property bool gpuAsleep: false
  property bool gpuTempShared: false
  property real prevGpuRc6: 0
  property real prevGpuTime: 0

  property bool hasBattery: false
  property int batteryPercent: 0
  property string batteryStatus: ""
  property string batteryPowerW: "0.0"
  property int batteryMinutes: -1

  property int memUsedMb: 0
  property int memTotalMb: 0
  property int memPercent: 0

  property int swapUsedMb: 0
  property int swapTotalMb: 0
  property int swapPercent: 0

  property string diskUsed: "0G"
  property string diskTotal: "0G"
  property int diskPercent: 0

  property string homeUsed: ""
  property string homeTotal: ""
  property int homePercent: 0

  property string currentUser: ""

  property string loadStr: "0.00"
  property int cores: 1
  property int threads: 1
  property var topProcs: []
  property var allProcs: []
  property var netProcs: []
  property var netConns: []
  property bool hasData: false

  readonly property var filteredProcs: {
    var list = allProcs.slice()
    if (procSearch.trim().length > 0) {
      var q = procSearch.trim().toLowerCase()
      list = list.filter(function(p) {
        return (p.name && p.name.toLowerCase().indexOf(q) !== -1) ||
               (p.comm && p.comm.toLowerCase().indexOf(q) !== -1) ||
               (String(p.pid).indexOf(q) !== -1) ||
               (p.user && p.user.toLowerCase().indexOf(q) !== -1)
      })
    }
    if (procSortBy === "mem") {
      list.sort(function(a, b) {
        var diff = (b.mem || 0) - (a.mem || 0)
        return root.procSortDesc ? diff : -diff
      })
    } else {
      list.sort(function(a, b) {
        var diff = (b.cpu || 0) - (a.cpu || 0)
        return root.procSortDesc ? diff : -diff
      })
    }
    return list
  }

  property string fwName: "None"
  property bool fwActive: false
  property int connInbound: 0
  property int connOutbound: 0
  property int connTotal: 0
  property int listenCount: 0

  // Alert bookkeeping: each alert fires once, then re-arms only after the value
  // has clearly recovered (hysteresis), so a reading hovering at the threshold
  // can't spam notifications.
  property var alertState: ({})
  property var prevFwActive: null
  property string prevFwName: ""
  property real highCpuSince: 0
  property int fullSamplesWanted: 0
  property real lastFullSampleMs: 0
  property int statsFailures: 0

  readonly property string statsScript: String(Qt.resolvedUrl("sysmon-stats.sh")).replace(/^file:\/\//, "")

  function formatMinutes(m) {
    if (m === undefined || m < 0) return ""
    var h = Math.floor(m / 60), mm = Math.round(m % 60)
    return h > 0 ? (h + "h " + (mm < 10 ? "0" : "") + mm + "m") : (mm + "m")
  }

  function setAlert(key, value) {
    var next = Object.assign({}, alertState)
    next[key] = value
    alertState = next
  }

  function alertEdge(key, fireWhen, rearmWhen, urgency, title, body) {
    var fired = alertState[key] === true
    if (!fired && fireWhen) {
      setAlert(key, true)
      if (alertsEnabled) notify(urgency, title, body)
    } else if (fired && rearmWhen) {
      setAlert(key, false)
    }
  }

  function procsFresh(nowMs) {
    return nowMs - lastFullSampleMs <= 5000 && allProcs.length > 0
  }

  function topCpuHint(nowMs) {
    if (!procsFresh(nowMs) || topProcs.length === 0) return ""
    var p = topProcs[0]
    return " Top: " + (p.name || p.comm) + " (" + (p.cpu || 0).toFixed(0) + "%)."
  }

  function topMemHint(nowMs) {
    if (!procsFresh(nowMs)) return ""
    var best = null
    for (var i = 0; i < allProcs.length; i++)
      if (!best || (allProcs[i].mem || 0) > (best.mem || 0)) best = allProcs[i]
    return best ? (" Largest: " + (best.name || best.comm) + " (" + formatProcMem(best.mem) + ").") : ""
  }

  function checkAlerts(nowMs) {
    alertEdge("cpuTemp", cpuTemp >= 90, cpuTemp > 0 && cpuTemp <= 80, "critical",
      "CPU is running hot", "CPU at " + cpuTemp + "°C." + topCpuHint(nowMs))
    alertEdge("gpuTemp", !gpuTempShared && gpuTemp >= 90, gpuTemp <= 80, "critical",
      gpuName + " is running hot", "GPU at " + gpuTemp + "°C.")
    alertEdge("mem", memPercent >= 92, memPercent <= 85, "critical",
      "Memory almost full", memUsedMb + " / " + memTotalMb + " MB in use." + topMemHint(nowMs))
    alertEdge("disk", diskPercent >= 90, diskPercent <= 87, "normal",
      "Disk almost full", "/ is " + diskPercent + "% full (" + diskUsed + " of " + diskTotal + ").")
    alertEdge("home", homeTotal !== "" && homePercent >= 90, homePercent <= 87, "normal",
      "Home disk almost full", "/home is " + homePercent + "% full (" + homeUsed + " of " + homeTotal + ").")

    var discharging = batteryStatus === "Discharging"
    var left = batteryMinutes > 0 ? (" About " + formatMinutes(batteryMinutes) + " left.") : ""
    alertEdge("bat15", hasBattery && discharging && batteryPercent <= 15 && batteryPercent > 5,
      !discharging || batteryPercent >= 20, "normal", "Battery low", batteryPercent + "% remaining." + left)
    alertEdge("bat5", hasBattery && discharging && batteryPercent <= 5,
      !discharging || batteryPercent >= 10, "critical", "Battery critically low", batteryPercent + "% remaining. Plug in now." + left)

    // Firewall: notify on change only, never just because it was off at login.
    if (prevFwActive === true && !fwActive && alertsEnabled)
      notify("critical", "Firewall turned off", prevFwName + " is no longer active.")
    else if (prevFwActive === false && fwActive && alertsEnabled)
      notify("low", "Firewall on", fwName + " is active.")
    prevFwActive = fwActive
    prevFwName = fwName

    // Sustained CPU load: >=90% for a minute. When the panel is closed the bar
    // samples skip the process list, so ask for two full samples first (the
    // first only seeds the per-process deltas) and name the culprit.
    if (cpuPercent >= 90) {
      if (highCpuSince === 0) highCpuSince = nowMs
    } else if (cpuPercent < 70) {
      highCpuSince = 0
      if (alertState.cpuBusy === true) setAlert("cpuBusy", false)
    }
    if (highCpuSince > 0 && nowMs - highCpuSince >= 60000 && alertState.cpuBusy !== true) {
      if (root.opened || (fullSamplesWanted === 0 && procsFresh(nowMs))) {
        setAlert("cpuBusy", true)
        if (alertsEnabled)
          notify("normal", "CPU busy for over a minute", "CPU at " + cpuPercent + "%." + topCpuHint(nowMs))
      } else if (fullSamplesWanted === 0) {
        fullSamplesWanted = 2
      }
    }
  }

  function handleStatsOutput(raw) {
    if (parseStats(raw)) {
      if (statsFailures >= 3) notify("low", "System Monitor recovered", "Stats are updating again.")
      statsFailures = 0
      return
    }
    statsFailures++
    if (statsFailures === 3)
      notify("critical", "System Monitor stopped updating",
        "sysmon-stats.sh returned no valid data. Run it in a terminal to see the error.")
  }

  function parseStats(raw) {
    try {
      var data = JSON.parse(raw)
      var nowMs = data.timestamp_ms || data.gpu_timestamp_ms || Date.now()
      var fullSample = data.mode !== "lite"
      if (prevCpuTotal > 0 && data.cpu_total > prevCpuTotal) {
        var dIdle = data.cpu_idle - prevCpuIdle
        var dTotal = data.cpu_total - prevCpuTotal
        if (dTotal > 0) {
          cpuPercent = Math.max(0, Math.min(100, Math.round((1.0 - (dIdle / dTotal)) * 100)))
        }
      }
      prevCpuIdle = data.cpu_idle
      prevCpuTotal = data.cpu_total

      gpuName = data.gpu_name || "GPU"
      gpuClock = data.gpu_clock || ""
      gpuAsleep = data.gpu_asleep === true
      gpuTempShared = data.gpu_temp_shared === true

      // Only Intel reports idle residency; AMD/NVIDIA report busy % directly.
      // (Treating an idle 0% busy reading as "no data" used to fall through to
      // the residency maths with a constant 0 and show the GPU as 100% busy.)
      if (data.gpu_source !== "rc6") {
        gpuPercent = gpuAsleep ? 0 : Math.max(0, Math.min(100, Math.round(data.gpu_pct || 0)))
      } else if (data.gpu_rc6_ms !== undefined && data.gpu_timestamp_ms !== undefined) {
        if (prevGpuTime > 0 && data.gpu_timestamp_ms > prevGpuTime) {
          var dt = data.gpu_timestamp_ms - prevGpuTime
          var dRc6 = data.gpu_rc6_ms - prevGpuRc6
          if (dt > 0 && dRc6 >= 0) {
            var idleFraction = Math.min(1.0, Math.max(0.0, dRc6 / dt))
            gpuPercent = Math.max(0, Math.min(100, Math.round((1.0 - idleFraction) * 100)))
          }
        }
        prevGpuRc6 = data.gpu_rc6_ms
        prevGpuTime = data.gpu_timestamp_ms
      }

      // Counters belong to one interface; when the route moves (Wi-Fi -> VPN,
      // Ethernet plugged in) start the rate over instead of showing a spike.
      if ((data.net_iface || "") !== netInterface) prevNetTime = 0
      netInterface = data.net_iface || ""
      if (data.net_rx_bytes !== undefined && data.net_tx_bytes !== undefined && data.gpu_timestamp_ms !== undefined) {
        if (prevNetTime > 0 && data.gpu_timestamp_ms > prevNetTime) {
          var dtNet = (data.gpu_timestamp_ms - prevNetTime) / 1000.0
          if (dtNet > 0) {
            var dRx = Math.max(0, data.net_rx_bytes - prevNetRx)
            var dTx = Math.max(0, data.net_tx_bytes - prevNetTx)
            netDownStr = root.formatSpeed(dRx / dtNet)
            netUpStr = root.formatSpeed(dTx / dtNet)
          }
        }
        prevNetRx = data.net_rx_bytes
        prevNetTx = data.net_tx_bytes
        prevNetTime = data.gpu_timestamp_ms

        netRxTotalStr = root.formatBytes(data.net_rx_bytes)
        netTxTotalStr = root.formatBytes(data.net_tx_bytes)
      }

      if (fullSample && data.available_tops && data.available_tops.length > 0) {
        availableTops = data.available_tops
      }
      if (data.user) currentUser = data.user

      memUsedMb = data.mem_used_mb || 0
      memTotalMb = data.mem_total_mb || 0
      memPercent = Math.round(data.mem_pct)

      swapUsedMb = data.swap_used_mb || 0
      swapTotalMb = data.swap_total_mb || 0
      swapPercent = Math.round(data.swap_pct)

      diskUsed = data.disk_used || "0G"
      diskTotal = data.disk_total || "0G"
      diskPercent = data.disk_pct || 0
      homeUsed = data.home_used || ""
      homeTotal = data.home_total || ""
      homePercent = data.home_pct || 0

      cpuTemp = data.cpu_temp || 0
      gpuTemp = data.gpu_temp || 0
      hasBattery = data.has_battery || false
      batteryPercent = data.battery_pct !== undefined ? Math.round(data.battery_pct) : 0
      batteryStatus = data.battery_status || ""
      batteryPowerW = data.battery_power_w !== undefined ? Number(data.battery_power_w).toFixed(1) : "0.0"
      batteryMinutes = data.battery_minutes !== undefined ? data.battery_minutes : -1

      loadStr = (data.load_1 || 0).toFixed(2)
      cores = data.cores || 1
      threads = data.threads || cores
      // Bar-only (lite) samples carry no process list: keep the last one.
      if (fullSample) {
        topProcs = data.top_procs || []
        allProcs = data.all_procs || []
        lastFullSampleMs = nowMs
        if (fullSamplesWanted > 0) fullSamplesWanted--
      }
      netProcs = data.net_procs || []
      netConns = data.net_conns || []

      fwName = data.fw_name || "None"
      fwActive = data.fw_active === true
      connInbound = data.conn_inbound || 0
      connOutbound = data.conn_outbound || 0
      connTotal = data.conn_total || 0
      listenCount = data.listen_count || 0

      hasData = true
      checkAlerts(nowMs)
      return true
    } catch (e) {
      return false
    }
  }

  // Full samples (process list) only while the panel is open, or when an
  // alert needs to name a process; the bar itself only needs the cheap fields.
  function refresh() {
    if (statsProc.running) return
    statsProc.command = (root.opened || root.fullSamplesWanted > 0)
      ? [root.statsScript]
      : [root.statsScript, "--lite"]
    statsProc.running = true
  }

  onOpenedChanged: {
    if (opened) {
      refresh()
    }
  }

  Process {
    id: statsProc
    command: [root.statsScript, "--lite"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.handleStatsOutput(text)
    }
  }

  Timer {
    interval: root.opened ? 1500 : 3000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uf2db"
    labelText: root.showPercentage && !root.vertical ? (root.cpuPercent + "%") : ""
    slotSize: root.showPercentage && !root.vertical ? Style.bar.iconSlot * 2 : Style.bar.iconSlot
    tooltipText: "CPU: " + root.cpuPercent + "% | GPU: " + root.gpuPercent + "% | RAM: " + root.memUsedMb + " / " + root.memTotalMb + " MB\n↓ " + root.netDownStr + "  ↑ " + root.netUpStr + (root.hasBattery ? ("\nBattery: " + root.batteryPercent + "% (" + root.batteryStatus + (root.batteryMinutes > 0 ? (", " + root.formatMinutes(root.batteryMinutes) + (root.batteryStatus === "Charging" ? " to full" : " left")) : "") + ")") : "") + "\nFirewall: " + (root.fwActive ? (root.fwName + " (Active)") : "Inactive") + " | " + root.connInbound + " in · " + root.connOutbound + " out"
    active: root.opened || root.cpuPercent >= 85 || root.gpuPercent >= 85
    activeColor: (root.cpuPercent >= 85 || root.gpuPercent >= 85) ? root.urgentColor : root.accentColor
    onPressed: function(b) {
      if (b === Qt.RightButton) {
        root.togglePercentage()
      } else if (b === Qt.MiddleButton) {
        root.launchSystemMonitor()
      } else {
        root.toggle()
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: contentColumn.implicitHeight
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: contentColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(10)

        // Hero Header
        Row {
          width: parent.width
          spacing: Style.space(12)

          Text {
            textFormat: Text.PlainText
            text: "\uf2db"
            color: root.accentColor
            font.family: root.fontFamily
            font.pixelSize: Style.font.display
            anchors.verticalCenter: parent.verticalCenter
          }

          Column {
            width: Math.max(0, parent.width - Style.space(40))
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Text {
              textFormat: Text.PlainText
              text: strings.t("sysmon.title")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
            }

            Text {
              textFormat: Text.PlainText
              text: (root.threads > root.cores ? (root.cores + "C / " + root.threads + "T") : (root.cores + "C")) + " · " + strings.t("sysmon.load") + ": " + root.loadStr
              color: root.foreground
              opacity: 0.65
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
          }
        }

        // Tabs Selector Row
        Row {
          id: tabRow
          width: parent.width
          spacing: Style.space(4)

          Button {
            id: tab0Btn
            width: Math.floor((parent.width - Style.space(8)) / 3)
            text: strings.t("sysmon.tabOverview")
            iconText: "\uf0e4"
            selected: root.currentTab === 0
            fontFamily: root.fontFamily
            fontSize: Style.font.bodySmall
            horizontalPadding: Style.space(4)
            verticalPadding: Style.space(4)
            bordered: true
            tooltipText: "Resource overview gauges"
            onClicked: root.currentTab = 0
          }

          Button {
            id: tab1Btn
            width: Math.floor((parent.width - Style.space(8)) / 3)
            text: strings.t("sysmon.tabProcesses")
            iconText: "\uf0ae"
            selected: root.currentTab === 1
            fontFamily: root.fontFamily
            fontSize: Style.font.bodySmall
            horizontalPadding: Style.space(4)
            verticalPadding: Style.space(4)
            bordered: true
            tooltipText: "Dedicated system processes list"
            onClicked: root.currentTab = 1
          }

          Button {
            id: tab2Btn
            width: Math.floor((parent.width - Style.space(8)) / 3)
            text: strings.t("sysmon.tabNetwork")
            iconText: "\uf0c1"
            selected: root.currentTab === 2
            fontFamily: root.fontFamily
            fontSize: Style.font.bodySmall
            horizontalPadding: Style.space(4)
            verticalPadding: Style.space(4)
            bordered: true
            tooltipText: "Network throughput and per-app sockets"
            onClicked: root.currentTab = 2
          }
        }

        PanelSeparator { foreground: root.foreground }

        // =================================================================
        // TAB 0: OVERVIEW
        // =================================================================
        Column {
          id: tabOverviewColumn
          visible: root.currentTab === 0
          width: parent.width
          spacing: Style.space(10)

          // Gauges
          MetricBar {
            label: strings.t("sysmon.cpu") + (root.cpuTemp > 0 ? (" (" + root.cpuTemp + "°C)") : "")
            valueText: root.cpuPercent + "%"
            fraction: root.cpuPercent / 100.0
            urgentThreshold: 0.85
          }

          MetricBar {
            label: strings.t("sysmon.gpu") + (root.gpuTemp > 0 && !root.gpuAsleep ? (" (" + root.gpuTemp + "°C" + (root.gpuTempShared ? ", package" : "") + ")") : "")
            valueText: root.gpuAsleep ? "Asleep" : ((root.gpuClock ? (root.gpuClock + " · ") : "") + root.gpuPercent + "%")
            fraction: root.gpuPercent / 100.0
            urgentThreshold: 0.85
          }

          MetricBar {
            label: strings.t("sysmon.memory")
            valueText: root.memUsedMb + " / " + root.memTotalMb + " MB"
            fraction: root.memTotalMb > 0 ? (root.memUsedMb / root.memTotalMb) : 0
            urgentThreshold: 0.85
          }

          MetricBar {
            visible: root.swapTotalMb > 0
            label: strings.t("sysmon.swap")
            valueText: root.swapUsedMb + " / " + root.swapTotalMb + " MB"
            fraction: root.swapTotalMb > 0 ? (root.swapUsedMb / root.swapTotalMb) : 0
            urgentThreshold: 0.85
          }

          MetricBar {
            label: strings.t("sysmon.disk")
            valueText: root.diskUsed + " / " + root.diskTotal + " (" + root.diskPercent + "%)"
            fraction: root.diskPercent / 100.0
            urgentThreshold: 0.90
          }

          MetricBar {
            visible: root.homeTotal !== ""
            label: "Disk (/home)"
            valueText: root.homeUsed + " / " + root.homeTotal + " (" + root.homePercent + "%)"
            fraction: root.homePercent / 100.0
            urgentThreshold: 0.90
          }

          // Battery Monitor Row
          MetricBar {
            visible: root.hasBattery
            label: strings.t("sysmon.battery") + (root.batteryStatus ? (" (" + root.batteryStatus + ")") : "")
            valueText: (root.batteryMinutes > 0 ? (root.formatMinutes(root.batteryMinutes) + " · ") : "")
              + (Number(root.batteryPowerW) > 0 ? (root.batteryPowerW + "W · ") : "") + root.batteryPercent + "%"
            fraction: root.batteryPercent / 100.0
            urgentThreshold: 0.20
            invertUrgent: true
          }

          PanelSeparator { foreground: root.foreground }

          // Top processes preview
          Column {
            width: parent.width
            spacing: Style.space(6)
            visible: root.topProcs.length > 0

            PanelSectionHeader {
              text: strings.t("sysmon.topProcs")
              foreground: root.foreground
            }

            Repeater {
              model: root.topProcs
              Item {
                id: topProcRow
                required property var modelData
                width: parent.width
                implicitHeight: Style.space(20)

                Rectangle {
                  anchors.fill: parent
                  radius: Style.space(3)
                  color: topRowMouse.containsMouse ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) : "transparent"
                }

                Text {
                  textFormat: Text.PlainText
                  text: modelData.name || ""
                  elide: Text.ElideRight
                  width: Style.space(130)
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(4)
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  textFormat: Text.PlainText
                  text: (modelData.cpu || 0).toFixed(1) + "% CPU"
                  color: (modelData.cpu || 0) > 20 ? root.urgentColor : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: (modelData.cpu || 0) > 20
                  anchors.right: topRamLabel.left
                  anchors.rightMargin: Style.space(12)
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  id: topRamLabel
                  textFormat: Text.PlainText
                  text: root.formatProcMem(modelData.mem)
                  color: root.foreground
                  opacity: 0.65
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(4)
                  anchors.verticalCenter: parent.verticalCenter
                }

                MouseArea {
                  id: topRowMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  acceptedButtons: Qt.RightButton
                  cursorShape: Qt.PointingHandCursor
                  onClicked: function(mouse) {
                    if (mouse.button === Qt.RightButton) {
                      topKillMenu.open()
                    }
                  }
                }

                Popup {
                  id: topKillMenu
                  x: Math.max(0, Math.min(topRowMouse.mouseX, topProcRow.width - width))
                  y: Math.min(topRowMouse.mouseY, topProcRow.height)
                  width: Style.space(150)
                  padding: Style.space(4)
                  closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                  background: Rectangle {
                    color: Commons.Color.popups.background
                    border.color: Commons.Color.popups.border
                    border.width: Style.normalBorderWidth
                    radius: Style.space(6)
                  }

                  contentItem: Column {
                    spacing: Style.space(3)

                    Text {
                      textFormat: Text.PlainText
                      text: (modelData.name || "Process") + " (" + modelData.pid + ")"
                      color: root.foreground
                      opacity: 0.6
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall - 1
                      font.bold: true
                      horizontalAlignment: Text.AlignHCenter
                      width: parent.width
                      elide: Text.ElideRight
                    }

                    Button {
                      width: parent.width
                      text: strings.t("sysmon.endProcess")
                      iconText: "\uf00d"
                      fontSize: Style.font.bodySmall
                      horizontalPadding: Style.space(6)
                      verticalPadding: Style.space(3)
                      bordered: true
                      onClicked: {
                        root.killProcess(modelData.pid, false, modelData.name)
                        topKillMenu.close()
                      }
                    }

                    Button {
                      width: parent.width
                      text: strings.t("sysmon.forceKill")
                      iconText: "\uf1f8"
                      fontSize: Style.font.bodySmall
                      foreground: root.urgentColor
                      horizontalPadding: Style.space(6)
                      verticalPadding: Style.space(3)
                      bordered: true
                      onClicked: {
                        root.killProcess(modelData.pid, true, modelData.name)
                        topKillMenu.close()
                      }
                    }
                  }
                }
              }
            }
          }

          PanelSeparator {
            visible: root.topProcs.length > 0
            foreground: root.foreground
          }

          // Action button: Open System Monitor
          Column {
            width: parent.width
            spacing: Style.space(6)

            Button {
              width: parent.width
              text: strings.t("sysmon.openSystemMonitor")
              iconText: root.getTopIcon(root.getSystemMonitorCmd())
              foreground: root.foreground
              fontFamily: root.fontFamily
              horizontalPadding: Style.spacing.controlPaddingX
              verticalPadding: Style.spacing.controlPaddingY
              bordered: true
              tooltipText: "Open " + root.getSystemMonitorName()
              onClicked: root.launchSystemMonitor()
            }

            // If multiple advanced system monitors are installed, allow switching:
            Row {
              visible: root.advancedTops.length > 1
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: root.advancedTops

                Button {
                  required property var modelData
                  width: Math.floor((parent.width - ((root.advancedTops.length - 1) * Style.space(6))) / root.advancedTops.length)
                  text: root.getTopLabel(modelData)
                  iconText: root.getTopIcon(modelData)
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  fontSize: Style.font.bodySmall
                  selected: root.getSystemMonitorCmd() === modelData
                  tooltipText: "Set " + root.getTopLabel(modelData) + " as default system monitor"
                  horizontalPadding: Style.space(4)
                  verticalPadding: Style.space(4)
                  bordered: true
                  onClicked: {
                    root.setDefaultTop(modelData)
                    root.launchSystemMonitor(modelData)
                  }
                }
              }
            }
          }
        }

        // =================================================================
        // TAB 1: DEDICATED PROCESSES LIST (SCROLLABLE)
        // =================================================================
        Column {
          id: tabProcessesColumn
          visible: root.currentTab === 1
          width: parent.width
          spacing: Style.space(8)

          // Header Controls Row: Title and Count
          Row {
            width: parent.width
            spacing: Style.space(4)

            Text {
              textFormat: Text.PlainText
              text: strings.t("sysmon.allProcesses")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: true
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              textFormat: Text.PlainText
              text: "(" + root.filteredProcs.length + ")"
              color: root.foreground
              opacity: 0.5
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          // Search / Filter Input Field
          Rectangle {
            width: parent.width
            height: Style.space(26)
            radius: Style.space(4)
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08)
            border.color: searchInput.activeFocus ? root.accentColor : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.15)
            border.width: 1

            Row {
              anchors.fill: parent
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(8)
              spacing: Style.space(6)

              Text {
                textFormat: Text.PlainText
                text: "\uf002"
                color: root.foreground
                opacity: 0.5
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                anchors.verticalCenter: parent.verticalCenter
              }

              TextInput {
                id: searchInput
                width: parent.width - Style.space(24)
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                anchors.verticalCenter: parent.verticalCenter
                selectByMouse: true
                onTextChanged: root.procSearch = text

                Text {
                  text: "Filter processes..."
                  color: root.foreground
                  opacity: 0.35
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  visible: !searchInput.text && !searchInput.activeFocus
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
            }
          }

          // Table Column Headers (Interactive Sorters with Arrow Indicators)
          Row {
            width: parent.width

            Text {
              textFormat: Text.PlainText
              text: "PROCESS / PID"
              width: Style.space(170)
              color: root.foreground
              opacity: 0.45
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall - 2
              font.bold: true
              anchors.verticalCenter: parent.verticalCenter
            }

            Item {
              width: Math.max(0, parent.width - Style.space(170) - Style.space(65) - Style.space(75))
              height: 1
            }

            // Interactive CPU Header
            Item {
              width: Style.space(65)
              height: Style.space(18)
              anchors.verticalCenter: parent.verticalCenter

              MouseArea {
                id: cpuSortMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (root.procSortBy === "cpu") {
                    root.procSortDesc = !root.procSortDesc
                  } else {
                    root.procSortBy = "cpu"
                    root.procSortDesc = true
                  }
                }
              }

              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.procSortBy === "cpu" ? ("CPU " + (root.procSortDesc ? "↓" : "↑")) : "CPU"
                color: root.procSortBy === "cpu" ? root.accentColor : root.foreground
                opacity: root.procSortBy === "cpu" ? 1.0 : (cpuSortMouse.containsMouse ? 0.9 : 0.45)
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall - 2
                font.bold: root.procSortBy === "cpu" || cpuSortMouse.containsMouse
              }
            }

            // Interactive RAM Header
            Item {
              width: Style.space(75)
              height: Style.space(18)
              anchors.verticalCenter: parent.verticalCenter

              MouseArea {
                id: memSortMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (root.procSortBy === "mem") {
                    root.procSortDesc = !root.procSortDesc
                  } else {
                    root.procSortBy = "mem"
                    root.procSortDesc = true
                  }
                }
              }

              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.procSortBy === "mem" ? ("RAM " + (root.procSortDesc ? "↓" : "↑")) : "RAM"
                color: root.procSortBy === "mem" ? root.accentColor : root.foreground
                opacity: root.procSortBy === "mem" ? 1.0 : (memSortMouse.containsMouse ? 0.9 : 0.45)
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall - 2
                font.bold: root.procSortBy === "mem" || memSortMouse.containsMouse
              }
            }
          }

          // Dedicated Scrollable Processes List
            ListView {
              id: procListView
              width: parent.width
              height: Math.min(contentHeight, Style.space(310))
              implicitHeight: height
              spacing: Style.space(2)
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              flickableDirection: Flickable.VerticalFlick
              interactive: contentHeight > height

              ScrollBar.vertical: ScrollBar {
                policy: procListView.contentHeight > procListView.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
              }

              model: root.filteredProcs

              delegate: Item {
                id: procItemRow
                required property var modelData
                required property int index
                width: procListView.contentHeight > procListView.height ? (ListView.view.width - Style.space(8)) : ListView.view.width
                implicitHeight: Style.space(22)

              Rectangle {
                anchors.fill: parent
                radius: Style.space(3)
                color: itemMouse.containsMouse ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) : "transparent"
              }

              Row {
                anchors.fill: parent
                anchors.leftMargin: Style.space(4)
                anchors.rightMargin: Style.space(4)
                anchors.verticalCenter: parent.verticalCenter

                Row {
                  width: Style.space(170)
                  spacing: Style.space(4)
                  anchors.verticalCenter: parent.verticalCenter

                  Text {
                    textFormat: Text.PlainText
                    text: modelData.name || ""
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    width: Math.min(implicitWidth, Style.space(110))
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: (modelData.cpu || 0) > 10
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: modelData.pid ? ("#" + modelData.pid) : ""
                    color: root.foreground
                    opacity: 0.4
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall - 2
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  // Non-user badge (e.g. root)
                  Rectangle {
                    visible: !!modelData.user && modelData.user !== root.currentUser
                    width: userBadgeLabel.implicitWidth + Style.space(4)
                    height: Style.space(14)
                    radius: Style.space(2)
                    color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)
                    anchors.verticalCenter: parent.verticalCenter

                    Text {
                      id: userBadgeLabel
                      textFormat: Text.PlainText
                      text: modelData.user || ""
                      color: root.foreground
                      opacity: 0.7
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall - 3
                      anchors.centerIn: parent
                    }
                  }
                }

                Item {
                  width: Math.max(0, parent.width - Style.space(170) - Style.space(65) - Style.space(75))
                  height: 1
                }

                Text {
                  textFormat: Text.PlainText
                  text: (modelData.cpu || 0).toFixed(1) + "%"
                  width: Style.space(65)
                  horizontalAlignment: Text.AlignRight
                  color: (modelData.cpu || 0) > 20 ? root.urgentColor : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: (modelData.cpu || 0) > 20
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  textFormat: Text.PlainText
                  text: root.formatProcMem(modelData.mem)
                  width: Style.space(75)
                  horizontalAlignment: Text.AlignRight
                  color: root.foreground
                  opacity: 0.65
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              MouseArea {
                id: itemMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: function(mouse) {
                  if (mouse.button === Qt.RightButton) {
                    itemKillMenu.open()
                  }
                }
              }

              Popup {
                id: itemKillMenu
                x: Math.max(0, Math.min(itemMouse.mouseX, procItemRow.width - width))
                y: Math.min(itemMouse.mouseY, procItemRow.height)
                width: Style.space(150)
                padding: Style.space(4)
                closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                background: Rectangle {
                  color: Commons.Color.popups.background
                  border.color: Commons.Color.popups.border
                  border.width: Style.normalBorderWidth
                  radius: Style.space(6)
                }

                contentItem: Column {
                  spacing: Style.space(3)

                  Text {
                    textFormat: Text.PlainText
                    text: (modelData.name || "Process") + " (" + modelData.pid + ")"
                    color: root.foreground
                    opacity: 0.6
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall - 1
                    font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                    width: parent.width
                    elide: Text.ElideRight
                  }

                  Button {
                    width: parent.width
                    text: strings.t("sysmon.endProcess")
                    iconText: "\uf00d"
                    fontSize: Style.font.bodySmall
                    horizontalPadding: Style.space(6)
                    verticalPadding: Style.space(3)
                    bordered: true
                    onClicked: {
                      root.killProcess(modelData.pid, false, modelData.name)
                      itemKillMenu.close()
                    }
                  }

                  Button {
                    width: parent.width
                    text: strings.t("sysmon.forceKill")
                    iconText: "\uf1f8"
                    fontSize: Style.font.bodySmall
                    foreground: root.urgentColor
                    horizontalPadding: Style.space(6)
                    verticalPadding: Style.space(3)
                    bordered: true
                    onClicked: {
                      root.killProcess(modelData.pid, true, modelData.name)
                      itemKillMenu.close()
                    }
                  }
                }
              }
            }
          }

          // Empty state text
          Text {
            visible: root.filteredProcs.length === 0
            text: "No matching processes found"
            color: root.foreground
            opacity: 0.4
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            horizontalAlignment: Text.AlignHCenter
            width: parent.width
          }
        }

        // =================================================================
        // TAB 2: NETWORK MONITOR (THROUGHPUT, BANDWIDTH, CONNECTIONS)
        // =================================================================
        Column {
          id: tabNetworkColumn
          visible: root.currentTab === 2
          width: parent.width
          spacing: Style.space(10)

          // Network Traffic Card
          Rectangle {
            width: parent.width
            implicitHeight: netTrafficCol.implicitHeight + Style.space(20)
            radius: Style.space(6)
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.05)
            border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.1)
            border.width: 1

            Column {
              id: netTrafficCol
              anchors.fill: parent
              anchors.margins: Style.space(10)
              spacing: Style.space(10)

              // Header: Interface & Firewall Pill
              Item {
                width: parent.width
                implicitHeight: Math.max(ifaceRow.implicitHeight, fwPill.implicitHeight)

                Row {
                  id: ifaceRow
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(6)

                  Text {
                    textFormat: Text.PlainText
                    text: "\uf1eb"
                    color: root.accentColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: root.netInterface ? root.netInterface : "Network"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                Rectangle {
                  id: fwPill
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  width: fwRow.implicitWidth + Style.space(10)
                  implicitHeight: Style.space(20)
                  height: implicitHeight
                  radius: Style.space(4)
                  color: root.fwActive ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : Qt.rgba(root.urgentColor.r, root.urgentColor.g, root.urgentColor.b, 0.15)

                  Row {
                    id: fwRow
                    spacing: Style.space(4)
                    anchors.centerIn: parent

                    Text {
                      textFormat: Text.PlainText
                      text: root.fwActive ? "\uf023" : "\uf071"
                      color: root.fwActive ? root.accentColor : root.urgentColor
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall - 1
                      anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                      textFormat: Text.PlainText
                      text: root.fwActive ? (root.fwName + " Active") : "Firewall Off"
                      color: root.fwActive ? root.accentColor : root.urgentColor
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall - 1
                      font.bold: true
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }
                }
              }

              // Speed Rates & Cumulative Transfer
              Row {
                width: parent.width

                Column {
                  width: Math.floor(parent.width / 2)
                  spacing: Style.space(3)

                  Text {
                    textFormat: Text.PlainText
                    text: "DOWNLOAD"
                    color: root.foreground
                    opacity: 0.5
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall - 2
                    font.bold: true
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: "↓ " + root.netDownStr
                    color: root.accentColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.title
                    font.bold: true
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: strings.t("sysmon.netTotal") + ": " + root.netRxTotalStr
                    color: root.foreground
                    opacity: 0.65
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall - 1
                  }
                }

                Column {
                  width: Math.floor(parent.width / 2)
                  spacing: Style.space(3)

                  Text {
                    textFormat: Text.PlainText
                    text: "UPLOAD"
                    color: root.foreground
                    opacity: 0.5
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall - 2
                    font.bold: true
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: "↑ " + root.netUpStr
                    color: root.accentColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.title
                    font.bold: true
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: strings.t("sysmon.netTotal") + ": " + root.netTxTotalStr
                    color: root.foreground
                    opacity: 0.65
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall - 1
                  }
                }
              }
            }
          }

          // Active Sockets / Connections Card
          Rectangle {
            width: parent.width
            implicitHeight: connCardCol.implicitHeight + Style.space(20)
            radius: Style.space(6)
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.05)
            border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.1)
            border.width: 1

            Column {
              id: connCardCol
              anchors.fill: parent
              anchors.margins: Style.space(10)
              spacing: Style.space(8)

              PanelSectionHeader {
                text: strings.t("sysmon.connections")
                foreground: root.foreground
              }

              Row {
                width: parent.width

                Column {
                  width: Math.floor(parent.width / 3)
                  spacing: Style.space(3)

                  Text {
                    textFormat: Text.PlainText
                    text: "OUTBOUND"
                    color: root.foreground
                    opacity: 0.5
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall - 2
                    font.bold: true
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: "↑ " + root.connOutbound
                    color: root.accentColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.title
                    font.bold: true
                  }
                }

                Column {
                  width: Math.floor(parent.width / 3)
                  spacing: Style.space(3)

                  Text {
                    textFormat: Text.PlainText
                    text: "INBOUND"
                    color: root.foreground
                    opacity: 0.5
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall - 2
                    font.bold: true
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: "↓ " + root.connInbound
                    color: root.connInbound > 0 ? root.urgentColor : root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.title
                    font.bold: true
                  }
                }

                Column {
                  width: Math.floor(parent.width / 3)
                  spacing: Style.space(3)

                  Text {
                    textFormat: Text.PlainText
                    text: "LISTEN"
                    color: root.foreground
                    opacity: 0.5
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall - 2
                    font.bold: true
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: String(root.listenCount)
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.title
                    font.bold: true
                  }
                }
              }
            }
          }

          // Active Apps Using Network Card
          Rectangle {
            width: parent.width
            implicitHeight: netAppsCol.implicitHeight + Style.space(20)
            radius: Style.space(6)
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.05)
            border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.1)
            border.width: 1

            Column {
              id: netAppsCol
              anchors.fill: parent
              anchors.margins: Style.space(10)
              spacing: Style.space(8)

              PanelSectionHeader {
                text: strings.t("sysmon.netApps")
                foreground: root.foreground
              }

              ListView {
                id: netAppsListView
                width: parent.width
                height: root.netProcs.length > 3 ? (Style.space(26) * 3 + Style.space(8)) : contentHeight
                implicitHeight: height
                spacing: Style.space(4)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                interactive: root.netProcs.length > 3

                ScrollBar.vertical: ScrollBar {
                  policy: root.netProcs.length > 3 ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                }

                model: root.netProcs

                delegate: Item {
                  id: netAppRow
                  required property var modelData
                  required property int index
                  width: root.netProcs.length > 3 ? (ListView.view.width - Style.space(8)) : ListView.view.width
                  implicitHeight: Style.space(26)

                  Rectangle {
                    anchors.fill: parent
                    radius: Style.space(4)
                    color: netAppHover.containsMouse ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) : "transparent"
                  }

                  MouseArea {
                    id: netAppHover
                    anchors.fill: parent
                    hoverEnabled: true
                  }

                  Item {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(6)
                    anchors.rightMargin: root.netProcs.length > 3 ? Style.space(12) : Style.space(6)

                    Row {
                      anchors.left: parent.left
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(8)

                      Text {
                        textFormat: Text.PlainText
                        text: root.getAppIcon(modelData.name)
                        color: root.accentColor
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        anchors.verticalCenter: parent.verticalCenter
                      }

                      Text {
                        textFormat: Text.PlainText
                        text: modelData.name || "Unknown"
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        font.bold: true
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        width: Math.min(implicitWidth, Style.space(150))
                        anchors.verticalCenter: parent.verticalCenter
                      }
                    }

                    Row {
                      id: appBadgeRow
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(6)

                      // Outbound badge
                      Rectangle {
                        visible: (modelData.out || 0) > 0
                        width: appOutBadgeText.implicitWidth + Style.space(10)
                        height: Style.space(18)
                        radius: Style.space(3)
                        color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15)
                        anchors.verticalCenter: parent.verticalCenter

                        Text {
                          id: appOutBadgeText
                          textFormat: Text.PlainText
                          text: "↑ " + modelData.out + " out"
                          color: root.accentColor
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.bodySmall - 2
                          font.bold: true
                          anchors.centerIn: parent
                        }
                      }

                      // Inbound badge
                      Rectangle {
                        visible: (modelData.in || 0) > 0
                        width: appInBadgeText.implicitWidth + Style.space(10)
                        height: Style.space(18)
                        radius: Style.space(3)
                        color: Qt.rgba(root.urgentColor.r, root.urgentColor.g, root.urgentColor.b, 0.15)
                        anchors.verticalCenter: parent.verticalCenter

                        Text {
                          id: appInBadgeText
                          textFormat: Text.PlainText
                          text: "↓ " + modelData.in + " in"
                          color: root.urgentColor
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.bodySmall - 2
                          font.bold: true
                          anchors.centerIn: parent
                        }
                      }
                    }
                  }
                }
              }

              Text {
                visible: root.netProcs.length === 0
                text: strings.t("sysmon.noNetApps")
                color: root.foreground
                opacity: 0.45
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                horizontalAlignment: Text.AlignHCenter
                width: parent.width
              }
            }
          }
        }
      }
    }
  }

  component MetricBar: Column {
    property string label: ""
    property string valueText: ""
    property real fraction: 0.0
    property real urgentThreshold: 0.85
    property bool invertUrgent: false
    readonly property bool isUrgent: (!invertUrgent && fraction >= urgentThreshold) || (invertUrgent && fraction <= urgentThreshold)

    width: parent ? parent.width : 0
    spacing: Style.space(4)

    Row {
      width: parent.width
      Text {
        textFormat: Text.PlainText
        text: label
        color: root.foreground
        opacity: 0.7
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        anchors.verticalCenter: parent.verticalCenter
      }
      Item {
        width: Math.max(0, parent.width - parent.children[0].implicitWidth - parent.children[2].implicitWidth)
        height: 1
      }
      Text {
        textFormat: Text.PlainText
        text: valueText
        color: isUrgent ? root.urgentColor : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: isUrgent
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    Rectangle {
      id: track
      width: parent.width
      height: Style.space(6)
      radius: height / 2
      color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)

      Rectangle {
        anchors.left: track.left
        anchors.verticalCenter: track.verticalCenter
        height: track.height
        radius: track.radius
        color: isUrgent ? root.urgentColor : root.accentColor
        width: Math.max(track.height, Math.min(track.width, track.width * Math.max(0, Math.min(1, fraction))))

        Behavior on width {
          NumberAnimation {
            duration: Style.duration(320)
            easing.type: Easing.OutCubic
          }
        }
      }
    }
  }
}
