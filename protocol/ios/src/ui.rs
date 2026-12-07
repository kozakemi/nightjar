//! Shared UI policy exposed to Swift without duplicating tab labels or placement rules.

use std::ffi::c_char;

use nightjar_policy::control_center::{self, DrawerTab, Placement};
use nightjar_policy::viewport_scale::FormFactor;

#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_home_hero_source(continue_count: u32, favourite_count: u32) -> u8 {
    nightjar_policy::console::home_hero_source(continue_count as usize, favourite_count as usize)
}

/// The same automatic starting bitrate used by the stream, for its setup summary.
#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_default_bitrate(width: u32, height: u32, fps: u32) -> u32 {
    nightjar_policy::bitrate::default_kbps(width.max(640), height.max(360), fps.max(30))
}

/// Projects the supported Home metadata through the same grouping/sorting policy as Android.
#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_home_view(request: *const c_char) -> *mut c_char {
    use nightjar_policy::console::{
        self, Copy, Entry, HomeGroup, HomeOrder, HomeSort, Played, RowKind, Sort,
    };
    use serde::Deserialize;
    use serde_json::json;
    #[derive(Deserialize)]
    struct Game {
        id: String,
        title: String,
        #[serde(default)]
        store: Option<String>,
        #[serde(default)]
        store_name: Option<String>,
        #[serde(default)]
        installed: Option<bool>,
        #[serde(default)]
        last_played: Option<u64>,
        #[serde(default)]
        playtime_minutes: Option<u64>,
        #[serde(default)]
        collections: Vec<String>,
    }
    #[derive(Deserialize)]
    struct Request {
        games: Vec<Game>,
        #[serde(default)]
        group: HomeGroup,
        #[serde(default)]
        sort: HomeSort,
        #[serde(default)]
        order: HomeOrder,
    }
    let Some(raw) = crate::text(request) else {
        return crate::json_out(&json!({"error": "Missing request"}));
    };
    let parsed = match serde_json::from_str::<Request>(raw) {
        Ok(value) => value,
        Err(e) => return crate::json_out(&json!({"error": e.to_string()})),
    };
    let entries: Vec<Entry> = parsed
        .games
        .into_iter()
        .map(|g| Entry {
            key: g.id,
            title: g.title,
            copies: vec![Copy {
                host: 0,
                host_uid: String::new(),
                host_name: String::new(),
                title: String::new(),
                index: 0,
                online: true,
                app_id: 0,
                install_id: String::new(),
                running: false,
                installed: g.installed.unwrap_or(true),
                installed_raw: g.installed,
                added: true,
                launchable: None,
                is_native: false,
                store: g.store,
                store_name: g.store_name,
                store_id: None,
                game_id: None,
                has_cover: false,
                cover_path: None,
                cover_version: String::new(),
                hero_path: None,
                logo_path: None,
                landscape_path: None,
                last_played: g.last_played,
                playtime_minutes: g.playtime_minutes,
                collections: g.collections,
            }],
        })
        .collect();
    let sort = Sort {
        by: parsed.sort,
        order: parsed.order,
    };
    let rows: Vec<_> = console::home_rows(&entries, parsed.group, sort, Played::default()).into_iter().map(|row| {
        let title = match &row.kind {
            RowKind::Store { name, .. } | RowKind::Collection { name } => name.as_str(),
            RowKind::NoCollection => "No collection", RowKind::Games => "Games",
            RowKind::Other => "Other apps", RowKind::Installed => "Installed",
            RowKind::NotInstalled => "Not installed", RowKind::Library => "All Games",
        };
        json!({"id": row.key(), "title": title, "games": row.games.iter().map(|g| &g.key).collect::<Vec<_>>()})
    }).collect();
    let mut ordered: Vec<_> = entries.iter().collect();
    console::filters::sort_entries(&mut ordered, sort, Played::default());
    crate::json_out(&json!({
        "groups": console::offered_groups(&entries), "sorts": console::offered_sorts(&entries),
        "group": console::shown_group(parsed.group, &entries), "rows": rows,
        "order": ordered.iter().map(|g| &g.key).collect::<Vec<_>>(),
    }))
}

/// JSON array of the shared drawer tabs (key, title), in presentation order.
/// Release with `nightjar_ios_string_free`.
#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_control_center_tabs() -> *mut c_char {
    super::json_out(
        &DrawerTab::ALL.map(|tab| serde_json::json!({ "key": tab.key(), "title": tab.label().en })),
    )
}

