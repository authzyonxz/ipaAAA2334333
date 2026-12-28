//
//  EXMainTabController.m
//  EXTERNAL IOS
//
//  Three tabs (Início, BYPASS, Conta) + the floating 336×58 translucent tab bar.
//  GPL-3.0-or-later.
//

#import "EXMainTabController.h"
#import "EXHomeViewController.h"
#import "EXAccountViewController.h"
#import "EXBypassViewController.h"
#import "EXTheme.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

#pragma mark - EXTabButton

/// One tab item: 19 pt outline glyph + 10.5 pt semibold label, 48 pt tall,
/// white 12% pill when selected (design: mockups/ex-home-iphone.png).
@interface EXTabButton : UIControl
@property (nonatomic, copy) NSString *symbolName;
@property (nonatomic, copy) NSString *titleText;
@property (nonatomic, getter=isChosen) BOOL chosen;
- (instancetype)initWithSymbol:(NSString *)symbolName title:(NSString *)title;
@end

@implementation EXTabButton {
    UIImageView *_iconView;
    EXLabel *_label;
}

- (instancetype)initWithSymbol:(NSString *)symbolName title:(NSString *)title
{
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _symbolName = [symbolName copy];
        _titleText = [title copy];
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.accessibilityLabel = title;
        self.accessibilityHint = @"Toque duas vezes para abrir";

        _iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconView.contentMode = UIViewContentModeCenter;
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;
        _iconView.userInteractionEnabled = NO;
        [self addSubview:_iconView];

        _label = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
        _label.exBasePointSize = 10.5;
        _label.exTracking = 0.3;
        _label.exMaximumScale = 1.25;
        _label.numberOfLines = 1;
        _label.textAlignment = NSTextAlignmentCenter;
        _label.exPlainText = title;
        [self addSubview:_label];

        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_iconView, _label]];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.alignment = UIStackViewAlignmentCenter;
        stack.spacing = 2.0;
        stack.userInteractionEnabled = NO;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[
            [_iconView.widthAnchor constraintEqualToConstant:22.0],
            [_iconView.heightAnchor constraintEqualToConstant:22.0],
            [stack.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [stack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor constant:4.0],
            [stack.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-4.0],
        ]];
        [self ex_applyChosen];
    }
    return self;
}

- (void)setChosen:(BOOL)chosen
{
    if (_chosen == chosen) return;
    _chosen = chosen;
    [self ex_applyChosen];
}

- (void)setEnabled:(BOOL)enabled
{
    [super setEnabled:enabled];
    [self ex_applyChosen];
}

- (void)setHighlighted:(BOOL)highlighted
{
    [super setHighlighted:highlighted];
    [self ex_applyChosen];
}

- (void)ex_applyChosen
{
    UIColor *tint = nil;
    if (!self.enabled) tint = [EXTheme inkWithAlpha:0.28];
    else if (_chosen) tint = [EXTheme textPrimary];
    else tint = [EXTheme inkWithAlpha:0.58];

    NSString *fallback = @"circle.fill";
    if ([_symbolName isEqualToString:@"house"]) fallback = @"house.fill";
    else if ([_symbolName isEqualToString:@"person"]) fallback = @"person.fill";
    else if ([_symbolName isEqualToString:@"clock"]) fallback = @"clock";
    _iconView.image = [EXTheme symbolNamed:_symbolName fallback:fallback pointSize:18.5 weight:UIFontWeightMedium];
    _iconView.tintColor = tint;
    _label.textColor = tint;

    if (_chosen) {
        self.backgroundColor = [EXTheme inkWithAlpha:([EXTheme isLightTheme] ? 0.08 : 0.12)];
    } else if (self.highlighted && self.enabled) {
        self.backgroundColor = [EXTheme inkWithAlpha:0.06];
    } else {
        self.backgroundColor = [UIColor clearColor];
    }

    UIAccessibilityTraits traits = UIAccessibilityTraitButton;
    if (_chosen) traits |= UIAccessibilityTraitSelected;
    if (!self.enabled) traits |= UIAccessibilityTraitNotEnabled;
    self.accessibilityTraits = traits;
    self.accessibilityValue = _chosen ? @"Selecionada" : nil;
    self.accessibilityHint = _chosen ? nil : @"Toque duas vezes para abrir";
}

- (BOOL)accessibilityActivate
{
    if (!self.enabled) return NO;
    [self sendActionsForControlEvents:UIControlEventTouchUpInside];
    return YES;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    self.layer.cornerRadius = floor(CGRectGetHeight(self.bounds) / 2.0);
}

@end

#pragma mark - EXFloatingTabBarView

@interface EXFloatingTabBarView : UIView
@property (nonatomic, copy, nullable) void (^onSelect)(NSInteger index);
- (void)setSelectedIndex:(NSInteger)index;
- (void)setInteractionEnabled:(BOOL)enabled;
@end

