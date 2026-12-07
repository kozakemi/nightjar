//! C ABI from the iOS/iPadOS app to the shared engine (see `include/nightjar_ios.h`).
//!
//! The SwiftUI app owns UI, VideoToolbox decode, Metal presentation and audio output; this
//! crate exposes the engine (`nightjar-core`) and the shared decisions (`nightjar-policy`).
//! It mirrors `protocol/android/`, which does the same through JNI.

use std::ffi::{c_char, CStr, CString};
use std::path::Path;

use nightjar_core::hosts::manager::{HostManager, HostSnapshot};
use nightjar_core::hosts::HostEntry;
use nightjar_core::hosts::pairing::{PairSecret, execute_pair_checked};
use nightjar_core::http::HostClient;

pub mod stream;
mod ui;
mod host_ui;

/// NUL-terminated crate version, valid for the life of the process.
const VERSION: &CStr = match CStr::from_bytes_with_nul(concat!(env!("CARGO_PKG_VERSION"), "\0").as_bytes()) {
    Ok(version) => version,
    Err(_) => panic!("version contains NUL"),
};

/// Returns the engine version as a static C string; the caller must not free it.
#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_version() -> *const c_char {
    VERSION.as_ptr()
}

/// Opaque engine handle: the host registry and its pollers.
pub struct NightjarHosts {
    manager: HostManager,
}

fn text<'a>(ptr: *const c_char) -> Option<&'a str> {
    if ptr.is_null() {
        return None;
    }
    // SAFETY: the caller passes a NUL-terminated string that outlives the call.
    unsafe { CStr::from_ptr(ptr) }.to_str().ok()
}

fn json_out<T: serde::Serialize>(value: &T) -> *mut c_char {
    serde_json::to_string(value)
        .ok()
        .and_then(|json| CString::new(json).ok())
        .map_or(std::ptr::null_mut(), CString::into_raw)
}

/// Opens the host registry stored in `config_dir`; null when the directory or identity fails.
/// Release with `nightjar_ios_hosts_free`.
/// # Safety
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_open(config_dir: *const c_char) -> *mut NightjarHosts {
    let Some(dir) = text(config_dir) else {
        return std::ptr::null_mut();
    };
    match HostManager::open(Path::new(dir), None) {
        Ok(manager) => Box::into_raw(Box::new(NightjarHosts { manager })),
        Err(_) => std::ptr::null_mut(),
    }
}

/// Stops polling and releases the handle. Null is ignored.
/// # Safety
/// The non-null pointer must be an allocation returned by this library, released
/// exactly once with no concurrent users.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_free(hosts: *mut NightjarHosts) {
    if hosts.is_null() {
        return;
    }
    // SAFETY: the pointer came from `nightjar_ios_hosts_open` and is freed once.
    let hosts = unsafe { Box::from_raw(hosts) };
    hosts.manager.shutdown();
}

/// Frees a string returned by this library. Null is ignored.
/// # Safety
/// The non-null pointer must be an allocation returned by this library, released
/// exactly once with no concurrent users.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_string_free(string: *mut c_char) {
    if !string.is_null() {
        // SAFETY: the pointer came from `CString::into_raw` in this library.
        drop(unsafe { CString::from_raw(string) });
    }
}

/// All known hosts as a JSON array of `HostSnapshot`; free with `nightjar_ios_string_free`.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_snapshots(hosts: *const NightjarHosts) -> *mut c_char {
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let Some(hosts) = (unsafe { hosts.as_ref() }) else {
        return std::ptr::null_mut();
    };
    json_out(&hosts.manager.snapshots())
}

/// Starts background reachability polling of every host.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_start_polling(hosts: *const NightjarHosts) {
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    if let Some(hosts) = unsafe { hosts.as_ref() } {
        hosts.manager.start_polling();
    }
}

/// Stops background polling.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_stop_polling(hosts: *const NightjarHosts) {
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    if let Some(hosts) = unsafe { hosts.as_ref() } {
        hosts.manager.stop_polling();
    }
}

