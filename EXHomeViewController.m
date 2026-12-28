//
//  EXHomeViewController.m
//  EXTERNAL IOS
//
//  "Início": header, access banner, warning notice, inline group separator
//  (task-73/84: SOMENTE HS × HS + ANTENA × HOLOGRAMA — same tab, same scroll), 9 function
//  cards (filtered by group), skeleton, pull-to-refresh and the serialized
//  activate/deactivate flow. Group switch: sliding pill + crossfade/stagger;
//  Reduce Motion respected. Press highlight on cards; active-in-other-group dot
//  + "Ver grupo" notice so state is never lost.
//
//  Truth rules:
//   - the active card is always derived from EXSession.activeFunctionID;
//   - no success modal is ever shown unless EXSession's completion says YES
//     (verified write / verified restore);
//   - on failure the alert shows error.localizedDescription and the cards are
//     re-applied from the session (toggle reverts);
//   - an operation disables every toggle, the refresh button, pull-to-refresh
//     and the floating tab bar until it completes.
//
//  GPL-3.0-or-later.
//

#import "EXHomeViewController.h"
#import "EXMainTabController.h"
#import "EXFunctionCardView.h"
#import "EXSuccessModal.h"
#import "EXAccessViewController.h"
#import "EXTheme.h"
#import "EXServices.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

// Shared WQ log (declared in WQAccess.h). Declared here so the UI keeps its
// dependency surface small; only state names are logged — never key/token.
extern void wq_log(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

#pragma mark - EXAccessBannerView

typedef NS_ENUM(NSInteger, EXAccessBannerKind) {
    EXAccessBannerKindPreparing = 0,
    EXAccessBannerKindReady,
    EXAccessBannerKindNeedsCarrier,
    EXAccessBannerKindNeedsAccess,
    EXAccessBannerKindError,
};

/// The access strip of Início: icon/spinner in a 32 pt circle, title, detail,
/// "PRONTO" tag when ready and an inline action for the carrier picker / retry.
@interface EXAccessBannerView : UIView
@property (nonatomic, copy, nullable) void (^onAction)(void);
- (void)applyKind:(EXAccessBannerKind)kind
            title:(NSString *)title
           detail:(NSString *)detail
      actionTitle:(nullable NSString *)actionTitle;
@end

@implementation EXAccessBannerView {
    UIView *_iconCircle;
    UIImageView *_iconView;
    EXRingSpinnerView *_spinner;
    UIStackView *_textStack;
    EXLabel *_titleLabel;
    EXLabel *_detailLabel;
    EXActionButton *_actionButton;
    EXBadgeView *_tagView;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [EXTheme inkWithAlpha:0.05];
        self.layer.cornerRadius = 16.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [EXTheme strokeSubtle].CGColor;

        _iconCircle = [[UIView alloc] initWithFrame:CGRectZero];
        _iconCircle.translatesAutoresizingMaskIntoConstraints = NO;
        _iconCircle.backgroundColor = [EXTheme inkWithAlpha:0.035];
        _iconCircle.layer.cornerRadius = 16.0;
        _iconCircle.layer.cornerCurve = kCACornerCurveContinuous;
        _iconCircle.layer.borderWidth = 1.0;
        _iconCircle.layer.borderColor = [EXTheme inkWithAlpha:0.18].CGColor;
        _iconCircle.userInteractionEnabled = NO;
        _iconCircle.isAccessibilityElement = NO;
        [_iconCircle.widthAnchor constraintEqualToConstant:32.0].active = YES;
        [_iconCircle.heightAnchor constraintEqualToConstant:32.0].active = YES;

        _iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconView.contentMode = UIViewContentModeCenter;
        _iconView.tintColor = [EXTheme textPrimary];
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [_iconCircle addSubview:_iconView];
        [NSLayoutConstraint activateConstraints:@[
            [_iconView.centerXAnchor constraintEqualToAnchor:_iconCircle.centerXAnchor],
            [_iconView.centerYAnchor constraintEqualToAnchor:_iconCircle.centerYAnchor],
            [_iconView.widthAnchor constraintEqualToConstant:18.0],
            [_iconView.heightAnchor constraintEqualToConstant:18.0],
        ]];

        _spinner = [[EXRingSpinnerView alloc] initWithDiameter:15.0 lineWidth:1.6];
        _spinner.hidden = YES;
        _spinner.translatesAutoresizingMaskIntoConstraints = NO;
        [_iconCircle addSubview:_spinner];
        [NSLayoutConstraint activateConstraints:@[
            [_spinner.centerXAnchor constraintEqualToAnchor:_iconCircle.centerXAnchor],
            [_spinner.centerYAnchor constraintEqualToAnchor:_iconCircle.centerYAnchor],
            [_spinner.widthAnchor constraintEqualToConstant:15.0],
            [_spinner.heightAnchor constraintEqualToConstant:15.0],
        ]];

        _titleLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCallout];
        _titleLabel.exBasePointSize = 12.5;
        _titleLabel.exTracking = 0.15;
        _titleLabel.numberOfLines = 0;
        _titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _titleLabel.textColor = [EXTheme textPrimary];

        _detailLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
        _detailLabel.exBasePointSize = 11.5;
        _detailLabel.numberOfLines = 0;
        _detailLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _detailLabel.exLineSpacing = 1.5;
        _detailLabel.textColor = [EXTheme textTertiary];

        _actionButton = [[EXActionButton alloc] initWithTitle:@"" icon:nil style:EXActionButtonStyleOutline];
        _actionButton.compact = YES;
        _actionButton.titlePointSize = 13.0;
        _actionButton.titleTracking = 0.2;
        _actionButton.hidden = YES;
        [_actionButton addTarget:self action:@selector(ex_actionTapped) forControlEvents:UIControlEventTouchUpInside];

        _textStack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _detailLabel, _actionButton]];
        _textStack.axis = UILayoutConstraintAxisVertical;
        _textStack.alignment = UIStackViewAlignmentLeading;
        _textStack.spacing = 0.0;
        _textStack.translatesAutoresizingMaskIntoConstraints = NO;
        [_textStack setCustomSpacing:2.0 afterView:_titleLabel];
        [_textStack setCustomSpacing:8.0 afterView:_detailLabel];
        [_textStack setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

        _tagView = [[EXBadgeView alloc] initWithText:@"PRONTO" symbolName:@"checkmark" style:EXBadgeStyleOutline];
        _tagView.hidden = YES;
        [_tagView setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        UIStackView *outer = [[UIStackView alloc] initWithArrangedSubviews:@[_iconCircle, _textStack, _tagView]];
        outer.axis = UILayoutConstraintAxisHorizontal;
        outer.alignment = UIStackViewAlignmentCenter;
        outer.spacing = 0.0;
        outer.translatesAutoresizingMaskIntoConstraints = NO;
        [outer setCustomSpacing:11.0 afterView:_iconCircle];
        [outer setCustomSpacing:8.0 afterView:_textStack];
        [self addSubview:outer];
        [NSLayoutConstraint activateConstraints:@[
            [outer.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:12.0],
            [outer.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12.0],
            [outer.topAnchor constraintEqualToAnchor:self.topAnchor constant:10.0],
            [outer.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-10.0],
        ]];
        // Multi-line labels inside a leading-aligned vertical stack need an
        // explicit width so they wrap inside the text column (instead of
        // overflowing under the tag or off-screen).
        [NSLayoutConstraint activateConstraints:@[
            [_titleLabel.widthAnchor constraintEqualToAnchor:_textStack.widthAnchor],
            [_detailLabel.widthAnchor constraintEqualToAnchor:_textStack.widthAnchor],
        ]];
    }
    return self;
}

- (void)applyKind:(EXAccessBannerKind)kind
            title:(NSString *)title
           detail:(NSString *)detail
      actionTitle:(NSString *)actionTitle
{
    BOOL preparing = (kind == EXAccessBannerKindPreparing);
    _spinner.hidden = !preparing;
    _spinner.spinning = preparing;
    _iconView.hidden = preparing;
    if (!preparing) {
        NSString *symbolName = (kind == EXAccessBannerKindReady) ? @"checkmark.shield.fill" : @"exclamationmark.triangle.fill";
        NSString *fallback = (kind == EXAccessBannerKindReady) ? @"checkmark.shield" : @"exclamationmark.triangle";
        _iconView.image = [EXTheme symbolNamed:symbolName fallback:fallback pointSize:15.0 weight:UIFontWeightSemibold];
        _iconView.tintColor = (kind == EXAccessBannerKindReady) ? [EXTheme textPrimary] : [EXTheme inkWithAlpha:0.92];
    }
    _titleLabel.exPlainText = title;
    _titleLabel.hidden = (title.length == 0);
    _detailLabel.exPlainText = detail;
    _detailLabel.hidden = (detail.length == 0);
    _actionButton.hidden = (actionTitle.length == 0);
    if (actionTitle.length > 0) _actionButton.titleText = actionTitle;
    _tagView.hidden = (kind != EXAccessBannerKindReady);
    if (kind == EXAccessBannerKindReady) {
        [_tagView setText:@"PRONTO" symbolName:@"checkmark" style:EXBadgeStyleOutline spinning:NO];
    }
    [self setNeedsLayout];
}

- (void)ex_actionTapped
{
    if (_onAction != nil) _onAction();
}

@end

#pragma mark - EXSkeletonCardView

/// Static skeleton row shown while the initial /me payload is loading.
@interface EXSkeletonCardView : UIView
@end

@implementation EXSkeletonCardView

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [EXTheme inkWithAlpha:0.05];
        self.layer.cornerRadius = EXCardCornerRadius;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [EXTheme inkWithAlpha:0.06].CGColor;
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        self.accessibilityElementsHidden = YES;
        [self.heightAnchor constraintEqualToConstant:104.0].active = YES;

        UIView *tile = [[UIView alloc] initWithFrame:CGRectZero];
        tile.translatesAutoresizingMaskIntoConstraints = NO;
        tile.backgroundColor = [EXTheme inkWithAlpha:0.06];
        tile.layer.cornerRadius = 16.0;
        [tile.widthAnchor constraintEqualToConstant:52.0].active = YES;
        [tile.heightAnchor constraintEqualToConstant:52.0].active = YES;
        [self addSubview:tile];

        UIView *lineOne = [[UIView alloc] initWithFrame:CGRectZero];
        lineOne.translatesAutoresizingMaskIntoConstraints = NO;
        lineOne.backgroundColor = [EXTheme inkWithAlpha:0.07];
        lineOne.layer.cornerRadius = 7.0;
        [lineOne.widthAnchor constraintEqualToConstant:120.0].active = YES;
        [lineOne.heightAnchor constraintEqualToConstant:14.0].active = YES;

        UIView *lineTwo = [[UIView alloc] initWithFrame:CGRectZero];
        lineTwo.translatesAutoresizingMaskIntoConstraints = NO;
        lineTwo.backgroundColor = [EXTheme inkWithAlpha:0.05];
        lineTwo.layer.cornerRadius = 5.0;
        [lineTwo.widthAnchor constraintEqualToConstant:170.0].active = YES;
        [lineTwo.heightAnchor constraintEqualToConstant:10.0].active = YES;

        UIView *lineThree = [[UIView alloc] initWithFrame:CGRectZero];
        lineThree.translatesAutoresizingMaskIntoConstraints = NO;
        lineThree.backgroundColor = [EXTheme inkWithAlpha:0.05];
        lineThree.layer.cornerRadius = 8.0;
        [lineThree.widthAnchor constraintEqualToConstant:88.0].active = YES;
        [lineThree.heightAnchor constraintEqualToConstant:16.0].active = YES;

        UIStackView *lines = [[UIStackView alloc] initWithArrangedSubviews:@[lineOne, lineTwo, lineThree]];
        lines.axis = UILayoutConstraintAxisVertical;
        lines.alignment = UIStackViewAlignmentLeading;
        lines.spacing = 9.0;
        lines.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:lines];

        UIView *toggle = [[UIView alloc] initWithFrame:CGRectZero];
        toggle.translatesAutoresizingMaskIntoConstraints = NO;
        toggle.backgroundColor = [EXTheme inkWithAlpha:0.06];
        toggle.layer.cornerRadius = 16.0;
        [toggle.widthAnchor constraintEqualToConstant:52.0].active = YES;
        [toggle.heightAnchor constraintEqualToConstant:32.0].active = YES;
        [self addSubview:toggle];

        [NSLayoutConstraint activateConstraints:@[
            [tile.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],
            [tile.topAnchor constraintEqualToAnchor:self.topAnchor constant:16.0],
            [lines.leadingAnchor constraintEqualToAnchor:tile.trailingAnchor constant:14.0],
            [lines.topAnchor constraintEqualToAnchor:self.topAnchor constant:19.0],
            [lines.trailingAnchor constraintLessThanOrEqualToAnchor:toggle.leadingAnchor constant:-8.0],
            [toggle.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-16.0],
            [toggle.topAnchor constraintEqualToAnchor:self.topAnchor constant:16.0],
        ]];
    }
    return self;
}

