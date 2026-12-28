//
//  EXRootController.m
//  EXTERNAL IOS
//
//  Root state machine:
//   - no Keychain credentials  → Login immediately;
//   - credentials present      → launch screen + restoreSession (/me); on
//                                success → MainTab; on 401/403 → Login with the
//                                PT-BR message; on a network failure → launch
//                                error with "Tentar novamente" and
//                                "Entrar com outra key";
//   - logout / session expiry  → back to Login (the session clears the
//                                Keychain; the root only reacts to its state).
//
//  One EXBackgroundView lives behind every screen; child controllers are
//  transparent. All session work happens through EXSession on the main thread.
//
//  GPL-3.0-or-later.
//

#import "EXRootController.h"
#import "EXBackgroundView.h"
#import "EXTheme.h"
#import "EXLoginViewController.h"
#import "EXMainTabController.h"
#import "EXServices.h"
#import "EXSecurityGuard.h"
#import "EXSessionCertificate.h"
#import <QuartzCore/QuartzCore.h>

// Shared WQ log (declared in WQAccess.h; declared here to keep the UI's
// dependency surface small). Only state names/numbers are logged — never the
// key or any token.
extern void wq_log(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

typedef NS_ENUM(NSInteger, EXRootMode) {
    EXRootModeUnknown = 0,
    EXRootModeLaunchChecking,
    EXRootModeLaunchError,
    EXRootModeLogin,
    EXRootModeMain,
};

/// task-79: the only authority for showing the authenticated UI. It does NOT
/// trust `EXSession.isAuthenticated` alone (the @IOSIPACrack dylib hooks it to
/// YES): it requires the independent C session-certificate gate (which only
/// opens after ECDSA verification of the server's session_cert) and the C
/// anti-repackaging probe. The old crack does not hook this new static C
/// helper/gate; its forged payload can never open it.
static BOOL EXRootSessionGateIsOpen(void)
{
    if (EXSecurityHardTamperDetected()) return NO;
    if (!EXSessionCertificateGateIsOpen()) return NO;
    return [EXSession sharedSession].isAuthenticated;
}

@implementation EXRootController {
    EXBackgroundView *_backgroundView;
    UIView *_containerView;
    UIViewController *_currentController;
    EXRootMode _mode;

    UIView *_launchView;
    EXBrandMarkView *_launchMark;
    EXLabel *_launchBrand;
    EXLabel *_launchSub;
    UIStackView *_launchErrorStack;
    EXLabel *_launchErrorTitle;
    EXLabel *_launchErrorDetail;
    EXActionButton *_launchRetryButton;
    EXActionButton *_launchOtherKeyButton;
    UIView *_launchLoadingRow;
    NSLayoutConstraint *_launchMarkTopConstraint;
    NSUInteger _launchAttempt;
}

- (instancetype)initWithNibName:(NSString *)nibName bundle:(NSBundle *)bundle
{
    self = [super initWithNibName:nibName bundle:bundle];
    if (self) {
        self.overrideUserInterfaceStyle = [EXTheme userInterfaceStyle];
        _mode = EXRootModeUnknown;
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

#pragma mark - Lifecycle

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [EXTheme background];
    self.view.opaque = YES;

    _backgroundView = [[EXBackgroundView alloc] initWithFrame:CGRectZero];
    _backgroundView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_backgroundView];

    _containerView = [[UIView alloc] initWithFrame:CGRectZero];
    _containerView.translatesAutoresizingMaskIntoConstraints = NO;
    _containerView.backgroundColor = [UIColor clearColor];
    [self.view addSubview:_containerView];

    [NSLayoutConstraint activateConstraints:@[
        [_backgroundView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_backgroundView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_backgroundView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_backgroundView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_containerView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_containerView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_containerView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_containerView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    [self ex_buildLaunchView];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(ex_sessionDidChange:)
                                                 name:EXSessionDidChangeNotification
                                               object:nil];
    // task-79: revalidate the signed session in foreground (GET /me renews the
    // short-lived session_cert; an invalid/missing cert clears the session and
    // returns to Login via ex_sessionDidChange:).
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(ex_appWillEnterForeground:)
                                                 name:UIApplicationWillEnterForegroundNotification
                                               object:nil];
    // task-86: global PRETO/BRANCO theme — rebuild the visible shell in place.
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(ex_themeDidChange:)
                                                 name:EXThemeDidChangeNotification
                                               object:nil];

    NSDictionary<NSString *, NSString *> *environment = NSProcessInfo.processInfo.environment;
    if (UIAccessibilityIsReduceMotionEnabled() || [environment[@"EX_DEBUG_STATIC_BG"] isEqualToString:@"1"]) {
        // Reduce Motion (also honoured inside EXBackgroundView) and the
        // diagnostic/simulator override keep the particle field static.
        _backgroundView.particlesEnabled = NO;
    }

    EXSession *session = [EXSession sharedSession];
    if ([environment[@"EX_DEBUG_SCREEN"] isEqualToString:@"login"]) {
        // Simulator smoke: force the Login screen even when a (mock) session
        // is already authenticated.
        [session clearLastError];
        [self ex_showLoginWithMessage:nil prefilledKey:nil];
    } else if (session.isAuthenticated) {
        [self ex_showMainAnimated:NO];
    } else if (session.hasStoredCredentials) {
        [self ex_beginAutoLogin];
    } else {
        [self ex_showLoginWithMessage:nil prefilledKey:nil];
    }
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    UIWindow *window = self.view.window;
    if (window != nil) {
        window.overrideUserInterfaceStyle = [EXTheme userInterfaceStyle];
        window.tintColor = [EXTheme textPrimary];
    }
    if (_mode == EXRootModeLaunchChecking) {
        // Belt-and-suspenders: never stay on the launch screen if the session
        // already resolved while the view was appearing.
        [self ex_advanceFromLaunchState];
    }
    [self setNeedsStatusBarAppearanceUpdate];
}

#pragma mark - Launch view

- (void)ex_buildLaunchView
{
    _launchView = [[UIView alloc] initWithFrame:CGRectZero];
    _launchView.translatesAutoresizingMaskIntoConstraints = NO;
    _launchView.backgroundColor = [UIColor clearColor];
    _launchView.hidden = YES;
    [self.view addSubview:_launchView];
    [NSLayoutConstraint activateConstraints:@[
        [_launchView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_launchView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_launchView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_launchView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    _launchMark = [[EXBrandMarkView alloc] initWithPointSize:112.0];
    [_launchView addSubview:_launchMark];

    _launchBrand = [[EXLabel alloc] initWithStyle:EXTextStyleWordmark];
    _launchBrand.textAlignment = NSTextAlignmentCenter;
    _launchBrand.exMaximumScale = 1.2;
    _launchBrand.layer.shadowColor = ([EXTheme isLightTheme] ? [UIColor blackColor] : [UIColor whiteColor]).CGColor;
    _launchBrand.layer.shadowOpacity = 0.22f;
    _launchBrand.layer.shadowRadius = 12.0;
    _launchBrand.layer.shadowOffset = CGSizeZero;
    _launchBrand.layer.masksToBounds = NO;
    [_launchBrand applyText:@"EXTERNAL IOS" color:[EXTheme textPrimary]];
    [_launchView addSubview:_launchBrand];

    _launchSub = [[EXLabel alloc] initWithStyle:EXTextStyleMonoSmall];
    _launchSub.exBasePointSize = 9.0;
    _launchSub.exTracking = 2.6;
    _launchSub.exUppercaseText = YES;
    _launchSub.exMaximumScale = 1.2;
    _launchSub.textAlignment = NSTextAlignmentCenter;
    [_launchSub applyText:@"ACESSO LICENCIADO" color:[EXTheme inkWithAlpha:0.62]];
    [_launchView addSubview:_launchSub];

    // Error state: title, detail, retry and "enter another key".
    _launchErrorTitle = [[EXLabel alloc] initWithStyle:EXTextStyleCallout];
    _launchErrorTitle.exBasePointSize = 15.0;
    _launchErrorTitle.numberOfLines = 0;
    _launchErrorTitle.lineBreakMode = NSLineBreakByWordWrapping;
    _launchErrorTitle.textAlignment = NSTextAlignmentCenter;
    [_launchErrorTitle applyText:@"Não foi possível conectar" color:[EXTheme textPrimary]];
    _launchErrorTitle.accessibilityTraits = UIAccessibilityTraitHeader;

    _launchErrorDetail = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    _launchErrorDetail.exBasePointSize = 13.0;
    _launchErrorDetail.numberOfLines = 0;
    _launchErrorDetail.lineBreakMode = NSLineBreakByWordWrapping;
    _launchErrorDetail.exLineSpacing = 3.0;
    _launchErrorDetail.textAlignment = NSTextAlignmentCenter;
    _launchErrorDetail.textColor = [EXTheme textSecondary];

    _launchRetryButton = [[EXActionButton alloc] initWithTitle:@"Tentar novamente" icon:nil style:EXActionButtonStylePrimary];
    _launchRetryButton.titlePointSize = 15.0;
    _launchRetryButton.titleTracking = 0.2;
    [_launchRetryButton addTarget:self action:@selector(ex_retryAutoLogin) forControlEvents:UIControlEventTouchUpInside];

    _launchOtherKeyButton = [[EXActionButton alloc] initWithTitle:@"Entrar com outra key" icon:nil style:EXActionButtonStyleOutline];
    _launchOtherKeyButton.titlePointSize = 15.0;
    _launchOtherKeyButton.titleTracking = 0.2;
    [_launchOtherKeyButton addTarget:self action:@selector(ex_enterWithOtherKey) forControlEvents:UIControlEventTouchUpInside];

    _launchErrorStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        _launchErrorTitle, _launchErrorDetail, _launchRetryButton, _launchOtherKeyButton,
    ]];
    _launchErrorStack.axis = UILayoutConstraintAxisVertical;
    _launchErrorStack.alignment = UIStackViewAlignmentFill;
    _launchErrorStack.spacing = 0.0;
    _launchErrorStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_launchErrorStack setCustomSpacing:8.0 afterView:_launchErrorTitle];
    [_launchErrorStack setCustomSpacing:22.0 afterView:_launchErrorDetail];
    [_launchErrorStack setCustomSpacing:10.0 afterView:_launchRetryButton];
    _launchErrorStack.hidden = YES;
    [_launchView addSubview:_launchErrorStack];

    // Checking row pinned to the bottom (design: "Verificando acesso…").
    _launchLoadingRow = [[UIView alloc] initWithFrame:CGRectZero];
    _launchLoadingRow.translatesAutoresizingMaskIntoConstraints = NO;
    _launchLoadingRow.backgroundColor = [UIColor clearColor];
    _launchLoadingRow.isAccessibilityElement = YES;
    _launchLoadingRow.accessibilityLabel = @"Verificando acesso…";
    _launchLoadingRow.accessibilityTraits = UIAccessibilityTraitStaticText;
    EXRingSpinnerView *spinner = [[EXRingSpinnerView alloc] initWithDiameter:15.0 lineWidth:1.6];
    spinner.spinning = YES;
    spinner.translatesAutoresizingMaskIntoConstraints = NO;
    EXLabel *loadingLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    loadingLabel.exBasePointSize = 12.0;
    loadingLabel.textColor = [EXTheme textSecondary];
    loadingLabel.exPlainText = @"Verificando acesso…";
    UIStackView *loadingStack = [[UIStackView alloc] initWithArrangedSubviews:@[spinner, loadingLabel]];
    loadingStack.axis = UILayoutConstraintAxisHorizontal;
    loadingStack.alignment = UIStackViewAlignmentCenter;
    loadingStack.spacing = 8.0;
    loadingStack.translatesAutoresizingMaskIntoConstraints = NO;
    loadingStack.userInteractionEnabled = NO;
    [_launchLoadingRow addSubview:loadingStack];
    [_launchView addSubview:_launchLoadingRow];

    _launchMarkTopConstraint = [_launchMark.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:130.0];
    NSLayoutConstraint *errorWidth = [_launchErrorStack.widthAnchor constraintEqualToConstant:360.0];
    // 750 so the required 24 pt side margins win on 390/360 pt iPhones
    // (previously the 999 priority produced unsatisfiable-constraint logs).
    errorWidth.priority = 750.0;

    [NSLayoutConstraint activateConstraints:@[
        _launchMarkTopConstraint,
        [_launchMark.centerXAnchor constraintEqualToAnchor:_launchView.centerXAnchor],

        [_launchBrand.topAnchor constraintEqualToAnchor:_launchMark.bottomAnchor constant:26.0],
        [_launchBrand.centerXAnchor constraintEqualToAnchor:_launchView.centerXAnchor],
        [_launchBrand.leadingAnchor constraintGreaterThanOrEqualToAnchor:_launchView.leadingAnchor constant:20.0],
        [_launchBrand.trailingAnchor constraintLessThanOrEqualToAnchor:_launchView.trailingAnchor constant:-20.0],

        [_launchSub.topAnchor constraintEqualToAnchor:_launchBrand.bottomAnchor constant:10.0],
        [_launchSub.centerXAnchor constraintEqualToAnchor:_launchView.centerXAnchor],
        [_launchSub.leadingAnchor constraintGreaterThanOrEqualToAnchor:_launchView.leadingAnchor constant:20.0],
        [_launchSub.trailingAnchor constraintLessThanOrEqualToAnchor:_launchView.trailingAnchor constant:-20.0],

        [_launchErrorStack.topAnchor constraintEqualToAnchor:_launchSub.bottomAnchor constant:26.0],
        [_launchErrorStack.centerXAnchor constraintEqualToAnchor:_launchView.centerXAnchor],
        [_launchErrorStack.leadingAnchor constraintGreaterThanOrEqualToAnchor:_launchView.leadingAnchor constant:24.0],
        [_launchErrorStack.trailingAnchor constraintLessThanOrEqualToAnchor:_launchView.trailingAnchor constant:-24.0],
        [_launchErrorStack.widthAnchor constraintLessThanOrEqualToConstant:360.0],
        errorWidth,
        [_launchRetryButton.heightAnchor constraintEqualToConstant:52.0],
        [_launchOtherKeyButton.heightAnchor constraintEqualToConstant:52.0],

        [_launchLoadingRow.centerXAnchor constraintEqualToAnchor:_launchView.centerXAnchor],
        [_launchLoadingRow.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-42.0],

        [spinner.widthAnchor constraintEqualToConstant:15.0],
        [spinner.heightAnchor constraintEqualToConstant:15.0],
        [loadingStack.centerXAnchor constraintEqualToAnchor:_launchLoadingRow.centerXAnchor],
        [loadingStack.centerYAnchor constraintEqualToAnchor:_launchLoadingRow.centerYAnchor],
        [loadingStack.topAnchor constraintEqualToAnchor:_launchLoadingRow.topAnchor],
        [loadingStack.bottomAnchor constraintEqualToAnchor:_launchLoadingRow.bottomAnchor],
        [_launchLoadingRow.heightAnchor constraintEqualToConstant:24.0],
    ]];
}

- (void)viewWillLayoutSubviews
{
    [super viewWillLayoutSubviews];
    CGFloat height = CGRectGetHeight(self.view.bounds);
    CGFloat top = height < 700.0 ? 56.0 : 130.0;
    // HOTFIX: only touch the constraint when the value really changes. Setting
    // .constant on every layout pass can schedule another pass (layout loop,
    // 100% CPU / stutter on device).
    if (fabs(_launchMarkTopConstraint.constant - top) > 0.5) {
        _launchMarkTopConstraint.constant = top;
    }
}

#pragma mark - Launch state

- (void)ex_configureLaunchChecking
{
    _launchLoadingRow.hidden = NO;
    _launchErrorStack.hidden = YES;
}

- (void)ex_showLaunchChecking
{
    [self ex_removeCurrentChildAnimated:NO];
    _mode = EXRootModeLaunchChecking;
    _launchAttempt += 1;
    _launchView.hidden = NO;
    [self.view bringSubviewToFront:_launchView];
    [self ex_configureLaunchChecking];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _launchBrand);
    wq_log(@"EXTERNAL UI: launch inicio (tentativa=%lu)", (unsigned long)_launchAttempt);
    [self ex_scheduleLaunchWatchdog];
}

