//
//  EXLoginViewController.m
//  EXTERNAL IOS
//
//  Login (minimal): wordmark at the top + a compact key card centred between
//  the wordmark and the bottom/keyboard. Card = heading "Entre com sua key",
//  monospaced key field (auto-uppercase, XXXX-XXXX-XXXX mask), inline PT-BR
//  error and the Entrar button. No other copy. Key-only — no address field.
//  The key/token are saved by EXSession (Keychain); this controller never
//  writes, logs or persists them.
//
//  GPL-3.0-or-later.
//

#import "EXLoginViewController.h"
#import "EXTheme.h"
#import "EXServices.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

#pragma mark - Key formatting helpers

static BOOL EXIsASCIIAlphanumeric(unichar character)
{
    return (character >= 'A' && character <= 'Z') || (character >= '0' && character <= '9');
}

/// Uppercases, strips everything but A–Z/0–9, caps at 12 characters and groups
/// them as XXXX-XXXX-XXXX while the user types or pastes.
static NSString *EXFormatKeyInput(NSString *raw)
{
    NSString *upper = (raw ?: @"").uppercaseString;
    NSMutableString *compact = [NSMutableString stringWithCapacity:12];
    for (NSUInteger index = 0; index < upper.length && compact.length < 12; index++) {
        unichar character = [upper characterAtIndex:index];
        if (EXIsASCIIAlphanumeric(character)) [compact appendFormat:@"%C", character];
    }
    NSMutableString *formatted = [NSMutableString stringWithCapacity:14];
    for (NSUInteger index = 0; index < compact.length; index++) {
        if (index > 0 && index % 4 == 0) [formatted appendString:@"-"];
        [formatted appendFormat:@"%C", [compact characterAtIndex:index]];
    }
    return [formatted copy];
}

static BOOL EXKeyIsComplete(NSString *formatted)
{
    NSString *compact = [formatted stringByReplacingOccurrencesOfString:@"-" withString:@""];
    if (compact.length != 12) return NO;
    for (NSUInteger index = 0; index < compact.length; index++) {
        if (!EXIsASCIIAlphanumeric([compact characterAtIndex:index])) return NO;
    }
    return YES;
}

#pragma mark - EXLoginViewController

@interface EXLoginViewController () <UITextFieldDelegate, UIGestureRecognizerDelegate>
@end

@implementation EXLoginViewController {
    UIScrollView *_scrollView;
    UIView *_contentView;
    EXLabel *_brandLabel;
    EXSurfaceView *_card;
    UIStackView *_cardStack;
    EXLabel *_titleLabel;
    EXSurfaceView *_fieldSurface;
    UIImageView *_keyIconView;
    UITextField *_keyField;
    UIView *_errorView;
    EXLabel *_errorLabel;
    EXActionButton *_loginButton;
    NSLayoutConstraint *_brandTopConstraint;
    NSLayoutConstraint *_cardWidthConstraint;
    NSLayoutConstraint *_cardCenterYConstraint;
    BOOL _fieldFocused;
    BOOL _hasError;
    BOOL _submitting;
}

- (instancetype)initWithNibName:(NSString *)nibName bundle:(NSBundle *)bundle
{
    self = [super initWithNibName:nibName bundle:bundle];
    if (self) {
        self.overrideUserInterfaceStyle = [EXTheme userInterfaceStyle];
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
    [self ex_buildInterface];

    [self ex_applyPrefilledKey];
    if (_initialMessage.length > 0) [self ex_setError:_initialMessage];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _titleLabel);
}

