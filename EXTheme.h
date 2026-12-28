//
//  EXTheme.h
//  EXTERNAL IOS
//
//  Design system of EXTERNAL IOS: black, white light and translucent greys.
//  Every colour, font, control and surface the app draws comes from this file
//  so the whole interface stays monochrome and coherent.
//
//  GPL-3.0-or-later. Base: WQ Files 0.9.75 (kolbicz/WQFiles, GPL-3.0).
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

#pragma mark - Metrics

FOUNDATION_EXPORT CGFloat const EXScreenMarginPhone;   // 16
FOUNDATION_EXPORT CGFloat const EXScreenMarginPad;     // 24
FOUNDATION_EXPORT CGFloat const EXContentMaxWidth;     // 980
FOUNDATION_EXPORT CGFloat const EXCardGap;             // 12
FOUNDATION_EXPORT CGFloat const EXCardCornerRadius;    // 22
FOUNDATION_EXPORT CGFloat const EXCardPadding;         // 16
FOUNDATION_EXPORT CGFloat const EXInsetCornerRadius;   // 16
FOUNDATION_EXPORT CGFloat const EXModalCornerRadius;   // 28
FOUNDATION_EXPORT CGFloat const EXWordmarkTracking;    // 5.5 (24 pt wordmark)

// task-74 — compact toast (`+showToast:inView:`): 32 pt white capsule above the
// floating tab bar (10 + 58 + 8 = 76), 12.5 pt semibold text, 12.5 pt icon.
FOUNDATION_EXPORT CGFloat const EXToastHeight;              // 32
FOUNDATION_EXPORT CGFloat const EXToastCornerRadius;        // 16
FOUNDATION_EXPORT CGFloat const EXToastFontSize;            // 12.5
FOUNDATION_EXPORT CGFloat const EXToastIconSize;            // 12.5
FOUNDATION_EXPORT CGFloat const EXToastBottomOffset;        // 76
FOUNDATION_EXPORT NSTimeInterval const EXToastVisibleSeconds;  // 2.0
FOUNDATION_EXPORT NSTimeInterval const EXToastDedupeWindow;    // 1.2
FOUNDATION_EXPORT NSTimeInterval const EXToastFadeInDuration;  // 0.22
FOUNDATION_EXPORT NSTimeInterval const EXToastFadeOutDuration; // 0.18

#pragma mark - Typography

/// Semantic text styles. Each one maps to a base font + a UIFontTextStyle and
/// is scaled with UIFontMetrics (with a cap so layouts never explode).
typedef NS_ENUM(NSInteger, EXTextStyle) {
    EXTextStyleWordmark = 0,  // 24 pt heavy, tracked (login wordmark)
    EXTextStyleDisplay,       // 30 pt bold   (screen titles)
    EXTextStyleTitle,         // 22 pt semibold (modal / card section)
    EXTextStyleCardTitle,     // 17 pt semibold (function names)
    EXTextStyleBody,          // 15 pt regular
    EXTextStyleCallout,       // 14 pt semibold (notice titles)
    EXTextStyleCaption,       // 12.5 pt regular (secondary copy)
    EXTextStyleEyebrow,       // 10.5 pt mono semibold, uppercase, tracked
    EXTextStyleBadge,         // 10 pt mono semibold, uppercase, tracked
    EXTextStyleButton,        // 16 pt semibold
    EXTextStyleMonoValue,     // 17 pt mono semibold (key, values)
    EXTextStyleMonoSmall,     // 11.5 pt mono medium
    EXTextStyleMetric,        // 30 pt heavy (remaining days)
};

#pragma mark - EXLabel

/// UILabel that uppercases its text and uses the design's plain system font.
/// HOTFIX: it renders with plain `text` / `font` / `textColor` — no attributed
/// string, no UIFontMetrics and no accessor overrides — so UIKit's own label
/// layout and drawing are used unchanged. `exTracking` / `exLineSpacing` /
/// `exMaximumScale` remain in the API for source compatibility but are not
/// applied to the plain-text hotfix rendering.
@interface EXLabel : UILabel

