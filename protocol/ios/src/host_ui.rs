//! Capability-gated host pages for iOS. All requests use the paired, pinned client.
use crate::{NightjarHosts, json_out, pinned_client, text};
use nightjar_core::http::hub::HubSnapshotResult;
use nightjar_core::http::native_api::doctor::{DoctorAction, RemedyId};
use nightjar_core::http::native_api::party_audio::PartyAudioWrite;
use nightjar_core::http::{Feature, HostClient};
use nightjar_policy::http::{EntryKind, TransferCancel};
use serde::Deserialize;
use serde_json::{Value, json};
use std::ffi::c_char;

use std::sync::atomic::{AtomicU64, Ordering};

pub struct NightjarUiCancel {
    stop: TransferCancel,
    done: AtomicU64,
    total: AtomicU64,
}
impl Default for NightjarUiCancel {
    fn default() -> Self {
        Self {
            stop: TransferCancel::new(),
            done: AtomicU64::new(0),
            total: AtomicU64::new(0),
        }
    }
}
#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_host_cancel_new() -> *mut NightjarUiCancel {
    Box::into_raw(Box::new(NightjarUiCancel::default()))
}
#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_host_cancel(cancel: *const NightjarUiCancel) {
    // SAFETY: a non-null cancel handle is held by the Swift request until its worker returns.
    if let Some(cancel) = unsafe { cancel.as_ref() } {
        cancel.stop.cancel();
    }
}
#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_host_progress(cancel: *const NightjarUiCancel) -> f64 {
    // SAFETY: the caller keeps the cancel handle live throughout this read.
    let Some(cancel) = (unsafe { cancel.as_ref() }) else {
        return -1.0;
    };
    let total = cancel.total.load(Ordering::Relaxed);
    if total == 0 {
        -1.0
    } else {
        (cancel.done.load(Ordering::Relaxed) as f64 / total as f64).clamp(0.0, 1.0)
    }
}
#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_host_cancel_free(cancel: *mut NightjarUiCancel) {
    // SAFETY: Swift releases this once, after all worker and progress references have ended.
    if !cancel.is_null() {
        drop(unsafe { Box::from_raw(cancel) });
    }
}

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
enum Request {
    Capabilities {},
    RemoteCheck,
    Dvr,
    Clips {
        #[serde(default)]
        cursor: Option<String>,
    },
    Party,
    PartyWrite {
        write: PartyAudioWrite,
    },
    Doctor,
    DoctorApply {
        action: DoctorAction,
        remedy: RemedyId,
        trial_id: Option<String>,
    },
    CurtainDismiss,
    Hub,
    Folders,
    Entries {
        id: String,
        path: String,
    },
    Download {
        id: String,
        path: String,
        size: u64,
        directory: String,
    },
    Upload {
        id: String,
        path: String,
        file: String,
    },
    HostUpdate,
    HostUpdateInstall,
}
fn encoded<T: serde::Serialize>(value: T) -> Result<Value, String> {
    serde_json::to_value(value).map_err(|e| e.to_string())
}
fn offered(caps: &nightjar_core::http::HostCapabilities, request: &Request) -> bool {
    let has = |feature| caps.has(feature);
    match request {
        Request::Capabilities {} | Request::RemoteCheck => true,
        Request::Dvr | Request::Clips { .. } => has(Feature::StreamDvr),
        Request::Party | Request::PartyWrite { .. } => has(Feature::PartyAudio),
        Request::Doctor | Request::DoctorApply { .. } => has(Feature::StreamDoctorV2),
        Request::CurtainDismiss => has(Feature::LaunchCurtain),
        Request::Hub => has(Feature::HubSync),
        Request::Folders
        | Request::Entries { .. }
        | Request::Download { .. }
        | Request::Upload { .. } => has(Feature::SharedFolders),
        Request::HostUpdate | Request::HostUpdateInstall => has(Feature::HostUpdate),
    }
}

