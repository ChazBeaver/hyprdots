import QtQuick
import Quickshell
import qs.Ui
import "clock" as Clock

ShellRoot {
  id: test
  readonly property var menu: JSON.parse(Quickshell.env("CLOCK_MENU"))
  property var saved: null

  PluginBarApi {
    id: host
    pluginId: "chaz.clock"
    moduleName: pluginId
    shell: QtObject {
      function updateEntryInline(id, entry) {
        if (id !== host.pluginId || entry.id !== id) throw Error("Wrong clock id")
        test.saved = entry
      }
    }
  }
  Clock.BarWidget { id: clock; bar: host }

  function checkCycle(expected) {
    const button = clock.children.find(item => typeof item.triggerPress === "function")
    const key = host.vertical ? "verticalFormat" : "format"
    const start = clock.activeFormat
    if (clock.orderedRing.length !== expected.length) throw Error("Unexpected presets: " + clock.orderedRing)
    for (const label of expected) {
      const actual = clock.formatted(new Date(2026, 11, 16, 13, 44, 5))
      if (actual !== label) throw Error("Expected " + label + ", got " + actual)
      const format = clock.activeFormat
      const quoted = host.vertical ? "$'" + format.replace(/'/g, "\\'").replace(/\n/g, "\\n") + "'" : '"' + format + '"'
      const action = "omarchy-bar set chaz.clock " + key + " " + quoted
      const checked = "[[ $(omarchy-bar get chaz.clock " + key + ") == " + quoted + " ]]"
      if (!menu.some(row => row.action === action && row.checked === checked))
        throw Error("Missing clock menu action or checkmark: " + format)
      test.saved = null
      button.triggerPress(Qt.RightButton)
      if (!saved || saved[key] !== clock.activeFormat || saved.weekStartDay !== "sunday")
        throw Error("Cycle did not persist the selection and calendar settings")
    }
    if (clock.activeFormat !== start) throw Error("Cycle did not wrap")
  }

  Component.onCompleted: {
    try {
      const entry = JSON.parse(Quickshell.env("CLOCK_ENTRY"))
      if (!clock.orderedRing.includes(entry.format)) throw Error("Unknown default clock format")
      // Start from the stock value in the old layout. Each press must save
      // the new spelling and advance, even when the alternate is stock too.
      clock.settings = { format: "ddd d MMM HH:mm", weekStartDay: "sunday" }
      checkCycle(["Wed Dec 16 13:44", "Wed Dec 16 1:44 PM", "December 16 2026 W51",
                  "12-16-2026 13:44", "Wed Dec 16 2026 13:44", "Wed Dec 16 2026 1:44 PM",
                  "Wednesday 13:44", "Wednesday 1:44 PM", "Wednesday 13:44:05",
                  "Wednesday 1:44:05 PM", "13:44", "1:44 PM"])
      if (clock.settings.format !== "ddd MMM d HH:mm") throw Error("Old format persisted")
      host.vertical = true
      checkCycle(["13\n—\n44", "1\n—\n44\nPM", "Dec\n16\n'26\nW51", "13\n44"])
      console.log("CLOCK_PASS")
    } finally {
      Qt.callLater(Qt.quit)
    }
  }
}
