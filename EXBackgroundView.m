//
//  EXBackgroundView.m
//  EXTERNAL IOS
//
//  HOTFIX (task-25): replaces the 30 fps CADisplayLink + full-screen drawRect
//  canvas (which rebuilt three CGGradients and drew ~46 particles + bokeh
//  gradients + constellation lines on the main thread every frame) with:
//    - a static CAGradientLayer stack (base gradient, radial top glow, bottom
//      vignette) built once;
//    - a CAEmitterLayer with three light particle cells (~12 alive on iPhone,
//      ~17 on iPad), GPU-composited, no main-thread frame work;
//    - a pre-rendered static particle frame used for Reduce Motion / Low Power
//      Mode / `particlesEnabled = NO` / off-screen or background states.
//
//  GPL-3.0-or-later.
//

#import "EXBackgroundView.h"
#import "EXTheme.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

/// Base birth rates (particles per second) for the three emitter cells.
/// lifetime × birthRate ≈ alive particles: 10×0.5 + 12×0.4 + 13×0.2 ≈ 12.4
/// on the 390×844 baseline; the iPad density multiplier is capped at 1.4.
static const CGFloat EXDustFineBirthRate = 0.50;
static const CGFloat EXDustBrightBirthRate = 0.40;
static const CGFloat EXBokehBirthRate = 0.20;
static const CGFloat EXBaselineArea = 390.0 * 844.0;
static const CGFloat EXConstellationDistance = 92.0;

static CGFloat EXStaticRandom(uint32_t *state)
{
    *state = (*state) * 1664525u + 1013904223u;
    return (CGFloat)((*state >> 8) & 0xFFFFu) / 65535.0f;
}

@implementation EXBackgroundView {
    CAGradientLayer *_baseLayer;
    CAGradientLayer *_glowLayer;
    CAGradientLayer *_vignetteLayer;
    CAEmitterLayer *_emitterLayer;
    CALayer *_staticFieldLayer;
    UIImage *_particleDotImage;
    CGSize _staticFieldSize;
    BOOL _inBackground;
    BOOL _lowPower;
    BOOL _observersInstalled;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.opaque = YES;
        self.backgroundColor = [EXTheme background];
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        self.accessibilityElementsHidden = YES;
        self.clipsToBounds = YES;
        _particlesEnabled = YES;
        _inBackground = NO;
        _lowPower = NSProcessInfo.processInfo.isLowPowerModeEnabled;
        _staticFieldSize = CGSizeZero;

        // Static gradient stack (created once; only the frames change).
        _baseLayer = [CAGradientLayer layer];
        _baseLayer.type = kCAGradientLayerAxial;
        _baseLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:0.039 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithWhite:0.012 alpha:1.0].CGColor,
        ];
        _baseLayer.locations = @[@0.0, @1.0];
        _baseLayer.startPoint = CGPointMake(0.5, 0.0);
        _baseLayer.endPoint = CGPointMake(0.5, 1.0);
        [self.layer addSublayer:_baseLayer];

        _glowLayer = [CAGradientLayer layer];
        _glowLayer.type = kCAGradientLayerRadial;
        _glowLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.10].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.035].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        ];
        _glowLayer.locations = @[@0.0, @0.45, @1.0];
        _glowLayer.startPoint = CGPointMake(0.5, 0.02);
        _glowLayer.endPoint = CGPointMake(1.15, 0.95);
        [self.layer addSublayer:_glowLayer];

        _vignetteLayer = [CAGradientLayer layer];
        _vignetteLayer.type = kCAGradientLayerAxial;
        _vignetteLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:0.0 alpha:0.0].CGColor,
            (__bridge id)[UIColor colorWithWhite:0.0 alpha:0.48].CGColor,
        ];
        _vignetteLayer.locations = @[@0.0, @1.0];
        _vignetteLayer.startPoint = CGPointMake(0.5, 0.62);
        _vignetteLayer.endPoint = CGPointMake(0.5, 1.0);
        [self.layer addSublayer:_vignetteLayer];

        // Static fallback particle frame (hidden while the emitter is active).
        _particleDotImage = [self ex_makeParticleDotImage];
        _staticFieldLayer = [CALayer layer];
        _staticFieldLayer.contentsGravity = kCAGravityResize;
        _staticFieldLayer.hidden = YES;
        _staticFieldLayer.masksToBounds = YES;
        [self.layer addSublayer:_staticFieldLayer];

        _emitterLayer = [self ex_makeEmitterLayer];
        _emitterLayer.hidden = YES;
        [self.layer addSublayer:_emitterLayer];

        [self ex_applyTheme];
        [self ex_installObservers];
        [self ex_updateMotionState];
    }
    return self;
}

