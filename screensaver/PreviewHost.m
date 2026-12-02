#import <Cocoa/Cocoa.h>
#import <ScreenSaver/ScreenSaver.h>
#import <MetalKit/MetalKit.h>

@interface PreviewWindowDelegate : NSObject <NSWindowDelegate>
@end

@implementation PreviewWindowDelegate
- (BOOL)windowShouldClose:(NSWindow *)sender {
    [NSApp terminate:sender];
    return YES;
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 2) return 64;
        NSBundle *bundle = [NSBundle bundleWithPath:@(argv[1])];
        NSError *error = nil;
        if (![bundle loadAndReturnError:&error]) {
            NSLog(@"Cannot load saver: %@", error);
            return 1;
        }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        ScreenSaverView *view = [[bundle.principalClass alloc]
            initWithFrame:NSMakeRect(0, 0, 1280, 800) isPreview:NO];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:view.bounds
            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
            backing:NSBackingStoreBuffered defer:NO];
        PreviewWindowDelegate *delegate = [[PreviewWindowDelegate alloc] init];
        window.delegate = delegate;
        window.title = @"4D Swarm Metal Preview";
        window.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
        window.contentView = view;
        [window center];
        [window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        [view startAnimation];
        [NSApp run];
    }
    return 0;
}
