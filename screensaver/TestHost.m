#import <Cocoa/Cocoa.h>
#import <ScreenSaver/ScreenSaver.h>
#import <WebKit/WebKit.h>

static void fail(NSString *message) { NSLog(@"FAIL: %@", message); exit(1); }

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 2) fail(@"Expected a .saver bundle path.");
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        NSBundle *bundle = [NSBundle bundleWithPath:@(argv[1])];
        NSError *error = nil;
        if (![bundle loadAndReturnError:&error]) fail(error.description);
        ScreenSaverView *view = [[bundle.principalClass alloc]
            initWithFrame:NSMakeRect(0, 0, 800, 600) isPreview:YES];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:view.bounds
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        window.contentView = view;
        window.title = @"4D Swarm WebKit test";
        [window center]; [window makeKeyAndOrderFront:nil]; [NSApp activateIgnoringOtherApps:YES];
        [view startAnimation];
        WKWebView *web = [view valueForKey:@"webView"];
        if (!web || web.superview != view) fail(@"WKWebView was not attached.");
        NSString *probe = @"(() => {const c=document.querySelector('canvas');"
            "return !!c&&c.width>0&&c.height>0"
            "&&document.querySelector('#randomize-vectors').checked"
            "&&[...document.querySelectorAll('[data-movement]')].every(i=>i.disabled)"
            "&&document.body.classList.contains('screensaver')})();";
        __block BOOL ready = NO;
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:30];
        while (!ready && deadline.timeIntervalSinceNow > 0) {
            [web evaluateJavaScript:probe completionHandler:^(id result, NSError *jsError) {
                if (!jsError) ready = [result boolValue];
            }];
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
        }
        if (!ready) {
            __block NSString *diagnostic = nil;
            [web evaluateJavaScript:
                @"JSON.stringify({title:document.title,url:location.href,body:document.body.className,"
                 "canvas:!!document.querySelector('canvas'),canvasSize:[document.querySelector('canvas')?.width,document.querySelector('canvas')?.height],"
                 "fullscreenDisplay:getComputedStyle(document.querySelector('#toggle-fullscreen')).display,"
                 "randomize:document.querySelector('#randomize-vectors')?.checked,"
                 "disabled:[...document.querySelectorAll('[data-movement]')].filter(i=>i.disabled).length,"
                 "text:document.body.innerText.slice(-300)})"
                completionHandler:^(id result, NSError *jsError) {
                    diagnostic = [NSString stringWithFormat:@"%@ / %@", result, jsError];
                }];
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];
            fail(diagnostic ?: [view valueForKey:@"errorMessage"] ?: @"WebKit page did not become ready.");
        }
        __block BOOL pending = NO;
        __block NSUInteger frames = 0;
        NSDate *frameDeadline = [NSDate dateWithTimeIntervalSinceNow:3];
        while (frameDeadline.timeIntervalSinceNow > 0) {
            if (!pending) {
                pending = YES;
                [web evaluateJavaScript:@"window.__swarmScreenSaverFrame(); true"
                    completionHandler:^(id result, NSError *jsError) {
                        if (!jsError && [result boolValue]) frames++;
                        pending = NO;
                    }];
            }
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
        if (frames < 20) fail(@"WebKit canvas simulation did not advance continuously.");
        [view stopAnimation];
        if ([view valueForKey:@"webView"] || view.subviews.count) fail(@"WebView was not released.");
        [view startAnimation];
        if (![view valueForKey:@"webView"]) fail(@"WebView did not restart.");
        [view stopAnimation];
        NSLog(@"PASS: WebKit screensaver loads offline, starts Randomize, renders continuously, and cleanly restarts.");
    }
    return 0;
}
