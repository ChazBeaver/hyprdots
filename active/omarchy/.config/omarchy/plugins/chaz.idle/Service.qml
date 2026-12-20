import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Wayland._IdleNotify
import qs.Commons

Item {
  id: root

  property var shell: null

  readonly property string home: Quickshell.env("HOME")
  readonly property string stayAwakeStateDir: home + "/.local/state/omarchy/indicators"
  readonly property string stayAwakeStatePath: stayAwakeStateDir + "/stay-awake"
  // User plugins receive a PluginShellApi, which exposes the idle block as
  // idleConfig (not shellConfig). Keep shellConfig for the first-party loader.
  readonly property var idleConfig: shell && shell.shellConfig && shell.shellConfig.idle
    ? shell.shellConfig.idle : (shell && shell.idleConfig ? shell.idleConfig : ({}))
  // 0 disables that action rather than firing it immediately (Omarchy 4.0.6).
  readonly property int lockTimeoutSeconds: secondsFromConfig(idleConfig.lock, 1800)
  readonly property int configuredSuspendSeconds: secondsFromConfig(idleConfig.suspend, 2700)
  readonly property bool lockEnabled: lockTimeoutSeconds > 0
  readonly property bool suspendEnabled: configuredSuspendSeconds > 0
  readonly property bool idleTimersEnabled: lockEnabled || suspendEnabled
  // Suspend never comes before the lock it follows.
  readonly property int suspendTimeoutSeconds: suspendEnabled && lockEnabled
    ? Math.max(lockTimeoutSeconds, configuredSuspendSeconds) : configuredSuspendSeconds
  readonly property int firstIdleTimeoutSeconds: lockEnabled ? lockTimeoutSeconds : suspendTimeoutSeconds
  readonly property int suspendDelaySeconds: suspendEnabled ? suspendTimeoutSeconds - firstIdleTimeoutSeconds : 0
  readonly property bool idleEnabled: stayAwakeStateLoaded && !stayAwake && !appInhibited

  // A retimed IdleMonitor can reuse its notification's address and never
  // rebind isIdle; pulsing it off sends the pointer through null. While idle
  // that pulse would read as the user coming back, so retiming waits until
  // they have (Omarchy 4.6.0, #9570).
  function retimeIdleMonitor() {
    var timeout = Math.max(1, root.firstIdleTimeoutSeconds)
    if (idleMonitor.isIdle || idleMonitor.timeout === timeout) return
    idleMonitor.timeout = timeout
    if (root.idleEnabled) {
      root.logEvent("idle-monitor-rearm timeout=" + timeout)
      idleMonitorRearmTimer.restart()
    }
  }

  onFirstIdleTimeoutSecondsChanged: retimeIdleMonitor()

  // Apps holding org.freedesktop.ScreenSaver inhibits (browsers and players
  // showing video) suppress idle like stay-awake without writing the user's
  // stay-awake toggle (Omarchy 4.6.0, #20606).
  property var appInhibitors: []
  readonly property bool appInhibited: appInhibitors.length > 0

  property bool stayAwake: false
  property bool stayAwakeStateLoaded: false
  property bool inIdleCycle: false
  property bool hasPendingStayAwakePersist: false
  property bool pendingStayAwakePersist: false
  property string lastEvent: "starting"
  property string lastEventAt: ""

  function secondsFromConfig(value, fallback) {
    var parsed = Number(value)
    if (!isFinite(parsed) || parsed < 0) return fallback
    return Math.floor(parsed)
  }

  function logEvent(event) {
    root.lastEventAt = new Date().toISOString()
    root.lastEvent = event
    console.log("hyprdots idle " + root.lastEventAt + " " + event)
  }

  function startIdleCycle() {
    if (root.inIdleCycle || !root.idleEnabled) return
    root.inIdleCycle = true
    if (root.lockEnabled) {
      root.logEvent("lock-timeout")
      if (!lockProcess.running) lockProcess.running = true
    }
    if (!root.suspendEnabled) return
    if (root.suspendDelaySeconds === 0) {
      if (!suspendProcess.running) suspendProcess.running = true
    } else {
      // Set this cycle's deadline once: a bound interval would restart the
      // pending timer whenever shell.json changes, suspending late.
      suspendTimer.interval = root.suspendDelaySeconds * 1000
      suspendTimer.restart()
    }
  }

  function cancelIdleCycle(reason) {
    suspendTimer.stop()
    if (root.inIdleCycle) root.logEvent("idle-cancelled: " + reason)
    root.inIdleCycle = false
  }

  function handleIdleChanged() {
    if (!root.idleEnabled || !root.idleTimersEnabled) return
    if (idleMonitor.isIdle) root.startIdleCycle()
    else root.cancelIdleCycle("activity")
  }

  function persistStayAwake(value) {
    var command = value
      ? "mkdir -p \"$HOME/.local/state/omarchy/indicators\" && touch \"$HOME/.local/state/omarchy/indicators/stay-awake\""
      : "rm -f \"$HOME/.local/state/omarchy/indicators/stay-awake\""

    if (stayAwakeStateWriter.running) {
      root.pendingStayAwakePersist = !!value
      root.hasPendingStayAwakePersist = true
      return
    }
    stayAwakeStateWriter.command = ["bash", "-lc", command]
    stayAwakeStateWriter.running = true
  }

  function refreshStayAwakeState() {
    if (!stayAwakeStateProbe.running) stayAwakeStateProbe.running = true
  }

  function applyStayAwake(value, persist) {
    if (persist) root.persistStayAwake(value)
    root.stayAwake = !!value
    root.stayAwakeStateLoaded = true
    if (root.stayAwake) root.cancelIdleCycle("stay-awake")
    else Qt.callLater(root.handleIdleChanged)
    return root.stayAwake ? "disabled" : "enabled"
  }

  // Omarchy's coffee cup passes the desired idle state, the inverse of Stay Awake.
  function setIdleEnabled(value) {
    return root.applyStayAwake(!value, true)
  }

  function applyAppInhibitors(line) {
    var inhibitors
    try {
      inhibitors = JSON.parse(line).inhibitors
    } catch (error) {
      return
    }
    if (!Array.isArray(inhibitors)) return
    root.logEvent("app-inhibitors: " + (inhibitors.map(function(inhibitor) { return inhibitor.app }).join(", ") || "none"))
    root.appInhibitors = inhibitors
  }

  onAppInhibitedChanged: {
    if (appInhibited) cancelIdleCycle("app-inhibit")
    else Qt.callLater(root.handleIdleChanged)
  }

  function statusJson() {
    return JSON.stringify({
      enabled: root.idleEnabled,
      stayAwake: root.stayAwake,
      appInhibitors: root.appInhibitors,
      idle: idleMonitor.isIdle,
      inIdleCycle: root.inIdleCycle,
      lock: root.lockTimeoutSeconds,
      suspend: root.suspendTimeoutSeconds,
      idleMonitorRearm: idleMonitorRearmTimer.running,
      suspendTimer: suspendTimer.running,
      lastEvent: root.lastEvent,
      lastEventAt: root.lastEventAt
    })
  }

  // With both timeouts at 0 the monitor stops reporting, so nothing else would end a running cycle.
  onIdleTimersEnabledChanged: if (!idleTimersEnabled) cancelIdleCycle("idle-timers-disabled")

  IdleMonitor {
    id: idleMonitor
    enabled: root.idleEnabled && root.idleTimersEnabled && !idleMonitorRearmTimer.running
    respectInhibitors: true
    onIsIdleChanged: {
      root.handleIdleChanged()
      if (!isIdle) root.retimeIdleMonitor()
    }
  }

  Timer {
    id: idleMonitorRearmTimer
    interval: 150
    repeat: false
  }

  Timer {
    id: suspendTimer
    repeat: false
    onTriggered: {
      if (!root.idleEnabled || !root.inIdleCycle || !root.suspendEnabled) return
      root.logEvent("suspend-timeout")
      if (!suspendProcess.running) suspendProcess.running = true
    }
  }

  Process {
    id: lockProcess
    command: ["bash", "-lc", "omarchy-system-lock"]
  }

  Process {
    id: suspendProcess
    command: ["systemctl", "suspend"]
  }

  // Omarchy's own helper owns org.freedesktop.ScreenSaver, since QML cannot
  // export a D-Bus object; the stock idle service it belongs to is disabled
  // here. It prints one JSON line per change and exits when this pipe closes.
  Process {
    id: screensaverInhibitService
    command: ["/usr/bin/python3", Quickshell.env("OMARCHY_PATH") + "/shell/plugins/services/idle/screensaver.py"]
    stdinEnabled: true
    running: true
    stdout: SplitParser {
      onRead: function(line) { root.applyAppInhibitors(line) }
    }
    onExited: function(exitCode, exitStatus) {
      root.logEvent("screensaver-inhibit exited " + exitCode)
      root.appInhibitors = []
      // 78: no session bus, so a restart cannot help.
      if (exitCode !== 78) screensaverInhibitRestart.restart()
    }
  }

  Timer {
    id: screensaverInhibitRestart
    interval: 5000
    repeat: false
    onTriggered: screensaverInhibitService.running = true
  }

  Process {
    id: stayAwakeStateProbe
    command: ["bash", "-lc", "mkdir -p \"$HOME/.local/state/omarchy/indicators\"; [[ -f \"$HOME/.local/state/omarchy/indicators/stay-awake\" ]] && echo yes || echo no"]
    stdout: SplitParser {
      onRead: function(line) { root.applyStayAwake(String(line).trim() === "yes", false) }
    }
    onExited: function() { stayAwakeStateDirWatcher.reload() }
  }

  Process {
    id: stayAwakeStateWriter
    onExited: function() {
      if (root.hasPendingStayAwakePersist) {
        var pending = root.pendingStayAwakePersist
        root.hasPendingStayAwakePersist = false
        root.persistStayAwake(pending)
      } else {
        root.refreshStayAwakeState()
      }
    }
  }

  FileView {
    id: stayAwakeStateDirWatcher
    path: root.stayAwakeStateDir
    watchChanges: true
    printErrors: false
    onFileChanged: root.refreshStayAwakeState()
  }

  Component.onCompleted: {
    root.logEvent("service-ready")
    root.retimeIdleMonitor()
    // Stay-awake is per-session: clear any persisted flag on every shell start.
    root.applyStayAwake(false, true)
  }

  ShellIpc {
    target: "idle"

    function status(): string { return root.statusJson() }
    function debug(): string { return root.statusJson() }
    function enable(): string { return root.setIdleEnabled(true) }
    function disable(): string { return root.setIdleEnabled(false) }
    function toggle(): string { return root.setIdleEnabled(root.stayAwake) }
  }
}
