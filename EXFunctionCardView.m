//
//  EXFunctionCardView.m
//  EXTERNAL IOS
//
//  Function card + Core Graphics group glyphs (task-73 rev.2: minimal crosshair /
//  antenna-only; task-84: weapon/hologram for HOLOGRAMA ARMAS) + the custom
//  switch control. No description label in the UI.
//  GPL-3.0-or-later.
//

#import "EXFunctionCardView.h"
#import "EXTheme.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

#pragma mark - Glyph drawing (task-73 rev.2: SOMENTE HS = mira; HS + ANTENA = antena; task-84: HOLOGRAMA = arma + projeção)

/// SOMENTE HS — minimal reticle: one thin ring r=7.8, centre dot r=1.5 and four
/// cardinal ticks (r 10.9 → 7.5, crossing the ring). Same art as Design/Icons/svg.
static void EXDrawCrosshairGlyph(CGContextRef ctx)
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

/// HS + ANTENA — ONLY a transmission antenna (NO reticle): tripod mast, emitter
/// dot (12, 6.4) and two radio-wave arcs on each side (r 4.1 and r 7.4, ±44°).
/// Same art as Design/Icons/svg.
static void EXDrawAntennaGlyph(CGContextRef ctx)
{
    CGContextSetLineWidth(ctx, 1.65);
    // Mast.
    CGContextMoveToPoint(ctx, 12.0, 20.2); CGContextAddLineToPoint(ctx, 12.0, 7.4);
    CGContextStrokePath(ctx);
    // Tripod feet + crossbar.
    CGContextMoveToPoint(ctx, 12.0, 19.2); CGContextAddLineToPoint(ctx, 8.5, 22.2);
    CGContextMoveToPoint(ctx, 12.0, 19.2); CGContextAddLineToPoint(ctx, 15.5, 22.2);
    CGContextMoveToPoint(ctx, 9.3, 20.8);  CGContextAddLineToPoint(ctx, 14.7, 20.8);
    CGContextStrokePath(ctx);
    // Emitter.
    CGContextFillEllipseInRect(ctx, CGRectMake(12.0 - 1.35, 6.4 - 1.35, 2.7, 2.7));
    // Radio waves: two arcs each side, centred on the emitter.
    const CGFloat half = 44.0 * M_PI / 180.0;
    for (NSUInteger i = 0; i < 2; i++) {
        CGFloat radius = (i == 0) ? 4.1 : 7.4;
        CGContextAddArc(ctx, 12.0, 6.4, radius, -half, half, 0);
        CGContextStrokePath(ctx);
        CGContextAddArc(ctx, 12.0, 6.4, radius, (CGFloat)M_PI - half, (CGFloat)M_PI + half, 0);
        CGContextStrokePath(ctx);
    }
}

/// task-84 — HOLOGRAMA ARMAS: a minimal side-view pistol (slide/barrel, grip,
/// trigger guard) with a small holographic projection diamond + beams above it.
/// Same 24-unit box as the other glyphs; stroke ~1.5; reads at 24–28 pt.
static void EXDrawWeaponGlyph(CGContextRef ctx)
{
    CGContextSetLineWidth(ctx, 1.55);

    // Slide + barrel (top), a clean rounded rectangle-ish outline.
    CGContextMoveToPoint(ctx, 3.4, 8.2);
    CGContextAddLineToPoint(ctx, 20.4, 8.2);
    CGContextAddQuadCurveToPoint(ctx, 21.4, 8.2, 21.4, 9.2);
    CGContextAddLineToPoint(ctx, 21.4, 10.3);
    CGContextAddLineToPoint(ctx, 13.0, 10.3);
    CGContextStrokePath(ctx);

    // Frame + grip (angled down-left) + trigger guard arc.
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

    // Hologram projection: a diamond above the slide, two beams + a centre ray.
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

    // Holo scan ticks beside the slide.
    CGContextMoveToPoint(ctx, 4.8, 10.1);
    CGContextAddLineToPoint(ctx, 6.2, 10.1);
    CGContextMoveToPoint(ctx, 17.8, 10.1);
    CGContextAddLineToPoint(ctx, 19.2, 10.1);
    CGContextStrokePath(ctx);
}

