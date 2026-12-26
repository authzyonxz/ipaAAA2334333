//
//  EXDesignTokens.h
//  EXTERNAL IOS — design tokens (task-20, design)
//
//  Cabeçalho C/Objective-C válido; importe com `#import "EXDesignTokens.h"`
//  (o build adiciona `-I external-ios/Design`). Só depende de UIKit.
//  Todos os nomes usam o prefixo EXDS para não colidir com EXTheme/ios-ui.
//
//  Fonte da verdade visual: external-ios/EXTERNAL-DESIGN.md (§3–§8).
//  Paleta: somente preto/branco/cinza (rgba translúcido permitido). Sem cores.
//

#import <UIKit/UIKit.h>

#ifndef EXDESIGNTOKENS_H
#define EXDESIGNTOKENS_H

#pragma mark - Cores

/// Converte 0xRRGGBB + alpha em UIColor (sRGB).
static inline UIColor *EXDSColor(uint32_t rgb, CGFloat alpha) {
    return [UIColor colorWithRed:((CGFloat)((rgb >> 16) & 0xFFu)) / 255.0
                           green:((CGFloat)((rgb >> 8) & 0xFFu)) / 255.0
                            blue:((CGFloat)(rgb & 0xFFu)) / 255.0
                           alpha:alpha];
}

static inline UIColor *EXDSBackground(void)         { return EXDSColor(0x050505, 1.0); }
static inline UIColor *EXDSBackgroundDeep(void)     { return EXDSColor(0x000000, 1.0); }
static inline UIColor *EXDSSurface(void)            { return EXDSColor(0x0D0D0D, 1.0); }
static inline UIColor *EXDSSurfaceRaised(void)      { return EXDSColor(0x131313, 1.0); }
static inline UIColor *EXDSSurfaceActive(void)      { return EXDSColor(0x1A1A1A, 1.0); }

static inline UIColor *EXDSWhite(void)              { return EXDSColor(0xFFFFFF, 1.0); }
static inline UIColor *EXDSTextPrimary(void)        { return EXDSWhite(); }
static inline UIColor *EXDSTextSecondary(void)      { return EXDSColor(0xFFFFFF, 0.68); }
static inline UIColor *EXDSTextTertiary(void)       { return EXDSColor(0xFFFFFF, 0.52); }
static inline UIColor *EXDSTextMuted(void)          { return EXDSColor(0xFFFFFF, 0.36); }   // só decorativo
static inline UIColor *EXDSTextDisabled(void)       { return EXDSColor(0xFFFFFF, 0.30); }
static inline UIColor *EXDSTextInverse(void)        { return EXDSColor(0x050505, 1.0); }
static inline UIColor *EXDSButtonPressed(void)      { return EXDSColor(0xE6E6E6, 1.0); }
static inline UIColor *EXDSDisabledFill(void)       { return EXDSColor(0x262626, 1.0); }

static inline UIColor *EXDSStroke(void)             { return EXDSColor(0xFFFFFF, 0.10); }
static inline UIColor *EXDSStrokeSubtle(void)       { return EXDSColor(0xFFFFFF, 0.06); }
static inline UIColor *EXDSStrokeStrong(void)       { return EXDSColor(0xFFFFFF, 0.22); }
static inline UIColor *EXDSStrokeActive(void)       { return EXDSColor(0xFFFFFF, 0.55); }
static inline UIColor *EXDSSeparator(void)          { return EXDSColor(0xFFFFFF, 0.08); }

static inline UIColor *EXDSFillSubtle(void)         { return EXDSColor(0xFFFFFF, 0.05); }
static inline UIColor *EXDSFillHover(void)          { return EXDSColor(0xFFFFFF, 0.10); }
static inline UIColor *EXDSFillPressed(void)        { return EXDSColor(0xFFFFFF, 0.16); }
static inline UIColor *EXDSFillSelected(void)       { return EXDSColor(0xFFFFFF, 0.14); }

