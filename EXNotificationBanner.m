//
//  EXNotificationBanner.m
//  EXTERNAL IOS — task-77 (1.2.7)
//
//  In-app notification at the top of the window (no scrim, no full-screen
//  modal). Exposes a central single-surface presenter (`EXNotificationBanner
//  sharedBanner`) used by EXAccessViewController and EXSuccessModal:
//    • one visible banner at a time; same content → renew timer (no flicker);
//    • same owner next stage → morph content in place;
//    • another notification → replace in place (never stack);
//    • slide-in spring 0.42 s / slide-out 0.24 s, auto-dismiss 3.2 s (success),
//      6.0 s (warning), progress bar for "ativando", countdown hairline,
//      tap/swipe dismiss, Reduce Motion always respected;
//    • VoiceOver: real labels + one announcement per new content + layout change.
//
//  GPL-3.0-or-later.
//

#import "EXNotificationBanner.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

CGFloat const EXNotificationCornerRadius = 24.0;
CGFloat const EXNotificationMaxWidth = 366.0;
CGFloat const EXNotificationSideInset = 12.0;
CGFloat const EXNotificationTopInset = 8.0;
NSTimeInterval const EXNotificationSlideInDuration = 0.42;
NSTimeInterval const EXNotificationDismissDuration = 0.24;
NSTimeInterval const EXNotificationSuccessAutoDismiss = 3.2;
NSTimeInterval const EXNotificationFailureAutoDismiss = 6.0;
NSTimeInterval const EXNotificationActionAutoDismiss = 4.0;

#pragma mark - EXNotificationAction

@implementation EXNotificationAction

+ (instancetype)actionWithTitle:(NSString *)title style:(EXActionButtonStyle)style handler:(void (^)(void))handler
{
    EXNotificationAction *a = [[EXNotificationAction alloc] init];
    a->_title = [title copy];
    a->_style = style;
    a->_handler = [handler copy];
    return a;
}

+ (instancetype)primaryActionWithTitle:(NSString *)title handler:(void (^)(void))handler
{
    return [self actionWithTitle:title style:EXActionButtonStylePrimary handler:handler];
}

+ (instancetype)outlineActionWithTitle:(NSString *)title handler:(void (^)(void))handler
{
    return [self actionWithTitle:title style:EXActionButtonStyleOutline handler:handler];
}

+ (instancetype)quietActionWithTitle:(NSString *)title handler:(void (^)(void))handler
{
    return [self actionWithTitle:title style:EXActionButtonStyleQuiet handler:handler];
}

@end

#pragma mark - tiny block target for action buttons

@interface EXNotificationButtonTarget : NSObject
@property (nonatomic, copy) void (^handler)(void);
- (void)fire;
@end

@implementation EXNotificationButtonTarget
- (void)fire { if (self.handler != nil) self.handler(); }
@end

#pragma mark - function glyph (same 24-unit geometry as task-73)

static void EXNBDrawCrosshair(CGContextRef ctx)
{
    CGContextSetLineWidth(ctx, 1.65);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(12.0 - 7.8, 12.0 - 7.8, 15.6, 15.6));
    CGContextFillEllipseInRect(ctx, CGRectMake(12.0 - 1.5, 12.0 - 1.5, 3.0, 3.0));
    CGContextMoveToPoint(ctx, 12.0, 1.1);  CGContextAddLineToPoint(ctx, 12.0, 4.5);
    CGContextMoveToPoint(ctx, 12.0, 19.5); CGContextAddLineToPoint(ctx, 12.0, 22.9);
    CGContextMoveToPoint(ctx, 1.1, 12.0);  CGContextAddLineToPoint(ctx, 4.5, 12.0);
    CGContextMoveToPoint(ctx, 19.5, 12.0); CGContextAddLineToPoint(ctx, 22.9, 12.0);
    CGContextStrokePath(ctx);
}

static void EXNBDrawAntenna(CGContextRef ctx)
{
    CGContextSetLineWidth(ctx, 1.65);
    CGContextMoveToPoint(ctx, 12.0, 20.2); CGContextAddLineToPoint(ctx, 12.0, 7.4);
    CGContextStrokePath(ctx);
    CGContextMoveToPoint(ctx, 12.0, 19.2); CGContextAddLineToPoint(ctx, 8.5, 22.2);
    CGContextMoveToPoint(ctx, 12.0, 19.2); CGContextAddLineToPoint(ctx, 15.5, 22.2);
    CGContextMoveToPoint(ctx, 9.3, 20.8);  CGContextAddLineToPoint(ctx, 14.7, 20.8);
    CGContextStrokePath(ctx);
    CGContextFillEllipseInRect(ctx, CGRectMake(12.0 - 1.35, 6.4 - 1.35, 2.7, 2.7));
    const CGFloat half = 44.0 * M_PI / 180.0;
    for (NSUInteger i = 0; i < 2; i++) {
        CGFloat radius = (i == 0) ? 4.1 : 7.4;
        CGContextAddArc(ctx, 12.0, 6.4, radius, -half, half, 0);
        CGContextStrokePath(ctx);
        CGContextAddArc(ctx, 12.0, 6.4, radius, (CGFloat)M_PI - half, (CGFloat)M_PI + half, 0);
        CGContextStrokePath(ctx);
    }
}