@property (nonatomic) EXTextStyle exTextStyle;
/// Reserved (kept for API compatibility; plain-text hotfix ignores kerning).
@property (nonatomic) CGFloat exTracking;
/// Uppercases the text before drawing (VoiceOver reads the plain string).
@property (nonatomic) BOOL exUppercaseText;
/// Reserved (Dynamic Type scaling is disabled in the hotfix).
@property (nonatomic) CGFloat exMaximumScale;
/// Overrides the style's base point size (0 = style default).
@property (nonatomic) CGFloat exBasePointSize;
/// Reserved (kept for API compatibility; plain-text hotfix ignores it).
@property (nonatomic) CGFloat exLineSpacing;
/// The un-attributed text as passed by the caller.
@property (nonatomic, copy, nullable) NSString *exPlainText;

- (instancetype)initWithStyle:(EXTextStyle)style;
- (instancetype)initWithStyle:(EXTextStyle)style
                         text:(nullable NSString *)text
                        color:(nullable UIColor *)color;
- (void)applyText:(nullable NSString *)text color:(nullable UIColor *)color;
/// Re-applies the plain text and font (called automatically by every setter).
- (void)refreshEXLabel;

@end

#pragma mark - EXSurfaceView

typedef NS_ENUM(NSInteger, EXSurfaceStyle) {
    EXSurfaceStyleCard = 0,   // glass card on the particle field
    EXSurfaceStyleCardActive, // active function: brighter border + white glow
    EXSurfaceStyleInset,      // nested inset row
    EXSurfaceStyleBanner,     // notice strip
    EXSurfaceStyleField,      // text field / input container
    EXSurfaceStyleTabBar,     // floating chrome
    EXSurfaceStyleLoginCard,  // 28 pt glass card (login)
    EXSurfaceStyleHero,       // task-78: brighter hero card (26 pt, sheen + glow) for BYPASS/CONTA
};

/// Rounded, monochrome surface with a continuous corner curve and a subtle
/// hairline. The active card gets a soft white glow.
@interface EXSurfaceView : UIView
@property (nonatomic) EXSurfaceStyle surfaceStyle;
- (instancetype)initWithStyle:(EXSurfaceStyle)style;
/// Re-applies layer geometry (call after a bounds change if needed).
- (void)applySurfaceStyle;
@end

#pragma mark - EXBadgeView

typedef NS_ENUM(NSInteger, EXBadgeStyle) {
    EXBadgeStyleNeutral = 0, // translucent fill, secondary text
    EXBadgeStyleOutline,     // hairline border, white text
    EXBadgeStyleSolid,       // white fill, black text (ATIVA)
    EXBadgeStyleMuted,       // very quiet fill, tertiary text (blocked)
    EXBadgeStyleBusy,        // outline with a brighter stroke (ATIVANDO…)
};

/// Small uppercase pill with an optional leading SF Symbol.
@interface EXBadgeView : UIView

@property (nonatomic, copy, readonly) NSString *badgeText;
@property (nonatomic) EXBadgeStyle badgeStyle;
@property (nonatomic, copy, readonly, nullable) NSString *symbolName;
@property (nonatomic, readonly, getter=isSpinning) BOOL spinning;

- (instancetype)initWithText:(NSString *)text style:(EXBadgeStyle)style;
- (instancetype)initWithText:(NSString *)text
                   symbolName:(nullable NSString *)symbolName
                        style:(EXBadgeStyle)style;
- (instancetype)initWithText:(NSString *)text
                   symbolName:(nullable NSString *)symbolName
                        style:(EXBadgeStyle)style
                     spinning:(BOOL)spinning;
- (void)setText:(NSString *)text
     symbolName:(nullable NSString *)symbolName
          style:(EXBadgeStyle)style;
- (void)setText:(NSString *)text
     symbolName:(nullable NSString *)symbolName
          style:(EXBadgeStyle)style
       spinning:(BOOL)spinning;

@end

#pragma mark - EXRingSpinnerView

/// Small monochrome ring spinner (used inside toggles and badges). Draws an
/// arc rotating with a CABasicAnimation; does not depend on UIKit's fixed-size
/// activity indicator.
@interface EXRingSpinnerView : UIView
@property (nonatomic, getter=isSpinning) BOOL spinning;
- (instancetype)initWithDiameter:(CGFloat)diameter lineWidth:(CGFloat)lineWidth;
@end

#pragma mark - EXStatusPillView

/// Top-bar status pill: small dot + uppercase label ("ATIVA" / "INATIVA").
@interface EXStatusPillView : UIView
- (instancetype)initWithText:(NSString *)text dotFilled:(BOOL)dotFilled;
- (void)setText:(NSString *)text dotFilled:(BOOL)dotFilled;
@end

