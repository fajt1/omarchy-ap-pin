import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "Model.js" as Model

// State and commands for access point pinning; no visuals. Everything goes
// through bin/ap-pin, which locks the NetworkManager profile to one BSSID.
Item {
  id: root

  // The panel is open: keep the list fresh.
  property bool active: false
  // The user is mid-choice or mid-rename: hold the rows still.
  property bool paused: false

  property var status: Model.parseStatus("")
  // The BSSID being pinned, or "auto" while unpinning. Shown at once, and
  // dropped once the status after the command is in.
  property string pending: ""
  property bool settling: false
  property bool refreshQueued: false
  property bool failed: false
  property string failure: ""
  property real now: Date.now() / 1000

  readonly property string script: decodeURIComponent(String(Qt.resolvedUrl("bin/ap-pin")).replace("file://", ""))
  readonly property var names: Model.parseNames(namesFile.text)
  readonly property bool busy: pending !== ""
  readonly property string pinned: pending === "auto" ? "" : (pending || status.pinned)
  readonly property real remaining: status.expires > 0 && pinned === status.pinned ? Math.max(0, status.expires - now) : -1
  readonly property var rows: Model.sortRows(status.aps, status.current, pinned, 8, band)

  // The band to list, or "" for all. The choice is remembered, but only
  // counts on a network that has that band.
  property string chosenBand: ""
  readonly property var bands: Model.bandsOf(status.aps)
  readonly property string band: bands.length > 1 && bands.indexOf(chosenBand) >= 0 ? chosenBand : ""

  // Programs to pin for, and whether the panel is showing them.
  property var programs: Model.parseApps("")
  property bool showPrograms: false
  property bool following: false

  function refreshPrograms() {
    if (!programsProc.running) programsProc.running = true
  }

  function editProgram(action, name) {
    if (name.trim() !== "") changeSetting(["app", action, name])
  }

  function setWait(seconds) {
    changeSetting(["wait", String(seconds)])
  }

  function changeSetting(args) {
    if (programEditProc.running) return
    failed = false
    programEditProc.command = ["bash", script].concat(args)
    programEditProc.running = true
  }

  function refresh() {
    if (statusProc.running) refreshQueued = true
    else statusProc.running = true
  }

  function updateStatus(raw) {
    var next = Model.parseStatus(raw)
    // A pin reconnects, and halfway through there is no Wi-Fi to report. Keep
    // the last good list rather than empty the panel.
    if ((busy || watchProc.running) && !settling && next.aps.length === 0) return
    if (paused && !settling) return
    status = next
    now = Date.now() / 1000
    if (settling) {
      settling = false
      pending = ""
    }
  }

  // A real scan, the kind pinning exists to avoid: only on request, or when
  // the panel opens unpinned.
  function scan() {
    if (!scanProc.running && !busy) scanProc.running = true
  }

  function act(args, target) {
    if (busy) return
    failed = false
    pending = target
    actionProc.command = ["bash", script].concat(args)
    actionProc.running = true
  }

  // seconds 0 pins until unpinned. Pinning the pinned access point again only
  // moves its timer, without reconnecting.
  function pin(bssid, seconds) {
    act(["pin", bssid].concat(seconds > 0 ? ["--for", Math.ceil(seconds / 60) + "m"] : []), bssid)
  }

  function unpin(uuid) {
    act(uuid ? ["auto", "--uuid", uuid] : ["auto"], "auto")
  }

  function showBand(next) {
    chosenBand = next
    bandFile.setText(next + "\n")
  }

  function rename(bssid, name) {
    if (nameProc.running) return
    nameProc.command = ["bash", script, "name", bssid, name]
    nameProc.running = true
  }

  onActiveChanged: {
    if (!active) return
    failed = false
    bandFile.reload()
    refresh()
    refreshPrograms()
    if (status.pinned === "") scan()
  }
  onShowProgramsChanged: if (showPrograms) refreshPrograms()
  onPausedChanged: if (!paused) refresh()

  // systemd timers made with systemd-run don't survive a reboot; this ends a
  // timed pin that ran out meanwhile, or schedules its timer again.
  Component.onCompleted: {
    syncProc.running = true
    refreshPrograms()
  }

  Process {
    id: statusProc
    command: ["bash", root.script, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateStatus(text)
    }
    onExited: {
      if (!root.refreshQueued) return
      root.refreshQueued = false
      Qt.callLater(root.refresh)
    }
  }

  Process {
    id: scanProc
    command: ["bash", root.script, "scan"]
    onExited: root.refresh()
  }

  Process {
    id: syncProc
    command: ["bash", root.script, "sync"]
    onExited: root.refresh()
  }

  Process {
    id: programsProc
    command: ["bash", root.script, "apps"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.programs = Model.parseApps(text)
    }
  }

  Process {
    id: programEditProc
    stderr: StdioCollector { id: programEditError; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.failure = String(programEditError.text || "").trim().replace(/^Error: /, "")
        root.failed = true
      }
      root.refreshPrograms()
    }
  }

  // Pins when a listed program starts and unpins after it ends. Looks at the
  // process list only; it reaches for NetworkManager when there is work to do.
  Process {
    id: watchProc
    command: ["bash", root.script, "watch"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.following = text.indexOf("held") >= 0
        if (text.indexOf("changed") >= 0) Qt.callLater(root.refresh)
      }
    }
  }

  // Once at startup too, to finish what a restart interrupted.
  Timer {
    interval: 5000
    repeat: root.programs.apps.length > 0 || root.following
    running: true
    triggeredOnStart: true
    onRepeatChanged: if (repeat) restart()
    onTriggered: if (!root.busy && !watchProc.running) watchProc.running = true
  }

  Process {
    id: nameProc
    // The file may not have existed when the watcher started.
    onExited: namesFile.reread()
  }

  Process {
    id: actionProc
    stderr: StdioCollector { id: actionError; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.failure = String(actionError.text || "").trim().split("\n").pop().replace(/^Error: /, "")
        root.failed = true
      }
      root.settling = true
      root.refresh()
    }
  }

  WatchedFile {
    id: namesFile
    path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/omarchy/network/ap-names.json"
  }

  FileView {
    id: bandFile
    path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/network-ap-band"
    printErrors: false
    onLoaded: root.chosenBand = text().trim()
  }

  // Counts a timed pin down for the bar's tooltip, and ends it if the systemd
  // timer didn't. Only runs during a timed pin.
  Timer {
    interval: 15000
    repeat: true
    running: root.status.expires > 0
    onTriggered: {
      root.now = Date.now() / 1000
      if (root.now >= root.status.expires + 5 && !root.busy && !syncProc.running) syncProc.running = true
    }
  }

  // Reads NetworkManager's cache only; never starts a scan.
  Timer {
    interval: 4000
    repeat: true
    running: root.active
    onTriggered: {
      root.refresh()
      if (root.showPrograms) root.refreshPrograms()
    }
  }
}
