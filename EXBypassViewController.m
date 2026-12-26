//
//  EXBypassViewController.m
//  EXTERNAL IOS
//
//  BYPASS tab (1.1.0 / task-47) — design §15.18.
//
//  A self-contained screen for the NEW, independent BYPASS service:
//    • "HORAS DE ATRASO": stepper 1..48 h (default 2), auto-save (450 ms
//      debounce) via POST {base}/bypass/hours; local fallback while the service
//      is not configured;
//    • "COMO ATIVAR" (2 passos): "Baixar certificado" -> Safari opens
//      {base}/bypass/roots (ONE .mobileconfig with the 2 root CAs: BYPASS MITM
//      CA + BYPASS VPN CA); "Conectar" -> EXBypassVPNManager (NEVPNManager/IKEv2)
//      downloads {base}/bypass/profile in memory and starts the tunnel itself
//      — no Safari, no VPN profile install, OnDemand off; connected -> red
//      "Desconectar" (EXActionButtonStyleDestructive);
//    • status strip (em preparação / verificando / ativo / indisponível),
//      instructions, help overlay and a trust note.
//
//  It NEVER touches the Proxy Remote API/domain and needs no login/key: the
//  single EXBypassServiceBaseURL constant (or Info.plist EX_BypassBaseURL /
//  env EX_BYPASS_BASE_URL) points to the new service. While it is empty the
//  screen shows "em preparação" and makes no network calls.
//
//  No UIAlertController: inline strips + toasts only. Short timeouts, HTTPS
//  only, no cookies, no sensitive data logged (token/query never logged).
//
//  GPL-3.0-or-later.
//

#import "EXBypassViewController.h"
#import "EXTheme.h"
#import "EXBypassVPNManager.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

#pragma mark - Bypass service configuration (single point to change)

/// ---- SET THE NEW BYPASS SERVICE ORIGIN HERE (e.g. @"https://host") ----
/// Empty on purpose until the lead/infra confirm the deploy: the screen then
/// shows "Serviço em preparação" and disables the Safari buttons.
/// Final base (confirmed with infra/ios-core; NOT active until the deploy):
///   https://proxyios.online   (origin only — the paths already are /bypass/*)
/// Final URLs: https://proxyios.online/bypass/ca, /bypass/profile, /bypass/hours,
/// /bypass/status. A base that also ends with "/bypass" is tolerated (the URL
/// joiner strips the duplicated prefix). Transport only: the BYPASS service is
/// NEW and isolated — never call /api/external, never use Proxy Remote
/// keys/licences.
NSString *const EXBypassServiceBaseURL = @"";
/// Optional bypass-only token (X-Bypass-Token on POST hours / protected
/// endpoints; ?token= on the Safari profile/CA URLs). Empty = no auth header.
/// Never commit a real secret here: use Info.plist EX_BypassToken or env
/// EX_BYPASS_TOKEN at runtime instead. Never logged.
NSString *const EXBypassServiceToken = @"";

NSString *const EXBypassRootsPath = @"/bypass/roots";
// Legacy MITM-only path (kept for compatibility/constants; the UI only uses /bypass/roots).
NSString *const EXBypassCAPath = @"/bypass/ca";
NSString *const EXBypassProfilePath = @"/bypass/profile";
NSString *const EXBypassHoursPath = @"/bypass/hours";
NSString *const EXBypassStatusPath = @"/bypass/status";

static NSString *const EXBypassLocalHoursKey = @"EXBypassHoursLocal";
static const NSInteger EXBypassHoursMinimum = 1;
static const NSInteger EXBypassHoursMaximum = 48;
static const NSInteger EXBypassHoursDefault = 2;
static const NSTimeInterval EXBypassRequestTimeout = 5.0;
static const NSTimeInterval EXBypassResourceTimeout = 8.0;
static const NSTimeInterval EXBypassHoursDebounce = 0.45;

#pragma mark - Small parsing / config helpers

static NSString *EXBypassTrimmed(NSString *value)
{
    if (![value isKindOfClass:[NSString class]]) return @"";
    return [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *EXBypassStringFromJSON(NSDictionary<NSString *, id> *json, NSArray<NSString *> *keys)
{
    if (![json isKindOfClass:[NSDictionary class]]) return @"";
    for (NSString *key in keys) {
        id value = json[key];
        if ([value isKindOfClass:[NSString class]]) return EXBypassTrimmed((NSString *)value);
    }
    return @"";
}

static NSInteger EXBypassIntegerFromJSON(NSDictionary<NSString *, id> *json, NSArray<NSString *> *keys, NSInteger fallback)
{
    if (![json isKindOfClass:[NSDictionary class]]) return fallback;
    for (NSString *key in keys) {
        id value = json[key];
        if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value integerValue];
        if ([value isKindOfClass:[NSString class]]) {
            NSString *trimmed = EXBypassTrimmed((NSString *)value);
            if (trimmed.length > 0) return [trimmed integerValue];
        }
    }
    return fallback;
}

static BOOL EXBypassBoolFromJSON(NSDictionary<NSString *, id> *json, NSArray<NSString *> *keys, BOOL fallback)
{
    if (![json isKindOfClass:[NSDictionary class]]) return fallback;
    for (NSString *key in keys) {
        id value = json[key];
        if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value boolValue];
        if ([value isKindOfClass:[NSString class]]) {
            NSString *s = [EXBypassTrimmed((NSString *)value) lowercaseString];
            if ([s isEqualToString:@"1"] || [s isEqualToString:@"true"] || [s isEqualToString:@"yes"] ||
                [s isEqualToString:@"on"] || [s isEqualToString:@"ready"] || [s isEqualToString:@"connected"] ||
                [s isEqualToString:@"conectada"] || [s isEqualToString:@"ativo"] || [s isEqualToString:@"ativa"]) return YES;
            if ([s isEqualToString:@"0"] || [s isEqualToString:@"false"] || [s isEqualToString:@"no"] ||
                [s isEqualToString:@"off"] || [s isEqualToString:@"disconnected"] || [s isEqualToString:@"desconectada"]) return NO;
        }
    }
    return fallback;
}

/// Resolves the base URL: env EX_BYPASS_BASE_URL > Info.plist EX_BypassBaseURL >
/// EXBypassServiceBaseURL constant. Empty = service not configured yet.
static NSString *EXBypassResolveBaseURL(void)
{
    NSDictionary<NSString *, NSString *> *environment = NSProcessInfo.processInfo.environment;
    NSString *value = EXBypassTrimmed(environment[@"EX_BYPASS_BASE_URL"]);
    if (value.length == 0) value = EXBypassTrimmed(environment[@"EXBypassBaseURL"]);
    if (value.length == 0) value = EXBypassTrimmed([[NSBundle mainBundle] infoDictionary][@"EX_BypassBaseURL"]);
    if (value.length == 0) value = EXBypassTrimmed([[NSBundle mainBundle] infoDictionary][@"EXBypassBaseURL"]);
    if (value.length == 0) value = EXBypassTrimmed(EXBypassServiceBaseURL);
    while ([value hasSuffix:@"/"]) value = [value substringToIndex:MAX(0, value.length - 1)];
    if (![[value lowercaseString] hasPrefix:@"https://"]) return @"";
    return value;
}

static NSString *EXBypassResolveToken(void)
{
    NSDictionary<NSString *, NSString *> *environment = NSProcessInfo.processInfo.environment;
    NSString *value = EXBypassTrimmed(environment[@"EX_BYPASS_TOKEN"]);
    if (value.length == 0) value = EXBypassTrimmed(environment[@"EXBypassToken"]);
    if (value.length == 0) value = EXBypassTrimmed([[NSBundle mainBundle] infoDictionary][@"EX_BypassToken"]);
    if (value.length == 0) value = EXBypassTrimmed([[NSBundle mainBundle] infoDictionary][@"EXBypassToken"]);
    if (value.length == 0) value = EXBypassTrimmed(EXBypassServiceToken);
    return value;
}

/// Joins the configured base URL with a /bypass/* path without duplicating the
/// "/bypass" segment when the base already ends with it (the final base is
/// https://proxyios.online/bypass, but https://proxyios.online also works).
static NSString *EXBypassJoinURL(NSString *base, NSString *path)
{
    NSString *b = EXBypassTrimmed(base);
    while ([b hasSuffix:@"/"]) b = [b substringToIndex:MAX(0, b.length - 1)];
    NSString *p = path.length > 0 ? path : @"";
    if (![p hasPrefix:@"/"]) p = [@"/" stringByAppendingString:p];
    if ([[b lowercaseString] hasSuffix:@"/bypass"] && [p hasPrefix:@"/bypass/"]) {
        b = [b substringToIndex:b.length - 7]; // drop the base's "/bypass"; keep the path's
    }
    if (b.length == 0) return p;
    return [b stringByAppendingString:p];
}

typedef NS_ENUM(NSInteger, EXBypassServiceState) {
    EXBypassServiceStatePreparation = 0, // base URL not configured yet
    EXBypassServiceStateLoading,
    EXBypassServiceStateReady,
    EXBypassServiceStateOffline,
};

typedef NS_ENUM(NSInteger, EXBypassHoursSaveState) {
    EXBypassHoursSaveStateSynced = 0,   // ✓ Salvo
    EXBypassHoursSaveStateSaving,       // Salvando…
    EXBypassHoursSaveStateLocal,        // Salvo neste aparelho
    EXBypassHoursSaveStateFailed,       // Não foi possível salvar
};

#pragma mark - Small shared views

/// A design "panel": EXSurfaceView card + a padded vertical stack.
@interface EXBypassPanelView : UIView
@property (nonatomic, readonly) UIStackView *stack;
- (instancetype)initWithStack:(UIStackView *)stack;
@end

@implementation EXBypassPanelView