- (void)viewWillLayoutSubviews
{
    [super viewWillLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.view.bounds);
    BOOL regular = width >= 600.0;
    // HOTFIX: guarded constant updates (unconditional writes inside
    // viewWillLayoutSubviews can re-dirty layout and spin the run loop).
    CGFloat brandTop = regular ? 56.0 : 30.0;
    CGFloat cardWidth = regular ? 430.0 : 358.0;
    if (fabs(_brandTopConstraint.constant - brandTop) > 0.5) _brandTopConstraint.constant = brandTop;
    if (fabs(_cardWidthConstraint.constant - cardWidth) > 0.5) _cardWidthConstraint.constant = cardWidth;
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    if (!self.isViewLoaded) return;

    // Defensive: this screen never uses content insets. If UIKit / the keyboard
    // guide ever leaves one behind, normalise it before positioning the card.
    UIEdgeInsets insets = _scrollView.contentInset;
    if (fabs(insets.top) > 0.5 || fabs(insets.bottom) > 0.5 || fabs(insets.left) > 0.5 || fabs(insets.right) > 0.5) {
        _scrollView.contentInset = UIEdgeInsetsZero;
        _scrollView.scrollIndicatorInsets = UIEdgeInsetsZero;
    }
    if (!_fieldFocused && !_scrollView.isDragging && !_scrollView.isTracking && !_scrollView.isDecelerating) {
        CGFloat targetY = -_scrollView.adjustedContentInset.top;
        if (fabs(_scrollView.contentOffset.y - targetY) > 0.5) {
            _scrollView.contentOffset = CGPointMake(0.0, targetY);
        }
    }

    // Centre the card in the stage: from the wordmark's bottom to the bottom of
    // the visible scroll frame (keyboard top when open). If the stage is too
    // short (keyboard + inline error, large Dynamic Type), clamp so the card
    // starts 24 pt under the wordmark and let the scroll view take over.
    CGFloat frameHeight = CGRectGetHeight(_scrollView.bounds);
    CGFloat brandBottom = CGRectGetMaxY(_brandLabel.frame);
    CGFloat cardHeight = CGRectGetHeight(_card.bounds);
    if (frameHeight <= 0.0 || brandBottom <= 0.0 || cardHeight <= 0.0) return;
    CGFloat center = brandBottom + (frameHeight - brandBottom) / 2.0;
    CGFloat minimumCenter = brandBottom + 24.0 + cardHeight / 2.0;
    if (center < minimumCenter) center = minimumCenter;
    if (fabs(_cardCenterYConstraint.constant - center) > 0.5) {
        _cardCenterYConstraint.constant = center;
    }
}

#pragma mark - Public

- (void)showMessage:(NSString *)message
{
    _initialMessage = [message copy];
    if (self.isViewLoaded) {
        [self ex_setError:message];
    }
}

- (void)setPrefilledKey:(NSString *)prefilledKey
{
    _prefilledKey = [prefilledKey copy];
    if (self.isViewLoaded) [self ex_applyPrefilledKey];
}

#pragma mark - Building

