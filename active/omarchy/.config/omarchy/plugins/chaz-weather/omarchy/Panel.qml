pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import Quickshell.Networking
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Forecast presentation retained from the personal Meteobar frontend.
// WeatherService fetches directly using the bundled Omarchy weather pattern.
Panel {
  id: root
  moduleName: "chaz-weather"
  ipcTarget: "chaz-weather"
  manageIpc: false

  property var anchorItem: null

  // The bar tracks the widget mounted in its slot — BarWidget.qml — not this
  // nested panel, so popout coordination has to identify as that widget.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  // ---- theme handles (guarded: `bar` is injected after load) --------------
  // The panel draws on the POPUP CARD, so it takes the popup surface's text
  // token — not the bar's. bar.foreground is chosen against the bar, which on a
  // transparent bar means "against the wallpaper"; that is the wrong contrast
  // reference for a card, and a theme that defines popups.text separately would
  // be ignored outright. (printbar already did this; the rest of the family now
  // agrees.)
  readonly property color fg: Commons.Color.popups.text

  // ---- Hero-data scale.
  //
  // meteobar is the family's one DATA hero: the condition glyph and the
  // temperature ARE the reading, not a brand mark, so they sit above the
  // identity scale every other panel uses (Style.font.display, 24). They were
  // hardcoded at 64 and 56 px, which ignored the user's font scale entirely —
  // a bar configured at 14pt kept a 64px hero. Deriving them from `display`
  // keeps the proportion and makes them scale with everything else.

  // ---- Freshness suffix tint, shared by the whole family. The timestamp is
  // ALWAYS dim ("when is this from" is information, not a warning); only the
  // "· stale (…)" suffix carries a muted warning tone, never full urgent.
  readonly property color freshnessWarn: panelColored ? lerpColor(Qt.darker(fg, 1.55), urgentColor, 0.4) : Qt.darker(fg, 1.55)

  readonly property int heroGlyphSize: Math.round(Style.font.display * 2.67)
  readonly property int heroValueSize: Math.round(Style.font.display * 2.33)
  readonly property color urgentColor: bar ? bar.urgent : Commons.Color.urgent
  readonly property string fontFam: bar ? bar.fontFamily : Style.font.family

  // ---- data ----------------------------------------------------------------
  readonly property var report: weather.report
  readonly property string errorMessage: weather.errorMessage
  property bool diagnosticsMode: false
  readonly property var lastAttemptAt: weather.lastAttemptAt
  readonly property string backendVersion: "Omarchy / curl (Chaz Weather 1.0.0)"
  property bool diagnosticsCopied: false
  property bool weatherCopied: false

  readonly property bool hasData: !!(report && report.current)
  readonly property var current: hasData ? report.current : null
  readonly property var hourlyEntries: (report && report.hourly) ? report.hourly : []
  readonly property var dailyEntries: (report && report.daily) ? report.daily : []
  readonly property string locationName: (report && report.location) ? String(report.location) : ""
  readonly property string tempUnit: (report && report.units && report.units.temperature) ? report.units.temperature : "°C"
  readonly property string windUnit: (report && report.units && report.units.wind_speed) ? report.units.wind_speed : "km/h"
  readonly property var cacheInfo: (report && report.cache) ? report.cache : null
  readonly property string updatedText: (cacheInfo && cacheInfo.fetched_at) ? timeLabel(cacheInfo.fetched_at, true) : ""
  readonly property bool stale: pluginStale || !!(cacheInfo && cacheInfo.stale)
  readonly property string staleReason: pluginStale ? "refresh failed"
    : ((cacheInfo && cacheInfo.stale_reason) ? String(cacheInfo.stale_reason) : "unknown")

  // Bar label pieces, read by BarWidget.qml.
  readonly property string barIcon: current ? String(current.icon)
    : (errorMessage !== "" ? "" : "󰖐")
  // The family's stale mark (nf-fa-pause), appended exactly the way the sibling
  // CLIs append theirs to the Waybar bar text: the reading keeps its own color
  // and staleness gets its own glyph, never a tint.
  readonly property string staleMark: stale ? "  " : ""
  readonly property string barText: (current ? barIcon + " " + Math.round(current.temperature) + "°" : barIcon) + staleMark

  // Overall min/max across the daily entries, for the per-day range bars.
  readonly property var tempRange: {
    var lo = Infinity, hi = -Infinity
    for (var i = 0; i < dailyEntries.length; i++) {
      lo = Math.min(lo, dailyEntries[i].temperature_min)
      hi = Math.max(hi, dailyEntries[i].temperature_max)
    }
    return { lo: lo, span: Math.max(1, hi - lo) }
  }

  // ---- settings ------------------------------------------------------------
  readonly property int refreshMinutes: Math.max(1, parseInt(setting("refreshMinutes", 15), 10) || 15)
  readonly property string unitsSetting: String(setting("units", "imperial")) === "imperial" ? "imperial" : "metric"
  readonly property string locationSetting: String(setting("location", "")).trim()
  readonly property string iconSetSetting: {
    var v = String(setting("iconSet", "nerd"))
    return ["nerd", "weather", "emoji", "fontawesome"].indexOf(v) >= 0 ? v : "nerd"
  }

  // Monochrome rendering: foreground / dimmed foreground only — no accent, no
  // urgent, no thermal ramp. Severity stays readable through text and glyphs,
  // and the structured JSON still carries it for anything scripting on top.
  readonly property string colorMode: {
    var v = String(setting("colorMode", "full"))
    return ["full", "none", "bar-only", "panel-only"].indexOf(v) >= 0 ? v : "full"
  }
  readonly property bool panelColored: colorMode === "full" || colorMode === "panel-only"
  // Exposed for the bar face, which in meteobar draws the condition glyph and
  // temperature in the plain bar foreground — there is no accent or ramp on it
  // to drop, so this currently gates nothing. It stays so the four states mean
  // the same thing here as in the sibling widgets, and so anything colored
  // added to the bar face later is gated from the start.
  readonly property bool barColored: colorMode === "full" || colorMode === "bar-only"

  // Refetch when any setting that changes the payload changes.
  readonly property string fetchKey: unitsSetting + "|" + locationSetting + "|" + iconSetSetting
  onFetchKeyChanged: Qt.callLater(refresh)

  // Open with fresh data. open/close/toggle shadow the Panel base so every
  // path — bar click, IPC, summon routing, outside-click dismiss — lands here.
  function openForecast() {
    diagnosticsMode = false
    root.controller.show()
    refresh()
  }

  function openDiagnostics() {
    diagnosticsMode = true
    root.controller.show()
    testDiagnostics()
  }

  function open() {
    openForecast()
  }

  function close() {
    root.controller.hide()
  }

  function toggle() {
    if (root.opened && !root.diagnosticsMode) root.close()
    else root.openForecast()
  }

  function toggleDiagnostics() {
    if (root.opened && root.diagnosticsMode) root.close()
    else root.openDiagnostics()
  }

  // The shell's base handler covers open/close/show/hide/toggle; this one adds
  // `refresh` so a keybind or a script can force a fetch without opening the
  // panel. Overriding means restating the five, so `manageIpc: false` above
  // turns the base one off and this is the only handler on the target.
  IpcHandler {
    target: root.ipcTarget

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): void { root.refresh() }
    function diagnostics(): void { root.openDiagnostics() }
  }

  // Entrance sweep for the daily range bars: each segment grows from its min
  // (cold) edge to its full extent over 200ms when the panel opens. Driven by
  // a single openProgress value from the open path — data refreshes while the
  // panel is open never re-trigger it, and idle stays static at 1. The fill
  // binds to openProgress directly (no Behavior on the animated property, so
  // there is no retargeting while the sweep runs).
  property real openProgress: 1

  onOpenedChanged: if (opened) openAnim.restart()

  NumberAnimation {
    id: openAnim
    target: root
    property: "openProgress"
    from: 0
    to: 1
    duration: Style.duration(200)
    easing.type: Easing.OutCubic
  }

  readonly property bool fetchBusy: weather.busy
  readonly property bool pluginStale: weather.stale && weather.errorMessage !== ""

  WeatherService {
    id: weather
    location: root.locationSetting
    units: root.unitsSetting
    iconSet: root.iconSetSetting
  }

  Timer {
    id: diagnosticsCopiedReset
    interval: 1500
    onTriggered: root.diagnosticsCopied = false
  }

  Timer {
    id: weatherCopiedReset
    interval: 1500
    onTriggered: root.weatherCopied = false
  }

  function diagnosticTime(value) {
    if (!value) return "Not yet"
    var d = value instanceof Date ? value : new Date(value)
    if (isNaN(d.getTime())) return "Unknown"
    return Qt.formatDateTime(d, "yyyy-MM-dd h:mm AP")
  }

  readonly property string diagnosticStatus: fetchBusy ? "Checking"
    : (errorMessage !== "" && hasData) ? "Cached / refresh failed"
    : errorMessage !== "" ? "Failed"
    : stale ? "Cached / stale"
    : hasData ? "Healthy"
    : "Waiting for data"

  readonly property color diagnosticStatusColor:
    (diagnosticStatus === "Healthy") ? fg
    : (diagnosticStatus === "Checking" || diagnosticStatus === "Waiting for data")
      ? Qt.darker(fg, 1.4) : urgentColor

  readonly property string locationMethod: locationSetting === ""
    ? "Automatic by public IP (ipinfo.io → ipwho.is)" : "Manual"

  readonly property string cacheState: !cacheInfo ? "No cache metadata"
    : stale ? "Stale (" + staleReason + ")" : "Fresh"

  readonly property var diagnosticRows: [
    { label: "Forecast source", value: "Open-Meteo" },
    { label: "Location method", value: locationMethod },
    { label: "Configured location", value: locationSetting === "" ? "Automatic" : locationSetting },
    { label: "Resolved location", value: locationName === "" ? "Unavailable" : locationName },
    { label: "Last check", value: diagnosticTime(lastAttemptAt) },
    { label: "Last success", value: cacheInfo && cacheInfo.fetched_at ? diagnosticTime(cacheInfo.fetched_at) : "Not yet" },
    { label: "Cache", value: cacheState },
    { label: "Units", value: unitsSetting === "imperial" ? "Imperial (°F, mph, in)" : "Metric (°C, km/h, mm)" },
    { label: "Refresh interval", value: refreshMinutes + " minutes" },
    { label: "Backend", value: backendVersion },
    { label: "Last error", value: errorMessage === "" ? "None" : errorMessage.replace(/\s+/g, " ") }
  ]

  function diagnosticReport() {
    var lines = ["Chaz Weather diagnostics", "Status: " + diagnosticStatus]
    for (var i = 0; i < diagnosticRows.length; i++) {
      lines.push(diagnosticRows[i].label + ": " + diagnosticRows[i].value)
    }
    lines.push("Privacy: no public IP, coordinates, raw response, paths, or environment data included")
    return lines.join("\n")
  }

  function copyDiagnostics() {
    Util.execArgv(["wl-copy", diagnosticReport()])
    diagnosticsCopied = true
    diagnosticsCopiedReset.restart()
  }

  function weatherSummary() {
    if (!hasData) return "Chaz Weather\nWeather data unavailable."

    var lines = ["Chaz Weather — " + (locationName || "Unknown location")]
    var currentDescription = current.description ? String(current.description) : "Current conditions"
    var currentLine = currentDescription + ", " + Math.round(current.temperature) + tempUnit
    if (current.feels_like !== undefined && current.feels_like !== null)
      currentLine += " (feels like " + Math.round(current.feels_like) + tempUnit + ")"
    lines.push(currentLine)

    var details = []
    if (current.wind_speed !== undefined && current.wind_speed !== null) {
      var wind = "Wind " + Math.round(current.wind_speed) + " " + windUnit
      if (current.wind_direction) wind += " " + current.wind_direction
      details.push(wind)
    }
    if (current.humidity_pct !== undefined && current.humidity_pct !== null)
      details.push("Humidity " + Math.round(current.humidity_pct) + "%")
    if (details.length > 0) lines.push(details.join(" · "))

    if (hourlyEntries.length > 0) {
      lines.push("", "Next " + hourlyEntries.length + " hours:")
      for (var i = 0; i < hourlyEntries.length; i++) {
        var hour = hourlyEntries[i]
        var hourLine = hourLabel(hour.time) + ": " + Math.round(hour.temperature) + tempUnit
        if (hour.description) hourLine += ", " + hour.description
        if (hour.precip_pct !== undefined && hour.precip_pct !== null && hour.precip_pct >= 10)
          hourLine += ", " + Math.round(hour.precip_pct) + "% precipitation"
        lines.push(hourLine)
      }
    }

    if (dailyEntries.length > 0) {
      lines.push("", "Next " + dailyEntries.length + " days:")
      for (var j = 0; j < dailyEntries.length; j++) {
        var day = dailyEntries[j]
        var dayLine = dayLabel(day.date) + ": "
        if (day.description) dayLine += day.description + ", "
        dayLine += Math.round(day.temperature_min) + "–" + Math.round(day.temperature_max) + tempUnit
        if (day.precip_pct !== undefined && day.precip_pct !== null && day.precip_pct >= 10)
          dayLine += ", " + Math.round(day.precip_pct) + "% precipitation"
        lines.push(dayLine)
      }
    }

    if (updatedText !== "") {
      var freshness = "Updated " + updatedText
      if (stale) freshness += " · stale (" + staleReason + ")"
      lines.push("", freshness)
    }
    return lines.join("\n")
  }

  function copyWeather() {
    if (!hasData) return
    Util.execArgv(["wl-copy", weatherSummary()])
    weatherCopied = true
    weatherCopiedReset.restart()
  }

  function testDiagnostics() { refresh() }
  function refresh() { weather.refresh() }

  // ---- formatting helpers ----------------------------------------------------
  function dayLabel(dateString, index) {
    if (index === 0) return "Today"
    var p = String(dateString).split("-")
    if (p.length !== 3) return String(dateString)
    var d = new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]))
    return Qt.formatDate(d, "ddd d")
  }

  function hourLabel(timeString) {
    return timeLabel(timeString, false)
  }

  function timeLabel(timeString, includeMinutes) {
    var value = String(timeString)
    var hour = Number(value.slice(11, 13))
    if (isNaN(hour)) return value
    var suffix = hour >= 12 ? "PM" : "AM"
    var displayHour = hour % 12
    if (displayHour === 0) displayHour = 12
    var minutes = includeMinutes ? ":" + value.slice(14, 16) : ""
    return displayHour + minutes + " " + suffix
  }

  function lerpColor(a, b, t) {
    return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t,
                   a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t)
  }

  // Palette.js preserves the original theme projection, including pywal
  // fallback. Keep the existing presentation and interpolation unchanged.
  readonly property var corePalette: (report && report.palette) ? report.palette : null

  // Coerce a "#rrggbb" string from the payload into a color for arithmetic.
  function toColor(value) { return Qt.darker(String(value), 1.0) }

  // Same rule as ramp_color() in the core: interpolate between the published
  // stops, clamping outside them. The stops carry their positions, so moving a
  // threshold in the core moves this ramp too.
  function rampColor(stops, pct) {
    if (!stops || stops.length === 0) return Qt.darker(fg, 1.55)
    var v = Number(pct)
    if (!isFinite(v) || v <= stops[0].pct) return toColor(stops[0].color)
    for (var i = 0; i + 1 < stops.length; i++) {
      var lo = stops[i], hi = stops[i + 1]
      if (v <= hi.pct) {
        var span = hi.pct - lo.pct
        var ratio = span <= 0 ? 1 : (v - lo.pct) / span
        return lerpColor(toColor(lo.color), toColor(hi.color), ratio)
      }
    }
    return toColor(stops[stops.length - 1].color)
  }

  // Precipitation probability severity, straight off the core's ramp.
  function precipColor(p) {
    if (!panelColored) return Qt.darker(fg, 1.55)
    if (corePalette && corePalette.precip_ramp) return rampColor(corePalette.precip_ramp, p || 0)
    // Fallback: a payload without a palette.
    var t = Math.max(0, Math.min(1, (Number(p) - 20) / 60.0))
    return lerpColor(Qt.darker(fg, 1.55), Commons.Color.accent, t)
  }

  // Theme-aware cold/heat anchors: fixed blue/red hues, but lightness taken
  // from the theme foreground (clamped to stay saturated), so the colors read
  // as light on dark themes and dark on light themes — never a fixed hex.
  function thermalColor(hue) {
    var lightness = Math.max(0.32, Math.min(0.72, fg.hslLightness))
    return Qt.hsla(hue, 0.55, lightness, 1)
  }
  // Monochrome keeps the min/max hierarchy through tone instead of hue:
  // the low end dims, the high end sits at full foreground.
  readonly property color coldColor: !panelColored ? Qt.darker(fg, 1.55)
    : (corePalette && corePalette.temp_cold ? toColor(corePalette.temp_cold) : thermalColor(0.58))
  readonly property color heatColor: !panelColored ? fg
    : (corePalette && corePalette.temp_warm ? toColor(corePalette.temp_warm) : thermalColor(0.02))

  // Position on the cold→heat scale, 0..1 clamped.
  function warmthColor(t) {
    if (!panelColored) return fg
    return lerpColor(coldColor, heatColor, Math.max(0, Math.min(1, t)))
  }

  // Refetch the moment NetworkManager reports full connectivity, so a slow
  // Wi-Fi join at boot or wake does not leave the bar empty until the next
  // scheduled refresh (Omarchy 4.6.0, #18083). Restarting the timer fetches at
  // once and counts the next scheduled refresh from there.
  readonly property bool online: Networking.connectivity === NetworkConnectivity.Full
  onOnlineChanged: if (online) refreshTimer.restart()

  Timer {
    id: refreshTimer
    interval: root.refreshMinutes * 60 * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(460))
    contentHeight: panel.fittedContentHeight(contentColumn.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) { if (t === "r") root.refresh() }

      Flickable {
        id: contentScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: contentColumn
          width: contentScroll.width
          spacing: Style.space(14)

          DiagnosticsView {
            width: parent.width
            visible: root.diagnosticsMode
            foreground: root.fg
            statusColor: root.diagnosticStatusColor
            fontFamily: root.fontFam
            status: root.diagnosticStatus
            rows: root.diagnosticRows
            testing: root.fetchBusy
            copied: root.diagnosticsCopied
            onTestRequested: root.testDiagnostics()
            onCopyRequested: root.copyDiagnostics()
          }

          Column {
            width: parent.width
            visible: !root.diagnosticsMode
            spacing: Style.space(14)

          // ---- Hero: big glyph + temperature left; location, condition, and
          //      stats stacked on the right.
          Item {
            width: parent.width
            height: Math.max(heroLeft.height, heroRight.height)
            visible: root.hasData

            Row {
              id: heroLeft
              anchors.left: parent.left
              anchors.leftMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(16)

              Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: Style.space(5)
                textFormat: Text.PlainText
                text: root.current ? root.current.icon : ""
                color: root.fg
                font.family: root.fontFam
                // The condition glyph is the reading itself, so it sits above
                // the identity scale — but derived from it, not hardcoded.
                font.pixelSize: root.heroGlyphSize
              }

              Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                  textFormat: Text.PlainText
                  id: tempBig
                  text: root.current ? String(Math.round(root.current.temperature)) : ""
                  color: root.fg
                  font.family: root.fontFam
                  // Hero temperature read-out; deliberately oversized.
                  font.pixelSize: root.heroValueSize
                  font.bold: true
                }
                Text {
                  textFormat: Text.PlainText
                  text: root.tempUnit
                  color: root.fg
                  font.family: root.fontFam
                  font.pixelSize: Style.font.display
                  anchors.top: tempBig.top
                  anchors.topMargin: Style.space(10)
                }
              }
            }

            Column {
              id: heroRight
              anchors.right: parent.right
              anchors.rightMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(10)
              // Bounded by what the hero glyph and temperature leave free: the
              // two blocks were anchored to opposite edges with nothing between
              // them, so a long resolved location ("Ciudad Autónoma de Buenos
              // Aires, AR") drew straight over the temperature.
              width: Math.max(0, parent.width - heroLeft.width - Style.space(16))

              // Left-aligned to the stats column below, like the first-party
              // weather panel: the pin then starts at the same x as FEELS
              // instead of floating with the text length. Anchoring to a
              // sibling is safe here — statsRow sizes itself from its own
              // children, so nothing depends back on this block.
              Item {
                anchors.left: statsRow.left
                anchors.right: parent.right
                height: Math.max(locationMark.implicitHeight, locationText.implicitHeight)
                visible: root.locationName !== ""

                Text {
                  textFormat: Text.PlainText
                  id: locationMark
                  text: ""  // nf-fa-map_marker
                  color: Qt.darker(root.fg, 1.4)
                  font.family: root.fontFam
                  font.pixelSize: Style.font.bodySmall
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  id: locationText
                  textFormat: Text.PlainText
                  text: root.locationName.toUpperCase()
                  color: Qt.darker(root.fg, 1.4)
                  font.family: root.fontFam
                  font.pixelSize: Style.font.bodySmall
                  font.letterSpacing: 1
                  // A long resolved name elides at the card edge instead of
                  // running under the temperature.
                  anchors.left: locationMark.right
                  anchors.leftMargin: Style.space(6)
                  anchors.right: parent.right
                  elide: Text.ElideRight
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              Text {
                anchors.left: statsRow.left
                visible: !!root.current
                textFormat: Text.PlainText
                text: root.current ? root.current.description : ""
                color: Qt.darker(root.fg, 1.4)
                font.family: root.fontFam
                font.pixelSize: Style.font.bodySmall
              }

              Row {
                id: statsRow
                anchors.right: parent.right
                visible: !!root.current
                spacing: Style.space(28)

                Column {
                  spacing: Style.space(5)
                  Text {
                    textFormat: Text.PlainText
                    text: "FEELS"
                    color: Qt.darker(root.fg, 1.55)
                    font.family: root.fontFam
                    font.pixelSize: Style.font.bodySmall
                    font.letterSpacing: 1
                  }
                  Text {
                    textFormat: Text.PlainText
                    text: (root.current && root.current.feels_like !== null && root.current.feels_like !== undefined)
                      ? Math.round(root.current.feels_like) + root.tempUnit : "—"
                    color: root.fg
                    font.family: root.fontFam
                    font.pixelSize: Style.font.title
                  }
                }

                Column {
                  spacing: Style.space(5)
                  Text {
                    textFormat: Text.PlainText
                    text: "WIND"
                    color: Qt.darker(root.fg, 1.55)
                    font.family: root.fontFam
                    font.pixelSize: Style.font.bodySmall
                    font.letterSpacing: 1
                  }
                  Text {
                    textFormat: Text.PlainText
                    text: (root.current && root.current.wind_speed !== null && root.current.wind_speed !== undefined)
                      ? Math.round(root.current.wind_speed) + " " + root.windUnit
                        + (root.current.wind_direction ? " " + root.current.wind_direction : "")
                      : "—"
                    color: root.fg
                    font.family: root.fontFam
                    font.pixelSize: Style.font.title
                  }
                }

                Column {
                  spacing: Style.space(5)
                  Text {
                    textFormat: Text.PlainText
                    text: "HUMID"
                    color: Qt.darker(root.fg, 1.55)
                    font.family: root.fontFam
                    font.pixelSize: Style.font.bodySmall
                    font.letterSpacing: 1
                  }
                  Text {
                    textFormat: Text.PlainText
                    text: (root.current && root.current.humidity_pct !== null && root.current.humidity_pct !== undefined)
                      ? Math.round(root.current.humidity_pct) + "%" : "—"
                    color: root.fg
                    font.family: root.fontFam
                    font.pixelSize: Style.font.title
                  }
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            visible: !root.hasData && root.errorMessage === ""
            text: "Fetching forecast…"
            color: Qt.darker(root.fg, 1.55)
            font.family: root.fontFam
            font.pixelSize: Style.font.bodySmall
            font.italic: true
          }

          // ---- Hourly strip: next ~12 hours, evenly distributed columns.
          PanelSeparator {
            visible: root.hourlyEntries.length > 0
            foreground: root.fg
          }

          PanelSectionHeader {
            visible: root.hourlyEntries.length > 0
            text: "NEXT " + root.hourlyEntries.length + " HOURS"
            foreground: root.fg
            fontFamily: root.fontFam
          }

          Item {
            visible: root.hourlyEntries.length > 0
            width: parent.width
            height: Style.space(66)

            Repeater {
              model: root.hourlyEntries

              Column {
                id: hourCell
                required property var modelData
                required property int index
                x: index * (parent.width / Math.max(1, root.hourlyEntries.length))
                width: parent.width / Math.max(1, root.hourlyEntries.length)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(4)

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: root.hourLabel(hourCell.modelData.time)
                  color: Qt.darker(root.fg, 1.55)
                  font.family: root.fontFam
                  font.pixelSize: Style.font.caption
                }
                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: hourCell.modelData.icon
                  color: root.fg
                  font.family: root.fontFam
                  font.pixelSize: Style.font.iconLarge
                }
                Text {
                  textFormat: Text.PlainText
                  anchors.horizontalCenter: parent.horizontalCenter
                  text: Math.round(hourCell.modelData.temperature) + "°"
                  color: root.fg
                  font.family: root.fontFam
                  font.pixelSize: Style.font.bodySmall
                }
                Text {
                  textFormat: Text.PlainText
                  anchors.horizontalCenter: parent.horizontalCenter
                  // Blank placeholder keeps every column the same height.
                  text: (hourCell.modelData.precip_pct !== null
                         && hourCell.modelData.precip_pct !== undefined
                         && hourCell.modelData.precip_pct >= 10)
                    ? hourCell.modelData.precip_pct + "%" : " "
                  color: root.precipColor(hourCell.modelData.precip_pct || 0)
                  font.family: root.fontFam
                  font.pixelSize: Style.font.caption
                }
              }
            }
          }

          // ---- Daily forecast: day, glyph, rain chance, min–max range bar.
          PanelSeparator {
            visible: root.dailyEntries.length > 0
            foreground: root.fg
          }

          PanelSectionHeader {
            visible: root.dailyEntries.length > 0
            text: "NEXT " + root.dailyEntries.length + " DAYS"
            foreground: root.fg
            fontFamily: root.fontFam
          }

          Column {
            visible: root.dailyEntries.length > 0
            width: parent.width
            spacing: Style.space(9)

            Repeater {
              model: root.dailyEntries

              Item {
                id: dayRow
                required property var modelData
                required property int index
                width: parent.width
                height: Style.space(20)

                readonly property int tempColW: Style.space(30)
                readonly property int barW: Style.space(104)
                readonly property int gap: Style.space(8)

                Text {
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(12)
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(58)
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: root.dayLabel(dayRow.modelData.date, dayRow.index).toUpperCase()
                  color: Qt.darker(root.fg, 1.4)
                  font.family: root.fontFam
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 1
                }

                Text {
                  x: Style.space(76)
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: dayRow.modelData.icon
                  color: root.fg
                  font.family: root.fontFam
                  font.pixelSize: Style.font.title
                }

                Text {
                  textFormat: Text.PlainText
                  x: Style.space(104)
                  anchors.verticalCenter: parent.verticalCenter
                  text: (dayRow.modelData.precip_pct !== null
                         && dayRow.modelData.precip_pct !== undefined
                         && dayRow.modelData.precip_pct >= 10)
                    ? "󰖗 " + dayRow.modelData.precip_pct + "%" : ""
                  color: root.precipColor(dayRow.modelData.precip_pct || 0)
                  font.family: root.fontFam
                  font.pixelSize: Style.font.caption
                }

                Text {
                  textFormat: Text.PlainText
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(12)
                  anchors.verticalCenter: parent.verticalCenter
                  width: dayRow.tempColW
                  horizontalAlignment: Text.AlignRight
                  text: Math.round(dayRow.modelData.temperature_max) + "°"
                  color: root.heatColor
                  font.family: root.fontFam
                  font.pixelSize: Style.font.body
                }

                // Min–max span within the week's overall range.
                Item {
                  id: rangeBar
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(12) + dayRow.tempColW + dayRow.gap
                  anchors.verticalCenter: parent.verticalCenter
                  width: dayRow.barW
                  height: Style.space(4)

                  Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.15)
                  }

                  Rectangle {
                    id: rangeFill
                    readonly property real loFrac: (dayRow.modelData.temperature_min - root.tempRange.lo) / root.tempRange.span
                    readonly property real hiFrac: (dayRow.modelData.temperature_max - root.tempRange.lo) / root.tempRange.span
                    readonly property real fullWidth: Math.max(Style.space(4), rangeBar.width * Math.max(0, Math.min(1, hiFrac) - Math.max(0, loFrac)))
                    // Anchored at the min edge; on open the segment grows from
                    // there toward its warm end (openProgress 0 → 1).
                    x: rangeBar.width * Math.max(0, Math.min(1, loFrac))
                    width: fullWidth * root.openProgress
                    height: parent.height
                    radius: height / 2

                    // Temperature currently reached by the painted edge,
                    // derived from the ACTUAL animated width rather than from
                    // openProgress. Without this the gradient always spans the
                    // final two colors, so a partial bar squeezes the whole
                    // ramp into it and the colors slide as it grows; deriving
                    // the end stop from the width keeps every point of the bar
                    // at its own temperature and merely uncovers the ramp.
                    readonly property real shownFrac: fullWidth > 0 ? width / fullWidth : 0
                    readonly property real shownHiFrac: loFrac + (hiFrac - loFrac) * Math.max(0, Math.min(1, shownFrac))

                    // Ends tinted to match the min/max read-outs: the bar runs
                    // from this day's cold end to its warm end on the shared
                    // week scale.
                    gradient: Gradient {
                      orientation: Gradient.Horizontal
                      GradientStop { position: 0; color: root.warmthColor(rangeFill.loFrac) }
                      GradientStop { position: 1; color: root.warmthColor(rangeFill.shownHiFrac) }
                    }
                  }
                }

                Text {
                  textFormat: Text.PlainText
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(12) + dayRow.tempColW + dayRow.gap + dayRow.barW + dayRow.gap
                  anchors.verticalCenter: parent.verticalCenter
                  width: dayRow.tempColW
                  horizontalAlignment: Text.AlignRight
                  text: Math.round(dayRow.modelData.temperature_min) + "°"
                  color: root.coldColor
                  font.family: root.fontFam
                  font.pixelSize: Style.font.bodySmall
                }
              }
            }
          }

          // ---- Footer: error (if any) and last fetch time.
          Item {
            visible: root.errorMessage !== ""
            width: parent.width
            implicitHeight: errorText.implicitHeight

            Text {
              id: errorText
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.rightMargin: 0
              wrapMode: Text.Wrap
              textFormat: Text.PlainText
              text: root.errorMessage
              color: root.panelColored ? root.urgentColor : root.fg
              font.family: root.fontFam
              font.pixelSize: Style.font.bodySmall
            }
          }

          // ---- Freshness footer: when the data is from, plus an inline
          //      refresh. The button requests the same refresh as the bar's
          //      middle-click, so a stale panel
          //      can be corrected without closing it, and it is disabled while
          //      a fetch is already in flight so clicks cannot queue up. The
          //      rule and the row are always shown: the button has to stay
          //      reachable exactly when there is no timestamp to print yet.
          PanelSeparator {
            foreground: root.fg
          }

          Item {
            width: parent.width
            implicitHeight: Math.max(footerLabel.implicitHeight, footerActions.implicitHeight)

            Row {
              id: footerLabel
              anchors.left: parent.left
              anchors.right: footerActions.left
              anchors.rightMargin: Style.spacing.sm
              anchors.verticalCenter: parent.verticalCenter
              spacing: 0

              Text {
                textFormat: Text.PlainText
                text: root.updatedText !== "" ? "󰅐  Updated " + root.updatedText : ""
                color: Qt.darker(root.fg, 1.55)
                font.family: root.fontFam
                font.pixelSize: Style.font.caption
              }

              Text {
                visible: text !== ""
                textFormat: Text.PlainText
                text: root.stale ? " · stale (" + root.staleReason + ")" : ""
                color: root.freshnessWarn
                font.family: root.fontFam
                font.pixelSize: Style.font.caption
              }
            }

            Row {
              id: footerActions
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)

              PanelActionButton {
                iconText: root.weatherCopied ? "󰄬" : "󰆏"
                tooltipText: root.weatherCopied ? "Copied" : "Copy weather forecast"
                foreground: Qt.darker(root.fg, 1.55)
                hoverColor: root.fg
                fontFamily: root.fontFam
                fontSize: Style.font.caption
                size: Style.space(20)
                enabled: root.hasData
                onClicked: root.copyWeather()
              }

              PanelActionButton {
                id: refreshButton
                // nf-md-refresh (U+F0450). Written literally: a JS "\\u" escape takes
                // exactly FOUR hex digits, so "\\uf0450" is U+F045 followed by a "0".
                iconText: "󰑐"
                tooltipText: "Refresh now"
                foreground: Qt.darker(root.fg, 1.55)
                hoverColor: root.fg
                fontFamily: root.fontFam
                fontSize: Style.font.caption
                size: Style.space(20)
                enabled: !root.fetchBusy
                onClicked: root.refresh()
              }
            }
          }
          }
        }
      }
    }
  }
}
