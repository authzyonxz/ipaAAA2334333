//
//  EXNotificationBanner.h
//  EXTERNAL IOS
//
//  task-77 (1.2.6): in-app notification banner (top of the window, no scrim,
//  no full-screen modal) + central single-surface presenter shared by the
//  access flow (EXAccessViewController) and the function outcome
//  (EXSuccessModal).
//
//  One banner visible at a time: a new request either renews the same banner
//  (same content), morphs it in place (same owner: next stage) or replaces it
//  in place (different notification) — never two stacked banners and never a
//  "disappear + reappear" flicker. Auto-dismiss, tap/swipe dismiss, actions,
//  progress and accessibility are handled here.
//
//  GPL-3.0-or-later.
//

#import <UIKit/UIKit.h>
#import "EXTheme.h"

NS_ASSUME_NONNULL_BEGIN

/// Visual leading glyph of the notification.
typedef NS_ENUM(NSInteger, EXNotificationGlyphKind) {
    EXNotificationGlyphPower = 0,   // access intro: power in a thin reticle ring
    EXNotificationGlyphSpinner,     // access activating: spinner + halo
    EXNotificationGlyphSuccess,     // white check seal (access activated)
    EXNotificationGlyphWarning,     // alert seal (access failed)
    EXNotificationGlyphFunction,    // function tile (mira/antena) + check badge
    EXNotificationGlyphRestore,     // function tile + restore badge
};

typedef NS_ENUM(NSInteger, EXNotificationDismissReason) {
    EXNotificationDismissReasonAuto = 0,
    EXNotificationDismissReasonTap,
    EXNotificationDismissReasonSwipe,
    EXNotificationDismissReasonAction,
    EXNotificationDismissReasonProgrammatic,
    EXNotificationDismissReasonReplaced,
};

FOUNDATION_EXPORT CGFloat const EXNotificationCornerRadius;        // 24
FOUNDATION_EXPORT CGFloat const EXNotificationMaxWidth;            // 366
FOUNDATION_EXPORT CGFloat const EXNotificationSideInset;           // 12
FOUNDATION_EXPORT CGFloat const EXNotificationTopInset;            // 8 (from safe area top)
FOUNDATION_EXPORT NSTimeInterval const EXNotificationSlideInDuration;   // 0.42
FOUNDATION_EXPORT NSTimeInterval const EXNotificationDismissDuration;   // 0.24
FOUNDATION_EXPORT NSTimeInterval const EXNotificationSuccessAutoDismiss; // 3.2
FOUNDATION_EXPORT NSTimeInterval const EXNotificationFailureAutoDismiss; // 6.0
FOUNDATION_EXPORT NSTimeInterval const EXNotificationActionAutoDismiss;  // 4.0

/// A compact button inside the notification (EXActionButton style).
@interface EXNotificationAction : NSObject
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, readonly) EXActionButtonStyle style;
@property (nonatomic, copy, readonly) void (^handler)(void);
+ (instancetype)primaryActionWithTitle:(NSString *)title handler:(void (^)(void))handler;
+ (instancetype)outlineActionWithTitle:(NSString *)title handler:(void (^)(void))handler;
+ (instancetype)quietActionWithTitle:(NSString *)title handler:(void (^)(void))handler;
@end

@interface EXNotificationBanner : NSObject

+ (instancetype)sharedBanner;

@property (nonatomic, readonly, getter=isPresenting) BOOL presenting;
/// Increments on every new presentation / morph / dismissal (tests + guards).
@property (nonatomic, readonly) NSUInteger presentationToken;

/// Presents — or updates in place — the single in-app notification at the top
/// of the window that hosts `hostView`.
///
/// - Same owner + same content (e.g. a duplicated callback): renews the
///   auto-dismiss timer and returns; nothing is removed/recreated/announced.
/// - Same owner + new content (next access stage): morphs the same card in
///   place (content crossfade + height change, slide-in is not replayed).
/// - Different content from another owner: replaces in place (never stacks);
///   the previous owner receives onDismiss(Replaced) asynchronously.
/// - `blockingTouches` YES: the transparent full-window host swallows touches
///   outside the card (intro/activating/failure still need a decision) with NO
///   dark scrim; NO: the screen below remains interactive (success/toasts).
- (void)showFromOwner:(nullable id)owner
               inView:(UIView *)hostView
                title:(NSString *)title
              message:(nullable NSString *)message
            glyphKind:(EXNotificationGlyphKind)glyphKind
         functionName:(nullable NSString *)functionName
                 chip:(nullable NSString *)chipText
              actions:(nullable NSArray<EXNotificationAction *> *)actions
        showsProgress:(BOOL)showsProgress
     autoDismissDelay:(NSTimeInterval)autoDismissDelay
        blockingTouches:(BOOL)blockingTouches
          dismissOnTap:(BOOL)dismissOnTap
        dismissOnSwipe:(BOOL)dismissOnSwipe
             onDismiss:(nullable void (^)(EXNotificationDismissReason reason))onDismiss;

/// Dismisses the notification owned by `owner` (nil = any owner). The owner's
/// onDismiss runs once with `reason`; `completion` runs after the animation.
- (void)dismissFromOwner:(nullable id)owner
                animated:(BOOL)animated
                  reason:(EXNotificationDismissReason)reason
              completion:(nullable void (^)(void))completion;

/// Removes any banner synchronously (no callbacks) — lifecycle/cleanup.
- (void)dismissImmediately;

@end

NS_ASSUME_NONNULL_END