/// task-90/84 — HOLOGRAMA ARMAS no banner de sucesso: mesma arma + projeção
/// holográfica do card (24-unit, traço 1.55/1.35).
static void EXNBDrawWeapon(CGContextRef ctx)
{
    CGContextSetLineWidth(ctx, 1.55);
    CGContextMoveToPoint(ctx, 3.4, 8.2);
    CGContextAddLineToPoint(ctx, 20.4, 8.2);
    CGContextAddQuadCurveToPoint(ctx, 21.4, 8.2, 21.4, 9.2);
    CGContextAddLineToPoint(ctx, 21.4, 10.3);
    CGContextAddLineToPoint(ctx, 13.0, 10.3);
    CGContextStrokePath(ctx);
    CGContextMoveToPoint(ctx, 13.0, 10.3);
    CGContextAddLineToPoint(ctx, 13.0, 11.6);
    CGContextAddLineToPoint(ctx, 11.7, 18.6);
    CGContextAddLineToPoint(ctx, 8.2, 18.6);
    CGContextAddLineToPoint(ctx, 9.4, 11.6);
    CGContextAddLineToPoint(ctx, 7.2, 11.6);
    CGContextAddLineToPoint(ctx, 7.2, 10.3);
    CGContextStrokePath(ctx);
    CGContextAddArc(ctx, 12.7, 11.9, 2.6, 0.10 * M_PI, 0.80 * M_PI, 0);
    CGContextStrokePath(ctx);
    CGContextSetLineWidth(ctx, 1.35);
    CGContextMoveToPoint(ctx, 12.0, 2.2);
    CGContextAddLineToPoint(ctx, 14.2, 4.5);
    CGContextAddLineToPoint(ctx, 12.0, 6.8);
    CGContextAddLineToPoint(ctx, 9.8, 4.5);
    CGContextClosePath(ctx);
    CGContextStrokePath(ctx);
    CGContextMoveToPoint(ctx, 9.0, 8.0);
    CGContextAddLineToPoint(ctx, 10.6, 5.9);
    CGContextMoveToPoint(ctx, 15.0, 8.0);
    CGContextAddLineToPoint(ctx, 13.4, 5.9);
    CGContextMoveToPoint(ctx, 12.0, 6.9);
    CGContextAddLineToPoint(ctx, 12.0, 8.1);
    CGContextStrokePath(ctx);
    CGContextFillEllipseInRect(ctx, CGRectMake(12.0 - 0.8, 4.5 - 0.8, 1.6, 1.6));
}

static void EXNBDrawFunctionGlyph(CGContextRef ctx, BOOL antenna, BOOL weapon, CGRect rect, UIColor *color)
{
    if (ctx == NULL || rect.size.width <= 0.0 || rect.size.height <= 0.0) return;
    CGFloat unit = MIN(rect.size.width, rect.size.height) / 24.0;
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, CGRectGetMidX(rect) - 12.0 * unit, CGRectGetMidY(rect) - 12.0 * unit);
    CGContextScaleCTM(ctx, unit, unit);
    CGContextSetStrokeColorWithColor(ctx, color.CGColor);
    CGContextSetFillColorWithColor(ctx, color.CGColor);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    if (weapon) EXNBDrawWeapon(ctx);
    else if (antenna) EXNBDrawAntenna(ctx);
    else EXNBDrawCrosshair(ctx);
    CGContextRestoreGState(ctx);
}

#pragma mark - EXNotificationGlyphView (40 pt status icon)

@interface EXNotificationGlyphView : UIView
- (void)configureKind:(EXNotificationGlyphKind)kind
         functionName:(nullable NSString *)functionName
             animated:(BOOL)animated
         reduceMotion:(BOOL)reduceMotion;
@end

@implementation EXNotificationGlyphView {
    EXNotificationGlyphKind _kind;
    BOOL _antenna;
    BOOL _weapon;
    UIImageView *_symbolView;
    EXRingSpinnerView *_spinner;
    UIView *_badgeView;
    UIImageView *_badgeIcon;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        self.accessibilityElementsHidden = YES;
        self.contentMode = UIViewContentModeRedraw;
        [self.widthAnchor constraintEqualToConstant:40.0].active = YES;
        [self.heightAnchor constraintEqualToConstant:40.0].active = YES;

        _symbolView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _symbolView.contentMode = UIViewContentModeCenter;
        _symbolView.userInteractionEnabled = NO;
        [self addSubview:_symbolView];

        _spinner = [[EXRingSpinnerView alloc] initWithDiameter:22.0 lineWidth:2.2];
        _spinner.hidden = YES;
        _spinner.spinning = NO;
        _spinner.userInteractionEnabled = NO;
        [self addSubview:_spinner];

        _badgeView = [[UIView alloc] initWithFrame:CGRectZero];
        _badgeView.backgroundColor = [EXTheme inverseBackground];
        _badgeView.layer.cornerRadius = 9.0;
        _badgeView.layer.cornerCurve = kCACornerCurveContinuous;
        _badgeView.userInteractionEnabled = NO;
        _badgeView.hidden = YES;
        [self addSubview:_badgeView];

        _badgeIcon = [[UIImageView alloc] initWithFrame:CGRectZero];
        _badgeIcon.contentMode = UIViewContentModeCenter;
        _badgeIcon.tintColor = [EXTheme inverseText];
        _badgeIcon.userInteractionEnabled = NO;
        [_badgeView addSubview:_badgeIcon];
    }
    return self;
}

