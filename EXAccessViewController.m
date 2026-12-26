//
//  EXAccessViewController.m
//  EXTERNAL IOS
//
//  task-77 (1.2.6) — "Liberar acesso" is now an in-app NOTIFICATION at the top
//  of the window (EXNotificationBanner), not a full-screen modal card:
//    intro      LIBERAR ACESSO  · Ativar acesso · Agora não
//    activating ATIVANDO ACESSO · spinner + indeterminate progress
//    success    ACESSO ATIVADO  · auto-dismiss 3.2 s
//    failure    NÃO FOI POSSÍVEL ATIVAR · tom de aviso · Continuar · auto 6.0 s
//
//  The overlay still calls -[EXSession activateKernelAccessWithCompletion:]
//  ONCE, only after the explicit "Ativar acesso" tap; never automatically and
//  never a second time in the same launch. Raw diagnostics stay in Conta/logs.
//
//  Single-surface / no duplicate: the banner presenter owns the only visible
//  notification; while activating it blocks touches behind (no scrim); the
//  success/failure notification is non-blocking and dismissible by tap/swipe,
//  its action, or the auto-dismiss timer. When a pending toggle follows the
//  access activation (`suppressSuccessNotification = YES`, set by Home), the
//  access success banner is NOT shown: the pending function's outcome is the
//  one final confirmation.
//
//  GPL-3.0-or-later. Base: WQ Files 0.9.75 (kolbicz/WQFiles, GPL-3.0).
//

#import "EXAccessViewController.h"
#import "EXNotificationBanner.h"
#import "EXTheme.h"
#import "EXSession.h"

typedef NS_ENUM(NSInteger, EXAccessStage) {
    EXAccessStageIntro = 0,
    EXAccessStageActivating,
    EXAccessStageSuccess,
    EXAccessStageFailure,
};

@interface EXAccessViewController ()
@end

@implementation EXAccessViewController {
    __weak UIView *_hostView;
    EXAccessStage _stage;
    EXAccessFlowResult _result;
    BOOL _didPresent;
    BOOL _didAnimateIn;
    BOOL _didStartActivation;
    BOOL _didClose;
    BOOL _didNotifyFinish;
}

- (instancetype)init
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        _result = EXAccessFlowResultCancelled;
        _stage = EXAccessStageIntro;
    }
    return self;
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
    self.view.accessibilityViewIsModal = YES;
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    (void)animated;
    _didAnimateIn = YES;
}

#pragma mark - Stage content