- (void)ex_buildInterface
{
    EXLabel *brand = [[EXLabel alloc] initWithStyle:EXTextStyleWordmark];
    brand.textAlignment = NSTextAlignmentCenter;
    [brand applyText:@"EXTERNAL IOS" color:[EXTheme textPrimary]];
    brand.exMaximumScale = 1.2;
    brand.numberOfLines = 1;
    brand.layer.shadowColor = ([EXTheme isLightTheme] ? [UIColor blackColor] : [UIColor whiteColor]).CGColor;
    brand.layer.shadowOpacity = 0.22f;
    brand.layer.shadowRadius = 12.0;
    brand.layer.shadowOffset = CGSizeZero;
    brand.layer.masksToBounds = NO;
    _brandLabel = brand;

    _scrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    _scrollView.backgroundColor = [UIColor clearColor];
    _scrollView.opaque = NO;
    _scrollView.showsVerticalScrollIndicator = NO;
    _scrollView.showsHorizontalScrollIndicator = NO;
    _scrollView.alwaysBounceVertical = NO;
    _scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    _scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:_scrollView];

    _contentView = [[UIView alloc] initWithFrame:CGRectZero];
    _contentView.translatesAutoresizingMaskIntoConstraints = NO;
    _contentView.backgroundColor = [UIColor clearColor];
    [_scrollView addSubview:_contentView];

    [_contentView addSubview:_brandLabel];

    // Compact glass card: heading + key field + inline error + Entrar.
    _card = [[EXSurfaceView alloc] initWithStyle:EXSurfaceStyleLoginCard];
    [_contentView addSubview:_card];

    _titleLabel = [[EXLabel alloc] initWithStyle:EXTextStyleDisplay];
    _titleLabel.exBasePointSize = 28.0;
    _titleLabel.exMaximumScale = 1.25;
    _titleLabel.numberOfLines = 0;
    _titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    _titleLabel.exLineSpacing = 1.0;
    _titleLabel.accessibilityTraits = UIAccessibilityTraitHeader;
    [_titleLabel applyText:@"Entre com sua key" color:[EXTheme textPrimary]];

    // Key field container.
    _fieldSurface = [[EXSurfaceView alloc] initWithStyle:EXSurfaceStyleField];
    _fieldSurface.userInteractionEnabled = YES;

    _keyIconView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _keyIconView.image = [EXTheme symbolNamed:@"key.fill" fallback:@"key" pointSize:17.0 weight:UIFontWeightMedium];
    _keyIconView.tintColor = [EXTheme inkWithAlpha:0.50];
    _keyIconView.contentMode = UIViewContentModeCenter;
    _keyIconView.translatesAutoresizingMaskIntoConstraints = NO;
    _keyIconView.userInteractionEnabled = NO;
    [_fieldSurface addSubview:_keyIconView];

    _keyField = [[UITextField alloc] initWithFrame:CGRectZero];
    _keyField.translatesAutoresizingMaskIntoConstraints = NO;
    _keyField.backgroundColor = [UIColor clearColor];
    _keyField.opaque = NO;
    _keyField.borderStyle = UITextBorderStyleNone;
    _keyField.textColor = [EXTheme textPrimary];
    _keyField.tintColor = [EXTheme textPrimary];
    _keyField.font = [UIFont monospacedSystemFontOfSize:17.0 weight:UIFontWeightSemibold];
    _keyField.keyboardAppearance = [EXTheme isLightTheme] ? UIKeyboardAppearanceLight : UIKeyboardAppearanceDark;
    _keyField.keyboardType = UIKeyboardTypeASCIICapable;
    _keyField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    _keyField.autocorrectionType = UITextAutocorrectionTypeNo;
    _keyField.spellCheckingType = UITextSpellCheckingTypeNo;
    _keyField.smartQuotesType = UITextSmartQuotesTypeNo;
    _keyField.smartDashesType = UITextSmartDashesTypeNo;
    _keyField.smartInsertDeleteType = UITextSmartInsertDeleteTypeNo;
    _keyField.returnKeyType = UIReturnKeyGo;
    _keyField.enablesReturnKeyAutomatically = NO;
    _keyField.clearButtonMode = UITextFieldViewModeNever;
    _keyField.delegate = self;
    _keyField.accessibilityLabel = @"Key de acesso";
    _keyField.accessibilityHint = @"Digite os 12 caracteres da key, no formato XXXX-XXXX-XXXX.";
    // HOTFIX: plain placeholder (no attributed string) — the field's own
    // monospaced font applies to the placeholder as well.
    _keyField.placeholder = @"XXXX-XXXX-XXXX";
    [_keyField addTarget:self action:@selector(ex_keyEdited) forControlEvents:UIControlEventEditingChanged];
    [_fieldSurface addSubview:_keyField];

    [NSLayoutConstraint activateConstraints:@[
        [_fieldSurface.heightAnchor constraintEqualToConstant:56.0],
        [_keyIconView.leadingAnchor constraintEqualToAnchor:_fieldSurface.leadingAnchor constant:14.0],
        [_keyIconView.centerYAnchor constraintEqualToAnchor:_fieldSurface.centerYAnchor],
        [_keyIconView.widthAnchor constraintEqualToConstant:20.0],
        [_keyIconView.heightAnchor constraintEqualToConstant:20.0],
        [_keyField.leadingAnchor constraintEqualToAnchor:_keyIconView.trailingAnchor constant:8.0],
        [_keyField.trailingAnchor constraintEqualToAnchor:_fieldSurface.trailingAnchor constant:-14.0],
        [_keyField.topAnchor constraintEqualToAnchor:_fieldSurface.topAnchor],
        [_keyField.bottomAnchor constraintEqualToAnchor:_fieldSurface.bottomAnchor],
    ]];

    // Inline error strip.
    _errorView = [[UIView alloc] initWithFrame:CGRectZero];
    _errorView.translatesAutoresizingMaskIntoConstraints = NO;
    _errorView.backgroundColor = [EXTheme inkWithAlpha:0.055];
    _errorView.layer.cornerRadius = 12.0;
    _errorView.layer.cornerCurve = kCACornerCurveContinuous;
    _errorView.layer.borderWidth = 1.0;
    _errorView.layer.borderColor = [EXTheme inkWithAlpha:0.28].CGColor;
    _errorView.hidden = YES;

    UIImageView *errorIcon = [[UIImageView alloc] initWithFrame:CGRectZero];
    errorIcon.image = [EXTheme symbolNamed:@"exclamationmark.triangle.fill" fallback:@"exclamationmark.triangle" pointSize:13.0 weight:UIFontWeightSemibold];
    errorIcon.tintColor = [EXTheme inkWithAlpha:0.86];
    errorIcon.contentMode = UIViewContentModeScaleAspectFit;
    errorIcon.translatesAutoresizingMaskIntoConstraints = NO;
    [errorIcon.widthAnchor constraintEqualToConstant:14.0].active = YES;
    [errorIcon.heightAnchor constraintEqualToConstant:14.0].active = YES;

    _errorLabel = [[EXLabel alloc] initWithStyle:EXTextStyleCaption];
    _errorLabel.exBasePointSize = 12.0;
    _errorLabel.numberOfLines = 0;
    _errorLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _errorLabel.exLineSpacing = 2.0;
    _errorLabel.textColor = [EXTheme inkWithAlpha:0.86];

    UIStackView *errorStack = [[UIStackView alloc] initWithArrangedSubviews:@[errorIcon, _errorLabel]];
    errorStack.axis = UILayoutConstraintAxisHorizontal;
    errorStack.alignment = UIStackViewAlignmentTop;
    errorStack.spacing = 7.0;
    errorStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_errorView addSubview:errorStack];
    [NSLayoutConstraint activateConstraints:@[
        [errorStack.leadingAnchor constraintEqualToAnchor:_errorView.leadingAnchor constant:10.0],
        [errorStack.trailingAnchor constraintEqualToAnchor:_errorView.trailingAnchor constant:-10.0],
        [errorStack.topAnchor constraintEqualToAnchor:_errorView.topAnchor constant:9.0],
        [errorStack.bottomAnchor constraintEqualToAnchor:_errorView.bottomAnchor constant:-9.0],
    ]];

    // ENTRAR.
    _loginButton = [[EXActionButton alloc] initWithTitle:@"Entrar" icon:nil style:EXActionButtonStylePrimary];
    _loginButton.trailingIcon = [EXTheme symbolNamed:@"arrow.right" fallback:@"chevron.right" pointSize:17.0 weight:UIFontWeightSemibold];
    _loginButton.loadingTitle = @"Entrando…";
    [_loginButton addTarget:self action:@selector(ex_submit) forControlEvents:UIControlEventTouchUpInside];
    // P0 (task-42): pin the 54 pt button height. Without this the vertical
    // stack had a single low-hugging arranged subview and could stretch the
    // button into a giant capsule whenever the card was forced taller.
    [_loginButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];

    _cardStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        _titleLabel, _fieldSurface, _errorView, _loginButton,
    ]];
    _cardStack.axis = UILayoutConstraintAxisVertical;
    _cardStack.alignment = UIStackViewAlignmentFill;
    _cardStack.spacing = 0.0;
    _cardStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_cardStack setCustomSpacing:18.0 afterView:_titleLabel];
    [_cardStack setCustomSpacing:12.0 afterView:_fieldSurface];
    [_cardStack setCustomSpacing:12.0 afterView:_errorView];
    [_card addSubview:_cardStack];
    [NSLayoutConstraint activateConstraints:@[
        [_cardStack.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:24.0],
        [_cardStack.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-24.0],
        [_cardStack.topAnchor constraintEqualToAnchor:_card.topAnchor constant:24.0],
        [_cardStack.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:-24.0],
    ]];

    _brandTopConstraint = [_brandLabel.topAnchor constraintEqualToAnchor:_contentView.topAnchor constant:30.0];
    _cardWidthConstraint = [_card.widthAnchor constraintEqualToConstant:358.0];
    _cardWidthConstraint.priority = 999.0;

    // task-44 P1 (Login composition): the old "content height == frame" layout
    // pushed the compact card to the bottom when the 54 pt button (task-42) no
    // longer forced a tall card. Now the card's vertical centre is computed in
    // -viewDidLayoutSubviews from the visible frame (wordmark bottom .. frame
    // bottom, i.e. the keyboard top when open); the content is only as tall as
    // brand + card + 24 and scrolls when keyboard/error need more room.
    // 999 (not required) + a sensible initial 400: on the very first layout pass
    // the required 24 pt guard may win before viewDidLayoutSubviews computes the
    // exact centre — so no "Unable to satisfy constraints" log and no jump to a
    // negative top: the card starts near the middle and is refined immediately.
    _cardCenterYConstraint = [_card.centerYAnchor constraintEqualToAnchor:_contentView.topAnchor constant:400.0];
    _cardCenterYConstraint.priority = 999.0;

    [NSLayoutConstraint activateConstraints:@[
        [_scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [_scrollView.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],

        [_contentView.leadingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.leadingAnchor],
        [_contentView.trailingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.trailingAnchor],
        [_contentView.topAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.topAnchor],
        [_contentView.bottomAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.bottomAnchor],
        [_contentView.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor],

        _brandTopConstraint,
        [_brandLabel.centerXAnchor constraintEqualToAnchor:_contentView.centerXAnchor],
        [_brandLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:_contentView.leadingAnchor constant:20.0],
        [_brandLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_contentView.trailingAnchor constant:-20.0],

        [_card.centerXAnchor constraintEqualToAnchor:_contentView.centerXAnchor],
        [_card.leadingAnchor constraintGreaterThanOrEqualToAnchor:_contentView.leadingAnchor constant:16.0],
        [_card.trailingAnchor constraintLessThanOrEqualToAnchor:_contentView.trailingAnchor constant:-16.0],
        _cardWidthConstraint,
        _cardCenterYConstraint,
        [_card.topAnchor constraintGreaterThanOrEqualToAnchor:_brandLabel.bottomAnchor constant:24.0],
        // The content is exactly brand + card + 24: no frame-height equality and
        // no content insets, so nothing can translate the whole block vertically.
        [_contentView.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:24.0],
        [_loginButton.heightAnchor constraintEqualToConstant:54.0],
    ]];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(ex_backgroundTapped)];
    tap.cancelsTouchesInView = NO;
    tap.delegate = self;
    [_scrollView addGestureRecognizer:tap];

    [self ex_updateFieldAppearance];
}

