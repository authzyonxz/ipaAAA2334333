//
//  EXFunctionCardView.h
//  EXTERNAL IOS
//
//  One of the external-function cards (9 with HOLOGRAMA ARMAS, task-84): group glyph (task-73 rev.2: minimal
//  crosshair for SOMENTE HS / antenna-only for HS + ANTENA), name, state badge
//  and a custom 52×32 switch with a ≥44×44 hit area. No description label.
//  The card NEVER changes state by itself: it only asks its delegate to toggle,
//  and the Início screen re-applies the session/operation truth after that.
//
//  GPL-3.0-or-later. Base: WQ Files 0.9.75 (kolbicz/WQFiles, GPL-3.0).
//

#import <UIKit/UIKit.h>
#import "EXModels.h"

NS_ASSUME_NONNULL_BEGIN

@class EXFunctionCardView;

@protocol EXFunctionCardViewDelegate <NSObject>
@optional
/// The user tapped the toggle (or the card body) and wants to activate the
/// card when it is off, or deactivate it when it is on.
- (void)functionCardDidRequestToggle:(EXFunctionCardView *)card;
@end

/// Icon tile used by the function cards and by the "Função ativa" panel on
/// Conta. The glyph is drawn with Core Graphics from the same 24-unit geometry
/// as Design/Icons/svg/*.svg (rev.2): SOMENTE HS = minimal crosshair (ring +
/// 4 ticks + centre dot); HS + ANTENA = antenna only (tripod mast + emitter +
/// radio-wave arcs) — no crosshair on the antenna group; HOLOGRAMA ARMAS uses
/// a weapon + hologram-projection glyph (task-84).
typedef NS_ENUM(NSInteger, EXFunctionIconTileStyle) {
    EXFunctionIconTileStyleNormal = 0,
    EXFunctionIconTileStyleActive,
    EXFunctionIconTileStyleLocked,
};

@interface EXFunctionIconTileView : UIView

- (instancetype)initWithFunctionIdentifier:(NSString *)identifier
                                  iconName:(nullable NSString *)iconName
                                      size:(CGFloat)size;

@property (nonatomic) EXFunctionIconTileStyle tileStyle;

@end

@interface EXFunctionCardView : UIView

@property (nonatomic, weak, nullable) id<EXFunctionCardViewDelegate> delegate;

@property (nonatomic, strong, readonly) EXFunctionInfo *functionInfo;
@property (nonatomic, readonly, getter=isActive) BOOL active;
@property (nonatomic, readonly, getter=isBlocked) BOOL blocked;
@property (nonatomic, readonly, getter=isBusy) BOOL busy;
/// NO while an operation is running (all toggles are disabled).
@property (nonatomic) BOOL interactive;

- (instancetype)initWithFunction:(EXFunctionInfo *)function;

/// Applies the current model plus the operation state.
/// @param function      Current server model for this card (name, availability…).
/// @param active        YES when this function is the effective active one.
/// @param busyText      "ATIVANDO…" / "DESATIVANDO…" while this card is the
///                      target of an operation; nil otherwise.
/// @param busySwitchOn  Preview of the switch while busy (NO on activate,
///                      YES on deactivate).
/// @param interactive   NO while any operation is running.
- (void)applyFunction:(EXFunctionInfo *)function
               active:(BOOL)active
             busyText:(nullable NSString *)busyText
         busySwitchOn:(BOOL)busySwitchOn
          interactive:(BOOL)interactive;

@end

NS_ASSUME_NONNULL_END
