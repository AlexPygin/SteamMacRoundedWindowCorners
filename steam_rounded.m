#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <stdlib.h>
#import <string.h>
#import <stdio.h>

static CGFloat gCornerRadius = 16.0;
static BOOL gDebug = NO;

static void (*orig_makeKeyAndOrderFront)(id, SEL, id) = NULL;
static void (*orig_orderFront)(id, SEL, id) = NULL;
static void (*orig_orderFrontRegardless)(id, SEL) = NULL;
static void (*orig_setContentView)(id, SEL, NSView *) = NULL;
static void (*orig_setOpaque)(id, SEL, BOOL) = NULL;
static void (*orig_setBackgroundColor)(id, SEL, NSColor *) = NULL;

static void debugLog(NSString *fmt, ...) {
    if (!gDebug) return;
    va_list args;
    va_start(args, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);

    FILE *f = fopen("/tmp/steam_rounded.log", "a");
    if (f) {
        fprintf(f, "[pid %d] %s\n", getpid(), msg.UTF8String);
        fclose(f);
    }
}

static BOOL isFullScreen(NSWindow *win) {
    return (win.styleMask & NSWindowStyleMaskFullScreen) != 0;
}

static BOOL shouldRoundWindow(NSWindow *win) {
    if (!win) return NO;
    if (isFullScreen(win)) return NO;
    // Skip popups, menus, tooltips, overlays
    if (win.level > NSNormalWindowLevel) return NO;
    // Skip internal macOS text input / candidate windows
    NSString *clsName = NSStringFromClass(win.class);
    if ([clsName hasPrefix:@"TUI"] || [clsName hasPrefix:@"_NS"]) return NO;
    // Skip tiny utility/dropdown windows
    NSSize sz = win.frame.size;
    if (sz.width < 200.0 || sz.height < 120.0) return NO;
    return YES;
}

static void applyRounding(NSWindow *win) {
    if (!win) return;

    NSView *cv = win.contentView;
    if (isFullScreen(win)) {
        if (cv && cv.layer) {
            cv.layer.cornerRadius = 0.0;
            cv.layer.masksToBounds = NO;
        }
        return;
    }

    if (!shouldRoundWindow(win)) {
        debugLog(@"skipping window %@ class=%@ style=0x%lx level=%ld size=%.0fx%.0f",
                 win.title, NSStringFromClass(win.class), (unsigned long)win.styleMask,
                 (long)win.level, win.frame.size.width, win.frame.size.height);
        return;
    }

    debugLog(@"rounding window '%@' class=%@ style=0x%lx level=%ld size=%.0fx%.0f radius=%.1f",
             win.title, NSStringFromClass(win.class), (unsigned long)win.styleMask,
             (long)win.level, win.frame.size.width, win.frame.size.height, gCornerRadius);

    if (orig_setOpaque) {
        orig_setOpaque(win, @selector(setOpaque:), NO);
    }
    if (orig_setBackgroundColor) {
        orig_setBackgroundColor(win, @selector(setBackgroundColor:), [NSColor clearColor]);
    }
    [win setHasShadow:YES];

    if (cv) {
        if (!cv.wantsLayer) {
            cv.wantsLayer = YES;
        }
        CALayer *layer = cv.layer;
        if (layer) {
            layer.cornerRadius = gCornerRadius;
            if (@available(macOS 10.15, *)) {
                layer.cornerCurve = kCACornerCurveContinuous;
            }
            layer.masksToBounds = YES;
        }
    }

    [win invalidateShadow];
}

static void swizzled_makeKeyAndOrderFront(id self, SEL _cmd, id sender) {
    if (orig_makeKeyAndOrderFront) {
        orig_makeKeyAndOrderFront(self, _cmd, sender);
    }
    applyRounding((NSWindow *)self);
    NSWindow *win = (NSWindow *)self;
    dispatch_async(dispatch_get_main_queue(), ^{
        applyRounding(win);
    });
}

static void swizzled_orderFront(id self, SEL _cmd, id sender) {
    if (orig_orderFront) {
        orig_orderFront(self, _cmd, sender);
    }
    applyRounding((NSWindow *)self);
}

