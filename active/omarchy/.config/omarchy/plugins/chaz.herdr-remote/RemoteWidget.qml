import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "chaz.herdr-remote"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string helper: Quickshell.env("HOME") + "/.local/bin/herdr-remote"
  property var details: ({})
  readonly property string sshState: details.state || "unknown"
  readonly property bool openPort: ["on", "standard", "standard-boot"].includes(sshState)
  readonly property bool canStop: openPort || sshState === "boot" || sshState === "mixed"
  readonly property bool canStart: sshState === "off" && !!details.address
  readonly property bool busy: change.running
  readonly property bool checking: probe.running
  property bool opened: false
  readonly property alias panel: panelContent

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function refresh() {
    if (!busy && !checking) probe.running = true
  }

  function open() {
    opened = true
    refresh()
  }
  function close() { opened = false }
  function togglePanel() { if (opened) close(); else open() }

  function applyStatus(raw) {
    let data
    try { data = JSON.parse(raw) } catch (error) { data = null }
    const states = ["off", "on", "standard", "standard-boot", "boot", "mixed", "conflict"]
    // Only known states select translated tooltips. All machine data stays in plain text.
    details = data && states.includes(data.state) ? data : ({})
  }

  function requestChange() {
    if (!opened || busy || checking || (!canStart && !canStop)) return
    // Close before the authentication dialog needs the keyboard and pointer.
    const action = canStop ? "off" : "on"
    close()
    change.command = [helper, action]
    change.running = true
  }

  Component.onCompleted: if (bar) refresh()
  onBarChanged: if (bar) Qt.callLater(refresh)

  Timer {
    interval: root.opened ? 3000 : root.sshState === "off" ? 30000 : 5000
    running: !!root.bar && root.visible && !root.bar.sessionLocked && !root.busy
    repeat: true
    onTriggered: root.refresh()
  }

  Process {
    id: probe
    command: [root.helper, "status", "--json"]
    stdout: StdioCollector { id: result; waitForEnd: true }
    onExited: function(code) { root.applyStatus(code === 0 ? result.text : "") }
  }

  Process {
    id: change
    onExited: function(code) {
      const title = code !== 0 ? "title" : command[1] === "on" ? "started" : "stopped"
      Quickshell.execDetached(["omarchy-notification-send", "-u", "normal",
        strings.t(title), strings.t(code === 0 ? "reminder" : "failed")])
      Qt.callLater(function() { root.broadcast("refresh") })
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    slotSize: Style.bar.statusSlot
    text: root.busy ? "󰔟" : root.sshState === "off" ? "󰌾" : root.openPort ? "󰌿" : "󰀦"
    active: root.sshState !== "off"
    tooltipText: root.opened ? "" : root.busy ? strings.t("busy") : strings.t("tip").arg(strings.t(root.sshState))
    onTooltipHoveredChanged: if (tooltipHovered) root.refresh()
    onTooltipTextChanged: if (tooltipHovered && bar) bar.showTooltip(button, tooltipText)
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton || mouseButton === Qt.RightButton) root.togglePanel()
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.opened
    contentWidth: popup.fittedContentWidth(Style.space(370))
    contentHeight: popup.fittedContentHeight(panelContent.implicitHeight)

    Flickable {
      anchors.fill: parent
      contentHeight: panelContent.implicitHeight
      contentWidth: width
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height
      AccessPanel {
        id: panelContent
        width: parent.width
        widget: root
        labels: strings
      }
    }
  }
}
