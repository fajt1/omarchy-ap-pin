#!/bin/bash
# Exercises bin/ap-pin against fake nmcli / systemd-run / systemctl.
# Nothing here touches the real network. Run: bash test/script-test.sh

set -uo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SCRIPT=$HERE/../bin/ap-pin
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

FAKE=$WORK/fake
mkdir -p "$FAKE/bin" "$FAKE/profiles"
export FAKE
export OMARCHY_AP_STATE_DIR=$WORK/state
export OMARCHY_AP_NAMES_FILE=$WORK/config/ap-names.json
export OMARCHY_AP_WAIT_FILE=$WORK/config/ap-pin-wait
export OMARCHY_AP_APPS_FILE=$WORK/config/ap-pin-apps
export PATH=$FAKE/bin:$PATH

failures=0
pass() { printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n%s\n' "$1" "${2:-}"; failures=$((failures + 1)); }
check() { if eval "$2"; then pass "$1"; else fail "$1" "${3:-}"; fi; }

cat >"$FAKE/bin/nmcli" <<'EOF'
#!/bin/bash
echo "nmcli $*" >>"$FAKE/log"
if [[ $1 == radio ]]; then cat "$FAKE/radio"; exit 0; fi
if [[ $1 == device && $3 == rescan ]]; then date +%s%N >"$FAKE/lastscan"; exit 0; fi
get() { cat "$FAKE/profiles/$1/$2" 2>/dev/null; }
if [[ $1 == -e && $3 == -g ]]; then
  fields=$4; shift 4
  case "$fields $*" in
    "DEVICE,TYPE,STATE device status") cat "$FAKE/device-status" ;;
    "UUID,DEVICE connection show --active") cat "$FAKE/active" ;;
    "UUID connection show --active") cut -d: -f1 "$FAKE/active" ;;
    "UUID,TYPE connection show")
      for d in "$FAKE"/profiles/*/; do u=$(basename "$d"); echo "$u:802-11-wireless"; done ;;
    *" connection show uuid "*) [[ -d $FAKE/profiles/${@: -1} ]] || exit 10; [[ ! -e $FAKE/nm-down ]] || exit 8; get "${@: -1}" "$fields" ;;
    *) exit 10 ;;
  esac
  exit 0
fi
if [[ $1 == -t && $2 == -f ]]; then
  cat "$FAKE/aplist"
  exit 0
fi
if [[ $1 == connection && $2 == modify ]]; then
  [[ ! -e $FAKE/fail-modify ]] || exit 1
  uuid=$4; shift 4
  while (($# >= 2)); do printf '%s' "$2" >"$FAKE/profiles/$uuid/$1"; shift 2; done
  exit 0
fi
if [[ $1 == connection && $2 == up ]]; then
  uuid=$4
  if [[ -e $FAKE/fail-up-$(get "$uuid" 802-11-wireless.bssid) ]]; then exit 4; fi
  exit 0
fi
exit 11
EOF

cat >"$FAKE/bin/systemd-run" <<'EOF'
#!/bin/bash
echo "systemd-run $*" >>"$FAKE/log"
touch "$FAKE/timer-active"
EOF
cat >"$FAKE/bin/systemctl" <<'EOF'
#!/bin/bash
echo "systemctl $*" >>"$FAKE/log"
case "$*" in
  *stop*) rm -f "$FAKE/timer-active" ;;
  *is-active*) [[ -e $FAKE/timer-active ]] ;;
esac
EOF
cat >"$FAKE/bin/omarchy-notification-send" <<'EOF'
#!/bin/bash
echo "notify $*" >>"$FAKE/log"
EOF
cat >"$FAKE/bin/iw" <<'EOF'
#!/bin/bash
exit 1
EOF
cat >"$FAKE/bin/ps" <<'EOF'
#!/bin/bash
cat "$FAKE/procs" 2>/dev/null
EOF
cat >"$FAKE/bin/hyprctl" <<'EOF'
#!/bin/bash
exit 1
EOF
cat >"$FAKE/bin/busctl" <<'EOF'
#!/bin/bash
case "$*" in
  *GetDeviceByIpIface*) echo 'o "/dev/1"' ;;
  *LastScan*) echo "x $(cat "$FAKE/lastscan")" ;;
esac
EOF
echo 1 >"$FAKE/lastscan"
chmod +x "$FAKE"/bin/*

U=11111111-2222-3333-4444-555555555555
reset() {
  rm -rf "$FAKE/profiles" "$OMARCHY_AP_STATE_DIR" "$FAKE"/fail-* "$FAKE/nm-down" "$FAKE/timer-active"
  : >"$FAKE/log"
  mkdir -p "$FAKE/profiles/$U"
  printf 'Home:Net' >"$FAKE/profiles/$U/802-11-wireless.ssid"
  printf '' >"$FAKE/profiles/$U/802-11-wireless.bssid"
  printf 'a' >"$FAKE/profiles/$U/802-11-wireless.band"
  echo enabled >"$FAKE/radio"
  echo "wlan0:wifi:connected" >"$FAKE/device-status"
  echo "$U:wlan0" >"$FAKE/active"
  # Terse nmcli output: ':' and '\' inside fields are escaped. SSID "Home:Net".
  cat >"$FAKE/aplist" <<'EOL'
*:AA\:BB\:CC\:00\:00\:01:5180 MHz:36:72:Home\:Net
 :AA\:BB\:CC\:00\:00\:02:2437 MHz:6:80:Home\:Net
 :AA\:BB\:CC\:00\:00\:03:5500 MHz:100:40:Home\:Net
 :DE\:AD\:BE\:EF\:00\:01:5180 MHz:36:90:Neighbour
EOL
}

# --- status -----------------------------------------------------------------
reset
out=$(bash "$SCRIPT" status)
check "status reports the profile ssid with a ':' in it" '[[ $(grep -P "^ssid\t" <<<"$out") == $'"'"'ssid\tHome:Net'"'"' ]]' "$out"
check "status lists only this network's APs" '[[ $(grep -c "^ap" <<<"$out") == 3 ]]' "$out"
check "status unescapes and lowercases BSSIDs" 'grep -qP "^ap\taa:bb:cc:00:00:02\t2437\t6\t80\t$" <<<"$out"' "$out"
check "status marks the AP in use as current" 'grep -qP "^current\taa:bb:cc:00:00:01$" <<<"$out"' "$out"
check "status reports no pin" 'grep -qP "^pinned\t$" <<<"$out"' "$out"
check "status never asks nmcli to rescan" '! grep -q "wifi list" "$FAKE/log" || grep "wifi list" "$FAKE/log" | grep -q -- "--rescan no"' "$(cat "$FAKE/log")"

# --- pin (permanent) --------------------------------------------------------
reset
bash "$SCRIPT" pin AA:BB:CC:00:00:02
check "pin exits 0" '[[ $? == 0 ]]'
check "pin writes the BSSID lock" '[[ $(cat "$FAKE/profiles/$U/802-11-wireless.bssid") == aa:bb:cc:00:00:02 ]]'
check "pin clears a band pin" '[[ -z $(cat "$FAKE/profiles/$U/802-11-wireless.band") ]]'
check "pin reconnects" 'grep -q "connection up uuid $U" "$FAKE/log"'
check "a permanent pin leaves no timer state" '[[ ! -e $OMARCHY_AP_STATE_DIR/network-ap-pin ]]'
out=$(bash "$SCRIPT" status)
check "status reports the pin" 'grep -qP "^pinned\taa:bb:cc:00:00:02$" <<<"$out"' "$out"

# order: what happened to Wi-Fi, in sequence
order() { grep -oE "wifi rescan|connection up" "$FAKE/log" | tr '\n' ,; }
reset; echo 1 >"$FAKE/lastscan"
bash "$SCRIPT" pin aa:bb:cc:00:00:02; bash "$SCRIPT" status >/dev/null
check "pin scans first, then reconnects" '[[ $(order) == "wifi rescan,connection up," ]]' "$(order)"
: >"$FAKE/log"; echo 1 >"$FAKE/lastscan"; bash "$SCRIPT" auto
check "auto scans first, then reconnects" '[[ $(order) == "wifi rescan,connection up," ]]' "$(order)"
reset; awk '{ printf "%d\n", $1 * 1000 }' /proc/uptime >"$FAKE/lastscan"
bash "$SCRIPT" pin aa:bb:cc:00:00:02
check "a scan just finished is not repeated" '[[ $(order) == "connection up," ]]' "$(order)"
reset; bash "$SCRIPT" pin de:ad:be:ef:00:01 2>/dev/null
check "a refused pin doesn't scan" '[[ -z $(order) ]]' "$(order)"

# --- pin refusals -----------------------------------------------------------
reset
err=$(bash "$SCRIPT" pin de:ad:be:ef:00:01 2>&1)
check "pin refuses an AP of another network" '[[ $? != 0 && -z $(cat "$FAKE/profiles/$U/802-11-wireless.bssid") ]]' "$err"
err=$(bash "$SCRIPT" pin not-a-mac 2>&1)
check "pin refuses a malformed BSSID" '[[ $? != 0 ]]' "$err"
err=$(bash "$SCRIPT" pin aa:bb:cc:00:00:02 --for soon 2>&1)
check "pin refuses a bad duration" '[[ $? != 0 && -z $(cat "$FAKE/profiles/$U/802-11-wireless.bssid") ]]' "$err"

# --- rollback ---------------------------------------------------------------
reset
touch "$FAKE/fail-up-aa:bb:cc:00:00:03"
err=$(bash "$SCRIPT" pin aa:bb:cc:00:00:03 2>&1)
rc=$?
check "pin fails when the AP will not associate" '[[ $rc != 0 ]]' "$err"
check "rollback restores the previous BSSID and band" '[[ -z $(cat "$FAKE/profiles/$U/802-11-wireless.bssid") && $(cat "$FAKE/profiles/$U/802-11-wireless.band") == a ]]'

# --- timed pin --------------------------------------------------------------
reset
before=$(date +%s)
bash "$SCRIPT" pin aa:bb:cc:00:00:01 --for 3h
state=$OMARCHY_AP_STATE_DIR/network-ap-pin
check "a timed pin writes its state" '[[ -s $state ]]'
expires=$(awk -F'\t' '$1 == "expires" { print $2 }' "$state")
check "the expiry is three hours out" '(( expires >= before + 10800 && expires <= before + 10805 ))' "expires=$expires before=$before"
check "a systemd timer is scheduled" 'grep -q "systemd-run --user --quiet --collect --unit=ap-pin-unpin --on-calendar=" "$FAKE/log"' "$(cat "$FAKE/log")"
out=$(bash "$SCRIPT" status)
check "status reports the expiry" 'grep -qP "^expires\t$expires$" <<<"$out"' "$out"

: >"$FAKE/log"
bash "$SCRIPT" pin aa:bb:cc:00:00:01 --for 1h30m
check "re-pinning the same AP reschedules without reconnecting" '! grep -q "connection up" "$FAKE/log" && grep -q systemd-run "$FAKE/log"' "$(cat "$FAKE/log")"
expires=$(awk -F'\t' '$1 == "expires" { print $2 }' "$state")
check "the new expiry replaces the old one" '(( expires <= $(date +%s) + 5405 ))'

bash "$SCRIPT" sync
check "sync before the expiry leaves the pin alone" '[[ $(cat "$FAKE/profiles/$U/802-11-wireless.bssid") == aa:bb:cc:00:00:01 && -s $state ]]'

bash "$SCRIPT" pin aa:bb:cc:00:00:01
check "re-pinning with no duration makes it permanent" '[[ ! -e $state ]] && grep -q "systemctl --user stop ap-pin-unpin.timer" "$FAKE/log"'

# --- sync when due ----------------------------------------------------------
reset
bash "$SCRIPT" pin aa:bb:cc:00:00:01 --for 1m
printf 'uuid\t%s\nbssid\t%s\nexpires\t%s\n' "$U" aa:bb:cc:00:00:01 $(($(date +%s) - 5)) >"$OMARCHY_AP_STATE_DIR/network-ap-pin"
: >"$FAKE/log"
bash "$SCRIPT" sync
check "sync after the expiry clears the lock" '[[ -z $(cat "$FAKE/profiles/$U/802-11-wireless.bssid") ]]'
check "sync reconnects the active profile" 'grep -q "connection up uuid $U" "$FAKE/log"'
check "sync removes the state" '[[ ! -e $OMARCHY_AP_STATE_DIR/network-ap-pin ]]'
check "sync sends a notification" 'grep -q "^notify .*Wi-Fi unpinned" "$FAKE/log"' "$(cat "$FAKE/log")"
: >"$FAKE/log"
bash "$SCRIPT" sync
check "a second sync does nothing" '! grep -q "connection" "$FAKE/log"'

reset
bash "$SCRIPT" pin aa:bb:cc:00:00:01 --for 1m
printf 'aa:bb:cc:00:00:02' >"$FAKE/profiles/$U/802-11-wireless.bssid"
printf 'uuid\t%s\nbssid\t%s\nexpires\t%s\n' "$U" aa:bb:cc:00:00:01 $(($(date +%s) - 5)) >"$OMARCHY_AP_STATE_DIR/network-ap-pin"
bash "$SCRIPT" sync
check "sync leaves a lock changed by hand alone" '[[ $(cat "$FAKE/profiles/$U/802-11-wireless.bssid") == aa:bb:cc:00:00:02 ]]'

reset
bash "$SCRIPT" pin aa:bb:cc:00:00:01 --for 2h
rm -f "$FAKE/timer-active"
: >"$FAKE/log"
bash "$SCRIPT" sync
check "sync re-creates a timer lost to a reboot" 'grep -q systemd-run "$FAKE/log"' "$(cat "$FAKE/log")"

due() { # a timed pin on AP 1 whose time is up
  reset
  bash "$SCRIPT" pin aa:bb:cc:00:00:01 --for 1m
  printf 'uuid\t%s\nbssid\t%s\nexpires\t%s\n' "$U" aa:bb:cc:00:00:01 $(($(date +%s) - 5)) >"$state"
}
for how in fail-modify nm-down; do
  due
  touch "$FAKE/$how"
  bash "$SCRIPT" sync 2>/dev/null
  check "sync keeps the state when it cannot unpin ($how)" '[[ $? != 0 && -s $state ]]'
  rm "$FAKE/$how"
  bash "$SCRIPT" sync
  check "a later sync then unpins ($how)" '[[ ! -e $state && -z $(cat "$FAKE/profiles/$U/802-11-wireless.bssid") ]]'
done
due
rm -rf "$FAKE/profiles/$U"
bash "$SCRIPT" sync
check "sync drops the state of a deleted profile" '[[ $? == 0 && ! -e $state ]]'

# --- pinning a second network -----------------------------------------------
for args in "" "--for 1h"; do
  reset
  bash "$SCRIPT" pin aa:bb:cc:00:00:01 --for 3h
  V=99999999-2222-3333-4444-555555555555
  cp -r "$FAKE/profiles/$U" "$FAKE/profiles/$V"
  printf '' >"$FAKE/profiles/$V/802-11-wireless.bssid"
  echo "$V:wlan0" >"$FAKE/active"
  bash "$SCRIPT" pin aa:bb:cc:00:00:02 $args
  check "pinning another network ends the first timed pin (${args:-forever})" '[[ -z $(cat "$FAKE/profiles/$U/802-11-wireless.bssid") && $(cat "$FAKE/profiles/$V/802-11-wireless.bssid") == aa:bb:cc:00:00:02 ]]'
done

# --- scan -------------------------------------------------------------------
reset
bash "$SCRIPT" scan
check "scan asks for a rescan" 'grep -q "nmcli device wifi rescan ifname wlan0" "$FAKE/log"' "$(cat "$FAKE/log")"

# --- auto -------------------------------------------------------------------
reset
bash "$SCRIPT" pin aa:bb:cc:00:00:01 --for 2h
: >"$FAKE/log"
bash "$SCRIPT" auto
check "auto clears the lock" '[[ -z $(cat "$FAKE/profiles/$U/802-11-wireless.bssid") ]]'
check "auto reconnects" 'grep -q "connection up uuid $U" "$FAKE/log"'
check "auto cancels the timer and state" '[[ ! -e $OMARCHY_AP_STATE_DIR/network-ap-pin ]] && grep -q "systemctl --user stop" "$FAKE/log"'

# --- stranded ---------------------------------------------------------------
reset
printf 'aa:bb:cc:00:00:03' >"$FAKE/profiles/$U/802-11-wireless.bssid"
echo "wlan0:wifi:disconnected" >"$FAKE/device-status"
: >"$FAKE/active"
out=$(bash "$SCRIPT" status)
check "status lists a locked profile when Wi-Fi is down" 'grep -qP "^stranded\t$U\taa:bb:cc:00:00:03\tHome:Net$" <<<"$out"' "$out"
echo disabled >"$FAKE/radio"
check "status lists none while the Wi-Fi radio is off" '[[ -z $(bash "$SCRIPT" status) ]]'
echo enabled >"$FAKE/radio"
bash "$SCRIPT" auto --uuid "$U"
check "auto --uuid unpins a stranded profile" '[[ -z $(cat "$FAKE/profiles/$U/802-11-wireless.bssid") ]]'

# --- programs ---------------------------------------------------------------
lock() { cat "$FAKE/profiles/$U/802-11-wireless.bssid"; }
run() { printf 'Ss   bash\n%s' "${1:+Sl   $1$'\n'}" >"$FAKE/procs"; }
ups() { grep -c "connection up" "$FAKE/log"; }
appstate=$OMARCHY_AP_STATE_DIR/network-ap-app-pin
watch() { bash "$SCRIPT" watch; }
ended() { # as if the wait were over
  bash "$SCRIPT" wait 0; bash "$SCRIPT" watch; local rc=$?
  rm "$OMARCHY_AP_WAIT_FILE"
  return $rc
}
wait_is() { [[ $(bash "$SCRIPT" apps | grep ^wait) == $'wait\t'"$1" ]]; }
check "the wait is 30 seconds by default" 'wait_is 30'
bash "$SCRIPT" wait 090
check "the wait can be set" 'wait_is 90'
for bad in "" -1 1.5 soon 86401 999999; do
  check "a wait of '$bad' is refused" '! bash "$SCRIPT" wait "$bad" 2>/dev/null && wait_is 90'
done
echo junk >"$OMARCHY_AP_WAIT_FILE"
check "a broken file means the default" 'wait_is 30'
rm "$OMARCHY_AP_WAIT_FILE"

bash "$SCRIPT" app add moonlight; bash "$SCRIPT" app add /usr/bin/Steam; bash "$SCRIPT" app add MOONLIGHT
check "programs are listed once, by name" '[[ $(cat "$OMARCHY_AP_APPS_FILE") == $'"'"'moonlight\nSteam'"'"' ]]' "$(cat "$OMARCHY_AP_APPS_FILE")"
check "an empty program name is refused" '! bash "$SCRIPT" app add "  " 2>/dev/null'
bash "$SCRIPT" app remove steam
check "a program is removed, whatever its case" '[[ $(cat "$OMARCHY_AP_APPS_FILE") == moonlight ]]'

reset; run ""; out=$(watch)
check "nothing running: nothing happens" '[[ -z $out && ! -s $FAKE/log ]]' "$out"
run moonlight-helper; watch >/dev/null
check "a longer name doesn't match" '[[ -z $(lock) ]]'
printf 'Z    moonlight\n' >"$FAKE/procs"; watch >/dev/null
check "a zombie doesn't match" '[[ -z $(lock) ]]'
run Moonlight; out=$(watch)
check "a listed program starting pins the AP in use" '[[ $(lock) == aa:bb:cc:00:00:01 && $out == *changed* ]]' "$out"
check "it keeps the band setting" '[[ $(cat "$FAKE/profiles/$U/802-11-wireless.band") == a ]]'
check "status says what the pin is for" 'bash "$SCRIPT" status | grep -qP "^app\tmoonlight$"'
n=$(ups); watch >/dev/null
check "it doesn't reconnect again while running" '[[ $(ups) == "$n" ]]'
run ""; watch >/dev/null
check "a program just gone keeps its pin" '[[ $(lock) == aa:bb:cc:00:00:01 ]]'
run moonlight; watch >/dev/null
check "coming back within the grace period costs no reconnect" '[[ $(ups) == "$n" && $(awk -F"\t" "\$1 == \"gone\" { print \$2 }" "$appstate") == "" ]]'
run ""; touch "$FAKE/fail-modify"; ended >/dev/null 2>&1
check "a failed unpin is kept for the next try" '[[ -e $appstate && $(lock) == aa:bb:cc:00:00:01 ]]'
rm "$FAKE/fail-modify"; ended >/dev/null
check "once it stays gone, the pin ends" '[[ -z $(lock) && ! -e $appstate ]] && (($(ups) == n + 1))' "$(cat "$FAKE/log")"

reset; run moonlight; watch >/dev/null; bash "$SCRIPT" auto; n=$(ups); watch >/dev/null
check "unpinning by hand sticks while it runs" '[[ -z $(lock) && $(ups) == "$n" ]]'
run ""; ended >/dev/null; run moonlight; watch >/dev/null
check "the next start pins again" '[[ $(lock) == aa:bb:cc:00:00:01 ]]'

reset; run moonlight; watch >/dev/null; bash "$SCRIPT" pin aa:bb:cc:00:00:02; run ""; ended >/dev/null
check "a pin made by hand meanwhile outlives the program" '[[ $(lock) == aa:bb:cc:00:00:02 && ! -e $appstate ]]'

reset; printf aa:bb:cc:00:00:03 >"$FAKE/profiles/$U/802-11-wireless.bssid"; run moonlight; watch >/dev/null; run ""; ended >/dev/null
check "a pin made by hand before is left alone" '[[ $(lock) == aa:bb:cc:00:00:03 && $(ups) == 0 ]]'

due; run moonlight; n=$(ups); bash "$SCRIPT" sync
check "a timed pin running out under the program is kept for it" '[[ $(lock) == aa:bb:cc:00:00:01 && $(ups) == "$n" && ! -e $state ]]'
run ""; ended >/dev/null
check "and ends with the program" '[[ -z $(lock) ]]'

reset; run moonlight; touch "$FAKE/fail-up-aa:bb:cc:00:00:01"; watch >/dev/null; n=$(ups); watch >/dev/null
check "a failed pin is undone and not tried again" '[[ -z $(lock) && $(ups) == "$n" ]]'
reset; run moonlight; echo "wlan0:wifi:disconnected" >"$FAKE/device-status"; : >"$FAKE/active"; watch >/dev/null
check "without Wi-Fi it waits" '[[ ! -e $appstate && $(ups) == 0 ]]'
run ""

reset; run moonlight; watch >/dev/null; run ""; watch >/dev/null
sed -i "s/^gone.*/gone\t$(($(date +%s) - 60))/" "$appstate"
bash "$SCRIPT" wait 90; watch >/dev/null
check "a longer wait holds the pin longer" '[[ -n $(lock) ]]'
bash "$SCRIPT" wait 45; watch >/dev/null
check "a changed wait counts at once" '[[ -z $(lock) ]]'
rm "$OMARCHY_AP_WAIT_FILE"

