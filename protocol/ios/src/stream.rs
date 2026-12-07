//! Streaming session C ABI (`NightjarStream`) for iOS/iPadOS.
//!
//! Launches or resumes the selected app on a paired PC, runs `nightjar_core::session::Session`,
//! and forwards Annex-B video frames and lifecycle events to Swift (VideoToolbox + Metal).

use std::ffi::{c_char, c_void, CString};
use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};
use nightjar_policy::launch_curtain::Curtain;
use nightjar_policy::health::StreamHealth;
use nightjar_policy::doctor_v2::{self, StreamFacts};

use nightjar_core::connect::launch::{
    ConfirmChoice, ConfirmReplace, HostClientLaunch, LaunchFlowOptions, LaunchOutcome,
    LaunchTarget, execute_launch_or_resume,
};
use nightjar_core::http::LaunchRequest;
use nightjar_core::sdp::{
    AudioConfiguration, COLOR_RANGE_FULL, COLOR_RANGE_LIMITED, COLORSPACE_REC_2020, COLORSPACE_REC_709,
    ENCFLG_AUDIO, SCM_H264, StreamConfig, VIDEO_FORMAT_AV1_HIGH8_444, VIDEO_FORMAT_AV1_HIGH10_444,
    VIDEO_FORMAT_AV1_MAIN8, VIDEO_FORMAT_AV1_MAIN10, VIDEO_FORMAT_H264,
    VIDEO_FORMAT_H264_HIGH8_444, VIDEO_FORMAT_H265, VIDEO_FORMAT_H265_MAIN10,
    VIDEO_FORMAT_H265_REXT8_444, VIDEO_FORMAT_H265_REXT10_444,
};
use nightjar_core::control::events::ControlEvent;
use nightjar_core::session::{
    AudioRenderer, AudioSetup, DecodeStatus, HostInfo, InputHandle, Interrupt, Listener, Location,
    NetworkHint, Session, SessionConfig, Stage, VideoDecoder, VideoSetup,
};
use nightjar_core::video::{Frame, FrameType};
use nightjar_policy::http::{AppControl, AppRole};

use crate::{NightjarHosts, text};

#[repr(C)]
#[derive(Clone, Copy)]
pub struct NightjarStreamCallbacks {
    pub user: *mut c_void,
    pub on_stage: Option<extern "C" fn(user: *mut c_void, stage: *const c_char)>,
    pub on_video_setup: Option<
        extern "C" fn(
            user: *mut c_void,
            format: u32,
            width: i32,
            height: i32,
            fps: i32,
            color_space: i32,
            color_range: i32,
        ) -> i32,
    >,
    pub on_video_frame: Option<
        extern "C" fn(
            user: *mut c_void,
            data: *const u8,
            len: usize,
            pts_us: u64,
            is_idr: bool,
        ) -> bool,
    >,
    pub on_video_stop: Option<extern "C" fn(user: *mut c_void)>,
    pub on_audio_setup: Option<
        extern "C" fn(
            user: *mut c_void,
            sample_rate: i32,
            channels: i32,
            samples_per_frame: i32,
        ) -> i32,
    >,
    pub on_audio_packet: Option<extern "C" fn(user: *mut c_void, data: *const u8, len: usize)>,
    pub on_audio_stop: Option<extern "C" fn(user: *mut c_void)>,
    pub on_rumble: Option<
        extern "C" fn(user: *mut c_void, controller: u16, low_freq: u16, high_freq: u16),
    >,
    pub on_cursor_shape: Option<
        extern "C" fn(
            user: *mut c_void,
            kind: u8,
            id: u32,
            width: u16,
            height: u16,
            hotspot_x: u16,
            hotspot_y: u16,
            rgba: *const u8,
            rgba_len: usize,
        ),
    >,
    pub on_cursor_position: Option<extern "C" fn(user: *mut c_void, visible: bool, x_norm: u16, y_norm: u16)>,
    pub on_terminated: Option<
        extern "C" fn(user: *mut c_void, error_code: i32, message: *const c_char),
    >,
}