- (void)ex_showLaunchErrorWithMessage:(NSString *)message
{
    [self ex_removeCurrentChildAnimated:NO];
    _mode = EXRootModeLaunchError;
    _launchView.hidden = NO;
    [self.view bringSubviewToFront:_launchView];
    _launchLoadingRow.hidden = YES;
    _launchErrorDetail.exPlainText = message.length > 0 ? message : @"Verifique sua conexão e tente novamente.";
    _launchErrorStack.hidden = NO;
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _launchErrorTitle);
    wq_log(@"EXTERNAL UI: launch erro visivel");
}

- (void)ex_beginAutoLogin
{
    [self ex_showLaunchChecking];
    __weak typeof(self) weakSelf = self;
    [[EXSession sharedSession] restoreSessionWithCompletion:^(BOOL success, NSError * _Nullable error) {
        EXRootController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        [strongSelf ex_handleRestoreCompletion:success error:error];
    }];
}

/// UI watchdog: if restoreSession never calls back (or the session stays in
/// Loading/Unknown), leave the launch screen with a retryable error at 16 s.
/// ios-core's own 15 s timeout normally wins; this is the safety net.
- (void)ex_scheduleLaunchWatchdog
{
    NSUInteger attempt = _launchAttempt;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(16.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        EXRootController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        if (strongSelf->_mode != EXRootModeLaunchChecking || strongSelf->_launchAttempt != attempt) return;
        EXSession *session = [EXSession sharedSession];
        wq_log(@"EXTERNAL UI: watchdog do launch disparou (estado=%ld)", (long)session.state);
        if (session.isAuthenticated) {
            [strongSelf ex_showMainAnimated:YES];
            return;
        }
        if (session.state == EXSessionStateNeedsLogin) {
            [strongSelf ex_showLoginWithMessage:session.lastErrorMessage prefilledKey:nil];
            return;
        }
        NSString *message = session.lastErrorMessage;
        if (message.length == 0) {
            message = @"O servidor demorou para responder. Verifique sua conexão e tente novamente.";
        }
        [strongSelf ex_showLaunchErrorWithMessage:message];
    });
}