@end

#pragma mark - EXGroupSegmentedControl (task-73/84: SOMENTE HS × HS + ANTENA × HOLOGRAMA)

typedef NS_ENUM(NSInteger, EXFunctionGroup) {
    EXFunctionGroupHSOnly = 0,     // identifiers WITHOUT _antena and not HOLOGRAMA
    EXFunctionGroupHSAntenna = 1,  // identifiers ending in _antena
    EXFunctionGroupHologram = 2,   // task-84: identifiers containing "holograma" / icon weapon
};

/// Group is derived only from the API identifier/icon — no hard-coded function ids.
/// task-84: HOLOGRAMA ARMAS (`ext_holograma_armas`, icon `weapon`, sort 109) is
/// classified BEFORE the `_antena` suffix test; the 8 HS functions are unchanged.
static NSInteger EXFunctionGroupForInfo(EXFunctionInfo *function)
{
    NSString *identifier = [function.identifier lowercaseString] ?: @"";
    NSString *iconName = [function.icon lowercaseString] ?: @"";
    if ([identifier rangeOfString:@"holograma"].location != NSNotFound ||
        [iconName isEqualToString:@"weapon"] ||
        [identifier rangeOfString:@"weapon"].location != NSNotFound) {
        return EXFunctionGroupHologram;
    }
    return [identifier hasSuffix:@"_antena"] ? EXFunctionGroupHSAntenna : EXFunctionGroupHSOnly;
}

static NSString *EXFunctionGroupTitle(NSInteger group)
{
    switch (group) {
        case EXFunctionGroupHSAntenna: return @"HS + ANTENA";
        case EXFunctionGroupHologram: return @"HOLOGRAMA";
        default: return @"SOMENTE HS";
    }
}

/// One half of the segmented separator. Purely presentational: the parent
/// control slides the white indicator pill and reports taps via onChange.
@interface EXGroupSegmentButton : UIControl
@property (nonatomic, copy, readonly) NSString *segmentTitle;
@property (nonatomic, readonly) UIView *activeDot;
- (instancetype)initWithTitle:(NSString *)title;
- (void)setChosen:(BOOL)chosen;
- (void)setActiveDotVisible:(BOOL)visible;
@end

@implementation EXGroupSegmentButton {
    EXLabel *_titleLabel;
    BOOL _chosen;
}

- (instancetype)initWithTitle:(NSString *)title
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _segmentTitle = [title copy];
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.backgroundColor = [UIColor clearColor];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.accessibilityLabel = title;

        // task-84 typography: 3 segments fit 390 pt — uppercase 11.5 pt semibold,
        // centred, one line (HS + ANTENA is the widest title).
        _titleLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCallout];
        _titleLabel.exBasePointSize = 11.5;
        _titleLabel.exUppercaseText = YES;
        _titleLabel.textAlignment = NSTextAlignmentCenter;
        _titleLabel.numberOfLines = 1;
        _titleLabel.userInteractionEnabled = NO;
        [_titleLabel applyText:title color:[EXTheme textSecondary]];
        [self addSubview:_titleLabel];

        // Small dot = this group contains the active function (state never lost
        // while the other group is being shown).
        _activeDot = [[UIView alloc] initWithFrame:CGRectZero];
        _activeDot.translatesAutoresizingMaskIntoConstraints = NO;
        _activeDot.backgroundColor = [EXTheme textPrimary];
        _activeDot.layer.cornerRadius = 3.0;
        _activeDot.hidden = YES;
        _activeDot.userInteractionEnabled = NO;
        _activeDot.isAccessibilityElement = NO;
        [self addSubview:_activeDot];

        [NSLayoutConstraint activateConstraints:@[
            [_titleLabel.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [_titleLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_activeDot.widthAnchor constraintEqualToConstant:5.0],
            [_activeDot.heightAnchor constraintEqualToConstant:5.0],
            [_activeDot.leadingAnchor constraintEqualToAnchor:_titleLabel.trailingAnchor constant:4.0],
            [_activeDot.centerYAnchor constraintEqualToAnchor:_titleLabel.centerYAnchor],
        ]];
    }
    return self;
}

- (void)setChosen:(BOOL)chosen
{
    _chosen = chosen;
    _titleLabel.textColor = chosen ? [EXTheme inverseText] : [EXTheme textSecondary];
    _activeDot.backgroundColor = chosen ? [EXTheme inverseText] : [EXTheme textPrimary];
    if (chosen) {
        self.accessibilityTraits = UIAccessibilityTraitButton | UIAccessibilityTraitSelected;
        self.accessibilityValue = @"Selecionado";
        self.accessibilityHint = nil;
    } else {
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.accessibilityValue = nil;
        self.accessibilityHint = [NSString stringWithFormat:@"Mostra as funções %@", _segmentTitle];
    }
}

- (void)setActiveDotVisible:(BOOL)visible
{
    _activeDot.hidden = !visible;
}

- (void)setHighlighted:(BOOL)highlighted
{
    [super setHighlighted:highlighted];
    if (!_chosen) _titleLabel.textColor = highlighted ? [EXTheme textPrimary] : [EXTheme textSecondary];
}

@end

/// Inline three-segment separator for Início (task-73/84). It is NOT a tab bar
/// item and does not create any new screen: tapping "SOMENTE HS" / "HS + ANTENA"
/// / "HOLOGRAMA" switches the cards shown in the same Início scroll view. The
/// white pill indicator slides with a spring (Reduce Motion → instant).
@interface EXGroupSegmentedControl : UIView
@property (nonatomic, readonly) NSInteger selectedIndex;
@property (nonatomic, copy, nullable) void (^onChange)(NSInteger index);
- (instancetype)initWithTitles:(NSArray<NSString *> *)titles;
- (void)setSelectedIndex:(NSInteger)index animated:(BOOL)animated;
- (void)setActiveDotVisible:(BOOL)visible forSegment:(NSInteger)index;
@end

@implementation EXGroupSegmentedControl {
    UIView *_indicator;
    NSMutableArray<EXGroupSegmentButton *> *_segments;
    NSMutableArray<NSLayoutConstraint *> *_indicatorLeadings;
    NSInteger _selectedIndex;
}

- (instancetype)initWithTitles:(NSArray<NSString *> *)titles
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.backgroundColor = [EXTheme inkWithAlpha:0.055];
        self.layer.cornerRadius = 24.0;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [EXTheme inkWithAlpha:0.16].CGColor;
        self.clipsToBounds = NO;
        self.shouldGroupAccessibilityChildren = YES;
        _selectedIndex = 0;
        _segments = [NSMutableArray array];
        _indicatorLeadings = [NSMutableArray array];

        _indicator = [[UIView alloc] initWithFrame:CGRectZero];
        _indicator.translatesAutoresizingMaskIntoConstraints = NO;
        _indicator.backgroundColor = [EXTheme inverseBackground];
        _indicator.layer.cornerRadius = 20.0;
        _indicator.layer.shadowColor = [UIColor blackColor].CGColor;
        _indicator.layer.shadowOpacity = 0.28f;
        _indicator.layer.shadowRadius = 7.0;
        _indicator.layer.shadowOffset = CGSizeMake(0.0, 3.0);
        _indicator.userInteractionEnabled = NO;
        _indicator.isAccessibilityElement = NO;
        _indicator.accessibilityElementsHidden = YES;
        [self addSubview:_indicator];

        UIStackView *stack = [[UIStackView alloc] init];
        stack.axis = UILayoutConstraintAxisHorizontal;
        stack.alignment = UIStackViewAlignmentFill;
        stack.distribution = UIStackViewDistributionFillEqually;
        stack.spacing = 0.0;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:stack];

        for (NSUInteger index = 0; index < titles.count; index++) {
            EXGroupSegmentButton *button = [[EXGroupSegmentButton alloc] initWithTitle:titles[index]];
            button.tag = (NSInteger)index;
            [button addTarget:self action:@selector(ex_segmentTapped:) forControlEvents:UIControlEventTouchUpInside];
            [stack addArrangedSubview:button];
            [_segments addObject:button];
        }

        NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithArray:@[
            [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:4.0],
            [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-4.0],
            [stack.topAnchor constraintEqualToAnchor:self.topAnchor constant:4.0],
            [stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-4.0],
            [_indicator.topAnchor constraintEqualToAnchor:stack.topAnchor],
            [_indicator.bottomAnchor constraintEqualToAnchor:stack.bottomAnchor],
        ]];
        if (_segments.count > 0) {
            [constraints addObject:[_indicator.widthAnchor constraintEqualToAnchor:_segments[0].widthAnchor]];
        }
        // task-84: one leading constraint per segment (works for 2, 3, … titles);
        // only the selected segment's constraint is active, so the white pill
        // slides to any segment (HOLOGRAMA = index 2 included).
        for (NSUInteger index = 0; index < _segments.count; index++) {
            NSLayoutConstraint *leading = [_indicator.leadingAnchor constraintEqualToAnchor:_segments[index].leadingAnchor];
            leading.active = (index == 0);
            [_indicatorLeadings addObject:leading];
        }
        [NSLayoutConstraint activateConstraints:constraints];
        if (_segments.count > 0) [_segments[0] setChosen:YES];
    }
    return self;
}

- (CGSize)intrinsicContentSize
{
    return CGSizeMake(UIViewNoIntrinsicMetric, 48.0);
}