/// Whether the shared policy places this viewport's Control Center at the side.
#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_control_center_is_dock(
    width: f32,
    height: f32,
    tablet: bool,
) -> bool {
    let form = if tablet {
        FormFactor::Handheld
    } else {
        FormFactor::Phone
    };
    control_center::placement(form, width, height) == Placement::Dock
}

/// Keyboard shortcut storage and key codes use the same parser as Android and desktop.
#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_shortcuts(request: *const c_char) -> *mut c_char {
    use nightjar_policy::shortcuts::{self, Shortcuts};
    use serde::Deserialize;
    use serde_json::json;
    #[derive(Deserialize)]
    #[serde(deny_unknown_fields)]
    struct Request {
        op: String,
        file: String,
        id: Option<String>,
        name: Option<String>,
        chord: Option<String>,
    }
    let run = || -> Result<serde_json::Value, String> {
        let request: Request = serde_json::from_str(crate::text(request).ok_or("Missing request")?)
            .map_err(|e| e.to_string())?;
        let mut saved = Shortcuts::parse(&request.file).map_err(|e| e.to_string())?;
        match request.op.as_str() {
            "read" => {}
            "save" => {
                saved
                    .save_chord(
                        request.id.as_deref(),
                        request.name.as_deref().unwrap_or(""),
                        request.chord.as_deref().unwrap_or(""),
                        "ios",
                    )
                    .map_err(|e| e.to_string())?;
            }
            "delete" => {
                saved
                    .remove(request.id.as_deref().unwrap_or(""))
                    .map_err(|e| e.to_string())?;
            }
            _ => return Err("Unknown shortcut operation".into()),
        }
        let entry = |id: &str, name: &str, keys: &[String]| {
            json!({
                "id": id, "name": name, "chord": shortcuts::chord_label(keys),
                "codes": keys.iter().filter_map(|key| shortcuts::key_code(key)).collect::<Vec<_>>(),
            })
        };
        let entries: Vec<_> = saved
            .data
            .iter()
            .map(|s| entry(&s.id, &s.name, &s.keys))
            .collect();
        let builtins: Vec<_> = shortcuts::built_ins(&saved.data)
            .iter()
            .map(|b| {
                entry(
                    b.id,
                    b.id,
                    &b.keys.iter().map(|k| (*k).to_owned()).collect::<Vec<_>>(),
                )
            })
            .collect();
        Ok(
            json!({"file": saved.encode(), "entries": entries, "builtins": builtins, "hold_ms": shortcuts::HOLD_MS}),
        )
    };
    crate::json_out(&match run() {
        Ok(value) => json!({"ok":value}),
        Err(error) => json!({"error":error}),
    })
}