- (void)dealloc
{
    if (_observersInstalled) {
        [[NSNotificationCenter defaultCenter] removeObserver:self];
        _observersInstalled = NO;
    }
}

#pragma mark - Theme (task-86)

- (void)ex_applyTheme
{
    BOOL light = [EXTheme isLightTheme];
    self.backgroundColor = [EXTheme background];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (light) {
        // Papel (#F8F8F5 → #ECECE7), bokeh/linhas pretos discretos (design §15.24).
        _baseLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:0.972549 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithWhite:0.925490 alpha:1.0].CGColor,
        ];
        _glowLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:0.0 alpha:0.06].CGColor,
            (__bridge id)[UIColor colorWithWhite:0.0 alpha:0.02].CGColor,
            (__bridge id)[UIColor colorWithWhite:0.0 alpha:0.0].CGColor,
        ];
        _vignetteLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:0.0 alpha:0.0].CGColor,
            (__bridge id)[UIColor colorWithWhite:0.0 alpha:0.06].CGColor,
        ];
    } else {
        _baseLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:0.039 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithWhite:0.012 alpha:1.0].CGColor,
        ];
        _glowLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.10].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.035].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        ];
        _vignetteLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:0.0 alpha:0.0].CGColor,
            (__bridge id)[UIColor colorWithWhite:0.0 alpha:0.48].CGColor,
        ];
    }
    [CATransaction commit];

    // Re-create the dot sprite in ink (dark) / preto (light) and retint the
    // emitter cells — the old white bitmap cannot be tinted in-place reliably.
    _particleDotImage = [self ex_makeParticleDotImage];
    for (CAEmitterCell *cell in _emitterLayer.emitterCells) {
        cell.contents = (__bridge id)_particleDotImage.CGImage;
        cell.color = light ? [UIColor colorWithWhite:0.0 alpha:0.38].CGColor
                           : [UIColor colorWithWhite:1.0 alpha:0.90].CGColor;
    }
    [self refreshParticles];
}

#pragma mark - Public

- (void)setParticlesEnabled:(BOOL)particlesEnabled
{
    if (_particlesEnabled == particlesEnabled) return;
    _particlesEnabled = particlesEnabled;
    [self ex_updateMotionState];
}

- (void)refreshParticles
{
    CGSize size = self.bounds.size;
    if (size.width > 0.0 && size.height > 0.0) {
        _staticFieldSize = size;
        UIImage *image = [self ex_makeStaticFieldImageForSize:size];
        _staticFieldLayer.contents = (__bridge id)image.CGImage;
        [self ex_updateEmitterDensityForSize:size];
    }
    [self ex_updateMotionState];
}

#pragma mark - Observers

- (void)ex_installObservers
{
    if (_observersInstalled) return;
    _observersInstalled = YES;
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self
               selector:@selector(ex_appWillResignActive:)
                   name:UIApplicationWillResignActiveNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(ex_appDidBecomeActive:)
                   name:UIApplicationDidBecomeActiveNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(ex_accessibilityDidChange:)
                   name:UIAccessibilityReduceMotionStatusDidChangeNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(ex_powerStateDidChange:)
                   name:NSProcessInfoPowerStateDidChangeNotification
                 object:nil];
}

- (void)ex_appWillResignActive:(NSNotification *)__unused notification
{
    _inBackground = YES;
    [self ex_updateMotionState];
}