- (void)configureKind:(EXNotificationGlyphKind)kind
         functionName:(NSString *)functionName
             animated:(BOOL)animated
         reduceMotion:(BOOL)reduceMotion
{
    _kind = kind;
    NSString *upperName = [functionName uppercaseString] ?: @"";
    _antenna = [upperName rangeOfString:@"ANTENA"].location != NSNotFound;
    _weapon = [upperName rangeOfString:@"HOLOGRAMA"].location != NSNotFound;
    _symbolView.hidden = YES;
    _spinner.hidden = YES;
    _spinner.spinning = NO;
    _badgeView.hidden = YES;
    _symbolView.transform = CGAffineTransformIdentity;
    self.transform = CGAffineTransformIdentity;
    self.alpha = 1.0;

    NSString *symbol = nil;
    NSString *fallback = nil;
    CGFloat pointSize = 17.0;
    UIFontWeight weight = UIFontWeightSemibold;
    UIColor *tint = [EXTheme textPrimary];
    switch (kind) {
        case EXNotificationGlyphPower:
            symbol = @"power"; fallback = @"power"; pointSize = 17.0;
            break;
        case EXNotificationGlyphSpinner:
            _spinner.hidden = NO;
            _spinner.spinning = YES;
            break;
        case EXNotificationGlyphSuccess:
            symbol = @"checkmark"; fallback = @"checkmark.circle"; pointSize = 18.0;
            weight = UIFontWeightBold;
            tint = [EXTheme inverseText];   // black check on the white seal
            break;
        case EXNotificationGlyphWarning:
            symbol = @"exclamationmark.triangle.fill"; fallback = @"exclamationmark.triangle";
            pointSize = 16.0;
            break;
        case EXNotificationGlyphFunction:
            _badgeView.hidden = NO;
            _badgeIcon.image = [EXTheme symbolNamed:@"checkmark" fallback:@"checkmark.circle"
                                          pointSize:10.0 weight:UIFontWeightBold];
            break;
        case EXNotificationGlyphRestore:
            _badgeView.hidden = NO;
            _badgeIcon.image = [EXTheme symbolNamed:@"arrow.counterclockwise" fallback:@"arrow.uturn.backward"
                                          pointSize:10.0 weight:UIFontWeightBold];
            break;
    }
    if (symbol != nil) {
        _symbolView.hidden = NO;
        _symbolView.tintColor = tint;
        _symbolView.image = [EXTheme symbolNamed:symbol fallback:fallback pointSize:pointSize weight:weight];
    }
    [self setNeedsDisplay];
    [self setNeedsLayout];

    if (animated && !reduceMotion && kind == EXNotificationGlyphSuccess) {
        self.transform = CGAffineTransformMakeScale(0.55, 0.55);
        self.alpha = 0.0;
        [UIView animateWithDuration:0.46
                              delay:0.04
             usingSpringWithDamping:0.62
              initialSpringVelocity:0.7
                            options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                         animations:^{
            self.transform = CGAffineTransformIdentity;
            self.alpha = 1.0;
        } completion:nil];
    }
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    CGPoint center = CGPointMake(size.width / 2.0, size.height / 2.0);
    _symbolView.frame = CGRectMake(center.x - 14.0, center.y - 14.0, 28.0, 28.0);
    _spinner.frame = CGRectMake(center.x - 11.0, center.y - 11.0, 22.0, 22.0);
    _badgeView.frame = CGRectMake(size.width - 19.0, size.height - 19.0, 18.0, 18.0);
    _badgeIcon.frame = CGRectMake(4.0, 4.0, 10.0, 10.0);
}

- (void)drawRect:(CGRect)rect
{
    (void)rect;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx == NULL) return;
    CGPoint c = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);

    switch (_kind) {
        case EXNotificationGlyphPower: {
            // Thin reticle ring + 4 ticks + centre power glyph (intro).
            CGContextSetStrokeColorWithColor(ctx, [EXTheme inkWithAlpha:0.42].CGColor);
            CGContextSetLineWidth(ctx, 1.4);
            CGContextStrokeEllipseInRect(ctx, CGRectMake(c.x - 16.6, c.y - 16.6, 33.2, 33.2));
            CGContextSetStrokeColorWithColor(ctx, [EXTheme inkWithAlpha:0.64].CGColor);
            CGContextMoveToPoint(ctx, c.x, c.y - 19.8); CGContextAddLineToPoint(ctx, c.x, c.y - 17.6);
            CGContextMoveToPoint(ctx, c.x, c.y + 17.6); CGContextAddLineToPoint(ctx, c.x, c.y + 19.8);
            CGContextMoveToPoint(ctx, c.x - 19.8, c.y); CGContextAddLineToPoint(ctx, c.x - 17.6, c.y);
            CGContextMoveToPoint(ctx, c.x + 17.6, c.y); CGContextAddLineToPoint(ctx, c.x + 19.8, c.y);
            CGContextStrokePath(ctx);
            break;
        }
        case EXNotificationGlyphSpinner: {
            CGContextSetStrokeColorWithColor(ctx, [EXTheme inkWithAlpha:0.24].CGColor);
            CGContextSetLineWidth(ctx, 1.4);
            CGContextStrokeEllipseInRect(ctx, CGRectMake(c.x - 16.6, c.y - 16.6, 33.2, 33.2));
            CGContextSetStrokeColorWithColor(ctx, [EXTheme inkWithAlpha:0.10].CGColor);
            CGContextStrokeEllipseInRect(ctx, CGRectMake(c.x - 10.5, c.y - 10.5, 21.0, 21.0));
            break;
        }
        case EXNotificationGlyphSuccess: {
            // White seal with a black check — the celebratory mark.
            CGContextSetFillColorWithColor(ctx, [EXTheme inverseBackground].CGColor);
            CGContextFillEllipseInRect(ctx, CGRectMake(c.x - 17.0, c.y - 17.0, 34.0, 34.0));
            CGContextSetStrokeColorWithColor(ctx, [EXTheme inkWithAlpha:0.26].CGColor);
            CGContextSetLineWidth(ctx, 1.3);
            CGContextStrokeEllipseInRect(ctx, CGRectMake(c.x - 19.5, c.y - 19.5, 39.0, 39.0));
            break;
        }
        case EXNotificationGlyphWarning: {
            CGContextSetFillColorWithColor(ctx, [EXTheme inkWithAlpha:0.07].CGColor);
            CGContextFillEllipseInRect(ctx, CGRectMake(c.x - 17.0, c.y - 17.0, 34.0, 34.0));
            CGContextSetStrokeColorWithColor(ctx, [EXTheme inkWithAlpha:0.40].CGColor);
            CGContextSetLineWidth(ctx, 1.4);
            CGContextStrokeEllipseInRect(ctx, CGRectMake(c.x - 17.0, c.y - 17.0, 34.0, 34.0));
            // Broken outer orbit (gap at the bottom) — "interrupted".
            CGContextSetStrokeColorWithColor(ctx, [EXTheme inkWithAlpha:0.22].CGColor);
            CGContextSetLineWidth(ctx, 1.2);
            CGContextAddArc(ctx, c.x, c.y, 19.4, 2.40, 6.60, 0);  // 137° → 378°
            CGContextStrokePath(ctx);
            break;
        }
        case EXNotificationGlyphFunction:
        case EXNotificationGlyphRestore: {
            UIBezierPath *tile = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(self.bounds, 1.5, 1.5)
                                                               cornerRadius:11.5];
            [[EXTheme inkWithAlpha:0.10] setFill];
            [tile fill];
            [[EXTheme inkWithAlpha:0.24] setStroke];
            tile.lineWidth = 1.2;
            [tile stroke];
            EXNBDrawFunctionGlyph(ctx, _antenna, _weapon, CGRectMake(c.x - 11.0, c.y - 11.0, 22.0, 22.0), [EXTheme textPrimary]);
            break;
        }
    }
}

