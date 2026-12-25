// Pure helpers, so Node can test them. `tr(key)` looks a string up in i18n/,
// `fmt(value, decimals)` writes a number the way the user's language does.

function formatter(fmt) {
  return typeof fmt === "function" ? fmt : function(v, d) { return d === undefined ? String(v) : Number(v).toFixed(d) }
}

function normalizeBssid(value) {
  return String(value || "").trim().toLowerCase()
}

function isValidBssid(value) {
  return /^[0-9a-f]{2}(:[0-9a-f]{2}){5}$/.test(normalizeBssid(value))
}

// Reads the tab-separated records of `ap-pin status` (see the script's header).
function parseStatus(raw) {
  var status = { ssid: "", uuid: "", current: "", pinned: "", expires: 0, app: "", aps: [], stranded: [] }
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    if (!lines[i]) continue
    var f = lines[i].split("\t")
    var key = f[0]
    if (key === "ssid") status.ssid = f.slice(1).join("\t")
    else if (key === "uuid") status.uuid = f[1] || ""
    else if (key === "current") status.current = normalizeBssid(f[1])
    else if (key === "pinned") status.pinned = normalizeBssid(f[1])
    else if (key === "expires") status.expires = parseInt(f[1], 10) > 0 ? parseInt(f[1], 10) : 0
    else if (key === "app") status.app = f[1] || ""
    else if (key === "ap" && isValidBssid(f[1])) {
      var signal = parseInt(f[4], 10)
      status.aps.push({
        bssid: normalizeBssid(f[1]),
        freq: f[2] || "",
        channel: f[3] || "",
        signal: isFinite(signal) ? signal : 0,
        inUse: f[5] === "*"
      })
    } else if (key === "stranded" && isValidBssid(f[2])) {
      status.stranded.push({ uuid: f[1] || "", bssid: normalizeBssid(f[2]), ssid: f.slice(3).join("\t") })
    }
  }
  return status
}

// The names file is user-editable, so anything but an object of strings is
// ignored rather than trusted.
function parseNames(text) {
  var names = Object.create(null)
  var parsed
  try { parsed = JSON.parse(String(text || "") || "{}") } catch (e) { return names }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return names
  for (var key in parsed) {
    var value = parsed[key]
    if (typeof value === "string" && value.trim() !== "" && isValidBssid(key)) names[normalizeBssid(key)] = value.trim().slice(0, 100)
  }
  return names
}

function apName(bssid, names) {
  var key = normalizeBssid(bssid)
  return Object.prototype.hasOwnProperty.call(names || {}, key) ? names[key] : ""
}

function displayName(bssid, names) {
  return apName(bssid, names) || normalizeBssid(bssid)
}

// Reads `ap-pin apps`: the wait before unpinning, the listed programs, and others that have a window open.
function parseApps(raw) {
  var result = { wait: 30, apps: [], open: [] }
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var f = lines[i].split("\t")
    if (!f[1]) continue
    if (f[0] === "wait") result.wait = parseInt(f[1], 10) || 0
    else if (f[0] === "app") result.apps.push({ name: f[1], running: f[2] === "1" })
    else if (f[0] === "open") result.open.push(f[1])
  }
  return result
}

// Pinned first, then the one in use, then by signal. `limit` keeps a big mesh
// from pushing the panel off-screen; the first two always survive it. `band`
// keeps one band, but never hides the pinned one or the one in use.
function sortRows(aps, current, pinned, limit, band) {
  var cur = normalizeBssid(current)
  var pin = normalizeBssid(pinned)
  var rows = (aps || []).map(function(ap) {
    return {
      bssid: ap.bssid,
      freq: ap.freq,
      channel: ap.channel,
      signal: ap.signal,
      current: ap.bssid === cur || !!ap.inUse,
      pinned: pin !== "" && ap.bssid === pin
    }
  })
  if (band) rows = rows.filter(function(row) { return row.pinned || row.current || bandOf(row.freq) === band })
  rows.sort(function(a, b) {
    if (a.pinned !== b.pinned) return a.pinned ? -1 : 1
    if (a.current !== b.current) return a.current ? -1 : 1
    if (b.signal !== a.signal) return b.signal - a.signal
    return a.bssid < b.bssid ? -1 : a.bssid > b.bssid ? 1 : 0
  })
  return limit > 0 ? rows.slice(0, limit) : rows
}