/// Decisive completion handler: ANY restore outcome leaves the launch screen
/// (Authenticated → Main, NeedsLogin → Login, everything else → launch error).
- (void)ex_handleRestoreCompletion:(BOOL)success error:(nullable NSError *)error
{
    EXSession *session = [EXSession sharedSession];
    wq_log(@"EXTERNAL UI: restore concluiu (sucesso=%d estado=%ld erro=%ld)",
           success ? 1 : 0, (long)session.state, (long)(error != nil ? error.code : 0));
    if (_mode != EXRootModeLaunchChecking) return; // already advanced via notification
    if (success || session.isAuthenticated) {
        [self ex_showMainAnimated:YES];
        return;
    }
    if (session.state == EXSessionStateNeedsLogin) {
        NSString *message = error.localizedDescription.length > 0 ? error.localizedDescription : session.lastErrorMessage;
        [self ex_showLoginWithMessage:message prefilledKey:nil];
        return;
    }
    if (session.state == EXSessionStateError) {
        NSString *message = session.lastErrorMessage.length > 0 ? session.lastErrorMessage : error.localizedDescription;
        if (message.length == 0) message = @"Verifique sua conexão e tente novamente.";
        [self ex_showLaunchErrorWithMessage:message];
        return;
    }
    // Defensive: completion arrived while state is still Loading/Unknown (or a
    // NO with no error when no credentials exist). Never stay stuck on launch.
    if (error == nil && !session.hasStoredCredentials) {
        [self ex_showLoginWithMessage:nil prefilledKey:nil];
        return;
    }
    NSString *message = error.localizedDescription;
    if (message.length == 0) message = @"Não foi possível verificar sua sessão. Tente novamente.";
    [self ex_showLaunchErrorWithMessage:message];
}

