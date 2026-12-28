# Design/Launch — launch screen do EXTERNAL IOS

Tela de lançamento: **preto `#050505` + marca (retícula EX) branca + wordmark `EXTERNAL IOS` + partículas brancas**. Sem CDN, sem imagens externas.

## Assets (prontos para o asset catalog)

```
Design/Launch/
  EXLaunchMark.svg                 marca avulsa (viewBox 120; ring + EX + ticks) — para a tela de loading em código
  EXLaunchLogo.imageset/
    Contents.json
    EXLaunchLogo.png               360×300 px  (1x)   RGBA, fundo transparente
    EXLaunchLogo@2x.png            720×600 px  (2x)   RGBA, fundo transparente
    EXLaunchLogo@3x.png            1080×900 px (3x)   RGBA, fundo transparente
  EXLaunchBackground.colorset/
    Contents.json                  #050505 (sRGB 0.020/0.020/0.020), universal + dark
  EXLaunchLogo.png / @2x / @3x     cópias fora do imageset (mesmos arquivos)
  logo.html, make_launch.py        fonte/receita (Playwright + Chrome; determinístico)
  EXLaunch-iphone-preview.png      mock 390×844 @2x (também em ../Mockups/ex-launch-iphone.png)
```

- O logo é **transparente** (alpha 0 nos cantos; branco `#FFFFFF`). O fundo preto vem do `EXLaunchBackground.colorset` (ou de um `backgroundColor`/view preta).
- O PNG 1x tem 360×300 pt — o `UILaunchScreen` centraliza a imagem no tamanho natural. Em iPhone 390 pt de largura sobra ~15 pt de cada lado; em iPad fica centralizado com bastante ar.
- A tela de launch do sistema é **estática** (sem animação). Logo depois, `EXRootController` pode mostrar o mesmo visual em código (marca `EXBrandMarkView` + wordmark + `UIActivityIndicatorView` + “Verificando acesso…”) enquanto `EXSession` faz o auto-login — ver `../Mockups/ex-launch-iphone.png` e `EXTERNAL-DESIGN.md §8.2`.

## Como ligar no build (ios-core)

1. Adicionar `EXLaunchLogo.imageset` e `EXLaunchBackground.colorset` ao catálogo do `actool` (junto de `AppIcon.appiconset`).
2. `Info.plist` → `UILaunchScreen`:

```xml
<key>UILaunchScreen</key>
<dict>
    <key>UIColorName</key>
    <string>EXLaunchBackground</string>
    <key>UIImageName</key>
    <string>EXLaunchLogo</string>
</dict>
```

3. Se preferir não usar o colorset, use só `UIImageName=EXLaunchLogo` e pinte a janela de `#050505` (o logo transparente continua correto). O `Info.plist`/`build.sh` são do ios-core — design não editou.

## Regenerar

```bash
python3 external-ios/Design/Launch/make_launch.py   # requer playwright + Chrome
```
