//
//  EXMainTabController.h
//  EXTERNAL IOS
//
//  The three-tab shell (Início / BYPASS / Conta) with the floating translucent tab bar
//  from the design (336×58 pt pill, 48 pt items, safe-area bottom + 10).
//  No UITabBarController: the custom bar gives the monochrome glass pill and
//  the ability to lock both tabs while a function operation is running.
//
//  GPL-3.0-or-later. Base: WQ Files 0.9.75 (kolbicz/WQFiles, GPL-3.0).
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface EXMainTabController : UIViewController

@property (nonatomic, readonly) NSInteger selectedIndex;

/// Switches between Início (0), BYPASS (1) and Conta (2) with a short cross-fade
/// (cross-dissolve is skipped when Reduce Motion is on).
- (void)selectTabAtIndex:(NSInteger)index animated:(BOOL)animated;

/// Locks / unlocks both tab buttons. Início calls this with NO while an
/// activate/deactivate operation is in progress and with YES when it ends.
- (void)setTabBarInteractionEnabled:(BOOL)enabled;

@end

NS_ASSUME_NONNULL_END