/// Moves out of LaunchChecking according to the session truth (called both by
/// the restore completion and by EXSessionDidChangeNotification).
- (void)ex_advanceFromLaunchState
{
    if (_mode != EXRootModeLaunchChecking) return;
    EXSession *session = [EXSession sharedSession];
    switch (session.state) {
        case EXSessionStateAuthenticated:
            [self ex_showMainAnimated:YES];
            break;
        case EXSessionStateNeedsLogin: {
            NSString *message = session.lastErrorMessage;
            [self ex_showLoginWithMessage:message prefilledKey:nil];
            break;
        }
        case EXSessionStateError: {
            NSString *message = session.lastErrorMessage;
            if (message.length == 0) message = @"Verifique sua conexão e tente novamente.";
            [self ex_showLaunchErrorWithMessage:message];
            break;
        }
        default:
            break; // Unknown / Loading: keep waiting.
    }
}

- (void)ex_retryAutoLogin
{
    if (_mode != EXRootModeLaunchError) return;
    if (![EXSession sharedSession].hasStoredCredentials) {
        [self ex_showLoginWithMessage:nil prefilledKey:nil];
        return;
    }
    [self ex_beginAutoLogin];
}

- (void)ex_enterWithOtherKey
{
    EXSession *session = [EXSession sharedSession];
    [session clearLastError];
    // Read-only pre-fill: the service owns the Keychain; the UI never writes.
    NSString *savedKey = [EXKeychain loadAPIKey];
    [self ex_showLoginWithMessage:nil prefilledKey:savedKey];
}

