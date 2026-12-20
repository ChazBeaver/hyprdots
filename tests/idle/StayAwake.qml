import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import "idle" as Idle
import "indicators" as Indicators

ShellRoot {
  id: test
  property int step: 0

  Idle.Service {
    id: idle
    shell: QtObject { readonly property var idleConfig: ({ lock: 0, suspend: 0 }) }
  }
  PluginBarApi {
    id: host
    pluginId: "omarchy.bar"
    moduleName: pluginId
    shell: QtObject {
      function firstPartyServiceFor(name) { return name === "omarchy.idle" ? idle : null }
    }
  }
  Indicators.StayAwake { id: cup; bar: host }
  Process { id: shortcut; command: ["omarchy-toggle-idle"] }

  Timer {
    interval: 100
    running: true
    repeat: true
    onTriggered: {
      if (!idle.stayAwakeStateLoaded || shortcut.running) return
      if (test.step === 0) {
        if (cup.active || !idle.idleEnabled) throw Error("Unexpected initial idle state")
        cup.triggerPress(Qt.LeftButton)
        if (!cup.active || idle.idleEnabled) throw Error("Click did not pause idle")
        test.step++
      } else if (test.step === 1) {
        shortcut.running = true
        test.step++
      } else if (test.step === 2 && !cup.active && idle.idleEnabled) {
        shortcut.running = true
        test.step++
      } else if (test.step === 3 && cup.active && !idle.idleEnabled) {
        cup.triggerPress(Qt.LeftButton)
        if (cup.active || !idle.idleEnabled) throw Error("Click did not restore idle")
        test.step++
      } else if (test.step === 4) {
        console.log("IDLE_PASS")
        Qt.quit()
      }
    }
  }
}