#pragma mark - EXActionButton

typedef NS_ENUM(NSInteger, EXActionButtonStyle) {
    EXActionButtonStylePrimary = 0, // white pill, black ink
    EXActionButtonStyleSecondary,   // glass pill, white ink
    EXActionButtonStyleOutline,     // hairline pill, white ink
    EXActionButtonStyleQuiet,       // bare text button
    EXActionButtonStyleDestructive, // red pill, dark ink #050505 (task-49: Desconectar VPN)
};

/// Capsule button with an optional leading icon and a built-in loading state
/// (spinner replaces the icon; the title can switch to a loading label).
@interface EXActionButton : UIButton

@property (nonatomic, readonly) EXActionButtonStyle buttonStyle;
@property (nonatomic, copy) NSString *titleText;
@property (nonatomic, strong, nullable) UIImage *leadingIcon;
/// Compact buttons are 44 pt tall (inline actions); regular ones are 54 pt.
@property (nonatomic) BOOL compact;
@property (nonatomic, getter=isLoading) BOOL loading;
/// Title shown while loading (defaults to the normal title).
@property (nonatomic, copy, nullable) NSString *loadingTitle;
/// Optional typography overrides (0 = style default). Used by the modal's
/// tracked "FECHAR" label.
@property (nonatomic) CGFloat titlePointSize;
@property (nonatomic) CGFloat titleTracking;
/// Optional icon shown after the title (e.g. "Entrar →", "Trocar ›").
@property (nonatomic, strong, nullable) UIImage *trailingIcon;

- (instancetype)initWithTitle:(NSString *)title
                         icon:(nullable UIImage *)icon
                        style:(EXActionButtonStyle)style;
/// Changes the visual style at runtime (e.g. primary CTA → outline secondary
/// once the required setup is already done).
- (void)applyButtonStyle:(EXActionButtonStyle)buttonStyle;

@end

#pragma mark - EXEyebrowView

/// Small tracked uppercase section label, optionally preceded by the short
/// 16 pt hairline used by the design ("— FUNÇÕES EXTERNAS").
@interface EXEyebrowView : UIView
@property (nonatomic, copy) NSString *text;
- (instancetype)initWithText:(NSString *)text showsRule:(BOOL)showsRule;
@end

#pragma mark - EXIconButton

/// 44×44 circular icon button (refresh, copy, close…). Shows a spinner while
/// `loading` is YES.
@interface EXIconButton : UIButton

@property (nonatomic, getter=isLoading) BOOL loading;

- (instancetype)initWithSymbol:(NSString *)symbolName
            accessibilityLabel:(NSString *)accessibilityLabel;
- (void)setSymbolName:(NSString *)symbolName;

@end

#pragma mark - EXBrandMarkView

/// The EXTERNAL IOS reticle monogram ("EX" inside an orbit ring with tick marks
/// and two sparkles), drawn with Core Graphics in the current tint colour.
@interface EXBrandMarkView : UIView
- (instancetype)initWithPointSize:(CGFloat)pointSize;
@end

#pragma mark - EXNoticeView

typedef NS_ENUM(NSInteger, EXNoticeTone) {
    EXNoticeToneNeutral = 0,
    EXNoticeToneAttention,
    EXNoticeToneError,
    EXNoticeToneSuccess,
};

/// Inline status / error / warning strip with an icon (or spinner), a title,
/// a message and an optional action button.
@interface EXNoticeView : UIView

@property (nonatomic, readonly) EXNoticeTone tone;
@property (nonatomic, copy, nullable) void (^onAction)(void);
@property (nonatomic, readonly) BOOL isSpinning;

- (instancetype)initWithTone:(EXNoticeTone)tone;

/// Shows an icon (SF Symbol), a title, a message and an optional action button.
/// Pass nil to hide a piece. The action button is hidden when actionTitle is nil.
- (void)configureWithSymbol:(nullable NSString *)symbolName
                      title:(nullable NSString *)title
                    message:(nullable NSString *)message
                actionTitle:(nullable NSString *)actionTitle;

/// Replaces the icon with a spinner (e.g. "Preparando acesso…").
- (void)setSpinning:(BOOL)spinning
               title:(nullable NSString *)title
             message:(nullable NSString *)message;

