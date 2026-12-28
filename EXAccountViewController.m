//
//  EXAccountViewController.m
//  EXTERNAL IOS
//
//  "Conta": license, active function, device, compatibility/route, server,
//  logout. Everything is derived from EXSession (/me payload + EXDeviceInfo +
//  EXAppConfig); the only writes are the clipboard copy and the logout action.
//
//  GPL-3.0-or-later.
//

#import "EXAccountViewController.h"
#import "EXMainTabController.h"
#import "EXFunctionCardView.h"
#import "EXTheme.h"
#import "EXServices.h"
#import "EXKernelExploit.h"
#import "EXAccessViewController.h"
#import "EXBadQuery.h"
#import "EXMHA.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

#pragma mark - Formatting helpers

static NSString *EXFormatDate(NSDate *date, NSString *format)
{
    if (date == nil || format.length == 0) return @"—";
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"pt_BR"];
    formatter.timeZone = [NSTimeZone localTimeZone];
    formatter.dateFormat = format;
    return [formatter stringFromDate:date] ?: @"—";
}

static EXLabel *EXMakeValue(NSString *text, CGFloat size, BOOL monospaced)
{
    EXLabel *label;
    if (monospaced) {
        label = [[EXLabel alloc] initWithStyle:EXTextStyleMonoValue];
        label.exBasePointSize = size;
        label.exTracking = 0.1;
        label.exMaximumScale = 1.3;
    } else {
        label = [[EXLabel alloc] initWithStyle:EXTextStyleCallout];
        label.exBasePointSize = size;
        label.exTracking = 0.1;
        label.exMaximumScale = 1.4;
    }
    label.numberOfLines = 0;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    [label applyText:text color:[EXTheme textPrimary]];
    return label;
}

static EXLabel *EXMakeDetail(NSString *text)
{
    EXLabel *label = [[EXLabel alloc] initWithStyle:EXTextStyleMonoSmall];
    label.exBasePointSize = 9.5;
    label.exTracking = 0.2;
    label.numberOfLines = 0;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    [label applyText:text color:[EXTheme textTertiary]];
    return label;
}

#pragma mark - EXPanelView

/// A design "panel": EXSurfaceView card + a padded vertical stack. task-78:
/// `style:` lets the Licença card use EXSurfaceStyleHero (26 pt, sheen + glow)
/// while the other cards keep the standard 22 pt glass card.
@interface EXPanelView : UIView
@property (nonatomic, readonly) UIStackView *stack;
- (instancetype)initWithStack:(UIStackView *)stack;
- (instancetype)initWithStack:(UIStackView *)stack style:(EXSurfaceStyle)style;
@end

@implementation EXPanelView

- (instancetype)initWithStack:(UIStackView *)stack
{
    return [self initWithStack:stack style:EXSurfaceStyleCard];
}

- (instancetype)initWithStack:(UIStackView *)stack style:(EXSurfaceStyle)style
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.backgroundColor = [UIColor clearColor];
        EXSurfaceView *surface = [[EXSurfaceView alloc] initWithStyle:style];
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

#pragma mark - EXProgressBarView

/// task-78 — 6 pt licence progress bar (track white .10, fill white with a soft glow).
@interface EXProgressBarView : UIView
@property (nonatomic) CGFloat progress;
@property (nonatomic, copy, nullable) NSString *valueText;
@end

@implementation EXProgressBarView

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.contentMode = UIViewContentModeRedraw;
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = @"Tempo restante do plano";
        self.accessibilityTraits = UIAccessibilityTraitStaticText;
        [self.heightAnchor constraintEqualToConstant:6.0].active = YES;
    }
    return self;
}

- (void)setProgress:(CGFloat)progress
{
    CGFloat clamped = MAX(0.0, MIN(1.0, progress));
    if (fabs(_progress - clamped) < 0.0001) return;
    _progress = clamped;
    [self setNeedsDisplay];
}

- (void)setValueText:(NSString *)valueText
{
    _valueText = [valueText copy];
    self.accessibilityValue = valueText;
}

- (void)drawRect:(CGRect)rect
{
    (void)rect;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx == NULL) return;
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat height = CGRectGetHeight(self.bounds);
    if (width <= 0.0 || height <= 0.0) return;
    CGFloat radius = height / 2.0;

    UIBezierPath *track = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:radius];
    [[EXTheme inkWithAlpha:0.10] setFill];
    [track fill];

    if (_progress <= 0.001) return;
    CGFloat fillWidth = MAX(height, width * _progress);
    CGRect fillRect = CGRectMake(0.0, 0.0, MIN(width, fillWidth), height);
    UIBezierPath *fill = [UIBezierPath bezierPathWithRoundedRect:fillRect cornerRadius:radius];
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeZero, 8.0, ([EXTheme isLightTheme] ? [UIColor colorWithWhite:0.0 alpha:0.22] : [UIColor colorWithWhite:1.0 alpha:0.45]).CGColor);
    [[EXTheme textPrimary] setFill];
    [fill fill];
    CGContextRestoreGState(ctx);
}

@end

#pragma mark - EXAccountViewController

@interface EXAccountViewController ()
- (UIView *)ex_headerWithSymbol:(NSString *)symbol text:(NSString *)text trailing:(nullable UIView *)trailing;
- (EXPanelView *)ex_makeDiagnosticPanel;
- (void)ex_updateSyncNotice;
@end

@implementation EXAccountViewController {
    UIScrollView *_scrollView;
    UIView *_contentView;
    UIView *_column;
    UIStackView *_rootStack;
    NSLayoutConstraint *_columnWidthConstraint;
    NSInteger _columnMode;

    UIView *_topbar;
    EXStatusPillView *_statusPill;
    EXIconButton *_refreshButton;
    UIRefreshControl *_refreshControl;

    EXNoticeView *_warningNotice;
    NSString *_shownWarning;
    EXNoticeView *_syncNotice;

    UIStackView *_gridStack;
    EXPanelView *_licensePanel;
    EXPanelView *_activeFunctionPanel;
    EXPanelView *_devicePanel;
    EXPanelView *_compatPanel;
    EXPanelView *_diagnosticPanel;
    EXActionButton *_logoutButton;
    UIView *_footerView;

    // Licença
    EXLabel *_licenseKeyLabel;
    EXBadgeView *_licenseStatusBadge;
    EXLabel *_statLabel;
    EXLabel *_planSubLabel;
    EXLabel *_expiresDateLabel;
    EXLabel *_expiresTimeLabel;
    EXProgressBarView *_progressBar;
    EXLabel *_activatedMetaLabel;
    EXLabel *_percentMetaLabel;

    // Função ativa
    UIStackView *_activeBodyStack;

    // Dispositivo
    EXLabel *_deviceModelLabel;
    EXLabel *_deviceMachineLabel;
    EXLabel *_deviceIOSLabel;
    EXLabel *_deviceIOSBuildLabel;
    EXLabel *_deviceAppLabel;
    EXLabel *_deviceAppBuildLabel;

    // Compatibilidade
    EXBadgeView *_compatBadge;
    UIImageView *_compatIconView;
    EXRingSpinnerView *_compatSpinner;
    EXLabel *_compatTitleLabel;
    EXLabel *_compatSubLabel;
    EXLabel *_routeValueLabel;
    EXLabel *_routeDetailLabel;
    EXLabel *_iosMinValueLabel;
    EXLabel *_gameValueLabel;
    EXLabel *_gameDetailLabel;
    EXLabel *_targetValueLabel;
    EXLabel *_targetDetailLabel;
    EXLabel *_serverValueLabel;
    EXLabel *_serverDetailLabel;
    EXLabel *_compatFootLabel;
    EXActionButton *_carrierButton;
    EXActionButton *_copyDiagnosticButton;

    BOOL _refreshing;
    BOOL _loggingOut;
    BOOL _configuringAccess;
    // task-74: single "Acesso pronto" toast for the carrier path (guard).
    CFTimeInterval _lastAccessReadyToastAt;
    BOOL _probeRefreshScheduled;
    NSInteger _probeRefreshAttempts;
    // task-39: refresh once a second while the full-container backup is
    // scanning/copying so the footer shows "em andamento (x/y)" progress.
    BOOL _containerBackupRefreshScheduled;
    NSInteger _containerBackupRefreshAttempts;
}

- (instancetype)initWithNibName:(NSString *)nibName bundle:(NSBundle *)bundle
{
    self = [super initWithNibName:nibName bundle:bundle];
    if (self) {
        self.overrideUserInterfaceStyle = [EXTheme userInterfaceStyle];
        _columnMode = -1;
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIStatusBarStyle)preferredStatusBarStyle
{
    return [EXTheme statusBarStyle];
}

- (EXMainTabController *)ex_mainTab
{
    UIViewController *parent = self.parentViewController;
    if ([parent isKindOfClass:[EXMainTabController class]]) return (EXMainTabController *)parent;
    return nil;
}

#pragma mark - Lifecycle

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.view.opaque = NO;
    [self ex_buildInterface];

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self
               selector:@selector(ex_sessionDidChange:)
                   name:EXSessionDidChangeNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(ex_accessDidChange:)
                   name:EXAccessStateDidChangeNotification
                 object:nil];
    [self ex_reloadFromSession];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    _probeRefreshAttempts = 0;
    _containerBackupRefreshAttempts = 0;
    [self ex_reloadFromSession];
    if ([NSProcessInfo.processInfo.environment[@"EX_DEBUG_SCREEN"] isEqualToString:@"account-bottom"]) {
        [self ex_debugScrollToBottom];
    }
}

/// Simulator-only visual smoke helper (EX_DEBUG_SCREEN=account-bottom): the CI
/// harness cannot swipe, so scroll Conta to the bottom. Two passes (0.9 s and
/// 2.4 s) keep the footer in view if the background probe grows the diagnostic
/// text after the first scroll.
- (void)ex_debugScrollToBottom
{
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf ex_debugScrollToBottomNow];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf ex_debugScrollToBottomNow];
    });
}

- (void)ex_debugScrollToBottomNow
{
    if (self.view.window == nil) return;
    [self.view layoutIfNeeded];
    UIScrollView *scrollView = _scrollView;
    CGFloat maxY = scrollView.contentSize.height - CGRectGetHeight(scrollView.bounds) + scrollView.adjustedContentInset.bottom;
    if (maxY < 0.0) maxY = 0.0;
    [scrollView setContentOffset:CGPointMake(0.0, maxY) animated:NO];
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
    [self ex_arrangeGridForWidth:width];
}

