//
//  EXSuccessModal.h
//  EXTERNAL IOS
//
//  Outcome notification (task-77: top in-app notification, no full-screen
//  modal/scrim and no mandatory FECHAR button) shown ONLY after EXSession
//  confirms a verified write/restore: "INJETADO COM SUCESSO" /
//  "DESATIVADO COM SUCESSO" (+ "ORIGINAL RESTAURADO" chip). Auto-dismisses in
//  3.2 s; tap or swipe to dismiss.
//
//  GPL-3.0-or-later. Base: WQ Files 0.9.75 (kolbicz/WQFiles, GPL-3.0).
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EXSuccessModalKind) {
    EXSuccessModalKindInjected = 0,
    EXSuccessModalKindDeactivated,
};

@interface EXSuccessModal : UIViewController

@property (nonatomic, readonly) EXSuccessModalKind kind;
@property (nonatomic, copy, readonly, nullable) NSString *functionName;

/// Called once after the modal is dismissed through FECHAR or the X button.
@property (nonatomic, copy, nullable) void (^onClose)(void);

- (instancetype)initWithKind:(EXSuccessModalKind)kind
                functionName:(nullable NSString *)functionName;

/// Presents the outcome as a top in-app notification in the host window.
- (void)presentFromViewController:(UIViewController *)viewController;

/// Dismisses the modal and forwards to `onClose` once.
- (void)dismissModalAnimated:(BOOL)animated
                  completion:(nullable void (^)(void))completion;

@end

NS_ASSUME_NONNULL_END