static inline UIColor *EXDSCardTop(void)            { return EXDSColor(0x141414, 1.0); }
static inline UIColor *EXDSCardBottom(void)         { return EXDSColor(0x0A0A0A, 1.0); }
static inline UIColor *EXDSCardActiveTop(void)      { return EXDSColor(0x1C1C1C, 1.0); }
static inline UIColor *EXDSCardActiveBottom(void)   { return EXDSColor(0x0D0D0D, 1.0); }
static inline UIColor *EXDSModalTop(void)           { return EXDSColor(0x171717, 1.0); }
static inline UIColor *EXDSModalBottom(void)        { return EXDSColor(0x090909, 1.0); }
static inline UIColor *EXDSTileTop(void)            { return EXDSColor(0xFFFFFF, 0.13); }
static inline UIColor *EXDSTileBottom(void)         { return EXDSColor(0xFFFFFF, 0.03); }

static inline UIColor *EXDSOverlay(void)            { return EXDSColor(0x000000, 0.78); }
static inline UIColor *EXDSParticle(void)           { return EXDSWhite(); }

/// Estado do badge: ATIVA = pílula branca com texto preto; DISPONÍVEL = contorno;
/// BLOQUEADA = contorno discreto + cadeado. (Sem cor: ícone + texto.)
static inline UIColor *EXDSBadgeActiveFill(void)    { return EXDSWhite(); }
static inline UIColor *EXDSBadgeActiveText(void)    { return EXDSColor(0x050505, 1.0); }
static inline UIColor *EXDSBadgeOutline(void)       { return EXDSColor(0xFFFFFF, 0.24); }
static inline UIColor *EXDSBadgeOutlineText(void)   { return EXDSColor(0xFFFFFF, 0.70); }
static inline UIColor *EXDSBadgeLockedText(void)    { return EXDSColor(0xFFFFFF, 0.46); }

#pragma mark - Tipografia (SF / sistema, nenhuma fonte externa)

/// Base: UIFont system (SF Pro Text/Display). Use os helpers de papel abaixo
/// para Dynamic Type; os tamanhos-base estão em pontos (1:1 com o mockup 390pt).
static inline UIFont *EXDSFont(CGFloat size, UIFontWeight weight) {
    return [UIFont systemFontOfSize:size weight:weight];
}

/// Fonte escalada por Dynamic Type, com teto (evita quebrar os cards/modais).
static inline UIFont *EXDSFontScaled(CGFloat size, UIFontWeight weight, UIFontTextStyle style, CGFloat maxPointSize) {
    UIFont *base = [UIFont systemFontOfSize:size weight:weight];
    return [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:base maximumPointSize:maxPointSize];
}

static inline UIFont *EXDSMonoFont(CGFloat size, UIFontWeight weight) {
    return [UIFont monospacedSystemFontOfSize:size weight:weight];
}

static inline UIFont *EXDSMonoDigitFont(CGFloat size, UIFontWeight weight) {
    return [UIFont monospacedDigitSystemFontOfSize:size weight:weight];
}

/* Papéis fixos (marca / micro-rótulos / tab bar — não escalam ou escalam pouco) */
static inline UIFont *EXDSFontWordmarkLogin(void)    { return EXDSFont(24.0, UIFontWeightHeavy); }
static inline UIFont *EXDSFontWordmarkHeader(void)   { return EXDSFont(15.0, UIFontWeightBold); }
static inline UIFont *EXDSFontEyebrow(void)          { return EXDSFont(11.0, UIFontWeightSemibold); }
static inline UIFont *EXDSFontBadge(void)            { return EXDSFont(10.5, UIFontWeightBold); }
static inline UIFont *EXDSFontFieldLabel(void)       { return EXDSFont(11.0, UIFontWeightSemibold); }
static inline UIFont *EXDSFontTabLabel(void)         { return EXDSFont(10.5, UIFontWeightSemibold); }
static inline UIFont *EXDSFontSectionLabel(void)     { return EXDSFont(11.0, UIFontWeightSemibold); }
static inline UIFont *EXDSFontAccountLabel(void)     { return EXDSFont(11.0, UIFontWeightSemibold); }
static inline UIFont *EXDSFontModalChip(void)        { return EXDSFont(9.5, UIFontWeightBold); }
static inline UIFont *EXDSFontModalButton(void)      { return EXDSFont(14.0, UIFontWeightBold); }