#pragma mark - Key field

- (void)ex_applyPrefilledKey
{
    if (_prefilledKey.length == 0) return;
    _keyField.text = EXFormatKeyInput(_prefilledKey);
    UITextPosition *end = _keyField.endOfDocument;
    _keyField.selectedTextRange = [_keyField textRangeFromPosition:end toPosition:end];
}

- (void)ex_keyEdited
{
    if (_hasError) {
        [self ex_setError:nil];
    }
}

- (void)ex_updateFieldAppearance
{
    [_fieldSurface applySurfaceStyle];
    if (_hasError) {
        _fieldSurface.layer.borderColor = [EXTheme inkWithAlpha:0.50].CGColor;
        _fieldSurface.layer.shadowColor = ([EXTheme isLightTheme] ? [UIColor blackColor] : [UIColor whiteColor]).CGColor;
        _fieldSurface.layer.shadowOpacity = 0.16f;
        _fieldSurface.layer.shadowRadius = 3.0;
        _fieldSurface.layer.shadowOffset = CGSizeZero;
    } else if (_fieldFocused && !_submitting) {
        _fieldSurface.layer.borderColor = [EXTheme inkWithAlpha:0.58].CGColor;
        _fieldSurface.layer.shadowColor = ([EXTheme isLightTheme] ? [UIColor blackColor] : [UIColor whiteColor]).CGColor;
        _fieldSurface.layer.shadowOpacity = 0.18f;
        _fieldSurface.layer.shadowRadius = 3.0;
        _fieldSurface.layer.shadowOffset = CGSizeZero;
    }
}

