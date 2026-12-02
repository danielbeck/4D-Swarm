#import <Cocoa/Cocoa.h>
#import <ScreenSaver/ScreenSaver.h>
#import <WebKit/WebKit.h>

@interface SwarmScreenSaverView : ScreenSaverView <WKNavigationDelegate>
@property(nonatomic, strong) WKWebView *webView;
@property(nonatomic, copy) NSString *errorMessage;
@end

@implementation SwarmScreenSaverView

- (instancetype)initWithFrame:(NSRect)frame isPreview:(BOOL)isPreview {
    self = [super initWithFrame:frame isPreview:isPreview];
    if (!self) return nil;
    self.animationTimeInterval = 1.0 / 60.0;
    self.wantsLayer = YES;
    return self;
}

- (void)startAnimation {
    [super startAnimation];
    if (self.webView) return;

    WKWebViewConfiguration *configuration = [[WKWebViewConfiguration alloc] init];
    configuration.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    self.webView = [[WKWebView alloc] initWithFrame:self.bounds configuration:configuration];
    self.webView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.webView.navigationDelegate = self;
    self.webView.underPageBackgroundColor = NSColor.blackColor;
    [self addSubview:self.webView];

    NSURL *url = [[NSBundle bundleForClass:self.class] URLForResource:@"index" withExtension:@"html"];
    if (!url) {
        [self showError:@"Bundled index.html is missing."];
        return;
    }
    [self.webView loadFileURL:url allowingReadAccessToURL:url.URLByDeletingLastPathComponent];
}

- (void)stopAnimation {
    [self.webView stopLoading];
    self.webView.navigationDelegate = nil;
    [self.webView removeFromSuperview];
    self.webView = nil;
    [super stopAnimation];
}

- (void)animateOneFrame {
    // The page owns requestAnimationFrame; ScreenSaverView owns its lifecycle.
}

- (void)drawRect:(NSRect)dirtyRect {
    if (!self.errorMessage) return;
    [NSColor.blackColor setFill];
    NSRectFill(dirtyRect);
    NSString *message = [NSString stringWithFormat:@"4D Swarm could not start\n\n%@", self.errorMessage];
    [message drawInRect:NSInsetRect(self.bounds, 30, 30) withAttributes:@{
        NSFontAttributeName: [NSFont monospacedSystemFontOfSize:16 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName: NSColor.systemPinkColor,
    }];
}

- (void)showError:(NSString *)message {
    self.errorMessage = message;
    NSLog(@"4D Swarm screensaver: %@", message);
    [self setNeedsDisplay:YES];
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.errorMessage = nil;
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation
     withError:(NSError *)error {
    [self showError:[NSString stringWithFormat:
        @"Navigation failed for %@: %@ (code %ld).",
        error.userInfo[NSURLErrorFailingURLStringErrorKey] ?: webView.URL.absoluteString ?: @"the bundled page",
        error.localizedDescription, (long)error.code]];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation
     withError:(NSError *)error {
    [self showError:[NSString stringWithFormat:
        @"Navigation failed for %@: %@ (code %ld).",
        error.userInfo[NSURLErrorFailingURLStringErrorKey] ?: webView.URL.absoluteString ?: @"the bundled page",
        error.localizedDescription, (long)error.code]];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    [self showError:@"The WebKit rendering process stopped."];
}

@end
