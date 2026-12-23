#!/bin/zsh
# Records Orfea's demo clips from the iOS Simulator into demo-clips/.
#
#   scripts/record-demo.sh              every clip, then the sequence
#   scripts/record-demo.sh 03 04        only these, after a full run (the sequence is made again)
#
# Before the first time: run Orfea on the simulator and sign in to the demo server once.
# No password is ever read or written here.
#
# Settings, as environment variables:
#   DEMO_HOME_ALBUM         the album opened from Home (among the recently added)
#   DEMO_ALBUM, DEMO_SONG   the album played and downloaded, and a song in it
#   DEMO_LOSSLESS_ALBUM     an album in FLAC, for the signal path (none: no clip 03)
#   DEMO_DEVICE             a simulator's id (default: the newest Pro Max)
#
# Results:
#   demo-clips/*.mp4            886 × 1920, 30 fps, H.264: App Store Preview, 6.9"
#   demo-clips/full-size/*.mp4  the same at the screen's own size, for the website
set -euo pipefail
cd "${0:A:h}/.."

: ${DEMO_ALBUM:="It's Time for Adventure"}
: ${DEMO_HOME_ALBUM:="Kuddelmuddel"}
: ${DEMO_SONG:="Le Grand Village"}
# The signal path needs a lossless song (FLAC, ALAC): without one, take 03 is skipped.
: ${DEMO_LOSSLESS_ALBUM:=""}
readonly out=$PWD/demo-clips
readonly work=$(mktemp -d "${TMPDIR:-/tmp}/orfea-demo.XXXXXX")
readonly sync=$work/sync
readonly logs=$PWD/build/demo/logs
readonly fade=0.2
# Take, test.
readonly takes=(
  "01-home-album test01HomeAlbum"
  "02-now-playing test02NowPlaying"
  "03-signal-path test03SignalPath"
  "04-themes test04Themes"
  "05-studio test05Studio"
  "06-servers-offline test06ServersOffline"
)

say() { print -P "%B▸ $*%b" }
die() { print -u2 "record-demo: $*"; exit 1 }