/* Papéis com Dynamic Type (tamanho-base, textStyle, teto) */
static inline UIFont *EXDSFontScreenTitle(void)  { return EXDSFontScaled(30.0, UIFontWeightBold, UIFontTextStyleLargeTitle, 40.0); }
static inline UIFont *EXDSFontCardTitle(void)    { return EXDSFontScaled(17.0, UIFontWeightSemibold, UIFontTextStyleHeadline, 24.0); }
static inline UIFont *EXDSFontLead(void)         { return EXDSFontScaled(14.0, UIFontWeightRegular, UIFontTextStyleBody, 22.0); }
static inline UIFont *EXDSFontCardDesc(void)     { return EXDSFontScaled(13.0, UIFontWeightRegular, UIFontTextStyleSubheadline, 20.0); }
static inline UIFont *EXDSFontBody(void)         { return EXDSFontScaled(14.0, UIFontWeightRegular, UIFontTextStyleBody, 22.0); }
static inline UIFont *EXDSFontHelper(void)       { return EXDSFontScaled(13.0, UIFontWeightRegular, UIFontTextStyleFootnote, 18.0); }
static inline UIFont *EXDSFontButton(void)       { return EXDSFontScaled(16.0, UIFontWeightSemibold, UIFontTextStyleHeadline, 22.0); }
static inline UIFont *EXDSFontAccountValue(void) { return EXDSFontScaled(14.5, UIFontWeightSemibold, UIFontTextStyleBody, 22.0); }
static inline UIFont *EXDSFontKey(void)          { return EXDSFontScaled(19.0, UIFontWeightBold, UIFontTextStyleBody, 25.0); }
static inline UIFont *EXDSFontModalTitle(void)   { return EXDSFontScaled(27.0, UIFontWeightHeavy, UIFontTextStyleTitle1, 34.0); }
static inline UIFont *EXDSFontModalBody(void)    { return EXDSFontScaled(14.0, UIFontWeightRegular, UIFontTextStyleBody, 21.0); }
static inline UIFont *EXDSFontStat(void)         { return EXDSFontScaled(22.0, UIFontWeightSemibold, UIFontTextStyleTitle2, 30.0); }
static inline UIFont *EXDSFontNotice(void)       { return EXDSFontScaled(12.5, UIFontWeightMedium, UIFontTextStyleFootnote, 18.0); }

/* Tracking (kern, em pontos) — use em NSAttributedString / UILabel.attributedText */
static const CGFloat EXDSKernWordmarkLogin  = 5.5;
static const CGFloat EXDSKernWordmarkHeader = 3.2;
static const CGFloat EXDSKernEyebrow        = 1.6;
static const CGFloat EXDSKernBadge          = 1.2;
static const CGFloat EXDSKernFieldLabel     = 1.4;
static const CGFloat EXDSKernSectionLabel   = 1.5;
static const CGFloat EXDSKernAccountLabel   = 1.3;
static const CGFloat EXDSKernModalTitle     = 1.3;
static const CGFloat EXDSKernModalChip      = 1.4;
static const CGFloat EXDSKernModalButton    = 2.4;
static const CGFloat EXDSKernButton         = 0.2;
static const CGFloat EXDSKernKey            = 0.8;
static const CGFloat EXDSKernScreenTitle    = -0.3;

/// Texto com tracking (kern) e cor — helper para NSAttributedString.
static inline NSAttributedString *EXDSTracked(NSString *text, UIFont *font, CGFloat kern, UIColor *color) {
    return [[NSAttributedString alloc] initWithString:(text ?: @"") attributes:@{
        NSFontAttributeName: font,
        NSKernAttributeName: @(kern),
        NSForegroundColorAttributeName: color,
    }];
}

#pragma mark - Métricas (pt; grid base 4/8)

