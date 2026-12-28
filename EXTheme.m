//
//  EXTheme.m
//  EXTERNAL IOS
//
//  Monochrome design system: palette, EXLabel, surfaces, badges, buttons,
//  brand mark, notices, alerts and toasts. GPL-3.0-or-later.
//

#import "EXTheme.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

#pragma mark - Metrics

CGFloat const EXScreenMarginPhone = 16.0;
CGFloat const EXScreenMarginPad = 24.0;
CGFloat const EXContentMaxWidth = 980.0;
CGFloat const EXCardGap = 12.0;
CGFloat const EXCardCornerRadius = 22.0;
CGFloat const EXCardPadding = 16.0;
CGFloat const EXInsetCornerRadius = 16.0;
CGFloat const EXModalCornerRadius = 28.0;
CGFloat const EXWordmarkTracking = 5.2;

CGFloat const EXToastHeight = 32.0;
CGFloat const EXToastCornerRadius = 16.0;
CGFloat const EXToastFontSize = 12.5;
CGFloat const EXToastIconSize = 12.5;
CGFloat const EXToastBottomOffset = 76.0;
NSTimeInterval const EXToastVisibleSeconds = 2.0;
NSTimeInterval const EXToastDedupeWindow = 1.2;
NSTimeInterval const EXToastFadeInDuration = 0.22;
NSTimeInterval const EXToastFadeOutDuration = 0.18;

static const NSInteger EXToastViewTag = 0xE700A51;

// task-74 — single-instance / idempotent toast state (main thread only).
// `EXToastGeneration` is the token: a dismissal scheduled by an older show is a
// no-op, so only the most recent toast can ever be removed by its own timer.
static __weak UIView *EXToastCurrentView = nil;
static __weak EXLabel *EXToastCurrentLabel = nil;
static __weak UIImageView *EXToastCurrentIcon = nil;
static NSString *EXToastCurrentText = nil;
static NSUInteger EXToastGeneration = 0;
static CFTimeInterval EXToastShownAt = 0.0;

/// Contextual icon for a toast text (all SF Symbols on the iOS 15 allowlist).
static NSString *EXToastSymbolForText(NSString *text, NSString **outFallback)
{
    NSString *lower = [text lowercaseString] ?: @"";
    if ([lower rangeOfString:@"não foi possível"].location != NSNotFound ||
        [lower rangeOfString:@"nao foi possivel"].location != NSNotFound ||
        [lower rangeOfString:@"falha"].location != NSNotFound ||
        [lower rangeOfString:@"erro"].location != NSNotFound) {
        if (outFallback != NULL) *outFallback = @"exclamationmark.triangle";
        return @"exclamationmark.triangle.fill";
    }
    if ([lower rangeOfString:@"copiad"].location != NSNotFound) {
        if (outFallback != NULL) *outFallback = @"doc.on.doc";
        return @"doc.on.doc";
    }
    if ([lower rangeOfString:@"atualizado"].location != NSNotFound) {
        if (outFallback != NULL) *outFallback = @"arrow.clockwise";
        return @"arrow.clockwise";
    }
    if (outFallback != NULL) *outFallback = @"checkmark.circle";
    return @"checkmark";
}

/// Schedules the fade-out + removal of `toast` unless a newer showToast happened
/// in the meantime (generation token). Re-showing the same toast renews this timer.
static void EXToastScheduleDismiss(UIView *toast, EXLabel *label, UIImageView *icon, NSUInteger generation)
{
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(EXToastVisibleSeconds * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (generation != EXToastGeneration || EXToastCurrentView != toast) return;
        BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
        [UIView animateWithDuration:(reduce ? 0.01 : EXToastFadeOutDuration)
                              delay:0.0
                            options:(UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionAllowUserInteraction)
                         animations:^{
            toast.alpha = 0.0;
            if (!reduce) toast.transform = CGAffineTransformMakeTranslation(0.0, 6.0);
        } completion:^(BOOL finished) {
            (void)finished;
            if (generation != EXToastGeneration) return;
            if (EXToastCurrentView == toast) {
                [toast removeFromSuperview];
                EXToastCurrentView = nil;
                EXToastCurrentLabel = nil;
                EXToastCurrentIcon = nil;
                EXToastCurrentText = nil;
                (void)label;
                (void)icon;
            }
        }];
    });
}

#pragma mark - EXTheme

NSNotificationName const EXThemeDidChangeNotification = @"EXThemeDidChangeNotification";
static NSString *const EXThemeModeDefaultsKey = @"EXThemeMode";
static NSInteger sEXThemeMode = -1;

@implementation EXTheme

+ (EXThemeMode)themeMode
{
    if (sEXThemeMode < 0) {
        NSString *stored = [[NSUserDefaults standardUserDefaults] stringForKey:EXThemeModeDefaultsKey];
        sEXThemeMode = [stored isEqualToString:@"light"] ? EXThemeModeLight : EXThemeModeDark;
    }
    return (EXThemeMode)sEXThemeMode;
}

+ (void)setThemeMode:(EXThemeMode)mode
{
    EXThemeMode normalized = (mode == EXThemeModeLight) ? EXThemeModeLight : EXThemeModeDark;
    EXThemeMode previous = [self themeMode];
    sEXThemeMode = normalized;
    [[NSUserDefaults standardUserDefaults] setObject:(normalized == EXThemeModeLight ? @"light" : @"dark")
                                                forKey:EXThemeModeDefaultsKey];
    if (previous != normalized) {
        [[NSNotificationCenter defaultCenter] postNotificationName:EXThemeDidChangeNotification object:nil];
    }
}

+ (BOOL)isLightTheme { return [self themeMode] == EXThemeModeLight; }
+ (UIUserInterfaceStyle)userInterfaceStyle { return [self isLightTheme] ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark; }
+ (UIStatusBarStyle)statusBarStyle { return [self isLightTheme] ? UIStatusBarStyleDarkContent : UIStatusBarStyleLightContent; }
+ (UIColor *)inkWithAlpha:(CGFloat)alpha { return [self isLightTheme] ? [UIColor colorWithWhite:0.0 alpha:alpha] : [UIColor colorWithWhite:1.0 alpha:alpha]; }

+ (UIColor *)background
{
    // task-86 light: "papel" #F5F5F2 (dark unchanged #050505).
    return [self isLightTheme] ? [UIColor colorWithWhite:0.960784 alpha:1.0]
                               : [UIColor colorWithWhite:0.0196078 alpha:1.0];
}
+ (UIColor *)deepBackground
{
    return [self isLightTheme] ? [UIColor colorWithWhite:0.913725 alpha:1.0]  // #E9E9E4
                               : [UIColor colorWithWhite:0.0 alpha:1.0];
}
+ (UIColor *)surface
{
    return [self isLightTheme] ? [UIColor whiteColor] : [UIColor colorWithWhite:0.0509804 alpha:1.0];
}
+ (UIColor *)surfaceRaised
{
    return [self isLightTheme] ? [UIColor colorWithWhite:0.941176 alpha:1.0]  // #F0F0EB
                               : [UIColor colorWithWhite:0.0745098 alpha:1.0];
}
+ (UIColor *)strokeSubtle { return [self isLightTheme] ? [UIColor colorWithWhite:0.0 alpha:0.10] : [UIColor colorWithWhite:1.0 alpha:0.10]; }
+ (UIColor *)strokeMedium { return [self isLightTheme] ? [UIColor colorWithWhite:0.0 alpha:0.22] : [UIColor colorWithWhite:1.0 alpha:0.22]; }
+ (UIColor *)strokeStrong { return [self isLightTheme] ? [UIColor colorWithWhite:0.0 alpha:0.55] : [UIColor colorWithWhite:1.0 alpha:0.55]; }
+ (UIColor *)textPrimary
{
    return [self isLightTheme] ? [UIColor colorWithWhite:0.066667 alpha:1.0]  // #11110F
                               : [UIColor colorWithWhite:1.0 alpha:1.0];
}
+ (UIColor *)textSecondary { return [self isLightTheme] ? [UIColor colorWithWhite:0.0 alpha:0.72] : [UIColor colorWithWhite:1.0 alpha:0.68]; }
+ (UIColor *)textTertiary { return [self isLightTheme] ? [UIColor colorWithWhite:0.0 alpha:0.58] : [UIColor colorWithWhite:1.0 alpha:0.52]; }
+ (UIColor *)textDisabled { return [self isLightTheme] ? [UIColor colorWithWhite:0.0 alpha:0.36] : [UIColor colorWithWhite:1.0 alpha:0.30]; }
+ (UIColor *)inverseBackground
{
    return [self isLightTheme] ? [UIColor colorWithWhite:0.066667 alpha:1.0]  // #11110F
                               : [UIColor colorWithWhite:1.0 alpha:1.0];
}
+ (UIColor *)inverseText
{
    return [self isLightTheme] ? [UIColor colorWithWhite:0.968627 alpha:1.0]  // #F7F7F3
                               : [UIColor colorWithWhite:0.0196078 alpha:1.0];
}
+ (UIColor *)scrim { return [UIColor colorWithWhite:0.0 alpha:([self isLightTheme] ? 0.60 : 0.78)]; }
+ (UIColor *)hairline { return [self isLightTheme] ? [UIColor colorWithWhite:0.0 alpha:0.10] : [UIColor colorWithWhite:1.0 alpha:0.10]; }
+ (UIColor *)danger
{
    return [self isLightTheme] ? [UIColor colorWithRed:0.788235 green:0.145098 blue:0.109804 alpha:1.0]  // #C9251C
                               : [UIColor colorWithRed:1.0 green:0.270588 blue:0.227451 alpha:1.0];
}

