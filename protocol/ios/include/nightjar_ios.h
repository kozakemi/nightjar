#ifndef NIGHTJAR_IOS_H
#define NIGHTJAR_IOS_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Engine version as a static NUL-terminated string; do not free. */
const char *nightjar_ios_version(void);

/* Shared UI policy. Tabs are JSON [{key, title}] in presentation order;
 * release with nightjar_ios_string_free. Viewport sizes are in logical points. */
char *nightjar_ios_control_center_tabs(void);
/* Home view choices and grouped/sorted rows; JSON, release with nightjar_ios_string_free. */
char *nightjar_ios_home_view(const char *request);
/* 0 = library, 1 = continue, 2 = favourites. */
uint8_t nightjar_ios_home_hero_source(uint32_t continue_count, uint32_t favourite_count);
/* Automatic starting bitrate in Kbps, as used by stream startup. */
uint32_t nightjar_ios_default_bitrate(uint32_t width, uint32_t height, uint32_t fps);
/* Shared shortcut parser/editor. JSON reply; release with nightjar_ios_string_free. */
char *nightjar_ios_shortcuts(const char *request);
char *nightjar_ios_button_map(const char *raw);
bool nightjar_ios_control_center_is_dock(float width, float height, bool tablet);

/* Host registry. Strings returned as char * are JSON owned by the caller:
 * release them with nightjar_ios_string_free. */
typedef struct NightjarHosts NightjarHosts;

NightjarHosts *nightjar_ios_hosts_open(const char *config_dir);
void nightjar_ios_hosts_free(NightjarHosts *hosts);
void nightjar_ios_string_free(char *string);
/* Capability-gated host page request; blocks off the UI thread. JSON reply; free it. */
typedef struct NightjarUiCancel NightjarUiCancel;
NightjarUiCancel *nightjar_ios_host_cancel_new(void);
void nightjar_ios_host_cancel(const NightjarUiCancel *cancel);
double nightjar_ios_host_progress(const NightjarUiCancel *cancel);
void nightjar_ios_host_cancel_free(NightjarUiCancel *cancel);
char *nightjar_ios_host_ui(const NightjarHosts *hosts, const char *uuid, const char *request, const NightjarUiCancel *cancel);
char *nightjar_ios_hosts_snapshots(const NightjarHosts *hosts);
void nightjar_ios_hosts_start_polling(const NightjarHosts *hosts);
void nightjar_ios_hosts_stop_polling(const NightjarHosts *hosts);
char *nightjar_ios_hosts_add(const NightjarHosts *hosts, const char *entry_json);
char *nightjar_ios_hosts_add_address(const NightjarHosts *hosts, const char *address, uint16_t port);
/* NULL on success, else a message to show. Blocks: call off the main thread. */
char *nightjar_ios_hosts_pair(const NightjarHosts *hosts, const char *uuid, const char *pin);
bool nightjar_ios_hosts_pairing_otp_offered(const NightjarHosts *hosts, const char *uuid);
char *nightjar_ios_hosts_pair_otp(const NightjarHosts *hosts, const char *uuid, const char *pin, const char *passphrase);
/* Adds and pairs a PC from a rubylight://pair?... URI; NULL on success, else an error message. */
char *nightjar_ios_hosts_pair_uri(const NightjarHosts *hosts, const char *uri);
/* Sends Wake-on-LAN magic packets for a known PC; NULL on success, else an error message. */
char *nightjar_ios_hosts_wake(const NightjarHosts *hosts, const char *uuid);
/* Sends a PC power action (0 = sleep, 1 = restart, 2 = shutdown); NULL on success, else an error. */
char *nightjar_ios_hosts_power(const NightjarHosts *hosts, const char *uuid, int32_t action);
/* Saves an Instant Replay clip on the PC; NULL on success, else an error message. */
char *nightjar_ios_hosts_dvr_clip(const NightjarHosts *hosts, const char *uuid);
/* Starts or stops DVR recording on the PC; NULL on success, else an error message. */
char *nightjar_ios_hosts_dvr_record(const NightjarHosts *hosts, const char *uuid, bool start);
/* Suspends or resumes the running game on the PC; NULL on success, else an error message. */
char *nightjar_ios_hosts_suspend(const NightjarHosts *hosts, const char *uuid, bool suspend);
/* Runs a latency and link bandwidth test against a paired online PC; returns JSON to free with nightjar_ios_string_free. */
char *nightjar_ios_hosts_link_test(const NightjarHosts *hosts, const char *uuid);
bool nightjar_ios_hosts_remove(const NightjarHosts *hosts, const char *uuid);

/* Fetches the paired PC's app list as JSON (blocks: call off the main thread). */
char *nightjar_ios_hosts_apps(const NightjarHosts *hosts, const char *uuid);
/* Fetches box art PNG/JPEG bytes (blocks: call off the main thread). Free with nightjar_ios_bytes_free. */
uint8_t *nightjar_ios_hosts_box_art(const NightjarHosts *hosts, const char *uuid, int32_t app_id, size_t *out_len);
void nightjar_ios_bytes_free(uint8_t *bytes, size_t len);
/* Quits the running game on the paired PC; NULL on success. Blocks: call off the main thread. */
char *nightjar_ios_hosts_quit_app(const NightjarHosts *hosts, const char *uuid);

