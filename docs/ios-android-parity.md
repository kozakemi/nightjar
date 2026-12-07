# iOS ↔ Android UI parity checklist

Source audit and consolidated implementation pass: 2026-12-06. `[x]` means implemented in source; it does **not** mean the page has passed device/screenshot acceptance. `[ ]` remains open. Host extras follow `HostCapabilities` and device permissions, never host brands. Android-only platform controls are not added as inactive iOS switches.

## Pages and navigation

- [x] Settings overview follows Recommended / Controller / Touch & keyboard / Audio / App, with Presets / Profiles / Video / Display / Streaming / Advanced / Debug behind More settings.
- [x] Focused setting sub-pages on narrow screens; section rail and selected detail together on regular-width iPad layouts.
- [x] Shell/settings share their search query. Localized setting labels and folded sections are searchable, with an empty-result state.
- [x] Dedicated All Games destination from Home, using the same cards and multi-PC picker. It includes search, PC and favourite filters, collection grouping, Grid/Rows/List and card size.
- [x] Console Home switch chooses the hero/shelf presentation or a library-first Home; existing hero, Continue, favourites and recent-game shelves are retained.
- [x] PC tools destination groups the latency benchmark, remote-access check and available native host pages.
- [ ] Full Android Console Home model/controller-focus parity and metadata filters require further shared console integration. The current iOS grouping and navigation remain platform bindings.

## Settings and profiles

- [x] All 48 supported scalar preferences consume the canonical `protocol/policy/settings.toml`: generated keys/defaults, numeric bounds/steps and help for the newly exposed controls. The original 40 stored keys/defaults are retained; five additional controls are Console Home, automatic bitrate, SDR 10-bit, full color range and network grace, alongside the three Home group/sort/order choices.
- [x] All nine numeric setting sliders consume generated bounds/steps. Stored and inherited numeric values are validated before stream startup.
- [x] Named profiles: create from values currently in use, rename, edit, select, deactivate and delete, persisted locally. Duplicate/empty/oversized names and the 50-profile limit are handled.
- [x] Resolution order is global → active profile → PC → game. All 39 stream settings iOS currently consumes can be overridden, including audio/input/session controls that were previously global-only.
- [x] Override pickers preserve existing custom bitrate/numeric choices and expose Inherit; displayed numeric units match the setting.
- [x] Global reset uses generated defaults, covers previously omitted app/orientation/layout preferences, and requires confirmation. Saved PCs, PIN, named profiles and PC/game overrides are retained.
- [x] Automatic starting bitrate uses the shared bitrate policy in the engine.
- [x] SDR 10-bit and full color range reach codec negotiation and stream configuration, rather than only being saved by the UI.
- [x] Network-grace choices are generated from the shared catalog and normalized by shared recovery policy through the iOS ABI. Off preserves the prior 3-second engine value, which is within the normal timeout.
- [x] Existing mouse speed, trackpad sensitivity/scroll, PC keyboard size/opacity, controller dead zones/face-button flip/exit combo, OSC haptics/auto-hide, microphone gain/voice processing, overlay position, Control Center scale, reconnect, external display, PIN and language controls remain functional.
- [ ] Recommended still uses supported picture/detail controls instead of the full shared Simple profile UI; fixed resolution/FPS/bitrate presets now have their own destination behind More settings. Smoothness/VRR and Save data also write settings whose iOS execution paths do not yet exist; do not expose incomplete profile actions.
- [ ] Automatic profile selection by network/display, local profile import/export and full Host Hub synchronization/conflict resolution remain open. Hub import below is explicit and local.

## Pairing and connecting

- [x] Pairing cinema: PC name, PIN slots, instructions, waiting/error state, scrolling on short screens, LTR PIN digits and grouped VoiceOver value.
- [x] OTP capability is probed before pairing. Hosts that offer it get a one-time PIN/passphrase form, using the shared checked pairing flow and certificate persistence; ordinary PIN pairing remains available.
- [x] Connecting cover/stage text, Cancel, error card and Reconnect are present. Protocol stage labels now use shared `connect_text` classification.
- [x] The host launch curtain uses shared `launch_curtain::Curtain`, control events, first-picture state and its watchdog. It presents attention text/window title and Show PC screen; dismissal lifts locally before notifying the host.
- [x] Removing a saved PC and deleting a profile require confirmation.