# --- the state can't be saved: no pin without a record of when it ends -------
S=$OMARCHY_AP_STATE_DIR
band() { cat "$FAKE/profiles/$U/802-11-wireless.band"; }
readonly_state() { mkdir -p "$S"; chmod 500 "$S"; }
leftovers() { find "$WORK/state" "$WORK/config" -name '*.??????' 2>/dev/null; }

reset; run ""; readonly_state
bash "$SCRIPT" pin aa:bb:cc:00:00:02 --for 1h 2>/dev/null; rc=$?
check "a timed pin that can't be saved is not made" '[[ $rc != 0 && -z $(lock) && $(band) == a && $(ups) == 0 ]]'
chmod 700 "$S"; bash "$SCRIPT" pin aa:bb:cc:00:00:01; n=$(ups); chmod 500 "$S"
bash "$SCRIPT" pin aa:bb:cc:00:00:01 --for 1h 2>/dev/null; rc=$?
check "a timer that can't be saved is reported, and the pin kept" '[[ $rc != 0 && $(lock) == aa:bb:cc:00:00:01 && $(ups) == "$n" ]]'
chmod 700 "$S"

reset; run moonlight; readonly_state; out=$(watch 2>/dev/null)
check "a program's pin that can't be saved is not made" '[[ $out != *changed* && -z $(lock) && $(ups) == 0 ]]' "$out"
check "nor does it scan every few seconds" '! grep -q "wifi rescan" "$FAKE/log"'
chmod 700 "$S"; watch >/dev/null; run ""; chmod 500 "$S"; watch >/dev/null 2>&1
check "a program's pin ends even if the time it closed can't be saved" '[[ -z $(lock) ]]'
chmod 700 "$S"