/* Streaming session (VideoToolbox + Metal). */
typedef struct NightjarStream NightjarStream;

typedef struct NightjarStreamCallbacks {
    void *user;
    void (*on_stage)(void *user, const char *stage);
    int32_t (*on_video_setup)(void *user, uint32_t format, int32_t width, int32_t height, int32_t fps, int32_t color_space, int32_t color_range);
    bool (*on_video_frame)(void *user, const uint8_t *data, size_t len, uint64_t pts_us, bool is_idr);
    void (*on_video_stop)(void *user);
    int32_t (*on_audio_setup)(void *user, int32_t sample_rate, int32_t channels, int32_t samples_per_frame);
    void (*on_audio_packet)(void *user, const uint8_t *data, size_t len);
    void (*on_audio_stop)(void *user);
    void (*on_rumble)(void *user, uint16_t controller, uint16_t low_freq, uint16_t high_freq);
    void (*on_cursor_shape)(
        void *user,
        uint8_t kind,
        uint32_t id,
        uint16_t width,
        uint16_t height,
        uint16_t hotspot_x,
        uint16_t hotspot_y,
        const uint8_t *rgba,
        size_t rgba_len
    );
    void (*on_cursor_position)(void *user, bool visible, uint16_t x_norm, uint16_t y_norm);
    void (*on_terminated)(void *user, int32_t error_code, const char *message);
} NightjarStreamCallbacks;

NightjarStream *nightjar_ios_stream_start(
    const NightjarHosts *hosts,
    const char *uuid,
    int32_t app_id,
    int32_t width,
    int32_t height,
    int32_t fps,
    int32_t bitrate_kbps,
    bool hdr,
    int32_t video_codec,
    bool yuv444,
    bool av1_supported,
    int32_t audio_channels,
    bool play_local_audio,
    const char *options_json, /* optional JSON: automatic_bitrate/full_range/sdr_ten_bit/network_grace_ms */
    NightjarStreamCallbacks callbacks
);
void nightjar_ios_stream_stop(NightjarStream *stream);
/* Shared curtain state JSON. action: 0 poll, 1 first picture, 2 dismiss locally. Free reply. */
char *nightjar_ios_stream_doctor(const NightjarStream *stream, const char *host_json);
char *nightjar_ios_stream_curtain(const NightjarStream *stream, uint8_t action);
void nightjar_ios_stream_send_microphone(const NightjarStream *stream, const uint8_t *opus_data, size_t len);

typedef struct NightjarStreamStats {
    float rtt_ms;
    float rtt_var_ms;
    uint64_t frames_completed;
    uint64_t frame_drops;
    uint64_t packets_received;
    uint64_t packets_recovered;
    uint32_t decode_queue_len;
    uint32_t audio_queue_len;
} NightjarStreamStats;

bool nightjar_ios_stream_stats(const NightjarStream *stream, NightjarStreamStats *out_stats);
/* Notifies the active session that the default network path changed (Wi-Fi / cellular). */
void nightjar_ios_stream_network_changed(const NightjarStream *stream, bool metered);

/* Input forwarding on an active NightjarStream (no-op before session start or after stop). */
void nightjar_ios_stream_send_mouse_move(const NightjarStream *stream, int16_t dx, int16_t dy);
void nightjar_ios_stream_send_mouse_position(const NightjarStream *stream, int16_t x, int16_t y, int16_t width, int16_t height);
void nightjar_ios_stream_send_mouse_button(const NightjarStream *stream, uint8_t button, bool down);
void nightjar_ios_stream_send_high_res_scroll(const NightjarStream *stream, int16_t amount);
void nightjar_ios_stream_send_touch(
    const NightjarStream *stream,
    uint8_t event,
    uint32_t pointer_id,
    float x,
    float y,
    float pressure_or_distance,
    float contact_major,
    float contact_minor,
    uint16_t rotation
);
void nightjar_ios_stream_send_keyboard(const NightjarStream *stream, uint16_t key_code, bool down, uint8_t modifiers, uint8_t flags);
void nightjar_ios_stream_send_text(const NightjarStream *stream, const char *text);
uint32_t nightjar_ios_stream_mapped_buttons(const NightjarStream *stream, uint32_t buttons);
void nightjar_ios_stream_set_button_map(const NightjarStream *stream, const char *raw);
void nightjar_ios_stream_send_controller(
    const NightjarStream *stream,
    uint16_t number,
    uint16_t active_mask,
    uint32_t buttons,
    uint8_t left_trigger,
    uint8_t right_trigger,
    int16_t left_stick_x,
    int16_t left_stick_y,
    int16_t right_stick_x,
    int16_t right_stick_y
);

#ifdef __cplusplus
}
#endif

#endif
