import QtQuick
import "file:///usr/share/omarchy/shell/plugins/panels/clock" as Stock
import "file:///usr/share/omarchy/shell/plugins/panels/clock/Model.js" as Model

// Keep Omarchy's calendar, time zone picker, clock ticks and IPC handlers.
Stock.BarWidget {
  id: root
  moduleName: "chaz.clock"

  function orderedFormat(format) {
    switch (format) {
    case "ddd d MMM HH:mm": return "ddd MMM d HH:mm"
    case "ddd d MMM h:mm AP": return "ddd MMM d h:mm AP"
    case "d MMMM 'W'ww yyyy": return "MMMM d yyyy 'W'ww"
    case "yyyy-MM-dd HH:mm": return "MM-dd-yyyy HH:mm"
    case "dd\nMMM\n'W'ww\n''yy": return "MMM\ndd\n''yy\n'W'ww"
    default: return format
    }
  }

  // Normalize inherited settings too, including the alternate that Omarchy
  // appends to the cycle when it isn't already one of the presets.
  function setting(name, fallback) {
    const value = root.settings?.[name] ?? fallback
    return ["format", "formatAlt", "verticalFormat", "verticalFormatAlt"].includes(name)
      ? orderedFormat(value) : value
  }

  readonly property var orderedRing: {
    const presets = Model.clockFormats(vertical).map(orderedFormat)
    if (!vertical) presets.push("ddd MMM d yyyy HH:mm", "ddd MMM d yyyy h:mm AP")
    return Model.clockFormatRing(configuredFormat, configuredAltFormat, presets)
  }

  function cycleFormat() {
    const next = Model.nextClockFormat(orderedRing, configuredFormat)
    if (!next || next === configuredFormat) return

    const entry = Object.assign({}, root.settings, { id: root.moduleName })
    entry[vertical ? "verticalFormat" : "format"] = next
    root.settings = entry
    if (root.bar?.shell?.updateEntryInline)
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }
}
