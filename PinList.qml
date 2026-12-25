import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// The panel's content: a header with the Automatic switch, then one row per
// access point, then the programs to pin for. One cursor serves mouse and
// keyboard: -1 is the switch, `programsStop` the programs.
PanelKeyCatcher {
  id: root

  required property var pins
  required property var strings
  required property QtObject bar

  property int cursor: -1
  property bool cursorActive: false
  // The row unfolded into the duration choice, and the highlighted choice.
  property string chooser: ""
  property int choice: 0
  property string renaming: ""

  // With Wi-Fi down, a network still pinned is the likely cause: its access
  // point went away. Those get an Unpin, so the panel is always a way back.
  readonly property var stranded: pins.status.stranded
  readonly property bool strandedMode: stranded.length > 0 && !pins.busy
  readonly property bool hasRows: pins.rows.length > 0 && !strandedMode
  readonly property int rowCount: strandedMode ? stranded.length : pins.rows.length

  // The programs to pin for are a page of their own, with a way back on top.
  property bool programsOpen: false
  readonly property bool typing: programField.activeFocus || waitField.activeFocus
  readonly property int waitStop: programsStop + 1 + pins.programs.apps.length
  readonly property int programsStop: 1000 // one more for each program, then the wait
  readonly property var stops: {
    var list = hasRows && !programsOpen ? [-1] : []
    if (!programsOpen) for (var i = 0; i < rowCount; i++) list.push(i)
    list.push(programsStop)
    if (programsOpen) for (var j = 0; j < pins.programs.apps.length; j++) list.push(programsStop + 1 + j)
    if (programsOpen) list.push(waitStop)
    return list
  }

  readonly property color foreground: bar.foreground
  readonly property string family: bar.fontFamily

  implicitHeight: column.implicitHeight
  blocked: renaming !== "" || typing

  Binding { target: root.pins; property: "paused"; value: root.chooser !== "" || root.renaming !== "" }

  Binding { target: root.pins; property: "showPrograms"; value: root.programsOpen && root.pins.active }

  // Out of the way for the next time the panel opens.
  function reset() {
    chooser = ""
    renaming = ""
    programsOpen = false
    cursor = stops[0]
    cursorActive = false
  }

  function point(index) {
    cursorActive = true
    cursor = index
  }

  function toggleChooser(bssid) {
    if (pins.busy) return
    choice = 0
    chooser = chooser === bssid ? "" : bssid
  }

  function pinFor(bssid, seconds) {
    chooser = ""
    pins.pin(bssid, seconds)
  }

  // Leaving Automatic means committing to the access point in use, once the
  // user has said for how long.
  function toggleAutomatic() {
    if (pins.busy || !hasRows) return
    if (pins.pinned !== "") {
      chooser = ""
      pins.unpin("")
      return
    }
    for (var i = 0; i < pins.rows.length; i++) {
      if (!pins.rows[i].current) continue
      point(i)
      if (chooser !== pins.rows[i].bssid) toggleChooser(pins.rows[i].bssid)
      return
    }
  }

  function finishRename(save, text) {
    if (renaming === "") return
    if (save) pins.rename(renaming, text)
    renaming = ""
    forceActiveFocus()
  }

  function togglePrograms() {
    chooser = ""
    programsOpen = !programsOpen
    cursor = programsStop
    if (programsOpen && pins.programs.apps.length === 0) Qt.callLater(programField.forceActiveFocus)
  }

  // One step back, for Esc: false when there is nothing left but closing.
  function back() {
    if (chooser !== "") chooser = ""
    else if (programsOpen) togglePrograms()
    else return false
    return true
  }

  onStopsChanged: {
    if (cursorActive && stops.indexOf(cursor) >= 0) return
    cursor = !cursorActive ? stops[0] : cursor > programsStop ? stops[stops.length - 1] : programsOpen ? programsStop : cursor < 0 ? stops[0] : Math.max(stops[0], rowCount - 1)
  }

  function showBand(band) {
    chooser = ""
    pins.showBand(band)
  }

  // All comes first, then the bands from high to low.
  function stepBand(delta) {
    if (pins.bands.length < 2) return
    var choices = [""].concat(pins.bands)
    var next = choices.indexOf(pins.band) + delta
    if (next >= 0 && next < choices.length) showBand(choices[next])
  }

  onMoveRequested: function(dx, dy) {
    // Sideways picks a time while that choice is open, and a band otherwise.
    if (dx !== 0 && programsOpen) {
      if (dx < 0) back()
      return
    }
    if (dx !== 0 && chooser === "") {
      stepBand(dx)
      return
    }
    if (!cursorActive) {
      cursorActive = true
      return
    }
    if (dy !== 0) {
      chooser = ""
      cursor = stops[Math.max(0, Math.min(stops.length - 1, stops.indexOf(cursor) + dy))]
    } else if (chooser !== "") {
      choice = Math.max(0, Math.min(Model.durations.length - 1, choice + dx))
    }
  }

  onActivateRequested: {
    if (!cursorActive) return
    if (chooser !== "") pinFor(chooser, Model.durations[choice])
    else if (cursor === programsStop) togglePrograms()
    else if (cursor === waitStop) waitField.forceActiveFocus()
    else if (cursor > programsStop) return
    else if (cursor < 0) toggleAutomatic()
    else if (strandedMode) pins.unpin(stranded[cursor].uuid)
    else if (pins.rows[cursor]) toggleChooser(pins.rows[cursor].bssid)
  }

  onDeleteRequested: {
    var program = pins.programs.apps[cursor - programsStop - 1]
    if (cursorActive && programsOpen && program) pins.editProgram("remove", program.name)
  }

  onTextKey: function(text) {
    if (text.toLowerCase() === "r") pins.scan()
    else if (text.toLowerCase() === "n" && cursorActive && hasRows && !programsOpen && pins.rows[cursor]) {
      chooser = ""
      renaming = pins.rows[cursor].bssid
    }
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  Column {
    id: column
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    spacing: Style.space(12)

    Item {
      visible: !root.programsOpen
      width: parent.width
      implicitHeight: Math.max(titles.implicitHeight, controls.implicitHeight)

      Column {
        id: titles
        anchors.left: parent.left
        anchors.right: controls.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        Label {
          width: parent.width
          text: root.strings.t("title")
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }
        Label {
          width: parent.width
          text: root.pins.rows.length === 0 ? root.strings.t(root.pins.status.ssid ? "noneSeen" : "notConnected")
            : root.pins.pinned === "" ? Model.fill(root.strings.t("roaming"), root.pins.status.ssid)
            : root.pins.status.ssid
          color: Qt.darker(root.foreground, 1.4)
          font.pixelSize: Style.font.bodySmall
        }
      }

      Row {
        id: controls
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(6)

        PanelActionButton {
          anchors.verticalCenter: parent.verticalCenter
          visible: root.pins.status.ssid !== ""
          iconText: "󰑐"
          tooltipText: root.strings.t(root.pins.pinned === "" ? "scan" : "scanPinned")
          foreground: root.foreground
          fontFamily: root.family
          enabled: !root.pins.busy
          onClicked: root.pins.scan()
        }

        PanelSectionHeader {
          id: automaticLabel
          visible: root.hasRows
          anchors.verticalCenter: parent.verticalCenter
          text: root.strings.t("automatic")
          foreground: root.foreground
          fontFamily: root.family
        }

        ToggleSwitch {
          id: automatic
          visible: root.hasRows
          anchors.verticalCenter: parent.verticalCenter
          trackHeight: Math.round(automaticLabel.font.pixelSize * 1.4)
          cursorPad: Style.space(3)
          checked: root.pins.pinned === ""
          busy: root.pins.busy
          hasCursor: root.cursorActive && root.cursor < 0
          foreground: root.foreground
          onHovered: function(on) { if (on) root.point(-1) }
          onToggled: root.toggleAutomatic()

          PanelToolTip {
            visible: automatic.containsMouse
            text: root.strings.t(root.pins.pinned === "" ? "pinCurrent" : "unpinTooltip")
            fontFamily: root.family
          }
        }
      }
    }

    Label {
      visible: root.pins.failed
      width: parent.width
      text: root.pins.failure || root.strings.t("failed")
      color: root.bar.urgent
      font.pixelSize: Style.font.bodySmall
      wrapMode: Text.Wrap
      elide: Text.ElideNone
    }

    PanelSeparator {
      visible: (root.hasRows || root.strandedMode) && !root.programsOpen
      foreground: root.foreground
    }

    Row {
      id: bandRow
      visible: root.hasRows && !root.programsOpen && root.pins.bands.length > 1
      width: parent.width
      spacing: Style.space(4)

      Repeater {
        model: [""].concat(root.pins.bands)

        delegate: Button {
          required property var modelData
          width: (bandRow.width - bandRow.spacing * root.pins.bands.length) / (root.pins.bands.length + 1)
          text: modelData === "" ? root.strings.t("allBands") : Model.bandLabel(modelData, Commons.I18n.formatNumber)
          fontSize: Style.font.bodySmall
          foreground: root.foreground
          fontFamily: root.family
          horizontalPadding: Style.space(2)
          bordered: true
          selected: root.pins.band === modelData
          onClicked: root.showBand(modelData)
        }
      }
    }

    Column {
      width: parent.width
      spacing: Style.space(6)
      visible: (root.hasRows || root.strandedMode) && !root.programsOpen

      // Counted rather than fed the array, so a poll updates rows in place
      // instead of rebuilding them under the pointer.
      Repeater {
        model: root.strandedMode ? 0 : root.pins.rows.length
        delegate: ApRow { width: parent.width }
      }
      Repeater {
        model: root.strandedMode ? root.stranded.length : 0
        delegate: StrandedRow { width: parent.width }
      }
    }

    PanelSeparator {
      visible: !root.programsOpen
      foreground: root.foreground
    }

    CursorSurface {
      width: parent.width
      implicitHeight: programsTitle.implicitHeight + Style.spacing.rowPaddingX
      foreground: root.foreground
      hasCursor: root.cursorActive && root.cursor === root.programsStop

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onContainsMouseChanged: if (containsMouse) root.point(root.programsStop)
        onClicked: root.togglePrograms()
      }

      Label {
        id: backArrow
        visible: root.programsOpen
        anchors.left: parent.left
        anchors.leftMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        text: Commons.I18n.rightToLeft ? "󰅂" : "󰅁"
      }
      Label {
        id: programsTitle
        anchors.left: root.programsOpen ? backArrow.right : parent.left
        anchors.leftMargin: root.programsOpen ? Style.space(6) : Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        text: root.strings.t(root.programsOpen ? "back" : "programs")
      }
      Label {
        anchors.left: programsTitle.right
        anchors.leftMargin: Style.space(12)
        anchors.right: root.programsOpen ? parent.right : programsArrow.left
        anchors.rightMargin: root.programsOpen ? Style.space(10) : Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignRight
        text: root.programsOpen ? "Esc" : root.pins.programs.apps.map(function(app) { return app.name }).join(", ") || root.strings.t("programsOff")
        color: Qt.darker(root.foreground, 1.4)
        font.pixelSize: Style.font.bodySmall
      }
      Label {
        id: programsArrow
        visible: !root.programsOpen
        anchors.right: parent.right
        anchors.rightMargin: Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        text: Commons.I18n.rightToLeft ? "󰅁" : "󰅂"
      }
    }

    Column {
      visible: root.programsOpen
      width: parent.width
      spacing: Style.space(6)

      Label {
        width: parent.width
        text: root.strings.t("programs")
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Label {
        width: parent.width
        text: root.strings.t("programsHint")
        color: Qt.darker(root.foreground, 1.4)
        font.pixelSize: Style.font.caption
        wrapMode: Text.Wrap
        elide: Text.ElideNone
      }

      Repeater {
        model: root.pins.programs.apps.length
        delegate: ProgramRow { width: parent.width }
      }

      Item {
        width: parent.width
        implicitHeight: programField.implicitHeight

        TextField {
          id: programField
          anchors.left: parent.left
          anchors.right: addButton.left
          anchors.rightMargin: Style.space(6)
          maximumLength: 64
          placeholderText: root.strings.t("programPlaceholder")
          font.pixelSize: Style.font.bodySmall
          foreground: root.foreground
          verticalPadding: Style.spacing.controlPaddingY
          onVisibleChanged: if (!visible) text = ""
          onAccepted: {
            root.pins.editProgram("add", text)
            text = ""
          }
          // Out of the field first, unless nothing was typed.
          Keys.onEscapePressed: {
            root.forceActiveFocus()
            if (text === "") root.back()
          }
        }

        Button {
          id: addButton
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: root.strings.t("programAdd")
          fontSize: Style.font.bodySmall
          foreground: root.foreground
          fontFamily: root.family
          bordered: true
          onClicked: programField.accepted()
        }
      }

      Label {
        visible: suggestions.visible
        text: root.strings.t("programsOpenNow")
        color: Qt.darker(root.foreground, 1.4)
        font.pixelSize: Style.font.caption
      }

      Flow {
        id: suggestions
        visible: root.pins.programs.open.length > 0
        width: parent.width
        spacing: Style.space(4)

        Repeater {
          model: root.pins.programs.open.slice(0, 8)

          delegate: Button {
            required property var modelData
            text: modelData
            fontSize: Style.font.bodySmall
            foreground: root.foreground
            fontFamily: root.family
            bordered: true
            onClicked: root.pins.editProgram("add", modelData)
          }
        }
      }

      CursorSurface {
        width: parent.width
        implicitHeight: waitField.implicitHeight + Style.space(6)
        foreground: root.foreground
        hasCursor: root.cursorActive && root.cursor === root.waitStop && !waitField.activeFocus

        HoverHandler { onHoveredChanged: if (hovered) root.point(root.waitStop) }

        Label {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(10)
          anchors.right: waitField.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          text: root.strings.t("wait")
        }

        // Saved on Enter and on leaving the field; Esc puts the old value back.
        TextField {
          id: waitField
          function show() { text = String(root.pins.programs.wait) }

          anchors.right: waitUnit.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(64)
          horizontalAlignment: Text.AlignRight
          maximumLength: 5
          validator: IntValidator { bottom: 0; top: 86400 }
          font.pixelSize: Style.font.bodySmall
          foreground: root.foreground
          verticalPadding: Style.spacing.controlPaddingY
          Component.onCompleted: show()
          onAccepted: root.forceActiveFocus()
          Keys.onEscapePressed: {
            show()
            root.forceActiveFocus()
          }
          onActiveFocusChanged: {
            if (activeFocus) selectAll()
            else if (!acceptableInput) show()
            else if (Number(text) !== root.pins.programs.wait) root.pins.setWait(Number(text))
          }

          Connections {
            target: root.pins
            function onProgramsChanged() { if (!waitField.activeFocus) waitField.show() }
          }
        }

        Label {
          id: waitUnit
          anchors.right: parent.right
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          text: root.strings.t("waitUnit")
          color: Qt.darker(root.foreground, 1.4)
          font.pixelSize: Style.font.bodySmall
        }
      }
    }
  }

  // Click or Enter unfolds the duration choice; the pencil or `n` edits the
  // name. The pinned row offers the choice again, which moves its timer.
  component ApRow: CursorSurface {
    id: row
    required property int index
    readonly property var ap: root.pins.rows[index] || ({ bssid: "", freq: "", channel: "", signal: 0, current: false, pinned: false })
    readonly property bool isCursor: root.cursorActive && root.cursor === index
    readonly property bool open: root.chooser !== "" && root.chooser === ap.bssid
    readonly property bool editing: root.renaming !== "" && root.renaming === ap.bssid

    hasCursor: isCursor && !open
    current: ap.pinned
    foreground: root.foreground
    clip: true
    implicitHeight: body.height + (open ? choices.implicitHeight + Style.space(8) : 0)
    Behavior on implicitHeight {
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }

    MouseArea {
      id: mouse
      anchors.fill: body
      hoverEnabled: true
      enabled: !row.editing
      cursorShape: Qt.PointingHandCursor
      onContainsMouseChanged: if (containsMouse) root.point(row.index)
      onClicked: root.toggleChooser(row.ap.bssid)
    }

    Item {
      id: body
      width: parent.width
      height: Math.max(info.implicitHeight, actions.implicitHeight) + Style.spacing.rowPaddingX

      Label {
        id: icon
        anchors.left: parent.left
        anchors.leftMargin: Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(18)
        horizontalAlignment: Text.AlignHCenter
        text: row.ap.pinned ? "󰐃" : Model.signalIcon(row.ap.signal)
        font.pixelSize: Style.font.title
      }

      Column {
        id: info
        anchors.left: icon.right
        anchors.leftMargin: Style.space(10)
        anchors.right: actions.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(1)

        Label {
          visible: !row.editing
          width: parent.width
          text: Model.displayName(row.ap.bssid, root.pins.names)
        }

        // Enter saves, Esc cancels; an empty name goes back to the MAC.
        TextField {
          id: field
          visible: row.editing
          width: parent.width
          maximumLength: 100
          placeholderText: root.strings.t("namePlaceholder")
          font.pixelSize: Style.font.bodySmall
          foreground: root.foreground
          horizontalPadding: Style.spacing.controlGap
          verticalPadding: Style.spacing.controlPaddingY
          onAccepted: root.finishRename(true, text)
          Keys.onEscapePressed: root.finishRename(false, "")
          onVisibleChanged: {
            if (!visible || !row.editing) return
            text = Model.apName(row.ap.bssid, root.pins.names)
            Qt.callLater(forceActiveFocus)
          }
        }

        Label {
          width: parent.width
          text: Model.rowDetail(row.ap, root.pins.pending, root.pins.remaining, root.pins.names, root.strings.t, Commons.I18n.formatNumber, root.pins.status.app)
          color: row.ap.pinned || row.ap.current ? root.foreground : Qt.darker(root.foreground, 1.5)
          font.pixelSize: Style.font.caption
        }
      }

      Row {
        id: actions
        anchors.right: parent.right
        anchors.rightMargin: Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(6)

        Label {
          anchors.verticalCenter: parent.verticalCenter
          text: Commons.I18n.formatNumber(row.ap.signal) + "%"
          color: Qt.darker(root.foreground, 1.4)
          font.pixelSize: Style.font.caption
        }

        PanelActionButton {
          visible: !row.editing
          anchors.verticalCenter: parent.verticalCenter
          iconText: "󰏫"
          tooltipText: root.strings.t("rename")
          foreground: root.foreground
          fontFamily: root.family
          opacity: row.isCursor ? 1 : 0.45
          onHovered: function(on) { if (on) root.point(row.index) }
          onClicked: {
            root.chooser = ""
            root.renaming = row.ap.bssid
          }
        }
      }
    }

    Row {
      id: choices
      visible: row.open
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: body.bottom
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(4)

      Repeater {
        model: Model.durations

        delegate: Button {
          required property var modelData
          required property int index
          width: (choices.width - choices.spacing * (Model.durations.length - 1)) / Model.durations.length
          text: Model.durationLabel(modelData, Commons.I18n.formatNumber)
          tooltipText: Model.durationTooltip(modelData, root.strings.t, Commons.I18n.formatNumber)
          fontSize: Style.font.bodySmall
          foreground: root.foreground
          fontFamily: root.family
          horizontalPadding: Style.space(2)
          bordered: true
          hasCursor: row.open && root.choice === index
          onHovered: function(on) { if (on) root.choice = index }
          onClicked: root.pinFor(row.ap.bssid, modelData)
        }
      }
    }
  }

  component ProgramRow: CursorSurface {
    id: programRow
    required property int index
    readonly property var program: root.pins.programs.apps[index] || ({ name: "", running: false })

    hasCursor: root.cursorActive && root.cursor === root.programsStop + 1 + index
    foreground: root.foreground
    implicitHeight: removeButton.implicitHeight + Style.space(4)

    HoverHandler { onHoveredChanged: if (hovered) root.point(root.programsStop + 1 + programRow.index) }

    Label {
      anchors.left: parent.left
      anchors.leftMargin: Style.space(10)
      anchors.right: programState.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      text: programRow.program.name
    }
    Label {
      id: programState
      anchors.right: removeButton.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      text: root.strings.t(programRow.program.running ? "programRunning" : "programNotRunning")
      color: programRow.program.running ? root.foreground : Qt.darker(root.foreground, 1.5)
      font.pixelSize: Style.font.caption
    }
    PanelActionButton {
      id: removeButton
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      iconText: "󰅖"
      tooltipText: root.strings.t("programRemove")
      foreground: root.foreground
      fontFamily: root.family
      onClicked: root.pins.editProgram("remove", programRow.program.name)
    }
  }

  component StrandedRow: CursorSurface {
    id: strandedRow
    required property int index
    readonly property var entry: root.stranded[index] || ({ uuid: "", bssid: "", ssid: "" })

    hasCursor: root.cursorActive && root.cursor === index
    foreground: root.foreground
    implicitHeight: Math.max(notice.implicitHeight, unpinButton.implicitHeight) + Style.spacing.rowPaddingX

    HoverHandler { onHoveredChanged: if (hovered) root.point(strandedRow.index) }

    Column {
      id: notice
      anchors.left: parent.left
      anchors.leftMargin: Style.space(10)
      anchors.right: unpinButton.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(1)

      Label {
        width: parent.width
        text: Model.fill(root.strings.t("stranded"), strandedRow.entry.ssid, Model.displayName(strandedRow.entry.bssid, root.pins.names))
      }
      Label {
        width: parent.width
        text: root.strings.t("strandedHint")
        color: root.bar.urgent
        font.pixelSize: Style.font.caption
        wrapMode: Text.Wrap
        elide: Text.ElideNone
      }
    }

    Button {
      id: unpinButton
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      text: root.strings.t("unpin")
      fontSize: Style.font.bodySmall
      foreground: root.foreground
      fontFamily: root.family
      bordered: true
      onClicked: root.pins.unpin(strandedRow.entry.uuid)
    }
  }
}