- (void)setSelectedIndex:(NSInteger)index animated:(BOOL)animated
{
    if (index < 0 || index >= (NSInteger)_segments.count) return;
    if (index == _selectedIndex) {
        for (NSUInteger i = 0; i < _segments.count; i++) [_segments[i] setChosen:(i == (NSUInteger)index)];
        return;
    }
    _selectedIndex = index;
    for (NSUInteger i = 0; i < _segments.count; i++) [_segments[i] setChosen:(i == (NSUInteger)index)];
    for (NSUInteger i = 0; i < _indicatorLeadings.count; i++) {
        _indicatorLeadings[i].active = (i == (NSUInteger)index);
    }
    BOOL animate = animated && !UIAccessibilityIsReduceMotionEnabled();
    if (animate) {
        [UIView animateWithDuration:0.32
                              delay:0.0
             usingSpringWithDamping:0.88
              initialSpringVelocity:0.35
                            options:(UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction)
                         animations:^{
            [self layoutIfNeeded];
        } completion:nil];
    } else {
        [self layoutIfNeeded];
    }
}

- (void)setActiveDotVisible:(BOOL)visible forSegment:(NSInteger)index
{
    if (index < 0 || index >= (NSInteger)_segments.count) return;
    [_segments[index] setActiveDotVisible:visible];
}

- (void)ex_segmentTapped:(EXGroupSegmentButton *)sender
{
    NSInteger index = sender.tag;
    if (index == _selectedIndex) return;
    if (self.onChange != nil) self.onChange(index);
}

@end

#pragma mark - EXHomeViewController

@interface EXHomeViewController () <EXFunctionCardViewDelegate>
@end

@implementation EXHomeViewController {
    UIScrollView *_scrollView;
    UIView *_contentView;
    UIView *_column;
    UIStackView *_rootStack;
    NSLayoutConstraint *_columnWidthConstraint;

    UIView *_topbar;
    EXLabel *_brandLabel;
    EXStatusPillView *_statusPill;
    EXIconButton *_refreshButton;
    EXIconButton *_themeButton;

    UIStackView *_pagehead;
    EXAccessBannerView *_accessBanner;
    EXNoticeView *_warningNotice;
    NSString *_shownWarning;
    NSInteger _lastAccessBannerKind;
    EXGroupSegmentedControl *_groupControl;
    EXNoticeView *_activeElsewhereNotice;

    UIView *_loadingRow;
    EXRingSpinnerView *_loadingSpinner;
    EXLabel *_loadingLabel;
    UIStackView *_skeletonStack;
    UIStackView *_cardsStack;
    EXLabel *_emptyLabel;

    UIRefreshControl *_refreshControl;

    NSMutableArray<EXFunctionCardView *> *_cards;
    NSArray<NSString *> *_cardIDs;
    NSArray<EXFunctionInfo *> *_functions;
    NSInteger _selectedGroup;
    NSInteger _arrangedGroup;
    NSInteger _currentColumns;
    BOOL _columnsInitialized;
    BOOL _didAnimateInitialCards;

    BOOL _refreshing;
    BOOL _configuringAccess;
    BOOL _didAutoPromptCarrier;
    BOOL _autoPromptScheduled;
    BOOL _didDebugScrollHome;
    BOOL _didDebugModal;
    BOOL _operationInProgress;
    NSString *_operationFunctionID;
    NSString *_operationName;
    BOOL _operationDeactivating;
    // task-39: toggle that triggered the kernel confirmation. After the
    // kernel chain + prepareAccess (which creates the first-access baseline)
    // succeed, the same toggle is resumed automatically. Cleared on cancel,
    // failure or when the manual "Ativar acesso kernel" CTA starts.
    NSString *_pendingKernelToggleFunctionID;
}

- (instancetype)initWithNibName:(NSString *)nibName bundle:(NSBundle *)bundle
{
    self = [super initWithNibName:nibName bundle:bundle];
    if (self) {
        self.overrideUserInterfaceStyle = [EXTheme userInterfaceStyle];
        _cards = [NSMutableArray array];
        _cardIDs = @[];
        _functions = @[];
        _selectedGroup = EXFunctionGroupHSOnly;   // default = SOMENTE HS
        _arrangedGroup = -1;
        _currentColumns = -1;
        _lastAccessBannerKind = -1;
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIStatusBarStyle)preferredStatusBarStyle
{
    return UIStatusBarStyleLightContent;
}

- (EXMainTabController *)ex_mainTab
{
    UIViewController *parent = self.parentViewController;
    if ([parent isKindOfClass:[EXMainTabController class]]) return (EXMainTabController *)parent;
    return nil;
}

#pragma mark - Lifecycle

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.view.opaque = NO;
    [self ex_buildInterface];

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self
               selector:@selector(ex_sessionDidChange:)
                   name:EXSessionDidChangeNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(ex_accessDidChange:)
                   name:EXAccessStateDidChangeNotification
                 object:nil];

    [self ex_reloadFromSession];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    [self ex_reloadFromSession];
    EXSession *session = [EXSession sharedSession];
    if (session.isAuthenticated && session.accessState == EXAccessStateUnknown && !session.isPreparingAccess) {
        [session prepareAccessWithCompletion:nil];
    }
    [self ex_maybeAutoPromptCarrier];
    [self ex_debugHooksIfNeeded];
}

- (void)viewWillLayoutSubviews
{
    [super viewWillLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.view.bounds);
    if (width <= 0.0) return;
    CGFloat margin = [EXTheme screenMarginForWidth:width];
    CGFloat constant = -2.0 * margin;
    if (fabs(_columnWidthConstraint.constant - constant) > 0.5) {
        _columnWidthConstraint.constant = constant;
    }
    [self ex_arrangeCardsForWidth:width];
}

#pragma mark - Building