#pragma mark - Login / Main transitions

- (void)ex_showLoginWithMessage:(nullable NSString *)message prefilledKey:(nullable NSString *)prefilledKey
{
    if (_mode == EXRootModeLogin && [_currentController isKindOfClass:[EXLoginViewController class]]) {
        if (message.length > 0) [(EXLoginViewController *)_currentController showMessage:message];
        return;
    }

    // v2 UX: after a 401 re-login that failed because of the network, EXSession
    // keeps the key in the Keychain (it is cleared on logout / invalid / revoked
    // / expired / device mismatch). Prefill the field so the user only retries.
    if (prefilledKey.length == 0) {
        prefilledKey = [EXKeychain loadAPIKey];
    }

    _mode = EXRootModeLogin;
    _launchView.hidden = YES;
    [self.view bringSubviewToFront:_containerView];
    wq_log(@"EXTERNAL UI: mostrando Login (com mensagem=%d)", message.length > 0 ? 1 : 0);

    EXLoginViewController *login = [[EXLoginViewController alloc] initWithNibName:nil bundle:nil];
    login.initialMessage = message;
    login.prefilledKey = prefilledKey;
    __weak typeof(self) weakSelf = self;
    login.onAuthenticated = ^{
        EXRootController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        [strongSelf ex_showMainAnimated:YES];
    };
    [self ex_showChild:login animated:(_currentController != nil)];
}

