//
//  EXBackgroundView.h
//  EXTERNAL IOS
//
//  Ambient black/white background: a static CAGradientLayer stack (near-black
//  gradient + soft top glow + bottom vignette) plus a light, GPU-composited
//  CAEmitterLayer field of white dust/bokeh. No CADisplayLink, no drawRect and
//  no per-frame Core Graphics work on the main thread.
//
//  HOTFIX (task-25): this replaces the previous 30 fps full-screen drawRect
//  canvas that was starving the main thread on device.
//
//  Accessibility / battery:
//   - Reduce Motion, Low Power Mode, `particlesEnabled = NO`, or a view that
//     is not in a window / app not active → a pre-rendered static particle
//     frame (the emitter is hidden and paused);
//   - the emitter pauses in background and resumes when active;
//   - never intercepts touches and is ignored by VoiceOver.
//
//  GPL-3.0-or-later. Base: WQ Files 0.9.75 (kolbicz/WQFiles, GPL-3.0).
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface EXBackgroundView : UIView

/// Defaults to YES. Setting NO freezes the field on the static frame (the
/// emitter is hidden and paused).
@property (nonatomic) BOOL particlesEnabled;

/// Re-renders the static frame and refreshes the emitter density/position.
- (void)refreshParticles;

/// task-86: re-applies the theme (gradients, glow, dots/emitter ink, static frame).
- (void)ex_applyTheme;

@end

NS_ASSUME_NONNULL_END