- (void)ex_buildInterface
{
    _scrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    _scrollView.backgroundColor = [UIColor clearColor];
    _scrollView.opaque = NO;
    _scrollView.showsVerticalScrollIndicator = YES;
    _scrollView.showsHorizontalScrollIndicator = NO;
    _scrollView.alwaysBounceVertical = YES;
    _scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAlways;
    [self.view addSubview:_scrollView];

    _refreshControl = [[UIRefreshControl alloc] init];
    _refreshControl.tintColor = [EXTheme textPrimary];
    [_refreshControl addTarget:self action:@selector(ex_pullToRefresh) forControlEvents:UIControlEventValueChanged];
    _scrollView.refreshControl = _refreshControl;

    _contentView = [[UIView alloc] initWithFrame:CGRectZero];
    _contentView.translatesAutoresizingMaskIntoConstraints = NO;
    _contentView.backgroundColor = [UIColor clearColor];
    [_scrollView addSubview:_contentView];

    _column = [[UIView alloc] initWithFrame:CGRectZero];
    _column.translatesAutoresizingMaskIntoConstraints = NO;
    _column.backgroundColor = [UIColor clearColor];
    [_contentView addSubview:_column];

    _rootStack = [[UIStackView alloc] init];
    _rootStack.axis = UILayoutConstraintAxisVertical;
    _rootStack.alignment = UIStackViewAlignmentFill;
    _rootStack.spacing = 0.0;
    _rootStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_column addSubview:_rootStack];

    // Top bar: wordmark · status pill · refresh.
    _brandLabel = [[EXLabel alloc] initWithStyle:EXTextStyleWordmark];
    _brandLabel.exBasePointSize = 15.0;
    _brandLabel.exTracking = 3.2;
    _brandLabel.exMaximumScale = 1.25;
    [_brandLabel applyText:@"EXTERNAL IOS" color:[EXTheme textPrimary]];
    // task-86: with the 44 pt theme button in the topbar, the wordmark may shrink
    // slightly on 360 pt instead of overflowing/truncating the row.
    _brandLabel.adjustsFontSizeToFitWidth = YES;
    _brandLabel.minimumScaleFactor = 0.72;
    _brandLabel.lineBreakMode = NSLineBreakByClipping;
    [_brandLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    UIView *spacer = [[UIView alloc] initWithFrame:CGRectZero];
    spacer.translatesAutoresizingMaskIntoConstraints = NO;
    spacer.backgroundColor = [UIColor clearColor];
    [spacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [spacer setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    _statusPill = [[EXStatusPillView alloc] initWithText:@"INATIVA" dotFilled:NO];

    _refreshButton = [[EXIconButton alloc] initWithSymbol:@"arrow.clockwise" accessibilityLabel:@"Atualizar"];
    [_refreshButton addTarget:self action:@selector(ex_refreshButtonTapped) forControlEvents:UIControlEventTouchUpInside];

    // task-86: seletor de tema NO TOPO (44×44, ao lado do wordmark/status/refresh).
    // Tema preto mostra sol (ação: ativar tema branco); tema branco mostra lua.
    _themeButton = [[EXIconButton alloc] initWithSymbol:([EXTheme isLightTheme] ? @"moon.fill" : @"sun.max.fill")
                                      accessibilityLabel:([EXTheme isLightTheme] ? @"Ativar tema preto" : @"Ativar tema branco")];
    _themeButton.accessibilityValue = [EXTheme isLightTheme] ? @"Tema atual: branco" : @"Tema atual: preto";
    _themeButton.accessibilityHint = @"Alterna entre os temas preto e branco";
    [_themeButton addTarget:self action:@selector(ex_themeTapped) forControlEvents:UIControlEventTouchUpInside];

    _topbar = [[UIView alloc] initWithFrame:CGRectZero];
    _topbar.translatesAutoresizingMaskIntoConstraints = NO;
    _topbar.backgroundColor = [UIColor clearColor];
    UIStackView *topbarStack = [[UIStackView alloc] initWithArrangedSubviews:@[_brandLabel, spacer, _themeButton, _statusPill, _refreshButton]];
    topbarStack.axis = UILayoutConstraintAxisHorizontal;
    topbarStack.alignment = UIStackViewAlignmentCenter;
    topbarStack.spacing = 6.0;   // task-86: room for the theme button even at 360 pt
    topbarStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_topbar addSubview:topbarStack];
    [NSLayoutConstraint activateConstraints:@[
        [_topbar.heightAnchor constraintEqualToConstant:44.0],
        [topbarStack.leadingAnchor constraintEqualToAnchor:_topbar.leadingAnchor],
        [topbarStack.trailingAnchor constraintEqualToAnchor:_topbar.trailingAnchor],
        [topbarStack.topAnchor constraintEqualToAnchor:_topbar.topAnchor],
        [topbarStack.bottomAnchor constraintEqualToAnchor:_topbar.bottomAnchor],
    ]];

    // Page head.
    EXEyebrowView *eyebrow = [[EXEyebrowView alloc] initWithText:@"FUNÇÕES EXTERNAS" showsRule:YES];
    EXLabel *title = [[EXLabel alloc] initWithStyle:EXTextStyleDisplay];
    title.exBasePointSize = 31.0;   // task-73: slightly stronger display hierarchy
    title.numberOfLines = 0;
    title.lineBreakMode = NSLineBreakByWordWrapping;
    title.exLineSpacing = 1.0;
    [title applyText:@"Escolha sua função" color:[EXTheme textPrimary]];
    // Minimal page head (task-34): eyebrow + title + a one-line safety hint.
    // The old long lead ("Uma função ativa por vez. Feche o Free Fire antes de
    // ativar, trocar ou desativar.") was removed; the short hint keeps the
    // contract's "close Free Fire before activating" recommendation visible
    // without a paragraph.
    UIImageView *hintIcon = [[UIImageView alloc] initWithFrame:CGRectZero];
    hintIcon.image = [EXTheme symbolNamed:@"info.circle" fallback:@"info.circle.fill" pointSize:12.0 weight:UIFontWeightRegular];
    hintIcon.tintColor = [EXTheme textTertiary];
    hintIcon.contentMode = UIViewContentModeScaleAspectFit;
    hintIcon.translatesAutoresizingMaskIntoConstraints = NO;
    hintIcon.isAccessibilityElement = NO;
    hintIcon.accessibilityElementsHidden = YES;
    [hintIcon.widthAnchor constraintEqualToConstant:14.0].active = YES;
    [hintIcon.heightAnchor constraintEqualToConstant:14.0].active = YES;
    EXLabel *hintLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    hintLabel.exBasePointSize = 12.5;   // task-73 legibility
    hintLabel.numberOfLines = 0;
    hintLabel.lineBreakMode = NSLineBreakByWordWrapping;
    [hintLabel applyText:@"Feche o Free Fire antes de ativar." color:[EXTheme textTertiary]];
    UIStackView *hintRow = [[UIStackView alloc] initWithArrangedSubviews:@[hintIcon, hintLabel]];
    hintRow.axis = UILayoutConstraintAxisHorizontal;
    hintRow.alignment = UIStackViewAlignmentCenter;
    hintRow.spacing = 5.0;
    hintRow.translatesAutoresizingMaskIntoConstraints = NO;
    _pagehead = [[UIStackView alloc] initWithArrangedSubviews:@[eyebrow, title, hintRow]];
    _pagehead.axis = UILayoutConstraintAxisVertical;
    _pagehead.alignment = UIStackViewAlignmentFill;
    _pagehead.spacing = 0.0;
    [_pagehead setCustomSpacing:8.0 afterView:eyebrow];
    [_pagehead setCustomSpacing:8.0 afterView:title];

    // Access strip.
    _accessBanner = [[EXAccessBannerView alloc] initWithFrame:CGRectZero];
    __weak typeof(self) weakSelf = self;
    _accessBanner.onAction = ^{
        [weakSelf ex_accessActionTapped];
    };

    // Warning notice (warningMessage from /me reconcile or a partial failure).
    _warningNotice = [[EXNoticeView alloc] initWithTone:EXNoticeToneAttention];
    _warningNotice.hidden = YES;
    _warningNotice.onAction = ^{
        [weakSelf ex_dismissWarning];
    };

    // task-73/84: inline group separator — SOMENTE HS (default) × HS + ANTENA × HOLOGRAMA.
    // Same Início screen and same scroll view; no new tab bar item, no new screen.
    _groupControl = [[EXGroupSegmentedControl alloc] initWithTitles:@[@"SOMENTE HS", @"HS + ANTENA", @"HOLOGRAMA"]];
    _groupControl.onChange = ^(NSInteger index) {
        [weakSelf ex_selectGroupAtIndex:index animated:YES revealActive:NO];
    };
    _activeElsewhereNotice = [[EXNoticeView alloc] initWithTone:EXNoticeToneNeutral];
    _activeElsewhereNotice.hidden = YES;

    // Loading row + skeleton.
    _loadingRow = [[UIView alloc] initWithFrame:CGRectZero];
    _loadingRow.translatesAutoresizingMaskIntoConstraints = NO;
    _loadingRow.backgroundColor = [UIColor clearColor];
    _loadingRow.isAccessibilityElement = YES;
    _loadingRow.accessibilityLabel = @"Carregando funções…";
    _loadingRow.accessibilityTraits = UIAccessibilityTraitStaticText;
    _loadingSpinner = [[EXRingSpinnerView alloc] initWithDiameter:15.0 lineWidth:1.6];
    _loadingSpinner.spinning = YES;
    _loadingSpinner.translatesAutoresizingMaskIntoConstraints = NO;
    _loadingLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    _loadingLabel.exBasePointSize = 12.5;
    _loadingLabel.textAlignment = NSTextAlignmentCenter;
    _loadingLabel.textColor = [EXTheme textTertiary];
    _loadingLabel.exPlainText = @"Carregando funções…";
    UIStackView *loadingStack = [[UIStackView alloc] initWithArrangedSubviews:@[_loadingSpinner, _loadingLabel]];
    loadingStack.axis = UILayoutConstraintAxisHorizontal;
    loadingStack.alignment = UIStackViewAlignmentCenter;
    loadingStack.spacing = 8.0;
    loadingStack.translatesAutoresizingMaskIntoConstraints = NO;
    loadingStack.userInteractionEnabled = NO;
    [_loadingRow addSubview:loadingStack];
    [NSLayoutConstraint activateConstraints:@[
        [_loadingRow.heightAnchor constraintEqualToConstant:32.0],
        [_loadingSpinner.widthAnchor constraintEqualToConstant:15.0],
        [_loadingSpinner.heightAnchor constraintEqualToConstant:15.0],
        [loadingStack.centerXAnchor constraintEqualToAnchor:_loadingRow.centerXAnchor],
        [loadingStack.centerYAnchor constraintEqualToAnchor:_loadingRow.centerYAnchor],
    ]];

    _skeletonStack = [[UIStackView alloc] init];
    _skeletonStack.axis = UILayoutConstraintAxisVertical;
    _skeletonStack.alignment = UIStackViewAlignmentFill;
    _skeletonStack.spacing = EXCardGap;
    for (NSInteger index = 0; index < 4; index++) {
        [_skeletonStack addArrangedSubview:[[EXSkeletonCardView alloc] initWithFrame:CGRectZero]];
    }

    _cardsStack = [[UIStackView alloc] init];
    _cardsStack.axis = UILayoutConstraintAxisVertical;
    _cardsStack.alignment = UIStackViewAlignmentFill;
    _cardsStack.spacing = EXCardGap;
    _cardsStack.translatesAutoresizingMaskIntoConstraints = NO;

    _emptyLabel = [[EXLabel alloc] initWithStyle:EXTextStyleBody];
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    [_emptyLabel applyText:@"Nenhuma função disponível no momento." color:[EXTheme textSecondary]];
    _emptyLabel.hidden = YES;

    // Trust note.
    UIView *trustContainer = [[UIView alloc] initWithFrame:CGRectZero];
    trustContainer.translatesAutoresizingMaskIntoConstraints = NO;
    trustContainer.backgroundColor = [UIColor clearColor];
    UIImageView *trustIcon = [[UIImageView alloc] initWithFrame:CGRectZero];
    trustIcon.image = [EXTheme symbolNamed:@"lock.fill" fallback:@"lock" pointSize:10.5 weight:UIFontWeightSemibold];
    trustIcon.tintColor = [EXTheme textTertiary];
    trustIcon.contentMode = UIViewContentModeCenter;
    trustIcon.translatesAutoresizingMaskIntoConstraints = NO;
    [trustIcon.widthAnchor constraintEqualToConstant:12.0].active = YES;
    [trustIcon.heightAnchor constraintEqualToConstant:12.0].active = YES;
    EXLabel *trustLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    trustLabel.exBasePointSize = 11.5;
    trustLabel.numberOfLines = 0;
    trustLabel.lineBreakMode = NSLineBreakByWordWrapping;
    trustLabel.textAlignment = NSTextAlignmentCenter;
    [trustLabel applyText:@"O arquivo original do Free Fire é preservado e restaurado ao desativar."
                     color:[EXTheme textTertiary]];
    UIStackView *trustStack = [[UIStackView alloc] initWithArrangedSubviews:@[trustIcon, trustLabel]];
    trustStack.axis = UILayoutConstraintAxisHorizontal;
    trustStack.alignment = UIStackViewAlignmentTop;
    trustStack.spacing = 5.0;
    trustStack.translatesAutoresizingMaskIntoConstraints = NO;
    [trustContainer addSubview:trustStack];
    [NSLayoutConstraint activateConstraints:@[
        [trustStack.centerXAnchor constraintEqualToAnchor:trustContainer.centerXAnchor],
        [trustStack.topAnchor constraintEqualToAnchor:trustContainer.topAnchor],
        [trustStack.bottomAnchor constraintEqualToAnchor:trustContainer.bottomAnchor],
        [trustStack.leadingAnchor constraintGreaterThanOrEqualToAnchor:trustContainer.leadingAnchor constant:8.0],
        [trustStack.trailingAnchor constraintLessThanOrEqualToAnchor:trustContainer.trailingAnchor constant:-8.0],
    ]];

    NSArray<UIView *> *arranged = @[
        _topbar, _pagehead, _accessBanner, _warningNotice, _groupControl, _activeElsewhereNotice,
        _loadingRow, _skeletonStack, _cardsStack, _emptyLabel, trustContainer,
    ];
    for (UIView *view in arranged) [_rootStack addArrangedSubview:view];
    [_rootStack setCustomSpacing:12.0 afterView:_topbar];
    [_rootStack setCustomSpacing:16.0 afterView:_pagehead];
    [_rootStack setCustomSpacing:12.0 afterView:_accessBanner];
    [_rootStack setCustomSpacing:12.0 afterView:_warningNotice];
    [_rootStack setCustomSpacing:14.0 afterView:_groupControl];
    [_rootStack setCustomSpacing:12.0 afterView:_activeElsewhereNotice];
    [_rootStack setCustomSpacing:12.0 afterView:_loadingRow];
    [_rootStack setCustomSpacing:16.0 afterView:_skeletonStack];
    [_rootStack setCustomSpacing:16.0 afterView:_cardsStack];
    [_rootStack setCustomSpacing:16.0 afterView:_emptyLabel];

    _columnWidthConstraint = [_column.widthAnchor constraintEqualToAnchor:_contentView.widthAnchor constant:-32.0];
    _columnWidthConstraint.priority = 999.0;

    [NSLayoutConstraint activateConstraints:@[
        [_scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_scrollView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [_contentView.leadingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.leadingAnchor],
        [_contentView.trailingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.trailingAnchor],
        [_contentView.topAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.topAnchor],
        [_contentView.bottomAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.bottomAnchor],
        [_contentView.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor],

        [_column.topAnchor constraintEqualToAnchor:_contentView.topAnchor constant:6.0],
        [_column.bottomAnchor constraintEqualToAnchor:_contentView.bottomAnchor constant:-28.0],
        [_column.centerXAnchor constraintEqualToAnchor:_contentView.centerXAnchor],
        _columnWidthConstraint,
        [_column.widthAnchor constraintLessThanOrEqualToConstant:EXContentMaxWidth],

        [_rootStack.leadingAnchor constraintEqualToAnchor:_column.leadingAnchor],
        [_rootStack.trailingAnchor constraintEqualToAnchor:_column.trailingAnchor],
        [_rootStack.topAnchor constraintEqualToAnchor:_column.topAnchor],
        [_rootStack.bottomAnchor constraintEqualToAnchor:_column.bottomAnchor],
    ]];
}

#pragma mark - Access banner / warning

- (void)ex_updateAccessBanner
{
    EXSession *session = [EXSession sharedSession];
    EXAccessState state = session.accessState;
    if (session.isPreparingAccess || state == EXAccessStatePreparing || state == EXAccessStateUnknown) {
        NSString *detail = session.accessDetail.length > 0 ? session.accessDetail : @"Verificando o container do Free Fire.";
        [self ex_applyAccessBannerKind:EXAccessBannerKindPreparing title:@"Preparando acesso..." detail:detail actionTitle:nil];
        return;
    }
    switch (state) {
        case EXAccessStateReady: {
            NSString *title = session.accessTitle.length > 0 ? session.accessTitle : @"Acesso pronto";
            NSString *detail = session.accessDetail.length > 0 ? session.accessDetail : @"Container e assetindexer do Free Fire localizados.";
            [self ex_applyAccessBannerKind:EXAccessBannerKindReady title:title detail:detail actionTitle:nil];
            break;
        }
        case EXAccessStateNeedsCarrier: {
            NSString *detail = session.accessDetail.length > 0 ? session.accessDetail : @"Escolha a pasta do carrier hotd0g para continuar.";
            [self ex_applyAccessBannerKind:EXAccessBannerKindNeedsCarrier title:@"Acesso necessário" detail:detail actionTitle:@"Configurar acesso hotd0g"];
            break;
        }
        case EXAccessStateNeedsKernel: {
            // task-44: fixed friendly copy. Never surface session.accessDetail
            // here: the raw EXInjector detail mentions reboot/freeze.
            [self ex_applyAccessBannerKind:EXAccessBannerKindNeedsAccess title:@"Acesso necessário" detail:@"Libere o acesso ao Free Fire para usar as funções." actionTitle:@"Ativar acesso kernel"];
            break;
        }
        case EXAccessStateNeedsAccess: {
            NSString *detail = session.accessDetail.length > 0 ? session.accessDetail : @"Não encontramos o container do Free Fire neste aparelho.";
            [self ex_applyAccessBannerKind:EXAccessBannerKindNeedsAccess title:@"Acesso necessário" detail:detail actionTitle:@"Tentar novamente"];
            break;
        }
        case EXAccessStateError: {
            NSString *detail = session.accessDetail.length > 0 ? session.accessDetail : @"Não foi possível preparar o acesso ao Free Fire.";
            [self ex_applyAccessBannerKind:EXAccessBannerKindError title:@"Falha no acesso" detail:detail actionTitle:@"Tentar novamente"];
            break;
        }
        default:
            break;
    }
}

/// task-74: applies the access banner and, when it BECOMES Ready, gives a single
/// confirmation on Início — a soft scale pulse + VoiceOver announcement. The
/// redundant "Acesso pronto" toast that used to fire in the completion is gone
/// (the banner already says "Acesso pronto"), so the same event no longer shows
/// two confirmations ("aparece duas vezes").
- (void)ex_applyAccessBannerKind:(EXAccessBannerKind)kind
                           title:(NSString *)title
                          detail:(NSString *)detail
                     actionTitle:(nullable NSString *)actionTitle
{
    BOOL becameReady = (kind == EXAccessBannerKindReady && _lastAccessBannerKind != EXAccessBannerKindReady);
    _lastAccessBannerKind = (NSInteger)kind;
    [_accessBanner applyKind:kind title:title detail:detail actionTitle:actionTitle];
    if (becameReady && self.view.window != nil && self.presentedViewController == nil) {
        if (!UIAccessibilityIsReduceMotionEnabled()) {
            _accessBanner.transform = CGAffineTransformIdentity;
            [UIView animateWithDuration:0.16
                                  delay:0.0
                                options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                             animations:^{
                _accessBanner.transform = CGAffineTransformMakeScale(1.015, 1.015);
            } completion:^(BOOL finished) {
                (void)finished;
                [UIView animateWithDuration:0.26
                                      delay:0.0
                     usingSpringWithDamping:0.78
                      initialSpringVelocity:0.3
                                    options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                                 animations:^{
                    _accessBanner.transform = CGAffineTransformIdentity;
                } completion:nil];
            }];
        }
        [EXTheme announce:@"Acesso pronto"];
    }
}

- (void)ex_updateWarning
{
    EXSession *session = [EXSession sharedSession];
    // task-44: kernel failure/timeout warnings carry raw diagnostics ("...reinicie-o",
    // "travando..."); map them to the short friendly fallback copy for the UI.
    NSString *warning = EXAccessUserFacingWarning(session.warningMessage);
    if (warning.length == 0) {
        _warningNotice.hidden = YES;
        _shownWarning = nil;
        return;
    }
    BOOL changed = ![_shownWarning isEqualToString:warning];
    _shownWarning = [warning copy];
    if (changed || _warningNotice.hidden) {
        [_warningNotice configureWithSymbol:@"exclamationmark.triangle.fill"
                                      title:@"Aviso"
                                    message:warning
                                actionTitle:@"Dispensar"];
    }
    _warningNotice.hidden = NO;
    if (changed) [EXTheme announce:[@"Aviso: " stringByAppendingString:warning]];
}

- (void)ex_dismissWarning
{
    [[EXSession sharedSession] clearWarningMessage];
}

#pragma mark - Reload / cards

- (void)ex_reloadFromSession
{
    if (!self.isViewLoaded) return;
    EXSession *session = [EXSession sharedSession];

    // Top-bar pill = licence status (ATIVA / PENDENTE / EXPIRADA / REVOGADA),
    // exactly like the design spec; the active function is shown by the card,
    // its ATIVA badge and the modal.
    EXKeyInfo *keyInfo = session.keyInfo;
    NSString *statusText = keyInfo.statusText.length > 0 ? keyInfo.statusText : @"—";
    [_statusPill setText:statusText dotFilled:(keyInfo != nil && keyInfo.isActive)];

    [self ex_updateAccessBanner];
    [self ex_updateWarning];

    NSArray<EXFunctionInfo *> *functions = session.functions ?: @[];
    [self ex_syncCardsWithFunctions:functions];

    BOOL loaded = functions.count > 0;
    BOOL pending = session.isBusy || session.state == EXSessionStateLoading || session.state == EXSessionStateUnknown || _refreshing;
    BOOL showSkeleton = !loaded && pending;
    _loadingRow.hidden = !showSkeleton;
    _skeletonStack.hidden = !showSkeleton;
    _loadingSpinner.spinning = showSkeleton;
    [self ex_updateGroupUI];
    [self ex_refreshCardsVisibility];

    // task-73: gentle staggered entrance the first time the cards appear.
    if (loaded && !showSkeleton && !_didAnimateInitialCards) {
        _didAnimateInitialCards = YES;
        [self ex_animateVisibleCardsIn];
    }

    _refreshButton.loading = _refreshing;
    _refreshButton.enabled = !(_operationInProgress || _refreshing);
    _refreshControl.enabled = !_operationInProgress;
    // Lock both tabs while a function is being written / restored.
    [[self ex_mainTab] setTabBarInteractionEnabled:!_operationInProgress];
    [self ex_maybeAutoPromptCarrier];
}

- (BOOL)ex_isInteractiveForSession:(EXSession *)session
{
    if (_operationInProgress || _refreshing) return NO;
    if (session == nil || !session.isAuthenticated) return NO;
    if (session.isBusy || session.isPreparingAccess) return NO;
    return session.accessState == EXAccessStateReady;
}

- (void)ex_syncCardsWithFunctions:(NSArray<EXFunctionInfo *> *)functions
{
    NSArray<EXFunctionInfo *> *incoming = functions ?: @[];
    NSMutableArray<NSString *> *ids = [NSMutableArray arrayWithCapacity:incoming.count];
    for (EXFunctionInfo *function in incoming) [ids addObject:function.identifier ?: @""];
    _functions = [incoming copy];
    BOOL sameCards = (_cards.count == incoming.count) && [_cardIDs isEqualToArray:ids];
    if (!sameCards) {
        [self ex_rebuildCardsForFunctions:incoming];
    }
    if (_cards.count != incoming.count) return;

    EXSession *session = [EXSession sharedSession];
    BOOL interactive = [self ex_isInteractiveForSession:session];
    for (NSUInteger index = 0; index < incoming.count; index++) {
        EXFunctionInfo *function = incoming[index];
        EXFunctionCardView *card = _cards[index];
        // task-90: both active functions (1 HS + HOLOGRAMA) light up — use the
        // core's per-id truth, not the legacy single-slot activeFunctionID.
        BOOL active = [session isFunctionActive:function.identifier];
        if (!active && session.activeFunctionID.length > 0) {
            // legacy fallback (single HS) — keeps old sessions/builds rendering.
            active = [session.activeFunctionID isEqualToString:function.identifier];
        }
        NSString *busyText = nil;
        BOOL busySwitchOn = NO;
        if (_operationInProgress && [function.identifier isEqualToString:_operationFunctionID]) {
            busyText = _operationDeactivating ? @"DESATIVANDO…" : @"ATIVANDO…";
            busySwitchOn = _operationDeactivating;
        }
        [card applyFunction:function
                     active:active
                   busyText:busyText
               busySwitchOn:busySwitchOn
                interactive:interactive];
    }
    // Dots / "função ativa em outro grupo" notice + empty copy follow the sync.
    [self ex_updateGroupUI];
}

- (void)ex_rebuildCardsForFunctions:(NSArray<EXFunctionInfo *> *)functions
{
    for (UIView *view in [_cardsStack.arrangedSubviews copy]) {
        [_cardsStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    for (EXFunctionCardView *card in _cards) {
        card.delegate = nil;
        [card removeFromSuperview];
    }
    [_cards removeAllObjects];

    _functions = [functions copy];
    NSMutableArray<NSString *> *ids = [NSMutableArray arrayWithCapacity:functions.count];
    for (EXFunctionInfo *function in functions) {
        EXFunctionCardView *card = [[EXFunctionCardView alloc] initWithFunction:function];
        card.delegate = self;
        [_cards addObject:card];
        [ids addObject:function.identifier ?: @""];
    }
    _cardIDs = [ids copy];
    _columnsInitialized = NO;
    _arrangedGroup = -1;
    _currentColumns = -1;
    [self ex_arrangeCardsForWidth:CGRectGetWidth(self.view.bounds)];
}

#pragma mark - Function groups (task-73/84: SOMENTE HS × HS + ANTENA × HOLOGRAMA)

- (NSArray<EXFunctionCardView *> *)ex_cardsForSelectedGroup
{
    NSMutableArray<EXFunctionCardView *> *visible = [NSMutableArray array];
    for (NSUInteger index = 0; index < _functions.count && index < _cards.count; index++) {
        if (EXFunctionGroupForInfo(_functions[index]) == _selectedGroup) [visible addObject:_cards[index]];
    }
    return [visible copy];
}

/// Shows only the cards of `_selectedGroup`; 1 column on iPhone, 2 on iPad
/// (width >= 700). Also updates `_arrangedGroup` so a group switch always
/// re-arranges even when the column count did not change.
- (void)ex_arrangeCardsForWidth:(CGFloat)width
{
    NSInteger desired = width >= 700.0 ? 2 : 1;
    NSArray<EXFunctionCardView *> *visible = [self ex_cardsForSelectedGroup];
    BOOL sameLayout = _columnsInitialized && desired == _currentColumns &&
                      _arrangedGroup == _selectedGroup &&
                      (_cardsStack.arrangedSubviews.count > 0 || visible.count == 0);
    if (sameLayout) return;
    _columnsInitialized = YES;
    _currentColumns = desired;
    _arrangedGroup = _selectedGroup;

    for (UIView *view in [_cardsStack.arrangedSubviews copy]) {
        [_cardsStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    for (EXFunctionCardView *card in _cards) [card removeFromSuperview];
    for (EXFunctionCardView *card in visible) {
        card.alpha = 1.0;
        card.transform = CGAffineTransformIdentity;
    }

    if (visible.count == 0) return;

    _cardsStack.spacing = EXCardGap;
    if (desired == 1) {
        for (EXFunctionCardView *card in visible) [_cardsStack addArrangedSubview:card];
        return;
    }

    for (NSUInteger index = 0; index < visible.count; index += 2) {
        UIStackView *row = [[UIStackView alloc] init];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentFill;
        row.distribution = UIStackViewDistributionFillEqually;
        row.spacing = 14.0;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [row addArrangedSubview:visible[index]];
        if (index + 1 < visible.count) [row addArrangedSubview:visible[index + 1]];
        [_cardsStack addArrangedSubview:row];
    }
}

/// Visibility of the group separator, cards and empty state for the current
/// group (a group can legitimately have zero functions while the other has 4).
- (void)ex_refreshCardsVisibility
{
    BOOL loaded = _functions.count > 0;
    EXSession *session = [EXSession sharedSession];
    BOOL pending = session.isBusy || session.state == EXSessionStateLoading || session.state == EXSessionStateUnknown || _refreshing;
    BOOL showSkeleton = !loaded && pending;
    BOOL hasVisible = [self ex_cardsForSelectedGroup].count > 0;
    _groupControl.hidden = !loaded;
    _cardsStack.hidden = !loaded || !hasVisible;
    _emptyLabel.hidden = showSkeleton || (loaded && hasVisible);
}

/// task-90 — funções ativas (máx. 2: 1 HS + HOLOGRAMA), na ordem de
/// `session.functions` (sort_order). Usa SOMENTE `isFunctionActive:` — o
/// `activeFunctionID` legado guarda apenas o slot HS (nil se só HOLOGRAMA).
- (NSArray<EXFunctionInfo *> *)ex_activeFunctions
{
    EXSession *session = [EXSession sharedSession];
    NSMutableArray<EXFunctionInfo *> *active = [NSMutableArray array];
    for (EXFunctionInfo *function in _functions) {
        if (function.identifier.length > 0 && [session isFunctionActive:function.identifier]) {
            [active addObject:function];
        }
    }
    return [active copy];
}

- (NSString *)ex_displayNameForFunction:(EXFunctionInfo *)function
{
    if (function.name.length > 0) return function.name;
    return function.identifier.length > 0 ? function.identifier : @"—";
}

- (NSString *)ex_activeFunctionNamesSummary
{
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (EXFunctionInfo *function in [self ex_activeFunctions]) {
        [names addObject:[self ex_displayNameForFunction:function]];
    }
    return [names componentsJoinedByString:@" + "];
}

- (void)ex_updateGroupUI
{
    if (!self.isViewLoaded) return;
    BOOL loaded = _functions.count > 0;
    _groupControl.hidden = !loaded;

    // task-90: dot ativo em TODOS os grupos que têm função ativa (ex.: HS ALTO em
    // SOMENTE HS/HS + ANTENA e HOLOGRAMA ARMAS em HOLOGRAMA → dois dots).
    NSArray<EXFunctionInfo *> *activeFunctions = [self ex_activeFunctions];
    NSMutableSet<NSNumber *> *activeGroups = [NSMutableSet set];
    for (EXFunctionInfo *function in activeFunctions) {
        [activeGroups addObject:@(EXFunctionGroupForInfo(function))];
    }
    for (NSInteger group = 0; group <= EXFunctionGroupHologram; group++) {
        [_groupControl setActiveDotVisible:[activeGroups containsObject:@(group)] forSegment:group];
    }

    // Função(ões) ativa(s) em OUTRO grupo: resumo com os DOIS nomes quando dual
    // ("Funções ativas: HS ALTO + HOLOGRAMA ARMAS") e singular quando 1.
    NSMutableArray<EXFunctionInfo *> *otherActive = [NSMutableArray array];
    for (EXFunctionInfo *function in activeFunctions) {
        if (EXFunctionGroupForInfo(function) != _selectedGroup) [otherActive addObject:function];
    }
    BOOL elsewhere = loaded && otherActive.count > 0;
    if (elsewhere) {
        EXFunctionInfo *firstOther = otherActive.firstObject;
        NSInteger targetGroup = EXFunctionGroupForInfo(firstOther);
        NSString *title = nil;
        NSString *message = nil;
        if (activeFunctions.count >= 2) {
            title = [NSString stringWithFormat:@"Funções ativas: %@", [self ex_activeFunctionNamesSummary]];
            message = [NSString stringWithFormat:@"%@ está ativa. Toque para ver esse grupo.",
                       [self ex_displayNameForFunction:firstOther]];
        } else {
            title = [NSString stringWithFormat:@"Função ativa em %@", EXFunctionGroupTitle(targetGroup)];
            message = [NSString stringWithFormat:@"%@ está ativa. Toque para ver esse grupo.",
                       [self ex_displayNameForFunction:firstOther]];
        }
        [_activeElsewhereNotice configureWithSymbol:@"circle.fill"
                                              title:title
                                            message:message
                                        actionTitle:@"Ver grupo"];
        __weak typeof(self) weakSelf = self;
        _activeElsewhereNotice.onAction = ^{
            [weakSelf ex_selectActiveGroupAnimated:YES];
        };
        _activeElsewhereNotice.hidden = NO;
    } else {
        _activeElsewhereNotice.hidden = YES;
        _activeElsewhereNotice.onAction = nil;
    }

    if (loaded) {
        NSUInteger visibleCount = [self ex_cardsForSelectedGroup].count;
        NSString *emptyText = visibleCount == 0
            ? [NSString stringWithFormat:@"Nenhuma função disponível em %@.", EXFunctionGroupTitle(_selectedGroup)]
            : @"Nenhuma função disponível no momento.";
        [_emptyLabel applyText:emptyText color:[EXTheme textSecondary]];
    } else {
        [_emptyLabel applyText:@"Nenhuma função disponível no momento." color:[EXTheme textSecondary]];
    }
}

/// task-73: staggered fade/slide-in for the visible cards (Reduce Motion: none).
- (void)ex_animateVisibleCardsIn
{
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    NSArray<EXFunctionCardView *> *visible = [self ex_cardsForSelectedGroup];
    for (NSUInteger index = 0; index < visible.count; index++) {
        EXFunctionCardView *card = visible[index];
        card.alpha = 0.0;
        card.transform = CGAffineTransformMakeTranslation(0.0, 10.0);
        [UIView animateWithDuration:0.30
                              delay:0.035 * index
                            options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                         animations:^{
            card.alpha = 1.0;
            card.transform = CGAffineTransformIdentity;
        } completion:nil];
    }
}

- (void)ex_setScrollOffsetY:(CGFloat)y animated:(BOOL)animated
{
    if (animated && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.32
                              delay:0.0
                            options:(UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAllowUserInteraction)
                         animations:^{
            self->_scrollView.contentOffset = CGPointMake(0.0, y);
        } completion:nil];
    } else {
        _scrollView.contentOffset = CGPointMake(0.0, y);
    }
}

/// If the user is scrolled deep into the previous group, glide back to the
/// start of the separator/cards so the new group never opens half-way through
/// (or below the fold). If already at the top, the offset is preserved.
- (void)ex_scrollToGroupStartAnimated:(BOOL)animated
{
    if (!self.isViewLoaded || _groupControl.hidden) return;
    [self.view layoutIfNeeded];
    CGRect groupRect = [_groupControl convertRect:_groupControl.bounds toView:_contentView];
    CGFloat maxY = MAX(0.0, _scrollView.contentSize.height - CGRectGetHeight(_scrollView.bounds) + _scrollView.adjustedContentInset.bottom);
    CGFloat targetY = MIN(MAX(0.0, CGRectGetMinY(groupRect) - 10.0), maxY);
    if (_scrollView.contentOffset.y <= targetY + 1.0) return;
    [self ex_setScrollOffsetY:targetY animated:animated];
}

- (void)ex_scrollToActiveCardAnimated:(BOOL)animated
{
    // task-90: pode haver 2 ativas (HS + HOLOGRAMA); rola para a ativa DESTE grupo.
    EXFunctionCardView *target = nil;
    EXSession *session = [EXSession sharedSession];
    for (EXFunctionCardView *card in [self ex_cardsForSelectedGroup]) {
        if ([session isFunctionActive:card.functionInfo.identifier]) {
            target = card;
            break;
        }
    }
    if (target == nil) {
        [self ex_scrollToGroupStartAnimated:animated];
        return;
    }
    [self.view layoutIfNeeded];
    CGRect rect = [target convertRect:target.bounds toView:_contentView];
    CGFloat maxY = MAX(0.0, _scrollView.contentSize.height - CGRectGetHeight(_scrollView.bounds) + _scrollView.adjustedContentInset.bottom);
    CGFloat targetY = MIN(MAX(0.0, CGRectGetMinY(rect) - 12.0), maxY);
    [self ex_setScrollOffsetY:targetY animated:animated];
}



/// Switches the inline group separator. The separator pill slides (spring) and
/// the cards crossfade + stagger in; Reduce Motion → instant swap. Scroll is
/// kept when the user is above the group, otherwise it glides to the group start
/// (or to the active card when revealActive is YES).
- (void)ex_selectGroupAtIndex:(NSInteger)index animated:(BOOL)animated revealActive:(BOOL)revealActive
{
    if (index < 0 || index > EXFunctionGroupHologram || index == _selectedGroup) return;
    _selectedGroup = index;
    [EXTheme hapticSelection];
    BOOL useAnimation = animated && !UIAccessibilityIsReduceMotionEnabled();
    [_groupControl setSelectedIndex:index animated:useAnimation];

    __weak typeof(self) weakSelf = self;
    if (useAnimation) {
        [UIView animateWithDuration:0.12
                              delay:0.0
                            options:(UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionAllowUserInteraction)
                         animations:^{
            EXHomeViewController *strongSelf = weakSelf;
            if (strongSelf != nil) strongSelf->_cardsStack.alpha = 0.0;
        } completion:^(BOOL finished) {
            (void)finished;
            EXHomeViewController *strongSelf = weakSelf;
            if (strongSelf == nil) return;
            [strongSelf ex_arrangeCardsForWidth:CGRectGetWidth(strongSelf.view.bounds)];
            [strongSelf ex_updateGroupUI];
            [strongSelf ex_refreshCardsVisibility];
            strongSelf->_cardsStack.alpha = 1.0;
            [strongSelf ex_animateVisibleCardsIn];
            if (revealActive) [strongSelf ex_scrollToActiveCardAnimated:YES];
            else [strongSelf ex_scrollToGroupStartAnimated:YES];
        }];
    } else {
        [self ex_arrangeCardsForWidth:CGRectGetWidth(self.view.bounds)];
        [self ex_updateGroupUI];
        [self ex_refreshCardsVisibility];
        _cardsStack.alpha = 1.0;
        if (revealActive) [self ex_scrollToActiveCardAnimated:NO];
        else [self ex_scrollToGroupStartAnimated:NO];
    }

    NSInteger count = (NSInteger)[self ex_cardsForSelectedGroup].count;
    [EXTheme announce:[NSString stringWithFormat:@"%@: %ld funções", EXFunctionGroupTitle(index), (long)count]];
}

- (void)ex_selectActiveGroupAnimated:(BOOL)animated
{
    // task-90: escolhe primeiro um grupo ativo diferente do selecionado (ex.:
    // vendo HOLOGRAMA e HS ALTO ativo → vai para SOMENTE HS); se não houver,
    // fica no grupo da primeira ativa.
    NSArray<EXFunctionInfo *> *activeFunctions = [self ex_activeFunctions];
    if (activeFunctions.count == 0) return;
    NSInteger targetGroup = -1;
    for (EXFunctionInfo *function in activeFunctions) {
        NSInteger group = EXFunctionGroupForInfo(function);
        if (group != _selectedGroup) { targetGroup = group; break; }
    }
    if (targetGroup < 0) targetGroup = EXFunctionGroupForInfo(activeFunctions.firstObject);
    if (targetGroup >= 0 && targetGroup != _selectedGroup) {
        [self ex_selectGroupAtIndex:targetGroup animated:animated revealActive:YES];
    }
}



/// Used when a pending kernel-toggle resume targets a card in the hidden group:
/// make its group visible before the operation starts, without animation.
- (void)ex_ensureGroupForFunction:(EXFunctionInfo *)function
{
    if (function == nil) return;
    NSInteger group = EXFunctionGroupForInfo(function);
    if (group == _selectedGroup) return;
    _selectedGroup = group;
    [_groupControl setSelectedIndex:group animated:NO];
    _columnsInitialized = NO;
    _arrangedGroup = -1;
    [self ex_arrangeCardsForWidth:CGRectGetWidth(self.view.bounds)];
    [self ex_updateGroupUI];
    [self ex_refreshCardsVisibility];
}

#pragma mark - Notifications

- (void)ex_sessionDidChange:(NSNotification *)__unused notification
{
    [self ex_reloadFromSession];
    [self ex_maybeAutoPromptCarrier];
}

- (void)ex_accessDidChange:(NSNotification *)__unused notification
{
    [self ex_reloadFromSession];
    [self ex_maybeAutoPromptCarrier];
}

#pragma mark - Refresh

/// task-86: alterna PRETO ↔ BRANCO na hora. O Root observa
/// EXThemeDidChangeNotification e reconstrói a MainTab com a paleta nova
/// (preserva a aba atual); a preferência fica em NSUserDefaults (EXThemeMode).
- (void)ex_themeTapped
{
    EXThemeMode next = [EXTheme isLightTheme] ? EXThemeModeDark : EXThemeModeLight;
    [EXTheme hapticSelection];
    [EXTheme setThemeMode:next];
    [EXTheme announce:(next == EXThemeModeLight ? @"Tema branco ativado" : @"Tema preto ativado")];
}

- (void)ex_refreshButtonTapped
{
    if (_refreshing || _operationInProgress) return;
    [self ex_refreshFromUser:NO];
}

- (void)ex_pullToRefresh
{
    if (_refreshing || _operationInProgress) {
        [_refreshControl endRefreshing];
        return;
    }
    [self ex_refreshFromUser:YES];
}

- (void)ex_refreshFromUser:(BOOL)fromPull
{
    EXSession *session = [EXSession sharedSession];
    if (!session.isAuthenticated || session.isBusy) {
        if (fromPull) [_refreshControl endRefreshing];
        return;
    }
    _refreshing = YES;
    [self ex_reloadFromSession];

    __weak typeof(self) weakSelf = self;
    [session refreshWithCompletion:^(BOOL success, NSError * _Nullable error) {
        EXHomeViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_refreshing = NO;
        [strongSelf->_refreshControl endRefreshing];
        [strongSelf ex_reloadFromSession];
        if (!success) {
            if (error != nil && EXErrorIsUnauthorized(error)) return;
            if (strongSelf.view.window == nil) return;
            NSString *message = error.localizedDescription;
            if (message.length == 0) {
                message = @"Não foi possível atualizar agora. Verifique sua conexão e tente novamente.";
            }
            [EXTheme presentAlertFrom:strongSelf title:@"Não foi possível atualizar" message:message];
            return;
        }
        if (strongSelf.view.window != nil) {
            [EXTheme showToast:@"Atualizado agora" inView:strongSelf.view];
        }
    }];
}

#pragma mark - Access actions

/// task-34: when the hotd0g route needs a carrier folder, explain the Files →
/// No Meu iPhone step once and lead straight to the folder picker. It never
/// opens again in this Home instance; the access banner keeps a manual action.
- (void)ex_maybeAutoPromptCarrier
{
    if ([NSProcessInfo.processInfo.environment[@"EX_DEBUG_SUPPRESS_AUTO_CARRIER_PROMPT"] isEqualToString:@"1"]) return;
    EXSession *session = [EXSession sharedSession];
    if (_didAutoPromptCarrier || _autoPromptScheduled) return;
    if (!session.isAuthenticated || session.accessState != EXAccessStateNeedsCarrier) return;
    if (_configuringAccess || _operationInProgress || _refreshing ||
        self.presentedViewController != nil || self.view.window == nil) return;
    _autoPromptScheduled = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        EXHomeViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_autoPromptScheduled = NO;
        EXSession *current = [EXSession sharedSession];
        if (strongSelf->_didAutoPromptCarrier || !current.isAuthenticated ||
            current.accessState != EXAccessStateNeedsCarrier) return;
        if (strongSelf.view.window == nil || strongSelf.presentedViewController != nil || strongSelf->_configuringAccess) return;
        strongSelf->_didAutoPromptCarrier = YES;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Configurar acesso hotd0g"
            message:@"O iOS 18 usa a rota hotd0g e precisa de uma pasta em “No Meu iPhone”.\n\nToque em “Escolher pasta” e depois abra Arquivos → No Meu iPhone → escolha ou crie uma pasta — não precisa ser a do EXTERNAL IOS."
            preferredStyle:UIAlertControllerStyleAlert];
        alert.view.tintColor = [EXTheme textPrimary];
        [alert addAction:[UIAlertAction actionWithTitle:@"Agora não" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Escolher pasta" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            (void)action;
            __strong typeof(weakSelf) innerSelf = weakSelf;
            if (innerSelf == nil) return;
            // Let the alert finish dismissing before presenting the picker.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [innerSelf ex_accessActionTapped];
            });
        }]];
        [strongSelf presentViewController:alert animated:YES completion:nil];
    });
}