/// task-73 rev.2 + task-84: SOMENTE HS = minimal crosshair; HS + ANTENA =
/// antenna ONLY; HOLOGRAMA (identifier contains `holograma` / icon `weapon`) =
/// weapon + hologram projection. HOLOGRAMA is checked BEFORE `_antena`.
static void EXDrawFunctionGlyph(CGContextRef ctx, NSString *identifier, NSString *iconName, CGRect rect, UIColor *color)
{
    if (ctx == NULL || rect.size.width <= 0.0 || rect.size.height <= 0.0) return;
    NSString *key = [identifier lowercaseString] ?: @"";
    NSString *iconKey = [iconName lowercaseString] ?: @"";

    BOOL hologram = ([key rangeOfString:@"holograma"].location != NSNotFound) ||
                    ([iconKey isEqualToString:@"weapon"]) ||
                    ([key rangeOfString:@"weapon"].location != NSNotFound);
    BOOL antenna = ([key rangeOfString:@"antena"].location != NSNotFound) ||
                   ([iconKey rangeOfString:@"antena"].location != NSNotFound);

    CGFloat unit = MIN(rect.size.width, rect.size.height) / 24.0;
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, CGRectGetMidX(rect) - 12.0 * unit, CGRectGetMidY(rect) - 12.0 * unit);
    CGContextScaleCTM(ctx, unit, unit);
    CGContextSetStrokeColorWithColor(ctx, color.CGColor);
    CGContextSetFillColorWithColor(ctx, color.CGColor);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);

    if (hologram) EXDrawWeaponGlyph(ctx);
    else if (antenna) EXDrawAntennaGlyph(ctx);
    else EXDrawCrosshairGlyph(ctx);

    CGContextRestoreGState(ctx);
}

#pragma mark - EXFunctionIconTileView

@implementation EXFunctionIconTileView {
    NSString *_identifier;
    NSString *_iconName;
    CGFloat _side;
}

- (instancetype)initWithFunctionIdentifier:(NSString *)identifier
                                  iconName:(NSString *)iconName
                                      size:(CGFloat)size
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _identifier = [identifier copy] ?: @"";
        _iconName = [iconName copy];
        _side = size > 0.0 ? size : 52.0;
        _tileStyle = EXFunctionIconTileStyleNormal;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.contentMode = UIViewContentModeRedraw;
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        self.accessibilityElementsHidden = YES;
        [self.widthAnchor constraintEqualToConstant:_side].active = YES;
        [self.heightAnchor constraintEqualToConstant:_side].active = YES;
        self.layer.shadowColor = ([EXTheme isLightTheme] ? [UIColor blackColor] : [UIColor whiteColor]).CGColor;
        self.layer.shadowOffset = CGSizeZero;
        [self ex_applyShadow];
    }
    return self;
}

- (void)setTileStyle:(EXFunctionIconTileStyle)tileStyle
{
    if (_tileStyle == tileStyle) return;
    _tileStyle = tileStyle;
    [self ex_applyShadow];
    [self setNeedsDisplay];
}

- (void)ex_applyShadow
{
    CGFloat radius = _side * (16.0 / 52.0);
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:radius].CGPath;
    if (_tileStyle == EXFunctionIconTileStyleActive) {
        self.layer.shadowOpacity = 0.28f;
        self.layer.shadowRadius = 8.0;
    } else {
        self.layer.shadowOpacity = 0.0f;
        self.layer.shadowRadius = 0.0;
    }
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    [self ex_applyShadow];
}