@implementation EXFloatingTabBarView {
    CAGradientLayer *_backgroundLayer;
    NSArray<EXTabButton *> *_buttons;
    BOOL _interactionEnabled;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        _interactionEnabled = YES;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.layer.cornerRadius = 29.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.masksToBounds = NO;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [EXTheme inkWithAlpha:0.14].CGColor;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = [EXTheme isLightTheme] ? 0.18f : 0.55f;
        self.layer.shadowRadius = [EXTheme isLightTheme] ? 12.0 : 14.0;
        self.layer.shadowOffset = CGSizeMake(0.0, [EXTheme isLightTheme] ? 6.0 : 12.0);

        // HOTFIX: solid dark gradient pill instead of a UIVisualEffectView blur
        // (no live blur cost while content scrolls underneath).
        _backgroundLayer = [CAGradientLayer layer];
        _backgroundLayer.type = kCAGradientLayerAxial;
        _backgroundLayer.colors = [EXTheme isLightTheme]
            ? @[(__bridge id)[UIColor colorWithWhite:1.0 alpha:0.95].CGColor,
                (__bridge id)[UIColor colorWithWhite:0.98 alpha:0.90].CGColor]
            : @[(__bridge id)[UIColor colorWithWhite:0.075 alpha:0.97].CGColor,
                (__bridge id)[UIColor colorWithWhite:0.035 alpha:0.98].CGColor];
        _backgroundLayer.locations = @[@0.0, @1.0];
        _backgroundLayer.startPoint = CGPointMake(0.5, 0.0);
        _backgroundLayer.endPoint = CGPointMake(0.5, 1.0);
        _backgroundLayer.cornerRadius = 29.0;
        _backgroundLayer.cornerCurve = kCACornerCurveContinuous;
        _backgroundLayer.masksToBounds = YES;
        [self.layer insertSublayer:_backgroundLayer atIndex:0];

        // tab order (lead, task-47): Início · BYPASS · Conta
        EXTabButton *homeButton = [[EXTabButton alloc] initWithSymbol:@"house" title:@"Início"];
        EXTabButton *bypassButton = [[EXTabButton alloc] initWithSymbol:@"clock" title:@"BYPASS"];
        EXTabButton *accountButton = [[EXTabButton alloc] initWithSymbol:@"person" title:@"Conta"];
        [homeButton addTarget:self action:@selector(ex_buttonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [bypassButton addTarget:self action:@selector(ex_buttonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [accountButton addTarget:self action:@selector(ex_buttonTapped:) forControlEvents:UIControlEventTouchUpInside];
        _buttons = @[homeButton, bypassButton, accountButton];

        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:_buttons];
        stack.axis = UILayoutConstraintAxisHorizontal;
        stack.alignment = UIStackViewAlignmentFill;
        stack.distribution = UIStackViewDistributionFillEqually;
        stack.spacing = 4.0;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:stack];

        [NSLayoutConstraint activateConstraints:@[
            [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:5.0],
            [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-5.0],
            [stack.topAnchor constraintEqualToAnchor:self.topAnchor constant:5.0],
            [stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-5.0],
        ]];
        [self setSelectedIndex:0];
    }
    return self;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _backgroundLayer.frame = self.bounds;
    [CATransaction commit];
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:29.0].CGPath;
}

- (void)setSelectedIndex:(NSInteger)index
{
    for (NSUInteger i = 0; i < _buttons.count; i++) {
        _buttons[i].chosen = ((NSInteger)i == index);
    }
}

- (void)setInteractionEnabled:(BOOL)enabled
{
    _interactionEnabled = enabled;
    self.alpha = enabled ? 1.0 : 0.55;
    for (EXTabButton *button in _buttons) button.enabled = enabled;
}

- (void)ex_buttonTapped:(EXTabButton *)sender
{
    if (!_interactionEnabled) return;
    NSUInteger index = [_buttons indexOfObject:sender];
    if (index == NSNotFound) return;
    if (_onSelect != nil) _onSelect((NSInteger)index);
}

@end

#pragma mark - EXMainTabController

@interface EXMainTabController ()
@end

@implementation EXMainTabController {
    NSArray<UIViewController *> *_pages;
    EXFloatingTabBarView *_tabBar;
    BOOL _tabBarEnabled;
}