reset; bash "$SCRIPT" pin aa:bb:cc:00:00:01 --for 2h; old=$(cat "$state")
touch "$FAKE/fail-up-aa:bb:cc:00:00:03"
bash "$SCRIPT" pin aa:bb:cc:00:00:03 --for 1h 2>/dev/null
check "a failed pin gives the timed one before it its record back" '[[ $(lock) == aa:bb:cc:00:00:01 && $(cat "$state") == "$old" ]]'
reset; touch "$FAKE/fail-up-aa:bb:cc:00:00:03"
bash "$SCRIPT" pin aa:bb:cc:00:00:03 --for 1h 2>/dev/null
check "a failed timed pin leaves no record" '[[ -z $(lock) && ! -e $state ]]'

reset; printf 'uuid\t%s\nbssid\t%s\nexpires\t%s\n' other aa:bb:cc:00:00:09 9999999999 | { mkdir -p "$S"; cat >"$state"; }
mkdir -p "$FAKE/profiles/other"; printf 'aa:bb:cc:00:00:09' >"$FAKE/profiles/other/802-11-wireless.bssid"
touch "$FAKE/fail-modify"; bash "$SCRIPT" pin aa:bb:cc:00:00:01 --for 1h 2>/dev/null; rc=$?
check "a timed pin elsewhere that can't be ended keeps its record" '[[ $rc != 0 && -z $(lock) ]] && grep -q other "$state"'

