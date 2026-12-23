/* main.m — AirPods Max Diagnostics apd-test-8 (Detroit Automation Academy)
   Native Objective-C/AppKit, x86_64, macOS 10.13+.
   Diagnose/recover a non-responsive AirPods Max (Lightning), monitor
   Bluetooth link stability (IOBluetooth, public API), voice control
   (NSSpeechRecognizer limited vocabulary) + spoken readout
   (NSSpeechSynthesizer), AppleScript commands for Shortcuts/Siri on
   macOS 12+. AirPods is a trademark of Apple Inc.; nominative use only,
   no Apple assets, no private APIs, no undocumented protocol claims. */
#import <Cocoa/Cocoa.h>
#import <IOBluetooth/IOBluetooth.h>
#include "apdcore.h"
#include <string.h>
#include <time.h>

static NSString *const APDVersion = @"apd-test-8";
static NSString *const APDName = @"AirPods Max Diagnostics";

static NSString *runTool(NSString *path, NSArray<NSString *> *args) {
    NSTask *t = [[NSTask alloc] init];
    t.launchPath = path;
    t.arguments = args;
    NSPipe *pipe = [NSPipe pipe];
    t.standardOutput = pipe;
    t.standardError = [NSPipe pipe];
    @try { [t launch]; } @catch (NSException *e) { return @""; }
    NSData *d = [[pipe fileHandleForReading] readDataToEndOfFile];
    [t waitUntilExit];
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"";
}
static BOOL containsCI(NSString *hay, NSString *needle) {
    return [hay rangeOfString:needle
                      options:NSCaseInsensitiveSearch].location != NSNotFound;
}

@interface APDController : NSObject <NSWindowDelegate, NSSpeechRecognizerDelegate>
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) NSTextView *reportView;
@property (nonatomic, strong) NSTextField *statusField;
@property (nonatomic, strong) NSTextField *linkField;
@property (nonatomic, strong) NSButton *voiceButton;
@property (nonatomic, strong) NSButton *speakToggle;
@property (nonatomic, strong) NSSpeechSynthesizer *synth;
@property (nonatomic, strong) NSSpeechRecognizer *recognizer;
@property (nonatomic, strong) NSTimer *monitorTimer;
@property (nonatomic, strong) IOBluetoothDevice *device;
@property (nonatomic) apd_probes probes;
@property (nonatomic) apd_link_monitor link;
@property (nonatomic) int reconnectAttempt;
@property (nonatomic) BOOL monitoring;
@property (nonatomic, copy) NSString *lastReport;
- (void)showWindow;
- (void)runDiagnostics:(id)sender;
- (void)speakSummary;
- (NSString *)connectionStatusText;
@end

static APDController *gController = nil;

@implementation APDController

- (instancetype)init {
    self = [super init];
    if (self) {
        apd_link_init(&_link);
        _synth = [[NSSpeechSynthesizer alloc] init];
        gController = self;
    }
    return self;
}

- (NSButton *)button:(NSString *)title action:(SEL)sel x:(CGFloat)x y:(CGFloat)y
               width:(CGFloat)w {
    NSButton *b = [[NSButton alloc] initWithFrame:NSMakeRect(x, y, w, 28)];
    b.title = title;
    b.bezelStyle = NSBezelStyleRounded;
    b.target = self;
    b.action = sel;
    return b;
}