// SAFETY: the Swift caller guarantees `user` and function pointers remain valid until
// `nightjar_ios_stream_stop` returns.
unsafe impl Send for NightjarStreamCallbacks {}
unsafe impl Sync for NightjarStreamCallbacks {}

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct NightjarStreamStats {
    pub rtt_ms: f32,
    pub rtt_var_ms: f32,
    pub frames_completed: u64,
    pub frame_drops: u64,
    pub packets_received: u64,
    pub packets_recovered: u64,
    pub decode_queue_len: u32,
    pub audio_queue_len: u32,
}

#[derive(serde::Deserialize)]
#[serde(default, deny_unknown_fields)]
struct StreamOptions {
    automatic_bitrate: bool,
    full_range: bool,
    sdr_ten_bit: bool,
    network_grace_ms: u32,
}
impl Default for StreamOptions {
    fn default() -> Self { Self { automatic_bitrate: false, full_range: false, sdr_ten_bit: false, network_grace_ms: 3000 } }
}

pub struct NightjarStream {
    interrupt: Arc<Interrupt>,
    network_hint: Arc<AtomicU8>,
    input: Arc<Mutex<Option<InputHandle>>>,
    mic_tx: mpsc::SyncSender<Vec<u8>>,
    stats: Arc<Mutex<Option<NightjarStreamStats>>>,
    curtain: Arc<Mutex<Curtain>>,
    button_map: Mutex<nightjar_policy::controller::maps::ButtonMap>,
    health: Arc<Mutex<StreamHealth>>,
    health_started: Instant,
    facts: StreamFacts,
    worker: Option<JoinHandle<()>>,
}

struct IosAudioRenderer {
    cb: NightjarStreamCallbacks,
}

impl AudioRenderer for IosAudioRenderer {
    fn init(&mut self, setup: &AudioSetup) -> Result<(), i32> {
        if let Some(f) = self.cb.on_audio_setup {
            let rate = if setup.opus.sample_rate > 0 {
                setup.opus.sample_rate as i32
            } else {
                48000
            };
            let channels = if setup.opus.channel_count > 0 {
                i32::from(setup.opus.channel_count)
            } else {
                2
            };
            let rc = f(self.cb.user, rate, channels, setup.samples_per_frame as i32);
            if rc != 0 {
                return Err(rc);
            }
        }
        Ok(())
    }

    fn play(&mut self, packet: Option<&[u8]>) {
        let Some(f) = self.cb.on_audio_packet else {
            return;
        };
        match packet {
            Some(bytes) if !bytes.is_empty() => f(self.cb.user, bytes.as_ptr(), bytes.len()),
            _ => f(self.cb.user, std::ptr::null(), 0),
        }
    }

    fn stop(&mut self) {
        if let Some(f) = self.cb.on_audio_stop {
            f(self.cb.user);
        }
    }
}

struct IosVideoDecoder {
    cb: NightjarStreamCallbacks,
}

impl VideoDecoder for IosVideoDecoder {
    fn setup(&mut self, setup: &VideoSetup) -> Result<(), i32> {
        if let Some(f) = self.cb.on_video_setup {
            let rc = f(
                self.cb.user,
                setup.format,
                setup.width,
                setup.height,
                setup.fps,
                setup.color_space,
                setup.color_range,
            );
            if rc != 0 {
                return Err(rc);
            }
        }
        Ok(())
    }

    fn submit(&mut self, frame: &Frame) -> DecodeStatus {
        let Some(f) = self.cb.on_video_frame else {
            return DecodeStatus::Ok;
        };
        let bytes = frame.data();
        let ok = f(
            self.cb.user,
            bytes.as_ptr(),
            bytes.len(),
            frame.presentation_time_us,
            frame.frame_type == FrameType::Idr,
        );
        if ok {
            DecodeStatus::Ok
        } else {
            DecodeStatus::NeedIdr
        }
    }

    fn recovers_with_rfi(&self) -> bool {
        false
    }

    fn stop(&mut self) {
        if let Some(f) = self.cb.on_video_stop {
            f(self.cb.user);
        }
    }
}

struct IosListener {
    cb: NightjarStreamCallbacks,
    terminated: Arc<AtomicBool>,
    curtain: Arc<Mutex<Curtain>>,
}

impl IosListener {
    fn emit_terminated(&self, code: i32, msg: &str) {
        if self.terminated.swap(true, Ordering::SeqCst) {
            return;
        }
        if let Some(f) = self.cb.on_terminated {
            if let Ok(cstr) = CString::new(msg) {
                f(self.cb.user, code, cstr.as_ptr());
            } else {
                f(self.cb.user, code, std::ptr::null());
            }
        }
    }
}