/// Adds a host from a `HostEntry` JSON object, contacting it first (blocks). Returns its
/// `HostSnapshot` JSON, or null when it is unreachable or the JSON is invalid.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_add(hosts: *const NightjarHosts, entry_json: *const c_char) -> *mut c_char {
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let Some(hosts) = (unsafe { hosts.as_ref() }) else {
        return std::ptr::null_mut();
    };
    let Some(entry) = text(entry_json).and_then(|json| serde_json::from_str::<HostEntry>(json).ok()) else {
        return std::ptr::null_mut();
    };
    hosts.manager.add_computer_blocking(entry).map_or(std::ptr::null_mut(), |snapshot| json_out(&snapshot))
}

/// Adds a PC typed in by address (blocks while it is contacted; call off the main thread).
/// `port` 0 means the default HTTP port 47989. Returns the `HostSnapshot` JSON, or null when
/// the PC did not answer.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_add_address(
    hosts: *const NightjarHosts,
    address: *const c_char,
    port: u16,
) -> *mut c_char {
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(address)) = (unsafe { hosts.as_ref() }, text(address)) else {
        return std::ptr::null_mut();
    };
    let mut entry = HostEntry::default();
    entry.shared.address = address.trim().to_owned();
    entry.shared.http_port = if port == 0 { 47989 } else { port };
    entry.shared.manual = true;
    hosts.manager.add_computer_blocking(entry).map_or(std::ptr::null_mut(), |snapshot| json_out(&snapshot))
}

/// Pairs with the PC `uuid` using the PIN the person types into the PC (blocks; call off the
/// main thread). Returns null on success, otherwise a message to show, which the caller frees
/// with `nightjar_ios_string_free`.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_pair(hosts: *const NightjarHosts, uuid: *const c_char, pin: *const c_char) -> *mut c_char {
    let Some(pin) = text(pin) else { return c"Invalid arguments.".to_owned().into_raw(); };
    pair_secret(hosts, uuid, PairSecret::Pin(pin.to_owned()))
}

/// One-time PIN/passphrase pairing uses the same checked certificate flow.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_pair_otp(hosts: *const NightjarHosts, uuid: *const c_char, pin: *const c_char, passphrase: *const c_char) -> *mut c_char {
    let (Some(pin), Some(passphrase)) = (text(pin), text(passphrase)) else { return c"Invalid arguments.".to_owned().into_raw(); };
    pair_secret(hosts, uuid, PairSecret::OneTime { pin: pin.to_owned(), passphrase: passphrase.to_owned() })
}

/// Read-only capability probe before pairing; no secret is sent by this call.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_pairing_otp_offered(hosts: *const NightjarHosts, uuid: *const c_char) -> bool {
    // SAFETY: a non-null handle remains live until the worker returns.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else { return false; };
    let Some(known) = hosts.manager.get_snapshot(uuid) else { return false; };
    let shared = &known.entry.shared;
    let Ok((client, _)) = hosts.manager.pool().take(&shared.address, shared.http_port, shared.https_port, None) else { return false; };
    client.server_info(false).is_ok_and(|info| info.capabilities.has(nightjar_core::http::Feature::OtpPairing))
}

fn pair_secret(hosts: *const NightjarHosts, uuid: *const c_char, secret: PairSecret) -> *mut c_char {
    fn message(text: impl Into<Vec<u8>>) -> *mut c_char {
        CString::new(text).map_or(std::ptr::null_mut(), CString::into_raw)
    }
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else {
        return message("Invalid arguments.");
    };
    let manager = &hosts.manager;
    let Some(known) = manager.get_snapshot(uuid) else {
        return message("This PC is no longer known.");
    };
    let shared = &known.entry.shared;
    let client = match manager.pool().take(&shared.address, shared.http_port, shared.https_port, None) {
        Ok((client, _)) => client,
        Err(error) => return message(error.to_string()),
    };
    if matches!(secret, PairSecret::OneTime { .. }) {
        match client.server_info(false) {
            Ok(info) if info.capabilities.has(nightjar_core::http::Feature::OtpPairing) => {},
            _ => return message("This PC does not offer one-time PIN pairing."),
        }
    }
    let der = match execute_pair_checked(&client, &secret, false, false, &[]) {
        Ok(der) => der,
        Err(failure) => return message(format!("{failure:?}")),
    };
    let mut entry = HostEntry::default();
    entry.set_server_certificate_der(Some(&der));
    if let Err(error) = manager.set_server_certificate_pem(uuid, entry.shared.server_certificate.as_deref()) {
        return message(error.to_string());
    }
    manager.poll_host(uuid, true);
    std::ptr::null_mut()
}

