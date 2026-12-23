# AirPods Max Diagnostics apd-test-8 — staging report 2026-12-22

Status: **working — built and staged, NOT published.**
Directive: Justin, 2026-12-22 00:02 EST (Siri/voice + Bluetooth stability).

## Source finding (plain)
Existing source located: AutomatedTechnologies/airpods-max-diag (public,
main, pushed 2026-12-20), catalogue entry airpods-max-diag apd-test-7,
21 apps served at staging read. The cloned tree failed an execution-risk
check, so nothing was built, run, or copied from it; apd-test-8 was
written fresh in ~/workspace/airpods-max-diagnostics-next/ to the same
catalogue identity (bundle com.detroitautomationacademy.airpodsmaxdiag,
Utilities, Academy License (revocable), minMacOS 10.13, testing),
carrying the apd-test-7 feature set from its published README description.
The quarantined clone remains untouched at ~/workspace/airpods-max-diagnostics/.

## Built
- src/apdcore.c/h — portable C11 core: verdict branching, reconnect
  backoff (2–60 s cap), RSSI bands + smoothing, drop/reconnect/flap
  state machine, stale-link classification, voice-command parser,
  spoken-summary composer.
- src/main.m — AppKit shell: diagnostics probes (system_profiler +
  IOBluetooth), guided restart/factory-reset, Restart Services, Save
  Report; NEW Link Monitor (5 s IOBluetooth poll, RSSI log, backoff
  reconnect via openConnection, flap/stale flags); NEW voice control
  (NSSpeechRecognizer, six phrases) + spoken readout
  (NSSpeechSynthesizer, auto-verdict toggle); NEW AppleScript commands
  (run diagnostics / read aloud / connection status) for Shortcuts +
  Siri voice on macOS 12+. SiriKit/App Intents honestly not claimed at
  the 10.13 floor — README states why. CoreBluetooth honestly excluded:
  AirPods Max is classic Bluetooth audio, IOBluetooth is the public API.
- Icon: Academy mark + headphones glyph, rendered and read (512 PNG,
  no clipping).

## Verification (this machine, Linux)
- Harness: 42 passed, 0 failed.
- Package/identity gates: 22 passed, 0 failed (portable subset; Mach-O,
  codesign, vtool minos, --version/--selftest gates run on macOS CI).
- Deterministic zip: dist/AirPodsMaxDiag-apd-test-8.zip, 63,672 B,
  sha256 096a108b0527e05c5ce95947923913a5498f58f9123bc005a7c889d068e9d345
  (Linux placeholder-executable build — NOT the publish pin; pin is
  measured from CI artifact bytes at publish).

## Exact remaining gates
1. Publish per-act yes from Justin, with him present for GitHub write
   cards: push source to AutomatedTechnologies/airpods-max-diag, CI
   macos-15-intel build + full identity gate, release apd-test-8,
   download-back hash as catalogue pin, census change (number assigned
   at publish; head 0170, PadCheck 0171 / ZeroEnvelope 0172 staged
   ahead), both catalogues + /software/ served read-back, homepage/
   sitemap unchanged.
2. Rig read-back after publish (README checklist): identity surfaces,
   diagnostics verdict vs reality, link drop/reconnect + RSSI honesty,
   six voice phrases + stop, Read Aloud, AppleScript status command.