fn execute(
    client: &HostClient,
    uuid: &str,
    request: Request,
    cancel: &NightjarUiCancel,
) -> Result<Value, String> {
    if cancel.stop.is_cancelled() {
        return Err("Transfer cancelled.".into());
    }
    let mut progress = |done, total| {
        cancel.done.store(done, Ordering::Relaxed);
        cancel.total.store(total, Ordering::Relaxed);
    };
    let info = client.server_info_https().map_err(|e| e.to_string())?;
    let caps = match client.native_capabilities_with_files() {
        Ok(native) => info.capabilities.with_native(&native),
        Err(_) => info.capabilities,
    };
    let has = |feature| caps.has(feature);
    let offered = offered(&caps, &request);
    if !offered {
        return Err("This PC does not offer this action to this device.".into());
    }
    match request {
        Request::RemoteCheck => {
            use nightjar_policy::http::RemoteOutcome;
            let result = client.remote_check(uuid).map_err(|e| e.to_string())?;
            let outcome = match result.outcome {
                RemoteOutcome::Verified { .. } => "verified",
                RemoteOutcome::WrongHost => "wrong_host",
                RemoteOutcome::PairRevoked => "pair_revoked",
                RemoteOutcome::PermissionDenied => "permission_denied",
                RemoteOutcome::Unreachable(_) => "unreachable",
            };
            Ok(
                json!({"outcome": outcome, "latency_ms": result.stats.latency_ms(), "jitter_ms": result.stats.jitter_ms(), "loss_percent": result.stats.loss_percent()}),
            )
        }
        Request::Capabilities {} => Ok(json!({
            "dvr": has(Feature::StreamDvr), "party": has(Feature::PartyAudio),
            "doctor": has(Feature::StreamDoctorV2), "curtain": has(Feature::LaunchCurtain),
            "hub": has(Feature::HubSync), "folders": has(Feature::SharedFolders),
            "suspend": has(Feature::QuickSuspend), "sleep": has(Feature::Sleep),
            "restart": has(Feature::PcRestart), "shutdown": has(Feature::PcShutdown),
            "host_update": has(Feature::HostUpdate),
            "is_rubylight": caps.host_version().is_some(),
            "host_version": caps.host_version(),
        })),
        Request::Dvr => encoded(client.dvr_status().map_err(|e| e.to_string())?),
        Request::Clips { cursor } => encoded(
            client
                .dvr_clips(100, cursor.as_deref())
                .map_err(|e| e.to_string())?,
        ),
        Request::Party => encoded(client.party_audio().map_err(|e| e.to_string())?),
        Request::PartyWrite { write } => encoded(
            client
                .write_party_audio(&write)
                .map_err(|e| e.to_string())?,
        ),
        Request::Doctor => encoded(client.stream_doctor().map_err(|e| e.to_string())?),
        Request::DoctorApply {
            action,
            remedy,
            trial_id,
        } => encoded(
            client
                .stream_doctor_apply(action, remedy, trial_id)
                .map_err(|e| e.to_string())?,
        ),
        Request::CurtainDismiss => {
            encoded(client.dismiss_launch_curtain().map_err(|e| e.to_string())?)
        }
        Request::Hub => match client
            .hub_snapshot(None, false)
            .map_err(|e| e.to_string())?
        {
            HubSnapshotResult::Modified { snapshot, .. } => encoded(snapshot),
            HubSnapshotResult::NotModified => {
                Err("The PC returned an unchanged snapshot without a cached copy.".into())
            }
        },
        Request::Folders => Ok(
            json!({ "folders": client.shared_folders().map_err(|e| e.to_string())?.iter().map(|f|
            json!({"id": f.id, "name": f.name, "writable": f.writable()})).collect::<Vec<_>>() }),
        ),
        Request::Entries { id, path } => {
            let entries = client
                .folder_entries(&id, &path)
                .map_err(|e| e.to_string())?;
            Ok(
                json!({"path": entries.path, "entries": entries.entries.iter().map(|e| json!({
                "name": e.name, "directory": e.kind == EntryKind::Dir, "file": e.kind == EntryKind::File,
                "size": e.size, "modified_unix_ms": e.modified_unix_ms,
            })).collect::<Vec<_>>()}),
            )
        }
        Request::Download {
            id,
            path,
            size,
            directory,
        } => {
            let dir = std::path::Path::new(&directory);
            std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
            let saved = client
                .save_folder_file(&id, &path, size, dir, &mut progress, &cancel.stop)
                .map_err(|e| e.to_string())?;
            Ok(json!({"path": saved.to_string_lossy()}))
        }
        Request::Upload { id, path, file } => {
            let mut source = std::fs::File::open(file).map_err(|e| e.to_string())?;
            let len = source.metadata().map_err(|e| e.to_string())?.len();
            encoded(
                client
                    .upload_folder_file(&id, &path, &mut source, len, &mut progress, &cancel.stop)
                    .map_err(|e| e.to_string())?,
            )
        }
        Request::HostUpdate => encoded(client.host_update().map_err(|e| e.to_string())?),
        Request::HostUpdateInstall => {
            encoded(client.install_host_update().map_err(|e| e.to_string())?)
        }
    }
}