@end

#pragma mark - EXNotificationProgressView (4 pt indeterminate track)

@interface EXNotificationProgressView : UIView
- (void)setAnimating:(BOOL)animating reduceMotion:(BOOL)reduceMotion;
@end

@implementation EXNotificationProgressView {
    UIView *_track;
    UIView *_segment;
    BOOL _animating;
    BOOL _reduceMotion;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = YES;
        self.layer.cornerRadius = 2.0;
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.isAccessibilityElement = NO;
        [self.heightAnchor constraintEqualToConstant:4.0].active = YES;

        _track = [[UIView alloc] initWithFrame:CGRectZero];
        _track.backgroundColor = [EXTheme inkWithAlpha:0.11];
        _track.userInteractionEnabled = NO;
        [self addSubview:_track];

        _segment = [[UIView alloc] initWithFrame:CGRectZero];
        _segment.backgroundColor = [EXTheme textPrimary];
        _segment.layer.cornerRadius = 2.0;
        _segment.userInteractionEnabled = NO;
        [_track addSubview:_segment];
    }
    return self;
}

- (void)setAnimating:(BOOL)animating reduceMotion:(BOOL)reduceMotion
{
    _animating = animating;
    _reduceMotion = reduceMotion;
    [_segment.layer removeAllAnimations];
    _segment.transform = CGAffineTransformIdentity;
    [self setNeedsLayout];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    _track.frame = CGRectMake(0.0, 0.0, w, h);
    CGFloat segW = MAX(28.0, w * 0.34);
    _segment.layer.cornerRadius = h / 2.0;
    _segment.frame = CGRectMake((w - segW) / 2.0, 0.0, segW, h);
    [_segment.layer removeAllAnimations];
    if (_animating && !_reduceMotion && w > 0.0) {
        CGFloat travel = w * 0.30;
        _segment.transform = CGAffineTransformMakeTranslation(-travel, 0.0);
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            EXNotificationProgressView *s = weakSelf;
            if (s == nil || !s->_animating || s->_reduceMotion) return;
            [UIView animateWithDuration:1.15
                                  delay:0.0
                                options:(UIViewAnimationOptionRepeat | UIViewAnimationOptionAutoreverse |
                                         UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAllowUserInteraction)
                             animations:^{
                s->_segment.transform = CGAffineTransformMakeTranslation(travel, 0.0);
            } completion:nil];
        });
    }
}

@end

#pragma mark - EXNotificationCardView

@interface EXNotificationCardView : UIView
@property (nonatomic, readonly, nullable) UIView *contentRoot;
- (void)updateWithTitle:(NSString *)title
                message:(nullable NSString *)message
              glyphKind:(EXNotificationGlyphKind)glyphKind
           functionName:(nullable NSString *)functionName
                   chip:(nullable NSString *)chipText
                actions:(nullable NSArray<EXNotificationAction *> *)actions
          showsProgress:(BOOL)showsProgress
           reduceMotion:(BOOL)reduceMotion;
- (void)startCountdownWithDuration:(NSTimeInterval)duration reduceMotion:(BOOL)reduceMotion;
- (void)stopCountdown;
@end

@implementation EXNotificationCardView {
    CAGradientLayer *_fillLayer;
    CAGradientLayer *_sheenLayer;
    CAGradientLayer *_edgeLayer;
    UIView *_contentRoot;
    UIView *_countdown;
    EXNotificationProgressView *_progressView;
    NSMutableArray<EXNotificationButtonTarget *> *_targets;
    CGFloat _contentBottomInset;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.layer.cornerRadius = EXNotificationCornerRadius;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.masksToBounds = NO;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [EXTheme inkWithAlpha:0.17].CGColor;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.60f;
        self.layer.shadowRadius = 24.0;
        self.layer.shadowOffset = CGSizeMake(0.0, 12.0);

        _fillLayer = [CAGradientLayer layer];
        _fillLayer.cornerRadius = EXNotificationCornerRadius;
        _fillLayer.cornerCurve = kCACornerCurveContinuous;
        _fillLayer.masksToBounds = YES;
        _fillLayer.colors = [EXTheme isLightTheme]
            ? @[(__bridge id)[EXTheme surface].CGColor,
                (__bridge id)[UIColor colorWithWhite:0.985 alpha:1.0].CGColor]
            : @[(__bridge id)[UIColor colorWithWhite:0.105 alpha:0.985].CGColor,
                (__bridge id)[UIColor colorWithWhite:0.038 alpha:0.99].CGColor];
        _fillLayer.startPoint = CGPointMake(0.5, 0.0);
        _fillLayer.endPoint = CGPointMake(0.5, 1.0);
        [self.layer addSublayer:_fillLayer];

        _sheenLayer = [CAGradientLayer layer];
        _sheenLayer.type = kCAGradientLayerRadial;
        _sheenLayer.cornerRadius = EXNotificationCornerRadius;
        _sheenLayer.cornerCurve = kCACornerCurveContinuous;
        _sheenLayer.masksToBounds = YES;
        _sheenLayer.colors = @[
            (__bridge id)[EXTheme inkWithAlpha:0.10].CGColor,
            (__bridge id)[EXTheme inkWithAlpha:0.0].CGColor,
        ];
        _sheenLayer.locations = @[@0.0, @0.60];
        _sheenLayer.startPoint = CGPointMake(0.0, 0.0);
        _sheenLayer.endPoint = CGPointMake(1.0, 0.85);
        [self.layer addSublayer:_sheenLayer];

        _targets = [NSMutableArray array];
        _contentBottomInset = 14.0;

        _countdown = [[UIView alloc] initWithFrame:CGRectZero];
        _countdown.translatesAutoresizingMaskIntoConstraints = NO;
        _countdown.backgroundColor = [EXTheme inkWithAlpha:0.46];
        _countdown.layer.cornerRadius = 1.0;
        _countdown.userInteractionEnabled = NO;
        _countdown.hidden = YES;
        _countdown.accessibilityElementsHidden = YES;
        _countdown.isAccessibilityElement = NO;
        [self addSubview:_countdown];
        [NSLayoutConstraint activateConstraints:@[
            [_countdown.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:20.0],
            [_countdown.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-20.0],
            [_countdown.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-5.0],
            [_countdown.heightAnchor constraintEqualToConstant:2.0],
        ]];
    }
    return self;
}