## In-stream Control Center

- [x] Four tab keys, order and titles come from shared `DrawerTab` through the C ABI.
- [x] Shared placement selects portrait-phone bottom sheet versus wide/tablet trailing dock. Scaled bounds fit the viewport, with the page body scrolling independently of the header/tabs/footer.
- [x] Dragging outward on the header dismisses the panel; scrolling/sliders do not own that gesture. VoiceOver escape also closes it. Reduced Motion is respected by tab transitions.
- [x] Quick opens the shared keyboard-shortcuts editor/sender and capability-gated Instant Replay and Stream Doctor destinations.
- [x] Picture retains live fit/sharpening/overlay/PiP actions; Audio links Party Audio when offered; Controls & PC links Hub profiles and shared folders when offered.
- [x] Suspend/resume and individual PC power actions appear only when capabilities grant them. PC-card power actions follow the same rule.
- [ ] Free dock repositioning/resizing and full large-text/device layout acceptance remain open.

## Native host pages and tools

- [x] Instant Replay uses the **host** DVR API: status/buffer, saved-clip cards and pagination, Save Clip, Record and Stop. The earlier audit's description of these as local iOS capture was incorrect. Actions are hidden while DVR cannot accept them.
- [x] Stream Doctor combines real receive-window samples and optional host stage measurements through shared `doctor_v2`. The page shows the finding, encoder/late-frame data, eligible bitrate trial and undo. Unknown remedies are not offered.
- [x] iOS is an explicit doctor platform and never recommends an upscaler it does not implement. Decoder-time, display-time and thermal measurements are still unavailable to this adapter; no readings are invented.
- [x] Party Audio: game/voice balance, mute, ducking, per-player mute/volume/pan and configurable PC speaker mirroring. Writes use the host's typed API, sliders commit at gesture end, and a failed write restores authoritative data.
- [x] Hub profiles: list and explicitly import representable stream values into a local named profile, with success/error feedback and a link to Profiles. Incompatible profiles are refused as a whole rather than silently losing settings; this is not full Hub sync.
- [x] Shared folders: granted folder/directory browsing, downloads with iOS sharing, uploads through the system document picker for writable grants, actual transfer progress and cancellation. Native checked paths, collision handling and partial-file cleanup are reused.
- [x] Latency benchmark has a dedicated result page over the existing engine test; remote-access check verifies the paired host and reports actual latency/jitter/loss.
- [x] Controller Studio keeps its physical input test/dead-zone editor and adds button mapping. The shared mapping codec applies mappings to physical inputs only; virtual controls retain their original output. Simultaneous swaps and disabled buttons are tested.
- [x] Keyboard shortcuts: shared parser/limits/key codes/built-ins, create/edit/delete, and held key chords sent during streaming. No custom shortcut is sent from the Settings-only editor.
- [x] Help covers profiles/inheritance, host tools/remote access, folders/host clips and troubleshooting; Debug exports the existing redacted report.

## Remaining engine/platform feature gaps

These are not completed by matching page structure. Keep controls hidden until their execution paths work:

- [ ] Frame warp, adaptive quality/minimum resolution/FPS, thermal protection, VRR/frame pacing/fractional vsync/refresh reduction, spatial upscaling, picture position, host monitor/display scale/DPI and mobile bitrate policy.
- [ ] Configurable multi-finger actions, further trackpad curves/momentum/area/axis settings, pinch gesture, clipboard sync and keyboard layout selection.
- [ ] Rumble feel, gyro profiles and touchpad-as-mouse; Android USB forwarding is platform-specific.
- [ ] Separate microphone AGC and audio passthrough. Echo cancellation/noise suppression remain one iOS voice-processing control.
- [ ] Client roaming/internet-play settings and full dual-screen behavior beyond the existing external-output path.
- [ ] Launcher-wide UI scale and an iOS update delivery/check flow.