impl Listener for IosListener {
    fn stage_starting(&self, stage: Stage) {
        if let Some(f) = self.cb.on_stage
            && let Ok(cstr) = CString::new(nightjar_policy::connect_text::stage_key_from_name(Some(stage.name())).as_str())
        {
            f(self.cb.user, cstr.as_ptr());
        }
    }

    fn stage_failed(&self, stage: Stage, error: i32) {
        self.emit_terminated(error, &format!("{} failed ({error})", stage.name()));
    }

    fn connection_terminated(&self, error_code: i32) {
        self.emit_terminated(error_code, &format!("Connection ended ({error_code})"));
    }

    fn control_event(&self, event: ControlEvent) {
        match event {
            ControlEvent::LaunchCurtain(state) => {
                if let Ok(mut curtain) = self.curtain.lock() { curtain.heard(Instant::now(), state); }
            }
            ControlEvent::Rumble {
                controller,
                low_frequency,
                high_frequency,
            } => {
                if let Some(f) = self.cb.on_rumble {
                    f(self.cb.user, controller, low_frequency, high_frequency);
                }
            }
            ControlEvent::CursorShape(shape) => {
                let Some(f) = self.cb.on_cursor_shape else {
                    return;
                };
                use nightjar_core::control::events::CursorShape;
                match shape {
                    CursorShape::Hide => f(self.cb.user, 0, 0, 0, 0, 0, 0, std::ptr::null(), 0),
                    CursorShape::Default => f(self.cb.user, 1, 0, 0, 0, 0, 0, std::ptr::null(), 0),
                    CursorShape::Show { id } => {
                        f(self.cb.user, 2, id, 0, 0, 0, 0, std::ptr::null(), 0)
                    }
                    CursorShape::Image {
                        id,
                        width,
                        height,
                        hotspot_x,
                        hotspot_y,
                        rgba,
                        ..
                    } => f(
                        self.cb.user,
                        3,
                        id,
                        width,
                        height,
                        hotspot_x,
                        hotspot_y,
                        rgba.as_ptr(),
                        rgba.len(),
                    ),
                }
            }
            ControlEvent::CursorPosition(pos) => {
                if let Some(f) = self.cb.on_cursor_position {
                    f(self.cb.user, pos.visible, pos.x_norm, pos.y_norm);
                }
            }
            _ => {}
        }
    }
}

struct AlwaysReplace;

impl ConfirmReplace for AlwaysReplace {
    fn confirm_replace(&self, _terminate_only: bool) -> ConfirmChoice {
        ConfirmChoice::Confirmed
    }
}

fn random_bytes<const N: usize>() -> Result<[u8; N], String> {
    use std::io::Read;
    let mut out = [0u8; N];
    let mut f = std::fs::File::open("/dev/urandom")
        .map_err(|e| format!("Could not read random bytes: {e}"))?;
    f.read_exact(&mut out)
        .map_err(|e| format!("Could not read random bytes: {e}"))?;
    Ok(out)
}

fn report_stage(cb: &NightjarStreamCallbacks, text: &str) {
    if let Some(f) = cb.on_stage
        && let Ok(cstr) = CString::new(text)
    {
        f(cb.user, cstr.as_ptr());
    }
}