#pragma mark - Building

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

    // Top bar.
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

    _statusPill = [[EXStatusPillView alloc] initWithText:@"INATIVA" dotFilled:NO];
    _refreshButton = [[EXIconButton alloc] initWithSymbol:@"arrow.clockwise" accessibilityLabel:@"Atualizar"];
    [_refreshButton addTarget:self action:@selector(ex_refreshButtonTapped) forControlEvents:UIControlEventTouchUpInside];

    _topbar = [[UIView alloc] initWithFrame:CGRectZero];
    _topbar.translatesAutoresizingMaskIntoConstraints = NO;
    _topbar.backgroundColor = [UIColor clearColor];
    UIStackView *topbarStack = [[UIStackView alloc] initWithArrangedSubviews:@[brand, spacer, _statusPill, _refreshButton]];
    topbarStack.axis = UILayoutConstraintAxisHorizontal;
    topbarStack.alignment = UIStackViewAlignmentCenter;
    topbarStack.spacing = 8.0;
    topbarStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_topbar addSubview:topbarStack];
    [NSLayoutConstraint activateConstraints:@[
        [_topbar.heightAnchor constraintEqualToConstant:44.0],
        [topbarStack.leadingAnchor constraintEqualToAnchor:_topbar.leadingAnchor],
        [topbarStack.trailingAnchor constraintEqualToAnchor:_topbar.trailingAnchor],
        [topbarStack.topAnchor constraintEqualToAnchor:_topbar.topAnchor],
        [topbarStack.bottomAnchor constraintEqualToAnchor:_topbar.bottomAnchor],
    ]];

    // Page head — mesma hierarquia do Início (task-73): eyebrow · display 31 · lead.
    EXEyebrowView *eyebrow = [[EXEyebrowView alloc] initWithText:@"CONTA" showsRule:YES];
    EXLabel *title = [[EXLabel alloc] initWithStyle:EXTextStyleDisplay];
    title.exBasePointSize = 31.0;
    title.numberOfLines = 0;
    title.lineBreakMode = NSLineBreakByWordWrapping;
    title.exLineSpacing = 1.0;
    [title applyText:@"Conta" color:[EXTheme textPrimary]];
    EXLabel *lead = [[EXLabel alloc] initWithStyle:EXTextStyleBody];
    lead.exBasePointSize = 13.5;
    lead.numberOfLines = 0;
    lead.lineBreakMode = NSLineBreakByWordWrapping;
    lead.exLineSpacing = 2.5;
    [lead applyText:@"Licença, dispositivo e rota de acesso em um só lugar." color:[EXTheme textSecondary]];
    UIStackView *pagehead = [[UIStackView alloc] initWithArrangedSubviews:@[eyebrow, title, lead]];
    pagehead.axis = UILayoutConstraintAxisVertical;
    pagehead.alignment = UIStackViewAlignmentFill;
    pagehead.spacing = 0.0;
    [pagehead setCustomSpacing:8.0 afterView:eyebrow];
    [pagehead setCustomSpacing:8.0 afterView:title];

    __weak typeof(self) weakSelf = self;
    _warningNotice = [[EXNoticeView alloc] initWithTone:EXNoticeToneAttention];
    _warningNotice.hidden = YES;
    _warningNotice.onAction = ^{
        [weakSelf ex_dismissWarning];
    };

    // task-78: inline "Atualizando dados…" strip shown while /me is in flight.
    _syncNotice = [[EXNoticeView alloc] initWithTone:EXNoticeToneNeutral];
    _syncNotice.hidden = YES;

    // Panels.
    _licensePanel = [self ex_makeLicensePanel];
    _activeFunctionPanel = [self ex_makeActiveFunctionPanel];
    _devicePanel = [self ex_makeDevicePanel];
    _compatPanel = [self ex_makeCompatPanel];
    _diagnosticPanel = [self ex_makeDiagnosticPanel];
    _logoutButton = [self ex_makeLogoutButton];
    _footerView = [self ex_makeFooterView];

    _gridStack = [[UIStackView alloc] init];
    _gridStack.translatesAutoresizingMaskIntoConstraints = NO;
    _gridStack.axis = UILayoutConstraintAxisVertical;
    _gridStack.alignment = UIStackViewAlignmentFill;
    _gridStack.spacing = 12.0;

    for (UIView *view in @[_topbar, pagehead, _warningNotice, _syncNotice, _gridStack]) [_rootStack addArrangedSubview:view];
    [_rootStack setCustomSpacing:12.0 afterView:_topbar];
    [_rootStack setCustomSpacing:16.0 afterView:pagehead];
    [_rootStack setCustomSpacing:12.0 afterView:_warningNotice];
    [_rootStack setCustomSpacing:12.0 afterView:_syncNotice];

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
        [_column.widthAnchor constraintLessThanOrEqualToConstant:EXContentMaxWidth],

        [_rootStack.leadingAnchor constraintEqualToAnchor:_column.leadingAnchor],
        [_rootStack.trailingAnchor constraintEqualToAnchor:_column.trailingAnchor],
        [_rootStack.topAnchor constraintEqualToAnchor:_column.topAnchor],
        [_rootStack.bottomAnchor constraintEqualToAnchor:_column.bottomAnchor],
    ]];
}



#pragma mark - Panel builders