- (UIView *)contentRoot { return _contentRoot; }

- (void)layoutSubviews
{
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fillLayer.frame = self.bounds;
    _sheenLayer.frame = self.bounds;
    [CATransaction commit];
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds
                                                       cornerRadius:EXNotificationCornerRadius].CGPath;
    self.layer.shadowOpacity = 0.60f;
    self.layer.shadowColor = [UIColor blackColor].CGColor;
}

- (void)updateWithTitle:(NSString *)title
                message:(NSString *)message
              glyphKind:(EXNotificationGlyphKind)glyphKind
           functionName:(NSString *)functionName
                   chip:(NSString *)chipText
                actions:(NSArray<EXNotificationAction *> *)actions
          showsProgress:(BOOL)showsProgress
           reduceMotion:(BOOL)reduceMotion
{
    if (_contentRoot != nil) [_contentRoot removeFromSuperview];
    [_targets removeAllObjects];
    _progressView = nil;
    BOOL hasActions = actions.count > 0;

    UIView *root = [[UIView alloc] initWithFrame:CGRectZero];
    root.translatesAutoresizingMaskIntoConstraints = NO;
    root.backgroundColor = [UIColor clearColor];
    [self addSubview:root];
    _contentRoot = root;

    EXNotificationGlyphView *glyph = [[EXNotificationGlyphView alloc] initWithFrame:CGRectZero];
    [glyph configureKind:glyphKind functionName:functionName animated:YES reduceMotion:reduceMotion];

    EXLabel *titleLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCallout];
    titleLabel.exBasePointSize = 15.5;
    titleLabel.numberOfLines = 0;
    titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
    titleLabel.textColor = [EXTheme textPrimary];
    titleLabel.accessibilityTraits = UIAccessibilityTraitHeader;
    [titleLabel applyText:title color:[EXTheme textPrimary]];

    EXLabel *messageLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    messageLabel.exBasePointSize = 12.5;
    messageLabel.numberOfLines = 0;
    messageLabel.lineBreakMode = NSLineBreakByWordWrapping;
    [messageLabel applyText:(message.length > 0 ? message : @"") color:[EXTheme textSecondary]];

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, messageLabel]];
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.alignment = UIStackViewAlignmentLeading;
    textStack.spacing = 0.0;
    textStack.translatesAutoresizingMaskIntoConstraints = NO;
    [textStack setCustomSpacing:3.0 afterView:titleLabel];
    [textStack setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    if (chipText.length > 0) {
        NSString *chipSymbol = @"checkmark";
        if (glyphKind == EXNotificationGlyphWarning) chipSymbol = @"arrow.right";
        else if (glyphKind == EXNotificationGlyphRestore) chipSymbol = @"checkmark.shield";
        EXBadgeView *chip = [[EXBadgeView alloc] initWithText:chipText symbolName:chipSymbol style:EXBadgeStyleOutline];
        [chip setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [textStack addArrangedSubview:chip];
        [textStack setCustomSpacing:7.0 afterView:messageLabel];
    }

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[glyph, textStack]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentTop;
    row.spacing = 10.0;
    row.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *outer = [[UIStackView alloc] initWithArrangedSubviews:@[row]];
    outer.axis = UILayoutConstraintAxisVertical;
    outer.alignment = UIStackViewAlignmentFill;
    outer.spacing = 0.0;
    outer.translatesAutoresizingMaskIntoConstraints = NO;

    if (showsProgress) {
        _progressView = [[EXNotificationProgressView alloc] initWithFrame:CGRectZero];
        [outer addArrangedSubview:_progressView];
        [outer setCustomSpacing:10.0 afterView:row];
        [_progressView setAnimating:YES reduceMotion:reduceMotion];
    }

    if (hasActions) {
        UIStackView *actionsRow = [[UIStackView alloc] init];
        actionsRow.axis = UILayoutConstraintAxisHorizontal;
        actionsRow.alignment = UIStackViewAlignmentCenter;
        actionsRow.spacing = 8.0;
        actionsRow.translatesAutoresizingMaskIntoConstraints = NO;
        for (EXNotificationAction *action in actions) {
            EXActionButton *button = [[EXActionButton alloc] initWithTitle:action.title icon:nil style:action.style];
            button.compact = YES;
            button.titlePointSize = 14.5;
            button.titleTracking = 0.2;
            [button.heightAnchor constraintEqualToConstant:44.0].active = YES;
            if (action.style == EXActionButtonStylePrimary) {
                button.leadingIcon = [EXTheme symbolNamed:@"power" fallback:@"power" pointSize:13.0 weight:UIFontWeightSemibold];
            } else if ([action.title isEqualToString:@"Continuar"]) {
                button.trailingIcon = [EXTheme symbolNamed:@"arrow.right" fallback:@"arrow.right" pointSize:12.0 weight:UIFontWeightSemibold];
            }
            EXNotificationButtonTarget *target = [[EXNotificationButtonTarget alloc] init];
            target.handler = action.handler;
            [button addTarget:target action:@selector(fire) forControlEvents:UIControlEventTouchUpInside];
            [_targets addObject:target];
            [actionsRow addArrangedSubview:button];
        }
        UIStackView *actionHolder = [[UIStackView alloc] initWithArrangedSubviews:@[actionsRow]];
        actionHolder.axis = UILayoutConstraintAxisHorizontal;
        actionHolder.alignment = UIStackViewAlignmentLeading;
        actionHolder.translatesAutoresizingMaskIntoConstraints = NO;
        [outer addArrangedSubview:actionHolder];
        UIView *anchorView = showsProgress ? (UIView *)_progressView : (UIView *)row;
        [outer setCustomSpacing:10.0 afterView:anchorView];
    }

    [root addSubview:outer];
    [NSLayoutConstraint activateConstraints:@[
        [root.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14.0],
        [root.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14.0],
        [root.topAnchor constraintEqualToAnchor:self.topAnchor constant:12.0],
        [root.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-_contentBottomInset],
        [outer.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [outer.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [outer.topAnchor constraintEqualToAnchor:root.topAnchor],
        [outer.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [glyph.widthAnchor constraintEqualToConstant:40.0],
        [glyph.heightAnchor constraintEqualToConstant:40.0],
    ]];
}

- (void)startCountdownWithDuration:(NSTimeInterval)duration reduceMotion:(BOOL)reduceMotion
{
    [_countdown.layer removeAllAnimations];
    _countdown.transform = CGAffineTransformIdentity;
    _countdown.hidden = (reduceMotion || duration <= 0.0);
    if (_countdown.hidden) return;
    [self layoutIfNeeded];
    [UIView animateWithDuration:duration
                          delay:0.0
                        options:(UIViewAnimationOptionCurveLinear | UIViewAnimationOptionAllowUserInteraction)
                     animations:^{
        self->_countdown.transform = CGAffineTransformMakeScale(0.001, 1.0);
    } completion:nil];
}

- (void)stopCountdown
{
    [_countdown.layer removeAllAnimations];
    _countdown.transform = CGAffineTransformIdentity;
    _countdown.hidden = YES;
}

@end

#pragma mark - EXNotificationHostView (transparent window overlay, optional touch block)

@interface EXNotificationHostView : UIView
@property (nonatomic, weak, nullable) UIView *cardView;
@property (nonatomic) BOOL blockingTouches;
@end

@implementation EXNotificationHostView
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event
{
    if (self.blockingTouches) return YES;   // swallow touches, no scrim
    UIView *card = self.cardView;
    if (card == nil) return NO;
    return [card pointInside:[card convertPoint:point fromView:self] withEvent:event];
}
@end

#pragma mark - EXNotificationBanner (central single-surface presenter)

@interface EXNotificationBanner () <UIGestureRecognizerDelegate>
@end

@implementation EXNotificationBanner {
    EXNotificationHostView *_overlay;
    EXNotificationCardView *_card;
    NSLayoutConstraint *_cardWidthConstraint;
    UITapGestureRecognizer *_tapGesture;
    UIPanGestureRecognizer *_panGesture;

    id _owner;
    NSUInteger _token;
    NSUInteger _autoToken;
    BOOL _presenting;
    BOOL _dismissing;
    BOOL _blocking;
    BOOL _dismissOnTap;
    BOOL _dismissOnSwipe;
    NSString *_signature;
    void (^_onDismiss)(EXNotificationDismissReason reason);
}

+ (instancetype)sharedBanner
{
    static EXNotificationBanner *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ shared = [[EXNotificationBanner alloc] init]; });
    return shared;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _token = 0;
        _autoToken = 0;
    }
    return self;
}

- (BOOL)isPresenting { return _presenting && !_dismissing; }
- (NSUInteger)presentationToken { return _token; }

#pragma mark Host / card

- (void)ex_ensureHostInWindow:(UIWindow *)window
{
    if (_overlay != nil && _overlay.window == window && _card != nil) return;
    if (_overlay != nil) [_overlay removeFromSuperview];
    _overlay = nil;
    _card = nil;

    EXNotificationHostView *overlay = [[EXNotificationHostView alloc] initWithFrame:window.bounds];
    overlay.translatesAutoresizingMaskIntoConstraints = NO;
    overlay.backgroundColor = [UIColor clearColor];
    overlay.opaque = NO;
    overlay.userInteractionEnabled = YES;
    [window addSubview:overlay];
    [NSLayoutConstraint activateConstraints:@[
        [overlay.leadingAnchor constraintEqualToAnchor:window.leadingAnchor],
        [overlay.trailingAnchor constraintEqualToAnchor:window.trailingAnchor],
        [overlay.topAnchor constraintEqualToAnchor:window.topAnchor],
        [overlay.bottomAnchor constraintEqualToAnchor:window.bottomAnchor],
    ]];
    _overlay = overlay;

    EXNotificationCardView *card = [[EXNotificationCardView alloc] initWithFrame:CGRectZero];
    [overlay addSubview:card];
    _card = card;
    overlay.cardView = card;

    _cardWidthConstraint = [card.widthAnchor constraintEqualToConstant:EXNotificationMaxWidth];
    _cardWidthConstraint.priority = 999.0;
    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:overlay.centerXAnchor],
        [card.topAnchor constraintEqualToAnchor:overlay.safeAreaLayoutGuide.topAnchor constant:EXNotificationTopInset],
        [card.leadingAnchor constraintGreaterThanOrEqualToAnchor:overlay.leadingAnchor constant:EXNotificationSideInset],
        [card.trailingAnchor constraintLessThanOrEqualToAnchor:overlay.trailingAnchor constant:-EXNotificationSideInset],
        [card.widthAnchor constraintLessThanOrEqualToConstant:420.0],
        _cardWidthConstraint,
    ]];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(ex_tapRecognized:)];
    tap.delegate = self;
    tap.cancelsTouchesInView = NO;
    [card addGestureRecognizer:tap];
    _tapGesture = tap;

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(ex_panRecognized:)];
    pan.delegate = self;
    pan.maximumNumberOfTouches = 1;
    [card addGestureRecognizer:pan];
    _panGesture = pan;
}