/// Starts a streaming session for `app_id` on the paired PC `uuid`.
/// Always release the returned handle with `nightjar_ios_stream_stop`.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
/// Callback user data must remain valid until `nightjar_ios_stream_stop` returns;
/// callbacks must support calls from engine threads and must not unwind.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn nightjar_ios_stream_start(
    hosts: *const NightjarHosts,
    uuid: *const c_char,
    app_id: i32,
    width: i32,
    height: i32,
    fps: i32,
    bitrate_kbps: i32,
    hdr: bool,
    video_codec: i32,
    yuv444: bool,
    av1_supported: bool,
    audio_channels: i32,
    play_local_audio: bool,
    options: *const c_char,
    callbacks: NightjarStreamCallbacks,
) -> *mut NightjarStream {
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else {
        return std::ptr::null_mut();
    };
    let options = match text(options) {
        Some(json) => match serde_json::from_str::<StreamOptions>(json) { Ok(options) => options, Err(_) => return std::ptr::null_mut() },
        None => StreamOptions::default(),
    };
    let uuid = uuid.to_owned();
    let manager_pool = hosts.manager.pool().clone();
    let snapshot = hosts.manager.get_snapshot(&uuid);
    let interrupt = Arc::new(Interrupt::default());
    let worker_interrupt = Arc::clone(&interrupt);
    let network_hint = Arc::new(AtomicU8::new(0));
    let worker_network_hint = Arc::clone(&network_hint);
    let input = Arc::new(Mutex::new(None));
    let worker_input = Arc::clone(&input);
    let (mic_tx, mic_rx) = mpsc::sync_channel::<Vec<u8>>(16);
    let stats = Arc::new(Mutex::new(None));
    let worker_stats = Arc::clone(&stats);
    let terminated = Arc::new(AtomicBool::new(false));
    let health = Arc::new(Mutex::new(StreamHealth::default()));
    let worker_health = Arc::clone(&health);
    let health_started = Instant::now();
    let facts = StreamFacts { width: width.max(640) as u32, height: height.max(360) as u32,
        fps: fps.max(30) as u32, hdr, ten_bit: options.sdr_ten_bit, pyrowave: false,
        packed_from_memory: false, screen_width: width.max(640) as u32, screen_height: height.max(360) as u32 };
    let curtain = Arc::new(Mutex::new(Curtain::new(Instant::now())));
    let worker_curtain = Arc::clone(&curtain);
    let listener = Arc::new(IosListener {
        cb: callbacks,
        terminated: Arc::clone(&terminated),
        curtain: Arc::clone(&curtain),
    });

    let worker = thread::Builder::new()
        .name("nightjar-stream".into())
        .spawn(move || {
            let run = || -> Result<(), (i32, String)> {
                let snapshot = snapshot.ok_or((-1, "This PC is no longer known.".to_owned()))?;
                let cert_der = snapshot
                    .entry
                    .server_certificate_der()
                    .ok_or((-1, "This PC is not paired yet.".to_owned()))?;
                let shared = &snapshot.entry.shared;
                let (address, http_port) = snapshot
                    .active_endpoint
                    .as_ref()
                    .map(|ep| (ep.address.clone(), ep.port))
                    .unwrap_or_else(|| (shared.address.clone(), shared.http_port));
                let (client, _) = manager_pool
                    .take(&address, http_port, shared.https_port, Some(&cert_der))
                    .map_err(|e| (-1, e.to_string()))?;

                report_stage(&callbacks, "finding_pc");
                let info = client
                    .server_info_https()
                    .map_err(|e| (-1, e.to_string()))?;
                if let Ok(mut curtain) = worker_curtain.lock() {
                    curtain.offered(info.capabilities.has(nightjar_core::http::Feature::LaunchCurtain));
                }
                if !info.paired {
                    return Err((-1, "This device is no longer paired with the PC.".to_owned()));
                }

                let ri_key: [u8; 16] = random_bytes().map_err(|e| (-1, e))?;
                let ri_key_id = i32::from_be_bytes(random_bytes().map_err(|e| (-1, e))?) & 0x7FFF_FFFF;
                let audio_cfg = match audio_channels {
                    6 => AudioConfiguration::SURROUND_51,
                    8 => AudioConfiguration::SURROUND_71,
                    _ => AudioConfiguration::STEREO,
                };
                let launch = LaunchRequest {
                    app_id,
                    app_uuid: String::new(),
                    role: AppRole::Stream,
                    width: width.max(640) as u32,
                    height: height.max(360) as u32,
                    fps: fps.max(30) as u32,
                    client_refresh_rate_x100: (fps.max(30) * 100) as u32,
                    hdr,
                    audio: audio_cfg,
                    ri_key,
                    ri_key_id,
                    sops: true,
                    play_local_audio,
                    gamepad_mask: 1,
                    persist_gamepads: false,
                    virtual_display: false,
                    launch_curtain: true,
                    party_audio: true,
                    ..Default::default()
                };
                let target = LaunchTarget {
                    app_id,
                    app_uuid: String::new(),
                    app_name: String::new(),
                    control: AppControl::None,
                    role: AppRole::Stream,
                    monitor_resume: false,
                    small_stream_input_only: false,
                    mic_only: false,
                };
                let opts = LaunchFlowOptions {
                    join_running: false,
                    resume_only: false,
                    allow_idle_session_end: false,
                    never_replace: false,
                    hdr,
                };

                report_stage(&callbacks, "starting_app");
                let transport = HostClientLaunch {
                    client: &client,
                    request: launch,
                    info: &info,
                };
                let launched = match execute_launch_or_resume(
                    &transport,
                    &info,
                    &target,
                    opts,
                    &AlwaysReplace,
                ) {
                    Ok(LaunchOutcome::Started { launched, .. }) => launched,
                    Ok(LaunchOutcome::ActionCompleted(msg)) => return Err((0, msg)),
                    Ok(LaunchOutcome::StoppedAutomaticStart) => {
                        return Err((-1, "Launch cancelled.".to_owned()));
                    }
                    Err(e) => return Err((-1, format!("{e:?}"))),
                };

                if worker_interrupt.is_interrupted() {
                    return Ok(());
                }

                // video_codec: 0 = Auto, 1 = H.264, 2 = HEVC, 3 = AV1
                let mut formats = match video_codec {
                    1 => VIDEO_FORMAT_H264,
                    2 => VIDEO_FORMAT_H265,
                    3 if av1_supported => VIDEO_FORMAT_AV1_MAIN8,
                    3 => VIDEO_FORMAT_H265,
                    _ => {
                        let mut f = VIDEO_FORMAT_H264 | VIDEO_FORMAT_H265;
                        if av1_supported {
                            f |= VIDEO_FORMAT_AV1_MAIN8;
                        }
                        f
                    }
                };
                if (hdr || options.sdr_ten_bit) && video_codec != 1 {
                    if formats & VIDEO_FORMAT_H265 != 0 {
                        formats |= VIDEO_FORMAT_H265_MAIN10;
                    }
                    if formats & VIDEO_FORMAT_AV1_MAIN8 != 0 {
                        formats |= VIDEO_FORMAT_AV1_MAIN10;
                    }
                }
                if yuv444 {
                    if formats & VIDEO_FORMAT_H264 != 0 {
                        formats |= VIDEO_FORMAT_H264_HIGH8_444;
                    }
                    if formats & VIDEO_FORMAT_H265 != 0 {
                        formats |= VIDEO_FORMAT_H265_REXT8_444;
                        if hdr {
                            formats |= VIDEO_FORMAT_H265_REXT10_444;
                        }
                    }
                    if formats & VIDEO_FORMAT_AV1_MAIN8 != 0 {
                        formats |= VIDEO_FORMAT_AV1_HIGH8_444;
                        if hdr {
                            formats |= VIDEO_FORMAT_AV1_HIGH10_444;
                        }
                    }
                }
                let mut iv = [0u8; 16];
                iv[..4].copy_from_slice(&ri_key_id.to_be_bytes());
                let stream = StreamConfig {
                    width: width.max(640),
                    height: height.max(360),
                    fps: fps.max(30),
                    bitrate_kbps: if options.automatic_bitrate { nightjar_policy::bitrate::default_kbps(width.max(640) as u32, height.max(360) as u32, fps.max(30) as u32) as i32 } else { bitrate_kbps.max(2000) },
                    packet_size: 1392,
                    audio: audio_cfg,
                    supported_video_formats: formats,
                    client_refresh_rate_x100: fps.max(30) * 100,
                    color_space: if hdr { COLORSPACE_REC_2020 } else { COLORSPACE_REC_709 },
                    color_range: if options.full_range { COLOR_RANGE_FULL } else { COLOR_RANGE_LIMITED },
                    encryption_flags: ENCFLG_AUDIO,
                    remote_input_aes_key: ri_key,
                    remote_input_aes_iv: iv,
                    video_capabilities: 0,
                    audio_capabilities: 0,
                    ..Default::default()
                };
                let config = SessionConfig {
                    stream,
                    location: Location::Auto,
                    network_grace: Duration::from_millis(nightjar_policy::recovery::network_grace_ms(options.network_grace_ms).into()),
                    receive_coalescing: true,
                    ..Default::default()
                };
                let host = HostInfo {
                    address,
                    app_version: info
                        .app_version
                        .clone()
                        .unwrap_or_else(|| "7.1.431.-1".into()),
                    rtsp_session_url: launched.rtsp_session_url,
                    server_codec_mode_support: if info.server_codec_mode_support != 0 {
                        info.server_codec_mode_support
                    } else {
                        SCM_H264
                    },
                };

                let session = Session::start(
                    &host,
                    config,
                    Box::new(IosVideoDecoder { cb: callbacks }),
                    Box::new(IosAudioRenderer { cb: callbacks }),
                    listener.clone(),
                    &worker_interrupt,
                )
                .map_err(|e| (e.code, format!("Stream start failed ({:?}: {})", e.stage, e.code)))?;

                if let Ok(mut guard) = worker_input.lock() {
                    *guard = Some(session.input_handle());
                }

                let mut last_health_frames = 0u64;
                let mut last_health_drops = 0u64;
                let mut last_picture_ms = 0u64;
                let mut tick: u32 = 0;
                while !worker_interrupt.is_interrupted() && !session.host_said_goodbye() {
                    while let Ok(pkt) = mic_rx.try_recv() {
                        let _ = session.send_microphone(&pkt);
                    }
                    let pending_net = worker_network_hint.swap(0, Ordering::AcqRel);
                    if pending_net != 0 {
                        let metered = pending_net == 2;
                        let _ = session.network_changed(NetworkHint { metered });
                    }
                    if tick.is_multiple_of(5) {
                        let s = session.stats();
                        let (rtt_ms, rtt_var_ms) = s
                            .rtt
                            .map(|(r, v)| (r.as_secs_f32() * 1000.0, v.as_secs_f32() * 1000.0))
                            .unwrap_or((-1.0, 0.0));
                        if tick.is_multiple_of(20) {
                            let now_ms = health_started.elapsed().as_millis() as u64;
                            let frames = s.video.frames_completed.saturating_sub(last_health_frames);
                            let drops = s.video.frame_drops.saturating_sub(last_health_drops);
                            if frames > 0 { last_picture_ms = now_ms; }
                            if let Ok(mut health) = worker_health.lock() {
                                health.add(&nightjar_policy::stats::Stats {
                                    now_ms, recent_video: last_picture_ms > 0 && now_ms.saturating_sub(last_picture_ms) < 2000,
                                    fps: fps.max(30) as u32,
                                    loss_percent: (frames + drops > 0).then(|| drops as f32 * 100.0 / (frames + drops) as f32),
                                    received_fps: Some(frames as f32),
                                    ..Default::default()
                                });
                            }
                            last_health_frames = s.video.frames_completed;
                            last_health_drops = s.video.frame_drops;
                        }
                        let snap = NightjarStreamStats {
                            rtt_ms,
                            rtt_var_ms,
                            frames_completed: s.video.frames_completed,
                            frame_drops: s.video.frame_drops,
                            packets_received: s.video.packets_received,
                            packets_recovered: s.video.packets_recovered,
                            decode_queue_len: s.decode_queue_len as u32,
                            audio_queue_len: s.audio_queue_len as u32,
                        };
                        if let Ok(mut guard) = worker_stats.lock() {
                            *guard = Some(snap);
                        }
                    }
                    tick = tick.wrapping_add(1);
                    thread::sleep(Duration::from_millis(50));
                }

                if let Ok(mut guard) = worker_stats.lock() {
                    *guard = None;
                }
                if let Ok(mut guard) = worker_input.lock() {
                    *guard = None;
                }
                Ok(())
            };

            match run() {
                Ok(()) => listener.emit_terminated(0, ""),
                Err((code, msg)) => listener.emit_terminated(code, &msg),
            }
        });

    match worker {
        Ok(worker) => Box::into_raw(Box::new(NightjarStream {
            interrupt,
            network_hint,
            input,
            mic_tx,
            stats,
            curtain,
            button_map: Mutex::default(),
            health, health_started, facts,
            worker: Some(worker),
        })),
        Err(_) => std::ptr::null_mut(),
    }
}