/// Adds and pairs a PC from a `rubylight://pair?...` QR link (blocks; call off the main thread).
/// Returns null on success, else an error message to free with `nightjar_ios_string_free`.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_pair_uri(
    hosts: *const NightjarHosts,
    uri_ptr: *const c_char,
) -> *mut c_char {
    fn message(text: impl Into<Vec<u8>>) -> *mut c_char {
        CString::new(text).map_or(std::ptr::null_mut(), CString::into_raw)
    }
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(raw_uri)) = (unsafe { hosts.as_ref() }, text(uri_ptr)) else {
        return message("Invalid arguments.");
    };
    let extracted = rubylight_protocol::pairing_uri::PairingUri::extract(raw_uri).unwrap_or(raw_uri.trim());
    let Some(parsed) = rubylight_protocol::pairing_uri::PairingUri::parse(extracted) else {
        return message("Not a valid Nightjar pairing link.");
    };
    let mut entry = HostEntry::default();
    entry.shared.address = parsed.host.clone();
    entry.shared.http_port = parsed.port;
    entry.shared.manual = true;
    let Some(snapshot) = hosts.manager.add_computer_blocking(entry) else {
        return message("Could not reach that PC.");
    };
    let uuid = snapshot.entry.shared.unique_id.clone();
    let shared = &snapshot.entry.shared;
    let client = match hosts.manager.pool().take(&shared.address, shared.http_port, shared.https_port, None) {
        Ok((client, _)) => client,
        Err(error) => return message(error.to_string()),
    };
    let der = match execute_pair_checked(&client, &PairSecret::Link(Box::new(parsed)), false, false, &[]) {
        Ok(der) => der,
        Err(failure) => return message(format!("{failure:?}")),
    };
    let mut cert_entry = HostEntry::default();
    cert_entry.set_server_certificate_der(Some(&der));
    if let Err(error) = hosts.manager.set_server_certificate_pem(&uuid, cert_entry.shared.server_certificate.as_deref()) {
        return message(error.to_string());
    }
    hosts.manager.poll_host(&uuid, true);
    std::ptr::null_mut()
}

/// Sends Wake-on-LAN magic packets for a known PC; returns null on success, else an error message.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_wake(
    hosts: *const NightjarHosts,
    uuid: *const c_char,
) -> *mut c_char {
    fn message(text: impl Into<Vec<u8>>) -> *mut c_char {
        CString::new(text).map_or(std::ptr::null_mut(), CString::into_raw)
    }
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else {
        return message("Invalid arguments.");
    };
    let Some(snapshot) = hosts.manager.get_snapshot(uuid) else {
        return message("This PC is no longer known.");
    };
    let shared = &snapshot.entry.shared;
    let mut endpoints = vec![(shared.address.clone(), shared.http_port)];
    if let Some(ep) = &snapshot.active_endpoint {
        endpoints.push((ep.address.clone(), ep.port));
    }
    let wake_host = nightjar_core::wol::WakeHost {
        mac: shared.mac.as_deref(),
        endpoints: &endpoints,
        wake_macs: &shared.wake_macs,
        wake_broadcasts: &shared.wake_broadcasts,
        own_wake_macs: &shared.own_wake_macs,
        fallback_http_port: shared.http_port,
    };
    let plan = match nightjar_core::wol::plan(&wake_host, &nightjar_core::wol::Links::default()) {
        Ok(p) => p,
        Err(err) => return message(err),
    };
    match nightjar_core::wol::send_udp(&plan) {
        Ok(()) => std::ptr::null_mut(),
        Err(err) => message(err),
    }
}