/// Updates only the message, keeping icon/title/action as they are.
- (void)updateMessage:(nullable NSString *)message;

@end

#pragma mark - EXTheme

/// task-86 — global theme: PRETO (default, visual atual) × BRANCO (papel/off-white).
typedef NS_ENUM(NSInteger, EXThemeMode) {
    EXThemeModeDark = 0,
    EXThemeModeLight = 1,
};

/// Posted on the main thread after +setThemeMode: actually changes the palette.
FOUNDATION_EXPORT NSNotificationName const EXThemeDidChangeNotification;

@interface EXTheme : NSObject

#pragma mark Theme (task-86)

+ (EXThemeMode)themeMode;
/// Persists the preference in NSUserDefaults (key EXThemeMode = "light"/"dark") and
/// posts EXThemeDidChangeNotification when the effective mode changes.
+ (void)setThemeMode:(EXThemeMode)mode;
+ (BOOL)isLightTheme;
+ (UIUserInterfaceStyle)userInterfaceStyle;
+ (UIStatusBarStyle)statusBarStyle;
/// Alpha overlay ink: white in the dark theme, black in the light theme.
+ (UIColor *)inkWithAlpha:(CGFloat)alpha;

#pragma mark Palette (black / white / translucent grey only)

@property (class, nonatomic, readonly) UIColor *background;        // #050505
@property (class, nonatomic, readonly) UIColor *deepBackground;    // #000000
@property (class, nonatomic, readonly) UIColor *surface;           // #0D0D0D
@property (class, nonatomic, readonly) UIColor *surfaceRaised;     // #131313
@property (class, nonatomic, readonly) UIColor *strokeSubtle;      // white .10
@property (class, nonatomic, readonly) UIColor *strokeMedium;      // white .22
@property (class, nonatomic, readonly) UIColor *strokeStrong;      // white .55
@property (class, nonatomic, readonly) UIColor *textPrimary;       // #FFFFFF
@property (class, nonatomic, readonly) UIColor *textSecondary;     // white .68
@property (class, nonatomic, readonly) UIColor *textTertiary;      // white .52
@property (class, nonatomic, readonly) UIColor *textDisabled;      // white .30
@property (class, nonatomic, readonly) UIColor *inverseBackground; // #FFFFFF
@property (class, nonatomic, readonly) UIColor *inverseText;       // #050505
@property (class, nonatomic, readonly) UIColor *scrim;             // black .78
@property (class, nonatomic, readonly) UIColor *hairline;          // white .10
@property (class, nonatomic, readonly) UIColor *danger;            // red (destructive VPN action)

#pragma mark Layout helpers

+ (CGFloat)screenMarginForWidth:(CGFloat)width;
+ (CGFloat)contentWidthForWidth:(CGFloat)width;

#pragma mark Typography helpers

+ (UIFont *)baseFontForStyle:(EXTextStyle)style;
+ (UIFontTextStyle)textStyleForStyle:(EXTextStyle)style;
+ (CGFloat)defaultTrackingForStyle:(EXTextStyle)style;
+ (BOOL)styleIsUppercase:(EXTextStyle)style;
+ (CGFloat)defaultMaxScaleForStyle:(EXTextStyle)style;

#pragma mark Symbols & feedback

/// Returns an SF Symbol image at the requested size, trying `name` and then
/// `fallbackName` (both optional). Template rendering is used.
+ (nullable UIImage *)symbolNamed:(nullable NSString *)name
                         fallback:(nullable NSString *)fallbackName
                        pointSize:(CGFloat)pointSize
                           weight:(UIFontWeight)weight;

+ (void)hapticSuccess;
+ (void)hapticError;
+ (void)hapticSelection;

/// Dark, monochrome alert presented from the top-most view controller.
+ (void)presentAlertFrom:(UIViewController *)viewController
                   title:(nullable NSString *)title
                 message:(nullable NSString *)message;

/// Small floating confirmation capsule (above the tab bar). task-74: compact
/// white 32 pt pill; single instance and idempotent — repeating the same message
/// inside EXToastDedupeWindow renews the visible toast in place (no flicker) and
/// a different message updates the same capsule instead of recreating it.
+ (void)showToast:(NSString *)text inView:(UIView *)view;

/// VoiceOver announcement (posted on the main thread).
+ (void)announce:(NSString *)message;

@end

NS_ASSUME_NONNULL_END
