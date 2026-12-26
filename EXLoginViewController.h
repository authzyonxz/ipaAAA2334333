//
//  EXLoginViewController.h
//  EXTERNAL IOS
//
//  Key-only login screen: wordmark, glass card, monospaced key field with
//  auto-formatting, ENTRAR button with loading state and inline PT-BR errors.
//  The form is key-only: the EXTERNAL API authenticates by key alone.
//
//  GPL-3.0-or-later. Base: WQ Files 0.9.75 (kolbicz/WQFiles, GPL-3.0).
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface EXLoginViewController : UIViewController

/// Optional key to pre-fill (read-only from EXKeychain by the root, when the
/// user chooses "Entrar com outra key" after an offline auto-login failure).
@property (nonatomic, copy, nullable) NSString *prefilledKey;
/// Optional PT-BR message shown as an inline error on first appearance (e.g.
/// "Sua sessão expirou. Entre novamente.").
@property (nonatomic, copy, nullable) NSString *initialMessage;
/// Called on the main thread after EXSession confirms the login.
@property (nonatomic, copy, nullable) void (^onAuthenticated)(void);

/// Shows (or clears, with nil) the inline PT-BR error.
- (void)showMessage:(nullable NSString *)message;

@end

NS_ASSUME_NONNULL_END