/// Sends a PC power action (`0` = sleep, `1` = restart, `2` = shutdown); returns null on success,
/// else an error message to free with `nightjar_ios_string_free`.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_power(
    hosts: *const NightjarHosts,
    uuid: *const c_char,
    action: i32,
) -> *mut c_char {
    fn message(text: impl Into<Vec<u8>>) -> *mut c_char {
        CString::new(text).map_or(std::ptr::null_mut(), CString::into_raw)
    }
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else {
        return message("Invalid arguments.");
    };
    let (_, client) = match pinned_client(&hosts.manager, uuid) {
        Ok(pair) => pair,
        Err(msg) => return message(msg),
    };
    match action {
        0 => {
            let reply = match client.power_capabilities() {
                Ok(r) => r,
                Err(e) => return message(e.to_string()),
            };
            let Some(token) = reply.token else {
                let msg = if reply.message.is_empty() {
                    "Sleep is not available on this PC right now.".to_owned()
                } else {
                    reply.message
                };
                return message(msg);
            };
            match client.sleep(&token) {
                Ok(_) => std::ptr::null_mut(),
                Err(e) => message(e.to_string()),
            }
        }
        1 | 2 => {
            let pc_action = if action == 1 {
                nightjar_core::http::PcPower::Restart
            } else {
                nightjar_core::http::PcPower::ShutDown
            };
            let offer = match client.pc_power() {
                Ok(o) => o,
                Err(e) => return message(e.to_string()),
            };
            let Some(token) = offer.token else {
                return message("This PC did not offer a power token.");
            };
            match client.power_pc(pc_action, &token) {
                Ok(()) => std::ptr::null_mut(),
                Err(e) => message(e.to_string()),
            }
        }
        _ => message("Unknown power action."),
    }
}

/// Saves an Instant Replay clip on `uuid`; returns null on success, else an error message.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_dvr_clip(
    hosts: *const NightjarHosts,
    uuid: *const c_char,
) -> *mut c_char {
    fn message(text: impl Into<Vec<u8>>) -> *mut c_char {
        CString::new(text).map_or(std::ptr::null_mut(), CString::into_raw)
    }
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else {
        return message("Invalid arguments.");
    };
    let (_, client) = match pinned_client(&hosts.manager, uuid) {
        Ok(pair) => pair,
        Err(msg) => return message(msg),
    };
    match client.save_dvr_clip(None) {
        Ok(_) => std::ptr::null_mut(),
        Err(e) => message(e.to_string()),
    }
}

/// Starts (`start = true`) or stops (`start = false`) DVR recording on `uuid`; returns null on success.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_dvr_record(
    hosts: *const NightjarHosts,
    uuid: *const c_char,
    start: bool,
) -> *mut c_char {
    fn message(text: impl Into<Vec<u8>>) -> *mut c_char {
        CString::new(text).map_or(std::ptr::null_mut(), CString::into_raw)
    }
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else {
        return message("Invalid arguments.");
    };
    let (_, client) = match pinned_client(&hosts.manager, uuid) {
        Ok(pair) => pair,
        Err(msg) => return message(msg),
    };
    let action = if start {
        nightjar_core::http::native_api::dvr::RecordAction::Start
    } else {
        nightjar_core::http::native_api::dvr::RecordAction::Stop
    };
    match client.dvr_record(action) {
        Ok(_) => std::ptr::null_mut(),
        Err(e) => message(e.to_string()),
    }
}

/// Suspends (`suspend = true`) or resumes (`suspend = false`) the running game on `uuid`.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_suspend(
    hosts: *const NightjarHosts,
    uuid: *const c_char,
    suspend: bool,
) -> *mut c_char {
    fn message(text: impl Into<Vec<u8>>) -> *mut c_char {
        CString::new(text).map_or(std::ptr::null_mut(), CString::into_raw)
    }
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else {
        return message("Invalid arguments.");
    };
    let (_, client) = match pinned_client(&hosts.manager, uuid) {
        Ok(pair) => pair,
        Err(msg) => return message(msg),
    };
    let res = if suspend {
        client.suspend_game()
    } else {
        client.resume_game()
    };
    match res {
        Ok(status) => {
            if status.state == nightjar_core::http::native_api::quick_suspend::SuspendState::Refused {
                let msg = status.message.unwrap_or_else(|| "Refused by host.".to_owned());
                message(msg)
            } else {
                std::ptr::null_mut()
            }
        }
        Err(e) => message(e.to_string()),
    }
}

#[derive(serde::Serialize)]
struct LinkTestJson {
    ok: bool,
    latency_ms: f64,
    #[serde(skip_serializing_if = "Option::is_none")]
    bandwidth_mbps: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
}