+ (CGFloat)screenMarginForWidth:(CGFloat)width
{
    return width >= 700.0 ? EXScreenMarginPad : EXScreenMarginPhone;
}

+ (CGFloat)contentWidthForWidth:(CGFloat)width
{
    CGFloat margin = [self screenMarginForWidth:width];
    return MIN(EXContentMaxWidth, MAX(0.0, width - margin * 2.0));
}

+ (UIFont *)baseFontForStyle:(EXTextStyle)style
{
    switch (style) {
        case EXTextStyleWordmark:
            return [UIFont systemFontOfSize:24.0 weight:UIFontWeightBold];
        case EXTextStyleDisplay:
            return [UIFont systemFontOfSize:30.0 weight:UIFontWeightBold];
        case EXTextStyleTitle:
            return [UIFont systemFontOfSize:22.0 weight:UIFontWeightSemibold];
        case EXTextStyleCardTitle:
            return [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
        case EXTextStyleBody:
            return [UIFont systemFontOfSize:14.0 weight:UIFontWeightRegular];
        case EXTextStyleCallout:
            return [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
        case EXTextStyleCaption:
            return [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
        case EXTextStyleEyebrow:
            return [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
        case EXTextStyleBadge:
            return [UIFont systemFontOfSize:10.5 weight:UIFontWeightBold];
        case EXTextStyleButton:
            return [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
        case EXTextStyleMonoValue:
            return [UIFont monospacedSystemFontOfSize:17.0 weight:UIFontWeightSemibold];
        case EXTextStyleMonoSmall:
            return [UIFont monospacedSystemFontOfSize:11.5 weight:UIFontWeightMedium];
        case EXTextStyleMetric:
            return [UIFont monospacedDigitSystemFontOfSize:22.0 weight:UIFontWeightSemibold];
    }
    return [UIFont systemFontOfSize:15.0 weight:UIFontWeightRegular];
}

+ (UIFontTextStyle)textStyleForStyle:(EXTextStyle)style
{
    switch (style) {
        case EXTextStyleWordmark:
        case EXTextStyleDisplay:
        case EXTextStyleMetric:
            return UIFontTextStyleLargeTitle;
        case EXTextStyleTitle:
            return UIFontTextStyleTitle2;
        case EXTextStyleCardTitle:
        case EXTextStyleButton:
            return UIFontTextStyleHeadline;
        case EXTextStyleCallout:
            return UIFontTextStyleSubheadline;
        case EXTextStyleBody:
        case EXTextStyleMonoValue:
            return UIFontTextStyleBody;
        case EXTextStyleCaption:
            return UIFontTextStyleCaption1;
        case EXTextStyleEyebrow:
        case EXTextStyleBadge:
        case EXTextStyleMonoSmall:
            return UIFontTextStyleCaption2;
    }
    return UIFontTextStyleBody;
}

+ (CGFloat)defaultTrackingForStyle:(EXTextStyle)style
{
    switch (style) {
        case EXTextStyleWordmark: return EXWordmarkTracking;
        case EXTextStyleDisplay: return -0.3;
        case EXTextStyleCardTitle: return 0.2;
        case EXTextStyleEyebrow: return 1.6;
        case EXTextStyleBadge: return 1.2;
        case EXTextStyleButton: return 0.2;
        default: return 0.0;
    }
}

+ (BOOL)styleIsUppercase:(EXTextStyle)style
{
    switch (style) {
        case EXTextStyleWordmark:
        case EXTextStyleEyebrow:
        case EXTextStyleBadge:
            return YES;
        default:
            return NO;
    }
}

+ (CGFloat)defaultMaxScaleForStyle:(EXTextStyle)style
{
    switch (style) {
        case EXTextStyleWordmark: return 1.30;
        case EXTextStyleDisplay: return 1.34;   // 30 -> 40
        case EXTextStyleTitle: return 1.35;
        case EXTextStyleCardTitle: return 1.41; // 17 -> 24
        case EXTextStyleBody: return 1.57;      // 14 -> 22
        case EXTextStyleCallout: return 1.40;
        case EXTextStyleCaption: return 1.28;   // 12.5 -> 16
        case EXTextStyleEyebrow: return 1.30;
        case EXTextStyleBadge: return 1.25;
        case EXTextStyleButton: return 1.25;
        case EXTextStyleMonoValue: return 1.30;
        case EXTextStyleMonoSmall: return 1.30;
        case EXTextStyleMetric: return 1.30;
    }
    return 1.5;
}

/// Reserved for the post-hotfix re-enable of Dynamic Type: EXLabel currently
/// renders plain unscaled system fonts (the hotfix path), but this helper
/// applies UIFontMetrics with the design caps when the UI is validated again.
+ (UIFont *)scaledFontForStyle:(EXTextStyle)style maximumPointSize:(CGFloat)maximumPointSize
{
    UIFont *base = [self baseFontForStyle:style];
    CGFloat cap = maximumPointSize > 0.0 ? maximumPointSize : base.pointSize * [self defaultMaxScaleForStyle:style];
    UIFont *scaled = [[UIFontMetrics metricsForTextStyle:[self textStyleForStyle:style]]
                      scaledFontForFont:base
                      maximumPointSize:cap];
    return scaled ?: base;
}

// Design-agent vector fallbacks bundled under UIIcons/ (see
// Design/UIIcons/manifest.json). Used only when the device has no SF Symbol.
static NSString *EXUIIconFileForSymbol(NSString *symbol)
{
    static NSDictionary<NSString *, NSString *> *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{
            @"arrow.clockwise": @"refresh",
            @"arrow.counterclockwise": @"restore",
            @"arrow.uturn.backward": @"restore",
            @"arrow.right": @"arrow_right",
            @"checkmark": @"check",
            @"checkmark.shield": @"shield_check",
            @"checkmark.shield.fill": @"shield_check",
            @"chevron.right": @"chevron_right",
            @"circle.fill": @"dot",
            @"dot.fill": @"dot",
            @"doc.on.doc": @"copy",
            @"exclamationmark.triangle": @"alert",
            @"exclamationmark.triangle.fill": @"alert",
            @"house": @"home",
            @"house.fill": @"home",
            @"key": @"key",
            @"key.fill": @"key",
            @"lock": @"lock",
            @"lock.fill": @"lock",
            @"person": @"user",
            @"person.fill": @"user",
            @"power": @"power",
            @"xmark": @"xmark",
            @"sparkles": @"spark",
            @"iphone": @"iphone",
        };
    });
    return symbol.length > 0 ? map[symbol] : nil;
}

+ (UIImage *)symbolNamed:(NSString *)name
                fallback:(NSString *)fallbackName
               pointSize:(CGFloat)pointSize
                  weight:(UIFontWeight)weight
{
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:pointSize weight:weight];
    UIImage *image = nil;
    if (name.length > 0) image = [UIImage systemImageNamed:name withConfiguration:config];
    if (image == nil && fallbackName.length > 0) image = [UIImage systemImageNamed:fallbackName withConfiguration:config];
    // Design-agent vector fallback shipped in the bundle (UIIcons/<file>.png).
    if (image == nil) {
        NSString *file = EXUIIconFileForSymbol(name) ?: EXUIIconFileForSymbol(fallbackName);
        if (file != nil) {
            UIImage *bundled = [UIImage imageNamed:[@"UIIcons" stringByAppendingPathComponent:file]];
            if (bundled != nil) {
                CGFloat side = MAX(12.0, ceil(pointSize));
                UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
                format.scale = 1.0;
                format.opaque = NO;
                UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:format];
                image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *rendererContext) {
                    (void)rendererContext;
                    [bundled drawInRect:CGRectMake(0.0, 0.0, side, side)];
                }];
            }
        }
    }
    // HOTFIX: never hand a nil image back to a control. If the device's SF
    // Symbols catalog lacks both names, draw a simple reticle glyph instead.
    if (image == nil) image = [self ex_fallbackGlyphImageWithPointSize:pointSize];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

+ (UIImage *)ex_fallbackGlyphImageWithPointSize:(CGFloat)pointSize
{
    CGFloat side = MAX(12.0, ceil(pointSize * 1.5));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0;
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *rendererContext) {
        CGContextRef ctx = rendererContext.CGContext;
        if (ctx == NULL) return;
        CGContextSetStrokeColorWithColor(ctx, [EXTheme textPrimary].CGColor);
        CGContextSetFillColorWithColor(ctx, [EXTheme textPrimary].CGColor);
        CGContextSetLineWidth(ctx, MAX(1.2, side * 0.09));
        CGRect ring = CGRectInset(CGRectMake(0.0, 0.0, side, side), side * 0.22, side * 0.22);
        CGContextStrokeEllipseInRect(ctx, ring);
        CGFloat dot = MAX(1.6, side * 0.13);
        CGContextFillEllipseInRect(ctx, CGRectMake(side / 2.0 - dot / 2.0, side / 2.0 - dot / 2.0, dot, dot));
    }];
}

+ (void)hapticSuccess
{
    UINotificationFeedbackGenerator *generator = [[UINotificationFeedbackGenerator alloc] init];
    [generator prepare];
    [generator notificationOccurred:UINotificationFeedbackTypeSuccess];
}

+ (void)hapticError
{
    UINotificationFeedbackGenerator *generator = [[UINotificationFeedbackGenerator alloc] init];
    [generator prepare];
    [generator notificationOccurred:UINotificationFeedbackTypeError];
}

+ (void)hapticSelection
{
    UISelectionFeedbackGenerator *generator = [[UISelectionFeedbackGenerator alloc] init];
    [generator prepare];
    [generator selectionChanged];
}