# --- planted symlinks are never written through ------------------------------
reset; run ""; rm -rf "$WORK/config"; mkdir -p "$S" "$WORK/config"; echo precious >"$WORK/victim"
for f in "$state" "$appstate" "$OMARCHY_AP_APPS_FILE" "$OMARCHY_AP_WAIT_FILE" "$OMARCHY_AP_NAMES_FILE"; do
  for end in .tmp .lock; do ln -s "$WORK/victim" "$f$end"; done
done
ln -s "$WORK/victim" "$OMARCHY_AP_WAIT_FILE"; ln -s "$WORK/victim" "$state"
bash "$SCRIPT" app add moonlight; bash "$SCRIPT" wait 45; bash "$SCRIPT" name aa:bb:cc:00:00:01 Desk
bash "$SCRIPT" pin aa:bb:cc:00:00:01 --for 1h; bash "$SCRIPT" auto; run moonlight; watch >/dev/null
check "everything still works" '[[ $(lock) == aa:bb:cc:00:00:01 && $(cat "$OMARCHY_AP_WAIT_FILE") == 45 && $(jq -r ".[]" "$OMARCHY_AP_NAMES_FILE") == Desk ]]'
check "and the file they point to is untouched" '[[ $(cat "$WORK/victim") == precious ]]'
check "no temporary files are left behind" '[[ -z $(leftovers) ]]' "$(leftovers)"
run ""; rm -rf "$WORK/config"

# --- names ------------------------------------------------------------------
reset
bash "$SCRIPT" name AA:BB:CC:00:00:01 "  Living room 5G "
check "name stores a trimmed name under the lowercase BSSID" '[[ $(jq -r ".[\"aa:bb:cc:00:00:01\"]" "$OMARCHY_AP_NAMES_FILE") == "Living room 5G" ]]' "$(cat "$OMARCHY_AP_NAMES_FILE")"
bash "$SCRIPT" name aa:bb:cc:00:00:02 'Office "upstairs"'
check "name keeps other entries and quotes" '[[ $(jq -r "length" "$OMARCHY_AP_NAMES_FILE") == 2 ]]'
bash "$SCRIPT" name aa:bb:cc:00:00:01 ""
check "an empty name removes the entry" '[[ $(jq -r "has(\"aa:bb:cc:00:00:01\")" "$OMARCHY_AP_NAMES_FILE") == false ]]'

echo
if ((failures)); then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all checks passed"
