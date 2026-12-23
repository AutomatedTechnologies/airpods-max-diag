/* Harness for apdcore — portable, runs on Linux and macOS. */
#include "../src/apdcore.h"
#include <stdio.h>
#include <string.h>
static int pass, fail;
#define CHECK(name, cond) do { if (cond) { pass++; printf("PASS %s\n", name); } \
    else { fail++; printf("FAIL %s\n", name); } } while (0)

int main(void) {
    apd_probes ok = {1,1,1,1,1,0,0};
    CHECK("verdict-ok", apd_verdict_for(&ok) == APD_VERDICT_OK);
    apd_probes none = {0,0,0,0,1,0,0};
    CHECK("verdict-none", apd_verdict_for(&none) == APD_VERDICT_NO_DEVICE);
    apd_probes usb = {1,0,0,0,1,0,0};
    CHECK("verdict-usb-only", apd_verdict_for(&usb) == APD_VERDICT_USB_ONLY);
    apd_probes bt = {0,1,1,1,1,0,0};
    CHECK("verdict-bt-only", apd_verdict_for(&bt) == APD_VERDICT_BT_ONLY);
    apd_probes silent = {1,0,1,1,1,0,0};
    CHECK("verdict-silent", apd_verdict_for(&silent) == APD_VERDICT_SILENT);
    apd_probes pwr = {1,0,0,0,1,1,0};
    CHECK("verdict-power", apd_verdict_for(&pwr) == APD_VERDICT_POWER);
    apd_probes dfu = {1,0,0,0,1,0,1};
    CHECK("verdict-dfu-first", apd_verdict_for(&dfu) == APD_VERDICT_DFU);
    apd_probes off = {0,0,1,0,0,0,0};
    CHECK("verdict-radio-off", apd_verdict_for(&off) == APD_VERDICT_RADIO_OFF);
    CHECK("verdict-null-safe", apd_verdict_for(NULL) == APD_VERDICT_NO_DEVICE);
    CHECK("titles-nonempty", strlen(apd_verdict_title(APD_VERDICT_OK)) > 0 &&
          strlen(apd_verdict_advice(APD_VERDICT_SILENT)) > 0);

    CHECK("backoff-seq", apd_backoff_seconds(0)==2 && apd_backoff_seconds(1)==4 &&
          apd_backoff_seconds(2)==8 && apd_backoff_seconds(3)==16 &&
          apd_backoff_seconds(4)==32);
    CHECK("backoff-cap", apd_backoff_seconds(5)==60 &&
          apd_backoff_seconds(99)==60 && apd_backoff_seconds(-3)==2);

    CHECK("rssi-bands", apd_rssi_classify(0)==APD_RSSI_UNKNOWN &&
          apd_rssi_classify(-40)==APD_RSSI_EXCELLENT &&
          apd_rssi_classify(-55)==APD_RSSI_GOOD &&
          apd_rssi_classify(-65)==APD_RSSI_FAIR &&
          apd_rssi_classify(-75)==APD_RSSI_WEAK &&
          apd_rssi_classify(-90)==APD_RSSI_POOR);
    CHECK("rssi-boundaries", apd_rssi_classify(-50)==APD_RSSI_EXCELLENT &&
          apd_rssi_classify(-60)==APD_RSSI_GOOD &&
          apd_rssi_classify(-80)==APD_RSSI_WEAK);
    double s = apd_rssi_smooth(0, -60, 0.25);
    CHECK("rssi-smooth-seed", s == -60.0);
    s = apd_rssi_smooth(s, -40, 0.25);
    CHECK("rssi-smooth-ema", s > -56 && s < -54);
    CHECK("rssi-smooth-zero-ignored", apd_rssi_smooth(-55, 0, 0.25) == -55);

    apd_link_monitor m; apd_link_init(&m);
    CHECK("link-first-connect",
          apd_link_sample(&m, 1, -55, 1000) == APD_LINK_CONNECTED);
    CHECK("link-no-change",
          apd_link_sample(&m, 1, -56, 1005) == APD_LINK_NONE);
    CHECK("link-drop",
          apd_link_sample(&m, 0, 0, 1010) == APD_LINK_DROPPED &&
          m.drops_total == 1);
    CHECK("link-reconnect",
          apd_link_sample(&m, 1, -58, 1020) == APD_LINK_RECONNECTED &&
          m.reconnects_total == 1);
    CHECK("link-not-flapping-yet", !apd_link_is_flapping(&m, 1020));
    apd_link_sample(&m, 0, 0, 1030); apd_link_sample(&m, 1, -60, 1040);
    apd_link_sample(&m, 0, 0, 1050);
    CHECK("link-flapping-3-in-300s", apd_link_is_flapping(&m, 1050));
    CHECK("link-flap-window-expires", !apd_link_is_flapping(&m, 2000));
    apd_link_sample(&m, 1, -60, 1060);
    CHECK("link-stale-no-audio", apd_link_is_stale(&m, 0, 1065, 60) == 1);
    CHECK("link-fresh-with-audio", apd_link_is_stale(&m, 1, 1065, 60) == 0);
    CHECK("link-stale-no-rssi", apd_link_is_stale(&m, 1, 1200, 60) == 1);
    apd_link_monitor m2; apd_link_init(&m2);
    apd_link_sample(&m2, 0, 0, 500);
    CHECK("link-disconnected-not-stale",
          apd_link_is_stale(&m2, 0, 900, 60) == 0);

    CHECK("cmd-run", apd_parse_command("Run diagnostics!") ==
          APD_CMD_RUN_DIAGNOSTICS);
    CHECK("cmd-run-variant", apd_parse_command("please check my airpods") ==
          APD_CMD_RUN_DIAGNOSTICS);
    CHECK("cmd-read", apd_parse_command("Read the report aloud") ==
          APD_CMD_READ_REPORT);
    CHECK("cmd-status", apd_parse_command("What is the connection status?") ==
          APD_CMD_CONNECTION_STATUS);
    CHECK("cmd-stop", apd_parse_command("Stop") == APD_CMD_STOP_SPEAKING);
    CHECK("cmd-stop-priority",
          apd_parse_command("stop reading the report") ==
          APD_CMD_STOP_SPEAKING);
    CHECK("cmd-restart", apd_parse_command("restart guidance") ==
          APD_CMD_RESTART_GUIDANCE);
    CHECK("cmd-help", apd_parse_command("help") == APD_CMD_HELP);
    CHECK("cmd-none-gibberish",
          apd_parse_command("banana weather tomorrow") == APD_CMD_NONE);
    CHECK("cmd-none-empty", apd_parse_command("") == APD_CMD_NONE &&
          apd_parse_command(NULL) == APD_CMD_NONE);
    CHECK("cmd-phrases", strlen(apd_command_phrase(APD_CMD_RUN_DIAGNOSTICS)) > 0);

    char buf[512];
    size_t len = apd_spoken_summary(buf, sizeof(buf), &ok, -55, 0);
    CHECK("spoken-ok", len > 0 && strstr(buf, "Healthy") &&
          strstr(buf, "good"));
    len = apd_spoken_summary(buf, sizeof(buf), &silent, -75, 1);
    CHECK("spoken-silent-flap", strstr(buf, "Connected but silent") &&
          strstr(buf, "dropping repeatedly"));
    char tiny[16];
    len = apd_spoken_summary(tiny, sizeof(tiny), &ok, -55, 0);
    CHECK("spoken-truncates-safely", len < sizeof(tiny) &&
          tiny[sizeof(tiny)-1] == '\0');

    printf("harness: %d passed, %d failed, %d total\n", pass, fail, pass+fail);
    return fail ? 1 : 0;
}