# The newest Pro Max: the last one listed, on the newest iOS.
device=${DEMO_DEVICE:-$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
found = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    ios = re.search(r"iOS-(\d+)-(\d+)", runtime)
    for d in devices if ios else []:
        model = re.fullmatch(r"iPhone (\d+) Pro Max", d["name"])
        if model: found.append((int(model[1]), int(ios[1]), int(ios[2]), d["udid"]))
print(max(found)[3] if found else "")')}
[[ -n $device ]] || die "no iPhone Pro Max simulator: add one in Xcode ▸ Settings ▸ Components."

# The app's saved look, which the themes take changes: kept, and put back at the end.
readonly bundle=dev.orfea.Orfea
preferences() { print -r -- "$(xcrun simctl get_app_container $device $bundle data)/Library/Preferences/$bundle" }
look() { plutil -extract 'settings\.look' raw "$(preferences).plist" 2>/dev/null | base64 -d | xxd -p | tr -d '\n' }
restore_look() {
  xcrun simctl terminate $device $bundle
  if [[ -n $saved_look ]]; then
    xcrun simctl spawn $device defaults write "$(preferences)" settings.look -data $saved_look
  else
    xcrun simctl spawn $device defaults delete "$(preferences)" settings.look
  fi
}

recorder=0 tests=0
appearance= saved_look=
cleanup() {
  (( recorder )) && kill -INT $recorder 2>/dev/null || true
  (( tests )) && kill $tests 2>/dev/null || true
  xcrun simctl status_bar $device clear 2>/dev/null || true
  if [[ -n $appearance ]]; then
    xcrun simctl ui $device appearance $appearance 2>/dev/null || true
    restore_look 2>/dev/null || true
  fi
  rm -rf $work
}
trap cleanup EXIT
trap 'exit 130' INT TERM

mkdir -p $sync $logs $out/full-size

say "Simulator $device"
xcrun simctl bootstatus $device -b >/dev/null
# The whole simulator in American English: "9:41", not "09:41", and system words too.
if [[ $(xcrun simctl spawn $device defaults read -g AppleLocale 2>/dev/null) != en_US ]]; then
  xcrun simctl spawn $device defaults write -g AppleLanguages -array en-US
  xcrun simctl spawn $device defaults write -g AppleLocale en_US
  xcrun simctl shutdown $device
  xcrun simctl bootstatus $device -b >/dev/null
fi
xcrun simctl get_app_container $device $bundle >/dev/null 2>&1 ||
  die "Orfea isn't on this simulator: run it once from Xcode and sign in to the demo server."
saved_look=$(look || true)
appearance=$(xcrun simctl ui $device appearance)
xcrun simctl ui $device appearance light
# By id rather than "booted": other simulators may be on.
xcrun simctl status_bar $device override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4

say "Building"
swiftc -O -swift-version 5 -suppress-warnings scripts/demo-video.swift -o $work/demo-video
# Release, as people get it: a debug build draws the studio seconds late.
xcodebuild build-for-testing -project Orfea.xcodeproj -scheme OrfeaDemo -configuration Release -destination "id=$device" \
  -derivedDataPath build/demo >$work/build.log 2>&1 || { grep -E 'error:' $work/build.log; die "the build failed." }

# Runs one test of the demo target, in the background.
run_test() {
  TEST_RUNNER_DEMO_SYNC_DIR=$sync TEST_RUNNER_DEMO_ALBUM=$DEMO_ALBUM TEST_RUNNER_DEMO_HOME_ALBUM=$DEMO_HOME_ALBUM \
  TEST_RUNNER_DEMO_SONG=$DEMO_SONG TEST_RUNNER_DEMO_LOSSLESS_ALBUM=$DEMO_LOSSLESS_ALBUM \
  xcodebuild test-without-building -project Orfea.xcodeproj -scheme OrfeaDemo -configuration Release -destination "id=$device" \
    -derivedDataPath build/demo -collect-test-diagnostics never -only-testing:OrfeaDemo/DemoTakes/$1 >$logs/$1.log 2>&1 &
  tests=$!
}

test_failed() {
  grep -E 'error:' $logs/$1.log | head -5 >&2
  die "$1 failed (log: build/demo/logs/$1.log)."
}

# Waits for a file from the test, as long as the test runs.
await() {
  until [[ -e $1 ]]; do
    kill -0 $tests 2>/dev/null || test_failed $2
    sleep 0.03
  done
}

record() {
  local name=$1 test=$2
  local raw=$work/$name.mov log=$work/$name.rec
  say "$name"
  run_test $test
  await $sync/$name.ready $test
  xcrun simctl io $device recordVideo --codec=h264 --mask=ignored --force $raw >/dev/null 2>$log &
  recorder=$!
  until grep -q 'Recording started' $log 2>/dev/null; do
    kill -0 $recorder 2>/dev/null || die "the recording didn't start: $(<$log)"
    sleep 0.01
  done
  local began=$(python3 -c 'import time; print(time.time())')
  touch $sync/$name.go
  await $sync/$name.done $test
  kill -INT $recorder
  wait $recorder || true
  recorder=0
  touch $sync/$name.saved
  wait $tests || test_failed $test
  tests=0

  local started ended
  read started ended <$sync/$name.done
  local offset=$(( started - began )) length=$(( ended - started ))
  printf '  %.1f s\n' $length
  # Written aside, then moved: no half-made clips in the folder.
  $work/demo-video trim $raw $work/full.mp4 $offset $length 1320 2868 &
  $work/demo-video trim $raw $work/store.mp4 $offset $length 886 1920
  wait $!
  mv -f $work/full.mp4 $out/full-size/$name.mp4
  mv -f $work/store.mp4 $out/$name.mp4
}

wanted() { (( ! $#only || ${only[(Ie)${1%%-*}]} )) }
only=("$@")

# A take made again finds what the first run prepared.
if (( ! $#only )); then
  say "Preparing the library"
  run_test test00Prepare
  wait $tests || test_failed test00Prepare
  tests=0
fi

for line in $takes; do
  take=(${=line})
  wanted $take[1] || continue
  if [[ $take[1] == 03-* && -z $DEMO_LOSSLESS_ALBUM ]]; then
    print -P "%B▸ 03-signal-path skipped:%b set DEMO_LOSSLESS_ALBUM to an album in FLAC"
    continue
  fi
  record $take
done

names=()
for line in $takes; do
  name=${${=line}[1]}
  if [[ -e $out/$name.mp4 ]]; then names+=($name); fi
done
if (( $#names > 1 )); then
  say "00-full-sequence ($#names clips)"
  $work/demo-video join $work/full.mp4 $fade $out/full-size/${^names}.mp4 &
  $work/demo-video join $work/store.mp4 $fade $out/${^names}.mp4
  wait $!
  mv -f $work/full.mp4 $out/full-size/00-full-sequence.mp4
  mv -f $work/store.mp4 $out/00-full-sequence.mp4
fi

say "Done"
$work/demo-video info $out/*.mp4 $out/full-size/*.mp4