- (void)drawRect:(CGRect)rect
{
    (void)rect;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx == NULL) return;
    CGFloat side = MIN(CGRectGetWidth(self.bounds), CGRectGetHeight(self.bounds));
    if (side <= 0.0) return;

    CGFloat radius = side * (16.0 / 52.0);
    CGRect tileRect = CGRectMake(CGRectGetMidX(self.bounds) - side / 2.0,
                                 CGRectGetMidY(self.bounds) - side / 2.0, side, side);
    UIBezierPath *tilePath = [UIBezierPath bezierPathWithRoundedRect:tileRect cornerRadius:radius];

    CGContextSaveGState(ctx);
    [tilePath addClip];

    // Radial fill: light from the upper-left, like the design's icon tile.
    CGFloat startAlpha = 0.17;
    CGFloat endAlpha = 0.03;
    CGFloat borderAlpha = 0.16;
    CGFloat glyphAlpha = 1.0;
    if (_tileStyle == EXFunctionIconTileStyleActive) {
        startAlpha = 0.26;
        endAlpha = 0.05;
        borderAlpha = 0.50;
    } else if (_tileStyle == EXFunctionIconTileStyleLocked) {
        startAlpha = 0.030;
        endAlpha = 0.020;
        borderAlpha = 0.10;
        glyphAlpha = 0.42;
    }
    CGFloat ink = [EXTheme isLightTheme] ? 0.0 : 1.0;
    CGFloat components[8] = {ink, ink, ink, startAlpha, ink, ink, ink, endAlpha};
    CGFloat locations[2] = {0.0, 0.62};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, 2);
    if (gradient != NULL) {
        CGPoint center = CGPointMake(CGRectGetMinX(tileRect) + side * 0.36, CGRectGetMinY(tileRect) + side * 0.28);
        CGContextDrawRadialGradient(ctx, gradient, center, 0.0, center, side * 0.95, kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(gradient);
    }
    if (space != NULL) CGColorSpaceRelease(space);

    // Glyph: 28 pt inside a 52 pt tile (~54%) — the crosshair reads clearly at
    // 24–28 px and stays crisp at @3x (task-73).
    CGFloat glyphSide = side * 0.54;
    CGRect glyphRect = CGRectMake(CGRectGetMidX(tileRect) - glyphSide / 2.0,
                                   CGRectGetMidY(tileRect) - glyphSide / 2.0, glyphSide, glyphSide);
    EXDrawFunctionGlyph(ctx, _identifier, _iconName, glyphRect, [[EXTheme textPrimary] colorWithAlphaComponent:glyphAlpha]);

    CGContextRestoreGState(ctx);

    // Hairline border on top of the clipped gradient.
    UIBezierPath *borderPath = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(tileRect, 0.5, 0.5)
                                                              cornerRadius:radius - 0.5];
    borderPath.lineWidth = 1.0;
    [[[EXTheme inkWithAlpha:1.0] colorWithAlphaComponent:borderAlpha] setStroke];
    [borderPath stroke];
}

@end

#pragma mark - EXSwitchControl

/// 52×32 track inside a 56×44 hit area. Purely presentational: it never flips
/// itself, it asks its owner (the card) to request the change so a failure can
/// always leave the switch showing the truth.
@interface EXSwitchControl : UIControl

@property (nonatomic, getter=isOn) BOOL on;
@property (nonatomic, getter=isBusy) BOOL busy;
@property (nonatomic) BOOL busyOn;

- (void)configureAccessibilityWithName:(NSString *)name value:(NSString *)value hint:(NSString *)hint;

@end

@implementation EXSwitchControl {
    EXRingSpinnerView *_spinner;
    NSString *_a11yName;
    NSString *_a11yValue;
    NSString *_a11yHint;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.contentMode = UIViewContentModeRedraw;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        _spinner = [[EXRingSpinnerView alloc] initWithDiameter:15.0 lineWidth:1.6];
        _spinner.hidden = YES;
        _spinner.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_spinner];
        [NSLayoutConstraint activateConstraints:@[
            [_spinner.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [_spinner.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_spinner.widthAnchor constraintEqualToConstant:15.0],
            [_spinner.heightAnchor constraintEqualToConstant:15.0],
        ]];
    }
    return self;
}

- (CGSize)intrinsicContentSize
{
    return CGSizeMake(56.0, 44.0);
}

- (void)setOn:(BOOL)on
{
    if (_on == on) return;
    _on = on;
    [self setNeedsDisplay];
    [self ex_updateAccessibility];
}

- (void)setBusy:(BOOL)busy
{
    if (_busy == busy) return;
    _busy = busy;
    _spinner.hidden = !busy;
    _spinner.spinning = busy;
    [self ex_updateSpinnerColor];
    [self setNeedsDisplay];
    [self ex_updateAccessibility];
}

- (void)setBusyOn:(BOOL)busyOn
{
    if (_busyOn == busyOn) return;
    _busyOn = busyOn;
    [self ex_updateSpinnerColor];
    [self setNeedsDisplay];
}

- (void)setEnabled:(BOOL)enabled
{
    [super setEnabled:enabled];
    [self setNeedsDisplay];
    [self ex_updateAccessibility];
}