- (void)ex_appDidBecomeActive:(NSNotification *)__unused notification
{
    _inBackground = NO;
    _lowPower = NSProcessInfo.processInfo.isLowPowerModeEnabled;
    [self ex_updateMotionState];
}

- (void)ex_accessibilityDidChange:(NSNotification *)__unused notification
{
    [self ex_updateMotionState];
}

- (void)ex_powerStateDidChange:(NSNotification *)__unused notification
{
    _lowPower = NSProcessInfo.processInfo.isLowPowerModeEnabled;
    [self ex_updateMotionState];
}

#pragma mark - Lifecycle

- (void)didMoveToWindow
{
    [super didMoveToWindow];
    [self ex_updateMotionState];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    CGFloat width = CGRectGetWidth(bounds);
    CGFloat height = CGRectGetHeight(bounds);
    if (width <= 0.0 || height <= 0.0) return;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _baseLayer.frame = bounds;
    _glowLayer.frame = bounds;
    _vignetteLayer.frame = bounds;
    _staticFieldLayer.frame = bounds;
    _emitterLayer.frame = bounds;
    _emitterLayer.emitterPosition = CGPointMake(width * 0.5, height + 10.0);
    _emitterLayer.emitterSize = CGSizeMake(width * 1.16, 1.0);
    [CATransaction commit];

    if (fabs(width - _staticFieldSize.width) > 1.0 || fabs(height - _staticFieldSize.height) > 1.0) {
        _staticFieldSize = bounds.size;
        UIImage *image = [self ex_makeStaticFieldImageForSize:bounds.size];
        _staticFieldLayer.contents = (__bridge id)image.CGImage;
        [self ex_updateEmitterDensityForSize:bounds.size];
    }
}

- (void)ex_updateMotionState
{
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    BOOL shouldAnimate = self.particlesEnabled && !reduceMotion && !_lowPower && !_inBackground && self.window != nil && _emitterLayer != nil;
    _emitterLayer.hidden = !shouldAnimate;
    _emitterLayer.speed = shouldAnimate ? 1.0f : 0.0f;
    _staticFieldLayer.hidden = shouldAnimate;
}

#pragma mark - Emitter

- (CAEmitterLayer *)ex_makeEmitterLayer
{
    CAEmitterLayer *layer = [CAEmitterLayer layer];
    layer.emitterShape = kCAEmitterLayerLine;
    layer.emitterMode = kCAEmitterLayerSurface;
    layer.renderMode = kCAEmitterLayerAdditive;
    layer.preservesDepth = NO;
    layer.emitterDepth = 0.0;
    layer.birthRate = 1.0f;

    CAEmitterCell *dustFine = [self ex_makeCellWithBirthRate:EXDustFineBirthRate
                                                    lifetime:10.0 lifetimeRange:2.5
                                                    velocity:8.5 velocityRange:3.5
                                               emissionRange:0.38
                                                       scale:0.050 scaleRange:0.024
                                                    alphaSpeed:-0.035 alphaRange:0.30];
    CAEmitterCell *dustBright = [self ex_makeCellWithBirthRate:EXDustBrightBirthRate
                                                      lifetime:12.0 lifetimeRange:3.0
                                                      velocity:11.0 velocityRange:4.5
                                                 emissionRange:0.42
                                                         scale:0.072 scaleRange:0.032
                                                      alphaSpeed:-0.025 alphaRange:0.25];
    CAEmitterCell *bokeh = [self ex_makeCellWithBirthRate:EXBokehBirthRate
                                                 lifetime:13.0 lifetimeRange:3.0
                                                 velocity:4.5 velocityRange:2.0
                                            emissionRange:0.55
                                                    scale:0.150 scaleRange:0.070
                                                 alphaSpeed:-0.008 alphaRange:0.08];
    layer.emitterCells = @[dustFine, dustBright, bokeh];
    return layer;
}

