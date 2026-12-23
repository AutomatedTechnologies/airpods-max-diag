/* apdcore.h — AirPods Max Diagnostics core logic (Detroit Automation Academy)
   Pure C11, no platform dependencies: verdict branching, Bluetooth link
   stability (backoff, RSSI quality, drop/flap detection, stale-link
   classification), voice-command parsing, spoken-summary composition.
   The AppKit shell feeds it probe results; the harness tests it anywhere. */
#ifndef APDCORE_H
#define APDCORE_H
#include <stddef.h>

typedef struct {
    int usb_found;      /* AirPods Max enumerates on USB (VID 0x05ac PID 0x1109) */
    int audio_found;    /* present as a CoreAudio device */
    int bt_paired;      /* paired in Bluetooth preferences */
    int bt_connected;   /* Bluetooth link currently up */
    int bt_power_on;    /* host Bluetooth radio on */
    int power_short;    /* USB power below what the device requests */
    int dfu_present;    /* DFU/recovery node present */
} apd_probes;

typedef enum {
    APD_VERDICT_OK = 0,          /* enumerated, connected, audio present */
    APD_VERDICT_NO_DEVICE,       /* nothing on USB or Bluetooth */
    APD_VERDICT_USB_ONLY,        /* USB yes, Bluetooth not paired/connected */
    APD_VERDICT_BT_ONLY,         /* Bluetooth yes, no USB (charge/enumeration) */
    APD_VERDICT_SILENT,          /* connected but no audio device: stale stack */
    APD_VERDICT_POWER,           /* USB power short: charge first */
    APD_VERDICT_DFU,             /* recovery node: restore path */
    APD_VERDICT_RADIO_OFF        /* host Bluetooth off */
} apd_verdict;

apd_verdict apd_verdict_for(const apd_probes *p);
const char *apd_verdict_title(apd_verdict v);
const char *apd_verdict_advice(apd_verdict v);

/* Reconnect backoff: 2,4,8,... capped at 60 s. attempt is 0-based. */
int apd_backoff_seconds(int attempt);

/* RSSI quality. rssi_dbm <= 0; 0 means "not reported". */
typedef enum { APD_RSSI_UNKNOWN=0, APD_RSSI_EXCELLENT, APD_RSSI_GOOD,
               APD_RSSI_FAIR, APD_RSSI_WEAK, APD_RSSI_POOR } apd_rssi_quality;
apd_rssi_quality apd_rssi_classify(int rssi_dbm);
const char *apd_rssi_label(apd_rssi_quality q);
/* Exponential smoothing; prev==0 seeds with sample. alpha in (0,1]. */
double apd_rssi_smooth(double prev, int sample, double alpha);

/* Link monitor state machine. Feed samples; it counts drops/reconnects
   and flags flapping (>=3 drops inside any 300 s window). */
#define APD_DROP_WINDOW 8
typedef struct {
    int connected;            /* last known state, -1 unknown */
    long drop_times[APD_DROP_WINDOW];
    int drop_head;            /* ring index */
    int drops_total;
    int reconnects_total;
    long last_change;         /* epoch seconds of last transition */
    long last_rssi_time;      /* epoch seconds of last nonzero RSSI */
    double rssi_smoothed;
} apd_link_monitor;

typedef enum { APD_LINK_NONE=0, APD_LINK_CONNECTED, APD_LINK_DROPPED,
               APD_LINK_RECONNECTED } apd_link_event;

void apd_link_init(apd_link_monitor *m);
/* Returns the transition event for this sample (NONE if no change). */
apd_link_event apd_link_sample(apd_link_monitor *m, int connected,
                               int rssi_dbm, long now_epoch);
int apd_link_is_flapping(const apd_link_monitor *m, long now_epoch);
/* Stale: link claims connected but no RSSI evidence for stale_after_s,
   or connected with no audio device. Returns 1 when stale. */
int apd_link_is_stale(const apd_link_monitor *m, int audio_found,
                      long now_epoch, long stale_after_s);

/* Voice commands (in-app recognizer vocabulary + parser). */
typedef enum { APD_CMD_NONE=0, APD_CMD_RUN_DIAGNOSTICS, APD_CMD_READ_REPORT,
               APD_CMD_CONNECTION_STATUS, APD_CMD_STOP_SPEAKING,
               APD_CMD_RESTART_GUIDANCE, APD_CMD_HELP } apd_command;
/* Tolerant match: case/punctuation-insensitive substring rules.
   Returns APD_CMD_NONE when nothing matches — never guesses. */
apd_command apd_parse_command(const char *utterance);
const char *apd_command_phrase(apd_command c); /* canonical spoken phrase */

/* Compose a short spoken summary (for NSSpeechSynthesizer).
   Writes into buf, always NUL-terminated, returns length. */
size_t apd_spoken_summary(char *buf, size_t cap, const apd_probes *p,
                          int rssi_dbm, int flapping);

#endif