- (void)ex_accessActionTapped
{
    if (_configuringAccess || _operationInProgress || _refreshing) return;
    EXSession *session = [EXSession sharedSession];
    if (session.needsKernelSetup || session.accessState == EXAccessStateNeedsKernel) {
        // task-44: custom activation overlay (no native alert, no risk copy).
        [self ex_presentKernelAccessFlowWithPendingToggle:nil];
        return;
    }
    __weak typeof(self) weakSelf = self;
    _configuringAccess = YES;

    if (session.needsCarrierSetup) {
        [session requestCarrierSetupFromViewController:self completion:^(BOOL ready, NSError * _Nullable error) {
            EXHomeViewController *strongSelf = weakSelf;
            if (strongSelf == nil) return;
            strongSelf->_configuringAccess = NO;
            [strongSelf ex_reloadFromSession];
            if (ready) {
                // task-74: the banner has just become "Acesso pronto" (pulse +
                // announcement in ex_applyAccessBannerKind:). No duplicate toast.
                return;
            }
            if (error != nil && [error.domain isEqualToString:EXErrorDomain] && error.code == EXErrorCodeCancelled) return;
            if (error != nil && EXErrorIsUnauthorized(error)) return;
            if (strongSelf.view.window == nil) return;
            NSString *message = error.localizedDescription.length > 0
                ? error.localizedDescription
                : @"Escolha uma pasta em “No Meu iPhone” e tente novamente.";
            [EXTheme presentAlertFrom:strongSelf title:@"Não foi possível configurar o acesso" message:message];
        }];
        return;
    }

    [session prepareAccessWithCompletion:^(BOOL ready, NSError * _Nullable error) {
        EXHomeViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_configuringAccess = NO;
        [strongSelf ex_reloadFromSession];
        if (ready) {
            // task-74: the banner has just become "Acesso pronto" (pulse +
            // announcement in ex_applyAccessBannerKind:). No duplicate toast.
            return;
        }
        if (error != nil && [error.domain isEqualToString:EXErrorDomain] && error.code == EXErrorCodeNeedsKernel) {
            // Not fatal: the kernel route opens the custom activation overlay
            // (task-44); the user taps "Ativar acesso" there.
            [strongSelf ex_presentKernelAccessFlowWithPendingToggle:nil];
            return;
        }
        if (error != nil && EXErrorIsUnauthorized(error)) return;
        if (strongSelf.view.window == nil) return;
        NSString *message = error.localizedDescription.length > 0
            ? error.localizedDescription
            : @"Não foi possível localizar o container do Free Fire.";
        [EXTheme presentAlertFrom:strongSelf title:@"Acesso ao Free Fire" message:message];
    }];
}

