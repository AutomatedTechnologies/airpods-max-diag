/* apdcore.c — see apdcore.h. Academy-original code. */
#include "apdcore.h"
#include <ctype.h>
#include <stdio.h>
#include <string.h>

apd_verdict apd_verdict_for(const apd_probes *p) {
    if (!p) return APD_VERDICT_NO_DEVICE;
    if (p->dfu_present) return APD_VERDICT_DFU;
    if (!p->bt_power_on && !p->usb_found) return APD_VERDICT_RADIO_OFF;
    if (p->usb_found && p->power_short && !p->bt_connected)
        return APD_VERDICT_POWER;
    if (p->bt_connected && !p->audio_found) return APD_VERDICT_SILENT;
    if (p->usb_found && p->bt_connected && p->audio_found)
        return APD_VERDICT_OK;
    if (p->usb_found && !p->bt_connected) return APD_VERDICT_USB_ONLY;
    if (!p->usb_found && (p->bt_connected || p->bt_paired))
        return APD_VERDICT_BT_ONLY;
    if (!p->bt_power_on) return APD_VERDICT_RADIO_OFF;
    return APD_VERDICT_NO_DEVICE;
}

const char *apd_verdict_title(apd_verdict v) {
    switch (v) {
    case APD_VERDICT_OK:        return "Healthy";
    case APD_VERDICT_NO_DEVICE: return "No device found";
    case APD_VERDICT_USB_ONLY:  return "USB present, Bluetooth not connected";
    case APD_VERDICT_BT_ONLY:   return "Bluetooth present, no USB enumeration";
    case APD_VERDICT_SILENT:    return "Connected but silent";
    case APD_VERDICT_POWER:     return "USB power short";
    case APD_VERDICT_DFU:       return "Recovery (DFU) node present";
    case APD_VERDICT_RADIO_OFF: return "Host Bluetooth is off";
    }
    return "Unknown";
}

const char *apd_verdict_advice(apd_verdict v) {
    switch (v) {
    case APD_VERDICT_OK:
        return "Enumerated on USB, Bluetooth link up, audio device present. "
               "No recovery step indicated.";
    case APD_VERDICT_NO_DEVICE:
        return "Connect by USB-C to Lightning cable, wait 30 seconds, run "
               "diagnostics again. If still absent, charge 30 minutes, then "
               "try the guided restart.";
    case APD_VERDICT_USB_ONLY:
        return "The device charges/enumerates but has no Bluetooth link. "
               "Open Bluetooth settings, pair or reconnect, then re-run.";
    case APD_VERDICT_BT_ONLY:
        return "Bluetooth sees the device but USB does not enumerate it. "
               "Try another cable/port; firmware update needs USB charging.";
    case APD_VERDICT_SILENT:
        return "Link is up but no audio device exists: stale audio/Bluetooth "
               "stack. Restart Services, or disconnect and reconnect.";
    case APD_VERDICT_POWER:
        return "USB power is below the device request. Charge from a wall "
               "adapter 30 minutes before further steps.";
    case APD_VERDICT_DFU:
        return "A recovery node is present. Leave it connected and follow "
               "Apple's restore guidance; do not factory-reset mid-restore.";
    case APD_VERDICT_RADIO_OFF:
        return "Turn host Bluetooth on, then re-run diagnostics.";
    }
    return "";
}

int apd_backoff_seconds(int attempt) {
    if (attempt < 0) attempt = 0;
    if (attempt >= 5) return 60;
    return 2 << attempt; /* 2,4,8,16,32 */
}

apd_rssi_quality apd_rssi_classify(int rssi_dbm) {
    if (rssi_dbm == 0) return APD_RSSI_UNKNOWN;
    if (rssi_dbm >= -50) return APD_RSSI_EXCELLENT;
    if (rssi_dbm >= -60) return APD_RSSI_GOOD;
    if (rssi_dbm >= -70) return APD_RSSI_FAIR;
    if (rssi_dbm >= -80) return APD_RSSI_WEAK;
    return APD_RSSI_POOR;
}

const char *apd_rssi_label(apd_rssi_quality q) {
    switch (q) {
    case APD_RSSI_EXCELLENT: return "excellent";
    case APD_RSSI_GOOD:      return "good";
    case APD_RSSI_FAIR:      return "fair";
    case APD_RSSI_WEAK:      return "weak";
    case APD_RSSI_POOR:      return "poor";
    default:                 return "not reported";
    }
}

double apd_rssi_smooth(double prev, int sample, double alpha) {
    if (sample == 0) return prev;
    if (prev == 0) return (double)sample;
    if (alpha <= 0) alpha = 0.25;
    if (alpha > 1) alpha = 1;
    return prev + alpha * ((double)sample - prev);
}

void apd_link_init(apd_link_monitor *m) {
    memset(m, 0, sizeof(*m));
    m->connected = -1;
}