- (instancetype)initWithStack:(UIStackView *)stack
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.backgroundColor = [UIColor clearColor];
        EXSurfaceView *surface = [[EXSurfaceView alloc] initWithStyle:EXSurfaceStyleCard];
        [self addSubview:surface];
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:stack];
        _stack = stack;
        [NSLayoutConstraint activateConstraints:@[
            [surface.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [surface.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [surface.topAnchor constraintEqualToAnchor:self.topAnchor],
            [surface.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
            [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:EXCardPadding],
            [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-EXCardPadding],
            [stack.topAnchor constraintEqualToAnchor:self.topAnchor constant:EXCardPadding],
            [stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-EXCardPadding],
        ]];
    }
    return self;
}

@end

/// Status strip (access-banner visual family): 34 pt glyph circle + title/detail
/// + right badge (EM PREPARAÇÃO / VERIFICANDO / ATIVO / INDISPONÍVEL).
@interface EXBypassStatusView : EXSurfaceView
- (instancetype)initWithFrame:(CGRect)frame;
- (void)applyTitle:(NSString *)title
             detail:(NSString *)detail
              badge:(NSString *)badge
             symbol:(NSString *)symbolName
        badgeStyle:(EXBadgeStyle)style
          spinning:(BOOL)spinning;
@end

@implementation EXBypassStatusView {
    UIView *_iconCircle;
    UIImageView *_iconView;
    EXRingSpinnerView *_spinner;
    EXLabel *_titleLabel;
    EXLabel *_detailLabel;
    EXBadgeView *_badge;
    NSString *_symbolName;
    BOOL _spinning;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    // Do NOT call [super initWithStyle:] here: EXSurfaceView's initWithStyle:
    // calls [self initWithFrame:CGRectZero] (dynamic dispatch), which would
    // re-enter this override forever (stack overflow when the BYPASS tab is
    // first loaded after login — 1.1.0 crash). Call the superclass's designated
    // initializer for this override and apply the style through the property.
    self = [super initWithFrame:frame];
    if (self) {
        self.surfaceStyle = EXSurfaceStyleCard;
        _symbolName = @"clock";
        self.translatesAutoresizingMaskIntoConstraints = NO;

        _iconCircle = [[UIView alloc] initWithFrame:CGRectZero];
        _iconCircle.translatesAutoresizingMaskIntoConstraints = NO;
        _iconCircle.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.055];
        _iconCircle.layer.cornerRadius = 17.0;
        _iconCircle.layer.cornerCurve = kCACornerCurveContinuous;
        _iconCircle.layer.borderWidth = 1.0;
        _iconCircle.layer.borderColor = [EXTheme strokeMedium].CGColor;
        [self addSubview:_iconCircle];

        _iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconView.contentMode = UIViewContentModeCenter;
        _iconView.tintColor = [EXTheme textPrimary];
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [_iconCircle addSubview:_iconView];

        _spinner = [[EXRingSpinnerView alloc] initWithDiameter:16.0 lineWidth:1.6];
        _spinner.hidden = YES;
        [_iconCircle addSubview:_spinner];

        _titleLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCallout];
        _titleLabel.exBasePointSize = 15.0;
        _titleLabel.exTracking = 0.1;
        _titleLabel.numberOfLines = 0;
        _titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
        [_titleLabel applyText:@"Bypass em preparação" color:[EXTheme textPrimary]];

        _detailLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
        _detailLabel.exBasePointSize = 12.5;
        _detailLabel.numberOfLines = 0;
        _detailLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _detailLabel.exLineSpacing = 2.0;
        [_detailLabel applyText:@"O serviço novo ainda não está disponível." color:[EXTheme textSecondary]];

        UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _detailLabel]];
        textStack.axis = UILayoutConstraintAxisVertical;
        textStack.alignment = UIStackViewAlignmentFill;
        textStack.spacing = 2.0;
        textStack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:textStack];

        _badge = [[EXBadgeView alloc] initWithText:@"EM PREPARAÇÃO" symbolName:nil style:EXBadgeStyleMuted];
        _badge.translatesAutoresizingMaskIntoConstraints = NO;
        [_badge setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_badge setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [self addSubview:_badge];

        [NSLayoutConstraint activateConstraints:@[
            [_iconCircle.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:EXCardPadding],
            [_iconCircle.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_iconCircle.widthAnchor constraintEqualToConstant:34.0],
            [_iconCircle.heightAnchor constraintEqualToConstant:34.0],
            [_iconView.centerXAnchor constraintEqualToAnchor:_iconCircle.centerXAnchor],
            [_iconView.centerYAnchor constraintEqualToAnchor:_iconCircle.centerYAnchor],
            [_iconView.widthAnchor constraintEqualToConstant:18.0],
            [_iconView.heightAnchor constraintEqualToConstant:18.0],
            [_spinner.centerXAnchor constraintEqualToAnchor:_iconCircle.centerXAnchor],
            [_spinner.centerYAnchor constraintEqualToAnchor:_iconCircle.centerYAnchor],

            [textStack.leadingAnchor constraintEqualToAnchor:_iconCircle.trailingAnchor constant:10.0],
            [textStack.topAnchor constraintEqualToAnchor:self.topAnchor constant:EXCardPadding],
            [textStack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-EXCardPadding],
            [textStack.trailingAnchor constraintLessThanOrEqualToAnchor:_badge.leadingAnchor constant:-8.0],

            [_badge.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-EXCardPadding],
            [_badge.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_badge.leadingAnchor constraintGreaterThanOrEqualToAnchor:textStack.trailingAnchor constant:8.0],
        ]];
        [self ex_applyIcon];
    }
    return self;
}

- (void)ex_applyIcon
{
    _iconView.hidden = _spinning;
    _spinner.hidden = !_spinning;
    _spinner.spinning = _spinning;
    if (!_spinning) {
        _iconView.image = [EXTheme symbolNamed:_symbolName fallback:@"clock" pointSize:17.0 weight:UIFontWeightMedium];
    }
}

- (void)applyTitle:(NSString *)title detail:(NSString *)detail badge:(NSString *)badge symbol:(NSString *)symbolName badgeStyle:(EXBadgeStyle)style spinning:(BOOL)spinning
{
    [_titleLabel applyText:title color:[EXTheme textPrimary]];
    [_detailLabel applyText:detail color:[EXTheme textSecondary]];
    _symbolName = symbolName.length > 0 ? symbolName : @"clock";
    _spinning = spinning;
    [self ex_applyIcon];
    [_badge setText:badge symbolName:nil style:style spinning:spinning];
}

@end

#pragma mark - EXBypassHelpViewController (custom "Ajuda" card)

@interface EXBypassHelpViewController : UIViewController
@property (nonatomic, copy, nullable) void (^onClose)(void);
- (void)presentFromViewController:(UIViewController *)viewController;
@end

@implementation EXBypassHelpViewController {
    UIView *_card;
    NSLayoutConstraint *_cardWidthConstraint;
    BOOL _didClose;
}