+ (void)presentAlertFrom:(UIViewController *)viewController
                   title:(NSString *)title
                 message:(NSString *)message
{
    if (viewController == nil) return;
    UIViewController *host = viewController;
    while (host.presentedViewController != nil && !host.presentedViewController.isBeingDismissed) {
        host = host.presentedViewController;
    }
    if ([host isKindOfClass:[UIAlertController class]]) return;
    if (!host.view.window) return;

    NSString *heading = title.length > 0 ? title : @"Aviso";
    NSString *body = message.length > 0 ? message : nil;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:heading
                                                                   message:body
                                                            preferredStyle:UIAlertControllerStyleAlert];
    alert.view.tintColor = [EXTheme textPrimary];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [host presentViewController:alert animated:YES completion:nil];
}

+ (void)announce:(NSString *)message
{
    if (message.length == 0) return;
    void (^post)(void) = ^{
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, message);
    };
    if ([NSThread isMainThread]) post();
    else dispatch_async(dispatch_get_main_queue(), post);
}

+ (void)showToast:(NSString *)text inView:(UIView *)view
{
    if (text.length == 0 || view == nil) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (view.window == nil) return;

        CFTimeInterval now = CFAbsoluteTimeGetCurrent();
        NSUInteger generation = ++EXToastGeneration;   // token: older timers become no-ops
        BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
        UIView *existing = EXToastCurrentView;

        // ---- Idempotent reuse: same host + live capsule → update in place. ----
        // Never remove/recreate for a repeated message: the toast stays on screen
        // (no "some e reaparece"), the dismiss timer is renewed and, for a new
        // message, only the content crossfades with a tiny pulse.
        if (existing != nil && existing.superview == view && EXToastCurrentLabel != nil && EXToastCurrentIcon != nil) {
            BOOL sameText = [EXToastCurrentText isEqualToString:text];
            BOOL recent = (now - EXToastShownAt) < EXToastDedupeWindow;
            [existing.layer removeAllAnimations];
            existing.alpha = 1.0;
            existing.transform = CGAffineTransformIdentity;
            if (!sameText) {
                NSString *fallback = @"checkmark.circle";
                NSString *symbol = EXToastSymbolForText(text, &fallback);
                EXToastCurrentLabel.exPlainText = text;
                EXToastCurrentIcon.image = [EXTheme symbolNamed:symbol fallback:fallback pointSize:EXToastIconSize weight:UIFontWeightBold];
                existing.accessibilityLabel = text;
                EXToastCurrentText = [text copy];
            }
            EXToastShownAt = now;
            EXToastScheduleDismiss(existing, EXToastCurrentLabel, EXToastCurrentIcon, generation);
            if (!sameText || !recent) {
                if (!reduceMotion) {
                    existing.transform = CGAffineTransformMakeScale(1.035, 1.035);
                    [UIView animateWithDuration:0.20
                                          delay:0.0
                                        options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                                     animations:^{
                        existing.transform = CGAffineTransformIdentity;
                    } completion:nil];
                }
                UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
            }
            return;
        }

        // ---- New capsule: compact white 32 pt pill, above the tab bar. ----
        if (existing != nil) [existing removeFromSuperview];
        EXToastCurrentView = nil;
        EXToastCurrentLabel = nil;
        EXToastCurrentIcon = nil;
        EXToastCurrentText = nil;

        UIView *toast = [[UIView alloc] initWithFrame:CGRectZero];
        toast.translatesAutoresizingMaskIntoConstraints = NO;
        toast.tag = EXToastViewTag;
        toast.backgroundColor = [EXTheme inverseBackground];       // white capsule
        toast.layer.cornerRadius = EXToastCornerRadius;           // 16 → capsule (h 32)
        toast.layer.cornerCurve = kCACornerCurveContinuous;
        toast.layer.shadowColor = [UIColor blackColor].CGColor;
        toast.layer.shadowOpacity = 0.30f;
        toast.layer.shadowRadius = 10.0;
        toast.layer.shadowOffset = CGSizeMake(0.0, 4.0);
        toast.userInteractionEnabled = NO;                         // purely informative
        toast.isAccessibilityElement = YES;
        toast.accessibilityLabel = text;
        toast.accessibilityTraits = UIAccessibilityTraitStaticText;

        NSString *fallback = @"checkmark.circle";
        NSString *symbol = EXToastSymbolForText(text, &fallback);
        UIImageView *icon = [[UIImageView alloc] initWithFrame:CGRectZero];
        icon.image = [EXTheme symbolNamed:symbol fallback:fallback pointSize:EXToastIconSize weight:UIFontWeightBold];
        icon.tintColor = [EXTheme inverseText];
        icon.contentMode = UIViewContentModeCenter;
        icon.translatesAutoresizingMaskIntoConstraints = NO;
        icon.isAccessibilityElement = NO;
        [icon.widthAnchor constraintEqualToConstant:EXToastIconSize].active = YES;
        [icon.heightAnchor constraintEqualToConstant:EXToastIconSize].active = YES;

        EXLabel *label = [[EXLabel alloc] initWithStyle:EXTextStyleCallout text:text color:[EXTheme inverseText]];
        label.exBasePointSize = EXToastFontSize;                   // 12.5 pt semibold
        label.numberOfLines = 1;
        label.lineBreakMode = NSLineBreakByTruncatingTail;

        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[icon, label]];
        stack.axis = UILayoutConstraintAxisHorizontal;
        stack.alignment = UIStackViewAlignmentCenter;
        stack.spacing = 6.0;
        stack.userInteractionEnabled = NO;
        stack.accessibilityElementsHidden = YES;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [toast addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[
            [stack.leadingAnchor constraintEqualToAnchor:toast.leadingAnchor constant:13.0],
            [stack.trailingAnchor constraintEqualToAnchor:toast.trailingAnchor constant:-13.0],
            [stack.topAnchor constraintEqualToAnchor:toast.topAnchor],
            [stack.bottomAnchor constraintEqualToAnchor:toast.bottomAnchor],
            [toast.heightAnchor constraintEqualToConstant:EXToastHeight],
        ]];

        [view addSubview:toast];
        [NSLayoutConstraint activateConstraints:@[
            [toast.centerXAnchor constraintEqualToAnchor:view.centerXAnchor],
            // task-74: sit ABOVE the floating tab bar (safeArea −10 −58 −8 = −76),
            // never behind/over it.
            [toast.bottomAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.bottomAnchor constant:-EXToastBottomOffset],
            [toast.leadingAnchor constraintGreaterThanOrEqualToAnchor:view.leadingAnchor constant:16.0],
            [toast.trailingAnchor constraintLessThanOrEqualToAnchor:view.trailingAnchor constant:-16.0],
            [toast.leadingAnchor constraintLessThanOrEqualToAnchor:view.centerXAnchor],
        ]];

        EXToastCurrentView = toast;
        EXToastCurrentLabel = label;
        EXToastCurrentIcon = icon;
        EXToastCurrentText = [text copy];
        EXToastShownAt = now;

        toast.alpha = 0.0;
        if (!reduceMotion) toast.transform = CGAffineTransformMakeTranslation(0.0, 8.0);
        [view layoutIfNeeded];
        [UIView animateWithDuration:(reduceMotion ? 0.01 : EXToastFadeInDuration)
                              delay:0.0
                            options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                         animations:^{
            toast.alpha = 1.0;
            toast.transform = CGAffineTransformIdentity;
        } completion:^(BOOL __unused finished) {
            // Renewal-safe: a newer show increments the generation, so this old
            // completion cannot schedule a dismissal for the newer toast.
            if (generation == EXToastGeneration && EXToastCurrentView == toast) {
                EXToastScheduleDismiss(toast, label, icon, generation);
            }
        }];

        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
    });
}

@end

#pragma mark - EXLabel

// HOTFIX (textos invisíveis): EXLabel used to render through -attributedText
// and override -setTextColor:/-setTextAlignment:/-setLineBreakMode:. On device
// that path left every label empty. It is now a thin, conventional UILabel:
// plain -text, -font (unscaled system font), -textColor and the standard
// layout properties. No attributed strings, no UIFontMetrics, no accessor
// overrides, so UIKit's own intrinsic-size / drawing code is used unchanged.
// ROOT CAUSE (hotfix task-25): a property called `lineSpacing` on a UILabel
// subclass overrides UILabel's PRIVATE `long long lineSpacing` accessor
// (`@property(nonatomic) long long lineSpacing;` in UIKitCore). UIKit reads it
// during text layout; the ABI mismatch (CGFloat/double vs long long) made the
// layout produce zero height, so every EXLabel drew nothing while plain
// UILabels were fine. Every custom EXLabel property is now prefixed `ex…`
// (exLineSpacing, exTracking, exTextStyle, exUppercaseText, exMaximumScale,
// exBasePointSize, exPlainText) so no selector can collide with UIKit.
@implementation EXLabel {
    NSString *_exPlainText;
}

- (instancetype)initWithStyle:(EXTextStyle)style
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        _exTextStyle = style;
        _exTracking = [EXTheme defaultTrackingForStyle:style];
        _exUppercaseText = [EXTheme styleIsUppercase:style];
        _exMaximumScale = 0.0;
        _exBasePointSize = 0.0;
        _exLineSpacing = 0.0;
        self.numberOfLines = 1;
        self.lineBreakMode = NSLineBreakByTruncatingTail;
        self.adjustsFontForContentSizeCategory = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;
        self.textColor = [EXTheme textPrimary];
        self.font = [self ex_scaledFont];
        // HOTFIX: no Dynamic Type scaling while we stabilise the UI. The font
        // is the plain base system font (or the requested point size).
    }
    return self;
}

- (instancetype)initWithStyle:(EXTextStyle)style text:(NSString *)text color:(UIColor *)color
{
    self = [self initWithStyle:style];
    if (self) {
        [self applyText:text color:color];
    }
    return self;
}