/// Runs a latency & link bandwidth test against `uuid`; returns JSON (`LinkTestJson`).
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_link_test(
    hosts: *const NightjarHosts,
    uuid: *const c_char,
) -> *mut c_char {
    let fail = |msg: String| {
        json_out(&LinkTestJson {
            ok: false,
            latency_ms: -1.0,
            bandwidth_mbps: None,
            error: Some(msg),
        })
    };
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else {
        return fail("Invalid arguments.".to_owned());
    };
    let (_, client) = match pinned_client(&hosts.manager, uuid) {
        Ok(pair) => pair,
        Err(msg) => return fail(msg),
    };
    let latency_ms = match client.probe_server_latency(std::time::Duration::from_secs(3)) {
        Ok(ms) => ms,
        Err(e) => return fail(e.to_string()),
    };
    let bandwidth_mbps = client
        .server_info_https()
        .ok()
        .and_then(|info| client.probe_link(&info).ok());
    json_out(&LinkTestJson {
        ok: true,
        latency_ms,
        bandwidth_mbps,
        error: None,
    })
}

/// Removes a host by uuid; returns false when it failed.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_remove(hosts: *const NightjarHosts, uuid: *const c_char) -> bool {
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else {
        return false;
    };
    hosts.manager.remove_computer(uuid).is_ok()
}

#[derive(serde::Serialize)]
struct AppEntryJson {
    id: i32,
    name: String,
    uuid: String,
    hdr_supported: bool,
    art_version: String,
    running: bool,
    collections: Vec<String>,
    metadata: Option<serde_json::Value>,
}

#[derive(serde::Serialize)]
struct AppsReplyJson {
    ok: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
    running_game_id: i32,
    #[serde(skip_serializing_if = "Option::is_none")]
    running_game_uuid: Option<String>,
    apps: Vec<AppEntryJson>,
}

pub(crate) fn pinned_client(manager: &HostManager, uuid: &str) -> Result<(HostSnapshot, HostClient), String> {
    let snapshot = manager
        .get_snapshot(uuid)
        .ok_or_else(|| "This PC is no longer known.".to_owned())?;
    let cert_der = snapshot.entry.server_certificate_der();
    if cert_der.is_none() {
        return Err("This PC is not paired yet.".to_owned());
    }
    let shared = &snapshot.entry.shared;
    let (address, http_port) = snapshot
        .active_endpoint
        .as_ref()
        .map(|ep| (ep.address.as_str(), ep.port))
        .unwrap_or((shared.address.as_str(), shared.http_port));
    let (client, _) = manager
        .pool()
        .take(address, http_port, shared.https_port, cert_der.as_deref())
        .map_err(|e| e.to_string())?;
    Ok((snapshot, client))
}

/// Fetches the paired PC's app list over HTTPS (blocks; call off the main thread).
/// Returns JSON (`AppsReplyJson`); free with `nightjar_ios_string_free`.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_apps(
    hosts: *const NightjarHosts,
    uuid: *const c_char,
) -> *mut c_char {
    let fail = |msg: String| {
        json_out(&AppsReplyJson {
            ok: false,
            error: Some(msg),
            running_game_id: 0,
            running_game_uuid: None,
            apps: Vec::new(),
        })
    };
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else {
        return fail("Invalid arguments.".to_owned());
    };
    let (_, client) = match pinned_client(&hosts.manager, uuid) {
        Ok(pair) => pair,
        Err(msg) => return fail(msg),
    };
    let info = match client.server_info_https() {
        Ok(info) => info,
        Err(e) => return fail(e.to_string()),
    };
    if !info.paired {
        return fail("This device is no longer paired with the PC. Pair it again.".to_owned());
    }
    let mut apps = match client.app_list(&info.capabilities) {
        Ok(apps) => apps,
        Err(e) => return fail(e.to_string()),
    };
    apps.retain(|a| (a.id > 0 || !a.uuid.is_empty()) && !a.is_control_action());
    let metadata_by_id: std::collections::HashMap<i32, serde_json::Value> = info.capabilities
        .has(nightjar_core::http::Feature::NativeApi)
        .then(|| client.library().ok()).flatten()
        .map(|lib| {
            lib.library
                .games
                .into_iter()
                .filter_map(|g| serde_json::to_value(&g).ok().map(|v| (g.app_id as i32, v)))
                .collect()
        })
        .unwrap_or_default();
    let running_uuid = info.current_game_uuid.clone();
    let entries = apps
        .into_iter()
        .map(|a| {
            let running = a.matches_running_app(info.current_game, running_uuid.as_deref());
            let metadata = metadata_by_id.get(&a.id).cloned();
            let collections = metadata.as_ref().and_then(|m| m.get("collections"))
                .and_then(|v| serde_json::from_value(v.clone()).ok()).unwrap_or_default();
            AppEntryJson {
                id: a.id,
                name: a.name,
                uuid: a.uuid,
                hdr_supported: a.hdr_supported,
                art_version: a.art_version,
                running,
                collections,
                metadata,
            }
        })
        .collect();
    json_out(&AppsReplyJson {
        ok: true,
        error: None,
        running_game_id: info.current_game,
        running_game_uuid: running_uuid,
        apps: entries,
    })
}