/// Builds the notification for the current stage and hands it to the central
/// single-surface presenter. Copy is the approved one (§15.16.2).
- (void)ex_applyStage:(EXAccessStage)stage animated:(BOOL)animated
{
    if (_didClose) return;
    _stage = stage;

    // Pending toggle flow: the access success banner is suppressed so the user
    // sees ONE final confirmation — the function outcome (INJETADO COM SUCESSO)
    // — instead of two consecutive success screens ("ACESSO ATIVADO" + modal).
    if (stage == EXAccessStageSuccess && self.suppressSuccessNotification) {
        [self ex_finishWithResult:EXAccessFlowResultSuccess animated:NO];
        return;
    }

    NSString *title = @"LIBERAR ACESSO";
    NSString *body = @"Libere o acesso ao Free Fire para usar as funções.";
    NSString *chip = nil;
    EXNotificationGlyphKind glyph = EXNotificationGlyphPower;
    NSMutableArray<EXNotificationAction *> *actions = [NSMutableArray array];
    BOOL progress = NO;
    BOOL blocking = YES;
    BOOL dismissOnTap = NO;
    BOOL dismissOnSwipe = YES;
    NSTimeInterval autoDismiss = 0.0;
    __weak typeof(self) weakSelf = self;

    switch (stage) {
        case EXAccessStageIntro: {
            break;
        }
        case EXAccessStageActivating: {
            title = @"ATIVANDO ACESSO";
            body = @"Isso pode levar alguns segundos. Mantenha o Free Fire fechado e não feche o app.";
            glyph = EXNotificationGlyphSpinner;
            progress = YES;
            dismissOnSwipe = NO;
            break;
        }
        case EXAccessStageSuccess: {
            title = @"ACESSO ATIVADO";
            body = @"Tudo pronto. O acesso ao Free Fire está liberado.";
            glyph = EXNotificationGlyphSuccess;
            blocking = NO;
            dismissOnTap = YES;
            autoDismiss = EXNotificationSuccessAutoDismiss;
            break;
        }
        case EXAccessStageFailure: {
            title = @"NÃO FOI POSSÍVEL\nATIVAR";
            body = @"Vamos usar o acesso alternativo. Você pode tentar de novo na próxima abertura do app.";
            chip = @"ROTA ALTERNATIVA";
            glyph = EXNotificationGlyphWarning;
            blocking = NO;
            dismissOnTap = YES;
            autoDismiss = EXNotificationFailureAutoDismiss;
            [actions addObject:[EXNotificationAction outlineActionWithTitle:@"Continuar" handler:^{
                [weakSelf ex_primaryTapped];
            }]];
            break;
        }
    }

    if (stage == EXAccessStageIntro) {
        [actions addObject:[EXNotificationAction primaryActionWithTitle:@"Ativar acesso" handler:^{
            [weakSelf ex_startActivation];
        }]];
        [actions addObject:[EXNotificationAction quietActionWithTitle:@"Agora não" handler:^{
            [weakSelf ex_secondaryTapped];
        }]];
    }

    // The title of the failure uses a line break for the two-line layout; the
    // notification banner renders it as one compact notification title.
    NSString *bannerTitle = [title stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    (void)animated; // the presenter morphs in place; the first show slides in.

    [[EXNotificationBanner sharedBanner] showFromOwner:self
                                                inView:_hostView
                                                 title:bannerTitle
                                               message:body
                                             glyphKind:glyph
                                          functionName:nil
                                                  chip:chip
                                               actions:actions
                                         showsProgress:progress
                                      autoDismissDelay:autoDismiss
                                         blockingTouches:blocking
                                           dismissOnTap:dismissOnTap
                                         dismissOnSwipe:dismissOnSwipe
                                              onDismiss:^(EXNotificationDismissReason reason) {
        [weakSelf ex_bannerDismissed:reason];
    }];
}

/// The banner was dismissed (auto timer, tap, swipe, action or replaced). Maps
/// the current stage to the legacy EXAccessFlowResult exactly once.
- (void)ex_bannerDismissed:(EXNotificationDismissReason)reason
{
    (void)reason;
    if (_didNotifyFinish) return;
    _didNotifyFinish = YES;
    if (!_didClose) {
        _didClose = YES;
        switch (_stage) {
            case EXAccessStageSuccess: _result = EXAccessFlowResultSuccess; break;
            case EXAccessStageFailure: _result = EXAccessFlowResultFailure; break;
            default: _result = EXAccessFlowResultCancelled; break;
        }
    }
    if (self.onFinish != nil) self.onFinish(_result);
}

#pragma mark - Actions

- (void)ex_primaryTapped
{
    if (_stage == EXAccessStageIntro) {
        [self ex_startActivation];
        return;
    }
    if (_stage == EXAccessStageSuccess) {
        [self ex_finishWithResult:EXAccessFlowResultSuccess animated:YES];
        return;
    }
    if (_stage == EXAccessStageFailure) {
        [self ex_finishWithResult:EXAccessFlowResultFailure animated:YES];
    }
}

- (void)ex_secondaryTapped
{
    if (_stage == EXAccessStageIntro) {
        [self ex_finishWithResult:EXAccessFlowResultCancelled animated:YES];
    }
}

/// Kept for API/flow compatibility (an explicit close is also a cancel on the
/// intro, a success after activation and a failure outcome otherwise). The
/// notification itself is dismissed by its actions, tap or swipe.
- (void)ex_xTapped
{
    switch (_stage) {
        case EXAccessStageIntro:
            [self ex_finishWithResult:EXAccessFlowResultCancelled animated:YES];
            break;
        case EXAccessStageSuccess:
            [self ex_finishWithResult:EXAccessFlowResultSuccess animated:YES];
            break;
        case EXAccessStageFailure:
            [self ex_finishWithResult:EXAccessFlowResultFailure animated:YES];
            break;
        case EXAccessStageActivating:
            break; // no cancel while the single attempt is running
    }
}

/// The single attempt: only reached from the explicit "Ativar acesso" tap.
- (void)ex_startActivation
{
    if (_didStartActivation || _stage != EXAccessStageIntro) return;
    _didStartActivation = YES;
    [self ex_applyStage:EXAccessStageActivating animated:YES];

    __weak typeof(self) weakSelf = self;
    [[EXSession sharedSession] activateKernelAccessWithCompletion:^(BOOL ready, NSError * _Nullable error) {
        (void)error; // raw diagnostics never go to the notification copy
        dispatch_async(dispatch_get_main_queue(), ^{
            EXAccessViewController *strongSelf = weakSelf;
            if (strongSelf == nil || strongSelf->_didClose) return;
            // task-74/77: the success/failure stage is final — a duplicated
            // completion must never replay the success banner ("ACESSO ATIVADO"
            // appears exactly once).
            if (strongSelf->_stage == EXAccessStageSuccess || strongSelf->_stage == EXAccessStageFailure) return;
            [strongSelf ex_applyStage:(ready ? EXAccessStageSuccess : EXAccessStageFailure) animated:YES];
        });
    }];
}

#pragma mark - Presentation / closing

- (void)presentFromViewController:(UIViewController *)viewController
{
    if (viewController == nil || _didPresent) return;
    _didPresent = YES;
    // task-77 fix (1.2.6): pass the controller's view (its .window is the
    // UIWindow itself; EXNotificationBanner resolves the window from it).
    // Passing viewController.view.window left hostView.window nil on device
    // and the banner returned silently, so tapping "Ativar acesso" showed
    // nothing and left _configuringAccess stuck.
    _hostView = viewController.view;
    _didAnimateIn = NO;
    [self ex_applyStage:EXAccessStageIntro animated:NO];
}

/// Finishes the flow with `result`: dismisses the notification (if still up)
/// and forwards to `onFinish` exactly once (via ex_bannerDismissed:).
- (void)ex_finishWithResult:(EXAccessFlowResult)result animated:(BOOL)animated
{
    if (_didClose) return;
    _didClose = YES;
    _result = result;
    EXNotificationBanner *banner = [EXNotificationBanner sharedBanner];
    if (banner.isPresenting) {
        __weak typeof(self) weakSelf = self;
        [banner dismissFromOwner:self animated:animated reason:EXNotificationDismissReasonProgrammatic completion:^{
            EXAccessViewController *strongSelf = weakSelf;
            if (strongSelf != nil && !strongSelf->_didNotifyFinish) {
                [strongSelf ex_bannerDismissed:EXNotificationDismissReasonProgrammatic];
            }
        }];
    } else {
        [self ex_bannerDismissed:EXNotificationDismissReasonProgrammatic];
    }
}

- (void)dismissModalAnimated:(BOOL)animated completion:(void (^)(void))completion
{
    if (_didNotifyFinish) {
        if (completion != nil) completion();
        return;
    }
    if (!_didClose) {
        _didClose = YES;
        switch (_stage) {
            case EXAccessStageSuccess: _result = EXAccessFlowResultSuccess; break;
            case EXAccessStageFailure: _result = EXAccessFlowResultFailure; break;
            default: _result = EXAccessFlowResultCancelled; break;
        }
    }
    EXNotificationBanner *banner = [EXNotificationBanner sharedBanner];
    if (banner.isPresenting) {
        [banner dismissFromOwner:self animated:animated reason:EXNotificationDismissReasonProgrammatic completion:completion];
    } else {
        [self ex_bannerDismissed:EXNotificationDismissReasonProgrammatic];
        if (completion != nil) completion();
    }
}

@end

#pragma mark - Friendly warning mapping

NSString *EXAccessUserFacingWarning(NSString *rawWarning)
{
    if (rawWarning.length == 0) return @"";
    // Kernel failures/timeouts carry raw diagnostics ("...reinicie-o...",
    // "travando...", "tempo esgotado..."). Never show those in the UI: map any
    // kernel-related warning to the short fallback copy; the technical detail
    // stays in Conta's footer (kernelDiagnosticText / kernel-debug.log).
    if ([rawWarning rangeOfString:@"kernel" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        return @"O acesso alternativo está em uso. Você pode tentar novamente na próxima abertura do app.";
    }
    return rawWarning;
}