- (CAEmitterCell *)ex_makeCellWithBirthRate:(CGFloat)birthRate
                                   lifetime:(CGFloat)lifetime
                              lifetimeRange:(CGFloat)lifetimeRange
                                   velocity:(CGFloat)velocity
                              velocityRange:(CGFloat)velocityRange
                              emissionRange:(CGFloat)emissionRange
                                      scale:(CGFloat)scale
                                 scaleRange:(CGFloat)scaleRange
                                 alphaSpeed:(CGFloat)alphaSpeed
                                 alphaRange:(CGFloat)alphaRange
{
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    cell.contents = (__bridge id)_particleDotImage.CGImage;
    cell.birthRate = (float)birthRate;
    cell.lifetime = (float)lifetime;
    cell.lifetimeRange = (float)lifetimeRange;
    cell.velocity = velocity;
    cell.velocityRange = velocityRange;
    cell.emissionLongitude = -(CGFloat)M_PI_2;
    cell.emissionRange = emissionRange;
    cell.yAcceleration = -1.1f;
    cell.xAcceleration = 0.0f;
    cell.scale = scale;
    cell.scaleRange = scaleRange;
    cell.scaleSpeed = 0.0015f;
    cell.alphaSpeed = (float)alphaSpeed;
    cell.alphaRange = (float)alphaRange;
    cell.spin = 0.0f;
    cell.spinRange = 0.0f;
    cell.color = [UIColor colorWithWhite:1.0 alpha:0.90].CGColor;
    return cell;
}

- (void)ex_updateEmitterDensityForSize:(CGSize)size
{
    NSArray<CAEmitterCell *> *cells = _emitterLayer.emitterCells;
    if (cells.count < 3) return;
    CGFloat area = MAX(1.0, size.width * size.height);
    CGFloat scale = sqrt(area / EXBaselineArea);
    CGFloat density = MAX(0.80, MIN(1.40, scale));
    cells[0].birthRate = (float)(EXDustFineBirthRate * density);
    cells[1].birthRate = (float)(EXDustBrightBirthRate * density);
    cells[2].birthRate = (float)(EXBokehBirthRate * density);
}

#pragma mark - Images

/// 64×64 soft white dot used by the emitter cells (created once).
- (UIImage *)ex_makeParticleDotImage
{
    CGSize size = CGSizeMake(64.0, 64.0);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0;
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *rendererContext) {
        CGContextRef ctx = rendererContext.CGContext;
        CGFloat ink = [EXTheme isLightTheme] ? 0.0 : 1.0;
        CGFloat components[20] = {
            ink, ink, ink, 1.00,
            ink, ink, ink, 0.80,
            ink, ink, ink, 0.28,
            ink, ink, ink, 0.06,
            ink, ink, ink, 0.00,
        };
        CGFloat locations[5] = {0.0, 0.35, 0.60, 0.85, 1.0};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, 5);
        if (gradient != NULL) {
            CGPoint center = CGPointMake(32.0, 32.0);
            CGContextDrawRadialGradient(ctx, gradient, center, 0.0, center, 32.0, kCGGradientDrawsAfterEndLocation);
            CGGradientRelease(gradient);
        }
        if (space != NULL) CGColorSpaceRelease(space);
    }];
}