- (instancetype)init
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.view.accessibilityViewIsModal = YES;

    UIView *dim = [[UIView alloc] initWithFrame:CGRectZero];
    dim.translatesAutoresizingMaskIntoConstraints = NO;
    dim.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.82];
    dim.userInteractionEnabled = NO;
    [self.view addSubview:dim];

    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.backgroundColor = [UIColor clearColor];
    scroll.showsVerticalScrollIndicator = NO;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:scroll];

    UIView *content = [[UIView alloc] initWithFrame:CGRectZero];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:content];

    EXSurfaceView *card = [[EXSurfaceView alloc] initWithStyle:EXSurfaceStyleLoginCard];
    _card = card;
    [content addSubview:card];

    EXIconButton *xButton = [[EXIconButton alloc] initWithSymbol:@"xmark" accessibilityLabel:@"Fechar"];
    [xButton addTarget:self action:@selector(ex_closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:xButton];

    EXLabel *eyebrow = [[EXLabel alloc] initWithStyle:EXTextStyleEyebrow];
    eyebrow.exBasePointSize = 10.0;
    eyebrow.exTracking = 1.3;
    [eyebrow applyText:@"BYPASS" color:[EXTheme textTertiary]];
    eyebrow.textAlignment = NSTextAlignmentCenter;

    EXLabel *title = [[EXLabel alloc] initWithStyle:EXTextStyleDisplay];
    title.exBasePointSize = 25.0;
    title.numberOfLines = 0;
    title.lineBreakMode = NSLineBreakByWordWrapping;
    title.textAlignment = NSTextAlignmentCenter;
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    [title applyText:@"COMO ATIVAR O BYPASS" color:[EXTheme textPrimary]];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        eyebrow,
        title,
        [self ex_makeStepNumber:@"1" text:@"Baixe o certificado e instale o perfil com as duas CAs raiz do BYPASS."],
        [self ex_makeStepNumber:@"2" text:@"Ative a confiança total para as duas CAs em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados."],
        [self ex_makeStepNumber:@"3" text:@"Toque em Conectar. O app cria e liga a VPN IKEv2; quando quiser, toque em Desconectar."],
        [self ex_makeDivider],
        [self ex_makeFootnote],
    ]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 0.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [stack setCustomSpacing:6.0 afterView:eyebrow];
    [stack setCustomSpacing:12.0 afterView:title];
    [stack setCustomSpacing:12.0 afterView:stack.arrangedSubviews[2]];
    [stack setCustomSpacing:12.0 afterView:stack.arrangedSubviews[3]];
    [stack setCustomSpacing:12.0 afterView:stack.arrangedSubviews[4]];
    [stack setCustomSpacing:16.0 afterView:stack.arrangedSubviews[5]];
    [card addSubview:stack];

    EXActionButton *done = [[EXActionButton alloc] initWithTitle:@"Entendi" icon:nil style:EXActionButtonStylePrimary];
    done.titlePointSize = 16.0;
    done.titleTracking = 0.2;
    [done addTarget:self action:@selector(ex_closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [done.heightAnchor constraintEqualToConstant:52.0].active = YES;
    [stack addArrangedSubview:done];
    [stack setCustomSpacing:16.0 afterView:stack.arrangedSubviews[stack.arrangedSubviews.count - 2]];

    _cardWidthConstraint = [card.widthAnchor constraintEqualToConstant:326.0];
    _cardWidthConstraint.priority = 999.0;

    [NSLayoutConstraint activateConstraints:@[
        [dim.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [dim.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [dim.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [dim.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [scroll.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],

        [content.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [content.heightAnchor constraintGreaterThanOrEqualToAnchor:scroll.frameLayoutGuide.heightAnchor],

        [card.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        [card.topAnchor constraintGreaterThanOrEqualToAnchor:content.topAnchor constant:24.0],
        [card.bottomAnchor constraintLessThanOrEqualToAnchor:content.bottomAnchor constant:-24.0],
        _cardWidthConstraint,
        [card.widthAnchor constraintLessThanOrEqualToAnchor:content.widthAnchor constant:-64.0],

        [xButton.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10.0],
        [xButton.topAnchor constraintEqualToAnchor:card.topAnchor constant:10.0],

        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:24.0],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-24.0],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:26.0],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-24.0],

        [title.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [done.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
    ]];
    NSLayoutConstraint *centerY = [card.centerYAnchor constraintEqualToAnchor:content.centerYAnchor];
    centerY.priority = 750.0;
    centerY.active = YES;
}

- (void)viewWillLayoutSubviews
{
    [super viewWillLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.view.bounds);
    if (width <= 0.0) return;
    CGFloat cardWidth = width >= 600.0 ? 420.0 : 326.0;
    if (fabs(_cardWidthConstraint.constant - cardWidth) > 0.5) _cardWidthConstraint.constant = cardWidth;
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, self.view);
}

- (UIView *)ex_makeStepNumber:(NSString *)number text:(NSString *)text
{
    UIView *circle = [[UIView alloc] initWithFrame:CGRectZero];
    circle.translatesAutoresizingMaskIntoConstraints = NO;
    circle.layer.cornerRadius = 13.0;
    circle.layer.cornerCurve = kCACornerCurveContinuous;
    circle.layer.borderWidth = 1.0;
    circle.layer.borderColor = [EXTheme strokeMedium].CGColor;
    [circle.widthAnchor constraintEqualToConstant:26.0].active = YES;
    [circle.heightAnchor constraintEqualToConstant:26.0].active = YES;
    EXLabel *num = [[EXLabel alloc] initWithStyle:EXTextStyleCallout];
    num.exBasePointSize = 13.0;
    num.textAlignment = NSTextAlignmentCenter;
    [num applyText:number color:[EXTheme textPrimary]];
    num.translatesAutoresizingMaskIntoConstraints = NO;
    [circle addSubview:num];
    [NSLayoutConstraint activateConstraints:@[
        [num.centerXAnchor constraintEqualToAnchor:circle.centerXAnchor],
        [num.centerYAnchor constraintEqualToAnchor:circle.centerYAnchor],
    ]];

    EXLabel *label = [[EXLabel alloc] initWithStyle:EXTextStyleBody];
    label.exBasePointSize = 13.5;
    label.numberOfLines = 0;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    label.exLineSpacing = 2.0;
    [label applyText:text color:[EXTheme textSecondary]];
    [label setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[circle, label]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentTop;
    row.spacing = 10.0;
    [circle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return row;
}

- (UIView *)ex_makeDivider
{
    UIView *divider = [[UIView alloc] initWithFrame:CGRectZero];
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    divider.backgroundColor = [EXTheme strokeSubtle];
    [divider.heightAnchor constraintEqualToConstant:1.0].active = YES;
    return divider;
}

- (UIView *)ex_makeFootnote
{
    EXLabel *label = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    label.exBasePointSize = 12.0;
    label.numberOfLines = 0;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    label.exLineSpacing = 2.0;
    [label applyText:@"A VPN é ligada e desligada pelo app — não é preciso instalar perfil de VPN no Safari. Na primeira vez, o iPhone pode pedir permissão; toque em Permitir."
               color:[EXTheme textTertiary]];
    return label;
}

- (void)ex_closeTapped
{
    if (_didClose) return;
    _didClose = YES;
    void (^finish)(void) = ^{
        if (self.onClose != nil) self.onClose();
    };
    if (self.presentingViewController == nil) {
        finish();
        return;
    }
    [self dismissViewControllerAnimated:YES completion:finish];
}

- (void)presentFromViewController:(UIViewController *)viewController
{
    if (viewController == nil || self.presentingViewController != nil) return;
    [viewController presentViewController:self animated:YES completion:nil];
}

@end

#pragma mark - EXBypassViewController

@implementation EXBypassViewController {
    UIScrollView *_scrollView;
    UIView *_contentView;
    UIView *_column;
    UIStackView *_rootStack;
    NSLayoutConstraint *_columnWidthConstraint;
    UIRefreshControl *_refreshControl;

    EXStatusPillView *_statusPill;
    EXIconButton *_refreshButton;
    EXBypassStatusView *_vpnStatusView;
    EXNoticeView *_vpnErrorNotice;
    EXBadgeView *_serviceBadge;
    EXLabel *_serviceDescriptionLabel;

    EXLabel *_hoursValueLabel;
    EXLabel *_hoursUnitLabel;
    EXLabel *_hoursRangeLabel;
    EXLabel *_hoursStateLabel;
    EXIconButton *_minusButton;
    EXIconButton *_plusButton;
    EXNoticeView *_hoursErrorNotice;

    EXActionButton *_certificateButton;
    EXActionButton *_connectButton;
    EXNoticeView *_connectionInfoNotice;
    EXNoticeView *_connectionErrorNotice;
    EXActionButton *_helpButton;

    NSString *_baseURL;
    NSString *_token;
    NSURLSession *_session;

    EXBypassServiceState _serviceState;
    EXBypassHoursSaveState _hoursSaveState;
    NSInteger _minHours;
    NSInteger _maxHours;
    NSInteger _selectedHours;
    NSInteger _savedHours;
    BOOL _hoursFromService;
    BOOL _caReady;
    BOOL _profileReady;
    BOOL _vpnReady;
    BOOL _authRequired;
    BOOL _requestInFlight;
    BOOL _savingHours;
    BOOL _openingSafari;
    NSUInteger _saveGeneration;
    CFTimeInterval _lastRefreshAt;
    NSString *_vpnErrorMessage;
    NSString *_vpnErrorTitle;
    EXBypassVPNState _lastVPNState;
}

+ (NSString *)resolvedServiceBaseURL
{
    return EXBypassResolveBaseURL();
}

+ (NSString *)resolvedServiceToken
{
    return EXBypassResolveToken();
}

- (instancetype)initWithNibName:(NSString *)nibName bundle:(NSBundle *)bundle
{
    self = [super initWithNibName:nibName bundle:bundle];
    if (self) {
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        _minHours = EXBypassHoursMinimum;
        _maxHours = EXBypassHoursMaximum;
        _selectedHours = EXBypassHoursDefault;
        _savedHours = EXBypassHoursDefault;
        _serviceState = EXBypassServiceStatePreparation;
        _hoursSaveState = EXBypassHoursSaveStateLocal;
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_session invalidateAndCancel];
}

- (UIStatusBarStyle)preferredStatusBarStyle
{
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.view.opaque = NO;

    _baseURL = [[self class] resolvedServiceBaseURL];
    _token = [[self class] resolvedServiceToken];
    _caReady = YES;
    _profileReady = YES;
    _vpnReady = YES;

    [self ex_loadLocalHours];
    [self ex_buildInterface];
    [self ex_updateServiceUI];
    [self ex_updateHoursUI];
    [self ex_updateVPNUI];

    [[EXBypassVPNManager sharedManager] refreshState];
    _lastVPNState = [EXBypassVPNManager sharedManager].state;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(ex_appDidBecomeActive:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(ex_vpnStateDidChange:)
                                                 name:EXBypassVPNStateDidChangeNotification
                                               object:nil];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    [self handleBecameVisible];
}

- (void)viewWillLayoutSubviews
{
    [super viewWillLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.view.bounds);
    if (width <= 0.0) return;
    CGFloat margin = [EXTheme screenMarginForWidth:width];
    CGFloat constant = -2.0 * margin;
    if (fabs(_columnWidthConstraint.constant - constant) > 0.5) {
        _columnWidthConstraint.constant = constant;
    }
}

/// Called by EXMainTabController whenever the BYPASS tab becomes visible (and
/// from viewDidAppear on first display): refresh hours/status and repaint.
- (void)handleBecameVisible
{
    if (!self.isViewLoaded) return;
    [[EXBypassVPNManager sharedManager] refreshState];
    [self ex_updateVPNUI];
    [self ex_updateHoursUI];
    [self ex_refreshFromServiceIfConfigured];
}

#pragma mark - Local hours (fallback)

- (void)ex_loadLocalHours
{
    id storedObject = [[NSUserDefaults standardUserDefaults] objectForKey:EXBypassLocalHoursKey];
    NSInteger stored = [storedObject isKindOfClass:[NSNumber class]] ? [(NSNumber *)storedObject integerValue] : 0;
    if (stored < EXBypassHoursMinimum || stored > EXBypassHoursMaximum) stored = EXBypassHoursDefault;
    _savedHours = stored;
    _selectedHours = stored;
    _hoursFromService = NO;
    _hoursSaveState = EXBypassHoursSaveStateLocal;
}

- (void)ex_persistLocalHours:(NSInteger)hours
{
    [[NSUserDefaults standardUserDefaults] setInteger:hours forKey:EXBypassLocalHoursKey];
}

#pragma mark - Building the screen

- (void)ex_buildInterface
{
    _scrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    _scrollView.backgroundColor = [UIColor clearColor];
    _scrollView.opaque = NO;
    _scrollView.showsVerticalScrollIndicator = YES;
    _scrollView.showsHorizontalScrollIndicator = NO;
    _scrollView.alwaysBounceVertical = YES;
    _scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAlways;
    [self.view addSubview:_scrollView];

    _refreshControl = [[UIRefreshControl alloc] init];
    _refreshControl.tintColor = [EXTheme textPrimary];
    [_refreshControl addTarget:self action:@selector(ex_pullToRefresh) forControlEvents:UIControlEventValueChanged];
    _scrollView.refreshControl = _refreshControl;

    _contentView = [[UIView alloc] initWithFrame:CGRectZero];
    _contentView.translatesAutoresizingMaskIntoConstraints = NO;
    _contentView.backgroundColor = [UIColor clearColor];
    [_scrollView addSubview:_contentView];

    _column = [[UIView alloc] initWithFrame:CGRectZero];
    _column.translatesAutoresizingMaskIntoConstraints = NO;
    _column.backgroundColor = [UIColor clearColor];
    [_contentView addSubview:_column];

    _rootStack = [[UIStackView alloc] init];
    _rootStack.axis = UILayoutConstraintAxisVertical;
    _rootStack.alignment = UIStackViewAlignmentFill;
    _rootStack.spacing = 0.0;
    _rootStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_column addSubview:_rootStack];

    // ---- Top bar: wordmark · neutral BYPASS pill · refresh.
    EXLabel *brand = [[EXLabel alloc] initWithStyle:EXTextStyleWordmark];
    brand.exBasePointSize = 15.0;
    brand.exTracking = 3.2;
    brand.exMaximumScale = 1.25;
    [brand applyText:@"EXTERNAL IOS" color:[EXTheme textPrimary]];
    UIView *spacer = [[UIView alloc] initWithFrame:CGRectZero];
    spacer.translatesAutoresizingMaskIntoConstraints = NO;
    spacer.backgroundColor = [UIColor clearColor];
    [spacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [spacer setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    _statusPill = [[EXStatusPillView alloc] initWithText:@"BYPASS" dotFilled:YES];
    _refreshButton = [[EXIconButton alloc] initWithSymbol:@"arrow.clockwise" accessibilityLabel:@"Atualizar"];
    [_refreshButton addTarget:self action:@selector(ex_refreshTapped) forControlEvents:UIControlEventTouchUpInside];

    UIView *topbar = [[UIView alloc] initWithFrame:CGRectZero];
    topbar.translatesAutoresizingMaskIntoConstraints = NO;
    topbar.backgroundColor = [UIColor clearColor];
    UIStackView *topbarStack = [[UIStackView alloc] initWithArrangedSubviews:@[brand, spacer, _statusPill, _refreshButton]];
    topbarStack.axis = UILayoutConstraintAxisHorizontal;
    topbarStack.alignment = UIStackViewAlignmentCenter;
    topbarStack.spacing = 8.0;
    topbarStack.translatesAutoresizingMaskIntoConstraints = NO;
    [topbar addSubview:topbarStack];
    [NSLayoutConstraint activateConstraints:@[
        [topbar.heightAnchor constraintEqualToConstant:44.0],
        [topbarStack.leadingAnchor constraintEqualToAnchor:topbar.leadingAnchor],
        [topbarStack.trailingAnchor constraintEqualToAnchor:topbar.trailingAnchor],
        [topbarStack.topAnchor constraintEqualToAnchor:topbar.topAnchor],
        [topbarStack.bottomAnchor constraintEqualToAnchor:topbar.bottomAnchor],
    ]];

    // ---- Page head.
    EXEyebrowView *eyebrow = [[EXEyebrowView alloc] initWithText:@"HISTÓRICO DE LOGIN" showsRule:YES];
    EXLabel *title = [[EXLabel alloc] initWithStyle:EXTextStyleDisplay];
    title.numberOfLines = 0;
    title.lineBreakMode = NSLineBreakByWordWrapping;
    title.exLineSpacing = 1.0;
    [title applyText:@"BYPASS HISTÓRICO" color:[EXTheme textPrimary]];
    EXLabel *lead = [[EXLabel alloc] initWithStyle:EXTextStyleBody];
    lead.numberOfLines = 0;
    lead.lineBreakMode = NSLineBreakByWordWrapping;
    lead.exLineSpacing = 3.0;
    [lead applyText:@"Atrase a hora do histórico de login no Free Fire e escolha por quantas horas." color:[EXTheme textSecondary]];
    UIStackView *pagehead = [[UIStackView alloc] initWithArrangedSubviews:@[eyebrow, title, lead]];
    pagehead.axis = UILayoutConstraintAxisVertical;
    pagehead.alignment = UIStackViewAlignmentFill;
    pagehead.spacing = 0.0;
    [pagehead setCustomSpacing:8.0 afterView:eyebrow];
    [pagehead setCustomSpacing:8.0 afterView:title];

    // ---- VPN strip (main; real NEVPNManager state, independent from the service).
    _vpnStatusView = [[EXBypassStatusView alloc] initWithFrame:CGRectZero];
    _vpnErrorNotice = [[EXNoticeView alloc] initWithTone:EXNoticeToneError];
    _vpnErrorNotice.hidden = YES;
    [_vpnErrorNotice configureWithSymbol:@"exclamationmark.triangle.fill"
                                   title:@"Não foi possível conectar a VPN"
                                 message:@"Verifique a permissão de VPN do app e tente novamente."
                             actionTitle:nil];

    // ---- SERVIÇO panel (discrete; readiness only — never claims the VPN state).
    EXEyebrowView *serviceEyebrow = [[EXEyebrowView alloc] initWithText:@"SERVIÇO" showsRule:YES];
    UIView *serviceSpacer = [[UIView alloc] initWithFrame:CGRectZero];
    serviceSpacer.translatesAutoresizingMaskIntoConstraints = NO;
    [serviceSpacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    _serviceBadge = [[EXBadgeView alloc] initWithText:@"EM PREPARAÇÃO" symbolName:nil style:EXBadgeStyleMuted];
    [_serviceBadge setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_serviceBadge setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *serviceHeader = [[UIStackView alloc] initWithArrangedSubviews:@[serviceEyebrow, serviceSpacer, _serviceBadge]];
    serviceHeader.axis = UILayoutConstraintAxisHorizontal;
    serviceHeader.alignment = UIStackViewAlignmentCenter;
    serviceHeader.spacing = 8.0;
    _serviceDescriptionLabel = [[EXLabel alloc] initWithStyle:EXTextStyleBody];
    _serviceDescriptionLabel.exBasePointSize = 13.5;
    _serviceDescriptionLabel.numberOfLines = 0;
    _serviceDescriptionLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _serviceDescriptionLabel.exLineSpacing = 2.0;
    [_serviceDescriptionLabel applyText:@"O serviço novo ainda não está disponível." color:[EXTheme textSecondary]];
    UIStackView *serviceStack = [[UIStackView alloc] initWithArrangedSubviews:@[serviceHeader, _serviceDescriptionLabel]];
    serviceStack.axis = UILayoutConstraintAxisVertical;
    serviceStack.alignment = UIStackViewAlignmentFill;
    serviceStack.spacing = 0.0;
    [serviceStack setCustomSpacing:6.0 afterView:serviceHeader];
    EXBypassPanelView *servicePanel = [[EXBypassPanelView alloc] initWithStack:serviceStack];

    // ---- HORAS DE ATRASO panel (stepper + auto-save).
    EXEyebrowView *hoursEyebrow = [[EXEyebrowView alloc] initWithText:@"HORAS DE ATRASO" showsRule:YES];
    UIView *hoursSpacer = [[UIView alloc] initWithFrame:CGRectZero];
    hoursSpacer.translatesAutoresizingMaskIntoConstraints = NO;
    [hoursSpacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIImageView *hoursClock = [[UIImageView alloc] initWithFrame:CGRectZero];
    hoursClock.image = [EXTheme symbolNamed:@"clock" fallback:@"clock" pointSize:15.0 weight:UIFontWeightMedium];
    hoursClock.tintColor = [EXTheme textTertiary];
    hoursClock.contentMode = UIViewContentModeCenter;
    hoursClock.translatesAutoresizingMaskIntoConstraints = NO;
    hoursClock.accessibilityElementsHidden = YES;
    [hoursClock.widthAnchor constraintEqualToConstant:18.0].active = YES;
    [hoursClock.heightAnchor constraintEqualToConstant:18.0].active = YES;
    hoursClock.isAccessibilityElement = NO;
    UIStackView *hoursHeader = [[UIStackView alloc] initWithArrangedSubviews:@[hoursEyebrow, hoursSpacer, hoursClock]];
    hoursHeader.axis = UILayoutConstraintAxisHorizontal;
    hoursHeader.alignment = UIStackViewAlignmentCenter;
    hoursHeader.spacing = 8.0;

    _minusButton = [[EXIconButton alloc] initWithSymbol:@"minus" accessibilityLabel:@"Diminuir horas"];
    [_minusButton addTarget:self action:@selector(ex_minusTapped) forControlEvents:UIControlEventTouchUpInside];
    [_minusButton.widthAnchor constraintEqualToConstant:46.0].active = YES;
    [_minusButton.heightAnchor constraintEqualToConstant:46.0].active = YES;
    _plusButton = [[EXIconButton alloc] initWithSymbol:@"plus" accessibilityLabel:@"Aumentar horas"];
    [_plusButton addTarget:self action:@selector(ex_plusTapped) forControlEvents:UIControlEventTouchUpInside];
    [_plusButton.widthAnchor constraintEqualToConstant:46.0].active = YES;
    [_plusButton.heightAnchor constraintEqualToConstant:46.0].active = YES;

    _hoursValueLabel = [[EXLabel alloc] initWithStyle:EXTextStyleMonoValue];
    _hoursValueLabel.exBasePointSize = 30.0;
    _hoursValueLabel.exTracking = 0.0;
    _hoursValueLabel.exMaximumScale = 1.3;
    _hoursValueLabel.textAlignment = NSTextAlignmentCenter;
    _hoursValueLabel.numberOfLines = 1;
    [_hoursValueLabel applyText:@"2" color:[EXTheme textPrimary]];
    _hoursValueLabel.isAccessibilityElement = YES;
    _hoursValueLabel.accessibilityTraits = UIAccessibilityTraitStaticText;
    _hoursValueLabel.accessibilityLabel = @"Atraso de 2 horas";

    _hoursUnitLabel = [[EXLabel alloc] initWithStyle:EXTextStyleBody];
    _hoursUnitLabel.exBasePointSize = 16.0;
    _hoursUnitLabel.exMaximumScale = 1.2;
    [_hoursUnitLabel applyText:@"h" color:[EXTheme textSecondary]];
    _hoursUnitLabel.isAccessibilityElement = NO;

    UIStackView *valueStack = [[UIStackView alloc] initWithArrangedSubviews:@[_hoursValueLabel, _hoursUnitLabel]];
    valueStack.axis = UILayoutConstraintAxisHorizontal;
    valueStack.alignment = UIStackViewAlignmentLastBaseline;
    valueStack.spacing = 2.0;
    valueStack.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *valueWrap = [[UIView alloc] initWithFrame:CGRectZero];
    valueWrap.translatesAutoresizingMaskIntoConstraints = NO;
    valueWrap.backgroundColor = [UIColor clearColor];
    [valueWrap addSubview:valueStack];
    [NSLayoutConstraint activateConstraints:@[
        [valueStack.centerXAnchor constraintEqualToAnchor:valueWrap.centerXAnchor],
        [valueStack.centerYAnchor constraintEqualToAnchor:valueWrap.centerYAnchor],
        [valueStack.topAnchor constraintGreaterThanOrEqualToAnchor:valueWrap.topAnchor],
        [valueStack.bottomAnchor constraintLessThanOrEqualToAnchor:valueWrap.bottomAnchor],
        [valueWrap.widthAnchor constraintGreaterThanOrEqualToConstant:120.0],
        [valueWrap.heightAnchor constraintGreaterThanOrEqualToConstant:56.0],
    ]];

    UIView *stepperRow = [[UIView alloc] initWithFrame:CGRectZero];
    stepperRow.translatesAutoresizingMaskIntoConstraints = NO;
    stepperRow.backgroundColor = [UIColor clearColor];
    UIStackView *stepper = [[UIStackView alloc] initWithArrangedSubviews:@[_minusButton, valueWrap, _plusButton]];
    stepper.axis = UILayoutConstraintAxisHorizontal;
    stepper.alignment = UIStackViewAlignmentCenter;
    stepper.spacing = 8.0;
    stepper.translatesAutoresizingMaskIntoConstraints = NO;
    [stepperRow addSubview:stepper];
    [NSLayoutConstraint activateConstraints:@[
        [stepper.centerXAnchor constraintEqualToAnchor:stepperRow.centerXAnchor],
        [stepper.topAnchor constraintEqualToAnchor:stepperRow.topAnchor constant:2.0],
        [stepper.bottomAnchor constraintEqualToAnchor:stepperRow.bottomAnchor constant:-2.0],
    ]];

    _hoursRangeLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    _hoursRangeLabel.exBasePointSize = 12.0;
    _hoursRangeLabel.numberOfLines = 0;
    _hoursRangeLabel.lineBreakMode = NSLineBreakByWordWrapping;
    [_hoursRangeLabel applyText:@"Entre 1 e 48 horas · padrão 2 h" color:[EXTheme textTertiary]];
    [_hoursRangeLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    _hoursStateLabel = [[EXLabel alloc] initWithStyle:EXTextStyleMonoSmall];
    _hoursStateLabel.exBasePointSize = 10.5;
    _hoursStateLabel.exTracking = 0.2;
    _hoursStateLabel.numberOfLines = 1;
    _hoursStateLabel.textAlignment = NSTextAlignmentRight;
    [_hoursStateLabel applyText:@"Salvo neste aparelho" color:[EXTheme textSecondary]];
    [_hoursStateLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_hoursStateLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIView *hoursFooterSpacer = [[UIView alloc] initWithFrame:CGRectZero];
    hoursFooterSpacer.translatesAutoresizingMaskIntoConstraints = NO;
    [hoursFooterSpacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *hoursFooter = [[UIStackView alloc] initWithArrangedSubviews:@[_hoursRangeLabel, hoursFooterSpacer, _hoursStateLabel]];
    hoursFooter.axis = UILayoutConstraintAxisHorizontal;
    hoursFooter.alignment = UIStackViewAlignmentCenter;
    hoursFooter.spacing = 8.0;

    _hoursErrorNotice = [[EXNoticeView alloc] initWithTone:EXNoticeToneError];
    _hoursErrorNotice.hidden = YES;
    [_hoursErrorNotice configureWithSymbol:@"exclamationmark.triangle.fill"
                                     title:@"Não foi possível salvar"
                                   message:@"Tente novamente em instantes."
                               actionTitle:nil];

    UIStackView *hoursStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        hoursHeader, stepperRow, hoursFooter, _hoursErrorNotice,
    ]];
    hoursStack.axis = UILayoutConstraintAxisVertical;
    hoursStack.alignment = UIStackViewAlignmentFill;
    hoursStack.spacing = 0.0;
    [hoursStack setCustomSpacing:8.0 afterView:hoursHeader];
    [hoursStack setCustomSpacing:4.0 afterView:stepperRow];
    [hoursStack setCustomSpacing:10.0 afterView:hoursFooter];
    EXBypassPanelView *hoursPanel = [[EXBypassPanelView alloc] initWithStack:hoursStack];

    // ---- COMO ATIVAR panel (2 passos: certificado -> VPN).
    EXEyebrowView *howEyebrow = [[EXEyebrowView alloc] initWithText:@"COMO ATIVAR" showsRule:YES];
    EXBadgeView *stepsBadge = [[EXBadgeView alloc] initWithText:@"2 PASSOS" symbolName:nil style:EXBadgeStyleOutline];
    UIView *howSpacer = [[UIView alloc] initWithFrame:CGRectZero];
    howSpacer.translatesAutoresizingMaskIntoConstraints = NO;
    [howSpacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *howHeader = [[UIStackView alloc] initWithArrangedSubviews:@[howEyebrow, howSpacer, stepsBadge]];
    howHeader.axis = UILayoutConstraintAxisHorizontal;
    howHeader.alignment = UIStackViewAlignmentCenter;
    howHeader.spacing = 8.0;

    UIView *stepOne = [self ex_makeStepRow:@"1"
                                     title:@"Baixar certificado"
                                       sub:@"Um único perfil com as duas CAs raiz do BYPASS."];
    UIView *stepOneNote = [self ex_makeNoteRow:@"info.circle"
                                  fallback:@"info"
                                      text:@"Depois de instalar, ative a confiança total para as duas CAs em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados."];

    _certificateButton = [[EXActionButton alloc] initWithTitle:@"Baixar certificado" icon:nil style:EXActionButtonStyleSecondary];
    _certificateButton.leadingIcon = [EXTheme symbolNamed:@"checkmark.shield" fallback:@"shield" pointSize:15.0 weight:UIFontWeightSemibold];
    _certificateButton.titlePointSize = 15.0;
    _certificateButton.titleTracking = 0.2;
    [_certificateButton addTarget:self action:@selector(ex_certificateTapped) forControlEvents:UIControlEventTouchUpInside];
    [_certificateButton.heightAnchor constraintEqualToConstant:52.0].active = YES;

    UIView *divider = [self ex_makeDivider];

    UIView *stepTwo = [self ex_makeStepRow:@"2"
                                     title:@"Conectar VPN"
                                       sub:@"O app cria e liga a VPN IKEv2 sozinho. Não é preciso instalar perfil de VPN no Safari."];
    UIView *stepTwoNote = [self ex_makeNoteRow:@"lock.fill"
                                  fallback:@"lock"
                                      text:@"A VPN é criada e ligada pelo app — o certificado é um perfil separado."];

    _connectButton = [[EXActionButton alloc] initWithTitle:@"Conectar" icon:nil style:EXActionButtonStylePrimary];
    _connectButton.leadingIcon = [EXTheme symbolNamed:@"power" fallback:@"power" pointSize:16.0 weight:UIFontWeightSemibold];
    _connectButton.titlePointSize = 16.0;
    _connectButton.titleTracking = 0.2;
    _connectButton.loadingTitle = @"Conectando…";
    [_connectButton addTarget:self action:@selector(ex_connectTapped) forControlEvents:UIControlEventTouchUpInside];
    [_connectButton.heightAnchor constraintEqualToConstant:52.0].active = YES;

    _connectionInfoNotice = [[EXNoticeView alloc] initWithTone:EXNoticeToneNeutral];
    _connectionInfoNotice.hidden = YES;
    [_connectionInfoNotice configureWithSymbol:@"info.circle" title:@"Safari aberto" message:nil actionTitle:nil];
    _connectionErrorNotice = [[EXNoticeView alloc] initWithTone:EXNoticeToneError];
    _connectionErrorNotice.hidden = YES;
    [_connectionErrorNotice configureWithSymbol:@"exclamationmark.triangle.fill"
                                          title:@"Não foi possível abrir o Safari"
                                        message:@"Verifique sua conexão e tente novamente."
                                    actionTitle:nil];

    UIStackView *howStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        howHeader, stepOne, stepOneNote, _certificateButton, divider, stepTwo, stepTwoNote, _connectButton,
        _connectionInfoNotice, _connectionErrorNotice,
    ]];
    howStack.axis = UILayoutConstraintAxisVertical;
    howStack.alignment = UIStackViewAlignmentFill;
    howStack.spacing = 0.0;
    [howStack setCustomSpacing:12.0 afterView:howHeader];
    [howStack setCustomSpacing:8.0 afterView:stepOne];
    [howStack setCustomSpacing:8.0 afterView:stepOneNote];
    [howStack setCustomSpacing:12.0 afterView:_certificateButton];
    [howStack setCustomSpacing:14.0 afterView:divider];
    [howStack setCustomSpacing:8.0 afterView:stepTwo];
    [howStack setCustomSpacing:8.0 afterView:stepTwoNote];
    [howStack setCustomSpacing:12.0 afterView:_connectButton];
    [howStack setCustomSpacing:10.0 afterView:_connectionInfoNotice];
    EXBypassPanelView *howPanel = [[EXBypassPanelView alloc] initWithStack:howStack];

    // ---- Ajuda (quiet 44) + trust note.
    _helpButton = [[EXActionButton alloc] initWithTitle:@"Ajuda" icon:nil style:EXActionButtonStyleQuiet];
    _helpButton.leadingIcon = [EXTheme symbolNamed:@"info.circle" fallback:@"info" pointSize:15.0 weight:UIFontWeightMedium];
    _helpButton.titlePointSize = 14.0;
    _helpButton.titleTracking = 0.2;
    _helpButton.compact = YES;
    [_helpButton addTarget:self action:@selector(ex_helpTapped) forControlEvents:UIControlEventTouchUpInside];

    UIView *trustRow = [self ex_makeNoteRow:@"lock.fill" fallback:@"lock" text:@"O ajuste vale apenas para o histórico de login do Free Fire."];
    trustRow.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *trustWrap = [[UIView alloc] initWithFrame:CGRectZero];
    trustWrap.translatesAutoresizingMaskIntoConstraints = NO;
    [trustWrap addSubview:trustRow];
    [NSLayoutConstraint activateConstraints:@[
        [trustRow.centerXAnchor constraintEqualToAnchor:trustWrap.centerXAnchor],
        [trustRow.leadingAnchor constraintGreaterThanOrEqualToAnchor:trustWrap.leadingAnchor],
        [trustRow.trailingAnchor constraintLessThanOrEqualToAnchor:trustWrap.trailingAnchor],
        [trustRow.topAnchor constraintEqualToAnchor:trustWrap.topAnchor],
        [trustRow.bottomAnchor constraintEqualToAnchor:trustWrap.bottomAnchor],
    ]];

    for (UIView *view in @[topbar, pagehead, _vpnStatusView, _vpnErrorNotice, servicePanel, hoursPanel, howPanel, _helpButton, trustWrap]) {
        [_rootStack addArrangedSubview:view];
    }
    [_rootStack setCustomSpacing:12.0 afterView:topbar];
    [_rootStack setCustomSpacing:14.0 afterView:pagehead];
    [_rootStack setCustomSpacing:12.0 afterView:_vpnStatusView];
    [_rootStack setCustomSpacing:10.0 afterView:_vpnErrorNotice];
    [_rootStack setCustomSpacing:12.0 afterView:servicePanel];
    [_rootStack setCustomSpacing:12.0 afterView:hoursPanel];
    [_rootStack setCustomSpacing:12.0 afterView:howPanel];
    [_rootStack setCustomSpacing:4.0 afterView:_helpButton];
    [_rootStack setCustomSpacing:10.0 afterView:trustWrap];

    _columnWidthConstraint = [_column.widthAnchor constraintEqualToAnchor:_contentView.widthAnchor constant:-32.0];
    _columnWidthConstraint.priority = 999.0;

    [NSLayoutConstraint activateConstraints:@[
        [_scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_scrollView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [_contentView.leadingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.leadingAnchor],
        [_contentView.trailingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.trailingAnchor],
        [_contentView.topAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.topAnchor],
        [_contentView.bottomAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.bottomAnchor],
        [_contentView.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor],

        [_column.topAnchor constraintEqualToAnchor:_contentView.topAnchor constant:6.0],
        [_column.bottomAnchor constraintEqualToAnchor:_contentView.bottomAnchor constant:-28.0],
        [_column.centerXAnchor constraintEqualToAnchor:_contentView.centerXAnchor],
        _columnWidthConstraint,
        [_column.widthAnchor constraintLessThanOrEqualToConstant:640.0],

        [_rootStack.leadingAnchor constraintEqualToAnchor:_column.leadingAnchor],
        [_rootStack.trailingAnchor constraintEqualToAnchor:_column.trailingAnchor],
        [_rootStack.topAnchor constraintEqualToAnchor:_column.topAnchor],
        [_rootStack.bottomAnchor constraintEqualToAnchor:_column.bottomAnchor],
    ]];
}

#pragma mark - Small row builders

- (UIView *)ex_makeStepRow:(NSString *)number title:(NSString *)title sub:(NSString *)sub
{
    UIView *circle = [[UIView alloc] initWithFrame:CGRectZero];
    circle.translatesAutoresizingMaskIntoConstraints = NO;
    circle.layer.cornerRadius = 13.0;
    circle.layer.cornerCurve = kCACornerCurveContinuous;
    circle.layer.borderWidth = 1.0;
    circle.layer.borderColor = [EXTheme strokeMedium].CGColor;
    [circle.widthAnchor constraintEqualToConstant:26.0].active = YES;
    [circle.heightAnchor constraintEqualToConstant:26.0].active = YES;
    [circle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [circle setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    EXLabel *num = [[EXLabel alloc] initWithStyle:EXTextStyleCallout];
    num.exBasePointSize = 13.0;
    num.textAlignment = NSTextAlignmentCenter;
    [num applyText:number color:[EXTheme textPrimary]];
    num.translatesAutoresizingMaskIntoConstraints = NO;
    [circle addSubview:num];
    [NSLayoutConstraint activateConstraints:@[
        [num.centerXAnchor constraintEqualToAnchor:circle.centerXAnchor],
        [num.centerYAnchor constraintEqualToAnchor:circle.centerYAnchor],
    ]];

    EXLabel *titleLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCardTitle];
    titleLabel.exBasePointSize = 16.0;
    titleLabel.numberOfLines = 0;
    titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
    [titleLabel applyText:title color:[EXTheme textPrimary]];

    EXLabel *subLabel = [[EXLabel alloc] initWithStyle:EXTextStyleBody];
    subLabel.exBasePointSize = 13.5;
    subLabel.numberOfLines = 0;
    subLabel.lineBreakMode = NSLineBreakByWordWrapping;
    subLabel.exLineSpacing = 2.0;
    [subLabel applyText:sub color:[EXTheme textSecondary]];

    UIStackView *texts = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, subLabel]];
    texts.axis = UILayoutConstraintAxisVertical;
    texts.alignment = UIStackViewAlignmentFill;
    texts.spacing = 3.0;

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[circle, texts]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentTop;
    row.spacing = 10.0;
    return row;
}

- (UIView *)ex_makeNoteRow:(NSString *)symbol fallback:(NSString *)fallback text:(NSString *)text
{
    UIImageView *icon = [[UIImageView alloc] initWithFrame:CGRectZero];
    icon.image = [EXTheme symbolNamed:symbol fallback:fallback pointSize:12.0 weight:UIFontWeightMedium];
    icon.tintColor = [EXTheme textTertiary];
    icon.contentMode = UIViewContentModeCenter;
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.accessibilityElementsHidden = YES;
    icon.isAccessibilityElement = NO;
    [icon.widthAnchor constraintEqualToConstant:16.0].active = YES;
    [icon.heightAnchor constraintEqualToConstant:16.0].active = YES;
    [icon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    EXLabel *label = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    label.exBasePointSize = 12.0;
    label.numberOfLines = 0;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    label.exLineSpacing = 2.0;
    [label applyText:text color:[EXTheme textTertiary]];
    [label setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[icon, label]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentTop;
    row.spacing = 6.0;
    return row;
}

- (UIView *)ex_makeDivider
{
    UIView *divider = [[UIView alloc] initWithFrame:CGRectZero];
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    divider.backgroundColor = [EXTheme strokeSubtle];
    [divider.heightAnchor constraintEqualToConstant:1.0].active = YES;
    return divider;
}

#pragma mark - Hours UI / stepper (auto-save with 450 ms debounce)

- (void)ex_updateHoursUI
{
    BOOL changed = (_selectedHours != _savedHours);
    BOOL busy = _savingHours || _hoursSaveState == EXBypassHoursSaveStateSaving;

    _hoursValueLabel.exPlainText = [NSString stringWithFormat:@"%ld", (long)_selectedHours];
    _hoursValueLabel.accessibilityLabel = [NSString stringWithFormat:@"Atraso de %ld horas", (long)_selectedHours];
    [_hoursRangeLabel applyText:[NSString stringWithFormat:@"Entre %ld e %ld horas · padrão 2 h", (long)_minHours, (long)_maxHours]
                          color:[EXTheme textTertiary]];

    NSString *stateText = @"✓ Salvo";
    UIColor *stateColor = [EXTheme textSecondary];
    switch (_hoursSaveState) {
        case EXBypassHoursSaveStateSynced:
            stateText = @"✓ Salvo";
            stateColor = [EXTheme textSecondary];
            break;
        case EXBypassHoursSaveStateSaving:
            stateText = @"Salvando…";
            stateColor = [EXTheme textSecondary];
            break;
        case EXBypassHoursSaveStateLocal:
            stateText = @"Salvo neste aparelho";
            stateColor = [EXTheme textSecondary];
            break;
        case EXBypassHoursSaveStateFailed:
            stateText = @"Não foi possível salvar";
            stateColor = [EXTheme textPrimary];
            break;
    }
    if (changed && _hoursSaveState == EXBypassHoursSaveStateSynced) {
        stateText = @"Salvando…";
        stateColor = [EXTheme textSecondary];
    }
    [_hoursStateLabel applyText:stateText color:stateColor];

    _minusButton.enabled = (_selectedHours > _minHours) && !busy;
    _plusButton.enabled = (_selectedHours < _maxHours) && !busy;

    [self ex_updateVPNUI];
}

- (void)ex_setSelectedHours:(NSInteger)hours announce:(BOOL)announce
{
    if (_savingHours) return;
    if (hours < _minHours) hours = _minHours;
    if (hours > _maxHours) hours = _maxHours;
    if (hours == _selectedHours) return;
    _selectedHours = hours;
    _hoursErrorNotice.hidden = YES;
    _hoursSaveState = EXBypassHoursSaveStateSaving;
    [EXTheme hapticSelection];
    [self ex_updateHoursUI];
    if (announce) {
        [EXTheme announce:[NSString stringWithFormat:@"Atraso de %ld horas", (long)_selectedHours]];
    }
    [self ex_scheduleHoursSave];
}

- (void)ex_minusTapped
{
    if (_savingHours) return;
    [self ex_setSelectedHours:_selectedHours - 1 announce:YES];
}

- (void)ex_plusTapped
{
    if (_savingHours) return;
    [self ex_setSelectedHours:_selectedHours + 1 announce:YES];
}

/// Debounced auto-save (design §15.18): 450 ms after the last tap, POST the
/// selected hours. A newer tap bumps the generation and cancels the old timer.
- (void)ex_scheduleHoursSave
{
    _saveGeneration += 1;
    NSUInteger generation = _saveGeneration;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(EXBypassHoursDebounce * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        EXBypassViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        if (generation != strongSelf->_saveGeneration) return;
        [strongSelf ex_commitPendingHours];
    });
}

- (void)ex_commitPendingHours
{
    NSInteger hours = _selectedHours;
    if (hours == _savedHours && _hoursSaveState == EXBypassHoursSaveStateSynced) {
        [self ex_updateHoursUI];
        return;
    }

    // Base URL empty: local fallback, clearly labelled. No network call.
    if (_baseURL.length == 0) {
        _savedHours = hours;
        _hoursFromService = NO;
        _hoursSaveState = EXBypassHoursSaveStateLocal;
        [self ex_persistLocalHours:hours];
        _hoursErrorNotice.hidden = YES;
        [self ex_updateHoursUI];
        [self ex_updateServiceUI];
        return;
    }

    if (_savingHours) return;
    _savingHours = YES;
    _hoursSaveState = EXBypassHoursSaveStateSaving;
    [self ex_updateHoursUI];

    __weak typeof(self) weakSelf = self;
    NSDictionary *body = @{@"hours": @(hours)};
    [self ex_requestPath:EXBypassHoursPath method:@"POST" jsonBody:body completion:^(NSDictionary<NSString *, id> *json, NSInteger status, NSError *error) {
        (void)error;
        EXBypassViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_savingHours = NO;
        if (status >= 200 && status < 300) {
            NSInteger confirmed = EXBypassIntegerFromJSON(json, @[@"hours", @"bypass_hours", @"hours_current"], hours);
            if (confirmed < strongSelf->_minHours) confirmed = strongSelf->_minHours;
            if (confirmed > strongSelf->_maxHours) confirmed = strongSelf->_maxHours;
            strongSelf->_savedHours = confirmed;
            strongSelf->_hoursFromService = YES;
            strongSelf->_hoursSaveState = EXBypassHoursSaveStateSynced;
            [strongSelf ex_persistLocalHours:confirmed];
            strongSelf->_hoursErrorNotice.hidden = YES;
            if (strongSelf->_selectedHours != confirmed) {
                // The server normalised the value; adopt it.
                strongSelf->_selectedHours = confirmed;
            }
            [EXTheme announce:[NSString stringWithFormat:@"Horas salvas. Histórico atrasado em %ld horas.", (long)confirmed]];
            [strongSelf ex_updateHoursUI];
            [strongSelf ex_updateServiceUI];
            return;
        }

        NSString *message = @"O serviço BYPASS não respondeu. Suas horas anteriores foram mantidas; tente novamente.";
        if (status == 400) {
            NSString *serverError = EXBypassStringFromJSON(json, @[@"error"]);
            message = serverError.length > 0 ? serverError : @"Horas fora da faixa permitida. Escolha um valor entre 1 e 48.";
        } else if (status == 401 || status == 403) {
            message = @"Token do BYPASS ausente ou inválido. Configure o token do app e tente novamente.";
            strongSelf->_serviceState = EXBypassServiceStateOffline;
        } else if (status >= 500) {
            message = @"O serviço BYPASS está indisponível agora. Tente novamente em instantes.";
            strongSelf->_serviceState = EXBypassServiceStateOffline;
        }
        strongSelf->_hoursSaveState = EXBypassHoursSaveStateFailed;
        [strongSelf->_hoursErrorNotice configureWithSymbol:@"exclamationmark.triangle.fill"
                                                     title:@"Não foi possível salvar"
                                                   message:message
                                               actionTitle:nil];
        strongSelf->_hoursErrorNotice.hidden = NO;
        [EXTheme hapticError];
        [strongSelf ex_updateHoursUI];
        [strongSelf ex_updateServiceUI];
    }];
}

#pragma mark - Service state / UI

- (void)ex_updateServiceUI
{
    BOOL configured = (_baseURL.length > 0);

    NSString *badge = @"EM PREPARAÇÃO";
    EXBadgeStyle style = EXBadgeStyleMuted;
    BOOL spinning = NO;
    NSString *description = @"O serviço novo ainda não está disponível.";
    switch (_serviceState) {
        case EXBypassServiceStatePreparation:
            badge = @"EM PREPARAÇÃO";
            style = EXBadgeStyleMuted;
            description = @"O serviço novo ainda não está disponível.";
            break;
        case EXBypassServiceStateLoading:
            badge = @"VERIFICANDO";
            style = EXBadgeStyleBusy;
            spinning = YES;
            description = @"Consultando o serviço BYPASS.";
            break;
        case EXBypassServiceStateReady:
            badge = @"ATIVO";
            style = EXBadgeStyleOutline;
            description = @"Serviço disponível. O atraso é aplicado enquanto a VPN estiver conectada.";
            break;
        case EXBypassServiceStateOffline:
            badge = @"INDISPONÍVEL";
            style = EXBadgeStyleOutline;
            description = @"Não foi possível falar com o serviço. Toque em atualizar para tentar de novo.";
            break;
    }
    [_serviceBadge setText:badge symbolName:nil style:style spinning:spinning];
    [_serviceDescriptionLabel applyText:description color:[EXTheme textSecondary]];

    // "Baixar certificado": disabled only while the service is "em preparação".
    // In INDISPONÍVEL it stays available (the /bypass/roots URL may still work).
    _certificateButton.enabled = configured && _serviceState != EXBypassServiceStatePreparation;

    _refreshButton.loading = _requestInFlight;
    [self ex_updateVPNUI];
}

/// VPN strip + primary button: 100% driven by the real NEVPNManager state
/// (EXBypassVPNManager), independent from the /bypass/status service state.
- (void)ex_updateVPNUI
{
    if (!self.isViewLoaded) return;
    EXBypassVPNManager *manager = [EXBypassVPNManager sharedManager];
    EXBypassVPNState state = manager.state;
    BOOL baseConfigured = (_baseURL.length > 0);
    BOOL tokenMissing = baseConfigured && _serviceState == EXBypassServiceStateReady &&
                        _authRequired && (_token.length == 0);
    BOOL connected = (state == EXBypassVPNStateConnected);
    BOOL connecting = (state == EXBypassVPNStateConnecting || state == EXBypassVPNStateReasserting);
    BOOL disconnecting = (state == EXBypassVPNStateDisconnecting);
    BOOL busy = connecting || disconnecting;

    switch (state) {
        case EXBypassVPNStateConnecting:
        case EXBypassVPNStateReasserting:
            [_vpnStatusView applyTitle:@"Conectando VPN…"
                                detail:@"Aguardando o iPhone concluir a conexão."
                                 badge:@"CONECTANDO"
                                symbol:@"power"
                            badgeStyle:EXBadgeStyleBusy
                              spinning:YES];
            break;
        case EXBypassVPNStateConnected:
            [_vpnStatusView applyTitle:@"VPN conectada"
                                detail:[NSString stringWithFormat:@"A VPN do BYPASS está ligada. Histórico atrasado em %ld h.", (long)_savedHours]
                                 badge:@"CONECTADA"
                                symbol:@"checkmark.shield.fill"
                            badgeStyle:EXBadgeStyleSolid
                              spinning:NO];
            break;
        case EXBypassVPNStateDisconnecting:
            [_vpnStatusView applyTitle:@"Desconectando VPN…"
                                detail:@"Aguardando o iPhone encerrar a conexão."
                                 badge:@"DESCONECTANDO"
                                symbol:@"power"
                            badgeStyle:EXBadgeStyleBusy
                              spinning:YES];
            break;
        case EXBypassVPNStateUnavailable:
            [_vpnStatusView applyTitle:@"VPN desconectada"
                                detail:@"VPN indisponível neste aparelho."
                                 badge:@"DESCONECTADA"
                                symbol:@"power"
                            badgeStyle:EXBadgeStyleOutline
                              spinning:NO];
            break;
        case EXBypassVPNStateFailed:
        case EXBypassVPNStateDisconnected:
        case EXBypassVPNStateUnknown:
        default:
            [_vpnStatusView applyTitle:@"VPN desconectada"
                                detail:@"Toque em Conectar para ligar a VPN do BYPASS."
                                 badge:@"DESCONECTADA"
                                symbol:@"power"
                            badgeStyle:EXBadgeStyleOutline
                              spinning:NO];
            break;
    }

    // Inline error notice (never an alert): auth-missing takes priority; a
    // connect/disconnect error clears as soon as a new attempt starts. A failed
    // "Desconectar" while the tunnel is still Connected keeps its own title
    // ("Não foi possível desconectar a VPN") and stays visible.
    BOOL showAuthNotice = tokenMissing && !busy && !connected;
    BOOL showErrorNotice = NO;
    NSString *errorTitle = nil;
    NSString *errorMessage = nil;
    if (showAuthNotice) {
        showErrorNotice = YES;
        errorTitle = @"Token do BYPASS ausente";
        errorMessage = @"O serviço exige autenticação do app. Configure o token do BYPASS para conectar a VPN.";
    } else if (_vpnErrorMessage.length > 0 && !busy) {
        showErrorNotice = YES;
        errorTitle = _vpnErrorTitle.length > 0 ? _vpnErrorTitle : @"Não foi possível conectar a VPN";
        errorMessage = _vpnErrorMessage;
    } else if (!busy && !connected && state == EXBypassVPNStateFailed && manager.lastErrorText.length > 0) {
        showErrorNotice = YES;
        errorTitle = @"Não foi possível conectar a VPN";
        errorMessage = manager.lastErrorText;
    }
    if (showErrorNotice) {
        [_vpnErrorNotice configureWithSymbol:@"exclamationmark.triangle.fill" title:errorTitle message:errorMessage actionTitle:nil];
        _vpnErrorNotice.hidden = NO;
    } else {
        _vpnErrorNotice.hidden = YES;
    }

    if (disconnecting) {
        [_connectButton applyButtonStyle:EXActionButtonStyleDestructive];
        _connectButton.titleText = @"Desconectando…";
        _connectButton.loadingTitle = @"Desconectando…";
        _connectButton.loading = YES;
        _connectButton.enabled = NO;
        _connectButton.accessibilityLabel = @"Desconectando VPN";
        _connectButton.accessibilityValue = manager.statusText;
    } else if (connecting) {
        [_connectButton applyButtonStyle:EXActionButtonStylePrimary];
        _connectButton.titleText = @"Conectando…";
        _connectButton.loadingTitle = @"Conectando…";
        _connectButton.loading = YES;
        _connectButton.enabled = NO;
        _connectButton.accessibilityLabel = @"Conectando VPN";
        _connectButton.accessibilityValue = manager.statusText;
    } else if (connected) {
        // Red "Desconectar": always enabled while connected — even if the
        // service status is INDISPONÍVEL or the base is not configured.
        [_connectButton applyButtonStyle:EXActionButtonStyleDestructive];
        _connectButton.titleText = @"Desconectar";
        _connectButton.loading = NO;
        _connectButton.enabled = YES;
        _connectButton.leadingIcon = [EXTheme symbolNamed:@"power" fallback:@"power" pointSize:16.0 weight:UIFontWeightSemibold];
        _connectButton.accessibilityLabel = @"Desconectar VPN";
        _connectButton.accessibilityValue = manager.statusText;
    } else {
        BOOL canConnect = baseConfigured && !tokenMissing && _serviceState != EXBypassServiceStatePreparation;
        [_connectButton applyButtonStyle:EXActionButtonStylePrimary];
        _connectButton.titleText = @"Conectar";
        _connectButton.loading = NO;
        _connectButton.enabled = canConnect;
        _connectButton.leadingIcon = [EXTheme symbolNamed:@"power" fallback:@"power" pointSize:16.0 weight:UIFontWeightSemibold];
        _connectButton.accessibilityLabel = @"Conectar VPN";
        _connectButton.accessibilityValue = manager.statusText;
    }
}

- (void)ex_vpnStateDidChange:(NSNotification *)__unused notification
{
    if (!self.isViewLoaded) return;
    EXBypassVPNManager *manager = [EXBypassVPNManager sharedManager];
    EXBypassVPNState state = manager.state;
    EXBypassVPNState previous = _lastVPNState;
    _lastVPNState = state;
    if (state == EXBypassVPNStateConnecting || state == EXBypassVPNStateConnected ||
        state == EXBypassVPNStateDisconnecting) {
        _vpnErrorMessage = nil;
        _vpnErrorTitle = nil;
    }
    [self ex_updateVPNUI];
    if (state == EXBypassVPNStateConnected && previous != EXBypassVPNStateConnected) {
        [EXTheme announce:@"VPN conectada"];
    } else if (state == EXBypassVPNStateDisconnected &&
               (previous == EXBypassVPNStateConnecting || previous == EXBypassVPNStateDisconnecting ||
                previous == EXBypassVPNStateReasserting)) {
        [EXTheme announce:@"VPN desconectada"];
    }
}

- (void)ex_refreshTapped
{
    if (_baseURL.length == 0) {
        _serviceState = EXBypassServiceStatePreparation;
        [self ex_updateServiceUI];
        [EXTheme announce:@"Serviço BYPASS em preparação"];
        return;
    }
    [self ex_refreshFromService];
}

- (void)ex_pullToRefresh
{
    if (_baseURL.length == 0) {
        _serviceState = EXBypassServiceStatePreparation;
        [self ex_updateServiceUI];
        [_refreshControl endRefreshing];
        return;
    }
    [self ex_refreshFromService];
}

- (void)ex_appDidBecomeActive:(NSNotification *)__unused notification
{
    if (!self.isViewLoaded) return;
    [[EXBypassVPNManager sharedManager] refreshState];
    if (self.view.window == nil || self.view.hidden) return;
    [self ex_updateVPNUI];
    if (_baseURL.length == 0 || _requestInFlight || _savingHours) return;
    [self ex_refreshFromService];
}

- (void)ex_refreshFromServiceIfConfigured
{
    if (_baseURL.length == 0) {
        _serviceState = EXBypassServiceStatePreparation;
        [self ex_updateServiceUI];
        return;
    }
    if (_requestInFlight || _savingHours) return;
    if (_serviceState == EXBypassServiceStateReady) {
        CFTimeInterval now = CFAbsoluteTimeGetCurrent();
        if (now - _lastRefreshAt < 1.5) return;
    }
    [self ex_refreshFromService];
}

- (void)ex_refreshFromService
{
    if (_requestInFlight || _baseURL.length == 0 || _savingHours) return;
    _requestInFlight = YES;
    _serviceState = EXBypassServiceStateLoading;
    [self ex_updateServiceUI];

    __weak typeof(self) weakSelf = self;
    [self ex_requestPath:EXBypassStatusPath method:@"GET" jsonBody:nil completion:^(NSDictionary<NSString *, id> *statusJSON, NSInteger statusCode, NSError *error) {
        (void)error;
        EXBypassViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        BOOL statusOK = (statusCode >= 200 && statusCode < 300) && statusJSON != nil;
        BOOL statusPreparing = NO;
        if (statusOK) {
            // Contract: ok == true && service == "bypass" (missing keys tolerated).
            BOOL okFlag = EXBypassBoolFromJSON(statusJSON, @[@"ok"], YES);
            NSString *service = EXBypassStringFromJSON(statusJSON, @[@"service"]);
            if ([[service lowercaseString] isEqualToString:@"preparing"]) {
                statusPreparing = YES;
                statusOK = NO;
            } else if (!okFlag || (service.length > 0 && ![service isEqualToString:@"bypass"])) {
                statusOK = NO;
            }
        }
        if (statusOK) [strongSelf ex_applyStatusJSON:statusJSON];

        [strongSelf ex_requestPath:EXBypassHoursPath method:@"GET" jsonBody:nil completion:^(NSDictionary<NSString *, id> *hoursJSON, NSInteger hoursCode, NSError *hoursError) {
            (void)hoursError;
            EXBypassViewController *second = weakSelf;
            if (second == nil) return;
            second->_requestInFlight = NO;
            second->_lastRefreshAt = CFAbsoluteTimeGetCurrent();
            BOOL hoursOK = (hoursCode >= 200 && hoursCode < 300);
            if (hoursOK && hoursJSON != nil) [second ex_applyHoursJSON:hoursJSON];

            // The status endpoint is the authority for readiness: failed/invalid
            // status keeps the service "em preparação"/indisponível. This never
            // touches the VPN state strip/button (EXBypassVPNManager drives them).
            second->_serviceState = statusOK ? EXBypassServiceStateReady
                : (statusPreparing ? EXBypassServiceStatePreparation : EXBypassServiceStateOffline);
            [second ex_updateServiceUI];
            [second ex_updateHoursUI];
            [second->_refreshControl endRefreshing];
        }];
    }];
}

- (void)ex_applyHoursJSON:(NSDictionary<NSString *, id> *)json
{
    NSInteger minH = EXBypassIntegerFromJSON(json, @[@"min", @"min_hours"], _minHours);
    NSInteger maxH = EXBypassIntegerFromJSON(json, @[@"max", @"max_hours"], _maxHours);
    if (minH < EXBypassHoursMinimum) minH = EXBypassHoursMinimum;
    if (maxH > EXBypassHoursMaximum) maxH = EXBypassHoursMaximum;
    if (minH > maxH) { minH = EXBypassHoursMinimum; maxH = EXBypassHoursMaximum; }
    _minHours = minH;
    _maxHours = maxH;

    NSInteger hours = EXBypassIntegerFromJSON(json, @[@"hours", @"bypass_hours", @"hours_current"], NSNotFound);
    if (hours != NSNotFound) {
        if (hours < minH) hours = minH;
        if (hours > maxH) hours = maxH;
        BOOL untouched = (_selectedHours == _savedHours);
        _savedHours = hours;
        if (untouched) _selectedHours = hours;
        _hoursFromService = YES;
        if (_hoursSaveState != EXBypassHoursSaveStateFailed) _hoursSaveState = EXBypassHoursSaveStateSynced;
        if (_hoursSaveState == EXBypassHoursSaveStateFailed && _selectedHours == _savedHours) {
            _hoursSaveState = EXBypassHoursSaveStateSynced;
        }
        [self ex_persistLocalHours:hours];
    }
}

- (void)ex_applyStatusJSON:(NSDictionary<NSString *, id> *)json
{
    _caReady = EXBypassBoolFromJSON(json, @[@"ca_ready"], YES);
    _profileReady = EXBypassBoolFromJSON(json, @[@"profile_ready"], YES);
    _vpnReady = EXBypassBoolFromJSON(json, @[@"vpn_ready"], YES);
    _authRequired = EXBypassBoolFromJSON(json, @[@"auth_required"], NO);

    NSInteger minH = EXBypassIntegerFromJSON(json, @[@"min_hours", @"min"], _minHours);
    NSInteger maxH = EXBypassIntegerFromJSON(json, @[@"max_hours", @"max"], _maxHours);
    if (minH >= EXBypassHoursMinimum && minH <= EXBypassHoursMaximum) _minHours = minH;
    if (maxH >= EXBypassHoursMinimum && maxH <= EXBypassHoursMaximum) _maxHours = maxH;
    if (_minHours > _maxHours) { _minHours = EXBypassHoursMinimum; _maxHours = EXBypassHoursMaximum; }

    NSInteger hours = EXBypassIntegerFromJSON(json, @[@"hours", @"hours_current"], NSNotFound);
    if (hours != NSNotFound) {
        if (hours < _minHours) hours = _minHours;
        if (hours > _maxHours) hours = _maxHours;
        BOOL untouched = (_selectedHours == _savedHours);
        if (untouched) _selectedHours = hours;
        _savedHours = hours;
        _hoursFromService = YES;
        if (_hoursSaveState != EXBypassHoursSaveStateFailed) _hoursSaveState = EXBypassHoursSaveStateSynced;
        [self ex_persistLocalHours:hours];
    }
}

#pragma mark - Actions (certificate via Safari / VPN via EXBypassVPNManager)

- (NSString *)ex_urlStringForPath:(NSString *)path
{
    if (_baseURL.length == 0) return @"";
    return EXBypassJoinURL(_baseURL, path);
}

- (void)ex_showConnectionError:(NSString *)message
{
    [_connectionErrorNotice configureWithSymbol:@"exclamationmark.triangle.fill"
                                          title:@"Não foi possível abrir o Safari"
                                        message:message
                                    actionTitle:nil];
    _connectionErrorNotice.hidden = NO;
    _connectionInfoNotice.hidden = YES;
}

- (void)ex_showConnectionInfoTitle:(NSString *)title message:(NSString *)message
{
    [_connectionInfoNotice configureWithSymbol:@"info.circle" title:title message:message actionTitle:nil];
    _connectionInfoNotice.hidden = NO;
    _connectionErrorNotice.hidden = YES;
}

/// "Baixar certificado" only: opens {base}/bypass/roots in Safari — ONE
/// .mobileconfig with the two root CAs (BYPASS MITM CA + BYPASS VPN CA).
/// The VPN profile is NEVER opened in Safari anymore (NEVPNManager handles it).
- (void)ex_openServicePath:(NSString *)path
{
    if (_baseURL.length == 0) {
        [self ex_showConnectionError:@"O serviço BYPASS ainda está em preparação."];
        return;
    }
    if (_openingSafari) return;

    NSString *urlString = [self ex_urlStringForPath:path];
    // Safari cannot send the X-Bypass-Token header. The contract accepts
    // ?token=<urlencoded> on /bypass/roots (public in practice, harmless), and
    // only when a token is configured. The URL is never logged.
    BOOL isCertificatePath = [path isEqualToString:EXBypassRootsPath];
    if (isCertificatePath && _token.length > 0) {
        NSString *escaped = [_token stringByAddingPercentEncodingWithAllowedCharacters:
                             [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"]];
        if (escaped.length > 0) {
            urlString = [urlString stringByAppendingFormat:@"?token=%@", escaped];
        }
    }
    NSURL *url = [NSURL URLWithString:urlString];
    if (url == nil || ![[[url scheme] lowercaseString] isEqualToString:@"https"]) {
        [self ex_showConnectionError:@"O endereço do serviço BYPASS não é válido."];
        return;
    }
    _openingSafari = YES;
    __weak typeof(self) weakSelf = self;
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:^(BOOL success) {
        dispatch_async(dispatch_get_main_queue(), ^{
            EXBypassViewController *strongSelf = weakSelf;
            if (strongSelf == nil) return;
            strongSelf->_openingSafari = NO;
            if (!success) {
                [strongSelf ex_showConnectionError:@"Verifique sua conexão e tente novamente."];
                [EXTheme showToast:@"Não foi possível abrir o Safari." inView:strongSelf.view];
                return;
            }
            [strongSelf ex_showConnectionInfoTitle:@"Safari aberto — certificado"
                                            message:@"Instale o perfil com as duas CAs raiz do BYPASS e ative a confiança total para as duas em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados."];
        });
    }];
}

- (void)ex_certificateTapped
{
    if (_baseURL.length == 0 || _serviceState == EXBypassServiceStatePreparation) {
        [self ex_showConnectionError:@"O serviço BYPASS ainda está em preparação."];
        return;
    }
    [EXTheme hapticSelection];
    [self ex_openServicePath:EXBypassRootsPath];
}

/// Primary button: Conectar -> EXBypassVPNManager connect (no Safari);
/// Connected -> red Desconectar -> disconnect. The VPN state is independent
/// from the /bypass/status service state.
- (void)ex_connectTapped
{
    EXBypassVPNManager *manager = [EXBypassVPNManager sharedManager];
    EXBypassVPNState state = manager.state;
    if (state == EXBypassVPNStateConnecting || state == EXBypassVPNStateDisconnecting ||
        state == EXBypassVPNStateReasserting) {
        return;
    }

    if (state == EXBypassVPNStateConnected) {
        // Red "Desconectar": STOP the tunnel. Always available while connected,
        // even if the service status is INDISPONÍVEL or the base is not set.
        [EXTheme hapticSelection];
        _vpnErrorMessage = nil;
        _vpnErrorTitle = nil;
        [self ex_updateVPNUI];
        __weak typeof(self) weakSelf = self;
        [manager disconnectWithCompletion:^(BOOL success, NSError * _Nullable error) {
            EXBypassViewController *strongSelf = weakSelf;
            if (strongSelf == nil) return;
            if (!success) {
                strongSelf->_vpnErrorMessage = error.localizedDescription.length > 0
                    ? error.localizedDescription
                    : @"Não foi possível desconectar a VPN. Tente novamente.";
                strongSelf->_vpnErrorTitle = @"Não foi possível desconectar a VPN";
                [EXTheme hapticError];
            }
            [strongSelf ex_updateVPNUI];
        }];
        return;
    }

    if (_baseURL.length == 0 || _serviceState == EXBypassServiceStatePreparation) {
        _vpnErrorMessage = @"O serviço BYPASS ainda está em preparação.";
        _vpnErrorTitle = @"Não foi possível conectar a VPN";
        [self ex_updateVPNUI];
        return;
    }
    if (_authRequired && _token.length == 0) {
        [self ex_updateVPNUI];
        [EXTheme announce:@"Token do BYPASS ausente"];
        return;
    }

    [EXTheme hapticSelection];
    _vpnErrorMessage = nil;
    _vpnErrorTitle = nil;
    [self ex_updateVPNUI];
    __weak typeof(self) weakSelf = self;
    [manager connectWithBaseURL:_baseURL token:_token completion:^(BOOL success, NSError * _Nullable error) {
        EXBypassViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        if (!success) {
            NSString *message = error.localizedDescription.length > 0
                ? error.localizedDescription
                : @"Verifique a permissão de VPN do app e tente novamente.";
            strongSelf->_vpnErrorMessage = message;
            strongSelf->_vpnErrorTitle = @"Não foi possível conectar a VPN";
            [EXTheme hapticError];
        }
        [strongSelf ex_updateVPNUI];
    }];
}

#pragma mark - Help ("Ajuda" quiet button -> custom card)

- (void)ex_helpTapped
{
    EXBypassHelpViewController *help = [[EXBypassHelpViewController alloc] init];
    [help presentFromViewController:self];
}

#pragma mark - HTTP (short timeout, HTTPS only, no cookies, no sensitive logs)

- (NSURLSession *)ex_session
{
    if (_session == nil) {
        NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        configuration.timeoutIntervalForRequest = EXBypassRequestTimeout;
        configuration.timeoutIntervalForResource = EXBypassResourceTimeout;
        configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        _session = [NSURLSession sessionWithConfiguration:configuration];
    }
    return _session;
}

- (void)ex_requestPath:(NSString *)path
                method:(NSString *)method
              jsonBody:(nullable NSDictionary<NSString *, id> *)jsonBody
            completion:(void (^)(NSDictionary<NSString *, id> *_Nullable json, NSInteger status, NSError *_Nullable error))completion
{
    NSString *urlString = [self ex_urlStringForPath:path];
    NSURL *url = [NSURL URLWithString:urlString];
    if (url == nil || ![[[url scheme] lowercaseString] isEqualToString:@"https"]) {
        if (completion) {
            NSError *error = [NSError errorWithDomain:@"EXBypass" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"URL do serviço BYPASS inválida."}];
            completion(nil, 0, error);
        }
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                            cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                        timeoutInterval:EXBypassRequestTimeout];
    request.HTTPMethod = method.length > 0 ? method : @"GET";
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"no-store" forHTTPHeaderField:@"Cache-Control"];
    if (_token.length > 0) {
        [request setValue:_token forHTTPHeaderField:@"X-Bypass-Token"];
    }
    if (jsonBody != nil) {
        NSData *body = [NSJSONSerialization dataWithJSONObject:jsonBody options:0 error:NULL];
        request.HTTPBody = body;
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }

    NSURLSessionDataTask *task = [[self ex_session] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = 0;
        if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
            status = [(NSHTTPURLResponse *)response statusCode];
        }
        NSDictionary<NSString *, id> *json = nil;
        if (data.length > 0) {
            id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
            if ([parsed isKindOfClass:[NSDictionary class]]) json = (NSDictionary<NSString *, id> *)parsed;
        }
        if (error != nil && status == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(json, status, error);
            });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(json, status, nil);
        });
    }];
    [task resume];
}

@end