static void swizzled_orderFrontRegardless(id self, SEL _cmd) {
    if (orig_orderFrontRegardless) {
        orig_orderFrontRegardless(self, _cmd);
    }
    applyRounding((NSWindow *)self);
}

static void swizzled_setContentView(id self, SEL _cmd, NSView *view) {
    if (orig_setContentView) {
        orig_setContentView(self, _cmd, view);
    }
    applyRounding((NSWindow *)self);
}

static void swizzled_setOpaque(id self, SEL _cmd, BOOL opaque) {
    if (opaque && shouldRoundWindow((NSWindow *)self)) {
        opaque = NO;
    }
    if (orig_setOpaque) {
        orig_setOpaque(self, _cmd, opaque);
    }
}

static void swizzled_setBackgroundColor(id self, SEL _cmd, NSColor *color) {
    if (shouldRoundWindow((NSWindow *)self)) {
        color = [NSColor clearColor];
    }
    if (orig_setBackgroundColor) {
        orig_setBackgroundColor(self, _cmd, color);
    }
}

static void swizzleMethod(Class cls, SEL sel, IMP newImp, IMP *origImpOut) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    *origImpOut = method_setImplementation(m, newImp);
}

static BOOL isSteamProcess(void) {
    char path[4096];
    uint32_t size = sizeof(path);
    if (_NSGetExecutablePath(path, &size) != 0) {
        return NO;
    }
    const char *base = strrchr(path, '/');
    base = base ? base + 1 : path;
    return (strcmp(base, "steam_osx") == 0 ||
            strcmp(base, "Steam Helper") == 0);
}

__attribute__((constructor))
static void steamRoundedInit(void) {
    if (!isSteamProcess()) {
        return;
    }

    const char *debugEnv = getenv("STEAM_ROUNDED_DEBUG");
    if (debugEnv && strcmp(debugEnv, "1") == 0) {
        gDebug = YES;
    }

    const char *radiusEnv = getenv("STEAM_CORNER_RADIUS");
    if (radiusEnv && radiusEnv[0] != '\0') {
        double val = atof(radiusEnv);
        if (val >= 0.0 && val <= 64.0) {
            gCornerRadius = (CGFloat)val;
        }
    }

    Class nsWindowClass = NSClassFromString(@"NSWindow");
    if (!nsWindowClass) {
        debugLog(@"NSWindow class not loaded, skipping hooks");
        return;
    }

    debugLog(@"initializing hooks with cornerRadius=%.1f", gCornerRadius);

    swizzleMethod(nsWindowClass, @selector(makeKeyAndOrderFront:),
                  (IMP)swizzled_makeKeyAndOrderFront, (IMP *)&orig_makeKeyAndOrderFront);
    swizzleMethod(nsWindowClass, @selector(orderFront:),
                  (IMP)swizzled_orderFront, (IMP *)&orig_orderFront);
    swizzleMethod(nsWindowClass, @selector(orderFrontRegardless),
                  (IMP)swizzled_orderFrontRegardless, (IMP *)&orig_orderFrontRegardless);
    swizzleMethod(nsWindowClass, @selector(setContentView:),
                  (IMP)swizzled_setContentView, (IMP *)&orig_setContentView);
    swizzleMethod(nsWindowClass, @selector(setOpaque:),
                  (IMP)swizzled_setOpaque, (IMP *)&orig_setOpaque);
    swizzleMethod(nsWindowClass, @selector(setBackgroundColor:),
                  (IMP)swizzled_setBackgroundColor, (IMP *)&orig_setBackgroundColor);

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserverForName:NSWindowDidEnterFullScreenNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
        applyRounding((NSWindow *)note.object);
    }];
    [nc addObserverForName:NSWindowDidExitFullScreenNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
        applyRounding((NSWindow *)note.object);
    }];
    [nc addObserverForName:NSWindowDidEndLiveResizeNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
        applyRounding((NSWindow *)note.object);
    }];
}
