# Access Point Pin

An [Omarchy](https://omarchy.org) bar widget that pins your Wi-Fi to one access point.

If your network has several access points, NetworkManager regularly scans in the background for a better one: every
five minutes on a good signal, more often on a weak one. Those scans can show up as lag spikes in game streaming
(Moonlight) or calls ([measurements](#does-it-help)). While a connection is locked to one access point, NetworkManager neither scans in the background
nor roams. This widget turns that lock on and off.

<img src="docs/list.png" width="400" alt="The list of access points, with one pinned"> <img src="docs/programs.png" width="400" alt="The programs to pin for">

**Does your stream stutter for several seconds, about every five minutes?** Background scans could be the cause, and
pinning could be the fix. See [how to check](#is-this-your-problem).

## Features

- **Pin** to any access point of your network, until you unpin it or for 1 to 6 hours.
- **Pin while a program runs.** List programs such as `moonlight`: the access point in use is pinned when one starts,
  and unpinned 30 seconds after the last one closes. You can change the wait.
- **Filter** the list by band, and **name** your access points.
- **A way back.** If a pinned access point disappears, the panel offers to unpin it.

It is separate from Omarchy's own network widget and changes nothing in it.

## Does it help?

It did on the laptop it was made on. Two 20-minute recordings during one Moonlight session, on the same access point
(6 GHz, about -51 dBm), pinging the router five times a second:

| | Pinned | Not pinned |
|---|---|---|
| Background scans | 0 | 3 |
| Average ping | 3.8 ms | 5.7 ms |
| Pings over 50 ms | 15 | 117 |
| Pings over 100 ms | 0 | 49 |
| Worst ping | 82 ms | 378 ms |
| Pings sent | about 6,000 | about 6,000 |

The scans came just over five minutes apart and took 17 seconds each. Nearly all of the extra lag fell inside them:

| Not pinned | During scans | Rest of the time |
|---|---|---|
| Average ping | 48.7 ms | 3.8 ms |
| Pings over 100 ms | 47 of 255 | 2 of 5,716 |

The stream stuttered badly around the scans and felt smooth while pinned. The worst single ping came between scans, so
pinning doesn't remove every spike.

This is one run of each, on one laptop, Wi-Fi card (Qualcomm QCC2072, `ath12k`) and network. Other cards may scan
faster or handle it better.

### Is this your problem?

Run this while you stream, without pinning, and leave it for 15 minutes:

    iw event -t | grep --line-buffered scan | while read -r line; do echo "$(date +%T) $line"; done

If your stutters come at the times it prints "scan started", pinning is worth a try. If they don't, the cause is
something else and pinning is unlikely to help. Keep network panels closed meanwhile, as opening one can start a scan.

## Requirements

Omarchy with NetworkManager and wpa_supplicant (its default). It uses `nmcli`, `busctl`, `iw`, `jq`, `hyprctl`, `flock`
and `ps`, needs no root access, and makes no internet requests. Made and tested on Omarchy 4.6.2 with one Wi-Fi card, a
Qualcomm QCC2072 (`ath12k`). NetworkManager notes that locking to an access point depends on the driver, so reports
from other cards are welcome.

## Install

Plugins run unsandboxed inside the Omarchy shell, so look through the code first.

    omarchy plugin add https://github.com/fajt1/omarchy-ap-pin.git --enable

To remove it, unpin first (a pin is part of the network's saved settings and outlives the plugin), then:

    omarchy plugin remove fajt.ap-pin

Your names and program list stay behind; see [Files it keeps](#files-it-keeps) to delete them.

## Use

The bar icon is a pin with Wi-Fi waves while you roam, and a plain pin while pinned. Hover to see what it is pinned to
and for how long. Click an access point and choose a time to pin it; turn on **Automatic** to unpin.

| Key | |
|---|---|
| `j` `k` or arrows | move |
| Enter | open, confirm |
| `h` `l` or arrows | choose a band, or a time once an access point is open |
| `n` | name the access point |
| `x` | remove a program from the list |
| `r` | scan |
| Esc | go back, then close |

## Good to know

- Pinning and unpinning reconnect Wi-Fi. The plugin scans first, while still connected, so the connection drops for
  about a second and the whole change takes about 20. Without a fresh scan the drop can be 10 to 20 seconds.
- That scan can cause some lag itself, so pin before a stream, not during it. With **Pin while running**, wait for the
  "Wi-Fi pinned" notification.
- While pinned, you stay on that access point even if you walk away from it. If it goes down, Wi-Fi stays down until
  you unpin.
- Pinning by hand clears a band chosen in Omarchy's network panel, and unpinning doesn't restore it.
- Opening Omarchy's own network panel scans, pinned or not. This panel scans when opened only if you aren't pinned.
- While programs are listed, the widget looks at the process list every five seconds.

## Command line

`bin/ap-pin` does the work, and can be used by hand. Run `bin/ap-pin help` for all commands.

    bin/ap-pin status
    bin/ap-pin pin aa:bb:cc:dd:ee:ff --for 3h
    bin/ap-pin auto                                # unpin
    bin/ap-pin auto --uuid <uuid>                  # unpin a network that isn't connected

## Files it keeps

In `~/.config/omarchy/network/`: `ap-names.json` (names), `ap-pin-apps` (programs, one process name per line) and
`ap-pin-wait` (seconds). In `~/.local/state/omarchy/`: `network-ap-*`.

## Development

`Panel.qml` is the bar icon and popup, `PinList.qml` the popup's content, `PinWave.qml` the icon, `ApPins.qml` state
and commands, and `Model.js` pure helpers. Strings are in `i18n/`; translations are welcome.

    node test/model-test.js
    bash test/script-test.sh       # uses a fake network, never the real one

After editing, run `omarchy restart shell`: a plugin reload may keep running the old code.

## License

MIT. Parts are based on [Omarchy](https://github.com/omacom/omarchy), also MIT.
