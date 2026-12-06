# iOS ↔ Android UI parity checklist

Static comparison of `ios/Nightjar/*.swift` against Android (`app/src/main/res`, `ui/`, `preferences/`). Priorities: P0 shared logic/structure, P1 visible feature gaps, P2 polish. Android-only platform items (Vulkan driver packs, PiP policy, TV focus, USB forwarding) are out of scope.

Status: `[ ]` open, `[x]` done.

## P0 – Structure and shared logic

- [ ] Settings are hand-written in `SettingsStore.swift`; they should follow `protocol/policy/settings.toml` (generated catalog) like Android.
- [ ] Settings layering: iOS already has Recommended / Controls / Audio / App + foldable "More settings" (search included), but sections are one card each; Android splits Controller, Touch & keyboard, Video, Display, Streaming, Advanced, Debug into sub-pages and has the Simple layer.
- [ ] Control Center tab names are hard-coded in Swift; they should mirror `nightjar_policy::control_center::DrawerTab`.
- [ ] Launch curtain (`nightjar_policy::launch_curtain`) has no iOS counterpart.

## P1 – Settings content (iOS has ~25 of ~150)

- [ ] Video/Display: automatic bitrate, mobile bitrate, SDR 10-bit, frame warp, adaptive quality (+ min res/fps), thermal protection, VRR, frame pacing, fractional vsync, reduce refresh rate, upscaling, picture position, full range, host display location / virtual display scale / DPI.
- [x] Input: mouse speed, PC keyboard size and opacity (iOS).
- [-] Network grace: skipped, hard-coded 3 s in `protocol/ios/src/stream.rs`; needs an FFI change. Auto reconnect already exists on iOS.
- [ ] Input: local cursor, 3/4-finger tap, trackpad curve/momentum/area/axis/sensitivity/scroll, pinch to zoom, clipboard sync, PC keyboard layout, shortcuts editor.
- [x] Controller & OSC: trigger dead zone, flip face buttons, quit combo, on-screen vibrate on press, auto-hide on-screen controls (iOS).
- [ ] Controller: button mapping, rumble feel, gyro profiles, touchpad as mouse, USB controllers.
- [x] Audio: mic gain; echo cancel + noise suppression merged into one iOS voice-processing toggle (iOS cannot split them).
- [ ] Audio: mic auto gain, passthrough.
- [x] Streaming: performance overlay position, Control Center size (iOS).
- [ ] Streaming: auto reconnect, client roaming, network grace, jumbo frames, internet play, dual screen, PiP.
- [x] App: language (opens system settings), PIN lock, about/engine version, reset, diagnostic report already exist on iOS.
- [ ] App: UI scale, update check.
- [ ] Presets (5 fixed chips on iOS) vs Profiles management screen.
- [ ] Per-host override sheet has fewer fields than `HostStreamSettings`.

## P1 – Stream Control Center

- [x] Quick Suspend: Suspend/Resume Game already exists on iOS (`nightjar_ios_hosts_suspend`).
- [ ] Stream Doctor: policy lives in `nightjar-policy` `doctor_v2`, but the iOS crate has no FFI for it; needs a Rust export, header, static lib rebuild and a Swift sheet (skipped for now).
- [ ] Clips (Instant Replay cards), shortcuts page, Party Audio, Hub profile.
- [ ] Dock/sheet placement and drag.

## P1 – Other screens

- [ ] Pairing cinema sheet and OTP dialog.
- [ ] Connecting screen (stages, error card, Show PC screen).
- [ ] All games page, Console Home mode, hero shelf.
- [ ] Latency benchmark, remote setup, controller mapping/test pages, help depth, folder transfer.

## P2 – Visual

- [ ] Glass material tiers, night-sky backdrop, motion/springs; compare with side-by-side screenshots (not covered by this static pass).