- (NSString *)exPlainText
{
    return _exPlainText;
}

- (void)setExPlainText:(NSString *)exPlainText
{
    _exPlainText = [exPlainText copy];
    [self ex_applyContent];
}

- (void)applyText:(NSString *)text color:(UIColor *)color
{
    _exPlainText = [text copy];
    if (color != nil) self.textColor = color;
    [self ex_applyContent];
}

- (void)setExTextStyle:(EXTextStyle)exTextStyle
{
    if (_exTextStyle == exTextStyle) return;
    _exTextStyle = exTextStyle;
    [self ex_applyFont];
}

// Kept for source compatibility with the design system API. Plain-text
// rendering wins in the hotfix; kerning is intentionally not applied.
- (void)setExTracking:(CGFloat)exTracking
{
    _exTracking = exTracking;
}

- (void)setExUppercaseText:(BOOL)exUppercaseText
{
    if (_exUppercaseText == exUppercaseText) return;
    _exUppercaseText = exUppercaseText;
    [self ex_applyContent];
}

- (void)setExMaximumScale:(CGFloat)exMaximumScale
{
    if (fabs(_exMaximumScale - exMaximumScale) < 0.0001) return;
    _exMaximumScale = exMaximumScale;
    [self ex_applyFont];
}

- (void)setExBasePointSize:(CGFloat)exBasePointSize
{
    if (fabs(_exBasePointSize - exBasePointSize) < 0.0001) return;
    _exBasePointSize = exBasePointSize;
    [self ex_applyFont];
}

- (void)setExLineSpacing:(CGFloat)exLineSpacing
{
    _exLineSpacing = exLineSpacing;
}

- (void)refreshEXLabel
{
    [self ex_applyContent];
    [self ex_applyFont];
}

// HOTFIX: plain, unscaled system font — no UIFontMetrics on the hot path.
- (UIFont *)ex_scaledFont
{
    UIFont *base = [EXTheme baseFontForStyle:_exTextStyle];
    if (_exBasePointSize > 0.0 && fabs(_exBasePointSize - base.pointSize) > 0.01) {
        UIFontDescriptor *descriptor = [base.fontDescriptor fontDescriptorWithSize:_exBasePointSize];
        if (descriptor != nil) {
            UIFont *resized = [UIFont fontWithDescriptor:descriptor size:_exBasePointSize];
            if (resized != nil) base = resized;
        }
    }
    return base ?: [UIFont systemFontOfSize:15.0 weight:UIFontWeightRegular];
}

- (void)ex_applyContent
{
    if (_exPlainText.length == 0) {
        self.text = nil;
        return;
    }
    self.text = _exUppercaseText ? _exPlainText.uppercaseString : _exPlainText;
}

- (void)ex_applyFont
{
    UIFont *font = [self ex_scaledFont];
    if (font != nil) self.font = font;
    [self invalidateIntrinsicContentSize];
}

@end

#pragma mark - EXSurfaceView

@implementation EXSurfaceView {
    CAGradientLayer *_fillLayer;
    CAGradientLayer *_sheenLayer;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        _surfaceStyle = EXSurfaceStyleCard;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.masksToBounds = NO;
        _fillLayer = [CAGradientLayer layer];
        _fillLayer.cornerCurve = kCACornerCurveContinuous;
        _fillLayer.masksToBounds = YES;
        [self.layer insertSublayer:_fillLayer atIndex:0];
        _sheenLayer = [CAGradientLayer layer];
        _sheenLayer.type = kCAGradientLayerRadial;
        _sheenLayer.cornerCurve = kCACornerCurveContinuous;
        _sheenLayer.masksToBounds = YES;
        _sheenLayer.hidden = YES;
        [self.layer insertSublayer:_sheenLayer above:_fillLayer];
        [self applySurfaceStyle];
    }
    return self;
}

- (instancetype)initWithStyle:(EXSurfaceStyle)style
{
    self = [self initWithFrame:CGRectZero];
    if (self) {
        _surfaceStyle = style;
        [self applySurfaceStyle];
    }
    return self;
}

- (void)setSurfaceStyle:(EXSurfaceStyle)surfaceStyle
{
    if (_surfaceStyle == surfaceStyle) return;
    _surfaceStyle = surfaceStyle;
    [self applySurfaceStyle];
    [self setNeedsLayout];
}

- (void)applySurfaceStyle
{
    BOOL light = [EXTheme isLightTheme];
    CGFloat radius = EXCardCornerRadius;
    UIColor *topColor = [EXTheme surface];
    UIColor *bottomColor = [EXTheme background];
    UIColor *border = [EXTheme strokeSubtle];
    CGFloat borderWidth = 1.0;
    BOOL glow = NO;
    BOOL sheen = NO;
    BOOL blackShadow = NO;

    switch (_surfaceStyle) {
        case EXSurfaceStyleCard:
            topColor = light ? [EXTheme surface] : [UIColor colorWithWhite:0.078 alpha:0.94];
            bottomColor = light ? [UIColor colorWithWhite:0.985 alpha:1.0] : [UIColor colorWithWhite:0.039 alpha:0.96];
            border = [EXTheme strokeSubtle];
            break;
        case EXSurfaceStyleCardActive:
            topColor = light ? [EXTheme surface] : [UIColor colorWithWhite:0.110 alpha:0.98];
            bottomColor = light ? [EXTheme surfaceRaised] : [UIColor colorWithWhite:0.051 alpha:0.98];
            border = [EXTheme strokeStrong];
            glow = YES;
            sheen = YES;
            break;
        case EXSurfaceStyleInset:
            topColor = [EXTheme inkWithAlpha:0.05];
            bottomColor = [EXTheme inkWithAlpha:0.04];
            border = [EXTheme strokeSubtle];
            radius = EXInsetCornerRadius;
            borderWidth = 0.75;
            break;
        case EXSurfaceStyleBanner:
            topColor = [EXTheme inkWithAlpha:0.055];
            bottomColor = [EXTheme inkWithAlpha:0.025];
            border = [EXTheme strokeSubtle];
            radius = 18.0;
            break;
        case EXSurfaceStyleField:
            topColor = light ? [EXTheme surfaceRaised] : [UIColor colorWithWhite:0.060 alpha:0.95];
            bottomColor = light ? [EXTheme surface] : [UIColor colorWithWhite:0.020 alpha:0.95];
            border = [EXTheme strokeMedium];
            radius = EXInsetCornerRadius;
            break;
        case EXSurfaceStyleTabBar:
            topColor = light ? [UIColor colorWithWhite:1.0 alpha:0.94] : [UIColor colorWithWhite:0.075 alpha:0.94];
            bottomColor = light ? [UIColor colorWithWhite:1.0 alpha:0.90] : [UIColor colorWithWhite:0.035 alpha:0.96];
            border = [EXTheme strokeMedium];
            radius = 29.0;
            break;
        case EXSurfaceStyleLoginCard:
            topColor = light ? [EXTheme surface] : [UIColor colorWithWhite:0.085 alpha:0.90];
            bottomColor = light ? [UIColor colorWithWhite:0.985 alpha:1.0] : [UIColor colorWithWhite:0.030 alpha:0.94];
            border = [EXTheme strokeSubtle];
            radius = 28.0;
            blackShadow = YES;
            break;
        case EXSurfaceStyleHero:
            topColor = light ? [EXTheme surface] : [UIColor colorWithWhite:0.112 alpha:0.985];
            bottomColor = light ? [EXTheme surfaceRaised] : [UIColor colorWithWhite:0.040 alpha:0.985];
            border = light ? [EXTheme strokeMedium] : [UIColor colorWithWhite:1.0 alpha:0.20];
            radius = 26.0;
            glow = YES;
            sheen = YES;
            break;
    }

    _fillLayer.cornerRadius = radius;
    _fillLayer.colors = @[(__bridge id)topColor.CGColor, (__bridge id)bottomColor.CGColor];
    _fillLayer.startPoint = CGPointMake(0.5, 0.0);
    _fillLayer.endPoint = CGPointMake(0.5, 1.0);
    _fillLayer.frame = self.bounds;
    _sheenLayer.cornerRadius = radius;
    _sheenLayer.hidden = !sheen;
    _sheenLayer.frame = self.bounds;
    _sheenLayer.startPoint = CGPointMake(0.0, 0.0);
    _sheenLayer.endPoint = CGPointMake(1.0, 1.0);
    _sheenLayer.colors = @[
        (__bridge id)[EXTheme inkWithAlpha:0.10].CGColor,
        (__bridge id)[EXTheme inkWithAlpha:0.0].CGColor,
    ];
    _sheenLayer.locations = @[@0.0, @0.58];

    self.layer.cornerRadius = radius;
    self.layer.borderColor = border.CGColor;
    self.layer.borderWidth = borderWidth;
    if (light) {
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = blackShadow ? 0.14f : (glow ? 0.08f : 0.0f);
        self.layer.shadowRadius = blackShadow ? 22.0 : (glow ? 16.0 : 0.0);
        self.layer.shadowOffset = CGSizeMake(0.0, blackShadow ? 12.0 : (glow ? 8.0 : 0.0));
    } else {
        self.layer.shadowColor = blackShadow ? [UIColor blackColor].CGColor : [UIColor whiteColor].CGColor;
        self.layer.shadowOpacity = blackShadow ? 0.40f : (glow ? 0.16f : 0.0f);
        self.layer.shadowRadius = blackShadow ? 24.0 : (glow ? 14.0 : 0.0);
        self.layer.shadowOffset = CGSizeMake(0.0, blackShadow ? 20.0 : (glow ? 10.0 : 0.0));
    }
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:radius].CGPath;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fillLayer.frame = self.bounds;
    _sheenLayer.frame = self.bounds;
    [CATransaction commit];
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds
                                                       cornerRadius:self.layer.cornerRadius].CGPath;
}