- (void)ex_showMainAnimated:(BOOL)animated
{
    // task-79 hard gate: never present MainTab without a verified server cert
    // (or legacy build < 22 / simulator mock) and a clean C integrity probe.
    if (!EXRootSessionGateIsOpen()) {
        if (_mode != EXRootModeLogin) {
            wq_log(@"EXTERNAL UI: gate de sessao negou MainTab -> Login");
            [self ex_showLoginWithMessage:@"Sua sessão não pôde ser validada com segurança. Entre novamente."
                            prefilledKey:nil];
        }
        return;
    }
    if (_mode == EXRootModeMain && [_currentController isKindOfClass:[EXMainTabController class]]) return;

    _mode = EXRootModeMain;
    _launchView.hidden = YES;
    [self.view bringSubviewToFront:_containerView];
    wq_log(@"EXTERNAL UI: mostrando MainTab");

    EXMainTabController *main = [[EXMainTabController alloc] initWithNibName:nil bundle:nil];
    [self ex_showChild:main animated:animated];
}

- (void)ex_showChild:(nullable UIViewController *)child animated:(BOOL)animated
{
    (void)animated; // HOTFIX: instant transitions (no alpha animation to get stuck at 0)
    if (child == _currentController) return;
    UIViewController *old = _currentController;
    if (old != nil) {
        [old willMoveToParentViewController:nil];
        [old.view removeFromSuperview];
        [old removeFromParentViewController];
        old.view.alpha = 1.0;
    }
    _currentController = nil;

    if (child != nil) {
        [self addChildViewController:child];
        child.view.translatesAutoresizingMaskIntoConstraints = NO;
        child.view.backgroundColor = [UIColor clearColor];
        child.view.alpha = 1.0;
        [_containerView addSubview:child.view];
        [NSLayoutConstraint activateConstraints:@[
            [child.view.leadingAnchor constraintEqualToAnchor:_containerView.leadingAnchor],
            [child.view.trailingAnchor constraintEqualToAnchor:_containerView.trailingAnchor],
            [child.view.topAnchor constraintEqualToAnchor:_containerView.topAnchor],
            [child.view.bottomAnchor constraintEqualToAnchor:_containerView.bottomAnchor],
        ]];
        [child didMoveToParentViewController:self];
        _currentController = child;
    }
    [self.view bringSubviewToFront:_containerView];
}

- (void)ex_removeCurrentChildAnimated:(BOOL)animated
{
    (void)animated;
    UIViewController *old = _currentController;
    if (old == nil) return;
    _currentController = nil;
    [old willMoveToParentViewController:nil];
    [old.view removeFromSuperview];
    [old removeFromParentViewController];
}