- (void)ex_applyInteractionSettings
{
    if (_overlay == nil || _card == nil) return;
    _overlay.blockingTouches = _blocking;
    _overlay.accessibilityViewIsModal = _blocking;
    _tapGesture.enabled = _dismissOnTap;
    _panGesture.enabled = _dismissOnSwipe;
}

- (void)ex_teardown
{
    if (_overlay != nil) [_overlay removeFromSuperview];
    _overlay = nil;
    _card = nil;
    _cardWidthConstraint = nil;
    _tapGesture = nil;
    _panGesture = nil;
    _presenting = NO;
    _dismissing = NO;
    _blocking = NO;
    _dismissOnTap = NO;
    _dismissOnSwipe = NO;
    _owner = nil;
    _signature = nil;
    _onDismiss = nil;
    _autoToken++;
}

- (void)ex_announceTitle:(NSString *)title message:(NSString *)message
{
    NSString *spoken = (message.length > 0) ? [NSString stringWithFormat:@"%@. %@", title, message] : title;
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, spoken);
    if (_card != nil) UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, _card);
}

- (void)ex_startAutoDismissWithDelay:(NSTimeInterval)delay
{
    _autoToken++;
    NSUInteger token = _autoToken;
    if (delay <= 0.0) return;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        EXNotificationBanner *s = weakSelf;
        if (s == nil) return;
        if (token != s->_autoToken || !s->_presenting || s->_dismissing) return;
        [s dismissFromOwner:nil animated:YES reason:EXNotificationDismissReasonAuto completion:nil];
    });
}