@end

#pragma mark - EXRingSpinnerView

@implementation EXRingSpinnerView {
    CAShapeLayer *_trackLayer;
    CAShapeLayer *_arcLayer;
    CGFloat _diameter;
    CGFloat _lineWidth;
}

- (instancetype)initWithDiameter:(CGFloat)diameter lineWidth:(CGFloat)lineWidth
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _diameter = diameter > 0.0 ? diameter : 15.0;
        _lineWidth = lineWidth > 0.0 ? lineWidth : 1.6;
        _spinning = NO;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        self.tintColor = [EXTheme textPrimary];

        _trackLayer = [CAShapeLayer layer];
        _trackLayer.fillColor = [UIColor clearColor].CGColor;
        _trackLayer.strokeColor = [EXTheme strokeMedium].CGColor;
        _trackLayer.lineWidth = _lineWidth;
        [self.layer addSublayer:_trackLayer];

        _arcLayer = [CAShapeLayer layer];
        _arcLayer.fillColor = [UIColor clearColor].CGColor;
        _arcLayer.strokeColor = self.tintColor.CGColor;
        _arcLayer.lineWidth = _lineWidth;
        _arcLayer.lineCap = kCALineCapRound;
        _arcLayer.strokeStart = 0.0;
        _arcLayer.strokeEnd = 0.30;
        [self.layer addSublayer:_arcLayer];
    }
    return self;
}

- (CGSize)intrinsicContentSize
{
    return CGSizeMake(_diameter, _diameter);
}

- (void)tintColorDidChange
{
    [super tintColorDidChange];
    _arcLayer.strokeColor = (self.tintColor ?: [EXTheme textPrimary]).CGColor;
}

- (void)setSpinning:(BOOL)spinning
{
    if (_spinning == spinning) return;
    _spinning = spinning;
    [self ex_updateAnimation];
}

- (void)didMoveToWindow
{
    [super didMoveToWindow];
    [self ex_updateAnimation];
}

- (void)ex_updateAnimation
{
    [self.layer removeAnimationForKey:@"ex.spin"];
    if (!_spinning || self.window == nil) return;
    CABasicAnimation *rotation = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    rotation.fromValue = @0.0;
    rotation.toValue = @(2.0 * M_PI);
    rotation.duration = 0.85;
    rotation.repeatCount = HUGE_VALF;
    rotation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    [self.layer addAnimation:rotation forKey:@"ex.spin"];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGFloat side = MIN(CGRectGetWidth(self.bounds), CGRectGetHeight(self.bounds));
    if (side <= 0.0) return;
    CGFloat inset = (side - _diameter) / 2.0 + _lineWidth / 2.0;
    CGRect ringRect = CGRectInset(self.bounds, inset, inset);
    UIBezierPath *path = [UIBezierPath bezierPathWithOvalInRect:ringRect];
    _trackLayer.frame = self.bounds;
    _trackLayer.path = path.CGPath;
    _arcLayer.frame = self.bounds;
    _arcLayer.path = path.CGPath;
}

@end

#pragma mark - EXStatusPillView

@implementation EXStatusPillView {
    UIView *_dotView;
    EXLabel *_label;
}

- (instancetype)initWithText:(NSString *)text dotFilled:(BOOL)dotFilled
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        self.backgroundColor = [EXTheme inkWithAlpha:0.035];
        self.layer.cornerRadius = 15.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [EXTheme strokeMedium].CGColor;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitStaticText;

        _dotView = [[UIView alloc] initWithFrame:CGRectZero];
        _dotView.translatesAutoresizingMaskIntoConstraints = NO;
        _dotView.userInteractionEnabled = NO;
        _dotView.layer.cornerRadius = 3.0;
        [_dotView.widthAnchor constraintEqualToConstant:6.0].active = YES;
        [_dotView.heightAnchor constraintEqualToConstant:6.0].active = YES;

        _label = [[EXLabel alloc] initWithStyle:EXTextStyleEyebrow];
        _label.exBasePointSize = 10.5;
        _label.exTracking = 1.2;
        _label.textColor = [EXTheme textPrimary];
        _label.numberOfLines = 1;

        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_dotView, _label]];
        stack.axis = UILayoutConstraintAxisHorizontal;
        stack.alignment = UIStackViewAlignmentCenter;
        stack.spacing = 6.0;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[
            [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:11.0],
            [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-11.0],
            [stack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [self.heightAnchor constraintEqualToConstant:30.0],
        ]];
        [self setText:text dotFilled:dotFilled];
    }
    return self;
}

- (void)setText:(NSString *)text dotFilled:(BOOL)dotFilled
{
    _label.exPlainText = text ?: @"";
    self.accessibilityLabel = text ?: @"";
    _dotView.backgroundColor = dotFilled ? [EXTheme textPrimary] : [UIColor clearColor];
    _dotView.layer.borderWidth = dotFilled ? 0.0 : 1.0;
    _dotView.layer.borderColor = [EXTheme strokeStrong].CGColor;
    if (dotFilled) {
        _dotView.layer.shadowColor = ([EXTheme isLightTheme] ? [UIColor blackColor] : [UIColor whiteColor]).CGColor;
        _dotView.layer.shadowOpacity = 0.8f;
        _dotView.layer.shadowRadius = 4.0;
        _dotView.layer.shadowOffset = CGSizeZero;
    } else {
        _dotView.layer.shadowOpacity = 0.0f;
    }
}

@end

#pragma mark - EXBadgeView

@implementation EXBadgeView {
    EXLabel *_label;
    UIImageView *_iconView;
    EXRingSpinnerView *_spinner;
    UIStackView *_stack;
    BOOL _spinning;
}

- (instancetype)initWithText:(NSString *)text style:(EXBadgeStyle)style
{
    return [self initWithText:text symbolName:nil style:style spinning:NO];
}

- (instancetype)initWithText:(NSString *)text
                  symbolName:(NSString *)symbolName
                       style:(EXBadgeStyle)style
{
    return [self initWithText:text symbolName:symbolName style:style spinning:NO];
}

- (instancetype)initWithText:(NSString *)text
                  symbolName:(NSString *)symbolName
                       style:(EXBadgeStyle)style
                    spinning:(BOOL)spinning
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _badgeText = [text copy] ?: @"";
        _symbolName = [symbolName copy];
        _badgeStyle = style;
        _spinning = spinning;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.masksToBounds = YES;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitStaticText;

        _iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconView.contentMode = UIViewContentModeCenter;
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [_iconView.widthAnchor constraintEqualToConstant:11.0].active = YES;
        [_iconView.heightAnchor constraintEqualToConstant:11.0].active = YES;

        _spinner = [[EXRingSpinnerView alloc] initWithDiameter:11.0 lineWidth:1.4];
        [_spinner.widthAnchor constraintEqualToConstant:11.0].active = YES;
        [_spinner.heightAnchor constraintEqualToConstant:11.0].active = YES;
        _spinner.spinning = spinning;

        _label = [[EXLabel alloc] initWithStyle:EXTextStyleBadge];
        _label.textAlignment = NSTextAlignmentCenter;

        _stack = [[UIStackView alloc] initWithArrangedSubviews:@[_iconView, _spinner, _label]];
        _stack.axis = UILayoutConstraintAxisHorizontal;
        _stack.alignment = UIStackViewAlignmentCenter;
        _stack.spacing = 5.0;
        _stack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_stack];
        [NSLayoutConstraint activateConstraints:@[
            [_stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:8.0],
            [_stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-8.0],
            [_stack.topAnchor constraintEqualToAnchor:self.topAnchor constant:5.0],
            [_stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-5.0],
        ]];
        [self ex_applyBadge];
    }
    return self;
}

- (BOOL)isSpinning
{
    return _spinning;
}

- (void)setBadgeStyle:(EXBadgeStyle)badgeStyle
{
    if (_badgeStyle == badgeStyle) return;
    _badgeStyle = badgeStyle;
    [self ex_applyBadge];
}

- (void)setText:(NSString *)text symbolName:(NSString *)symbolName style:(EXBadgeStyle)style
{
    [self setText:text symbolName:symbolName style:style spinning:NO];
}

- (void)setText:(NSString *)text
     symbolName:(NSString *)symbolName
          style:(EXBadgeStyle)style
       spinning:(BOOL)spinning
{
    _badgeText = [text copy] ?: @"";
    _symbolName = [symbolName copy];
    _badgeStyle = style;
    _spinning = spinning;
    [self ex_applyBadge];
}

