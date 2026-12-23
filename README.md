# AirPods Max Diagnostics — apd-test-8

Detroit Automation Academy utility for macOS 10.13+: diagnose and recover
a non-responsive **AirPods Max (Lightning generation)**, and watch its
Bluetooth link for instability. Native Objective-C/AppKit, x86_64,
ad-hoc signed, not notarized — right-click Open on first launch.

Bundle `AirPods Max Diagnostics.app` (executable `AirPodsMaxDiag`) ·
`com.detroitautomationacademy.airpodsmaxdiag` · Utilities ·
Academy License (revocable) · status testing. Source included in the
download under `source/`.

## Diagnostics (carried from apd-test-7)

- **Run Diagnostics** — probes USB enumeration (Apple VID 0x05ac /
  PID 0x1109) and USB power, CoreAudio device presence, Bluetooth
  pairing/link/radio state via `system_profiler` + IOBluetooth, and
  renders a branching verdict with recovery advice.
- **Restart Guidance / Factory Reset** — guided sheets for the physical
  button holds (amber flash restart; 15-second amber→white reset).
- **Restart Services** — restarts `coreaudiod`/`bluetoothd` with an
  administrator prompt, for the connected-but-silent case.
- **Save Report** — writes the report to a text file.

## New in apd-test-8: Bluetooth connectivity stability

- **Link Monitor** — 5-second IOBluetooth poll of the paired AirPods Max:
  connected state, raw RSSI with exponential smoothing and quality band
  (excellent/good/fair/weak/poor), drop and reconnect counters, all
  transitions logged with timestamps in the report view.
- **Drop/reconnect handling** — on a drop, reconnect attempts via the
  public `IOBluetoothDevice openConnection` with exponential backoff
  (2, 4, 8, 16, 32, then 60 s cap, 8 attempts), then plain recovery
  guidance (toggle Bluetooth, forget/re-pair, guided restart).
- **Flap detection** — 3+ drops inside 5 minutes flags the link FLAPPING
  in the status line and the spoken summary.
- **Stale-connection detection** — link claims connected but no audio
  device, or no RSSI evidence for 60 s: flagged STALE with the
  disconnect/reconnect or Restart Services remedy.
- Honest limits: AirPods Max is a classic-Bluetooth audio device, not a
  BLE peripheral — CoreBluetooth cannot see or manage it; IOBluetooth is
  the correct public API and is what this app uses. RSSI is the host
  radio's reading (`rawRSSI`); some macOS versions report 0 (not
  reported) and the app says so rather than inventing a number. No
  private APIs, no undocumented AirPods protocol: battery, firmware and
  noise-control state are not read over Bluetooth by this build.

## New in apd-test-8: Siri and voice assistant interaction

- **In-app voice control** (`NSSpeechRecognizer`, works at the 10.13
  floor including the Catalina rig): enable Voice Control, then say
  "run diagnostics", "read the report", "connection status",
  "restart guidance", "help", or "stop". Limited-vocabulary recognizer:
  it matches those phrases, it does not do open dictation, and accuracy
  depends on microphone and room. macOS 10.14+ asks microphone
  permission; the usage strings are in Info.plist. No audio is recorded
  or sent anywhere by this app.
- **Spoken readout** (`NSSpeechSynthesizer`): Read Aloud button, voice
  command, and optional automatic verdict speech after each diagnostic
  run, including signal band and flap warning.
- **Siri, honestly**: SiriKit has no custom diagnostic domain and needs
  entitlements/extensions; App Intents needs macOS 13+ and Swift. Neither
  can host this app at a 10.13 floor, so this build does not claim them.
  What does work: AppleScript commands (`run diagnostics`, `read aloud`,
  `connection status`, dictionary in Resources). On macOS 12+, wrap one
  in a Shortcuts "Run AppleScript" action —
  `tell application "AirPodsMaxDiag" to run diagnostics` — and invoke
  that shortcut by Siri voice. On the Catalina rig, Shortcuts does not
  exist; in-app voice control is the voice path there.

## Build

`sh build.sh` — harness (42 checks, portable C core) + package/identity
gate. The shipped Mach-O is built by estate CI on macOS
(`.github/workflows/build.yml`, macos-15-intel, clang at a 10.13
deployment target, ad-hoc sign, Mach-O/minos/link read-back gates);
on Linux only the portable gates run and the script says so.

## Rig read-back checklist (after publish, Justin's act)

1. Install from JavaDistro; Get Info / About / Dock / menu bar read
   "AirPods Max Diagnostics" + apd-test-8; Open Installed Location
   reveals this bundle selected.
2. Run Diagnostics with the AirPods Max on USB: verdict matches reality.
3. Link Monitor on: disconnect/reconnect the AirPods Max (case/smart
   case or Bluetooth toggle); drop + reconnect logged, backoff attempts
   shown, RSSI band plausible or honestly "not reported".
4. Voice Control on (allow microphone if asked): each of the six phrases
   recognized; "stop" halts speech. Read Aloud speaks the summary.
5. AppleScript: `osascript -e 'tell application "AirPodsMaxDiag" to
   connection status'` returns the status text. On macOS 12+, Shortcuts
   wrapper invoked by Siri voice.

AirPods Max is a trademark of Apple Inc. This utility is not affiliated
with or endorsed by Apple Inc.; compatibility is stated nominatively and
no Apple assets are included.

License: Academy License (revocable), see LICENSE-ACADEMY.txt.
Status: testing.