/// Shared controller mapping codec and supported portable button choices.
#[unsafe(no_mangle)]
pub extern "C" fn nightjar_ios_button_map(raw: *const c_char) -> *mut c_char {
    use nightjar_policy::controller::{
        mapping::{MAPPABLE_TARGETS, keycode},
        maps::ButtonMap,
    };
    use serde_json::json;
    let map = ButtonMap::deserialize(crate::text(raw));
    let common = [
        (96, "A"),
        (97, "B"),
        (99, "X"),
        (100, "Y"),
        (102, "LB"),
        (103, "RB"),
        (106, "Left stick"),
        (107, "Right stick"),
        (108, "Start"),
        (109, "Back"),
        (110, "Guide"),
    ];
    let label = |key| {
        common
            .iter()
            .find(|(code, _)| *code == key)
            .map(|(_, name)| (*name).to_owned())
            .unwrap_or_else(|| {
                match key {
                    keycode::DISABLED => "Disabled",
                    keycode::TARGET_TOUCHPAD => "Touchpad",
                    keycode::TARGET_MISC => "Capture",
                    keycode::TARGET_PADDLE1 => "Paddle 1",
                    keycode::TARGET_PADDLE2 => "Paddle 2",
                    keycode::TARGET_PADDLE3 => "Paddle 3",
                    keycode::TARGET_PADDLE4 => "Paddle 4",
                    _ => "Paddle",
                }
                .to_owned()
            })
    };
    crate::json_out(&json!({
        "raw": map.serialize(),
        "sources": common.iter().map(|(key, name)| json!({"key": key, "name": name, "target": map.mappings.get(key).copied().unwrap_or(*key)})).collect::<Vec<_>>(),
        "targets": MAPPABLE_TARGETS.iter().map(|key| json!({"key": key, "name": label(*key)})).collect::<Vec<_>>(),
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CStr;

    #[test]
    fn home_view_metadata_gates_choices_and_uses_shared_order() {
        fn project(input: serde_json::Value) -> serde_json::Value {
            let raw = std::ffi::CString::new(input.to_string()).unwrap();
            let ptr = nightjar_ios_home_view(raw.as_ptr());
            // SAFETY: the ABI returns an owned NUL-terminated JSON string.
            let result =
                serde_json::from_str(unsafe { CStr::from_ptr(ptr) }.to_str().unwrap()).unwrap();
            unsafe { crate::nightjar_ios_string_free(ptr) };
            result
        }
        let classic =
            project(serde_json::json!({"games": [{"id": "desktop", "title": "Desktop"}]}));
        assert_eq!(
            classic["groups"],
            serde_json::json!(["store", "type", "none"])
        );
        assert_eq!(
            classic["sorts"],
            serde_json::json!(["title", "last_played"])
        );
        let games = serde_json::json!([
            {"id": "a", "title": "Alpha", "store": "steam", "installed": true, "last_played": 10, "playtime_minutes": 20, "collections": ["Favourites"]},
            {"id": "b", "title": "Beta", "installed": false, "last_played": 30}
        ]);
        let rich = project(
            serde_json::json!({"games": games, "group": "collection", "sort": "last_played", "order": "descending"}),
        );
        assert_eq!(
            rich["groups"],
            serde_json::json!(["store", "type", "collection", "installation", "none"])
        );
        assert_eq!(
            rich["sorts"],
            serde_json::json!(["title", "last_played", "playtime"])
        );
        assert_eq!(rich["order"], serde_json::json!(["b", "a"]));
        assert_eq!(rich["rows"][0]["games"], serde_json::json!(["a"]));
        assert_eq!(rich["rows"][1]["title"], "No collection");
        let ascending = project(
            serde_json::json!({"games": games, "sort": "last_played", "order": "ascending"}),
        );
        assert_eq!(ascending["order"], serde_json::json!(["a", "b"]));
    }

    #[test]
    fn drawer_tabs_round_trip_through_the_c_abi() {
        let ptr = nightjar_ios_control_center_tabs();
        assert!(!ptr.is_null());
        // SAFETY: the ABI returns an owned, NUL-terminated string.
        let tabs: Vec<serde_json::Value> =
            serde_json::from_str(unsafe { CStr::from_ptr(ptr) }.to_str().unwrap()).unwrap();
        unsafe { super::super::nightjar_ios_string_free(ptr) };
        assert_eq!(tabs.len(), DrawerTab::ALL.len());
        for (value, tab) in tabs.iter().zip(DrawerTab::ALL) {
            assert_eq!(value["key"], tab.key());
            assert_eq!(value["title"], tab.label().en);
        }
    }

    #[test]
    fn phone_rotation_and_tablet_use_shared_placement() {
        assert!(!nightjar_ios_control_center_is_dock(393.0, 852.0, false));
        assert!(nightjar_ios_control_center_is_dock(852.0, 393.0, false));
        assert!(nightjar_ios_control_center_is_dock(673.0, 841.0, false));
        assert!(nightjar_ios_control_center_is_dock(768.0, 1024.0, true));
    }
    #[test]
    fn shortcut_editor_uses_portable_codes_and_refuses_repeated_keys() {
        use serde_json::json;
        fn call(input: serde_json::Value) -> serde_json::Value {
            let input = std::ffi::CString::new(input.to_string()).unwrap();
            let raw = nightjar_ios_shortcuts(input.as_ptr());
            assert!(!raw.is_null());
            // SAFETY: the ABI returned an owned, NUL-terminated string.
            let output =
                serde_json::from_str(unsafe { std::ffi::CStr::from_ptr(raw) }.to_str().unwrap())
                    .unwrap();
            unsafe { crate::nightjar_ios_string_free(raw) };
            output
        }
        let empty = r#"{"version":1,"data":[]}"#;
        let saved = call(
            json!({"op":"save", "file":empty, "name":"Task manager", "chord":"CTRL + SHIFT + ESC"}),
        );
        assert_eq!(saved["ok"]["entries"][0]["codes"], json!([162, 160, 27]));
        assert_eq!(saved["ok"]["builtins"].as_array().unwrap().len(), 6);
        let bad = call(
            json!({"op":"save", "file":saved["ok"]["file"], "name":"Bad", "chord":"CTRL + CTRL + ESC"}),
        );
        assert!(bad.get("error").is_some());
    }
}