- (void)ex_applyBadge
{
    UIColor *foreground = [EXTheme textSecondary];
    UIColor *fill = [EXTheme inkWithAlpha:0.07];
    UIColor *border = [UIColor clearColor];
    BOOL hasBorder = NO;

    switch (_badgeStyle) {
        case EXBadgeStyleNeutral:
            foreground = [EXTheme textSecondary];
            fill = [EXTheme inkWithAlpha:0.07];
            border = [UIColor clearColor];
            break;
        case EXBadgeStyleOutline:
            foreground = [EXTheme inkWithAlpha:0.78];
            fill = [UIColor clearColor];
            border = [EXTheme strokeMedium];
            hasBorder = YES;
            break;
        case EXBadgeStyleSolid:
            foreground = [EXTheme inverseText];
            fill = [EXTheme inverseBackground];
            border = [UIColor clearColor];
            break;
        case EXBadgeStyleMuted:
        foreground = [EXTheme inkWithAlpha:0.52];
            fill = [UIColor clearColor];
            border = [EXTheme inkWithAlpha:0.10];
            hasBorder = YES;
            break;
        case EXBadgeStyleBusy:
            foreground = [EXTheme textPrimary];
            fill = [UIColor clearColor];
            border = [EXTheme inkWithAlpha:0.36];
            hasBorder = YES;
            break;
    }

    _label.exPlainText = _badgeText;
    _label.textColor = foreground;
    BOOL showSpinner = _spinning;
    _spinner.hidden = !showSpinner;
    _spinner.tintColor = foreground;
    if (showSpinner) _spinner.spinning = YES;
    else { _spinner.spinning = NO; }

    BOOL showIcon = !showSpinner && _symbolName.length > 0;
    _iconView.hidden = !showIcon;
    if (showIcon) {
        BOOL isDot = [_symbolName isEqualToString:@"circle.fill"] || [_symbolName isEqualToString:@"dot.fill"];
        CGFloat pointSize = isDot ? 5.0 : 9.5;
        NSString *fallback = isDot ? @"circle" : ([_symbolName isEqualToString:@"lock.fill"] ? @"lock" : @"circle");
        _iconView.image = [EXTheme symbolNamed:_symbolName fallback:fallback pointSize:pointSize weight:UIFontWeightBold];
        _iconView.tintColor = foreground;
    }
    self.backgroundColor = fill;
    self.layer.borderColor = border.CGColor;
    self.layer.borderWidth = hasBorder ? 1.0 : 0.0;
    self.accessibilityLabel = _badgeText;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    self.layer.cornerRadius = CGRectGetHeight(self.bounds) / 2.0;
}

@end

#pragma mark - EXActionButton

@implementation EXActionButton {
    EXLabel *_captionLabel;
    UIImageView *_iconView;
    UIImageView *_trailingIconView;
    UIActivityIndicatorView *_spinner;
    UIStackView *_contentStack;
}

- (instancetype)initWithTitle:(NSString *)title
                         icon:(UIImage *)icon
                        style:(EXActionButtonStyle)style
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _buttonStyle = style;
        _titleText = [title copy] ?: @"";
        _leadingIcon = [icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        _compact = NO;
        _loading = NO;
        _loadingTitle = nil;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.clipsToBounds = YES;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.accessibilityLabel = _titleText;

        _captionLabel = [[EXLabel alloc] initWithStyle:EXTextStyleButton];
        _captionLabel.textAlignment = NSTextAlignmentCenter;
        _captionLabel.exPlainText = _titleText;

        _iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;
        _iconView.userInteractionEnabled = NO;
        [_iconView.widthAnchor constraintEqualToConstant:18.0].active = YES;
        [_iconView.heightAnchor constraintEqualToConstant:18.0].active = YES;

        _trailingIconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _trailingIconView.contentMode = UIViewContentModeScaleAspectFit;
        _trailingIconView.translatesAutoresizingMaskIntoConstraints = NO;
        _trailingIconView.userInteractionEnabled = NO;
        [_trailingIconView.widthAnchor constraintEqualToConstant:18.0].active = YES;
        [_trailingIconView.heightAnchor constraintEqualToConstant:18.0].active = YES;

        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.hidesWhenStopped = YES;
        _spinner.translatesAutoresizingMaskIntoConstraints = NO;
        _spinner.userInteractionEnabled = NO;
        [_spinner.widthAnchor constraintEqualToConstant:18.0].active = YES;
        [_spinner.heightAnchor constraintEqualToConstant:18.0].active = YES;

        _contentStack = [[UIStackView alloc] initWithArrangedSubviews:@[_spinner, _iconView, _captionLabel, _trailingIconView]];
        _contentStack.axis = UILayoutConstraintAxisHorizontal;
        _contentStack.alignment = UIStackViewAlignmentCenter;
        _contentStack.spacing = 8.0;
        _contentStack.userInteractionEnabled = NO;
        _contentStack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_contentStack];
        [NSLayoutConstraint activateConstraints:@[
            [_contentStack.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [_contentStack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_contentStack.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor constant:16.0],
            [_contentStack.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-16.0],
        ]];
        [self ex_syncContent];
        [self ex_applyAppearance];
    }
    return self;
}

- (void)setTitleText:(NSString *)titleText
{
    _titleText = [titleText copy] ?: @"";
    [self ex_syncContent];
    [self invalidateIntrinsicContentSize];
}