/// Shared Stream Doctor diagnosis from real receive samples and optional host measurements.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_doctor(stream: *const NightjarStream, host_json: *const c_char) -> *mut c_char {
    // SAFETY: the caller keeps this stream live until the diagnosis returns.
    let Some(stream) = (unsafe { stream.as_ref() }) else { return std::ptr::null_mut(); };
    let Ok(mut health) = stream.health.lock() else { return std::ptr::null_mut(); };
    let report = health.report(stream.health_started.elapsed().as_millis() as u64);
    let host: Option<nightjar_core::http::native_api::doctor::DoctorSnapshot> = crate::text(host_json).and_then(|json| serde_json::from_str(json).ok());
    let can = doctor_v2::Abilities {
        bitrate: host.as_ref().is_some_and(|h| h.eligible_remedies.iter().any(|r| r.configurable && r.id == nightjar_core::http::native_api::doctor::RemedyId::BitrateStepdown)),
        live_kbps: host.as_ref().and_then(|h| h.encoder.as_ref()).map_or(0, |e| e.live_bitrate_kbps),
        resize: false,
    };
    let device = doctor_v2::DeviceFacts { platform: doctor_v2::Platform::Ios, constrained: true,
        metalfx: false, upscaler: doctor_v2::ActiveUpscaler::Off, receive_buffer: None };
    crate::json_out(&doctor_v2::diagnose(&report, host.as_ref(), &stream.facts, &device, &can))
}

