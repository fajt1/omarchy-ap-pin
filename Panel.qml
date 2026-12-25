import QtQuick
import Quickshell.Networking
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Bar icon plus the panel that opens from it.
Panel {
  id: root
  moduleName: "fajt.ap-pin"
  ipcTarget: "fajt.ap-pin"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Changes when Wi-Fi drops, reconnects or switches network, whoever did it.
  readonly property string connectionKey: {
    var devices = Networking.devices ? Networking.devices.values : []
    return devices.filter(function(device) { return device && device.type === DeviceType.Wifi })
      .map(function(device) { return device.name + (device.connected ? "+" : "-") }).join() + Networking.wifiEnabled
  }
  onConnectionKeyChanged: settle.restart()

  onOpenedChanged: if (!opened && panel.loadedContent) panel.loadedContent.reset()

  Commons.Translations { id: catalog; directory: Qt.resolvedUrl("i18n") }

  ApPins {
    id: apPins
    active: root.opened
  }

  Timer {
    id: settle
    interval: 1500
    onTriggered: apPins.refresh()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: apPins.pinned === "" ? " " : "󰐃"
    tooltipText: Model.pinnedSummary(apPins.pinned, apPins.names, apPins.remaining, catalog.t, Commons.I18n.formatNumber) || catalog.t("barAutomatic")
    onPressed: root.toggle()
  }

  // Laid over the button rather than given to it as its icon, which the bar
  // would shrink to 12 pixels: too small for a pin and waves in one.
  PinWave {
    anchors.centerIn: button
    visible: apPins.pinned === ""
    iconSize: Math.round(Style.bar.iconSize * 1.25)
    color: button.foreground
    scale: button.pressScale
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PinList {
      anchors.fill: parent
      pins: apPins
      strings: catalog
      bar: root.bar
      onCloseRequested: if (!back()) root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
    }
  }
}