- (void)setLeadingIcon:(UIImage *)leadingIcon
{
    _leadingIcon = [leadingIcon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [self ex_syncContent];
    [self ex_applyAppearance];
    [self invalidateIntrinsicContentSize];
}

- (void)setTrailingIcon:(UIImage *)trailingIcon
{
    _trailingIcon = [trailingIcon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [self ex_syncContent];
    [self ex_applyAppearance];
    [self invalidateIntrinsicContentSize];
}

- (void)setLoadingTitle:(NSString *)loadingTitle
{
    _loadingTitle = [loadingTitle copy];
    [self ex_syncContent];
    [self invalidateIntrinsicContentSize];
}

- (void)setLoading:(BOOL)loading
{
    if (_loading == loading) return;
    _loading = loading;
    [self ex_syncContent];
    [self ex_applyAppearance];
    [self invalidateIntrinsicContentSize];
}

- (void)setCompact:(BOOL)compact
{
    if (_compact == compact) return;
    _compact = compact;
    [self ex_applyTitleTypography];
    [self invalidateIntrinsicContentSize];
}

- (void)setTitlePointSize:(CGFloat)titlePointSize
{
    if (fabs(_titlePointSize - titlePointSize) < 0.0001) return;
    _titlePointSize = titlePointSize;
    [self ex_applyTitleTypography];
    [self invalidateIntrinsicContentSize];
}

- (void)setTitleTracking:(CGFloat)titleTracking
{
    if (fabs(_titleTracking - titleTracking) < 0.0001) return;
    _titleTracking = titleTracking;
    [self ex_applyTitleTypography];
    [self invalidateIntrinsicContentSize];
}

- (void)ex_applyTitleTypography
{
    if (_titlePointSize > 0.0) _captionLabel.exBasePointSize = _titlePointSize;
    else _captionLabel.exBasePointSize = _compact ? 14.0 : 0.0;
    if (_titleTracking > 0.0) _captionLabel.exTracking = _titleTracking;
    else _captionLabel.exTracking = _compact ? 0.3 : [EXTheme defaultTrackingForStyle:EXTextStyleButton];
}

- (void)setEnabled:(BOOL)enabled
{
    [super setEnabled:enabled];
    [self ex_applyAppearance];
}

- (void)setHighlighted:(BOOL)highlighted
{
    [super setHighlighted:highlighted];
    [self ex_applyAppearance];
}

- (void)applyButtonStyle:(EXActionButtonStyle)buttonStyle
{
    if (_buttonStyle == buttonStyle) return;
    _buttonStyle = buttonStyle;
    [self ex_applyAppearance];
    [self setNeedsLayout];
    [self invalidateIntrinsicContentSize];
}

- (void)ex_syncContent
{
    _spinner.hidden = !_loading;
    if (_loading) [_spinner startAnimating];
    else [_spinner stopAnimating];
    _iconView.hidden = _loading || (_leadingIcon == nil);
    _iconView.image = _leadingIcon;
    _trailingIconView.hidden = _loading || (_trailingIcon == nil);
    _trailingIconView.image = _trailingIcon;

    NSString *visibleTitle = _titleText;
    if (_loading && _loadingTitle.length > 0) visibleTitle = _loadingTitle;
    _captionLabel.exPlainText = visibleTitle;
    self.accessibilityLabel = visibleTitle;
    self.userInteractionEnabled = !_loading;

    UIAccessibilityTraits traits = UIAccessibilityTraitButton;
    if (_loading || !self.enabled) traits |= UIAccessibilityTraitNotEnabled;
    self.accessibilityTraits = traits;
}

- (void)ex_applyAppearance
{
    UIColor *foreground = [EXTheme textPrimary];
    UIColor *fill = [UIColor clearColor];
    UIColor *border = [UIColor clearColor];
    BOOL hasBorder = NO;

    switch (_buttonStyle) {
        case EXActionButtonStylePrimary:
            foreground = [EXTheme inverseText];
            fill = [EXTheme inverseBackground];
            border = [UIColor clearColor];
            break;
        case EXActionButtonStyleSecondary:
            foreground = [EXTheme textPrimary];
            fill = [EXTheme inkWithAlpha:0.10];
            border = [EXTheme strokeMedium];
            hasBorder = YES;
            break;
        case EXActionButtonStyleOutline:
            foreground = [EXTheme textPrimary];
            fill = [EXTheme inkWithAlpha:0.04];
            border = [EXTheme strokeStrong];
            hasBorder = YES;
            break;
        case EXActionButtonStyleQuiet:
            foreground = [EXTheme textSecondary];
            fill = [UIColor clearColor];
            border = [UIColor clearColor];
            break;
        case EXActionButtonStyleDestructive:
            // task-49: #FF453A pill with #050505 ink (design §15.19; contrast 6.2:1).
            foreground = [EXTheme inverseText];
            fill = [EXTheme danger];
            border = [UIColor clearColor];
            break;
    }

    if (self.highlighted) {
        if (_buttonStyle == EXActionButtonStylePrimary) {
            fill = [EXTheme isLightTheme] ? [UIColor colorWithWhite:0.24 alpha:1.0] : [UIColor colorWithWhite:0.82 alpha:1.0];
        } else if (_buttonStyle == EXActionButtonStyleDestructive) {
            // pressed = 0.82 opacity (applied below); keep the red fill
        } else if (_buttonStyle == EXActionButtonStyleQuiet) {
            foreground = [EXTheme textPrimary];
        } else {
            fill = [EXTheme inkWithAlpha:0.18];
        }
    }

    self.backgroundColor = fill;
    self.layer.borderColor = border.CGColor;
    self.layer.borderWidth = hasBorder ? 1.0 : 0.0;
    _captionLabel.textColor = foreground;
    _iconView.tintColor = foreground;
    _trailingIconView.tintColor = foreground;
    _spinner.color = foreground;
    if (_buttonStyle == EXActionButtonStyleDestructive) {
        // design §15.19: pressed .82, disabled .45 (instead of the default .42).
        self.alpha = (!self.enabled && !_loading) ? 0.45 : (self.highlighted ? 0.82 : 1.0);
    } else {
        self.alpha = (!self.enabled && !_loading) ? 0.42 : 1.0;
    }

    UIAccessibilityTraits traits = UIAccessibilityTraitButton;
    if (_loading || !self.enabled) traits |= UIAccessibilityTraitNotEnabled;
    self.accessibilityTraits = traits;
}

- (CGSize)intrinsicContentSize
{
    CGSize labelSize = [_captionLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    CGFloat height = _compact ? 44.0 : 54.0;
    CGFloat horizontalPadding = _compact ? 32.0 : 44.0;
    CGFloat extra = 0.0;
    if (_loading || _leadingIcon != nil) extra = 26.0; // 18 pt glyph + 8 pt spacing
    if (!_loading && _trailingIcon != nil) extra += 26.0;
    CGFloat width = ceil(labelSize.width) + extra + horizontalPadding;
    return CGSizeMake(MAX(width, _compact ? 88.0 : 120.0), height);
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    self.layer.cornerRadius = floor(CGRectGetHeight(self.bounds) / 2.0);
}

@end

#pragma mark - EXIconButton

@implementation EXIconButton {
    UIImageView *_glyphView;
    UIActivityIndicatorView *_spinner;
    NSString *_symbolName;
}

- (instancetype)initWithSymbol:(NSString *)symbolName
            accessibilityLabel:(NSString *)accessibilityLabel
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _symbolName = [symbolName copy] ?: @"";
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [EXTheme inkWithAlpha:0.07];
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [EXTheme strokeMedium].CGColor;
        self.clipsToBounds = YES;
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = accessibilityLabel;
        self.accessibilityTraits = UIAccessibilityTraitButton;

        _glyphView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _glyphView.contentMode = UIViewContentModeCenter;
        _glyphView.tintColor = [EXTheme textPrimary];
        _glyphView.userInteractionEnabled = NO;
        _glyphView.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_glyphView];

        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.color = [EXTheme textPrimary];
        _spinner.hidesWhenStopped = YES;
        _spinner.userInteractionEnabled = NO;
        _spinner.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_spinner];

        [NSLayoutConstraint activateConstraints:@[
            [_glyphView.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [_glyphView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_glyphView.widthAnchor constraintEqualToConstant:20.0],
            [_glyphView.heightAnchor constraintEqualToConstant:20.0],
            [_spinner.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [_spinner.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        ]];
        [self ex_applySymbol];
        [self ex_applyState];
    }
    return self;
}

- (CGSize)intrinsicContentSize
{
    return CGSizeMake(44.0, 44.0);
}

- (void)setSymbolName:(NSString *)symbolName
{
    _symbolName = [symbolName copy] ?: @"";
    [self ex_applySymbol];
}

- (void)setLoading:(BOOL)loading
{
    if (_loading == loading) return;
    _loading = loading;
    _glyphView.hidden = loading;
    _spinner.hidden = !loading;
    if (loading) [_spinner startAnimating];
    else [_spinner stopAnimating];
    [self ex_applyState];
}

- (void)setEnabled:(BOOL)enabled
{
    [super setEnabled:enabled];
    [self ex_applyState];
}

- (void)setHighlighted:(BOOL)highlighted
{
    [super setHighlighted:highlighted];
    [self ex_applyState];
}

- (void)setSelected:(BOOL)selected
{
    [super setSelected:selected];
    [self ex_applyState];
}

- (void)ex_applySymbol
{
    NSString *fallback = nil;
    if ([_symbolName isEqualToString:@"arrow.clockwise"]) fallback = @"arrow.triangle.2.circlepath";
    else if ([_symbolName isEqualToString:@"doc.on.doc"]) fallback = @"square.on.square";
    else if ([_symbolName isEqualToString:@"xmark"]) fallback = @"xmark.circle";
    _glyphView.image = [EXTheme symbolNamed:_symbolName fallback:fallback pointSize:16.0 weight:UIFontWeightSemibold];
    _glyphView.tintColor = [EXTheme textPrimary];
}

- (void)ex_applyState
{
    if (self.highlighted) {
        self.backgroundColor = [EXTheme inkWithAlpha:0.16];
    } else if (self.selected) {
        self.backgroundColor = [EXTheme inkWithAlpha:0.16];
        self.layer.borderColor = [EXTheme strokeStrong].CGColor;
    } else {
        self.backgroundColor = [EXTheme inkWithAlpha:0.07];
        self.layer.borderColor = [EXTheme strokeMedium].CGColor;
    }
    self.alpha = self.enabled ? 1.0 : 0.45;
    UIAccessibilityTraits traits = UIAccessibilityTraitButton;
    if (_loading || !self.enabled) traits |= UIAccessibilityTraitNotEnabled;
    self.accessibilityTraits = traits;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    self.layer.cornerRadius = floor(CGRectGetHeight(self.bounds) / 2.0);
}

@end

#pragma mark - EXBrandMarkView

static UIBezierPath *EXSparklePath(CGPoint center, CGFloat radius)
{
    UIBezierPath *path = [UIBezierPath bezierPath];
    CGFloat waist = radius * 0.22;
    [path moveToPoint:CGPointMake(center.x, center.y - radius)];
    [path addLineToPoint:CGPointMake(center.x + waist, center.y - waist)];
    [path addLineToPoint:CGPointMake(center.x + radius, center.y)];
    [path addLineToPoint:CGPointMake(center.x + waist, center.y + waist)];
    [path addLineToPoint:CGPointMake(center.x, center.y + radius)];
    [path addLineToPoint:CGPointMake(center.x - waist, center.y + waist)];
    [path addLineToPoint:CGPointMake(center.x - radius, center.y)];
    [path addLineToPoint:CGPointMake(center.x - waist, center.y - waist)];
    [path closePath];
    return path;
}

@implementation EXBrandMarkView {
    CGFloat _pointSize;
}

- (instancetype)initWithPointSize:(CGFloat)pointSize
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _pointSize = pointSize > 0.0 ? pointSize : 76.0;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.contentMode = UIViewContentModeRedraw;
        self.userInteractionEnabled = NO;
        self.tintColor = [EXTheme textPrimary];
        self.isAccessibilityElement = NO;
        self.accessibilityElementsHidden = YES;
    }
    return self;
}

- (CGSize)intrinsicContentSize
{
    return CGSizeMake(_pointSize, _pointSize);
}

- (void)tintColorDidChange
{
    [super tintColorDidChange];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect
{
    (void)rect;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx == NULL) return;
    CGFloat side = MIN(CGRectGetWidth(self.bounds), CGRectGetHeight(self.bounds));
    if (side <= 0.0) return;
    CGPoint center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    UIColor *tint = self.tintColor ?: [EXTheme textPrimary];
    CGFloat unit = side / 100.0;

    CGContextSaveGState(ctx);
    CGContextSetLineCap(ctx, kCGLineCapRound);

    // Orbit ring.
    CGFloat orbitRadius = 36.0 * unit;
    CGContextSetStrokeColorWithColor(ctx, [tint colorWithAlphaComponent:0.95].CGColor);
    CGContextSetLineWidth(ctx, MAX(1.3, 2.1 * unit));
    CGContextStrokeEllipseInRect(ctx, CGRectMake(center.x - orbitRadius, center.y - orbitRadius, orbitRadius * 2.0, orbitRadius * 2.0));

    // Soft inner ring.
    CGFloat innerRadius = 29.0 * unit;
    CGContextSetStrokeColorWithColor(ctx, [tint colorWithAlphaComponent:0.20].CGColor);
    CGContextSetLineWidth(ctx, MAX(0.8, 1.0 * unit));
    CGContextStrokeEllipseInRect(ctx, CGRectMake(center.x - innerRadius, center.y - innerRadius, innerRadius * 2.0, innerRadius * 2.0));

    // Cardinal tick marks just outside the orbit.
    CGContextSetStrokeColorWithColor(ctx, tint.CGColor);
    CGContextSetLineWidth(ctx, MAX(1.6, 2.4 * unit));
    for (NSInteger index = 0; index < 4; index++) {
        CGFloat angle = (CGFloat)index * (CGFloat)M_PI_2;
        CGFloat from = 40.5 * unit;
        CGFloat to = 45.8 * unit;
        CGContextMoveToPoint(ctx, center.x + cos(angle) * from, center.y + sin(angle) * from);
        CGContextAddLineToPoint(ctx, center.x + cos(angle) * to, center.y + sin(angle) * to);
        CGContextStrokePath(ctx);
    }

    // "EX" monogram.
    NSString *monogram = @"EX";
    UIFont *font = [UIFont systemFontOfSize:30.0 * unit weight:UIFontWeightHeavy];
    NSDictionary<NSAttributedStringKey, id> *attributes = @{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: tint,
        NSKernAttributeName: @(-0.6 * unit),
    };
    CGSize textSize = [monogram sizeWithAttributes:attributes];
    CGPoint textOrigin = CGPointMake(center.x - textSize.width / 2.0,
                                     center.y - textSize.height / 2.0 - 0.6 * unit);
    [monogram drawAtPoint:textOrigin withAttributes:attributes];

    // Sparkle at the upper right and a tiny one at the lower left.
    CGFloat sparkleAngle = -M_PI_4;
    CGPoint sparkleCenter = CGPointMake(center.x + cos(sparkleAngle) * 37.0 * unit,
                                        center.y + sin(sparkleAngle) * 37.0 * unit);
    CGContextSetFillColorWithColor(ctx, [tint colorWithAlphaComponent:0.95].CGColor);
    [EXSparklePath(sparkleCenter, 5.2 * unit) fill];

    CGFloat smallAngle = M_PI * 0.78;
    CGPoint smallCenter = CGPointMake(center.x + cos(smallAngle) * 37.5 * unit,
                                      center.y + sin(smallAngle) * 37.5 * unit);
    CGContextSetFillColorWithColor(ctx, [tint colorWithAlphaComponent:0.72].CGColor);
    [EXSparklePath(smallCenter, 2.5 * unit) fill];

    CGContextRestoreGState(ctx);
}