#pragma mark - Errors / loading

- (void)ex_setError:(NSString *)message
{
    NSString *clean = message.length > 0 ? message : nil;
    _hasError = (clean != nil);
    _errorLabel.exPlainText = clean;
    _errorView.hidden = (clean == nil);
    [self ex_updateFieldAppearance];
    [self.view setNeedsLayout];
}

- (void)ex_showError:(NSString *)message
{
    [self ex_setError:message];
    [UIView animateWithDuration:0.22 animations:^{
        [self.view layoutIfNeeded];
    }];
    if (message.length > 0) {
        [EXTheme hapticError];
        [EXTheme announce:message];
    }
}

- (void)ex_setSubmitting:(BOOL)submitting
{
    _submitting = submitting;
    _keyField.enabled = !submitting;
    _fieldSurface.userInteractionEnabled = !submitting;
    _loginButton.loading = submitting;
    [self ex_updateFieldAppearance];
    if (submitting) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, @"Entrando…");
    }
}

- (void)ex_submit
{
    if (_submitting) return;
    [self.view endEditing:YES];
    NSString *formatted = EXFormatKeyInput(_keyField.text ?: @"");
    _keyField.text = formatted;
    if (!EXKeyIsComplete(formatted)) {
        [self ex_showError:@"Key inválida. Confira os 12 caracteres e tente novamente."];
        return;
    }
    [self ex_setError:nil];
    [self ex_setSubmitting:YES];

    __weak typeof(self) weakSelf = self;
    [[EXSession sharedSession] loginWithKey:formatted completion:^(BOOL success, NSError * _Nullable error) {
        EXLoginViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        [strongSelf ex_setSubmitting:NO];
        if (success) {
            if (strongSelf.onAuthenticated != nil) strongSelf.onAuthenticated();
            return;
        }
        NSString *message = error.localizedDescription;
        if (message.length == 0) {
            message = @"Não foi possível entrar. Verifique sua conexão e tente novamente.";
        }
        [strongSelf ex_showError:message];
    }];
}