- (void)showWindow {
    NSRect frame = NSMakeRect(0, 0, 680, 560);
    self.window = [[NSWindow alloc]
        initWithContentRect:frame
                  styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                             NSWindowStyleMaskMiniaturizable |
                             NSWindowStyleMaskResizable)
                    backing:NSBackingStoreBuffered defer:NO];
    self.window.title = [NSString stringWithFormat:@"%@ %@", APDName, APDVersion];
    self.window.delegate = self;
    NSView *root = self.window.contentView;

    self.statusField = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 516, 648, 24)];
    self.statusField.editable = NO; self.statusField.bordered = NO;
    self.statusField.backgroundColor = [NSColor clearColor];
    self.statusField.font = [NSFont boldSystemFontOfSize:14];
    self.statusField.stringValue = @"Run diagnostics to begin.";
    [root addSubview:self.statusField];

    self.linkField = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 492, 648, 20)];
    self.linkField.editable = NO; self.linkField.bordered = NO;
    self.linkField.backgroundColor = [NSColor clearColor];
    self.linkField.font = [NSFont systemFontOfSize:12];
    self.linkField.stringValue = @"Bluetooth link monitor: off.";
    [root addSubview:self.linkField];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(16, 96, 648, 388)];
    scroll.hasVerticalScroller = YES;
    scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.reportView = [[NSTextView alloc] initWithFrame:scroll.bounds];
    self.reportView.editable = NO;
    self.reportView.font = [NSFont fontWithName:@"Menlo" size:11] ?:
                           [NSFont systemFontOfSize:11];
    self.reportView.string =
        @"AirPods Max Diagnostics — diagnose and recover a non-responsive "
        @"AirPods Max (Lightning generation).\n\n"
        @"Voice: enable Voice Control, then say \"run diagnostics\", "
        @"\"read the report\", \"connection status\", \"restart guidance\", "
        @"\"help\", or \"stop\".\n"
        @"Siri: on macOS 12+, add a Shortcuts \"Run AppleScript\" action "
        @"(tell application \"AirPodsMaxDiag\" to run diagnostics) and "
        @"invoke it by voice. SiriKit/App Intents cannot host a custom "
        @"diagnostic domain at this app's 10.13 floor — see README.";
    scroll.documentView = self.reportView;
    [root addSubview:scroll];

    [root addSubview:[self button:@"Run Diagnostics"
                           action:@selector(runDiagnostics:) x:16 y:56 width:150]];
    [root addSubview:[self button:@"Read Aloud"
                           action:@selector(readAloud:) x:174 y:56 width:110]];
    self.voiceButton = [self button:@"Voice Control: Off"
                             action:@selector(toggleVoice:) x:292 y:56 width:160];
    [root addSubview:self.voiceButton];
    [root addSubview:[self button:@"Link Monitor"
                           action:@selector(toggleMonitor:) x:460 y:56 width:120]];
    [root addSubview:[self button:@"Save Report"
                           action:@selector(saveReport:) x:588 y:56 width:92]];

    [root addSubview:[self button:@"Restart Guidance…"
                           action:@selector(restartGuidance:) x:16 y:16 width:150]];
    [root addSubview:[self button:@"Factory Reset…"
                           action:@selector(factoryReset:) x:174 y:16 width:130]];
    [root addSubview:[self button:@"Restart Services…"
                           action:@selector(restartServices:) x:312 y:16 width:150]];
    self.speakToggle = [[NSButton alloc] initWithFrame:NSMakeRect(470, 16, 210, 28)];
    self.speakToggle.buttonType = NSButtonTypeSwitch;
    self.speakToggle.title = @"Speak verdict after diagnostics";
    self.speakToggle.state = NSControlStateValueOn;
    [root addSubview:self.speakToggle];

    [self.window center];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)appendLog:(NSString *)line {
    NSString *stamp = [NSDateFormatter localizedStringFromDate:[NSDate date]
                                                     dateStyle:NSDateFormatterNoStyle
                                                     timeStyle:NSDateFormatterMediumStyle];
    self.reportView.string = [self.reportView.string
        stringByAppendingFormat:@"\n[%@] %@", stamp, line];
    [self.reportView scrollRangeToVisible:
        NSMakeRange(self.reportView.string.length, 0)];
}

/* ---------- probes ---------- */
- (IOBluetoothDevice *)findDevice {
    for (IOBluetoothDevice *d in [IOBluetoothDevice pairedDevices]) {
        NSString *n = d.name ?: @"";
        if (containsCI(n, @"AirPods Max")) return d;
    }
    return nil;
}