- (void)setHighlighted:(BOOL)highlighted
{
    [super setHighlighted:highlighted];
    [self setNeedsDisplay];
}

- (void)ex_updateSpinnerColor
{
    _spinner.tintColor = (_busy && _busyOn) ? [EXTheme inverseText] : [EXTheme textPrimary];
}

- (void)configureAccessibilityWithName:(NSString *)name value:(NSString *)value hint:(NSString *)hint
{
    _a11yName = [name copy];
    _a11yValue = [value copy];
    _a11yHint = [hint copy];
    [self ex_updateAccessibility];
}

- (void)ex_updateAccessibility
{
    self.accessibilityLabel = _a11yName;
    self.accessibilityValue = _a11yValue;
    self.accessibilityHint = _a11yHint;
    UIAccessibilityTraits traits = UIAccessibilityTraitButton;
    if (_on && !_busy) traits |= UIAccessibilityTraitSelected;
    if (_busy || !self.enabled) traits |= UIAccessibilityTraitNotEnabled;
    self.accessibilityTraits = traits;
}

- (BOOL)accessibilityActivate
{
    if (!self.enabled || self.isBusy) return NO;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
    return YES;
}

- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event
{
    BOOL inside = (touch != nil) && CGRectContainsPoint(self.bounds, [touch locationInView:self]);
    [super endTrackingWithTouch:touch withEvent:event];
    if (inside && self.enabled && !self.isBusy) {
        [self sendActionsForControlEvents:UIControlEventValueChanged];
    }
}

- (void)drawRect:(CGRect)rect
{
    (void)rect;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx == NULL) return;
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat height = CGRectGetHeight(self.bounds);
    if (width <= 0.0 || height <= 0.0) return;

    CGRect track = CGRectMake((width - 52.0) / 2.0, (height - 32.0) / 2.0, 52.0, 32.0);
    UIBezierPath *trackPath = [UIBezierPath bezierPathWithRoundedRect:track cornerRadius:16.0];

    UIColor *trackFill = [EXTheme inkWithAlpha:0.10];
    UIColor *trackBorder = [EXTheme inkWithAlpha:0.18];
    UIColor *thumbColor = [EXTheme inverseBackground];
    BOOL glow = NO;

    if (_busy) {
        trackFill = _busyOn ? [EXTheme inverseBackground] : [EXTheme inkWithAlpha:0.06];
        trackBorder = _busyOn ? [EXTheme inverseBackground] : [EXTheme inkWithAlpha:0.30];
        glow = _busyOn;
    } else if (!self.enabled) {
        trackFill = [EXTheme inkWithAlpha:0.035];
        trackBorder = [EXTheme inkWithAlpha:0.08];
        thumbColor = [EXTheme inkWithAlpha:0.22];
    } else if (_on) {
        trackFill = [EXTheme inverseBackground];
        trackBorder = [EXTheme inverseBackground];
        thumbColor = [EXTheme inverseText];
        glow = YES;
    }

    CGContextSaveGState(ctx);
    if (glow) {
        UIColor *glowColor = [EXTheme isLightTheme] ? [UIColor colorWithWhite:0.0 alpha:0.18] : [UIColor colorWithWhite:1.0 alpha:0.42];
        CGContextSetShadowWithColor(ctx, CGSizeZero, 9.0, glowColor.CGColor);
    }
    [trackFill setFill];
    [trackPath fill];
    CGContextRestoreGState(ctx);

    UIBezierPath *borderPath = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(track, 0.5, 0.5) cornerRadius:15.5];
    borderPath.lineWidth = 1.0;
    [trackBorder setStroke];
    [borderPath stroke];

    if (!_busy) {
        CGFloat thumbSide = 26.0;
        CGFloat thumbX = _on ? CGRectGetMinX(track) + 52.0 - 3.0 - thumbSide : CGRectGetMinX(track) + 3.0;
        CGRect thumbRect = CGRectMake(thumbX, CGRectGetMinY(track) + 3.0, thumbSide, thumbSide);
        CGContextSaveGState(ctx);
        CGContextSetShadowWithColor(ctx, CGSizeMake(0.0, 2.0), 5.0, [UIColor colorWithWhite:0.0 alpha:0.55].CGColor);
        [thumbColor setFill];
        [[UIBezierPath bezierPathWithOvalInRect:thumbRect] fill];
        CGContextRestoreGState(ctx);
    }
}