apd_link_event apd_link_sample(apd_link_monitor *m, int connected,
                               int rssi_dbm, long now_epoch) {
    if (connected && rssi_dbm != 0) {
        m->last_rssi_time = now_epoch;
        m->rssi_smoothed = apd_rssi_smooth(m->rssi_smoothed, rssi_dbm, 0.25);
    }
    if (m->connected == -1) {
        m->connected = connected ? 1 : 0;
        m->last_change = now_epoch;
        return connected ? APD_LINK_CONNECTED : APD_LINK_NONE;
    }
    if ((m->connected != 0) == (connected != 0)) return APD_LINK_NONE;
    m->connected = connected ? 1 : 0;
    m->last_change = now_epoch;
    if (!connected) {
        m->drop_times[m->drop_head % APD_DROP_WINDOW] = now_epoch;
        m->drop_head++;
        m->drops_total++;
        return APD_LINK_DROPPED;
    }
    m->reconnects_total++;
    return APD_LINK_RECONNECTED;
}

int apd_link_is_flapping(const apd_link_monitor *m, long now_epoch) {
    int recent = 0;
    for (int i = 0; i < APD_DROP_WINDOW; i++) {
        long t = m->drop_times[i];
        if (t > 0 && now_epoch - t <= 300) recent++;
    }
    return recent >= 3;
}

int apd_link_is_stale(const apd_link_monitor *m, int audio_found,
                      long now_epoch, long stale_after_s) {
    if (m->connected != 1) return 0;
    if (!audio_found) return 1;
    if (m->last_rssi_time > 0 && now_epoch - m->last_rssi_time > stale_after_s)
        return 1;
    return 0;
}

/* --- voice command parsing --- */
static void normalize(const char *in, char *out, size_t cap) {
    size_t o = 0;
    int last_space = 1;
    for (size_t i = 0; in[i] && o + 1 < cap; i++) {
        unsigned char c = (unsigned char)in[i];
        if (isalnum(c)) { out[o++] = (char)tolower(c); last_space = 0; }
        else if (!last_space) { out[o++] = ' '; last_space = 1; }
    }
    if (o && out[o - 1] == ' ') o--;
    out[o] = '\0';
}
static int has(const char *hay, const char *needle) {
    return strstr(hay, needle) != NULL;
}

apd_command apd_parse_command(const char *utterance) {
    if (!utterance) return APD_CMD_NONE;
    char n[256];
    normalize(utterance, n, sizeof(n));
    if (!n[0]) return APD_CMD_NONE;
    if (has(n, "stop") || has(n, "be quiet") || has(n, "silence"))
        return APD_CMD_STOP_SPEAKING;
    if (has(n, "run diagnostic") || has(n, "start diagnostic") ||
        has(n, "check my airpods") || has(n, "diagnose"))
        return APD_CMD_RUN_DIAGNOSTICS;
    if (has(n, "read") && (has(n, "report") || has(n, "result") ||
                           has(n, "aloud")))
        return APD_CMD_READ_REPORT;
    if (has(n, "connection") || has(n, "connected") ||
        has(n, "bluetooth status") || has(n, "signal"))
        return APD_CMD_CONNECTION_STATUS;
    if (has(n, "restart") || has(n, "reset") || has(n, "recover"))
        return APD_CMD_RESTART_GUIDANCE;
    if (has(n, "help") || has(n, "what can i say") ||
        has(n, "commands"))
        return APD_CMD_HELP;
    return APD_CMD_NONE;
}

const char *apd_command_phrase(apd_command c) {
    switch (c) {
    case APD_CMD_RUN_DIAGNOSTICS:   return "run diagnostics";
    case APD_CMD_READ_REPORT:       return "read the report";
    case APD_CMD_CONNECTION_STATUS: return "connection status";
    case APD_CMD_STOP_SPEAKING:     return "stop";
    case APD_CMD_RESTART_GUIDANCE:  return "restart guidance";
    case APD_CMD_HELP:              return "help";
    default:                        return "";
    }
}

size_t apd_spoken_summary(char *buf, size_t cap, const apd_probes *p,
                          int rssi_dbm, int flapping) {
    if (!buf || cap == 0) return 0;
    apd_verdict v = apd_verdict_for(p);
    int n = snprintf(buf, cap, "AirPods Max diagnostics. %s. %s",
                     apd_verdict_title(v), apd_verdict_advice(v));
    if (n < 0) { buf[0] = '\0'; return 0; }
    size_t len = (size_t)n < cap ? (size_t)n : cap - 1;
    if (p && p->bt_connected && rssi_dbm != 0 && len + 1 < cap) {
        int m = snprintf(buf + len, cap - len,
                         " Signal %s, %d d B m.",
                         apd_rssi_label(apd_rssi_classify(rssi_dbm)), rssi_dbm);
        if (m > 0) len += (size_t)m < cap - len ? (size_t)m : cap - len - 1;
    }
    if (flapping && len + 1 < cap) {
        int m = snprintf(buf + len, cap - len,
                         " Warning: the Bluetooth link is dropping repeatedly.");
        if (m > 0) len += (size_t)m < cap - len ? (size_t)m : cap - len - 1;
    }
    buf[len] = '\0';
    return len;
}
