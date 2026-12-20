import QtQuick
import Quickshell
import qs.Ui
import "remote" as Remote

ShellRoot {
  id: test
  property int step: 0

  PluginBarApi {
    id: host
    pluginId: "chaz.herdr-remote"
    moduleName: pluginId
    _moduleWidgets: function() { return [widget] }
  }
  FloatingWindow {
    implicitWidth: 600
    implicitHeight: 40
    Remote.RemoteWidget { id: widget; bar: host; anchors.centerIn: parent }
  }

  function descendants(item) {
    let items = [item]
    for (const child of item.children) items = items.concat(descendants(child))
    return items
  }

  Timer {
    interval: 100
    running: true
    repeat: true
    onTriggered: {
      if (widget.busy || widget.checking) return
      const button = widget.children.find(item => typeof item.triggerPress === "function")
      const controls = test.descendants(widget.panel)
      const action = controls.find(item => item.objectName === "sshAction")
      const shown = text => controls.some(item => item.text === text)
      if (test.step === 0 && widget.sshState === "off") {
        if (button.active || !button.tooltipText.includes("Off")) throw Error("Wrong closed state")
        button.triggerPress(Qt.RightButton)
        if (!widget.opened) throw Error("Right click did not open the panel")
        test.step++
      } else if (test.step === 1) {
        if (!shown("Super + Ctrl + I toggles Stay Awake.") || !shown("10.1.2.3") || !shown("en3"))
          throw Error("Missing network details or shortcut")
        widget.close()
        button.triggerPress(Qt.LeftButton)
        if (!widget.opened) throw Error("Left click did not open the panel")
        test.step++
      } else if (test.step === 2) {
        if (!action.enabled || action.text !== "Turn SSH on") throw Error("Wrong start action")
        action.clicked()
        if (widget.opened) throw Error("Panel still has focus")
        test.step++
      } else if (test.step === 3 && widget.sshState === "on") {
        if (!button.active || !shown("10.1.2.3:22")) throw Error("Missing listener")
        button.triggerPress(Qt.RightButton)
        test.step++
      } else if (test.step === 4) {
        if (!action.enabled || action.text !== "Turn SSH off") throw Error("Wrong stop action")
        action.clicked()
        test.step++
      } else if (test.step === 5 && widget.sshState === "off") {
        button.triggerPress(Qt.LeftButton)
        test.step++
      } else if (test.step === 6) {
        widget.applyStatus('{"state":"off","host":"<img src=x>"}')
        const hostile = controls.find(item => item.text === "<img src=x>")
        if (!hostile || hostile.textFormat !== Text.PlainText || action.enabled) throw Error("Unsafe text or start without LAN")
        widget.applyStatus('{"state":"conflict"}')
        if (action.enabled || action.visible) throw Error("Change allowed in conflict state")
        widget.applyStatus('{"state":"standard-boot","boot":"enabled"}')
        if (!button.active || !action.enabled || !controls.some(item => String(item.text).includes("all users")))
          throw Error("Missing system-wide SSH warning")
        controls.find(item => item.text === "Network" && typeof item.clicked === "function").clicked()
        test.step++
      } else if (test.step === 7) {
        if (widget.opened) throw Error("Network shortcut did not dismiss panel")
        console.log("HERDR_PASS")
        Qt.quit()
      }
    }
  }
}