// "2.4", "5", "6" (or "60"): the band a frequency belongs to.
function bandOf(mhz) {
  var v = parseFloat(mhz)
  if (!v) return ""
  return v < 2500 ? "2.4" : v < 5925 ? "5" : v < 7125 ? "6" : String(Math.round(v / 1000))
}

// The bands these access points use, highest first.
function bandsOf(aps) {
  var bands = []
  for (var i = 0; i < (aps || []).length; i++) {
    var band = bandOf(aps[i].freq)
    if (band !== "" && bands.indexOf(band) < 0) bands.push(band)
  }
  return bands.sort(function(a, b) { return b - a })
}

function bandLabel(band, fmt) {
  return band === "" ? "" : formatter(fmt)(Number(band), band === "2.4" ? 1 : 0) + " GHz"
}

function rowStatus(row, pending, remaining, tr, fmt, app) {
  if (!row) return ""
  if (pending && pending === row.bssid) return tr("pinning")
  if (row.pinned && app) return fill(tr("pinnedWhile"), app)
  if (row.pinned) return remaining > 0 ? tr("pinnedFor").replace("%1", formatRemaining(remaining, fmt)) : tr("pinned")
  return row.current ? tr("connected") : ""
}

// The line under an access point's name: status, band, channel, and the MAC when it has a name.
function rowDetail(row, pending, remaining, names, tr, fmt, app) {
  if (!row) return ""
  var parts = [rowStatus(row, pending, remaining, tr, fmt, app)]
  parts.push(bandLabel(bandOf(row.freq), fmt))
  if (row.channel) parts.push(tr("channel").replace("%1", formatter(fmt)(parseInt(row.channel, 10) || row.channel)))
  // Last, as the part that can best be cut off.
  if (apName(row.bssid, names) !== "") parts.push(row.bssid)
  return parts.filter(function(part) { return part !== "" }).join(" · ")
}

// "2h 41m", "45m", "<1m". Rounded up so it never says 0m while time is left.
function formatRemaining(seconds, fmt) {
  var f = formatter(fmt)
  var s = Number(seconds)
  if (!isFinite(s) || s <= 0) return f(0) + "m"
  if (s < 60) return "<" + f(1) + "m"
  var minutes = Math.ceil(s / 60)
  var h = Math.floor(minutes / 60)
  var m = minutes % 60
  if (h === 0) return f(m) + "m"
  return f(h) + "h" + (m === 0 ? "" : " " + f(m) + "m")
}

// Choices offered when pinning, in seconds; 0 means until unpinned.
var durations = [0, 3600, 7200, 10800, 14400, 21600]

function durationLabel(seconds, fmt) {
  return seconds ? formatRemaining(seconds, fmt) : "∞"
}

function durationTooltip(seconds, tr, fmt) {
  return seconds ? tr("pinFor").replace("%1", formatRemaining(seconds, fmt)) : tr("pinForever")
}

// Replacement text goes through a function: a name may hold "$&" or "%2".
function fill(template, first, second) {
  return template.replace(/%[12]/g, function(slot) { return slot === "%1" ? first : second })
}

function pinnedSummary(pinned, names, remaining, tr, fmt) {
  if (!pinned) return ""
  var name = displayName(pinned, names)
  return remaining > 0 ? fill(tr("pinnedToFor"), name, formatRemaining(remaining, fmt)) : fill(tr("pinnedTo"), name)
}

function signalIcon(strength) {
  var icons = ["󰤯", "󰤟", "󰤢", "󰤥", "󰤨"]
  return icons[strength >= 60 ? 4 : strength >= 50 ? 3 : strength >= 40 ? 2 : strength >= 15 ? 1 : 0]
}

if (typeof module !== "undefined") {
  module.exports = {
    normalizeBssid, isValidBssid, parseStatus, parseApps, parseNames, apName, displayName, sortRows, bandOf, bandsOf, bandLabel,
    rowStatus, rowDetail, formatRemaining, durations, durationLabel, durationTooltip, fill, pinnedSummary, signalIcon
  }
}