#pragma mark - Notifications

/// task-86 — the theme changed (posted by +[EXTheme setThemeMode:] when the
/// user taps the top selector). Deferred one runloop so the caller (Home) can
/// finish returning before its view controller tree is replaced.
- (void)ex_themeDidChange:(NSNotification *)__unused notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self ex_applyThemeChange];
    });
}

- (void)ex_applyThemeChange
{
    if (!self.isViewLoaded) return;
    self.overrideUserInterfaceStyle = [EXTheme userInterfaceStyle];
    UIWindow *window = self.view.window;
    if (window != nil) {
        window.overrideUserInterfaceStyle = [EXTheme userInterfaceStyle];
        window.tintColor = [EXTheme textPrimary];
    }
    self.view.backgroundColor = [EXTheme background];
    [_backgroundView ex_applyTheme];
    [self setNeedsStatusBarAppearanceUpdate];

    // Rebuild the shell (pages, tab bar, cards, banners) with the new palette.
    // Uses ex_showMainAnimated: so the task-79 session-cert gate is re-checked
    // (it is the single place that allocates EXMainTabController).
    if (_mode == EXRootModeMain && [_currentController isKindOfClass:[EXMainTabController class]]) {
        NSInteger index = [(EXMainTabController *)_currentController selectedIndex];
        [self ex_showChild:nil animated:NO];
        [self ex_showMainAnimated:NO];
        if ([_currentController isKindOfClass:[EXMainTabController class]]) {
            [(EXMainTabController *)_currentController selectTabAtIndex:index animated:NO];
            [(EXMainTabController *)_currentController setNeedsStatusBarAppearanceUpdate];
        }
        [self setNeedsStatusBarAppearanceUpdate];
    }
}

- (void)ex_sessionDidChange:(NSNotification *)__unused notification
{
    EXSession *session = [EXSession sharedSession];
    wq_log(@"EXTERNAL UI: sessao mudou estado=%ld modo=%ld", (long)session.state, (long)_mode);
    switch (_mode) {
        case EXRootModeLaunchChecking:
            [self ex_advanceFromLaunchState];
            break;
        case EXRootModeLaunchError:
            if (session.isAuthenticated && EXRootSessionGateIsOpen()) [self ex_showMainAnimated:YES];
            break;
        case EXRootModeLogin:
            if (session.isAuthenticated && EXRootSessionGateIsOpen()) [self ex_showMainAnimated:YES];
            break;
        case EXRootModeMain:
            if (session.state == EXSessionStateNeedsLogin) {
                // Logout (lastErrorMessage == nil) or 401/403 expiry (message set).
                NSString *message = session.lastErrorMessage;
                [self ex_showLoginWithMessage:message prefilledKey:nil];
            } else if (!EXRootSessionGateIsOpen() && session.state != EXSessionStateLoading) {
                // task-79: cert invalid / C hard tamper while already in Main.
                // A 401-triggered relogin goes through Loading, so we wait for
                // it to complete instead of flashing Login.
                wq_log(@"EXTERNAL UI: gate de sessao fechou em Main -> Login");
                [self ex_showLoginWithMessage:@"Sua sessão não pôde ser validada com segurança. Entre novamente."
                                prefilledKey:nil];
            }
            break;
        default:
            break;
    }
}

- (void)ex_appWillEnterForeground:(NSNotification *)__unused notification
{
    if (_mode != EXRootModeMain) return;
    if (!EXRootSessionGateIsOpen()) {
        [self ex_showLoginWithMessage:@"Sua sessão não pôde ser validada com segurança. Entre novamente."
                        prefilledKey:nil];
        return;
    }
    EXSession *session = [EXSession sharedSession];
    if (session.isBusy) return;
    wq_log(@"EXTERNAL UI: foreground -> revalidando sessao via /me");
    [session refreshWithCompletion:^(BOOL success, NSError *_Nullable error) {
        (void)success;
        (void)error;
        if (self->_mode == EXRootModeMain && !EXRootSessionGateIsOpen()) {
            [self ex_showLoginWithMessage:@"Sua sessão não pôde ser validada com segurança. Entre novamente."
                            prefilledKey:nil];
        }
    }];
}

@end