@end

#pragma mark - EXNoticeView

@implementation EXNoticeView {
    UIView *_iconContainer;
    UIImageView *_iconView;
    UIActivityIndicatorView *_spinner;
    UIStackView *_textStack;
    EXLabel *_titleLabel;
    EXLabel *_messageLabel;
    EXActionButton *_actionButton;
    BOOL _spinning;
}

- (instancetype)initWithTone:(EXNoticeTone)tone
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _tone = tone;
        _spinning = NO;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.layer.cornerRadius = 18.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 1.0;
        [self ex_applyTone];

        _iconContainer = [[UIView alloc] initWithFrame:CGRectZero];
        _iconContainer.translatesAutoresizingMaskIntoConstraints = NO;
        _iconContainer.userInteractionEnabled = NO;

        _iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconView.contentMode = UIViewContentModeCenter;
        _iconView.tintColor = [self ex_iconColor];
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [_iconContainer addSubview:_iconView];

        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.color = [self ex_iconColor];
        _spinner.hidesWhenStopped = YES;
        _spinner.translatesAutoresizingMaskIntoConstraints = NO;
        _spinner.hidden = YES;
        [_iconContainer addSubview:_spinner];

        _titleLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCallout];
        _titleLabel.numberOfLines = 0;
        _titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _titleLabel.hidden = YES;

        _messageLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
        _messageLabel.numberOfLines = 0;
        _messageLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _messageLabel.exLineSpacing = 1.5;
        _messageLabel.textColor = [EXTheme textSecondary];
        _messageLabel.hidden = YES;

        EXActionButtonStyle actionStyle = (tone == EXNoticeToneAttention) ? EXActionButtonStylePrimary : EXActionButtonStyleSecondary;
        _actionButton = [[EXActionButton alloc] initWithTitle:@"" icon:nil style:actionStyle];
        _actionButton.compact = YES;
        _actionButton.hidden = YES;
        [_actionButton addTarget:self action:@selector(ex_actionTapped) forControlEvents:UIControlEventTouchUpInside];

        _textStack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _messageLabel, _actionButton]];
        _textStack.axis = UILayoutConstraintAxisVertical;
        _textStack.alignment = UIStackViewAlignmentLeading;
        _textStack.spacing = 4.0;
        _textStack.translatesAutoresizingMaskIntoConstraints = NO;
        [_textStack setCustomSpacing:10.0 afterView:_messageLabel];

        [self addSubview:_iconContainer];
        [self addSubview:_textStack];

        [NSLayoutConstraint activateConstraints:@[
            [_iconContainer.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14.0],
            [_iconContainer.topAnchor constraintEqualToAnchor:self.topAnchor constant:14.0],
            [_iconContainer.widthAnchor constraintEqualToConstant:22.0],
            [_iconContainer.heightAnchor constraintEqualToConstant:22.0],

            [_iconView.centerXAnchor constraintEqualToAnchor:_iconContainer.centerXAnchor],
            [_iconView.centerYAnchor constraintEqualToAnchor:_iconContainer.centerYAnchor],
            [_iconView.widthAnchor constraintEqualToConstant:20.0],
            [_iconView.heightAnchor constraintEqualToConstant:20.0],

            [_spinner.centerXAnchor constraintEqualToAnchor:_iconContainer.centerXAnchor],
            [_spinner.centerYAnchor constraintEqualToAnchor:_iconContainer.centerYAnchor],

            [_textStack.leadingAnchor constraintEqualToAnchor:_iconContainer.trailingAnchor constant:10.0],
            [_textStack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14.0],
            [_textStack.topAnchor constraintEqualToAnchor:self.topAnchor constant:12.0],
            [_textStack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-12.0],
        ]];
        // Let long titles/messages wrap inside the text column.
        [NSLayoutConstraint activateConstraints:@[
            [_titleLabel.widthAnchor constraintEqualToAnchor:_textStack.widthAnchor],
            [_messageLabel.widthAnchor constraintEqualToAnchor:_textStack.widthAnchor],
        ]];
    }
    return self;
}

- (void)ex_applyTone
{
    UIColor *fill = [EXTheme inkWithAlpha:0.05];
    UIColor *border = [EXTheme strokeSubtle];
    switch (_tone) {
        case EXNoticeToneError:
            fill = [EXTheme inkWithAlpha:0.09];
            border = [EXTheme strokeStrong];
            break;
        case EXNoticeToneAttention:
            fill = [EXTheme inkWithAlpha:0.065];
            border = [EXTheme strokeMedium];
            break;
        case EXNoticeToneSuccess:
            fill = [EXTheme inkWithAlpha:0.055];
            border = [EXTheme strokeMedium];
            break;
        case EXNoticeToneNeutral:
        default:
            fill = [EXTheme inkWithAlpha:0.05];
            border = [EXTheme strokeSubtle];
            break;
    }
    self.backgroundColor = fill;
    self.layer.borderColor = border.CGColor;
}

- (UIColor *)ex_iconColor
{
    return _tone == EXNoticeToneNeutral ? [EXTheme textSecondary] : [EXTheme textPrimary];
}

- (void)setOnAction:(void (^)(void))onAction
{
    _onAction = [onAction copy];
}

- (BOOL)isSpinning
{
    return _spinning;
}

- (void)configureWithSymbol:(NSString *)symbolName
                      title:(NSString *)title
                    message:(NSString *)message
                actionTitle:(NSString *)actionTitle
{
    _spinning = NO;
    [_spinner stopAnimating];
    _spinner.hidden = YES;
    _iconView.hidden = (symbolName.length == 0);
    _iconView.image = symbolName.length > 0
        ? [EXTheme symbolNamed:symbolName fallback:([symbolName isEqualToString:@"exclamationmark.triangle.fill"] ? @"exclamationmark.triangle" : @"circle") pointSize:15.0 weight:UIFontWeightSemibold]
        : nil;
    _iconView.tintColor = [self ex_iconColor];

    _titleLabel.textColor = [EXTheme textPrimary];
    _titleLabel.exPlainText = title;
    _titleLabel.hidden = (title.length == 0);

    _messageLabel.exPlainText = message;
    _messageLabel.hidden = (message.length == 0);

    _actionButton.hidden = (actionTitle.length == 0);
    if (actionTitle.length > 0) _actionButton.titleText = actionTitle;

    [self setNeedsLayout];
}

- (void)setSpinning:(BOOL)spinning
               title:(NSString *)title
             message:(NSString *)message
{
    _spinning = spinning;
    _iconView.hidden = YES;
    _spinner.hidden = !spinning;
    if (spinning) [_spinner startAnimating];
    else [_spinner stopAnimating];

    _titleLabel.textColor = [EXTheme textPrimary];
    _titleLabel.exPlainText = title;
    _titleLabel.hidden = (title.length == 0);

    _messageLabel.exPlainText = message;
    _messageLabel.hidden = (message.length == 0);

    if (spinning) _actionButton.hidden = YES;
    [self setNeedsLayout];
}

- (void)updateMessage:(NSString *)message
{
    _messageLabel.exPlainText = message;
    _messageLabel.hidden = (message.length == 0);
    [self setNeedsLayout];
}

- (void)ex_actionTapped
{
    if (_onAction != nil) _onAction();
}

@end

#pragma mark - EXEyebrowView

@implementation EXEyebrowView {
    UIView *_rule;
    EXLabel *_label;
}

- (instancetype)initWithText:(NSString *)text showsRule:(BOOL)showsRule
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitStaticText;

        _rule = [[UIView alloc] initWithFrame:CGRectZero];
        _rule.translatesAutoresizingMaskIntoConstraints = NO;
        _rule.backgroundColor = [EXTheme inkWithAlpha:0.38];
        _rule.hidden = !showsRule;
        [_rule.widthAnchor constraintEqualToConstant:16.0].active = YES;
        [_rule.heightAnchor constraintEqualToConstant:1.0].active = YES;

        _label = [[EXLabel alloc] initWithStyle:EXTextStyleEyebrow];
        _label.textColor = [EXTheme textTertiary];
        _label.numberOfLines = 1;
        _label.exPlainText = text;

        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_rule, _label]];
        stack.axis = UILayoutConstraintAxisHorizontal;
        stack.alignment = UIStackViewAlignmentCenter;
        stack.spacing = 8.0;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[
            [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [stack.topAnchor constraintEqualToAnchor:self.topAnchor],
            [stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        ]];
        self.accessibilityLabel = text;
    }
    return self;
}

- (NSString *)text
{
    return _label.exPlainText ?: @"";
}

- (void)setText:(NSString *)text
{
    _label.exPlainText = text;
    self.accessibilityLabel = text;
}

@end