/// JSON request/answer for host pages; blocks, so call off the UI thread. Free the reply.
#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_host_ui(
    hosts: *const NightjarHosts,
    uuid: *const c_char,
    request: *const c_char,
    cancel: *const NightjarUiCancel,
) -> *mut c_char {
    let run = || -> Result<Value, String> {
        // SAFETY: a non-null handle is live for the duration of the caller's worker.
        let hosts = unsafe { hosts.as_ref() }.ok_or("The engine did not start.")?;
        let uuid = text(uuid).ok_or("Missing PC.")?;
        let request: Request = serde_json::from_str(text(request).ok_or("Missing request.")?)
            .map_err(|e| e.to_string())?;
        let (_, client) = pinned_client(&hosts.manager, uuid)?;
        let fallback = NightjarUiCancel::default();
        // SAFETY: Swift retains a supplied cancel token for the full blocking request.
        let cancel = unsafe { cancel.as_ref() }.unwrap_or(&fallback);
        execute(&client, uuid, request, cancel)
    };
    json_out(&match run() {
        Ok(value) => json!({"ok": true, "value": value}),
        Err(error) => json!({"ok": false, "error": error}),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn unknown_operations_and_fields_are_refused() {
        for input in [
            r#"{"op":"shell","command":"x"}"#,
            r#"{"op":"capabilities","extra":true}"#,
        ] {
            assert!(serde_json::from_str::<Request>(input).is_err());
        }
    }
    #[test]
    fn missing_handle_has_a_structured_failure() {
        let ptr = nightjar_ios_host_ui(
            std::ptr::null(),
            std::ptr::null(),
            std::ptr::null(),
            std::ptr::null(),
        );
        assert!(!ptr.is_null());
        // SAFETY: the function returned an owned C string.
        let value: Value =
            serde_json::from_str(unsafe { std::ffi::CStr::from_ptr(ptr) }.to_str().unwrap())
                .unwrap();
        unsafe { crate::nightjar_ios_string_free(ptr) };
        assert_eq!(value["ok"], false);
    }
    #[test]
    fn host_extras_are_hidden_without_capability_evidence() {
        let caps = nightjar_core::http::HostCapabilities::UNKNOWN;
        for request in [
            Request::Dvr,
            Request::Clips { cursor: None },
            Request::Party,
            Request::Doctor,
            Request::CurtainDismiss,
            Request::Hub,
            Request::Folders,
        ] {
            assert!(!offered(&caps, &request));
        }
        assert!(offered(&caps, &Request::Capabilities {}));
        assert!(offered(&caps, &Request::RemoteCheck));
    }

    #[test]
    fn transfer_cancel_and_progress_are_safe_across_the_abi() {
        let raw = nightjar_ios_host_cancel_new();
        assert!(!raw.is_null());
        // SAFETY: raw is live until the matching free below.
        let token = unsafe { &*raw };
        assert_eq!(nightjar_ios_host_progress(raw), -1.0);
        token.done.store(25, Ordering::Relaxed);
        token.total.store(100, Ordering::Relaxed);
        assert_eq!(nightjar_ios_host_progress(raw), 0.25);
        nightjar_ios_host_cancel(raw);
        assert!(token.stop.is_cancelled());
        nightjar_ios_host_cancel_free(raw);
    }
}