/// task-78 — cabeçalho de cartão: ícone em tile 30 pt + rótulo mono + trailing.
- (UIView *)ex_headerWithSymbol:(NSString *)symbol text:(NSString *)text trailing:(nullable UIView *)trailing
{
    NSString *fallback = @"info.circle";
    if ([symbol isEqualToString:@"key"]) fallback = @"key.fill";
    else if ([symbol isEqualToString:@"checkmark.shield.fill"]) fallback = @"checkmark.shield";
    else if ([symbol isEqualToString:@"info.circle"]) fallback = @"info.circle.fill";
    else if ([symbol isEqualToString:@"iphone"]) fallback = @"iphone";
    UIView *iconBox = [[UIView alloc] initWithFrame:CGRectZero];
    iconBox.translatesAutoresizingMaskIntoConstraints = NO;
    iconBox.backgroundColor = [EXTheme inkWithAlpha:0.07];
    iconBox.layer.cornerRadius = 10.0;
    iconBox.layer.cornerCurve = kCACornerCurveContinuous;
    iconBox.layer.borderWidth = 1.0;
    iconBox.layer.borderColor = [EXTheme inkWithAlpha:0.13].CGColor;
    iconBox.userInteractionEnabled = NO;
    [iconBox.widthAnchor constraintEqualToConstant:30.0].active = YES;
    [iconBox.heightAnchor constraintEqualToConstant:30.0].active = YES;
    UIImageView *icon = [[UIImageView alloc] initWithFrame:CGRectZero];
    icon.image = [EXTheme symbolNamed:symbol fallback:fallback pointSize:15.0 weight:UIFontWeightMedium];
    icon.tintColor = [EXTheme inkWithAlpha:0.86];
    icon.contentMode = UIViewContentModeCenter;
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.isAccessibilityElement = NO;
    icon.accessibilityElementsHidden = YES;
    [iconBox addSubview:icon];
    [NSLayoutConstraint activateConstraints:@[
        [icon.centerXAnchor constraintEqualToAnchor:iconBox.centerXAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:iconBox.centerYAnchor],
    ]];
    EXLabel *label = [[EXLabel alloc] initWithStyle:EXTextStyleEyebrow];
    label.exBasePointSize = 10.0;
    label.exTracking = 1.6;
    label.exUppercaseText = YES;
    label.numberOfLines = 1;
    [label applyText:text color:[EXTheme textSecondary]];
    [label setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIView *spacer = [[UIView alloc] initWithFrame:CGRectZero];
    spacer.translatesAutoresizingMaskIntoConstraints = NO;
    [spacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    NSMutableArray<UIView *> *views = [NSMutableArray arrayWithCapacity:4];
    [views addObject:iconBox];
    [views addObject:label];
    [views addObject:spacer];
    if (trailing != nil) [views addObject:trailing];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:views];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 9.0;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    return row;
}



- (UIImageView *)ex_sectionIconNamed:(NSString *)symbolName
{
    NSString *fallback = @"circle";
    if ([symbolName isEqualToString:@"sparkles"]) fallback = @"star.fill";
    else if ([symbolName isEqualToString:@"iphone"]) fallback = @"rectangle.portrait";
    UIImageView *icon = [[UIImageView alloc] initWithFrame:CGRectZero];
    icon.image = [EXTheme symbolNamed:symbolName fallback:fallback pointSize:14.0 weight:UIFontWeightMedium];
    icon.tintColor = [EXTheme textTertiary];
    icon.contentMode = UIViewContentModeCenter;
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    [icon.widthAnchor constraintEqualToConstant:20.0].active = YES;
    [icon.heightAnchor constraintEqualToConstant:20.0].active = YES;
    return icon;
}

- (EXPanelView *)ex_makeLicensePanel
{
    _licenseStatusBadge = [[EXBadgeView alloc] initWithText:@"ATIVA" style:EXBadgeStyleSolid];
    UIView *header = [self ex_headerWithSymbol:@"key" text:@"LICENÇA" trailing:_licenseStatusBadge];

    _licenseKeyLabel = [[EXLabel alloc] initWithStyle:EXTextStyleMonoValue];
    _licenseKeyLabel.exBasePointSize = 20.0;
    _licenseKeyLabel.exTracking = 0.6;
    _licenseKeyLabel.exMaximumScale = 1.25;
    _licenseKeyLabel.numberOfLines = 1;
    _licenseKeyLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    _licenseKeyLabel.adjustsFontSizeToFitWidth = YES;
    _licenseKeyLabel.minimumScaleFactor = 0.65;
    _licenseKeyLabel.userInteractionEnabled = YES;
    [_licenseKeyLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [_licenseKeyLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    // Sighted users can tap the key itself; VoiceOver users have the adjacent
    // "Copiar key" button. The label stays static text so VoiceOver never
    // promises an activation it cannot perform.
    UITapGestureRecognizer *copyTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(ex_copyKey)];
    [_licenseKeyLabel addGestureRecognizer:copyTap];

    EXActionButton *copyButton = [[EXActionButton alloc] initWithTitle:@"Copiar" icon:nil style:EXActionButtonStylePrimary];
    copyButton.leadingIcon = [EXTheme symbolNamed:@"doc.on.doc" fallback:@"doc.on.doc" pointSize:13.0 weight:UIFontWeightSemibold];
    copyButton.compact = YES;
    copyButton.titlePointSize = 12.5;
    copyButton.titleTracking = 0.2;
    copyButton.accessibilityLabel = @"Copiar key";
    copyButton.accessibilityHint = @"Copia a key da licença para a área de transferência";
    [copyButton addTarget:self action:@selector(ex_copyKey) forControlEvents:UIControlEventTouchUpInside];
    [copyButton.heightAnchor constraintEqualToConstant:44.0].active = YES;
    [copyButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [copyButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *keyRow = [[UIStackView alloc] initWithArrangedSubviews:@[_licenseKeyLabel, copyButton]];
    keyRow.axis = UILayoutConstraintAxisHorizontal;
    keyRow.alignment = UIStackViewAlignmentCenter;
    keyRow.spacing = 8.0;
    keyRow.translatesAutoresizingMaskIntoConstraints = NO;

    EXSurfaceView *keySurface = [[EXSurfaceView alloc] initWithStyle:EXSurfaceStyleInset];
    keySurface.translatesAutoresizingMaskIntoConstraints = NO;
    [keySurface addSubview:keyRow];
    [NSLayoutConstraint activateConstraints:@[
        [keyRow.leadingAnchor constraintEqualToAnchor:keySurface.leadingAnchor constant:12.0],
        [keyRow.trailingAnchor constraintEqualToAnchor:keySurface.trailingAnchor constant:-12.0],
        [keyRow.topAnchor constraintEqualToAnchor:keySurface.topAnchor constant:9.0],
        [keyRow.bottomAnchor constraintEqualToAnchor:keySurface.bottomAnchor constant:-9.0],
    ]];

    EXLabel *keySub = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    keySub.exBasePointSize = 11.0;
    keySub.numberOfLines = 0;
    keySub.lineBreakMode = NSLineBreakByWordWrapping;
    [keySub applyText:@"Sua key do PROXY REMOTE · toque para copiar" color:[EXTheme textTertiary]];

    UIView *divider = [[UIView alloc] initWithFrame:CGRectZero];
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    divider.backgroundColor = [EXTheme inkWithAlpha:0.08];
    [divider.heightAnchor constraintEqualToConstant:1.0].active = YES;

    _statLabel = [[EXLabel alloc] initWithStyle:EXTextStyleMetric];
    _statLabel.exTracking = -0.3;
    _statLabel.numberOfLines = 0;
    _statLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _statLabel.textColor = [EXTheme textPrimary];
    _planSubLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    _planSubLabel.exBasePointSize = 11.5;
    _planSubLabel.numberOfLines = 0;
    _planSubLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _planSubLabel.textColor = [EXTheme textTertiary];
    UIStackView *remainingStack = [[UIStackView alloc] initWithArrangedSubviews:@[_statLabel, _planSubLabel]];
    remainingStack.axis = UILayoutConstraintAxisVertical;
    remainingStack.alignment = UIStackViewAlignmentFill;
    remainingStack.spacing = 4.0;
    [remainingStack setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [remainingStack setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    EXLabel *expiresCaption = [[EXLabel alloc] initWithStyle:EXTextStyleEyebrow];
    expiresCaption.exBasePointSize = 9.0;
    expiresCaption.exTracking = 1.2;
    expiresCaption.textAlignment = NSTextAlignmentRight;
    [expiresCaption applyText:@"VÁLIDA ATÉ" color:[EXTheme textTertiary]];
    _expiresDateLabel = [[EXLabel alloc] initWithStyle:EXTextStyleMonoValue];
    _expiresDateLabel.exBasePointSize = 12.5;
    _expiresDateLabel.exTracking = 0.2;
    _expiresDateLabel.textAlignment = NSTextAlignmentRight;
    _expiresDateLabel.numberOfLines = 1;
    _expiresDateLabel.textColor = [EXTheme textPrimary];
    _expiresTimeLabel = [[EXLabel alloc] initWithStyle:EXTextStyleMonoSmall];
    _expiresTimeLabel.exBasePointSize = 10.5;
    _expiresTimeLabel.exTracking = 0.2;
    _expiresTimeLabel.textAlignment = NSTextAlignmentRight;
    _expiresTimeLabel.numberOfLines = 1;
    _expiresTimeLabel.textColor = [EXTheme textTertiary];
    UIStackView *expiresStack = [[UIStackView alloc] initWithArrangedSubviews:@[expiresCaption, _expiresDateLabel, _expiresTimeLabel]];
    expiresStack.axis = UILayoutConstraintAxisVertical;
    expiresStack.alignment = UIStackViewAlignmentTrailing;
    expiresStack.spacing = 2.0;
    [expiresStack setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [expiresStack setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *mainRow = [[UIStackView alloc] initWithArrangedSubviews:@[remainingStack, expiresStack]];
    mainRow.axis = UILayoutConstraintAxisHorizontal;
    mainRow.alignment = UIStackViewAlignmentBottom;
    mainRow.spacing = 12.0;

    _progressBar = [[EXProgressBarView alloc] initWithFrame:CGRectZero];

    _activatedMetaLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    _activatedMetaLabel.exBasePointSize = 9.5;
    _activatedMetaLabel.numberOfLines = 0;
    _activatedMetaLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _activatedMetaLabel.textColor = [EXTheme textTertiary];
    _percentMetaLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    _percentMetaLabel.exBasePointSize = 9.5;
    _percentMetaLabel.textAlignment = NSTextAlignmentRight;
    _percentMetaLabel.textColor = [EXTheme textTertiary];
    [_percentMetaLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_percentMetaLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIView *metaSpacer = [[UIView alloc] initWithFrame:CGRectZero];
    metaSpacer.translatesAutoresizingMaskIntoConstraints = NO;
    [metaSpacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *metaRow = [[UIStackView alloc] initWithArrangedSubviews:@[_activatedMetaLabel, metaSpacer, _percentMetaLabel]];
    metaRow.axis = UILayoutConstraintAxisHorizontal;
    metaRow.alignment = UIStackViewAlignmentCenter;
    metaRow.spacing = 8.0;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[header, keySurface, keySub, divider, mainRow, _progressBar, metaRow]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 0.0;
    [stack setCustomSpacing:12.0 afterView:header];
    [stack setCustomSpacing:6.0 afterView:keySurface];
    [stack setCustomSpacing:12.0 afterView:keySub];
    [stack setCustomSpacing:14.0 afterView:divider];
    [stack setCustomSpacing:12.0 afterView:mainRow];
    [stack setCustomSpacing:8.0 afterView:_progressBar];
    return [[EXPanelView alloc] initWithStack:stack style:EXSurfaceStyleHero];
}



- (EXPanelView *)ex_makeActiveFunctionPanel
{
    UIView *header = [self ex_headerWithSymbol:@"sparkles" text:@"FUNÇÃO ATIVA" trailing:nil];
    _activeBodyStack = [[UIStackView alloc] init];
    _activeBodyStack.axis = UILayoutConstraintAxisVertical;
    _activeBodyStack.alignment = UIStackViewAlignmentFill;
    _activeBodyStack.spacing = 0.0;
    _activeBodyStack.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[header, _activeBodyStack]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 0.0;
    [stack setCustomSpacing:12.0 afterView:header];
    return [[EXPanelView alloc] initWithStack:stack];
}

- (EXPanelView *)ex_makeDevicePanel
{
    UIView *header = [self ex_headerWithSymbol:@"iphone" text:@"DISPOSITIVO" trailing:nil];

    _deviceModelLabel = EXMakeValue(@"—", 14.0, NO);
    _deviceMachineLabel = EXMakeValue(@"—", 13.0, YES);
    _deviceIOSLabel = EXMakeValue(@"—", 14.0, NO);
    _deviceIOSBuildLabel = EXMakeDetail(@"—");
    _deviceAppLabel = EXMakeValue(@"—", 14.0, NO);
    _deviceAppBuildLabel = EXMakeDetail(@"—");

    UIView *modelColumn = [self ex_deviceColumnWithKey:@"MODELO" value:_deviceModelLabel sub:nil];
    UIView *machineColumn = [self ex_deviceColumnWithKey:@"IDENTIFICADOR" value:_deviceMachineLabel sub:nil];
    UIView *iosColumn = [self ex_deviceColumnWithKey:@"IOS" value:_deviceIOSLabel sub:_deviceIOSBuildLabel];
    UIView *appColumn = [self ex_deviceColumnWithKey:@"APLICATIVO" value:_deviceAppLabel sub:_deviceAppBuildLabel];

    UIStackView *rowOne = [[UIStackView alloc] initWithArrangedSubviews:@[modelColumn, machineColumn]];
    rowOne.axis = UILayoutConstraintAxisHorizontal;
    rowOne.alignment = UIStackViewAlignmentFill;
    rowOne.distribution = UIStackViewDistributionFillEqually;
    rowOne.spacing = 6.0;
    UIStackView *rowTwo = [[UIStackView alloc] initWithArrangedSubviews:@[iosColumn, appColumn]];
    rowTwo.axis = UILayoutConstraintAxisHorizontal;
    rowTwo.alignment = UIStackViewAlignmentFill;
    rowTwo.distribution = UIStackViewDistributionFillEqually;
    rowTwo.spacing = 6.0;

    UIStackView *grid = [[UIStackView alloc] initWithArrangedSubviews:@[rowOne, rowTwo]];
    grid.axis = UILayoutConstraintAxisVertical;
    grid.alignment = UIStackViewAlignmentFill;
    grid.spacing = 6.0;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[header, grid]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 0.0;
    [stack setCustomSpacing:10.0 afterView:header];
    return [[EXPanelView alloc] initWithStack:stack];
}

- (UIView *)ex_deviceColumnWithKey:(NSString *)key value:(EXLabel *)value sub:(nullable EXLabel *)sub
{
    EXSurfaceView *tile = [[EXSurfaceView alloc] initWithStyle:EXSurfaceStyleInset];
    tile.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView *column = [[UIStackView alloc] init];
    column.axis = UILayoutConstraintAxisVertical;
    column.alignment = UIStackViewAlignmentFill;
    column.spacing = 4.0;
    column.translatesAutoresizingMaskIntoConstraints = NO;
    EXLabel *cap = [[EXLabel alloc] initWithStyle:EXTextStyleEyebrow];
    cap.exBasePointSize = 8.5;
    cap.exTracking = 1.15;
    cap.numberOfLines = 1;
    [cap applyText:key color:[EXTheme textTertiary]];
    [column addArrangedSubview:cap];
    [column addArrangedSubview:value];
    if (sub != nil) [column addArrangedSubview:sub];
    [tile addSubview:column];
    [NSLayoutConstraint activateConstraints:@[
        [column.leadingAnchor constraintEqualToAnchor:tile.leadingAnchor constant:11.0],
        [column.trailingAnchor constraintEqualToAnchor:tile.trailingAnchor constant:-11.0],
        [column.topAnchor constraintEqualToAnchor:tile.topAnchor constant:9.0],
        [column.bottomAnchor constraintEqualToAnchor:tile.bottomAnchor constant:-9.0],
    ]];
    return tile;
}





- (EXPanelView *)ex_makeCompatPanel
{
    _compatBadge = [[EXBadgeView alloc] initWithText:@"COMPATÍVEL" symbolName:@"checkmark" style:EXBadgeStyleOutline];
    UIView *header = [self ex_headerWithSymbol:@"checkmark.shield.fill" text:@"COMPATIBILIDADE" trailing:_compatBadge];

    UIView *iconCircle = [[UIView alloc] initWithFrame:CGRectZero];
    iconCircle.translatesAutoresizingMaskIntoConstraints = NO;
    iconCircle.backgroundColor = [EXTheme inkWithAlpha:0.05];
    iconCircle.layer.cornerRadius = 21.0;
    iconCircle.layer.cornerCurve = kCACornerCurveContinuous;
    iconCircle.layer.borderWidth = 1.0;
    iconCircle.layer.borderColor = [EXTheme inkWithAlpha:0.22].CGColor;
    iconCircle.userInteractionEnabled = NO;
    [iconCircle.widthAnchor constraintEqualToConstant:42.0].active = YES;
    [iconCircle.heightAnchor constraintEqualToConstant:42.0].active = YES;
    _compatIconView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _compatIconView.contentMode = UIViewContentModeScaleAspectFit;
    _compatIconView.tintColor = [EXTheme textPrimary];
    _compatIconView.translatesAutoresizingMaskIntoConstraints = NO;
    [iconCircle addSubview:_compatIconView];
    [NSLayoutConstraint activateConstraints:@[
        [_compatIconView.centerXAnchor constraintEqualToAnchor:iconCircle.centerXAnchor],
        [_compatIconView.centerYAnchor constraintEqualToAnchor:iconCircle.centerYAnchor],
        [_compatIconView.widthAnchor constraintEqualToConstant:20.0],
        [_compatIconView.heightAnchor constraintEqualToConstant:20.0],
    ]];
    // Spinner shown in the icon circle while the hotd0g probe is still running
    // (design §15.11): the VERIFICANDO state must look alive, not like an error.
    _compatSpinner = [[EXRingSpinnerView alloc] initWithDiameter:20.0 lineWidth:1.9];
    _compatSpinner.translatesAutoresizingMaskIntoConstraints = NO;
    _compatSpinner.userInteractionEnabled = NO;
    _compatSpinner.hidden = YES;
    [iconCircle addSubview:_compatSpinner];
    [NSLayoutConstraint activateConstraints:@[
        [_compatSpinner.centerXAnchor constraintEqualToAnchor:iconCircle.centerXAnchor],
        [_compatSpinner.centerYAnchor constraintEqualToAnchor:iconCircle.centerYAnchor],
        [_compatSpinner.widthAnchor constraintEqualToConstant:22.0],
        [_compatSpinner.heightAnchor constraintEqualToConstant:22.0],
    ]];

    _compatTitleLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCallout];
    _compatTitleLabel.exBasePointSize = 14.5;
    _compatTitleLabel.exTracking = 0.1;
    _compatTitleLabel.numberOfLines = 0;
    _compatTitleLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _compatTitleLabel.textColor = [EXTheme textPrimary];
    _compatSubLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    _compatSubLabel.exBasePointSize = 11.5;
    _compatSubLabel.numberOfLines = 0;
    _compatSubLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _compatSubLabel.exLineSpacing = 1.5;
    _compatSubLabel.textColor = [EXTheme textTertiary];

    UIStackView *leadText = [[UIStackView alloc] initWithArrangedSubviews:@[_compatTitleLabel, _compatSubLabel]];
    leadText.axis = UILayoutConstraintAxisVertical;
    leadText.alignment = UIStackViewAlignmentFill;
    leadText.spacing = 2.0;
    [leadText setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *leadRow = [[UIStackView alloc] initWithArrangedSubviews:@[iconCircle, leadText]];
    leadRow.axis = UILayoutConstraintAxisHorizontal;
    leadRow.alignment = UIStackViewAlignmentCenter;
    leadRow.spacing = 11.0;

    _routeValueLabel = [self ex_kvValueLabel];
    _routeDetailLabel = [self ex_kvDetailLabel];
    _iosMinValueLabel = [self ex_kvValueLabel];
    _gameValueLabel = [self ex_kvValueLabel];
    _gameDetailLabel = [self ex_kvDetailLabel];
    _targetValueLabel = [self ex_kvValueLabel];
    _targetDetailLabel = [self ex_kvDetailLabel];
    _serverValueLabel = [self ex_kvValueLabel];
    _serverDetailLabel = [self ex_kvDetailLabel];

    UIView *routeRow = [self ex_infoRowWithKey:@"Rota de acesso" value:_routeValueLabel detail:_routeDetailLabel];
    UIView *iosMinRow = [self ex_infoRowWithKey:@"iOS mínimo" value:_iosMinValueLabel detail:nil];
    UIView *gameRow = [self ex_infoRowWithKey:@"Jogo" value:_gameValueLabel detail:_gameDetailLabel];
    UIView *targetRow = [self ex_infoRowWithKey:@"Alvo" value:_targetValueLabel detail:_targetDetailLabel];
    UIView *serverRow = [self ex_infoRowWithKey:@"Servidor" value:_serverValueLabel detail:_serverDetailLabel];

    UIStackView *rows = [[UIStackView alloc] initWithArrangedSubviews:@[routeRow, iosMinRow, gameRow, targetRow, serverRow]];
    rows.axis = UILayoutConstraintAxisVertical;
    rows.alignment = UIStackViewAlignmentFill;
    rows.spacing = 0.0;

    // hotd0g onboarding (task-34): highlighted action shown when the iOS 18+
    // route needs a carrier folder (or the access is pending/failed on hotd0g).
    _carrierButton = [[EXActionButton alloc] initWithTitle:@"Configurar acesso hotd0g"
                                                       icon:[EXTheme symbolNamed:@"folder" fallback:@"folder.fill" pointSize:15.0 weight:UIFontWeightSemibold]
                                                      style:EXActionButtonStylePrimary];
    _carrierButton.loadingTitle = @"Abrindo…";
    _carrierButton.hidden = YES;
    _carrierButton.titlePointSize = 15.0;
    [_carrierButton addTarget:self action:@selector(ex_carrierButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [_carrierButton.heightAnchor constraintEqualToConstant:52.0].active = YES;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[header, leadRow, _carrierButton, rows]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 0.0;
    [stack setCustomSpacing:13.0 afterView:header];
    [stack setCustomSpacing:12.0 afterView:leadRow];
    [stack setCustomSpacing:12.0 afterView:_carrierButton];
    return [[EXPanelView alloc] initWithStack:stack];
}

/// task-78 — "Diagnóstico": o rodapé técnico saiu da Compatibilidade e ganhou
/// um cartão próprio (texto mono em caixa inset + "Copiar diagnóstico").
/// Continua somente leitura e recebe exatamente o mesmo `_compatFootLabel`
/// (diagnóstico worse_query/kernel/hotd0g/bad_query/backup/write/Produto).
- (EXPanelView *)ex_makeDiagnosticPanel
{
    UIView *header = [self ex_headerWithSymbol:@"info.circle" text:@"DIAGNÓSTICO" trailing:nil];

    _compatFootLabel = [[EXLabel alloc] initWithStyle:EXTextStyleMonoSmall];
    _compatFootLabel.exBasePointSize = 9.5;
    _compatFootLabel.exTracking = 0.3;
    _compatFootLabel.numberOfLines = 0;
    _compatFootLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _compatFootLabel.textColor = [EXTheme inkWithAlpha:0.58];
    _compatFootLabel.translatesAutoresizingMaskIntoConstraints = NO;

    EXSurfaceView *diagBox = [[EXSurfaceView alloc] initWithStyle:EXSurfaceStyleInset];
    diagBox.translatesAutoresizingMaskIntoConstraints = NO;
    [diagBox addSubview:_compatFootLabel];
    [NSLayoutConstraint activateConstraints:@[
        [_compatFootLabel.leadingAnchor constraintEqualToAnchor:diagBox.leadingAnchor constant:12.0],
        [_compatFootLabel.trailingAnchor constraintEqualToAnchor:diagBox.trailingAnchor constant:-12.0],
        [_compatFootLabel.topAnchor constraintEqualToAnchor:diagBox.topAnchor constant:10.0],
        [_compatFootLabel.bottomAnchor constraintEqualToAnchor:diagBox.bottomAnchor constant:-10.0],
    ]];

    _copyDiagnosticButton = [[EXActionButton alloc] initWithTitle:@"Copiar diagnóstico"
                                                              icon:[EXTheme symbolNamed:@"doc.on.doc" fallback:@"doc.on.doc" pointSize:14.0 weight:UIFontWeightSemibold]
                                                             style:EXActionButtonStyleOutline];
    _copyDiagnosticButton.compact = YES;
    _copyDiagnosticButton.titlePointSize = 12.5;
    _copyDiagnosticButton.titleTracking = 0.2;
    [_copyDiagnosticButton addTarget:self action:@selector(ex_copyDiagnosticTapped) forControlEvents:UIControlEventTouchUpInside];
    UIView *copySpacer = [[UIView alloc] initWithFrame:CGRectZero];
    copySpacer.translatesAutoresizingMaskIntoConstraints = NO;
    [copySpacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *copyRow = [[UIStackView alloc] initWithArrangedSubviews:@[_copyDiagnosticButton, copySpacer]];
    copyRow.axis = UILayoutConstraintAxisHorizontal;
    copyRow.alignment = UIStackViewAlignmentCenter;
    copyRow.spacing = 8.0;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[header, diagBox, copyRow]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 0.0;
    [stack setCustomSpacing:10.0 afterView:header];
    [stack setCustomSpacing:10.0 afterView:diagBox];
    return [[EXPanelView alloc] initWithStack:stack];
}



- (EXLabel *)ex_kvValueLabel
{
    EXLabel *label = [[EXLabel alloc] initWithStyle:EXTextStyleCallout];
    label.exBasePointSize = 12.5;
    label.exTracking = 0.1;
    label.numberOfLines = 0;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    label.textAlignment = NSTextAlignmentRight;
    label.textColor = [EXTheme textPrimary];
    return label;
}

- (EXLabel *)ex_kvDetailLabel
{
    EXLabel *label = [[EXLabel alloc] initWithStyle:EXTextStyleMonoSmall];
    label.exBasePointSize = 9.5;
    label.exTracking = 0.2;
    label.numberOfLines = 0;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    label.textAlignment = NSTextAlignmentRight;
    label.textColor = [EXTheme textTertiary];
    return label;
}

- (UIView *)ex_infoRowWithKey:(NSString *)key value:(EXLabel *)valueLabel detail:(nullable EXLabel *)detailLabel
{
    UIView *container = [[UIView alloc] initWithFrame:CGRectZero];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    container.backgroundColor = [UIColor clearColor];

    UIView *line = [[UIView alloc] initWithFrame:CGRectZero];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    line.backgroundColor = [EXTheme inkWithAlpha:0.06];
    [container addSubview:line];

    EXLabel *keyLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    keyLabel.exBasePointSize = 11.0;
    keyLabel.exTracking = 0.2;
    keyLabel.numberOfLines = 0;
    keyLabel.lineBreakMode = NSLineBreakByWordWrapping;
    keyLabel.textColor = [EXTheme textTertiary];
    [keyLabel applyText:key color:[EXTheme textTertiary]];
    [keyLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *valueStack = [[UIStackView alloc] init];
    valueStack.axis = UILayoutConstraintAxisVertical;
    valueStack.alignment = UIStackViewAlignmentTrailing;
    valueStack.spacing = 1.0;
    [valueStack addArrangedSubview:valueLabel];
    if (detailLabel != nil) [valueStack addArrangedSubview:detailLabel];
    [valueStack setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [valueStack setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIView *spacer = [[UIView alloc] initWithFrame:CGRectZero];
    spacer.translatesAutoresizingMaskIntoConstraints = NO;
    [spacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[keyLabel, spacer, valueStack]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 10.0;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:row];

    [NSLayoutConstraint activateConstraints:@[
        [line.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [line.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [line.topAnchor constraintEqualToAnchor:container.topAnchor],
        [line.heightAnchor constraintEqualToConstant:1.0],
        [row.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:container.topAnchor constant:7.0],
        [row.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-7.0],
    ]];
    return container;
}

- (EXActionButton *)ex_makeLogoutButton
{
    EXActionButton *button = [[EXActionButton alloc] initWithTitle:@"Sair"
                                                             icon:[EXTheme symbolNamed:@"power" fallback:@"arrow.right" pointSize:17.0 weight:UIFontWeightSemibold]
                                                            style:EXActionButtonStyleSecondary];
    button.titlePointSize = 15.5;
    button.titleTracking = 0.2;
    button.accessibilityLabel = @"Sair da conta";
    [button addTarget:self action:@selector(ex_logoutTapped) forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintEqualToConstant:52.0].active = YES;
    return button;
}

- (UIView *)ex_makeFooterView
{
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    NSString *version = [info[@"CFBundleShortVersionString"] isKindOfClass:[NSString class]] ? info[@"CFBundleShortVersionString"] : @"1.2.9";
    NSString *build = [info[@"CFBundleVersion"] isKindOfClass:[NSString class]] ? info[@"CFBundleVersion"] : @"24";

    EXLabel *lineOne = [[EXLabel alloc] initWithStyle:EXTextStyleMonoSmall];
    lineOne.exBasePointSize = 9.5;
    lineOne.exTracking = 0.9;
    lineOne.exUppercaseText = YES;
    lineOne.textAlignment = NSTextAlignmentCenter;
    lineOne.numberOfLines = 0;
    lineOne.lineBreakMode = NSLineBreakByWordWrapping;
    [lineOne applyText:[NSString stringWithFormat:@"EXTERNAL IOS %@ (%@) · Motor WQ Files · GPL-3.0", version, build]
        color:[EXTheme inkWithAlpha:0.50]];

    UIView *secureRow = [[UIView alloc] initWithFrame:CGRectZero];
    secureRow.translatesAutoresizingMaskIntoConstraints = NO;
    secureRow.backgroundColor = [UIColor clearColor];
    UIImageView *lock = [[UIImageView alloc] initWithFrame:CGRectZero];
    lock.image = [EXTheme symbolNamed:@"lock.fill" fallback:@"lock" pointSize:10.0 weight:UIFontWeightSemibold];
    lock.tintColor = [EXTheme textTertiary];
    lock.contentMode = UIViewContentModeCenter;
    lock.translatesAutoresizingMaskIntoConstraints = NO;
    [lock.widthAnchor constraintEqualToConstant:12.0].active = YES;
    [lock.heightAnchor constraintEqualToConstant:12.0].active = YES;
    EXLabel *secure = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    secure.exBasePointSize = 11.0;
    secure.numberOfLines = 0;
    secure.lineBreakMode = NSLineBreakByWordWrapping;
    secure.textAlignment = NSTextAlignmentCenter;
    [secure applyText:@"Token e key protegidos no Keychain" color:[EXTheme textTertiary]];
    UIStackView *secureStack = [[UIStackView alloc] initWithArrangedSubviews:@[lock, secure]];
    secureStack.axis = UILayoutConstraintAxisHorizontal;
    secureStack.alignment = UIStackViewAlignmentCenter;
    secureStack.spacing = 5.0;
    secureStack.translatesAutoresizingMaskIntoConstraints = NO;
    [secureRow addSubview:secureStack];
    [NSLayoutConstraint activateConstraints:@[
        [secureStack.centerXAnchor constraintEqualToAnchor:secureRow.centerXAnchor],
        [secureStack.topAnchor constraintEqualToAnchor:secureRow.topAnchor],
        [secureStack.bottomAnchor constraintEqualToAnchor:secureRow.bottomAnchor],
        [secureStack.leadingAnchor constraintGreaterThanOrEqualToAnchor:secureRow.leadingAnchor],
        [secureStack.trailingAnchor constraintLessThanOrEqualToAnchor:secureRow.trailingAnchor],
    ]];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[lineOne, secureRow]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 5.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *container = [[UIView alloc] initWithFrame:CGRectZero];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    container.backgroundColor = [UIColor clearColor];
    [container addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:container.centerXAnchor],
        [stack.topAnchor constraintEqualToAnchor:container.topAnchor constant:4.0],
        [stack.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:container.leadingAnchor],
        [stack.trailingAnchor constraintLessThanOrEqualToAnchor:container.trailingAnchor],
    ]];
    return container;
}

#pragma mark - Grid (iPhone 1 column / iPad 2 columns)

- (void)ex_arrangeGridForWidth:(CGFloat)width
{
    NSInteger desired = width >= 700.0 ? 2 : 1;
    if (_columnMode == desired && _gridStack.arrangedSubviews.count > 0) return;
    _columnMode = desired;

    for (UIView *view in [_gridStack.arrangedSubviews copy]) {
        [_gridStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    NSArray<UIView *> *all = @[_licensePanel, _activeFunctionPanel, _devicePanel, _compatPanel,
                               _diagnosticPanel, _logoutButton, _footerView];
    for (UIView *view in all) [view removeFromSuperview];

    _gridStack.axis = UILayoutConstraintAxisVertical;
    _gridStack.alignment = UIStackViewAlignmentFill;
    _gridStack.distribution = UIStackViewDistributionFill;
    _gridStack.spacing = 12.0;

    if (desired == 1) {
        for (UIView *view in all) [_gridStack addArrangedSubview:view];
        [_gridStack setCustomSpacing:14.0 afterView:_diagnosticPanel];
        [_gridStack setCustomSpacing:12.0 afterView:_logoutButton];
        return;
    }

    // iPad (>= 700 pt): licença hero + compatibilidade à esquerda; função ativa,
    // dispositivo e diagnóstico à direita; Sair e rodapé em largura total.
    UIStackView *left = [[UIStackView alloc] initWithArrangedSubviews:@[_licensePanel, _compatPanel]];
    left.axis = UILayoutConstraintAxisVertical;
    left.alignment = UIStackViewAlignmentFill;
    left.spacing = 14.0;
    UIStackView *right = [[UIStackView alloc] initWithArrangedSubviews:@[_activeFunctionPanel, _devicePanel, _diagnosticPanel]];
    right.axis = UILayoutConstraintAxisVertical;
    right.alignment = UIStackViewAlignmentFill;
    right.spacing = 14.0;
    UIStackView *columns = [[UIStackView alloc] initWithArrangedSubviews:@[left, right]];
    columns.axis = UILayoutConstraintAxisHorizontal;
    columns.alignment = UIStackViewAlignmentTop;
    columns.distribution = UIStackViewDistributionFillEqually;
    columns.spacing = 14.0;
    [_gridStack addArrangedSubview:columns];
    [_gridStack setCustomSpacing:14.0 afterView:columns];
    [_gridStack addArrangedSubview:_logoutButton];
    [_gridStack setCustomSpacing:12.0 afterView:_logoutButton];
    [_gridStack addArrangedSubview:_footerView];
}



#pragma mark - Notifications

- (void)ex_sessionDidChange:(NSNotification *)__unused notification
{
    [self ex_reloadFromSession];
}

- (void)ex_accessDidChange:(NSNotification *)__unused notification
{
    [self ex_reloadFromSession];
}

#pragma mark - Warning

- (void)ex_updateWarning
{
    EXSession *session = [EXSession sharedSession];
    // task-44: kernel failure/timeout warnings carry raw diagnostics ("...reinicie-o");
    // map them to the short friendly fallback copy for the UI (raw detail stays
    // in the kernel diagnostic footer / logs).
    NSString *warning = EXAccessUserFacingWarning(session.warningMessage);
    if (warning.length == 0) {
        _warningNotice.hidden = YES;
        _shownWarning = nil;
        return;
    }
    BOOL changed = ![_shownWarning isEqualToString:warning];
    _shownWarning = [warning copy];
    if (changed || _warningNotice.hidden) {
        [_warningNotice configureWithSymbol:@"exclamationmark.triangle.fill"
                                      title:@"Aviso"
                                    message:warning
                                actionTitle:@"Dispensar"];
    }
    _warningNotice.hidden = NO;
    // task-78: o aviso entra com um fade curto; Reduce Motion mostra direto.
    if (changed || _warningNotice.alpha < 1.0) {
        if (UIAccessibilityIsReduceMotionEnabled()) {
            _warningNotice.alpha = 1.0;
        } else {
            _warningNotice.alpha = 0.0;
            [UIView animateWithDuration:0.22
                                  delay:0.0
                                options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                             animations:^{
                self->_warningNotice.alpha = 1.0;
            } completion:nil];
        }
    }
    if (changed) [EXTheme announce:[@"Aviso: " stringByAppendingString:warning]];
}

- (void)ex_dismissWarning
{
    [[EXSession sharedSession] clearWarningMessage];
}

#pragma mark - Reload

- (void)ex_reloadFromSession
{
    if (!self.isViewLoaded) return;
    EXSession *session = [EXSession sharedSession];

    // Top-bar pill = licence status (ATIVA / PENDENTE / EXPIRADA / REVOGADA).
    EXKeyInfo *keyInfo = session.keyInfo;
    NSString *statusText = keyInfo.statusText.length > 0 ? keyInfo.statusText : @"—";
    [_statusPill setText:statusText dotFilled:(keyInfo != nil && keyInfo.isActive)];

    [self ex_updateWarning];
    [self ex_applyLicense:session];
    [self ex_rebuildActiveFunctionRow:session];
    [self ex_applyDeviceAndCompatibility:session];

    _refreshButton.loading = _refreshing;
    _refreshButton.enabled = !(_refreshing || _loggingOut || session.isBusy);
    _logoutButton.loading = _loggingOut;
    _logoutButton.enabled = session.isAuthenticated && !session.isBusy && !_loggingOut && !_refreshing;
    _refreshControl.enabled = !(_loggingOut);
    [self ex_updateSyncNotice];
}

/// task-78 — estado de loading inline: faixa neutra com spinner enquanto o /me
/// está em andamento (o botão de refresh também gira; nada de bloquear a tela).
- (void)ex_updateSyncNotice
{
    if (_refreshing) {
        _syncNotice.hidden = NO;
        [_syncNotice setSpinning:YES title:@"Atualizando dados…" message:@"Buscando o estado mais recente da sua conta."];
    } else {
        _syncNotice.hidden = YES;
    }
}

- (void)ex_applyLicense:(EXSession *)session
{
    EXKeyInfo *key = session.keyInfo;
    NSString *keyString = key.key.length > 0 ? key.key : @"—";
    _licenseKeyLabel.exPlainText = keyString;
    _licenseKeyLabel.accessibilityLabel = [NSString stringWithFormat:@"Key %@", keyString];

    if (key == nil) {
        [_licenseStatusBadge setText:@"—" symbolName:nil style:EXBadgeStyleMuted spinning:NO];
    } else if (key.isActive) {
        [_licenseStatusBadge setText:key.statusText symbolName:@"circle.fill" style:EXBadgeStyleSolid spinning:NO];
    } else if (key.isPending) {
        [_licenseStatusBadge setText:key.statusText symbolName:nil style:EXBadgeStyleOutline spinning:NO];
    } else {
        [_licenseStatusBadge setText:key.statusText symbolName:nil style:EXBadgeStyleMuted spinning:NO];
    }

    _statLabel.exPlainText = key != nil && key.remainingText.length > 0 ? key.remainingText : @"—";

    if (key != nil) {
        NSString *plan = key.days == 1 ? @"Plano de 1 dia" : [NSString stringWithFormat:@"Plano de %ld dias", (long)MAX(0, key.days)];
        if (key.activatedAt != nil) {
            plan = [plan stringByAppendingFormat:@" · ativada em %@", EXFormatDate(key.activatedAt, @"dd/MM/yyyy")];
        }
        _planSubLabel.exPlainText = plan;
    } else {
        _planSubLabel.exPlainText = @"—";
    }

    if (key != nil && key.expiresAt != nil) {
        _expiresDateLabel.exPlainText = EXFormatDate(key.expiresAt, @"dd/MM/yyyy");
        _expiresTimeLabel.exPlainText = EXFormatDate(key.expiresAt, @"HH:mm");
        _expiresTimeLabel.hidden = NO;
    } else {
        _expiresDateLabel.exPlainText = @"—";
        _expiresTimeLabel.exPlainText = @"";
        _expiresTimeLabel.hidden = YES;
    }

    double fraction = 0.0;
    NSInteger percent = 0;
    if (key != nil && key.days > 0) {
        double total = (double)key.days * 86400.0;
        double remaining = MAX(0.0, (double)key.remainingSeconds);
        fraction = MAX(0.0, MIN(1.0, remaining / total));
        percent = (NSInteger)llround(fraction * 100.0);
        percent = MAX(0, MIN(100, percent));
    }
    _progressBar.progress = (CGFloat)fraction;
    _progressBar.valueText = key != nil ? [NSString stringWithFormat:@"%ld%% restante", (long)percent] : @"—";

    NSString *activated = @"Ativada em —";
    if (key != nil && key.activatedAt != nil) {
        activated = [NSString stringWithFormat:@"Ativada em %@ · %@",
                     EXFormatDate(key.activatedAt, @"dd/MM/yyyy"),
                     EXFormatDate(key.activatedAt, @"HH:mm")];
    }
    _activatedMetaLabel.exPlainText = activated;
    _percentMetaLabel.exPlainText = key != nil ? [NSString stringWithFormat:@"%ld%% restante", (long)percent] : @"—";
}

- (void)ex_rebuildActiveFunctionRow:(EXSession *)session
{
    for (UIView *view in [_activeBodyStack.arrangedSubviews copy]) {
        [_activeBodyStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }

    // task-90: até 2 funções ativas (1 HS + HOLOGRAMA ARMAS). Deriva de
    // isFunctionActive:/activeFunctionIDs — o activeFunctionID legado contém
    // só o slot HS (nil quando só HOLOGRAMA está ativo).
    NSMutableArray<EXFunctionInfo *> *activeFunctions = [NSMutableArray array];
    for (EXFunctionInfo *candidate in session.functions) {
        if (candidate.identifier.length > 0 && [session isFunctionActive:candidate.identifier]) {
            [activeFunctions addObject:candidate];
        }
    }
    if (activeFunctions.count == 0 && session.activeFunctionID.length > 0) {
        EXFunctionInfo *legacy = [session functionWithIdentifier:session.activeFunctionID];
        if (legacy != nil) [activeFunctions addObject:legacy];
    }
    NSUInteger activeCount = activeFunctions.count;

    UIStackView *row = [[UIStackView alloc] init];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12.0;
    row.translatesAutoresizingMaskIntoConstraints = NO;

    EXLabel *nameLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCardTitle];
    nameLabel.exBasePointSize = (activeCount >= 2) ? 16.5 : 18.0;
    nameLabel.numberOfLines = 0;
    nameLabel.lineBreakMode = NSLineBreakByWordWrapping;
    nameLabel.textColor = [EXTheme textPrimary];
    EXLabel *subLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    subLabel.exBasePointSize = 11.5;
    subLabel.numberOfLines = 0;
    subLabel.lineBreakMode = NSLineBreakByWordWrapping;
    subLabel.textColor = [EXTheme textTertiary];

    if (activeCount > 0) {
        if (activeCount == 1) {
            EXFunctionInfo *function = activeFunctions.firstObject;
            EXFunctionIconTileView *tile = [[EXFunctionIconTileView alloc] initWithFunctionIdentifier:function.identifier
                                                                                              iconName:function.icon
                                                                                                  size:52.0];
            tile.tileStyle = EXFunctionIconTileStyleActive;
            [row addArrangedSubview:tile];
        } else {
            // Dual: dois tiles de 52 pt sobrepostos (HS + HOLOGRAMA) — os dois
            // glifos ficam visíveis sem roubar a largura do nome.
            UIView *tilesWrap = [[UIView alloc] initWithFrame:CGRectZero];
            tilesWrap.translatesAutoresizingMaskIntoConstraints = NO;
            tilesWrap.backgroundColor = [UIColor clearColor];
            tilesWrap.isAccessibilityElement = NO;
            CGFloat overlap = 22.0;
            CGFloat wrapWidth = 52.0 + overlap * (CGFloat)(activeCount - 1);
            [tilesWrap.widthAnchor constraintEqualToConstant:wrapWidth].active = YES;
            [tilesWrap.heightAnchor constraintEqualToConstant:52.0].active = YES;
            EXFunctionIconTileView *previous = nil;
            for (EXFunctionInfo *function in activeFunctions) {
                EXFunctionIconTileView *tile = [[EXFunctionIconTileView alloc] initWithFunctionIdentifier:function.identifier
                                                                                                  iconName:function.icon
                                                                                                      size:52.0];
                tile.tileStyle = EXFunctionIconTileStyleActive;
                [tilesWrap addSubview:tile];
                if (previous == nil) {
                    [NSLayoutConstraint activateConstraints:@[
                        [tile.leadingAnchor constraintEqualToAnchor:tilesWrap.leadingAnchor],
                        [tile.topAnchor constraintEqualToAnchor:tilesWrap.topAnchor],
                    ]];
                } else {
                    [NSLayoutConstraint activateConstraints:@[
                        [tile.leadingAnchor constraintEqualToAnchor:previous.leadingAnchor constant:overlap],
                        [tile.topAnchor constraintEqualToAnchor:tilesWrap.topAnchor],
                    ]];
                }
                previous = tile;
            }
            [row addArrangedSubview:tilesWrap];
        }

        NSMutableArray<NSString *> *names = [NSMutableArray array];
        for (EXFunctionInfo *function in activeFunctions) {
            [names addObject:(function.name.length > 0 ? function.name : (function.identifier ?: @"—"))];
        }
        nameLabel.exPlainText = [names componentsJoinedByString:@" + "];
        nameLabel.accessibilityLabel = (activeCount >= 2)
            ? [NSString stringWithFormat:@"Funções ativas: %@", [names componentsJoinedByString:@" + "]]
            : [names componentsJoinedByString:@" + "];

        if (activeCount == 1) {
            EXFunctionInfo *function = activeFunctions.firstObject;
            NSString *sub = nil;
            if (function.available) {
                sub = @"Injetada";
                if (function.asset.gameVersion.length > 0) {
                    sub = [sub stringByAppendingFormat:@" · asset v%@", function.asset.gameVersion];
                }
            } else {
                NSString *reason = function.blockedReasonText.length > 0 ? function.blockedReasonText : function.stateText;
                sub = reason.length > 0 ? [@"Ativa · " stringByAppendingString:reason] : @"Ativa no servidor";
            }
            subLabel.exPlainText = sub;
        } else {
            // Dual: resumo coerente (nomes já estão no nameLabel).
            NSString *countText = (activeCount == 2)
                ? @"2 funções ativas"
                : [NSString stringWithFormat:@"%lu funções ativas", (unsigned long)activeCount];
            NSInteger blockedCount = 0;
            NSString *firstReason = nil;
            for (EXFunctionInfo *function in activeFunctions) {
                if (function.available) continue;
                blockedCount += 1;
                if (firstReason == nil) {
                    firstReason = function.blockedReasonText.length > 0 ? function.blockedReasonText : function.stateText;
                }
            }
            NSString *detail = firstReason.length > 0 ? firstReason : @"Injetadas";
            subLabel.exPlainText = [NSString stringWithFormat:@"%@ · %@", countText, detail];
            if (blockedCount == 0) subLabel.exPlainText = [countText stringByAppendingString:@" · Injetadas"];
        }
    } else {
        EXSurfaceView *placeholder = [[EXSurfaceView alloc] initWithStyle:EXSurfaceStyleInset];
        placeholder.translatesAutoresizingMaskIntoConstraints = NO;
        [placeholder.widthAnchor constraintEqualToConstant:52.0].active = YES;
        [placeholder.heightAnchor constraintEqualToConstant:52.0].active = YES;
        placeholder.userInteractionEnabled = NO;
        placeholder.isAccessibilityElement = NO;
        placeholder.accessibilityElementsHidden = YES;
        UIImageView *plus = [[UIImageView alloc] initWithFrame:CGRectZero];
        plus.image = [EXTheme symbolNamed:@"plus" fallback:@"plus" pointSize:18.0 weight:UIFontWeightMedium];
        plus.tintColor = [EXTheme textTertiary];
        plus.contentMode = UIViewContentModeCenter;
        plus.translatesAutoresizingMaskIntoConstraints = NO;
        plus.isAccessibilityElement = NO;
        [placeholder addSubview:plus];
        [NSLayoutConstraint activateConstraints:@[
            [plus.centerXAnchor constraintEqualToAnchor:placeholder.centerXAnchor],
            [plus.centerYAnchor constraintEqualToAnchor:placeholder.centerYAnchor],
        ]];
        [row addArrangedSubview:placeholder];
        nameLabel.exPlainText = @"Nenhuma função ativa";
        subLabel.exPlainText = @"Escolha uma função na aba Início.";
    }

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[nameLabel, subLabel]];
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.alignment = UIStackViewAlignmentFill;
    textStack.spacing = 2.0;
    [textStack setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [textStack setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [row addArrangedSubview:textStack];

    EXActionButton *button = [[EXActionButton alloc] initWithTitle:(activeCount > 0 ? @"Trocar" : @"Escolher")
                                                             icon:nil
                                                            style:EXActionButtonStyleOutline];
    button.compact = YES;
    button.titlePointSize = 13.0;
    button.titleTracking = 0.2;
    button.trailingIcon = [EXTheme symbolNamed:@"chevron.right" fallback:@"arrow.right" pointSize:11.0 weight:UIFontWeightSemibold];
    [button addTarget:self action:@selector(ex_goHomeTapped) forControlEvents:UIControlEventTouchUpInside];
    [button setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [button setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [button setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [row addArrangedSubview:button];

    [_activeBodyStack addArrangedSubview:row];
}





- (void)ex_applyDeviceAndCompatibility:(EXSession *)session
{
    EXDeviceInfo *device = session.deviceInfo;
    EXAppConfig *config = session.config;
    // The route/carrier probe runs in the background and may finish after the
    // session snapshot; currentDevice() returns the freshest cached snapshot.
    EXDeviceInfo *live = [EXDeviceInfo currentDevice];
    if (live != nil) device = live;

    _deviceModelLabel.exPlainText = device.modelName.length > 0 ? device.modelName : @"—";
    _deviceMachineLabel.exPlainText = device.machine.length > 0 ? device.machine : @"—";
    _deviceIOSLabel.exPlainText = device.osVersion.length > 0 ? device.osVersion : @"—";
    _deviceIOSBuildLabel.exPlainText = [NSString stringWithFormat:@"build %@", device.osBuild.length > 0 ? device.osBuild : @"—"];
    _deviceAppLabel.exPlainText = device.appVersion.length > 0 ? device.appVersion : @"—";
    _deviceAppBuildLabel.exPlainText = [NSString stringWithFormat:@"build %@", device.appBuild.length > 0 ? device.appBuild : @"—"];

    BOOL iosOK = device.iosSupported;
    BOOL routeKnown = device.route.length > 0 && ![device.route isEqualToString:@"unknown"];
    BOOL hotdogRoute = [device.route isEqualToString:@"hotd0g"];
    BOOL kernelRoute = [device.route isEqualToString:@"kernel"];
    BOOL badQueryRoute = [device.route isEqualToString:@"bad_query"];
    // In the simulator NeedsKernel mock the route can still be hotd0g: treat the
    // state itself as kernel mode so ROTA/diagnostics stay coherent.
    BOOL kernelMode = kernelRoute || session.accessState == EXAccessStateNeedsKernel;
    BOOL carrierNeed = session.needsCarrierSetup || device.carrierRequired ||
                       (!device.hotdogHasCarrier && [EXDeviceInfo hotdogCarrierProbeReady]);
    BOOL accessPending = session.accessState == EXAccessStateNeedsCarrier ||
                         session.accessState == EXAccessStateNeedsKernel ||
                         session.accessState == EXAccessStateNeedsAccess ||
                         session.accessState == EXAccessStateError;

    _compatSpinner.hidden = YES;
    _compatSpinner.spinning = NO;
    _compatIconView.hidden = NO;

    if (!iosOK) {
        [_compatBadge setText:@"INCOMPATÍVEL" symbolName:@"lock.fill" style:EXBadgeStyleOutline spinning:NO];
        _compatIconView.image = [EXTheme symbolNamed:@"lock.fill" fallback:@"lock" pointSize:18.0 weight:UIFontWeightSemibold];
        _compatTitleLabel.exPlainText = @"iOS não compatível";
        _compatSubLabel.exPlainText = @"Este aparelho não atende ao iOS mínimo suportado.";
    } else if (!routeKnown) {
        [_compatBadge setText:@"VERIFICAR" symbolName:@"exclamationmark.triangle.fill" style:EXBadgeStyleOutline spinning:NO];
        _compatIconView.image = [EXTheme symbolNamed:@"exclamationmark.triangle.fill" fallback:@"exclamationmark.triangle" pointSize:18.0 weight:UIFontWeightSemibold];
        _compatTitleLabel.exPlainText = @"Rota de acesso não detectada";
        _compatSubLabel.exPlainText = @"Verifique o acesso na aba Início e tente novamente.";
    } else if (kernelRoute && (device.kernelActive || session.accessState == EXAccessStateReady)) {
        BOOL limited = [device.kernelStatusText rangeOfString:@"limitado"].location != NSNotFound;
        [_compatBadge setText:@"KERNEL ATIVO" symbolName:@"checkmark" style:EXBadgeStyleOutline spinning:NO];
        _compatIconView.image = [EXTheme symbolNamed:@"checkmark.shield.fill" fallback:@"checkmark.shield" pointSize:18.0 weight:UIFontWeightSemibold];
        _compatTitleLabel.exPlainText = limited ? @"Acesso kernel ativo (limitado)" : @"Acesso kernel ativo";
        _compatSubLabel.exPlainText = limited
            ? @"Container do Free Fire liberado via kernel (modo limitado, iOS 17–18.7.1)."
            : @"Container do Free Fire liberado via kernel (iOS 17–18.7.1).";
    } else if (session.accessState == EXAccessStateNeedsKernel || (kernelRoute && device.kernelSupported && !device.kernelActive)) {
        [_compatBadge setText:@"KERNEL INATIVO" symbolName:@"power" style:EXBadgeStyleOutline spinning:NO];
        _compatIconView.image = [EXTheme symbolNamed:@"power" fallback:@"power" pointSize:18.0 weight:UIFontWeightSemibold];
        _compatTitleLabel.exPlainText = @"Acesso kernel inativo";
        _compatSubLabel.exPlainText = @"Ative o acesso para liberar o container do Free Fire nesta abertura do app.";
    } else if (hotdogRoute && session.accessState != EXAccessStateReady && ![EXDeviceInfo hotdogCarrierProbeReady]) {
        // Probe still running: show a live spinner, not a stale compatible/error.
        [_compatBadge setText:@"VERIFICANDO" symbolName:nil style:EXBadgeStyleBusy spinning:YES];
        _compatSpinner.hidden = NO;
        _compatSpinner.spinning = YES;
        _compatIconView.hidden = YES;
        _compatTitleLabel.exPlainText = @"Verificando carrier hotd0g";
        _compatSubLabel.exPlainText = @"Aguarde um instante: estamos checando a pasta do carrier em “No Meu iPhone”.";
    } else if (hotdogRoute && carrierNeed) {
        [_compatBadge setText:@"PENDENTE" symbolName:@"exclamationmark.triangle.fill" style:EXBadgeStyleOutline spinning:NO];
        _compatIconView.image = [EXTheme symbolNamed:@"exclamationmark.triangle.fill" fallback:@"exclamationmark.triangle" pointSize:18.0 weight:UIFontWeightSemibold];
        _compatTitleLabel.exPlainText = @"Carrier hotd0g não configurado";
        _compatSubLabel.exPlainText = @"Abra Arquivos → No Meu iPhone e escolha ou crie uma pasta. Toque em “Configurar acesso hotd0g”.";
    } else if (hotdogRoute && accessPending) {
        [_compatBadge setText:@"VERIFICAR" symbolName:@"exclamationmark.triangle.fill" style:EXBadgeStyleOutline spinning:NO];
        _compatIconView.image = [EXTheme symbolNamed:@"exclamationmark.triangle.fill" fallback:@"exclamationmark.triangle" pointSize:18.0 weight:UIFontWeightSemibold];
        _compatTitleLabel.exPlainText = @"Acesso hotd0g pendente";
        _compatSubLabel.exPlainText = @"Toque em “Configurar acesso hotd0g” ou veja o diagnóstico abaixo.";
    } else if (badQueryRoute) {
        if (device.badQueryActive || session.accessState == EXAccessStateReady) {
            [_compatBadge setText:@"BAD_QUERY ATIVO" symbolName:@"sparkles" style:EXBadgeStyleOutline spinning:NO];
            _compatIconView.image = [EXTheme symbolNamed:@"sparkles" fallback:@"sparkles" pointSize:18.0 weight:UIFontWeightSemibold];
            _compatTitleLabel.exPlainText = @"Acesso bad_query ativo";
            _compatSubLabel.exPlainText = @"Container do Free Fire liberado via bad_query (iOS 26.0–26.6.1).";
        } else {
            [_compatBadge setText:@"VERIFICAR" symbolName:@"exclamationmark.triangle.fill" style:EXBadgeStyleOutline spinning:NO];
            _compatIconView.image = [EXTheme symbolNamed:@"exclamationmark.triangle.fill" fallback:@"exclamationmark.triangle" pointSize:18.0 weight:UIFontWeightSemibold];
            _compatTitleLabel.exPlainText = @"Acesso bad_query pendente";
            _compatSubLabel.exPlainText = @"Aguarde a preparação do acesso ou tente novamente na aba Início.";
        }
    } else {
        [_compatBadge setText:@"COMPATÍVEL" symbolName:@"checkmark" style:EXBadgeStyleOutline spinning:NO];
        _compatIconView.image = [EXTheme symbolNamed:@"checkmark.shield.fill" fallback:@"checkmark.shield" pointSize:18.0 weight:UIFontWeightSemibold];
        _compatTitleLabel.exPlainText = @"Ambiente compatível";
        _compatSubLabel.exPlainText = @"Rota de acesso detectada e ativa neste dispositivo.";
    }

    NSString *routeTitle = @"Indisponível";
    NSString *routeSub = @"indisponível";
    if (kernelMode) {
        routeTitle = @"Kernel";
        routeSub = [NSString stringWithFormat:@"kernel · iOS %@", device.osVersion.length > 0 ? device.osVersion : @"—"];
    } else if ([device.route isEqualToString:@"worse_query"]) {
        routeTitle = @"Worse Query";
        routeSub = @"worse_query";
    } else if ([device.route isEqualToString:@"hotd0g"]) {
        routeTitle = @"hotd0g";
        routeSub = @"hotd0g";
    } else if (badQueryRoute) {
        routeTitle = @"Bad Query";
        routeSub = @"bad_query";
    } else if (device.route.length > 0) {
        routeSub = device.route;
    }
    _routeValueLabel.exPlainText = routeTitle;
    _routeDetailLabel.exPlainText = routeSub;

    _iosMinValueLabel.exPlainText = config.supportedIOSMin.length > 0 ? config.supportedIOSMin : @"15.0";

    _gameValueLabel.exPlainText = @"Free Fire";
    _gameDetailLabel.exPlainText = config.gameBundleID.length > 0 ? config.gameBundleID : @"com.dts.freefireth";

    NSString *target = config.target.length > 0 ? config.target : @"avatar/assetindexer";
    _targetValueLabel.exPlainText = target.lastPathComponent.length > 0 ? target.lastPathComponent : @"assetindexer";
    _targetDetailLabel.exPlainText = target;

    NSString *server = config.serverBaseURL.length > 0 ? config.serverBaseURL : @"https://proxyios.online";
    NSString *serverHost = server;
    if ([server hasPrefix:@"https://"]) serverHost = [server substringFromIndex:8];
    else if ([server hasPrefix:@"http://"]) serverHost = [server substringFromIndex:7];
    while ([serverHost hasSuffix:@"/"]) serverHost = [serverHost substringToIndex:MAX(0, serverHost.length - 1)];
    _serverValueLabel.exPlainText = serverHost.length > 0 ? serverHost : @"proxyios.online";
    _serverDetailLabel.exPlainText = server;

    NSString *foot = device.compatibilityText;
    if (foot.length == 0) {
        foot = [NSString stringWithFormat:@"%@ · iOS %@ · %@", routeSub, device.osVersion ?: @"—", (iosOK && routeKnown) ? @"pronto" : @"verifique"];
    }
    // task-34: real hotd0g diagnostic (carrier, identity, signature, service) —
    // not in kernel mode (simulator NeedsKernel mock still has route hotd0g).
    if (!kernelMode && [device.route isEqualToString:@"hotd0g"] && device.hotdogDiagnosticText.length > 0) {
        foot = [foot stringByAppendingFormat:@"\n\n%@", device.hotdogDiagnosticText];
    }
    // task-35: kernel diagnostic (state, verdict, last failure) when relevant.
    if (kernelMode && device.kernelDiagnosticText.length > 0) {
        foot = [foot stringByAppendingFormat:@"\n\n%@", device.kernelDiagnosticText];
    }
    if (kernelMode) {
        foot = [foot stringByAppendingString:@"\nLog: Arquivos → EXTERNAL IOS → EXTERNALIOS/kernel-debug.log"];
    }
    if ([device.route isEqualToString:@"bad_query"]) {
        // task-40: show how the bad_query probe succeeded (root grant / MHA-C2 /
        // bad_query_list) so "root grant -4" is diagnosable from the Conta screen.
        NSString *badQuery = [EXBadQuery lastDiagnostic];
        if (badQuery.length > 0) foot = [foot stringByAppendingFormat:@"\n\nbad_query: %@", badQuery];
        NSString *mha = [EXMHA lastDiagnostic];
        if (mha.length > 0) foot = [foot stringByAppendingFormat:@"\nMHA-C2: %@", mha];
    }
    // task-43: on iOS 26/27 show whether worse_query is available, patched
    // (27.3 beta 2+) or lacking the App Group, plus learned flags and the
    // ContainerManager index size — the route used on 26.7–27.2 / 27.3 beta 1.
    if (!kernelMode && device.osVersion.integerValue >= 26 && device.worseQueryDiagnosticText.length > 0) {
        foot = [foot stringByAppendingFormat:@"\n\n%@", device.worseQueryDiagnosticText];
    }
    // task-39: full-container backup state ("Backup do container: em
    // andamento/concluído/falhou (x/y)") — the assetindexer baseline is
    // created first; this copy is a safety backup and does not block access.
    NSString *containerBackup = session.containerBackupStatusText;
    if (containerBackup.length > 0) {
        foot = [foot stringByAppendingFormat:@"\n\n%@", containerBackup];
        if (session.containerBackupFailed &&
            session.containerBackupDiagnostic.length > 0 &&
            ![session.containerBackupDiagnostic isEqualToString:containerBackup]) {
            foot = [foot stringByAppendingFormat:@"\n%@", session.containerBackupDiagnostic];
        }
    }
    // task-50: real write errno/outcome (previously only in wq_log). Shown on
    // the Conta footer and in "Copiar diagnóstico" after a failed apply.
    if (session.lastWriteDiagnostic.length > 0) {
        foot = [foot stringByAppendingFormat:@"\n\n%@", session.lastWriteDiagnostic];
    }
    // v2: discreet product/protection line requested by ios-core.
    NSString *productName = session.keyInfo.product;
    if (productName.length == 0 || [productName isEqualToString:@"external_ios"]) productName = @"EXTERNAL - IOS";
    foot = [foot stringByAppendingFormat:@"\nProduto: %@ · Proteção AES-256-GCM", productName];
    _compatFootLabel.exPlainText = foot;

    [self ex_updateCarrierButtonWithSession:session device:device];
    [self ex_scheduleDeviceProbeRefreshIfNeeded];
    [self ex_scheduleContainerBackupRefreshIfNeeded];
}

- (void)ex_updateCarrierButtonWithSession:(EXSession *)session device:(EXDeviceInfo *)device
{
    BOOL hotdog = [device.route isEqualToString:@"hotd0g"];
    BOOL kernelMode = session.accessState == EXAccessStateNeedsKernel ||
                      [device.route isEqualToString:@"kernel"];
    BOOL kernelInactive = kernelMode && !(device.kernelActive || session.accessState == EXAccessStateReady);
    BOOL probeReady = [EXDeviceInfo hotdogCarrierProbeReady];
    BOOL accessProblem = session.accessState == EXAccessStateNeedsCarrier ||
                         session.accessState == EXAccessStateNeedsAccess ||
                         session.accessState == EXAccessStateError;
    BOOL attention = session.needsCarrierSetup || device.carrierRequired ||
                     (!device.hotdogHasCarrier && probeReady) || accessProblem;
    // One route-dependent CTA per surface (design §15.12): kernel -> "Ativar
    // acesso kernel"; hotd0g -> carrier (primary only when attention is needed,
    // outline secondary "Trocar pasta…" once Ready); hidden while verifying.
    BOOL showCarrier = session.isAuthenticated && hotdog && !kernelMode && (probeReady || attention);
    BOOL showKernel = session.isAuthenticated && kernelInactive;
    BOOL show = showCarrier || showKernel;
    _carrierButton.hidden = !show;
    NSString *title = showKernel ? @"Ativar acesso kernel"
        : (attention ? @"Configurar acesso hotd0g" : @"Trocar pasta do carrier hotd0g");
    _carrierButton.titleText = title;
    // The CTA slot is shared by routes: kernel uses the power glyph, carrier the folder.
    _carrierButton.leadingIcon = [EXTheme symbolNamed:(showKernel ? @"power" : @"folder")
                                              fallback:(showKernel ? @"power" : @"folder.fill")
                                             pointSize:15.0
                                                weight:UIFontWeightSemibold];
    [_carrierButton applyButtonStyle:((showKernel || attention) ? EXActionButtonStylePrimary : EXActionButtonStyleOutline)];
    _carrierButton.titlePointSize = (!showKernel && !attention) ? 14.5 : 0.0;
    _carrierButton.loadingTitle = showKernel ? @"Ativando…" : @"Abrindo…";
    _carrierButton.loading = _configuringAccess;
    _carrierButton.enabled = show && !_configuringAccess && !session.isBusy &&
                             !session.isPreparingAccess && !_refreshing && !_loggingOut;
}

/// "verificando carrier…" → estado real: while the background probe is not
/// ready, reload once a second (bounded) so the diagnostic refreshes itself.
- (void)ex_scheduleDeviceProbeRefreshIfNeeded
{
    if (_probeRefreshScheduled || _probeRefreshAttempts >= 12) return;
    EXDeviceInfo *device = [EXDeviceInfo currentDevice];
    if ([EXDeviceInfo hotdogCarrierProbeReady] || ![device.route isEqualToString:@"hotd0g"]) return;
    _probeRefreshScheduled = YES;
    _probeRefreshAttempts += 1;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        EXAccountViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_probeRefreshScheduled = NO;
        if (!strongSelf.isViewLoaded || strongSelf.view.window == nil) return;
        [strongSelf ex_reloadFromSession];
    });
}

/// task-39: while the full-container backup is scanning/copying, reload the
/// Account footer once a second (bounded) so the user sees "em andamento (x/y)"
/// and the final concluded/failed state. Purely cosmetic; the backup itself
/// runs on EXInjector's dedicated background queue.
- (void)ex_scheduleContainerBackupRefreshIfNeeded
{
    if (_containerBackupRefreshScheduled || _containerBackupRefreshAttempts >= 300) return;
    if (![EXSession sharedSession].containerBackupInProgress) return;
    _containerBackupRefreshScheduled = YES;
    _containerBackupRefreshAttempts += 1;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        EXAccountViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_containerBackupRefreshScheduled = NO;
        if (!strongSelf.isViewLoaded || strongSelf.view.window == nil) return;
        [strongSelf ex_reloadFromSession];
    });
}

- (void)ex_copyDiagnosticTapped
{
    EXDeviceInfo *device = [EXDeviceInfo currentDevice];
    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"EXTERNAL IOS %@ (build %@)\n", device.appVersion ?: @"?", device.appBuild ?: @"?"];
    [text appendFormat:@"iOS %@ (%@) · %@ · %@\n", device.osVersion ?: @"?", device.osBuild ?: @"?",
     device.machine ?: @"?", device.modelName ?: @"?"];
    [text appendFormat:@"Rota: %@ · %@\n", device.route ?: @"?", device.compatibilityText ?: @""];
    // task-43: build/patched, App Group, learned flags and CM index size.
    if (device.osVersion.integerValue >= 26 && device.worseQueryDiagnosticText.length > 0) {
        [text appendFormat:@"%@\n", device.worseQueryDiagnosticText];
    }
    if (device.kernelDiagnosticText.length > 0) [text appendFormat:@"Kernel: %@\n", device.kernelDiagnosticText];
    if (device.hotdogDiagnosticText.length > 0) [text appendFormat:@"hotd0g: %@\n", device.hotdogDiagnosticText];
    NSString *badQuery = [EXBadQuery lastDiagnostic];
    if (badQuery.length > 0) [text appendFormat:@"bad_query: %@\n", badQuery];
    NSString *mha = [EXMHA lastDiagnostic];
    if (mha.length > 0) [text appendFormat:@"MHA-C2: %@\n", mha];
    EXSession *session = [EXSession sharedSession];
    if (session.containerBackupStatusText.length > 0) {
        [text appendFormat:@"%@\n", session.containerBackupStatusText];
    }
    if (session.containerBackupDiagnostic.length > 0) {
        [text appendFormat:@"Container backup: %@\n", session.containerBackupDiagnostic];
    }
    if (session.containerBackupManifestPath.length > 0) {
        [text appendFormat:@"Manifest: %@\n", session.containerBackupManifestPath];
    }
    // task-50: real write errno/outcome from the last failed apply/restore.
    if (session.lastWriteDiagnostic.length > 0) {
        [text appendFormat:@"%@\n", session.lastWriteDiagnostic];
    }
    // task-72: proves the original assetindexer baseline and its original name.
    if (session.lastBaselineDiagnostic.length > 0) {
        [text appendFormat:@"Backup original: %@\n", session.lastBaselineDiagnostic];
    }
    NSString *kernel = [EXKernelExploit diagnosticForCopy];
    if (kernel.length > 0) [text appendFormat:@"\n%@\n", kernel];
    UIPasteboard.generalPasteboard.string = text;
    [EXTheme showToast:@"Diagnóstico copiado" inView:self.view];
}

- (void)ex_carrierButtonTapped
{
    if (_configuringAccess) return;
    EXSession *session = [EXSession sharedSession];
    if (session.isBusy || session.isPreparingAccess) {
        [self ex_reloadFromSession];
        return;
    }
    EXDeviceInfo *device = [EXDeviceInfo currentDevice];
    BOOL kernelMode = session.accessState == EXAccessStateNeedsKernel || [device.route isEqualToString:@"kernel"];
    BOOL kernelInactive = kernelMode && !(device.kernelActive || session.accessState == EXAccessStateReady);
    if (kernelInactive) {
        [self ex_presentKernelAccessFlow];
        return;
    }
    _configuringAccess = YES;
    [self ex_reloadFromSession];
    __weak typeof(self) weakSelf = self;
    [session requestCarrierSetupFromViewController:self completion:^(BOOL ready, NSError * _Nullable error) {
        EXAccountViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_configuringAccess = NO;
        [strongSelf ex_reloadFromSession];
        if (ready) {
            [strongSelf ex_showAccessReadyToastIfNeeded];
            return;
        }
        if (error != nil && [error.domain isEqualToString:EXErrorDomain] && error.code == EXErrorCodeCancelled) return;
        if (error != nil && EXErrorIsUnauthorized(error)) return;
        if (strongSelf.view.window == nil) return;
        NSString *message = error.localizedDescription.length > 0
            ? error.localizedDescription
            : @"Escolha uma pasta em “No Meu iPhone” e tente novamente.";
        [EXTheme presentAlertFrom:strongSelf title:@"Não foi possível configurar o acesso hotd0g" message:message];
    }];
}

/// task-74: Conta has no "Acesso pronto" banner, so the carrier-success path
/// keeps ONE compact toast — guarded so a duplicate completion or a quick double
/// tap cannot flash it twice (and EXTheme showToast is idempotent too).
- (void)ex_showAccessReadyToastIfNeeded
{
    if (self.view.window == nil) return;
    CFTimeInterval now = CFAbsoluteTimeGetCurrent();
    if (_lastAccessReadyToastAt > 0.0 && (now - _lastAccessReadyToastAt) < 3.0) return;
    _lastAccessReadyToastAt = now;
    [EXTheme showToast:@"Acesso pronto" inView:self.view];
}

/// task-44: custom access-activation overlay (same EXAccessViewController as
/// the Home CTA). The overlay orchestrates the single attempt; here we only
/// hold the guard while it is up and reload on dismiss.
- (void)ex_presentKernelAccessFlow
{
    if (self.view.window == nil || self.presentedViewController != nil || _configuringAccess) return;
    _configuringAccess = YES;
    __weak typeof(self) weakSelf = self;
    EXAccessViewController *flow = [[EXAccessViewController alloc] init];
    flow.onFinish = ^(EXAccessFlowResult result) {
        (void)result;
        EXAccountViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_configuringAccess = NO;
        [strongSelf ex_reloadFromSession];
    };
    [flow presentFromViewController:self];
}

#pragma mark - Refresh

- (void)ex_refreshButtonTapped
{
    if (_refreshing || _loggingOut) return;
    [self ex_refreshFromUser:NO];
}

- (void)ex_pullToRefresh
{
    if (_refreshing || _loggingOut) {
        [_refreshControl endRefreshing];
        return;
    }
    [self ex_refreshFromUser:YES];
}

- (void)ex_refreshFromUser:(BOOL)fromPull
{
    EXSession *session = [EXSession sharedSession];
    if (!session.isAuthenticated || session.isBusy) {
        if (fromPull) [_refreshControl endRefreshing];
        return;
    }
    _refreshing = YES;
    [self ex_reloadFromSession];
    [self ex_updateSyncNotice];

    __weak typeof(self) weakSelf = self;
    [session refreshWithCompletion:^(BOOL success, NSError * _Nullable error) {
        EXAccountViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_refreshing = NO;
        [strongSelf->_refreshControl endRefreshing];
        [strongSelf ex_reloadFromSession];
        [strongSelf ex_updateSyncNotice];
        if (!success) {
            if (error != nil && EXErrorIsUnauthorized(error)) return;
            if (strongSelf.view.window == nil) return;
            NSString *message = error.localizedDescription;
            if (message.length == 0) message = @"Não foi possível atualizar agora. Verifique sua conexão e tente novamente.";
            [EXTheme presentAlertFrom:strongSelf title:@"Não foi possível atualizar" message:message];
            return;
        }
        if (strongSelf.view.window != nil) {
            [EXTheme showToast:@"Atualizado agora" inView:strongSelf.view];
        }
    }];
}

#pragma mark - Actions

- (void)ex_copyKey
{
    EXSession *session = [EXSession sharedSession];
    NSString *key = session.keyInfo.key;
    if (key.length == 0) return;
    [UIPasteboard generalPasteboard].string = key;
    [EXTheme hapticSelection];
    [EXTheme showToast:@"Key copiada" inView:self.view];
}

- (void)ex_goHomeTapped
{
    EXMainTabController *mainTab = [self ex_mainTab];
    if (mainTab != nil) {
        [mainTab selectTabAtIndex:0 animated:YES];
    }
}

- (void)ex_logoutTapped
{
    if (_loggingOut || _refreshing) return;
    EXSession *session = [EXSession sharedSession];
    if (session.isBusy) {
        [EXTheme presentAlertFrom:self title:@"Aguarde" message:@"Aguarde a operação atual terminar para sair."];
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Sair da conta?"
                                                                   message:@"Sua key e seu token serão removidos deste dispositivo."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    alert.view.tintColor = [EXTheme textPrimary];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancelar" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Sair" style:UIAlertActionStyleDefault handler:^(UIAlertAction * __unused action) {
        [weakSelf ex_performLogout];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)ex_performLogout
{
    if (_loggingOut) return;
    _loggingOut = YES;
    [self ex_reloadFromSession];
    EXSession *session = [EXSession sharedSession];
    __weak typeof(self) weakSelf = self;
    [session logoutWithCompletion:^(BOOL success) {
        EXAccountViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_loggingOut = NO;
        if (!success) {
            [strongSelf ex_reloadFromSession];
            if (strongSelf.view.window != nil) {
                [EXTheme presentAlertFrom:strongSelf
                                     title:@"Não foi possível sair"
                                   message:@"Aguarde a operação atual terminar e tente novamente."];
            }
            return;
        }
        // Root observes EXSessionDidChangeNotification and returns to Login.
        [strongSelf ex_reloadFromSession];
    }];
}

@end
