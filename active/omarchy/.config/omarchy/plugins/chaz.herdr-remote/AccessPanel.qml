import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Column {
  id: panel
  required property var widget
  required property var labels
  readonly property var info: widget.details
  readonly property string mode: widget.sshState
  readonly property color ink: Commons.Color.popups.text
  spacing: Style.spacing.xxl

  component Plain: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.Wrap
  }

  component Detail: Row {
    id: detail
    required property string label
    required property string value
    width: parent.width
    spacing: Style.spacing.lg
    Plain {
      width: Math.round(detail.width * 0.41)
      text: detail.label
      opacity: 0.73
    }
    Plain {
      width: detail.width - detail.spacing - Math.round(detail.width * 0.41)
      text: detail.value || "—"
      horizontalAlignment: Text.AlignRight
      wrapMode: Text.WrapAnywhere
    }
  }

  Row {
    width: parent.width
    spacing: Style.spacing.md
    Plain {
      width: parent.width - statusLabel.width - parent.spacing
      font.pixelSize: Style.font.heading
      font.bold: true
      text: panel.labels.t("title")
    }
    Plain {
      id: statusLabel
      anchors.verticalCenter: parent.verticalCenter
      text: panel.labels.t(panel.mode)
      font.bold: true
      color: panel.mode === "off" ? panel.ink : panel.widget.openPort ? Commons.Color.urgent : Commons.Color.warning
    }
  }

  PanelSeparator { foreground: panel.ink }
  Column {
    width: parent.width
    spacing: Style.spacing.md
    Detail { label: panel.labels.t("host"); value: panel.info.host || "" }
    Detail { label: panel.labels.t("user"); value: panel.info.user || "" }
    Detail { label: panel.labels.t("address"); value: panel.info.address || "" }
    Detail { label: panel.labels.t("interface"); value: panel.info["interface"] || "" }
    Detail { label: panel.labels.t("subnet"); value: panel.info.subnet || "" }
    Detail {
      label: panel.labels.t("listeners")
      value: !Array.isArray(panel.info.listeners) ? "" : panel.info.listeners.length
        ? panel.info.listeners.join("\n") : panel.labels.t("none")
    }
    Detail {
      label: panel.labels.t("bootLabel")
      value: panel.info.boot === "enabled" ? panel.labels.t("yes")
        : panel.info.boot === "disabled" ? panel.labels.t("no")
        : panel.info.boot === "enabled-runtime" ? panel.labels.t("runtime") : ""
    }
  }

  PanelSeparator { foreground: panel.ink }
  Column {
    width: parent.width
    spacing: Style.spacing.sm
    Detail {
      label: panel.labels.t("awake")
      value: typeof panel.info.awake === "boolean" ? panel.labels.t(panel.info.awake ? "yes" : "no") : ""
    }
    Plain {
      width: parent.width
      text: panel.labels.t("reminder")
      font.bold: true
      color: Commons.Color.accent
    }
    Plain {
      width: parent.width
      text: panel.labels.t("lock")
      font.pixelSize: Style.font.bodySmall
      opacity: 0.8
    }
  }

  PanelSeparator { foreground: panel.ink }
  Plain {
    width: parent.width
    text: panel.widget.busy ? panel.labels.t("busy")
      : panel.mode === "off" && !panel.widget.canStart ? panel.labels.t("noLan")
      : panel.labels.t("effect." + panel.mode)
    font.pixelSize: Style.font.bodySmall
  }

  Row {
    width: parent.width
    spacing: Style.spacing.lg
    Button {
      id: networkButton
      height: refreshButton.implicitHeight
      text: panel.labels.t("network")
      bordered: true
      onClicked: {
        panel.widget.close()
        Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omarchy.network", "{}"])
      }
    }
    Button {
      id: refreshButton
      iconText: "󰑐"
      tooltipText: panel.labels.t("refresh")
      bordered: true
      onClicked: panel.widget.refresh()
    }
    Button {
      objectName: "sshAction"
      height: refreshButton.implicitHeight
      width: parent.width - networkButton.width - refreshButton.width - 2 * parent.spacing
      enabled: !panel.widget.busy && !panel.widget.checking && (panel.widget.canStart || panel.widget.canStop)
      visible: panel.mode === "off" || panel.widget.canStop
      opacity: enabled ? 1 : 0.55
      selected: true
      text: panel.labels.t(panel.mode === "boot" ? "disable" : panel.mode === "mixed" ? "stopTemp"
                           : panel.widget.canStop ? "stop" : "start")
      onClicked: panel.widget.requestChange()
    }
  }
}