- (void)runDiagnostics:(id)sender {
    (void)sender;
    self.statusField.stringValue = @"Running diagnostics…";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *usb = runTool(@"/usr/sbin/system_profiler",
                                @[@"SPUSBDataType"]);
        NSString *bt = runTool(@"/usr/sbin/system_profiler",
                               @[@"SPBluetoothDataType"]);
        NSString *audio = runTool(@"/usr/sbin/system_profiler",
                                  @[@"SPAudioDataType"]);
        apd_probes p; memset(&p, 0, sizeof(p));
        p.usb_found = containsCI(usb, @"AirPods Max") ||
                      (containsCI(usb, @"0x05ac") && containsCI(usb, @"0x1109"));
        p.dfu_present = containsCI(usb, @"DFU") && containsCI(usb, @"Apple");
        p.audio_found = containsCI(audio, @"AirPods Max");
        p.bt_paired = containsCI(bt, @"AirPods Max");
        IOBluetoothHostController *hc = [IOBluetoothHostController defaultController];
        p.bt_power_on = (hc.powerState == kBluetoothHCIPowerStateON);
        __block IOBluetoothDevice *dev = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{ dev = [self findDevice]; });
        p.bt_connected = dev ? dev.isConnected : containsCI(bt, @"Connected: Yes");
        if (dev) p.bt_paired = 1;
        /* USB power: profiler reports requested/available current in mA. */
        p.power_short = 0;
        NSRegularExpression *re = [NSRegularExpression
            regularExpressionWithPattern:@"Current Available \\(mA\\): (\\d+)"
                                 options:0 error:nil];
        NSTextCheckingResult *m = [re firstMatchInString:usb options:0
                                                   range:NSMakeRange(0, usb.length)];
        if (m && p.usb_found) {
            int avail = [[usb substringWithRange:[m rangeAtIndex:1]] intValue];
            if (avail > 0 && avail < 500) p.power_short = 1;
        }
        int rssi = dev && dev.isConnected ? (int)dev.rawRSSI : 0;
        apd_verdict v = apd_verdict_for(&p);
        NSString *report = [NSString stringWithFormat:
            @"%@ %@ — diagnostic report\n"
            @"USB enumeration: %@\nAudio device: %@\n"
            @"Bluetooth paired: %@  connected: %@  radio: %@\n"
            @"Signal: %@ (%d dBm)\nUSB power short: %@  DFU node: %@\n\n"
            @"Verdict: %s\n%s\n",
            APDName, APDVersion,
            p.usb_found ? @"found" : @"not found",
            p.audio_found ? @"present" : @"absent",
            p.bt_paired ? @"yes" : @"no",
            p.bt_connected ? @"yes" : @"no",
            p.bt_power_on ? @"on" : @"off",
            [NSString stringWithUTF8String:
                apd_rssi_label(apd_rssi_classify(rssi))], rssi,
            p.power_short ? @"yes" : @"no",
            p.dfu_present ? @"yes" : @"no",
            apd_verdict_title(v), apd_verdict_advice(v)];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.probes = p;
            self.device = dev;
            self.lastReport = report;
            self.reportView.string = report;
            self.statusField.stringValue =
                [NSString stringWithUTF8String:apd_verdict_title(v)];
            if (self.speakToggle.state == NSControlStateValueOn)
                [self speakSummary];
        });
    });
}

- (void)speakSummary {
    char buf[640];
    apd_probes p = self.probes;
    int rssi = self.device && self.device.isConnected
                   ? (int)self.device.rawRSSI : 0;
    apd_spoken_summary(buf, sizeof(buf), &p, rssi,
                       apd_link_is_flapping(&_link, (long)time(NULL)));
    [self.synth stopSpeaking];
    [self.synth startSpeakingString:
        [NSString stringWithUTF8String:buf]];
}

- (NSString *)connectionStatusText {
    IOBluetoothDevice *d = self.device ?: [self findDevice];
    if (!d) return @"No paired AirPods Max found.";
    if (!d.isConnected)
        return [NSString stringWithFormat:@"%@ is paired but not connected.",
                d.name ?: @"AirPods Max"];
    int rssi = (int)d.rawRSSI;
    return [NSString stringWithFormat:
        @"%@ connected. Signal %s, %d dBm. Drops this session: %d, "
        @"reconnects: %d.%@",
        d.name ?: @"AirPods Max",
        apd_rssi_label(apd_rssi_classify(rssi)), rssi,
        _link.drops_total, _link.reconnects_total,
        apd_link_is_flapping(&_link, (long)time(NULL))
            ? @" Warning: link is flapping." : @""];
}

- (void)readAloud:(id)sender { (void)sender; [self speakSummary]; }

- (void)saveReport:(id)sender {
    (void)sender;
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.nameFieldStringValue = @"AirPodsMaxDiag-report.txt";
    if ([panel runModal] == NSModalResponseOK && panel.URL) {
        [(self.lastReport ?: self.reportView.string)
            writeToURL:panel.URL atomically:YES
              encoding:NSUTF8StringEncoding error:nil];
    }
}

/* ---------- Bluetooth link stability monitor ---------- */
- (void)toggleMonitor:(id)sender {
    (void)sender;
    self.monitoring = !self.monitoring;
    if (self.monitoring) {
        self.device = [self findDevice];
        self.monitorTimer = [NSTimer scheduledTimerWithTimeInterval:5.0
            target:self selector:@selector(monitorTick)
            userInfo:nil repeats:YES];
        [self appendLog:@"Link monitor on (5 s poll, IOBluetooth)."];
        [self monitorTick];
    } else {
        [self.monitorTimer invalidate];
        self.monitorTimer = nil;
        self.linkField.stringValue = @"Bluetooth link monitor: off.";
        [self appendLog:@"Link monitor off."];
    }
}