#pragma mark Haptic

/// Success/restore → success haptic; warning → error haptic. Never fired for a
/// duplicate (same content renews silently) or for intro/activating.
- (void)ex_playHapticForGlyphKind:(EXNotificationGlyphKind)kind
{
    switch (kind) {
        case EXNotificationGlyphSuccess:
        case EXNotificationGlyphFunction:
        case EXNotificationGlyphRestore:
            [EXTheme hapticSuccess];
            break;
        case EXNotificationGlyphWarning:
            [EXTheme hapticError];
            break;
        default:
            break;
    }
}

#pragma mark Show / morph

- (void)showFromOwner:(id)owner
               inView:(UIView *)hostView
                title:(NSString *)title
              message:(NSString *)message
            glyphKind:(EXNotificationGlyphKind)glyphKind
         functionName:(NSString *)functionName
                 chip:(NSString *)chipText
              actions:(NSArray<EXNotificationAction *> *)actions
        showsProgress:(BOOL)showsProgress
     autoDismissDelay:(NSTimeInterval)autoDismissDelay
        blockingTouches:(BOOL)blockingTouches
          dismissOnTap:(BOOL)dismissOnTap
        dismissOnSwipe:(BOOL)dismissOnSwipe
             onDismiss:(void (^)(EXNotificationDismissReason reason))onDismiss
{
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showFromOwner:owner inView:hostView title:title message:message glyphKind:glyphKind
                   functionName:functionName chip:chipText actions:actions showsProgress:showsProgress
               autoDismissDelay:autoDismissDelay blockingTouches:blockingTouches dismissOnTap:dismissOnTap
                 dismissOnSwipe:dismissOnSwipe onDismiss:onDismiss];
        });
        return;
    }
    if (title.length == 0) return;
    // task-77 fix (1.2.7): callers used to pass the UIWindow itself; its
    // .window may be nil, which made every notification return silently.
    // Accept a UIWindow directly and also fall back to the key window.
    UIWindow *window = hostView.window;
    if (window == nil && [hostView isKindOfClass:[UIWindow class]]) {
        window = (UIWindow *)hostView;
    }
    if (window == nil) {
        for (UIWindow *candidate in UIApplication.sharedApplication.windows) {
            if (candidate.isKeyWindow) { window = candidate; break; }
        }
        if (window == nil) window = UIApplication.sharedApplication.windows.firstObject;
    }
    if (window == nil) return;
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();

    NSString *signature = [NSString stringWithFormat:@"%@|%@|%ld|%@|%lu|%d",
                           title, message ?: @"", (long)glyphKind, chipText ?: @"",
                           (unsigned long)actions.count, showsProgress ? 1 : 0];

    // A new request arriving during a dismissal: finish the old one now (no
    // stacking, no double-visible banner).
    if (_dismissing) {
        void (^old)(EXNotificationDismissReason) = _onDismiss;
        _onDismiss = nil;
        _token++;
        [self ex_teardown];
        if (old != nil) old(EXNotificationDismissReasonReplaced);
    }

    if (_presenting && _overlay != nil) {
        BOOL sameOwner = (_owner != nil && owner == _owner);
        if ([signature isEqualToString:_signature]) {
            // Same notification again (duplicate callback): renew in place, no
            // flicker, no re-announcement, no timer reset to zero-length.
            if (onDismiss != nil) _onDismiss = [onDismiss copy];
            _blocking = blockingTouches;
            _dismissOnTap = dismissOnTap;
            _dismissOnSwipe = dismissOnSwipe;
            [self ex_applyInteractionSettings];
            [_card startCountdownWithDuration:autoDismissDelay reduceMotion:reduceMotion];
            [self ex_startAutoDismissWithDelay:autoDismissDelay];
            return;
        }
        if (sameOwner || owner == nil) {
            // Same flow, next stage: morph the same card in place.
            _signature = signature;
            if (onDismiss != nil) _onDismiss = [onDismiss copy];
            _blocking = blockingTouches;
            _dismissOnTap = dismissOnTap;
            _dismissOnSwipe = dismissOnSwipe;
            _token++;
            [self ex_applyInteractionSettings];
            [_card updateWithTitle:title message:message glyphKind:glyphKind functionName:functionName
                              chip:chipText actions:actions showsProgress:showsProgress reduceMotion:reduceMotion];
            UIView *content = _card.contentRoot;
            content.alpha = 0.0;
            if (!reduceMotion) content.transform = CGAffineTransformMakeTranslation(0.0, -5.0);
            [_card startCountdownWithDuration:autoDismissDelay reduceMotion:reduceMotion];
            [UIView animateWithDuration:0.26
                                  delay:0.0
                                options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                             animations:^{
                content.alpha = 1.0;
                content.transform = CGAffineTransformIdentity;
                [self->_overlay layoutIfNeeded];
            } completion:nil];
            [self ex_playHapticForGlyphKind:glyphKind];
            [self ex_announceTitle:title message:message];
            [self ex_startAutoDismissWithDelay:autoDismissDelay];
            return;
        }
        // Different owner, different notification: replace in place, notify old.
        void (^old)(EXNotificationDismissReason) = _onDismiss;
        _owner = owner;
        _signature = signature;
        _onDismiss = [onDismiss copy];
        _blocking = blockingTouches;
        _dismissOnTap = dismissOnTap;
        _dismissOnSwipe = dismissOnSwipe;
        _token++;
        [self ex_applyInteractionSettings];
        [_card updateWithTitle:title message:message glyphKind:glyphKind functionName:functionName
                          chip:chipText actions:actions showsProgress:showsProgress reduceMotion:reduceMotion];
        UIView *content = _card.contentRoot;
        content.alpha = 0.0;
        if (!reduceMotion) content.transform = CGAffineTransformMakeTranslation(0.0, -5.0);
        [_card startCountdownWithDuration:autoDismissDelay reduceMotion:reduceMotion];
        [UIView animateWithDuration:0.26
                              delay:0.0
                            options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                         animations:^{
            content.alpha = 1.0;
            content.transform = CGAffineTransformIdentity;
            [self->_overlay layoutIfNeeded];
        } completion:nil];
        [self ex_playHapticForGlyphKind:glyphKind];
        [self ex_announceTitle:title message:message];
        [self ex_startAutoDismissWithDelay:autoDismissDelay];
        if (old != nil) {
            dispatch_async(dispatch_get_main_queue(), ^{ old(EXNotificationDismissReasonReplaced); });
        }
        return;
    }

    // ---- Brand new notification: slide in from the top (spring 0.42 s). ----
    [self ex_ensureHostInWindow:window];
    _presenting = YES;
    _dismissing = NO;
    _owner = owner;
    _signature = signature;
    _onDismiss = [onDismiss copy];
    _blocking = blockingTouches;
    _dismissOnTap = dismissOnTap;
    _dismissOnSwipe = dismissOnSwipe;
    _token++;
    [self ex_applyInteractionSettings];
    [_card updateWithTitle:title message:message glyphKind:glyphKind functionName:functionName
                      chip:chipText actions:actions showsProgress:showsProgress reduceMotion:reduceMotion];
    [_card startCountdownWithDuration:autoDismissDelay reduceMotion:reduceMotion];
    [_overlay layoutIfNeeded];
    CGFloat height = CGRectGetHeight(_card.bounds);
    if (!reduceMotion) {
        _card.transform = CGAffineTransformMakeTranslation(0.0, -(height + EXNotificationTopInset + 28.0));
        _card.alpha = 0.0;
        [UIView animateWithDuration:EXNotificationSlideInDuration
                              delay:0.0
             usingSpringWithDamping:0.82
              initialSpringVelocity:0.25
                            options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction |
                                     UIViewAnimationOptionBeginFromCurrentState)
                         animations:^{
            self->_card.transform = CGAffineTransformIdentity;
            self->_card.alpha = 1.0;
        } completion:nil];
    } else {
        _card.alpha = 0.0;
        [UIView animateWithDuration:0.16
                              delay:0.0
                            options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                         animations:^{ _card.alpha = 1.0; } completion:nil];
    }
    [self ex_playHapticForGlyphKind:glyphKind];
    [self ex_announceTitle:title message:message];
    [self ex_startAutoDismissWithDelay:autoDismissDelay];
}

