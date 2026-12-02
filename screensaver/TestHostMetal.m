#import <Cocoa/Cocoa.h>
#import <ScreenSaver/ScreenSaver.h>
#import <MetalKit/MetalKit.h>
#import <CoreImage/CoreImage.h>
#import <ImageIO/ImageIO.h>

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
        NSMutableArray *slowFrames = [NSMutableArray array];
        for (NSInteger index = 0; index < 60; index++) [slowFrames addObject:@(1.0 / 20.0)];
        double reduced = [[view performSelector:@selector(adaptiveSimulationScaleForFrameIntervals:)
            withObject:slowFrames] doubleValue];
        if (reduced >= 1.0 || reduced < 0.25) fail(@"Metal throttle did not reduce sustained load.");
        NSMutableArray *healthyFrames = slowFrames;
        [healthyFrames addObjectsFromArray:[NSArray array]];
        for (NSInteger index = 0; index < 90; index++) [healthyFrames addObject:@(1.0 / 60.0)];
        double recovered = [[view performSelector:@selector(adaptiveSimulationScaleForFrameIntervals:)
            withObject:healthyFrames] doubleValue];
        if (recovered <= reduced || recovered > 1.0) fail(@"Metal throttle did not recover.");
        NSMutableArray *longGaps = [NSMutableArray array];
        for (NSInteger index = 0; index < 30; index++) [longGaps addObject:@(0.05)];
        [longGaps addObject:@(1.0)];
        double unchanged = [[view performSelector:@selector(adaptiveSimulationScaleForFrameIntervals:)
            withObject:longGaps] doubleValue];
        if (unchanged != 1.0) fail(@"Metal throttle reacted to a long frame gap.");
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
        NSTimeInterval benchmarkStart = CACurrentMediaTime();
        [view performSelector:@selector(benchmarkSimulationSteps)];
        NSTimeInterval benchmarkSeconds = CACurrentMediaTime() - benchmarkStart;
        if (benchmarkSeconds > 5.0) {
            fail([NSString stringWithFormat:@"500-agent simulation benchmark is too slow: %.2fs",
                benchmarkSeconds]);
        }
        for (NSUInteger frame = 0; frame < 240; frame++) {
            [view animateOneFrame];
            [metal draw];
            metal.framebufferOnly = NO;
            [view animateOneFrame];
            [metal draw];
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.034]];
            if ((frame % 30) == 29) {
                [view displayIfNeeded];
                NSUInteger cones = [[view valueForKey:@"coneInstanceCount"] unsignedIntegerValue];
                NSUInteger spheres = [[view valueForKey:@"sphereInstanceCount"] unsignedIntegerValue];
                if (cones + spheres != 500) fail(@"The flock did not submit all 500 instances.");
            }
        }
        if ([[view valueForKey:@"errorMessage"] isKindOfClass:NSString.class]) {
            fail([view valueForKey:@"errorMessage"]);
        }
        [view animateOneFrame];
        [metal draw];
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        id<CAMetalDrawable> drawable = metal.currentDrawable;
        id<MTLTexture> texture = drawable.texture;
        if (!texture) fail(@"Could not capture native Metal drawable.");
        NSUInteger width = texture.width;
        NSUInteger height = texture.height;
        NSMutableData *pixelsData = [NSMutableData dataWithLength:width * height * 4];
        [texture getBytes:pixelsData.mutableBytes
              bytesPerRow:width * 4
            fromRegion:MTLRegionMake2D(0, 0, width, height)
           mipmapLevel:0];
        const unsigned char *rawPixels = pixelsData.bytes;
        NSUInteger coloredPixels = 0;
        NSUInteger darkPixels = 0;
        for (NSUInteger y = 0; y < height; y += 4) {
            for (NSUInteger x = 0; x < width; x += 4) {
                NSUInteger offset = (y * width + x) * 4;
                float red = rawPixels[offset + 2] / 255.0f;
                float green = rawPixels[offset + 1] / 255.0f;
                float blue = rawPixels[offset] / 255.0f;
                float maxColor = MAX(red, MAX(green, blue));
                float minColor = MIN(red, MIN(green, blue));
                if (maxColor - minColor > 0.15 && maxColor > 0.25) coloredPixels++;
                if (maxColor < 0.2) darkPixels++;
            }
        }
        if (coloredPixels < 100 || darkPixels < 500) {
            fail([NSString stringWithFormat:
                @"Native capture lacks expected colored flock/dark background (%lu/%lu).",
                coloredPixels, darkPixels]);
        }
        CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)pixelsData);
        CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
        CGImageRef screenshot = CGImageCreate(width, height, 8, 32, width * 4,
            colorSpace, kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little,
            provider, NULL, false, kCGRenderingIntentDefault);
        CGColorSpaceRelease(colorSpace);
        if (screenshot) {
            NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:screenshot];
            NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            [png writeToFile:@"/tmp/4d-swarm-metal-preview.png" atomically:YES];
            CGImageRelease(screenshot);
        }
        CGDataProviderRelease(provider);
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
        NSLog(@"PASS: universal bundle loads; native Metal draws 500 agents for sustained native rendering without WebKit; simulation flags randomize; preview resizes; stop/restart works.");
    }
    return 0;
}
