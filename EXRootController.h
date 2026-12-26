//
//  EXRootController.h
//  EXTERNAL IOS
//
//  Root of the app: one persistent particle background + the state machine
//  Launch (auto-login with the Keychain credentials) → Login → MainTab
//  (Início / Conta) → back to Login on logout or session expiry.
//
//  `main.m` instantiates it with `[EXRootController new]`; it is a plain,
//  full-screen UIViewController with no navigation wrapper.
//
//  GPL-3.0-or-later. Base: WQ Files 0.9.75 (kolbicz/WQFiles, GPL-3.0).
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface EXRootController : UIViewController

@end

NS_ASSUME_NONNULL_END
