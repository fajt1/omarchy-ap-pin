// Run: node test/model-test.js
"use strict"
const assert = require("assert")
const m = require("../Model.js")
const en = require("../i18n/en.json")
const tr = key => { assert.ok(key in en, "missing string " + key); return en[key] }

const A = "aa:bb:cc:00:00:01", B = "aa:bb:cc:00:00:02", C = "aa:bb:cc:00:00:03"
const s = m.parseStatus([
  "ssid\tHome:Net", "uuid\tU1", "current\t" + A.toUpperCase(), "pinned\t", "expires\t",
  `ap\t${A}\t5180\t36\t72\t*`, `ap\t${B}\t2437\t6\t80\t`, "ap\tnot-a-mac\t2437\t6\t80\t", `ap\t${C}\t6375\t85\t40\t`, ""
].join("\n"))
const names = m.parseNames(`{"${A.toUpperCase()}":" Den ","bad":"x","${B}":5,"${C}":""}`)

const tests = {
  "reads the status": () => {
    assert.deepStrictEqual([s.ssid, s.uuid, s.current, s.pinned, s.expires], ["Home:Net", "U1", A, "", 0])
    assert.deepStrictEqual(s.aps.map(a => a.bssid), [A, B, C])
    assert.deepStrictEqual(s.aps[0], { bssid: A, freq: "5180", channel: "36", signal: 72, inUse: true })
    assert.strictEqual(m.parseStatus("").aps.length, 0)
  },
  "reads expiry and stranded networks": () => {
    const t = m.parseStatus(`expires\t1767000000\nstranded\tU2\t${C}\tCafe\tWifi`)
    assert.strictEqual(t.expires, 1767000000)
    assert.deepStrictEqual(t.stranded, [{ uuid: "U2", bssid: C, ssid: "Cafe\tWifi" }])
  },
  "ignores junk in the names file": () => {
    assert.deepStrictEqual({ ...names }, { [A]: "Den" })
    for (const junk of ["not json", "[1,2]", "null", ""]) assert.deepStrictEqual(Object.keys(m.parseNames(junk)), [])
    assert.strictEqual(m.parseNames(JSON.stringify({ [A]: "x".repeat(5000) }))[A].length, 100)
    assert.strictEqual(m.displayName(A, names), "Den")
    assert.strictEqual(m.displayName(B, names), B)
  },
  "sorts pinned, current, then signal": () => {
    assert.deepStrictEqual(m.sortRows(s.aps, s.current, "").map(r => r.bssid), [A, B, C])
    assert.deepStrictEqual(m.sortRows(s.aps, s.current, C).map(r => r.bssid), [C, A, B])
    assert.strictEqual(m.sortRows(s.aps, s.current, "", 2).length, 2)
  },
  "filters by band, keeping the pinned one and the one in use": () => {
    assert.deepStrictEqual(m.bandsOf(s.aps), ["6", "5", "2.4"])
    assert.deepStrictEqual(m.bandsOf([]), [])
    assert.deepStrictEqual(m.sortRows(s.aps, A, "", 8, "2.4").map(r => r.bssid), [A, B])
    assert.deepStrictEqual(m.sortRows(s.aps, A, C, 8, "2.4").map(r => r.bssid), [C, A, B])
    assert.deepStrictEqual(m.sortRows(s.aps, A, "", 8, "5").map(r => r.bssid), [A])
    assert.deepStrictEqual(["2.4", "5", ""].map(b => m.bandLabel(b)), ["2.4 GHz", "5 GHz", ""])
  },
  "describes a row": () => {
    const [a, b, c] = m.sortRows(s.aps, s.current, "")
    assert.strictEqual(m.rowDetail(a, "", -1, names, tr), `Connected · 5 GHz · ch 36 · ${A}`)
    assert.strictEqual(m.rowDetail(b, "", -1, names, tr), "2.4 GHz · ch 6")
    assert.strictEqual(m.rowDetail(c, C, -1, names, tr), en.pinning + " · 6 GHz · ch 85")
    assert.strictEqual(m.rowStatus({ pinned: true }, "", 9660, tr), "Pinned · 2h 41m left")
    assert.strictEqual(m.rowStatus({ pinned: true }, "", -1, tr), "Pinned")
  },
  "reads the programs": () => {
    assert.deepStrictEqual(m.parseApps("wait\t45\napp\tmoonlight\t1\napp\tsteam\t\nopen\tfoot\n\n"),
      { wait: 45, apps: [{ name: "moonlight", running: true }, { name: "steam", running: false }], open: ["foot"] })
    assert.strictEqual(m.parseApps("").wait, 30)
    assert.strictEqual(m.parseApps("wait\t0").wait, 0)
    assert.strictEqual(m.parseStatus("app\tmoonlight").app, "moonlight")
    assert.strictEqual(m.rowStatus({ pinned: true }, "", -1, tr, undefined, "$& app"), "Pinned while $& app runs")
  },
  "formats durations": () => {
    assert.deepStrictEqual([10800, 9601, 2700, 30, 0].map(x => m.formatRemaining(x)), ["3h", "2h 41m", "45m", "<1m", "0m"])
    assert.deepStrictEqual(m.durations.map(x => m.durationLabel(x)), ["∞", "1h", "2h", "3h", "4h", "6h"])
    assert.ok(m.durationTooltip(10800, tr).includes("3h"))
    assert.strictEqual(m.durationTooltip(0, tr), en.pinForever)
  },
  "summarises the pin": () => {
    assert.strictEqual(m.pinnedSummary(A, names, 3600, tr), "Pinned to Den · 1h left")
    assert.strictEqual(m.pinnedSummary(B, names, -1, tr), "Pinned to " + B)
    assert.strictEqual(m.pinnedSummary("", names, 1, tr), "")
  },
  "names are filled in literally": () => {
    assert.strictEqual(m.fill("%1 is pinned to %2", "$& %2", "<b>x</b>"), "$& %2 is pinned to <b>x</b>")
  },
  "every string the QML asks for exists": () => {
    const fs = require("fs"), path = require("path"), dir = path.join(__dirname, "..")
    for (const f of fs.readdirSync(dir).filter(f => f.endsWith(".qml")))
      for (const call of fs.readFileSync(path.join(dir, f), "utf8").matchAll(/(?:strings|catalog)\.t\(([^)]*)\)/g))
        for (const key of call[1].replace(/=== ""/g, "").matchAll(/"(\w+)"/g)) tr(key[1])
  }
}
let failures = 0
for (const [name, fn] of Object.entries(tests)) {
  try { fn(); console.log("ok   " + name) } catch (e) { failures++; console.log("FAIL " + name + "\n     " + e.message) }
}
console.log(failures ? failures + " test(s) failed" : "all tests passed")
process.exit(failures ? 1 : 0)