#pragma mark - Actions

- (void)ex_backgroundTapped
{
    [self.view endEditing:YES];
}

#pragma mark - UITextFieldDelegate

- (BOOL)textField:(UITextField *)textField
    shouldChangeCharactersInRange:(NSRange)range
                replacementString:(NSString *)string
{
    if (textField != _keyField) return YES;
    NSString *current = textField.text ?: @"";
    NSString *raw = [current stringByReplacingCharactersInRange:range withString:string ?: @""];
    NSString *formatted = EXFormatKeyInput(raw);
    textField.text = formatted;
    UITextPosition *end = textField.endOfDocument;
    textField.selectedTextRange = [textField textRangeFromPosition:end toPosition:end];
    [self ex_keyEdited];
    return NO;
}

- (void)textFieldDidBeginEditing:(UITextField *)__unused textField
{
    _fieldFocused = YES;
    [self ex_updateFieldAppearance];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.22 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        EXLoginViewController *strongSelf = weakSelf;
        if (strongSelf == nil || !strongSelf->_fieldFocused) return;
        CGRect rect = [strongSelf->_fieldSurface convertRect:strongSelf->_fieldSurface.bounds toView:strongSelf->_scrollView];
        [strongSelf->_scrollView scrollRectToVisible:CGRectInset(rect, 0.0, -28.0) animated:YES];
    });
}

- (void)textFieldDidEndEditing:(UITextField *)__unused textField
{
    _fieldFocused = NO;
    [self ex_updateFieldAppearance];
}

- (BOOL)textFieldShouldReturn:(UITextField *)__unused textField
{
    [self ex_submit];
    return NO;
}

#pragma mark - UIGestureRecognizerDelegate

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)__unused gestureRecognizer
       shouldReceiveTouch:(UITouch *)touch
{
    UIView *view = touch.view;
    if (view == nil) return YES;
    if ([view isDescendantOfView:_fieldSurface]) return NO;
    if ([view isDescendantOfView:_loginButton]) return NO;
    return YES;
}

@end