@end

#pragma mark - EXFunctionCardView

@interface EXFunctionCardView () <UIGestureRecognizerDelegate>
@end

@implementation EXFunctionCardView {
    EXSurfaceView *_surface;
    EXFunctionIconTileView *_iconTile;
    UIStackView *_textStack;
    EXLabel *_nameLabel;
    UIStackView *_stateRow;
    EXBadgeView *_badge;
    EXLabel *_noteLabel;
    EXSwitchControl *_toggle;
    NSString *_busyText;
    BOOL _busySwitchOn;
    BOOL _didRenderOnce;
}

- (instancetype)initWithFunction:(EXFunctionInfo *)function
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = NO;
        _interactive = YES;

        _surface = [[EXSurfaceView alloc] initWithStyle:EXSurfaceStyleCard];
        [self addSubview:_surface];

        _iconTile = [[EXFunctionIconTileView alloc] initWithFunctionIdentifier:function.identifier
                                                                      iconName:function.icon
                                                                          size:52.0];
        [self addSubview:_iconTile];

        // task-73 typography: the function name gets 17.5 pt semibold and wraps
        // (never truncates) — "HS PESCOÇO + ANTENA" can use two lines on narrow
        // iPhones. Rev.2: there is no description label; name + state only.
        // task-73 rev.2 (feedback do usuário): o card NÃO mostra mais descrição —
        // fica só nome + estado (badge/nota) + switch, mais enxuto e limpo.
        _nameLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCardTitle];
        _nameLabel.exBasePointSize = 17.5;
        _nameLabel.numberOfLines = 0;
        _nameLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _nameLabel.exLineSpacing = 1.0;

        _badge = [[EXBadgeView alloc] initWithText:@"DISPONÍVEL" symbolName:@"circle.fill" style:EXBadgeStyleOutline];
        [_badge setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        _noteLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
        _noteLabel.exBasePointSize = 10.5;
        _noteLabel.textColor = [EXTheme textTertiary];
        _noteLabel.numberOfLines = 1;
        _noteLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _noteLabel.hidden = YES;

        _stateRow = [[UIStackView alloc] initWithArrangedSubviews:@[_badge, _noteLabel]];
        _stateRow.axis = UILayoutConstraintAxisHorizontal;
        _stateRow.alignment = UIStackViewAlignmentCenter;
        _stateRow.spacing = 8.0;

        _textStack = [[UIStackView alloc] initWithArrangedSubviews:@[_nameLabel, _stateRow]];
        _textStack.axis = UILayoutConstraintAxisVertical;
        _textStack.alignment = UIStackViewAlignmentLeading;
        _textStack.spacing = 3.0;
        _textStack.translatesAutoresizingMaskIntoConstraints = NO;
        [_textStack setCustomSpacing:9.0 afterView:_nameLabel];
        _textStack.isAccessibilityElement = YES;
        _textStack.accessibilityTraits = UIAccessibilityTraitStaticText;
        [self addSubview:_textStack];

        _toggle = [[EXSwitchControl alloc] initWithFrame:CGRectZero];
        [_toggle addTarget:self action:@selector(ex_toggleChanged) forControlEvents:UIControlEventValueChanged];
        [self addSubview:_toggle];

        [NSLayoutConstraint activateConstraints:@[
            [_surface.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [_surface.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [_surface.topAnchor constraintEqualToAnchor:self.topAnchor],
            [_surface.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],

            [_iconTile.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:EXCardPadding],
            [_iconTile.topAnchor constraintEqualToAnchor:self.topAnchor constant:EXCardPadding],
            [_iconTile.bottomAnchor constraintLessThanOrEqualToAnchor:self.bottomAnchor constant:-EXCardPadding],

            [_toggle.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12.0],
            // task-38 (user choice): the switch is centred on the whole card (not
            // on the title row, nor on the icon tile). This keeps every card
            // consistent even when the name wraps to two lines.
            [_toggle.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],

            [_textStack.leadingAnchor constraintEqualToAnchor:_iconTile.trailingAnchor constant:14.0],
            [_textStack.trailingAnchor constraintEqualToAnchor:_toggle.leadingAnchor constant:-6.0],
            [_textStack.topAnchor constraintEqualToAnchor:self.topAnchor constant:16.0],
            [_textStack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-EXCardPadding],
            // Never let a long state pill ("ATIVA · AGUARDANDO PUBLICAÇÃO",
            // large Dynamic Type) spill under the switch: it truncates inside
            // the text column instead.
            [_badge.widthAnchor constraintLessThanOrEqualToAnchor:_textStack.widthAnchor],
            [_stateRow.widthAnchor constraintLessThanOrEqualToAnchor:_textStack.widthAnchor],
            // The name wraps inside the text column (the stack is leading-aligned,
            // so wrap needs an explicit width). No description label (task-73 rev.2).
            [_nameLabel.widthAnchor constraintEqualToAnchor:_textStack.widthAnchor],
        ]];

        self.accessibilityElements = @[_textStack, _toggle];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(ex_cardTapped:)];
        tap.delegate = self;
        tap.cancelsTouchesInView = NO;
        [self addGestureRecognizer:tap];

        [self applyFunction:function active:NO busyText:nil busySwitchOn:NO interactive:YES];
    }
    return self;
}