/// Shared launch-curtain state; 0 polls, 1 marks first picture, 2 lifts locally.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_curtain(stream: *const NightjarStream, action: u8) -> *mut c_char {
    // SAFETY: the caller keeps this stream live until the call returns.
    let Some(stream) = (unsafe { stream.as_ref() }) else { return std::ptr::null_mut(); };
    let Ok(mut curtain) = stream.curtain.lock() else { return std::ptr::null_mut(); };
    let now = Instant::now();
    let notify = action == 2 && curtain.host_dismissible();
    match action { 1 => curtain.picture(now), 2 => { curtain.dismiss(); }, _ => {} }
    curtain.tick(now);
    let view = curtain.view();
    let attention = view.attention.map(|a| serde_json::json!({
        "text": a.words.en, "launcher": a.launcher.unwrap_or(""), "title": a.title,
    }));
    crate::json_out(&serde_json::json!({
        "down": curtain.down(), "stage": view.stage.map(|w| w.en),
        "dismissible": view.dismissible, "attention": attention, "notify_host": notify,
    }))
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null `opus_data` must be readable for `len` bytes during the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_send_microphone(
    stream: *const NightjarStream,
    opus_data: *const u8,
    len: usize,
) {
    // SAFETY: caller passes a valid `NightjarStream` pointer and `opus_data` of `len` bytes.
    let Some(stream) = (unsafe { stream.as_ref() }) else {
        return;
    };
    if opus_data.is_null() || len == 0 {
        return;
    }
    let bytes = unsafe { std::slice::from_raw_parts(opus_data, len) };
    let _ = stream.mic_tx.try_send(bytes.to_vec());
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_network_changed(
    stream: *const NightjarStream,
    metered: bool,
) {
    // SAFETY: caller passes a valid `NightjarStream` pointer or null.
    let Some(stream) = (unsafe { stream.as_ref() }) else {
        return;
    };
    stream
        .network_hint
        .store(if metered { 2 } else { 1 }, Ordering::Release);
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// A non-null stats output must point to writable, aligned storage.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_stats(
    stream: *const NightjarStream,
    out_stats: *mut NightjarStreamStats,
) -> bool {
    // SAFETY: caller passes a valid `NightjarStream` pointer and writable `out_stats` or null.
    let (Some(stream), Some(out)) = (unsafe { stream.as_ref() }, unsafe { out_stats.as_mut() })
    else {
        return false;
    };
    let Some(snap) = stream.stats.lock().ok().and_then(|g| *g) else {
        return false;
    };
    *out = snap;
    true
}

/// Signals the stream to stop, waits for its worker thread to exit, and frees the handle.
/// # Safety
/// The non-null pointer must be an allocation returned by this library, released
/// exactly once with no concurrent users.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_stop(stream: *mut NightjarStream) {
    if stream.is_null() {
        return;
    }
    // SAFETY: `stream` came from `nightjar_ios_stream_start` and is freed once.
    let mut stream = unsafe { Box::from_raw(stream) };
    if let Ok(mut guard) = stream.input.lock() {
        *guard = None;
    }
    stream.interrupt.interrupt();
    if let Some(worker) = stream.worker.take() {
        let _ = worker.join();
    }
}