- (void)monitorTick {
    if (!self.device) self.device = [self findDevice];
    IOBluetoothDevice *d = self.device;
    long now = (long)time(NULL);
    if (!d) {
        self.linkField.stringValue =
            @"Link monitor: no paired AirPods Max found.";
        return;
    }
    int connected = d.isConnected ? 1 : 0;
    int rssi = connected ? (int)d.rawRSSI : 0;
    apd_link_event ev = apd_link_sample(&_link, connected, rssi, now);
    if (ev == APD_LINK_DROPPED) {
        [self appendLog:[NSString stringWithFormat:
            @"Bluetooth link DROPPED (drop #%d). Reconnect with backoff.",
            _link.drops_total]];
        self.reconnectAttempt = 0;
        [self scheduleReconnect];
    } else if (ev == APD_LINK_RECONNECTED) {
        [self appendLog:@"Bluetooth link reconnected."];
        self.reconnectAttempt = 0;
    }
    BOOL stale = apd_link_is_stale(&_link, self.probes.audio_found, now, 60);
    self.linkField.stringValue = [NSString stringWithFormat:
        @"Link: %@ · signal %s (%d dBm, smoothed %.0f) · drops %d · "
        @"reconnects %d%@%@",
        connected ? @"connected" : @"disconnected",
        apd_rssi_label(apd_rssi_classify(rssi)), rssi, _link.rssi_smoothed,
        _link.drops_total, _link.reconnects_total,
        apd_link_is_flapping(&_link, now) ? @" · FLAPPING" : @"",
        stale ? @" · STALE (connected, no audio/RSSI evidence — "
                @"disconnect/reconnect or Restart Services)" : @""];
}

- (void)scheduleReconnect {
    if (!self.monitoring || !self.device || self.device.isConnected) return;
    int delay = apd_backoff_seconds(self.reconnectAttempt);
    [self appendLog:[NSString stringWithFormat:
        @"Reconnect attempt %d in %d s.", self.reconnectAttempt + 1, delay]];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)delay * NSEC_PER_SEC),
                   dispatch_get_main_queue(), ^{
        if (!self.monitoring || !self.device || self.device.isConnected)
            return;
        IOReturn r = [self.device openConnection];
        if (r != kIOReturnSuccess) {
            self.reconnectAttempt++;
            if (self.reconnectAttempt < 8) [self scheduleReconnect];
            else [self appendLog:
                @"Reconnect gave up after 8 attempts. Guidance: toggle "
                @"Bluetooth off/on, forget and re-pair, or guided restart "
                @"(noise-control button + Digital Crown, amber flash)."];
        }
    });
}

/* ---------- voice control (NSSpeechRecognizer) ---------- */
- (void)toggleVoice:(id)sender {
    (void)sender;
    if (self.recognizer) {
        [self.recognizer stopListening];
        self.recognizer = nil;
        self.voiceButton.title = @"Voice Control: Off";
        return;
    }
    NSSpeechRecognizer *rec = [[NSSpeechRecognizer alloc] init];
    if (!rec) {
        [self appendLog:@"Speech recognition unavailable on this system."];
        return;
    }
    rec.commands = @[@"run diagnostics", @"read the report",
                     @"connection status", @"restart guidance",
                     @"help", @"stop"];
    rec.listensInForegroundOnly = NO;
    rec.blocksOtherRecognizers = YES;
    rec.delegate = self;
    self.recognizer = rec;
    [rec startListening];
    self.voiceButton.title = @"Voice Control: On";
    [self appendLog:
        @"Voice control on. Say: run diagnostics / read the report / "
        @"connection status / restart guidance / help / stop. "
        @"Limited-vocabulary recognizer; microphone permission may be "
        @"requested on macOS 10.14+."];
}

- (void)speechRecognizer:(NSSpeechRecognizer *)sender
     didRecognizeCommand:(NSString *)command {
    (void)sender;
    apd_command c = apd_parse_command(command.UTF8String);
    [self appendLog:[NSString stringWithFormat:@"Heard: \"%@\"", command]];
    switch (c) {
    case APD_CMD_RUN_DIAGNOSTICS:   [self runDiagnostics:nil]; break;
    case APD_CMD_READ_REPORT:       [self speakSummary]; break;
    case APD_CMD_CONNECTION_STATUS: {
        NSString *s = [self connectionStatusText];
        [self appendLog:s];
        [self.synth stopSpeaking];
        [self.synth startSpeakingString:s];
        break;
    }
    case APD_CMD_STOP_SPEAKING:     [self.synth stopSpeaking]; break;
    case APD_CMD_RESTART_GUIDANCE:  [self restartGuidance:nil]; break;
    case APD_CMD_HELP: {
        NSString *s = @"Say run diagnostics, read the report, connection "
                      @"status, restart guidance, or stop.";
        [self appendLog:s];
        [self.synth stopSpeaking];
        [self.synth startSpeakingString:s];
        break;
    }
    default: break;
    }
}