- (void)setInteractive:(BOOL)interactive
{
    _interactive = interactive;
    [self ex_syncToggle];
}

- (void)applyFunction:(EXFunctionInfo *)function
               active:(BOOL)active
             busyText:(NSString *)busyText
         busySwitchOn:(BOOL)busySwitchOn
          interactive:(BOOL)interactive
{
    _functionInfo = function;
    _active = active;
    _blocked = !function.isAvailable;
    _busyText = [busyText copy];
    _busy = (_busyText.length > 0);
    _busySwitchOn = busySwitchOn;
    _interactive = interactive;
    [self ex_applyContent];
    [self ex_syncToggle];
}

- (void)ex_applyContent
{
    EXFunctionInfo *function = _functionInfo;
    if (function == nil) return;

    NSString *name = function.name.length > 0 ? function.name : function.identifier;

    // A function that is active but has been put in maintenance must stay
    // readable/actionable: the user still needs to deactivate it to restore
    // the original game file. Only inactive blocked cards are dimmed.
    BOOL dimmed = _blocked && !_active;
    _nameLabel.exPlainText = name;
    _nameLabel.textColor = dimmed ? [EXTheme inkWithAlpha:0.62] : [EXTheme textPrimary];

    BOOL highlighted = _active || (_busy && _busySwitchOn);
    // task-73: crossfade the card surface when the highlight state changes
    // (e.g. activating/deactivating) — subtle, and skipped with Reduce Motion.
    BOOL wasHighlighted = (_surface.surfaceStyle == EXSurfaceStyleCardActive);
    if (_didRenderOnce && highlighted != wasHighlighted && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView transitionWithView:_surface
                          duration:0.24
                           options:(UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction)
                        animations:^{
                            _surface.surfaceStyle = highlighted ? EXSurfaceStyleCardActive : EXSurfaceStyleCard;
                        }
                        completion:nil];
    } else {
        _surface.surfaceStyle = highlighted ? EXSurfaceStyleCardActive : EXSurfaceStyleCard;
    }
    _didRenderOnce = YES;
    if (_active) _iconTile.tileStyle = EXFunctionIconTileStyleActive;
    else if (_blocked) _iconTile.tileStyle = EXFunctionIconTileStyleLocked;
    else _iconTile.tileStyle = EXFunctionIconTileStyleNormal;

    NSString *stateCopy = function.blockedReasonText.length > 0 ? function.blockedReasonText : function.stateText;
    if (_busy) {
        [_badge setText:_busyText symbolName:nil style:EXBadgeStyleBusy spinning:YES];
    } else if (_active && _blocked) {
        // Still active (the injected file is in place) although the admin put
        // it in maintenance or removed the asset: show ATIVA + the reason; the
        // switch stays ON and enabled so the user can deactivate/restore.
        NSString *reason = stateCopy.length > 0 ? stateCopy : @"Indisponível";
        NSString *label = [NSString stringWithFormat:@"ATIVA · %@", reason.uppercaseString];
        [_badge setText:label symbolName:@"circle.fill" style:EXBadgeStyleSolid spinning:NO];
    } else if (_blocked) {
        [_badge setText:(stateCopy.length > 0 ? stateCopy : @"Indisponível")
             symbolName:@"lock.fill"
                  style:EXBadgeStyleMuted
               spinning:NO];
    } else if (_active) {
        [_badge setText:@"ATIVA" symbolName:@"circle.fill" style:EXBadgeStyleSolid spinning:NO];
    } else {
        [_badge setText:@"DISPONÍVEL" symbolName:@"circle.fill" style:EXBadgeStyleOutline spinning:NO];
    }
    _noteLabel.exPlainText = @"Injetada";
    _noteLabel.hidden = !(_active && !_busy && !_blocked);

    // Accessibility is name + state only (no description in the IPA — rev.2).
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (name.length > 0) [parts addObject:name];
    if (_busy) {
        [parts addObject:_busyText];
    } else if (_active && _blocked) {
        [parts addObject:[NSString stringWithFormat:@"Ativa · %@. Toque no controle para desativar e restaurar o arquivo original.",
                          stateCopy.length > 0 ? stateCopy : @"Indisponível"]];
    } else if (_blocked) {
        [parts addObject:(stateCopy.length > 0 ? stateCopy : @"Indisponível")];
    } else if (_active) {
        [parts addObject:@"Ativa, injetada"];
    } else {
        [parts addObject:@"Disponível"];
    }
    _textStack.accessibilityLabel = [parts componentsJoinedByString:@". "];
}