- (instancetype)initWithNibName:(NSString *)nibName bundle:(NSBundle *)bundle
{
    self = [super initWithNibName:nibName bundle:bundle];
    if (self) {
        self.overrideUserInterfaceStyle = [EXTheme userInterfaceStyle];
        _selectedIndex = 0;
        _tabBarEnabled = YES;
    }
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle
{
    return [EXTheme statusBarStyle];
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.view.opaque = NO;

    EXHomeViewController *home = [[EXHomeViewController alloc] initWithNibName:nil bundle:nil];
    EXBypassViewController *bypass = [[EXBypassViewController alloc] initWithNibName:nil bundle:nil];
    EXAccountViewController *account = [[EXAccountViewController alloc] initWithNibName:nil bundle:nil];
    // tab order (lead, task-47): 0 Início · 1 BYPASS · 2 Conta
    _pages = @[home, bypass, account];

    NSArray<UIViewController *> *pages = _pages;
    for (NSUInteger index = 0; index < pages.count; index++) {
        UIViewController *page = pages[index];
        [self addChildViewController:page];
        page.view.translatesAutoresizingMaskIntoConstraints = NO;
        page.view.backgroundColor = [UIColor clearColor];
        [self.view addSubview:page.view];
        [NSLayoutConstraint activateConstraints:@[
            [page.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
            [page.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
            [page.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
            [page.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        ]];
        [page didMoveToParentViewController:self];
        // Design: floating tab bar (58 + 10) + safe bottom leaves the content
        // bottom inset at 108 + safeAreaInsets.bottom.
        page.additionalSafeAreaInsets = UIEdgeInsetsMake(0.0, 0.0, 108.0, 0.0);
        page.view.hidden = (index != 0);
    }

    _tabBar = [[EXFloatingTabBarView alloc] initWithFrame:CGRectZero];
    __weak typeof(self) weakSelf = self;
    _tabBar.onSelect = ^(NSInteger index) {
        EXMainTabController *strongSelf = weakSelf;
        if (strongSelf == nil || !strongSelf->_tabBarEnabled) return;
        [strongSelf selectTabAtIndex:index animated:YES];
    };
    [self.view addSubview:_tabBar];
    // 3 tabs (design §15.18): the pill grows from 244 to 336 pt (each item
    // ~105 pt) and may shrink to view.width - 32 on narrow phones (the 999
    // width below yields to the required <= constraint).
    NSLayoutConstraint *tabBarWidth = [_tabBar.widthAnchor constraintEqualToConstant:336.0];
    tabBarWidth.priority = 999.0;
    [NSLayoutConstraint activateConstraints:@[
        [_tabBar.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_tabBar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-10.0],
        [_tabBar.heightAnchor constraintEqualToConstant:58.0],
        tabBarWidth,
        [_tabBar.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor constant:-32.0],
    ]];
    [_tabBar setSelectedIndex:0];

    // Simulator / diagnostic hook: EX_DEBUG_SCREEN=bypass opens BYPASS first;
    // account / account-bottom open Conta (index 2 now that BYPASS sits at 1).
    NSString *debugScreen = NSProcessInfo.processInfo.environment[@"EX_DEBUG_SCREEN"];
    if ([debugScreen isEqualToString:@"account"] || [debugScreen isEqualToString:@"account-bottom"]) {
        [self selectTabAtIndex:2 animated:NO];
    } else if ([debugScreen isEqualToString:@"bypass"] || [debugScreen isEqualToString:@"bypass-bottom"]) {
        [self selectTabAtIndex:1 animated:NO];
    }
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    [self.view bringSubviewToFront:_tabBar];
}

- (void)selectTabAtIndex:(NSInteger)index animated:(BOOL)animated
{
    if (index < 0 || (NSUInteger)index >= _pages.count) return;
    if (index == _selectedIndex) return;

    UIViewController *oldPage = _pages[(NSUInteger)_selectedIndex];
    UIViewController *newPage = _pages[(NSUInteger)index];
    _selectedIndex = index;

    (void)newPage.view; // make sure the page is loaded
    newPage.view.hidden = NO;
    [_tabBar setSelectedIndex:index];
    if ([newPage isKindOfClass:[EXBypassViewController class]]) {
        // BYPASS refreshes its hours/status when it becomes visible (custom
        // container: appearance callbacks do not fire again on tab switches).
        [(EXBypassViewController *)newPage handleBecameVisible];
    }

    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    if (animated && !reduceMotion && oldPage.view.window != nil) {
        newPage.view.alpha = 0.0;
        [UIView animateWithDuration:0.20
                              delay:0.0
                            options:UIViewAnimationOptionCurveEaseInOut
                         animations:^{
            newPage.view.alpha = 1.0;
            oldPage.view.alpha = 0.0;
        } completion:^(BOOL __unused finished) {
            oldPage.view.hidden = YES;
            oldPage.view.alpha = 1.0;
        }];
    } else {
        oldPage.view.hidden = YES;
        oldPage.view.alpha = 1.0;
        newPage.view.alpha = 1.0;
    }
    [self.view bringSubviewToFront:_tabBar];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, newPage.view);
}

- (void)setTabBarInteractionEnabled:(BOOL)enabled
{
    _tabBarEnabled = enabled;
    if (_tabBar != nil) [_tabBar setInteractionEnabled:enabled];
}

@end