/* ---------- guided recovery ---------- */
- (void)alert:(NSString *)title body:(NSString *)body {
    NSAlert *a = [[NSAlert alloc] init];
    a.messageText = title;
    a.informativeText = body;
    [a addButtonWithTitle:@"OK"];
    [a runModal];
}
- (void)restartGuidance:(id)sender {
    (void)sender;
    [self alert:@"Restart AirPods Max"
           body:@"1. Charge by cable at least a few minutes.\n"
                @"2. Press and hold the noise-control button and the Digital "
                @"Crown together until the status light flashes amber.\n"
                @"3. Release. Wait 30 seconds, then Run Diagnostics.\n"
                @"This does not erase pairing."];
}
- (void)factoryReset:(id)sender {
    (void)sender;
    [self alert:@"Factory Reset AirPods Max"
           body:@"Only after restart guidance fails.\n"
                @"1. Press and hold noise-control + Digital Crown about "
                @"15 seconds: light flashes amber, then white.\n"
                @"2. Release on white. Pairing is erased.\n"
                @"3. Re-pair in Bluetooth settings, then Run Diagnostics."];
}
- (void)restartServices:(id)sender {
    (void)sender;
    NSString *script =
        @"do shell script \"killall coreaudiod; killall bluetoothd\" "
        @"with administrator privileges";
    NSAppleScript *as = [[NSAppleScript alloc] initWithSource:script];
    NSDictionary *err = nil;
    [as executeAndReturnError:&err];
    [self appendLog:err ? @"Restart Services cancelled or failed."
                        : @"coreaudiod/bluetoothd restarted. Re-run "
                          @"diagnostics in a few seconds."];
}
@end

/* ---------- AppleScript commands (Shortcuts / Siri on macOS 12+) ---------- */
@interface APDRunDiagnosticsCommand : NSScriptCommand @end
@implementation APDRunDiagnosticsCommand
- (id)performDefaultImplementation {
    [gController runDiagnostics:nil];
    return @"Diagnostics started.";
}
@end
@interface APDReadAloudCommand : NSScriptCommand @end
@implementation APDReadAloudCommand
- (id)performDefaultImplementation {
    [gController speakSummary];
    return @"Reading summary aloud.";
}
@end
@interface APDConnectionStatusCommand : NSScriptCommand @end
@implementation APDConnectionStatusCommand
- (id)performDefaultImplementation {
    return [gController connectionStatusText];
}
@end

@interface APDAppDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) APDController *controller;
@end
@implementation APDAppDelegate
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    (void)n;
    self.controller = [[APDController alloc] init];
    [self.controller showWindow];
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)s {
    (void)s; return YES;
}
@end

static void installMenu(void) {
    NSMenu *menubar = [[NSMenu alloc] init];
    NSMenuItem *appItem = [[NSMenuItem alloc] init];
    [menubar addItem:appItem];
    NSMenu *appMenu = [[NSMenu alloc] init];
    [appMenu addItemWithTitle:[NSString stringWithFormat:@"About %@", APDName]
                       action:@selector(orderFrontStandardAboutPanel:)
                keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:[NSString stringWithFormat:@"Quit %@", APDName]
                       action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;
    NSApp.mainMenu = menubar;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc > 1 && strcmp(argv[1], "--version") == 0) {
            printf("%s %s\n", APDName.UTF8String, APDVersion.UTF8String);
            return 0;
        }
        if (argc > 1 && strcmp(argv[1], "--selftest") == 0) {
            apd_probes ok = {1,1,1,1,1,0,0};
            int good = apd_verdict_for(&ok) == APD_VERDICT_OK &&
                       apd_backoff_seconds(2) == 8 &&
                       apd_parse_command("run diagnostics") ==
                           APD_CMD_RUN_DIAGNOSTICS;
            printf("selftest %s\n", good ? "pass" : "FAIL");
            return good ? 0 : 1;
        }
        NSApplication *app = [NSApplication sharedApplication];
        installMenu();
        APDAppDelegate *delegate = [[APDAppDelegate alloc] init];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