#pragma mark Dismiss

- (void)dismissFromOwner:(id)owner
                animated:(BOOL)animated
                  reason:(EXNotificationDismissReason)reason
              completion:(void (^)(void))completion
{
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self dismissFromOwner:owner animated:animated reason:reason completion:completion];
        });
        return;
    }
    if (owner != nil && _owner != nil && owner != _owner) {
        if (completion != nil) completion();
        return;
    }
    if (!_presenting || _dismissing) {
        if (completion != nil) completion();
        return;
    }
    _dismissing = YES;
    _autoToken++;
    NSUInteger token = ++_token;
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    void (^finish)(void) = ^{
        if (token != self->_token || !self->_dismissing) return;
        void (^cb)(EXNotificationDismissReason) = self->_onDismiss;
        self->_onDismiss = nil;
        CGFloat dummy = 0.0; (void)dummy;
        [self ex_teardown];
        if (cb != nil) cb(reason);
        if (completion != nil) completion();
    };
    if (animated && !reduceMotion && _card != nil) {
        CGFloat height = CGRectGetHeight(_card.bounds);
        [UIView animateWithDuration:EXNotificationDismissDuration
                              delay:0.0
                            options:(UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionAllowUserInteraction |
                                     UIViewAnimationOptionBeginFromCurrentState)
                         animations:^{
            self->_card.transform = CGAffineTransformMakeTranslation(0.0, -(height + EXNotificationTopInset + 28.0));
            self->_card.alpha = 0.0;
        } completion:^(BOOL finished) {
            (void)finished;
            finish();
        }];
    } else {
        finish();
    }
}

- (void)dismissImmediately
{
    _token++;
    _autoToken++;
    [self ex_teardown];
}

#pragma mark Gestures

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch
{
    (void)gestureRecognizer;
    UIView *view = touch.view;
    while (view != nil && view != _card) {
        if ([view isKindOfClass:[UIControl class]]) return NO;
        view = view.superview;
    }
    return YES;
}

- (void)ex_tapRecognized:(UITapGestureRecognizer *)recognizer
{
    (void)recognizer;
    if (!_dismissOnTap || !_presenting || _dismissing) return;
    [self dismissFromOwner:nil animated:YES reason:EXNotificationDismissReasonTap completion:nil];
}

- (void)ex_panRecognized:(UIPanGestureRecognizer *)pan
{
    if (!_dismissOnSwipe || !_presenting || _dismissing || _card == nil) return;
    CGPoint translation = [pan translationInView:_overlay];
    if (pan.state == UIGestureRecognizerStateChanged) {
        if (translation.y < 0.0) _card.transform = CGAffineTransformMakeTranslation(0.0, translation.y);
        _card.alpha = MAX(0.25, 1.0 + translation.y / 260.0);
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        CGPoint velocity = [pan velocityInView:_overlay];
        if (translation.y < -36.0 || velocity.y < -350.0) {
            [self dismissFromOwner:nil animated:YES reason:EXNotificationDismissReasonSwipe completion:nil];
        } else {
            [UIView animateWithDuration:0.30
                                  delay:0.0
                 usingSpringWithDamping:0.80
                  initialSpringVelocity:0.3
                                options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction |
                                         UIViewAnimationOptionBeginFromCurrentState)
                             animations:^{
                self->_card.transform = CGAffineTransformIdentity;
                self->_card.alpha = 1.0;
            } completion:nil];
        }
    }
}

@end