/// Static frame used when motion is reduced / low power / particles disabled.
/// Drawn once per size change, never per frame.
- (UIImage *)ex_makeStaticFieldImageForSize:(CGSize)size
{
    if (size.width < 1.0 || size.height < 1.0) return nil;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = MIN(UIScreen.mainScreen.scale, 2.0);
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *rendererContext) {
        CGContextRef ctx = rendererContext.CGContext;
        if (ctx == NULL) return;
        uint32_t seed = 0x5EED2026u;
        enum { EXStaticDust = 26, EXStaticBokeh = 6 };
        CGPoint dust[EXStaticDust];
        CGFloat radii[EXStaticDust];
        CGFloat alphas[EXStaticDust];
        for (NSInteger i = 0; i < EXStaticDust; i++) {
            dust[i] = CGPointMake(EXStaticRandom(&seed) * size.width, EXStaticRandom(&seed) * size.height);
            radii[i] = 0.6 + EXStaticRandom(&seed) * 1.6;
            alphas[i] = 0.18 + EXStaticRandom(&seed) * 0.42;
        }

        // Constellation lines (up to two per dust, distance ≤ 92 pt, α ≤ .10).
        CGContextSetStrokeColorWithColor(ctx, [EXTheme textPrimary].CGColor);
        CGContextSetLineWidth(ctx, 0.6);
        CGContextSetLineCap(ctx, kCGLineCapRound);
        for (NSInteger i = 0; i < EXStaticDust; i++) {
            NSInteger bestOne = -1;
            NSInteger bestTwo = -1;
            CGFloat bestOneDistance = EXConstellationDistance;
            CGFloat bestTwoDistance = EXConstellationDistance;
            for (NSInteger j = i + 1; j < EXStaticDust; j++) {
                CGFloat dx = dust[j].x - dust[i].x;
                CGFloat dy = dust[j].y - dust[i].y;
                CGFloat distance = sqrt(dx * dx + dy * dy);
                if (distance <= EXConstellationDistance && distance > 0.0) {
                    if (distance < bestOneDistance) {
                        bestTwoDistance = bestOneDistance;
                        bestTwo = bestOne;
                        bestOneDistance = distance;
                        bestOne = j;
                    } else if (distance < bestTwoDistance) {
                        bestTwoDistance = distance;
                        bestTwo = j;
                    }
                }
            }
            NSInteger targets[2] = {bestOne, bestTwo};
            for (NSInteger slot = 0; slot < 2; slot++) {
                NSInteger target = targets[slot];
                if (target < 0) continue;
                CGFloat dx = dust[target].x - dust[i].x;
                CGFloat dy = dust[target].y - dust[i].y;
                CGFloat distance = sqrt(dx * dx + dy * dy);
                CGFloat alpha = 0.10 * MAX(0.0, MIN(1.0, 1.0 - distance / EXConstellationDistance));
                if (alpha <= 0.001) continue;
                CGContextSetAlpha(ctx, alpha);
                CGContextMoveToPoint(ctx, dust[i].x, dust[i].y);
                CGContextAddLineToPoint(ctx, dust[target].x, dust[target].y);
                CGContextStrokePath(ctx);
            }
        }

        // Bokeh (soft, very low alpha).
        CGContextSetFillColorWithColor(ctx, [EXTheme textPrimary].CGColor);
        for (NSInteger i = 0; i < EXStaticBokeh; i++) {
            CGFloat x = EXStaticRandom(&seed) * size.width;
            CGFloat y = EXStaticRandom(&seed) * size.height;
            CGFloat radius = 3.0 + EXStaticRandom(&seed) * 4.0;
            CGFloat alpha = 0.08 + EXStaticRandom(&seed) * 0.12;
            CGContextSetAlpha(ctx, alpha * 0.40);
            CGContextFillEllipseInRect(ctx, CGRectMake(x - radius * 1.7, y - radius * 1.7, radius * 3.4, radius * 3.4));
            CGContextSetAlpha(ctx, alpha);
            CGContextFillEllipseInRect(ctx, CGRectMake(x - radius, y - radius, radius * 2.0, radius * 2.0));
        }

        // Dust.
        for (NSInteger i = 0; i < EXStaticDust; i++) {
            CGContextSetAlpha(ctx, alphas[i] * 0.22);
            CGContextFillEllipseInRect(ctx, CGRectMake(dust[i].x - radii[i] * 2.1,
                                                        dust[i].y - radii[i] * 2.1,
                                                        radii[i] * 4.2,
                                                        radii[i] * 4.2));
            CGContextSetAlpha(ctx, alphas[i]);
            CGContextFillEllipseInRect(ctx, CGRectMake(dust[i].x - radii[i],
                                                        dust[i].y - radii[i],
                                                        radii[i] * 2.0,
                                                        radii[i] * 2.0));
        }
        CGContextSetAlpha(ctx, 1.0);
    }];
}

@end