/// task-44: presents the custom access-activation overlay (EXAccessViewController).
/// Used by the Home CTA (pending nil), by the NeedsKernel resolve path (nil) and
/// by a toggle tapped while the kernel route only needs activation (pending =
/// that function, resumed only after a successful activation).
- (void)ex_presentKernelAccessFlowWithPendingToggle:(NSString *)functionID
{
    if (self.view.window == nil || self.presentedViewController != nil || _configuringAccess) return;
    _pendingKernelToggleFunctionID = [functionID copy];
    _configuringAccess = YES;
    __weak typeof(self) weakSelf = self;
    EXAccessViewController *flow = [[EXAccessViewController alloc] init];
    // task-77: pending toggle → the access success notification is suppressed;
    // the function outcome ("INJETADO COM SUCESSO") is the ONE final confirmation.
    flow.suppressSuccessNotification = (functionID.length > 0);
    flow.onFinish = ^(EXAccessFlowResult result) {
        EXHomeViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        [strongSelf ex_kernelAccessFlowDidFinishWithResult:result];
    };
    [flow presentFromViewController:self];
}

/// The overlay dismissed: success resumes the pending toggle (same flow as
/// task-39); cancel/failure drops the pending toggle and simply reloads.
- (void)ex_kernelAccessFlowDidFinishWithResult:(EXAccessFlowResult)result
{
    NSString *pendingToggleFunctionID = [_pendingKernelToggleFunctionID copy];
    _pendingKernelToggleFunctionID = nil;
    _configuringAccess = NO;
    [self ex_reloadFromSession];
    if (result == EXAccessFlowResultSuccess && pendingToggleFunctionID.length > 0) {
        // prepareAccess already ran inside activateKernelAccessWithCompletion,
        // so the first-access baseline was attempted before this point. Wait
        // for the brief background reconcile and then resume the toggle the
        // user asked for — this never runs the kernel again.
        [self ex_resumeKernelToggleWithFunctionID:pendingToggleFunctionID attempt:0];
    }
}

