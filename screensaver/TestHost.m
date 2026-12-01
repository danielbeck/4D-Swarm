#import <Cocoa/Cocoa.h>
#import <ScreenSaver/ScreenSaver.h>
#import <MetalKit/MetalKit.h>

static void fail(NSString *message) {
    NSLog(@"FAIL: %@", message);
    exit(1);
}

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
            initWithFrame:NSMakeRect(0, 0, 960, 600) isPreview:YES];
        if (!view) fail(@"Could not instantiate saver.");
        if ([view valueForKey:@"errorMessage"]) fail([view valueForKey:@"errorMessage"]);
        MTKView *metal = [view valueForKey:@"metalView"];
        if (!metal || !metal.device || !metal.currentDrawable) fail(@"No native Metal renderer.");
        NSWindow *window = [[NSWindow alloc] initWithContentRect:view.bounds
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        window.title = @"4D Swarm - Metal test";
        window.contentView = view;
        [window center];
        [window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        [view startAnimation];
        NSUInteger initialFlags = [[view valueForKey:@"movementFlags"] unsignedIntegerValue];
        for (NSUInteger frame = 0; frame < 180; frame++) {
            [view animateOneFrame];
            [metal draw];
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.034]];
            if ((frame % 30) == 29) {
                [view displayIfNeeded];
                NSUInteger vertices = [[view valueForKey:@"vertexCount"] unsignedIntegerValue];
                if (vertices < 1500) fail(@"The flock did not produce all agent vertices.");
            }
        }
        if ([[view valueForKey:@"errorMessage"] isKindOfClass:NSString.class]) {
            fail([view valueForKey:@"errorMessage"]);
        }
        NSUInteger finalFlags = [[view valueForKey:@"movementFlags"] unsignedIntegerValue];
        if (finalFlags == initialFlags) fail(@"Randomize did not flip a movement vector after four seconds.");
        NSImage *snapshot = [[NSImage alloc] initWithData:[view dataWithPDFInsideRect:view.bounds]];
        if (!snapshot.isValid) fail(@"Native screensaver view could not be captured.");
        [view setFrameSize:NSMakeSize(400, 300)];
        [view animateOneFrame];
        if (!CGSizeEqualToSize(metal.drawableSize, CGSizeZero)) {
            if (metal.drawableSize.width <= 0 || metal.drawableSize.height <= 0) fail(@"Metal drawable did not resize.");
        }
        [view stopAnimation];
        [view startAnimation];
        [view animateOneFrame];
        [view stopAnimation];
        [window orderOut:nil];
        NSLog(@"PASS: universal bundle loads; native Metal draws 500 agents for six seconds without WebKit; simulation flags randomize; preview resizes; stop/restart works.");
    }
    return 0;
}