static const CGFloat EXDSScreenMarginCompact   = 16.0;   // iPhone
static const CGFloat EXDSScreenMarginRegular   = 24.0;   // iPad
static const CGFloat EXDSContentMaxWidth       = 980.0;  // iPad/desktop
static const CGFloat EXDSHeaderHeight          = 44.0;
static const CGFloat EXDSIconButtonSize        = 44.0;   // alvo mínimo de toque
static const CGFloat EXDSTapTarget             = 44.0;

static const CGFloat EXDSCardRadius            = 22.0;
static const CGFloat EXDSCardPadding           = 16.0;
static const CGFloat EXDSCardGap               = 12.0;
static const CGFloat EXDSColumnGap             = 14.0;
static const CGFloat EXDSIconTileSize          = 52.0;
static const CGFloat EXDSIconTileRadius        = 16.0;
static const CGFloat EXDSFunctionIconSize      = 26.0;
static const CGFloat EXDSIconTileSmallSize     = 44.0;

static const CGFloat EXDSToggleWidth           = 52.0;
static const CGFloat EXDSToggleHeight          = 32.0;
static const CGFloat EXDSToggleKnobSize        = 26.0;
static const CGFloat EXDSToggleHitWidth        = 56.0;
static const CGFloat EXDSToggleHitHeight       = 44.0;

static const CGFloat EXDSButtonHeight          = 54.0;
static const CGFloat EXDSButtonRadius          = 27.0;
static const CGFloat EXDSButtonCompactHeight   = 44.0;
static const CGFloat EXDSFieldHeight           = 56.0;
static const CGFloat EXDSFieldRadius           = 16.0;

static const CGFloat EXDSModalWidthCompact     = 326.0;  // iPhone (390 − 2×32)
static const CGFloat EXDSModalWidthRegular     = 420.0;
static const CGFloat EXDSModalRadius           = 28.0;
static const CGFloat EXDSModalPadding          = 24.0;
static const CGFloat EXDSModalMedallionSize    = 68.0;

static const CGFloat EXDSTabBarHeight          = 58.0;
static const CGFloat EXDSTabBarWidth           = 244.0;
static const CGFloat EXDSTabBarBottomInset     = 10.0;   // + safeAreaInsets.bottom
static const CGFloat EXDSTabItemMinWidth       = 96.0;

static const CGFloat EXDSNoticeRadius          = 16.0;
static const CGFloat EXDSNoticePadding         = 12.0;
static const CGFloat EXDSIconButtonRadius      = 22.0;

#pragma mark - Movimento

static const NSTimeInterval EXDSDurationQuick    = 0.18;   // hover/press, toggle
static const NSTimeInterval EXDSDurationBase     = 0.28;   // fade de estado
static const NSTimeInterval EXDSDurationEnter    = 0.45;   // entrada de tela
static const NSTimeInterval EXDSDurationModal    = 0.32;   // modal (scale .96→1)
static const NSTimeInterval EXDSDurationStagger  = 0.045;  // atraso por card (máx. 8)
static const NSTimeInterval EXDSSpinnerPeriod    = 0.85;

#pragma mark - Partículas (EXBackgroundView)

/* Densidade: dust = clamp(round(area/9000), 26, 84); bokeh = clamp(round(area/38000), 5, 16).
   iPhone 390×844 → 37 dust + 9 bokeh; iPad 834×1194 → 84 + 16. */