/// Fetches box art PNG/JPEG bytes for `app_id` on the paired PC `uuid` (blocks; call off the
/// main thread). Sets `*out_len` and returns a buffer to free with `nightjar_ios_bytes_free`,
/// or null if no cover is available.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
/// A non-null `out_len` must point to writable, aligned storage.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_box_art(
    hosts: *const NightjarHosts,
    uuid: *const c_char,
    app_id: i32,
    out_len: *mut usize,
) -> *mut u8 {
    if !out_len.is_null() {
        // SAFETY: caller provides writable `out_len`.
        unsafe { *out_len = 0 };
    }
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else {
        return std::ptr::null_mut();
    };
    let Ok((_, client)) = pinned_client(&hosts.manager, uuid) else {
        return std::ptr::null_mut();
    };
    let Ok(bytes) = client.box_art(app_id) else {
        return std::ptr::null_mut();
    };
    if bytes.is_empty() {
        return std::ptr::null_mut();
    }
    let boxed = bytes.into_boxed_slice();
    if !out_len.is_null() {
        // SAFETY: caller provides writable `out_len`.
        unsafe { *out_len = boxed.len() };
    }
    Box::into_raw(boxed) as *mut u8
}

/// Frees a byte buffer returned by `nightjar_ios_hosts_box_art`. Null is ignored.
/// # Safety
/// The non-null pointer must be an allocation returned by this library, released
/// exactly once with no concurrent users, using its original length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_bytes_free(bytes: *mut u8, len: usize) {
    if !bytes.is_null() {
        // SAFETY: `bytes` and `len` came from `Box::into_raw(boxed_slice)` in `nightjar_ios_hosts_box_art`.
        drop(unsafe { Box::from_raw(std::ptr::slice_from_raw_parts_mut(bytes, len)) });
    }
}

/// Quits the currently running app on the paired PC `uuid` (blocks; call off the main thread).
/// Returns null on success, else an error message to free with `nightjar_ios_string_free`.
/// # Safety
/// Non-null handles must come from this library, remain live for the call,
/// and must not be freed concurrently.
/// Non-null strings must be readable and NUL-terminated for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn nightjar_ios_hosts_quit_app(
    hosts: *const NightjarHosts,
    uuid: *const c_char,
) -> *mut c_char {
    let message = |text: String| CString::new(text).map_or(std::ptr::null_mut(), CString::into_raw);
    // SAFETY: a non-null handle is a live `NightjarHosts`.
    let (Some(hosts), Some(uuid)) = (unsafe { hosts.as_ref() }, text(uuid)) else {
        return message("Invalid arguments.".to_owned());
    };
    let (_, client) = match pinned_client(&hosts.manager, uuid) {
        Ok(pair) => pair,
        Err(msg) => return message(msg),
    };
    match client.quit_app() {
        Ok(true) => std::ptr::null_mut(),
        Ok(false) => message("The PC declined to quit the running game.".to_owned()),
        Err(e) => message(e.to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn empty_registry_round_trips_through_the_c_abi() {
        let dir = std::env::temp_dir().join(format!("nightjar-ios-test-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = CString::new(dir.to_str().unwrap()).unwrap();
        let hosts = unsafe { nightjar_ios_hosts_open(path.as_ptr()) };
        assert!(!hosts.is_null());
        let json = unsafe { nightjar_ios_hosts_snapshots(hosts) };
        // SAFETY: a non-null string returned by this library.
        assert_eq!(unsafe { CStr::from_ptr(json) }.to_str().unwrap(), "[]");
        unsafe { nightjar_ios_string_free(json) };
        unsafe { nightjar_ios_hosts_free(hosts) };
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn version_is_the_package_version() {
        // SAFETY: the pointer is to a static NUL-terminated string.
        let version = unsafe { CStr::from_ptr(nightjar_ios_version()) };
        assert_eq!(version.to_str().unwrap(), env!("CARGO_PKG_VERSION"));
    }
}