- (void)ex_syncToggle
{
    EXFunctionInfo *function = _functionInfo;
    BOOL available = function.isAvailable;
    // An active function can ALWAYS be deactivated (even if it is now in
    // maintenance / without asset) — that is how the user restores the original.
    BOOL canToggle = available || _active;
    BOOL enabled = _interactive && canToggle && !_busy;
    _toggle.enabled = enabled;
    _toggle.on = _active;
    _toggle.busy = _busy;
    _toggle.busyOn = _busySwitchOn;

    NSString *name = function.name.length > 0 ? function.name : @"";
    NSString *value = nil;
    NSString *hint = nil;
    if (_busy) {
        value = _busyText;
        hint = @"Aguarde a operação terminar";
    } else if (_active) {
        value = @"Ativada";
        hint = _blocked ? @"Toque duas vezes para desativar e restaurar o arquivo original"
                        : @"Toque duas vezes para desativar";
    } else if (!available) {
        NSString *reason = function.blockedReasonText.length > 0 ? function.blockedReasonText : function.stateText;
        value = reason.length > 0 ? reason : @"Indisponível";
        hint = @"Função indisponível no momento";
    } else {
        value = @"Desativada";
        hint = @"Toque duas vezes para ativar";
    }
    [_toggle configureAccessibilityWithName:name value:value hint:hint];
}

#pragma mark Press highlight (task-73)

/// Gentle press "realce": the whole card scales to 98.5% while touched and
/// springs back on release/cancel. Skipped with Reduce Motion.
- (void)ex_setPressed:(BOOL)pressed
{
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    [UIView animateWithDuration:(pressed ? 0.12 : 0.28)
                          delay:0.0
         usingSpringWithDamping:(pressed ? 1.0 : 0.86)
          initialSpringVelocity:0.0
                        options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                     animations:^{
        self.transform = pressed ? CGAffineTransformMakeScale(0.985, 0.985) : CGAffineTransformIdentity;
    } completion:nil];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    [super touchesBegan:touches withEvent:event];
    [self ex_setPressed:YES];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    [super touchesEnded:touches withEvent:event];
    [self ex_setPressed:NO];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    [super touchesCancelled:touches withEvent:event];
    [self ex_setPressed:NO];
}

- (void)ex_requestToggle
{
    if (!_interactive || _busy || _functionInfo == nil) return;
    // Available → can activate; active → can always deactivate (even blocked).
    if (!_functionInfo.isAvailable && !_active) return;
    id<EXFunctionCardViewDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(functionCardDidRequestToggle:)]) {
        [delegate functionCardDidRequestToggle:self];
    }
}

- (void)ex_toggleChanged
{
    [self ex_requestToggle];
}

- (void)ex_cardTapped:(UITapGestureRecognizer *)__unused recognizer
{
    [self ex_requestToggle];
}

#pragma mark UIGestureRecognizerDelegate

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)__unused gestureRecognizer
       shouldReceiveTouch:(UITouch *)touch
{
    UIView *touchView = touch.view;
    if (touchView == _toggle || [touchView isDescendantOfView:_toggle]) return NO;
    return YES;
}

@end
