//
//  EXSuccessModal.m
//  EXTERNAL IOS — task-77 (1.2.6)
//
//  The function outcome ("INJETADO COM SUCESSO" / "DESATIVADO COM SUCESSO" +
//  "ORIGINAL RESTAURADO") is now an in-app NOTIFICATION at the top of the
//  window (EXNotificationBanner), NOT a full-screen modal:
//    • function tile (mira / antena, from the function name) + status badge;
//    • title + body with the function name / restore copy;
//    • auto-dismiss 3.2 s, tap or swipe to dismiss — no scrim, no mandatory
//      FECHAR button; haptic + VoiceOver handled by the presenter.
//
//  The public API is unchanged: initWithKind:functionName:, onClose,
//  presentFromViewController:, dismissModalAnimated:completion:.
//  A duplicated finish/callback shows the SAME notification content again:
//  the central presenter renews the visible banner instead of stacking or
//  recreating it (single surface per action).
//
//  GPL-3.0-or-later.
//

#import "EXSuccessModal.h"
#import "EXNotificationBanner.h"
#import "EXTheme.h"

@implementation EXSuccessModal {
    __weak UIView *_hostView;
    BOOL _didPresent;
    BOOL _didAnimateIn;
    BOOL _didClose;
    BOOL _didNotifyClose;
}

- (instancetype)initWithKind:(EXSuccessModalKind)kind functionName:(NSString *)functionName
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _kind = kind;
        _functionName = [functionName copy];
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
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
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    (void)animated;
    _didAnimateIn = YES;
}

/// Builds the outcome notification. The literal titles with the line break are
/// kept here (tests/docs); the compact notification renders them on one line.
- (void)ex_presentNotification
{
    if (_didClose || _didPresent) return;
    _didPresent = YES;

    BOOL injected = (_kind == EXSuccessModalKindInjected);
    NSString *rawTitle = injected ? @"INJETADO\nCOM SUCESSO" : @"DESATIVADO\nCOM SUCESSO";
    NSString *title = [rawTitle stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    NSString *name = _functionName.length > 0 ? _functionName : @"A função";
    NSString *body = injected
        ? [NSString stringWithFormat:@"%@ foi injetado no Free Fire. Abra o jogo para aplicar.", name]
        : @"O arquivo original foi restaurado. O Free Fire voltou ao estado normal.";
    NSString *chip = injected ? nil : @"ORIGINAL RESTAURADO";
    EXNotificationGlyphKind glyph = injected ? EXNotificationGlyphFunction : EXNotificationGlyphRestore;

    __weak typeof(self) weakSelf = self;
    [[EXNotificationBanner sharedBanner] showFromOwner:self
                                                inView:_hostView
                                                 title:title
                                               message:body
                                             glyphKind:glyph
                                          functionName:_functionName
                                                  chip:chip
                                               actions:nil
                                         showsProgress:NO
                                      autoDismissDelay:EXNotificationSuccessAutoDismiss
                                         blockingTouches:NO
                                           dismissOnTap:YES
                                         dismissOnSwipe:YES
                                              onDismiss:^(EXNotificationDismissReason reason) {
        (void)reason;
        [weakSelf ex_bannerDismissed];
    }];
}

- (void)ex_bannerDismissed
{
    if (_didNotifyClose) return;
    _didNotifyClose = YES;
    _didClose = YES;
    if (self.onClose != nil) self.onClose();
}

- (void)presentFromViewController:(UIViewController *)viewController
{
    if (viewController == nil || _didPresent) return;
    // task-77 fix (1.2.6): pass the view, not the UIWindow (see
    // EXAccessViewController.presentFromViewController:).
    _hostView = viewController.view;
    [self ex_presentNotification];
}

- (void)dismissModalAnimated:(BOOL)animated completion:(void (^)(void))completion
{
    if (_didNotifyClose) {
        if (completion != nil) completion();
        return;
    }
    _didClose = YES;
    EXNotificationBanner *banner = [EXNotificationBanner sharedBanner];
    if (banner.isPresenting) {
        __weak typeof(self) weakSelf = self;
        [banner dismissFromOwner:self animated:animated reason:EXNotificationDismissReasonProgrammatic completion:^{
            EXSuccessModal *strongSelf = weakSelf;
            if (strongSelf != nil && !strongSelf->_didNotifyClose) [strongSelf ex_bannerDismissed];
            if (completion != nil) completion();
        }];
    } else {
        [self ex_bannerDismissed];
        if (completion != nil) completion();
    }
}

@end