fn with_input(stream: *const NightjarStream, f: impl FnOnce(&mut nightjar_core::input::InputQueue)) {
    // SAFETY: caller passes a valid `NightjarStream` pointer or null.
    let Some(stream) = (unsafe { stream.as_ref() }) else {
        return;
    };
    let handle = stream.input.lock().ok().and_then(|g| g.clone());
    if let Some(handle) = handle {
        handle.input(f);
    }
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_send_mouse_move(
    stream: *const NightjarStream,
    dx: i16,
    dy: i16,
) {
    with_input(stream, |q| {
        let _ = q.send_mouse_move(dx, dy);
    });
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_send_mouse_position(
    stream: *const NightjarStream,
    x: i16,
    y: i16,
    width: i16,
    height: i16,
) {
    with_input(stream, |q| {
        let _ = q.send_mouse_position(x, y, width, height);
    });
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn nightjar_ios_stream_send_touch(
    stream: *const NightjarStream,
    event: u8,
    pointer_id: u32,
    x: f32,
    y: f32,
    pressure_or_distance: f32,
    contact_major: f32,
    contact_minor: f32,
    rotation: u16,
) {
    with_input(stream, |q| {
        let _ = q.send_touch(
            event,
            pointer_id,
            x,
            y,
            pressure_or_distance,
            contact_major,
            contact_minor,
            rotation,
        );
    });
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_send_mouse_button(
    stream: *const NightjarStream,
    button: u8,
    down: bool,
) {
    with_input(stream, |q| {
        let _ = q.send_mouse_button(button, down);
    });
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_send_high_res_scroll(
    stream: *const NightjarStream,
    amount: i16,
) {
    with_input(stream, |q| {
        let _ = q.send_high_res_scroll(amount);
    });
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_send_keyboard(
    stream: *const NightjarStream,
    key_code: u16,
    down: bool,
    modifiers: u8,
    flags: u8,
) {
    with_input(stream, |q| {
        let _ = q.send_keyboard(key_code, down, modifiers, flags);
    });
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_send_text(
    stream: *const NightjarStream,
    text_ptr: *const c_char,
) {
    let Some(s) = text(text_ptr) else {
        return;
    };
    with_input(stream, |q| {
        let _ = q.send_text(s);
    });
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_mapped_buttons(stream: *const NightjarStream, buttons: u32) -> u32 {
    // SAFETY: the stream is held by the caller until this input call returns.
    unsafe { stream.as_ref() }.and_then(|s| s.button_map.lock().ok().map(|m| m.apply_flags(buttons))).unwrap_or(buttons)
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_stream_set_button_map(stream: *const NightjarStream, raw: *const c_char) {
    // SAFETY: caller retains the stream through this call.
    if let Some(stream) = unsafe { stream.as_ref() } && let Ok(mut map) = stream.button_map.lock() {
        *map = nightjar_policy::controller::maps::ButtonMap::deserialize(crate::text(raw));
    }
}

/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn nightjar_ios_stream_send_controller(
    stream: *const NightjarStream,
    number: u16,
    active_mask: u16,
    buttons: u32,
    left_trigger: u8,
    right_trigger: u8,
    left_stick_x: i16,
    left_stick_y: i16,
    right_stick_x: i16,
    right_stick_y: i16,
) {
    with_input(stream, |q| {
        let _ = q.send_controller(
            number,
            active_mask,
            buttons,
            left_trigger,
            right_trigger,
            (left_stick_x, left_stick_y),
            (right_stick_x, right_stick_y),
        );
    });
}

#[cfg(test)]
mod ios_options_tests {
    use super::*;
    #[test]
    fn absent_options_preserve_existing_stream_defaults() {
        let options: StreamOptions = serde_json::from_str("{}").unwrap();
        assert!(!options.automatic_bitrate && !options.full_range && !options.sdr_ten_bit);
        assert_eq!(options.network_grace_ms, 3000);
        assert_eq!(nightjar_policy::recovery::network_grace_ms(options.network_grace_ms), 3000);
        assert!(serde_json::from_str::<StreamOptions>(r#"{"network_grace_ms":-1}"#).is_err());
        assert!(serde_json::from_str::<StreamOptions>(r#"{"unknown":true}"#).is_err());
    }
}