/// task-39: after the kernel route + prepareAccess (first-access baseline)
/// succeed, continue the toggle the user tapped before the confirmation.
/// prepareAccess starts the background reconcile, which briefly makes
/// session.isBusy YES; wait for it (0.25 s ticks, bounded ~30 s) and then reuse
/// the normal toggle path so busy guards, switch state and error handling stay
/// identical. This never runs the kernel again.
- (void)ex_resumeKernelToggleWithFunctionID:(NSString *)functionID attempt:(NSUInteger)attempt
{
    if (functionID.length == 0 || !self.isViewLoaded || self.view.window == nil) return;
    EXSession *session = [EXSession sharedSession];
    if (!session.isAuthenticated) return;
    if (_operationInProgress || _refreshing || _configuringAccess) return; // user took over
    if (session.isBusy || session.isPreparingAccess) {
        if (attempt >= 120) { // ~30 s; the reconcile watchdog is 25 s
            wq_log(@"EXTERNAL: toggle pendente do kernel desistiu apos esperar o reconcile");
            return;
        }
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf ex_resumeKernelToggleWithFunctionID:functionID attempt:attempt + 1];
        });
        return;
    }
    if (session.accessState != EXAccessStateReady) return;
    EXFunctionCardView *card = nil;
    for (EXFunctionCardView *candidate in _cards) {
        if ([candidate.functionInfo.identifier isEqualToString:functionID]) { card = candidate; break; }
    }
    if (card == nil) return;
    [self functionCardDidRequestToggle:card];
}

