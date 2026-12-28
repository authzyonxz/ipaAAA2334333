# Design/UIIcons — fallback vetorial próprio para os SF Symbols da UI (hotfix task-29)

Se `[UIImage systemImageNamed:]` devolver `nil` (OS futuro, símbolo renomeado, weight inválido) ou faltar um ícone, o app pode usar estes glifos **próprios** — brancos, `viewBox 24`, traço 1.7, fundo transparente — no lugar do símbolo do sistema. Mesma linguagem dos ícones de função e dos glifos dos mockups.

## Conteúdo

- `svg/<nome>.svg` — fontes vetoriais (19).
- `<nome>.png`, `<nome>@2x.png`, `<nome>@3x.png` — 64 / 128 / 192 px, RGBA (alpha 0 nos cantos), `#FFFFFF`.
- `manifest.json` — `sfToFile`: **SF Symbol → arquivo** (29 nomes cobertos).
- `preview.html` + `../Mockups/ui-icons-preview.png` — folha de prova; `make_ui_icons.py` regenera tudo.

## Mapa SF Symbol → arquivo

| SF Symbol(s) | arquivo | onde aparece |
|---|---|---|
| `arrow.clockwise` | `refresh` | botão atualizar (Início/Conta) |
| `arrow.counterclockwise`, `arrow.uturn.backward` | `restore` | modal DESATIVADO COM SUCESSO |
| `arrow.right` | `arrow_right` | botão Entrar |
| `checkmark` | `check` | badge PRONTO, toast, chip do modal |
| `checkmark.shield`, `checkmark.shield.fill` | `shield_check` | faixa de acesso, compatibilidade, chip de sucesso |
| `chevron.right` | `chevron_right` | botão “Trocar” (Conta) |
| `circle.fill`, `dot.fill` | `dot` | badges ATIVA/DISPONÍVEL, ponto do status |
| `doc.on.doc` | `copy` | copiar key |
| `exclamationmark.triangle`, `exclamationmark.triangle.fill` | `alert` | erros/avisos/atenção |
| `house`, `house.fill` | `home` | tab Início |
| `key`, `key.fill` | `key` | campo de key |
| `lock`, `lock.fill` | `lock` | bloqueado, segurança/Keychain, trust note |
| `person`, `person.fill` | `user` | tab Conta |
| `power` | `power` | botão Sair |
| `xmark` | `xmark` | fechar modal |
| `sparkles` | `spark` | ícone decorativo de “Função ativa” (Conta) |
| `iphone` | `iphone` | ícone de “Dispositivo” (Conta) |

## Uso recomendado (ios-ui / ios-core)

1. `ios-core`: copiar `Design/UIIcons/*.png` para `$APP/UIIcons/` (como já faz com `Design/Icons/*.png`).
2. `ios-ui`: no resolvedor de símbolos (`EXTheme symbolNamed:fallback:`), depois de tentar o nome e o fallback do sistema, carregar o PNG equivalente:
   ```objc
   // manifest sfToFile: "arrow.clockwise" -> "refresh", etc.
   UIImage *img = [UIImage imageNamed:[@"UIIcons/" stringByAppendingString:file]];
   return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
   ```
   (O `sfToFile` está em `manifest.json`; a tabela acima é a versão humana.)
3. **Dica de clipping:** os `UIImageView` de símbolo usam `contentMode = UIViewContentModeCenter` e tamanhos fixos (18×18, 20×20, 22×22, 11×11, 12×12). Um SF Symbol em `pointSize` igual ao lado do view pode ter bitmap maior que o view (ex.: 18 pt `checkmark.shield.fill` num view 18×18) e ser cortado — “alguns ícones aparecem, outros não”. Prefira `UIViewContentModeScaleAspectFit` **ou** dimensione o view como `pointSize × 1.35`; os PNGs acima (64/128/192) escalam bem em `ScaleAspectFit`.
4. Os PNGs são **brancos**; use `AlwaysTemplate` + `tintColor` (o resolvedor já devolve template). Se preferir arte vetorial em código, os SVGs estão em `svg/`.
5. Acessibilidade: os glifos são decorativos; os labels/títulos dos controles já carregam o texto — não dependa do ícone.

Regenerar: `python3 external-ios/Design/UIIcons/make_ui_icons.py` (requer Playwright + Chrome; Pillow para a checagem).

## task-47 (aba BYPASS)
- Adicionados `clock` (`clock`, `clock.arrow.circlepath`) e `info` (`info.circle`, `info.circle.fill`) → 19 glifos / 57 PNGs / 29 mapeamentos SF. Usados na tab BYPASS, no ícone do stepper e em “Ajuda”.