static const CGFloat EXDSDustDensityDivisor    = 9000.0;
static const NSInteger EXDSDustCountMin        = 26;
static const NSInteger EXDSDustCountMax        = 84;
static const CGFloat EXDSBokehDensityDivisor   = 38000.0;
static const NSInteger EXDSBokehCountMin       = 5;
static const NSInteger EXDSBokehCountMax       = 16;
static const CGFloat EXDSDustRadiusMin         = 0.6;
static const CGFloat EXDSDustRadiusMax         = 2.2;
static const CGFloat EXDSDustAlphaMin          = 0.18;
static const CGFloat EXDSDustAlphaMax          = 0.65;
static const CGFloat EXDSBokehRadiusMin        = 3.0;
static const CGFloat EXDSBokehRadiusMax        = 7.0;
static const CGFloat EXDSBokehAlphaMin         = 0.08;
static const CGFloat EXDSBokehAlphaMax         = 0.22;
static const CGFloat EXDSParticleSpeedMin      = 5.0;   // pt/s (dust)
static const CGFloat EXDSParticleSpeedMax      = 14.0;
static const CGFloat EXDSParticleBokehSpeedMin = 2.0;
static const CGFloat EXDSParticleBokehSpeedMax = 7.0;
static const CGFloat EXDSParticleSwayAmplitude = 6.0;   // pt
static const CGFloat EXDSParticleSwayPeriod    = 9.0;   // s
static const CGFloat EXDSParticleTwinkleMin    = 0.5;   // rad/s
static const CGFloat EXDSParticleTwinkleMax    = 1.8;
static const CGFloat EXDSConstellationMaxDist  = 92.0;  // pt
static const CGFloat EXDSConstellationMaxAlpha = 0.10;
static const NSInteger EXDSConstellationMaxLinks = 2;   // por partícula
static const CGFloat EXDSParticleMargin        = 24.0;  // wrap-around
static const NSInteger EXDSParticleFPS         = 30;    // CADisplayLink preferredFramesPerSecond

#pragma mark - Funções externas (8) e arte

static NSString *const EXDSFunctionIDHSAlto          = @"ext_hs_alto";
static NSString *const EXDSFunctionIDHSAltoAntena    = @"ext_hs_alto_antena";
static NSString *const EXDSFunctionIDHSPescoco       = @"ext_hs_pescoco";
static NSString *const EXDSFunctionIDHSPescocoAntena = @"ext_hs_pescoco_antena";
static NSString *const EXDSFunctionIDHSPeito         = @"ext_hs_peito";
static NSString *const EXDSFunctionIDHSPeitoAntena   = @"ext_hs_peito_antena";
static NSString *const EXDSFunctionIDBalaMagica      = @"ext_bala_magica";
static NSString *const EXDSFunctionIDBalaMagicaAntena = @"ext_bala_magica_antena";

/// Assets: Design/Icons/<id>.png (@1x 64px), <id>@2x.png (128), <id>@3x.png (192),
/// copiados para $APP/Icons/. Use [UIImage imageNamed:@"Icons/<id>"]; fallback SF Symbol "scope".
static inline NSArray<NSString *> *EXDSFunctionIDs(void) {
    return @[ EXDSFunctionIDHSAlto, EXDSFunctionIDHSAltoAntena,
              EXDSFunctionIDHSPescoco, EXDSFunctionIDHSPescocoAntena,
              EXDSFunctionIDHSPeito, EXDSFunctionIDHSPeitoAntena,
              EXDSFunctionIDBalaMagica, EXDSFunctionIDBalaMagicaAntena ];
}

static inline NSString *EXDSFunctionIconAsset(NSString *functionID) {
    return [NSString stringWithFormat:@"Icons/%@", functionID ?: @""];
}

static inline NSString *EXDSFunctionSymbolFallback(void) {
    return @"scope"; // SF Symbol; iOS 15+
}

#pragma mark - HOTFIX (task-29): fundo seguro + piso de contraste

/* Default no iPhone: fundo ESTÁTICO (0 fps, sem CADisplayLink) — ver EXTERNAL-DESIGN.md §15.
   Se houver animação, usar CAEmitterLayer leve (≤16 partículas, sem drawRect por frame). */
static const NSInteger EXDSHotfixStaticBackgroundDefault = 1;  // 1 = estático
static const NSInteger EXDSHotfixParticleLimit          = 16;  // teto p/ qualquer animação
static const NSInteger EXDSHotfixFramesPerSecond        = 15;  // teto se ainda usar CADisplayLink
/* Piso de contraste: texto informativo ≥ .52 branco (≈5.6:1 em #050505); micro/badge ≥ .46. */
static const CGFloat EXDSHotfixMinTextAlpha             = 0.52;
static const CGFloat EXDSHotfixMinMicroTextAlpha        = 0.46;

#pragma mark - Também disponível em Design/Icons/manifest.json e Design/UIIcons/manifest.json

#endif /* EXDESIGNTOKENS_H */
