//
//  EXAccessViewController.h
//  EXTERNAL IOS
//
//  Custom, in-app access-activation flow (task-44; task-77 redesigned it as a
//  top in-app notification, EXNotificationBanner — no full-screen modal/scrim):
//  four stages — intro -> activating -> access activated -> friendly failure.
//  It replaces the old native UIAlertController ("Ativar acesso kernel?" +
//  reboot/freeze risk copy).
//
//  The overlay itself calls -[EXSession activateKernelAccessWithCompletion:]
//  exactly once, only after the user taps "Ativar acesso". It never retries
//  within the same launch: the single kernel attempt is owned by EXSession /
//  EXKernelExploit.
//
//  GPL-3.0-or-later. Base: WQ Files 0.9.75 (kolbicz/WQFiles, GPL-3.0).
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EXAccessFlowResult) {
    EXAccessFlowResultCancelled = 0,
    EXAccessFlowResultSuccess,
    EXAccessFlowResultFailure,
};

@interface EXAccessViewController : UIViewController

/// Called once after the overlay is dismissed (onFinish) with the outcome:
/// cancelled (X / "Agora não" on the intro), success ("Continuar" after the
/// access was activated) or failure ("Continuar" on the friendly failure).
@property (nonatomic, copy, nullable) void (^onFinish)(EXAccessFlowResult result);

/// task-77: when YES (a pending function toggle will run after a successful
/// activation), the "ACESSO ATIVADO" notification is suppressed — the pending
/// function's outcome is the ONE final confirmation (no two success screens).
@property (nonatomic) BOOL suppressSuccessNotification;

/// Presents the access flow as a top in-app notification in the host window.
- (void)presentFromViewController:(UIViewController *)viewController;

/// Dismisses the overlay and forwards to `onFinish` once.
- (void)dismissModalAnimated:(BOOL)animated
                  completion:(nullable void (^)(void))completion;

@end

/// Maps raw kernel warnings (which may include reboot/freeze diagnostics from
/// EXKernelExploit / EXSession) to the short, friendly fallback message used
/// in the Home/Account warning notice. Any other warning is returned as-is.
/// The raw technical diagnostic remains available in Conta's footer and logs.
FOUNDATION_EXPORT NSString *EXAccessUserFacingWarning(NSString *_Nullable rawWarning);

NS_ASSUME_NONNULL_END