- (void)ex_showAccessNotReadyAlert
{
    if (self.view.window == nil || self.presentedViewController != nil) return;
    EXSession *session = [EXSession sharedSession];
    NSString *message = @"Conclua a configuração de acesso ao Free Fire antes de ativar uma função.";
    if (session.isBusy || session.isPreparingAccess) {
        message = @"Aguarde a operação atual terminar.";
    } else if (session.accessState == EXAccessStateNeedsCarrier) {
        message = @"Escolha a pasta do carrier hotd0g para liberar o acesso ao Free Fire.";
    } else if (session.accessState == EXAccessStateNeedsKernel) {
        message = @"Ative o acesso na aba Início para liberar o Free Fire.";
    }
    [EXTheme presentAlertFrom:self title:@"Acesso necessário" message:message];
}

#pragma mark - Toggle / operation

- (void)functionCardDidRequestToggle:(EXFunctionCardView *)card
{
    if (_operationInProgress || _refreshing) return;
    EXSession *session = [EXSession sharedSession];
    if (!session.isAuthenticated) return;
    EXFunctionInfo *function = card.functionInfo;
    if (function == nil) return;
    // task-90: isActive por id (HS e/ou HOLOGRAMA); não usar o legacy activeFunctionID
    // como fonte primária (ele só guarda o slot HS; nil quando só HOLOGRAMA).
    BOOL isActive = [session isFunctionActive:function.identifier];
    if (!isActive && session.activeFunctionID.length > 0) {
        isActive = [session.activeFunctionID isEqualToString:function.identifier];
    }
    // An active function may be deactivated even when it is now in maintenance
    // or without a published asset (active=true, available=false): the user
    // must always be able to restore the original game file (task-90: each
    // active id is deactivated individually; the companion stays active).
    if (!function.isAvailable && !isActive) return;
    // task-44: tapping a toggle while the kernel route only needs activation
    // opens the custom EXAccessViewController (intro -> ativando -> ativado /
    // falha). One attempt per launch, never auto-run. On success the kernel
    // chain → prepareAccess (first-access baseline) → this same toggle are
    // resumed. No access/backup prompt is shown again once the access is Ready.
    if ((session.needsKernelSetup || session.accessState == EXAccessStateNeedsKernel) &&
        !session.isBusy && !session.isPreparingAccess) {
        if (self.view.window == nil || self.presentedViewController != nil || _configuringAccess) {
            [self ex_showAccessNotReadyAlert];
            return;
        }
        [self ex_presentKernelAccessFlowWithPendingToggle:function.identifier];
        return;
    }
    if (![self ex_isInteractiveForSession:session]) {
        [self ex_showAccessNotReadyAlert];
        return;
    }
    NSString *name = function.name.length > 0 ? function.name : function.identifier;
    // task-73: a resumed kernel toggle may target a function in the hidden
    // group — make its group visible before the operation/layout pass.
    [self ex_ensureGroupForFunction:function];
    _operationInProgress = YES;
    _operationFunctionID = function.identifier;
    _operationName = [name copy];
    _operationDeactivating = isActive;

    [self ex_reloadFromSession];
    [EXTheme hapticSelection];
    [EXTheme announce:(isActive ? [NSString stringWithFormat:@"Desativando %@…", name]
                                 : [NSString stringWithFormat:@"Ativando %@…", name])];

    // Bring the card being operated on into view (after the busy layout pass).
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        EXHomeViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        [strongSelf.view layoutIfNeeded];
        for (EXFunctionCardView *candidate in [strongSelf ex_cardsForSelectedGroup]) {
            if ([candidate.functionInfo.identifier isEqualToString:function.identifier]) {
                // task-73: glide the operated card into view (Reduce Motion → instant)
                CGRect rect = [candidate convertRect:candidate.bounds toView:strongSelf->_contentView];
                CGFloat maxY = MAX(0.0, strongSelf->_scrollView.contentSize.height - CGRectGetHeight(strongSelf->_scrollView.bounds) + strongSelf->_scrollView.adjustedContentInset.bottom);
                CGFloat targetY = MIN(MAX(0.0, CGRectGetMinY(rect) - 16.0), maxY);
                [strongSelf ex_setScrollOffsetY:targetY animated:YES];
                break;
            }
        }
    });

    if (isActive) {
        // task-90: desliga SÓ este id (`{function_id:X, active:false}`) — o
        // companheiro (HS ↔ HOLOGRAMA) continua ativo. Nunca usar o null-all aqui.
        [session deactivateFunctionWithID:function.identifier completion:^(BOOL success, NSError * _Nullable error) {
            EXHomeViewController *strongSelf = weakSelf;
            if (strongSelf == nil) return;
            [strongSelf ex_finishOperationSuccess:success error:error functionName:name deactivating:YES];
        }];
    } else {
        [session activateFunctionWithID:function.identifier completion:^(BOOL success, NSError * _Nullable error) {
            EXHomeViewController *strongSelf = weakSelf;
            if (strongSelf == nil) return;
            [strongSelf ex_finishOperationSuccess:success error:error functionName:name deactivating:NO];
        }];
    }
}

- (void)ex_finishOperationSuccess:(BOOL)success
                            error:(NSError * _Nullable)error
                     functionName:(NSString *)functionName
                     deactivating:(BOOL)deactivating
{
    // task-74: exactly one finish per operation. A duplicated session completion
    // must never run the success modal / haptic / alert a second time (which is
    // what could make "INJETADO COM SUCESSO" flash twice).
    if (!_operationInProgress) return;
    _operationInProgress = NO;
    _operationFunctionID = nil;
    _operationName = nil;
    _operationDeactivating = NO;
    [self ex_reloadFromSession];

    if (success) {
        [EXTheme hapticSuccess];
        [self ex_presentSuccessModalDeactivating:deactivating functionName:functionName retry:YES];
        return;
    }

    if (error != nil && EXErrorIsUnauthorized(error)) return; // Root switches to Login.
    if (self.view.window == nil) return;
    NSString *message = error.localizedDescription;
    if (message.length == 0) {
        message = deactivating ? @"Não foi possível desativar a função. Tente novamente."
                               : @"Não foi possível ativar a função. Tente novamente.";
    }
    [EXTheme hapticError];
    [EXTheme presentAlertFrom:self
                         title:(deactivating ? @"Falha ao desativar" : @"Falha ao ativar")
                       message:message];
}

/// Shows the success modal. The real call site is -ex_finishOperationSuccess:
/// with success == YES (i.e. after EXSession verified the write / restore).
/// The simulator-only EX_DEBUG_MODAL smoke hook reuses this same presenter.
- (void)ex_presentSuccessModalDeactivating:(BOOL)deactivating
                             functionName:(NSString *)functionName
                                    retry:(BOOL)retry
{
    (void)retry;
    if (self.view.window == nil) return;
    // task-77: the outcome is a top in-app notification owned by the central
    // single-surface presenter (EXNotificationBanner). No presentedViewController
    // polling/retry: a duplicated finish is already ignored by
    // ex_finishOperationSuccess: and the presenter renews the same content.
    EXSuccessModal *modal = [[EXSuccessModal alloc] initWithKind:(deactivating ? EXSuccessModalKindDeactivated : EXSuccessModalKindInjected)
                                                   functionName:functionName];
    __weak typeof(self) weakSelf = self;
    modal.onClose = ^{
        EXHomeViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        [strongSelf ex_reloadFromSession];
        if (strongSelf.view.window != nil) {
            UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, nil);
        }
    };
    [modal presentFromViewController:self];
}

#pragma mark - Simulator smoke hooks (env-only; no effect on normal launches)

/// EX_DEBUG_SCREEN=home-bottom → scroll Início to the end once (0.9 s, re-run at
/// 2.4 s in case the access banner grows), so the smoke can capture the lower
/// function cards/toggles. Env-only, same pattern as the other EX_DEBUG_* hooks.
- (void)ex_debugHooksIfNeeded
{
    NSDictionary<NSString *, NSString *> *environment = NSProcessInfo.processInfo.environment;
    if ([environment[@"EX_DEBUG_SCREEN"] isEqualToString:@"home-bottom"] && !_didDebugScrollHome) {
        _didDebugScrollHome = YES;
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf ex_debugScrollHomeToBottomNow];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf ex_debugScrollHomeToBottomNow];
        });
    }

    // EX_DEBUG_MODAL=injected|restored → show the success modal once, without
    // touching any service, toggle or backup (visual smoke of the modal only).
    NSString *debugModal = environment[@"EX_DEBUG_MODAL"];
    BOOL injected = [debugModal isEqualToString:@"injected"];
    BOOL restored = [debugModal isEqualToString:@"restored"] || [debugModal isEqualToString:@"deactivated"];
    if ((injected || restored) && !_didDebugModal) {
        if (self.presentedViewController != nil || self.view.window == nil) return;
        _didDebugModal = YES;
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            EXHomeViewController *strongSelf = weakSelf;
            if (strongSelf == nil) return;
            if (strongSelf.presentedViewController != nil || strongSelf.view.window == nil) {
                strongSelf->_didDebugModal = NO;
                return;
            }
            // Reuse the single modal-presentation path (no service/toggle/backup
            // is touched): deactivating == YES means the restore modal.
            [strongSelf ex_presentSuccessModalDeactivating:!injected functionName:@"HS ALTO" retry:NO];
        });
    }
}

- (void)ex_debugScrollHomeToBottomNow
{
    if (self.view.window == nil) return;
    [self.view layoutIfNeeded];
    UIScrollView *scrollView = _scrollView;
    CGFloat maxY = scrollView.contentSize.height - CGRectGetHeight(scrollView.bounds) + scrollView.adjustedContentInset.bottom;
    if (maxY < 0.0) maxY = 0.0;
    [scrollView setContentOffset:CGPointMake(0.0, maxY) animated:NO];
}

@end