## Visual and runtime acceptance

- [x] Home checked in the running iPhone 16 Pro / iOS 18.0 simulator against the supplied Android screenshot: removed the Home title; the top-left selector lists specific paired PCs with no All PCs entry and remembers the selection; centered the adaptive 2:3 hero, moved its running mark to the top right, removed its HDR/focus decorations and duplicate Continue shelf, and aligned setup copy, shelf headings and cover ambient background. Light and dark Home were inspected; background artwork is constrained to the viewport.
- [x] Home's View control opens an Android-style bottom sheet in Layout / Group by / Sort by / Card size order. Grid / List / Rows, metadata-gated groups and sorts, the selected sort's direction arrow, list-mode size hiding and persisted selection were exercised in the simulator. Rows uses a horizontal cover shelf. Grouping/ordering use shared console policy; native library metadata is requested only when NativeApi is announced. Home, its View options and See all start with the selected PC. Full console snapshot/hidden/unadded-game parity remains open above.
- [x] Settings overview and supported subpages checked in the iPhone 16 Pro / iOS 18.0 simulator against Android settings XML/chrome: 56-point grouped overview rows, plain 22-point icons, shared dividers, one subpage title, bottom search, localized search across folded categories, and independent Presets before Profiles. App follows Theme / Language / Start screen / Help / Report, with PIN, local-network diagnostics, version and reset behind its More row; Console Home lives under Recommended. Missing Advanced/search/dead-zone translations were corrected. This is visual/navigation acceptance of the supported controls, not completion of the remaining Simple profile or platform features above.
- [x] Theme now defaults to Follow system for unsaved/unknown values, while preserving saved fixed Light/Dark/OLED/High Contrast choices. `AppAppearanceBridge` applies one window override (unspecified for System), observes UIKit appearance changes, and updates the observable palette used by all views; per-sheet overrides and the navigation-resetting theme `.id` are removed. iPhone 16 Pro / iOS 18.0 verification passed: System dark → light → dark without restarting, fixed Light under system Dark, and immediate return to System Dark while remaining on the App settings subpage. Appearance resolution/storage checks and settings-generator tests pass.
- [x] Performance HUD Compact / Statistics / Debug use fixed light text, secondary labels, accent and copy icon over their dark video scrims, independent of the app theme. Computed text contrast against a white video background is at least 5.33:1 across the text styles actually used in each mode; live-stream screenshot acceptance remains separate.
- [x] New pages reuse Nightjar surfaces, color tokens and translated English/Simplified Chinese/Traditional Chinese labels. Glass honors Reduced Transparency and the backdrop honors Reduced Motion.
- [ ] Side-by-side screenshots, background/material-tier equivalence, font sizes, springs, rotation and large-text acceptance still need a running iOS device/simulator.
- [ ] Live-host validation of OTP, curtain events, DVR, doctor trials, Party Audio, Hub import, folders and input remapping still needs an actual paired host/device session. Source checks are not a substitute for that acceptance.

## Validation

- Passed: 11 iOS Rust tests (including metadata-gated Home grouping/sorting): existing registry/version, UI ABI, host capability gates, invalid requests, shortcut normalization, transfer cancellation/progress and stream-option defaults.
- Passed: 1 shared wire-button mapping test, 12 doctor/capability tests, and 11 curtain/capability tests.
- Passed: 5 settings-generator tests, all generated targets current, host-runnable Swift preference storage checks, and full iOS Swift 6 type-check.
- Passed: rebuilt device and simulator Rust XCFramework slices with the new ABI; regenerated the Xcode project to include new Swift files.
- Debug App builds and launches through Xcode on iPhone 16 Pro / iOS 18.0 now pass; Home and its View sheet were inspected and exercised. The command-line build path is still restricted by simulator-service access and its Metal-toolchain lookup, and direct Swift type-checking encounters the SDK macro-plugin sandbox restriction. Settings overview, supported settings subpages and Home have received runtime inspection; live streaming/host-tool scenarios and rotation/large-text coverage remain open.
