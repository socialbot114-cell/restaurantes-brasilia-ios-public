# Auditoria de design: Restaurantes Brasília (iOS 2.0.0)

- Data: 24/12/2026
- Base: branch `codex/ios-2-0-0` (último commit `7f3ce7e`)
- Escopo: `Sources/Theme.swift`, `Sources/ContentView.swift` (1487 linhas), stores e modelo de dados, `Resources/Catalog/catalog.json`, capturas em `store-kit/screenshots/` (iPhone e iPad).
- Método: leitura do código e medição de contraste pela fórmula WCAG 2.x sobre os valores RGB do Theme. Nenhum build ou simulador foi executado (a máquina é Linux). Os itens marcados como "estimado" precisam ser confirmados no Accessibility Inspector.

## Resumo executivo

1. No modo escuro, `Theme.forest` é usada como cor de texto e de ícone sobre fundos escuros. O contraste medido fica entre 1,0:1 e 1,4:1, e os botões "Registrar visita", "Ver mapa" e "Copiar" ficam praticamente ilegíveis.
2. 129 de 240 restaurantes (54%) mostram o nome da categoria abaixo de 4,5:1 sobre branco. Hamburgueria (ipe) fica em 2,17:1.
3. Os cards de lista não são combinados para VoiceOver. Pelo código, cada linha de restaurante vira vários elementos separados (a confirmar no VoiceOver).
4. Há bug de lookup em `CuisineStyle`: categorias com acento (Açaí, Saudável, Contemporânea, Árabe, Mediterrânea) não encontram o ícone e a cor, e caem num fallback por hash. São 24 restaurantes, e o chip "Saudável" já aparece errado na captura do iPad.
5. Só 1 de 240 restaurantes tem foto. A arte gradiente genérica vira a identidade visual do catálogo inteiro.
6. As capturas de loja são de 17/10/2026 e não batem com o código de 15/12/2026. Por exemplo, a captura de Explorar mostra tiles pastel, mas o código gera gradiente, e a ficha mostra "Ver mapa no app" enquanto o código diz "Ver mapa".
7. Alvos de toque abaixo de 44 pt em ações destrutivas (remover do roteiro, excluir visita) e no botão de favorito (40 pt de largura).
8. Não há layout adaptativo para iPad, embora o projeto declare `TARGETED_DEVICE_FAMILY 1,2`. Linhas de Explorar chegam a ~1.500 pt de largura.
9. As novas funcionalidades (mapa, "Perto de mim") dependem de dados que o catálogo não tem: 0 de 240 registros têm coordenadas. Também falta a chave de permissão de localização no Info.plist.
10. Prioridade P0: accent adaptativo para o modo escuro, legibilidade do texto de categoria, correção do lookup de acentos, combinação de acessibilidade nos cards e alvos de toque. Depois refazer as capturas a partir do build que será enviado.

---

## 1. Sistema atual

### 1.1 Paleta (`Sources/Theme.swift`)

| Token | RGB (0 a 1) | Hex | Linha | Uso atual |
|---|---|---|---|---|
| `forest` | 0,07 / 0,21 / 0,17 | #12362B | 5 | Marca, tint global (`ContentView.swift:32`), botão primário, chip ativo, card "Surpreenda-me", logo |
| `forestDeep` | 0,05 / 0,15 / 0,12 | #0D261F | 6 | Só no fim do gradiente de `CategoryArtwork` (`ContentView.swift:1287`) |
| `ipe` | 0,90 / 0,64 / 0,24 | #E6A33D | 7 | Estrelas de nota, ícone do dado, tint de Hamburgueria |
| `ipeSoft` | 0,97 / 0,84 / 0,58 | #F7D694 | 8 | Não usado (0 ocorrências) |
| `terracotta` | 0,79 / 0,42 / 0,29 | #C96B4A | 9 | Eyebrow "BRASÍLIA À MESA", "Limpar", coração, remover, tint de Pizzaria |
| `ink` | 0,10 / 0,10 / 0,08 | #1A1A14 | 10 | Não usado (0 ocorrências) |

Cores adaptativas (claro / escuro), via `UIColor { trait in ... }`:

| Token | Claro | Escuro | Linhas |
|---|---|---|---|
| `canvas` (fundo das telas) | #FAF5EB | #141714 | 12 a 18 |
| `surface` (cards, campos) | #FFFFFF | #212421 | 20 a 26 |
| `softSurface` (chips, painéis) | #F2EDE0 | #292E29 | 28 a 34 |

Cores que não vêm do Theme e influenciam o resultado: `.secondary`, `.primary`, `.quaternary` (bordas), `.white` e `.black` com opacidade (arte e badges), `.regularMaterial` (overlay do mapa).

### 1.2 Categorias (`CuisineStyle`, `Theme.swift:37` a `93`)

- 34 chaves em `map` (linhas 45 a 80), cada uma com um SF Symbol e uma cor (tint).
- 7 cores de fallback, escolhidas por soma dos códigos Unicode do nome (linhas 82 a 92). Qualquer categoria fora do mapa cai aqui.
- O catálogo tem 34 categorias distintas. Hamburgueria (37 lugares), Pizzaria (29) e Brasileira (28) são as maiores.

### 1.3 Tipografia

Não há fonte customizada. Tudo usa a fonte do sistema.

| Papel | Implementação | Linhas |
|---|---|---|
| Título editorial | `.system(.largeTitle / .title, design: .serif, weight: .bold)` | 132, 841 |
| Título de seção | `.system(.title3, design: .serif, weight: .bold)` em Início; `.title3.bold()` (sans) em "Resultados" e "Meu diário" | 179, 246, 265 (serif); 144, 1029 (sans) |
| Título de card | `.headline` / `.subheadline.weight(.bold)` | 212, 1344, 1389 |
| Meta | `.caption`, `.caption2`, `.footnote` | 1346, 1352, 1395, 1070 |
| Fixo (não escala) | `.system(size:)` | 125, 210, 236, 276, 1300, 1416 |

Títulos de navegação misturam padrões: Início usa inline com header próprio (112, 119 a 139); Explorar, Roteiros e Salvos usam título grande (370, 588, 459); fichas e formulários usam inline.

### 1.4 Espaçamentos

- Espaçamentos de pilha mais usados: 12 (12 usos), 10 (9), 8 (8), 6 (5), 14 (4), 4 (4), 16, 20, 24, 28.
- Margem horizontal padrão: `.padding(.horizontal)` (16 pt). Rodapé de tela: `.padding(.bottom, 24)`.
- Seções da Home: `VStack(spacing: 24)` (87) e `28` (177).
- Nenhum token. Todos os valores são literais espalhados pelas views.

### 1.5 Raios e sombras

- Raios usados: 10 (1 uso), 14 (5), 16 (6), 18 (3), 20 (3), 24 (2). São 6 valores para superfícies do mesmo tipo.
- Cápsula para chips e contadores.
- Sombra só no `RestaurantCard` (linha 1363).

### 1.6 Componentes

| Componente | Linhas | Função |
|---|---|---|
| `ContentView` (TabView, alerta) | 11 a 46 | 4 abas, tint global, alerta de recuperação de dados |
| `HomeView` | 50 a 303 | Header, busca, intents, "Surpreenda-me", carrosséis, grade de cozinhas |
| `ExploreView` | 314 a 422 | Busca, chips de região e cozinha, ordenação em menu, lista |
| `FavoritesView` | 432 a 538 | Segmentado Favoritos / Visitados, listas, resumo de visita |
| `DiningRoutesView`, `DiningRouteDetailView` | 542 a 701 | Lista de roteiros, detalhe com reordenação e exclusão |
| `AddRestaurantsSheet`, `RouteNameSheet` | 703 a 810 | Seleção múltipla e nome do roteiro |
| `RestaurantDetailView` | 814 a 1076 | Ficha: hero, badges, avaliação, ações, diário, proveniência |
| `RoutePickerSheet`, `VisitEditorSheet` | 1078 a 1184 | Escolha de roteiro e registro de visita |
| `RestaurantMapSheet` | 1192 a 1266 | MapKit com 1 pin, busca via `MKLocalSearch` |
| `PressScaleStyle`, `CategoryArtwork`, `RestaurantArtwork` | 1270 a 1332 | Estilo de botão e arte (gradiente ou foto) |
| `RestaurantCard`, `HeroCard` | 1334 a 1405 | Card de lista e card de carrossel |
| `FavoriteButton`, `SearchBar`, `OptionPicker` | 1407 a 1485 | Utilitários |

### 1.7 Pontos fortes a preservar

- Paleta quente e coesa (creme, verde-floresta, terracota) com identidade própria. O serif de título dá tom editorial.
- CTA principal da ficha com 54 pt de altura (linhas 947 e 1000).
- Feedback tátil e de confirmação: `sensoryFeedback` (33, 884, 1422), confirmação para excluir visita (885 a 887), alerta de recuperação de dados corrompidos (34 a 44).
- Estados vazios com `ContentUnavailableView` e CTA nos roteiros (551 a 561, 1089 a 1096).
- Labels em ações de ícone importantes: remover do roteiro (643), mais opções (678), favorito (872), excluir anotação (1052), favorito de card (1423).
- Modelo de dados local com preservação de dados ilegíveis (`DiningExperienceStore`), o que combina com a proposta offline.

---

## 2. Problemas encontrados

Severidade:
- **Alta**: impede ou degrada muito uma tarefa ou leitura para parte dos usuários (texto ilegível, ação sem nome, arte que descaracteriza o catálogo) ou afeta a loja.
- **Média**: viola uma diretriz (WCAG AA, HIG de 44 pt) ou gera inconsistência perceptível, sem bloquear a tarefa.
- **Baixa**: polimento, manutenção ou preventivo.

### 2.1 Contraste (WCAG AA), modo claro

| ID | Sev. | Onde | Referência | Medição / problema | Correção sugerida |
|---|---|---|---|---|---|
| CT-01 | Alta | Nome da categoria no card e no badge da ficha | `ContentView.swift:1346`; badge `:920` a `:921` | Texto na cor do tint sobre branco. 129 de 240 restaurantes ficam abaixo de 4,5:1: Hamburgueria 2,17:1 (37 lugares), Pizzaria 3,69:1 (29), Cafeteria 3,50:1 (16), Doces 3,18:1 (10), Gelateria/Sorveteria 2,62:1 (14). O badge sobre tint de 15% é pior: ipe 1,95:1 | Separar cor de identidade e cor de texto. Texto em `textPrimary` ou `textSecondary`, com ponto ou ícone na cor da categoria. Alternativa: gerar `categoryText(for:)` escurecendo o tint até 4,5:1 |
| CT-02 | Média | Textos secundários: subtítulos, endereços, contagens, proveniência | `:137`, `:247`, `:344`, `:723`, `:939`, `:1069` (`.foregroundStyle(.secondary)`) | `.secondary` é cor semitransparente do sistema. Estimado em 3,3 a 3,4:1 sobre canvas e branco. É a maior parte do texto de apoio | Criar `Theme.textSecondary` explícita. Candidato #5E5E64: 5,93:1 sobre canvas claro, 6,44:1 sobre branco, 5,51:1 sobre softSurface (calculado) |
| CT-03 | Média | Ação "Limpar" | Home `:154` a `:161`; chip de Explorar `:401` a `:407` | Terracota sobre canvas: 3,39:1. No chip, sobre fundo de 14%: 2,91:1. Fonte semibold de 15 pt não conta como texto grande | `Theme.terracottaText`. #B5543B dá 4,50:1 sobre canvas claro (no limite; preferir tom mais escuro para folga) |
| CT-04 | Média | Estrelas e ícones de nota | `:530`, `:926`, `:1045`, `:1352`, `:1393` | `ipe` sobre branco: 2,17:1 (2,00:1 sobre canvas). Não atende 3:1 para elementos gráficos (WCAG 1.4.11). Mitigado porque a nota também aparece em texto | Manter a estrela, mas garantir a nota em texto escuro. Se quiser contraste de ícone, usar âmbar mais escuro |
| CT-05 | Baixa | Ícone branco e badge sobre a arte | `CategoryArtwork` `:1301`; badge do hero `:908` (preto 25%) e `:1385` (preto 28%) | Ícone branco sobre ipe: 2,17:1. Badge branco sobre ipe com preto 28%: 4,03:1. Afeta Hamburgueria, Creperia e Sorveteria | Escurecer o gradiente em tints claros, ou usar símbolo em `forest` nesses casos. Badge com fundo mais opaco |

Itens que passam: `forest` com branco (13,29:1); subtítulo branco 80% sobre forest no "Surpreenda-me" (9,06:1); texto `primary` sobre canvas.

### 2.2 Modo escuro

| ID | Sev. | Onde | Referência | Medição / problema | Correção sugerida |
|---|---|---|---|---|---|
| DM-01 | Alta | `Theme.forest` usado como texto e ícone, e tint de botões `.bordered` | `:968` a `:969` (Ligar), `:982` a `:983` (Ver ficha), `:1021` a `:1022` (copiar), `:1001` (texto de `quickActionButton`), `:730` (ícone de adicionar), `:1111` (plus e check no RoutePicker), `:1476` (checkmark do OptionPicker) | forest sobre canvas escuro: ~1,4:1. Sobre softSurface escuro: ~1,0:1. Texto de "Registrar visita", "Ver mapa", "Copiar telefone" fica quase invisível. O texto de um `.bordered` com tint assume a cor do tint | Criar `Theme.accent` adaptativo: claro #12362B; escuro candidato #9ED9BC (11,27:1 sobre canvas escuro, 9,79:1 sobre surface escuro, calculado). Trocar `forest` por `accent` em texto, ícone e tint. Manter `forest` só como fundo com texto branco |
| DM-02 | Média | Cards e campo de busca no escuro | `RestaurantCard` `:1361` a `:1363`; `HeroCard` `:1402` a `:1403`; `SearchBar` `:1448` a `:1449` | surface escuro vs canvas escuro: 1,15:1. A separação depende só da borda `.quaternary` | Borda explícita `Theme.stroke`. Considerar superfície elevada mais clara no escuro |
| DM-03 | Média | Botões primários preenchidos com forest | `:949` a `:950`, `:558` a `:559`, `:1094` a `:1095`, `:1228` a `:1229` | Fronteira do botão ~1,4:1 contra o canvas escuro. O botão parece afundar | `accent` adaptativo para o fundo. No escuro, fundo claro com texto escuro |
| DM-04 | Baixa | Ausência de captura de teste | `store-kit/screenshots/` | Nenhuma captura em modo escuro nem em tamanho de texto de acessibilidade | Teste de UI com `-ui-test-appearance dark` (hook DEBUG do app) e `-UIPreferredContentSizeCategoryName` (ver seção 5) |

### 2.3 Dynamic Type

| ID | Sev. | Onde | Referência | Problema | Correção sugerida |
|---|---|---|---|---|---|
| DT-01 | Média | Ícones e coração com tamanho fixo | `:125`, `:210`, `:236`, `:276`, `:1416` (`.system(size:)`); `FavoriteButton` 40×60 com glifo de 18 pt | Não escalam. O coração é controle interativo e fica pequeno em tamanhos grandes | `@ScaledMetric` ou estilos de texto (`.title3`). Ícones decorativos com `imageScale` |
| DT-02 | Média | Texto truncado ou encolhido em vez de quebrar | `quickActionButton` `:998` a `:999` (`lineLimit(1)` e `minimumScaleFactor(0.85)`); `HeroCard` com largura fixa de 180 pt `:1375`, `:1378`, `:1400`; categoria em `lineLimit(1)` `:277` | Em tamanhos grandes o texto é encolhido abaixo do tamanho escolhido ou cortado | Layout vertical (ícone sobre texto) quando `@Environment(\.dynamicTypeSize) >= .accessibility1`. Remover `minimumScaleFactor`. Largura do hero com `containerRelativeFrame` |
| DT-03 | Média | Linhas horizontais sem quebra | `ratingRow` `:925` a `:932` (com "Duo Gourmet" à direita); `visitSummary` `:526` a `:532` (5 itens em uma linha); `RestaurantCard` `:1345` a `:1349`; `visitHistory` `:1040` a `:1044` | Itens se sobrepõem ou ficam apertados em tamanhos grandes | `ViewThatFits`, ou `VStack` nos tamanhos grandes |
| DT-04 | Baixa | Alturas fixas em áreas de texto | Hero `:897`, `:902` (220 pt); tiles `:234` (56), `:275` (64); foto `:1375` (110) | Aceitável para mídia. Tiles com texto não crescem | `minHeight` nos tiles com texto |

### 2.4 Acessibilidade e VoiceOver

| ID | Sev. | Onde | Referência | Problema | Correção sugerida |
|---|---|---|---|---|---|
| AC-01 | Alta | Cards de restaurante em todas as listas | `RestaurantCard` `:1341` a `:1359`; `HeroCard` `:1372` a `:1401`; usos em `:253`, `:355`, `:480`, `:508`, `:632` | Não há `accessibilityElement(children: .combine)` no arquivo (grep = 0). Cada linha é lida como nome, categoria, "·", bairro, estrela, nota e contagem, em elementos separados | `.accessibilityElement(children: .combine)` e um `accessibilityLabel` com o resumo: "Berry's Iced Food, Sorveteria, Águas Claras, nota 5,0 de 591 avaliações" |
| AC-02 | Alta | Botão de adicionar na lista de seleção | `AddRestaurantsSheet` `:726` a `:737` | O botão tem só imagem. `accessibilityValue` diz "Selecionado" ou "Adicionar", mas não diz qual restaurante | `.accessibilityLabel("Adicionar \(restaurant.name)")`, mantendo o value |
| AC-03 | Média | Ícones decorativos anunciados | `:218` (chevron), `:209` (dado), `:235`, `:275`, `:527`, `:938`, `:1068`, `:1352`, `:1393`, `:1434` (lupa) | Nenhum `accessibilityHidden` (grep = 0). SF Symbols podem ser lidos pelo nome | `.accessibilityHidden(true)` em imagens decorativas. Resolve junto com AC-01 |
| AC-04 | Média | Botão "limpar busca" | `SearchBar` `:1442` a `:1445` | Ícone `xmark.circle.fill` sem label, alvo de ~20 pt | `.accessibilityLabel("Limpar busca")` e frame de 44 pt |
| AC-05 | Média | Estado selecionado só visual | `FavoriteButton` `:1412` a `:1423` (label muda, sem trait); `OptionPicker` `:1469` a `:1478` (checkmark); `RoutePickerSheet` `:1110` a `:1114` (linha desabilitada sem explicação) | VoiceOver não informa que está selecionado, favorito ou já adicionado | `.accessibilityAddTraits(.isSelected)` e `.accessibilityValue("Adicionado")` |
| AC-06 | Média | Confirmação de cópia não é anunciada | `copyButton` `:1009` a `:1023` (label muda por 2 s) | VoiceOver não ouve "Telefone copiado" | `AccessibilityNotification.Announcement("Telefone copiado").post()` (iOS 17) |
| AC-07 | Baixa | Redução de movimento ignorada | `PressScaleStyle` `:1270` a `:1275`; animações `:101`, `:107`, `:155`, `:288`, `:372` a `:374` | Não consulta `accessibilityReduceMotion` | `@Environment(\.accessibilityReduceMotion)` |
| AC-08 | Baixa | Rótulo com jargão | Título "Mapa interno" `:1238` | Termo técnico | "Localização" |
| AC-09 | Baixa | Contagem sem unidade | `cuisineGrid` `:278`: `Text("\(item.count)")` | VoiceOver lê "Pizzaria, 29" | "29 lugares" |

### 2.5 Alvos de toque (mínimo de 44 pt)

| ID | Sev. | Onde | Referência | Medição / problema | Correção sugerida |
|---|---|---|---|---|---|
| TT-01 | Alta | Remover do roteiro e excluir visita (ações destrutivas) | `:636` a `:642` (`minus.circle.fill`, sem frame); `:1046` a `:1051` (lixeira, sem frame) | Alvo de ~24 pt. O primeiro fica ao lado de um `NavigationLink` | `.frame(width: 44, height: 44).contentShape(Rectangle())` |
| TT-02 | Média | Favorito em todos os cards | `FavoriteButton` `:1418` (frame 40×60) | Largura de 40 pt. Aparece em cerca de 240 linhas (Início, Explorar, Salvos) | Frame de 44×44 com `contentShape` |
| TT-03 | Média | Chips de filtro e "Limpar" | Chip `:416` (padding 8 + caption, ~32 pt de altura); "Limpar" `:154` a `:160` (texto solto) | Altura ~32 pt | `minHeight: 44` e `contentShape` |
| TT-04 | Média | Botões `.bordered` de contato | `:966` (padding 8), `:980` (padding 8), `:1019` (padding 6) | Altura efetiva não verificada. Com padding de 6 a 8 pt pode ficar abaixo de 44 | `.controlSize(.large)` ou `minHeight: 44`. Medir no simulador |

Itens que passam: CTA principal de 54 pt (`:947`, `:1000`); botão de adicionar 44×56 (`:731`); intent chips de 56 pt (`:234`); tiles de cozinha de 64 pt (`:275`).

### 2.6 Consistência entre telas

| ID | Sev. | Onde | Referência | Problema | Correção sugerida |
|---|---|---|---|---|---|
| CS-01 | Média | Bug: lookup de categoria com acento | `CuisineStyle.identity` `:40` a `:42` desacentua a chave, mas as chaves do dicionário têm acento: "saudável" `:65`, "açaí" `:66`, "mediterrânea" `:69`, "contemporânea" `:73`, "árabe" `:77` | Nunca batem, então caem no fallback: ícone de garfo e faca e cor por hash. Afeta 24 restaurantes (Açaí 10, Contemporânea 9, Saudável 3, Árabe 1, Mediterrânea 1). Contemporânea cai na cor ipe. Visível no chip "Saudável" da captura do iPad | Normalizar as chaves do dicionário na inicialização (`fold(key)`). Teste unitário garantindo que todas as categorias do catálogo têm ícone próprio |
| CS-02 | Média | Duas cores de fundo para listas | `.listStyle(.insetGrouped)` `:584`, `:653` (fundo cinza do sistema). Demais telas usam `.background(Theme.canvas)` em `:103`, `:368`, `:458`, `:587`, `:859` (creme) | Roteiros aparece cinza, o resto aparece creme (captura 06). Em Roteiros, o card branco fica dentro de uma seção branca: card dentro de card, com borda dupla | `.scrollContentBackground(.hidden)` e canvas em todas as listas. Ou remover o card interno em listas e usar só texto e separadores |
| CS-03 | Média | Três padrões de cabeçalho | Início: header próprio e título inline `:112`, `:119` a `:139`. Explorar, Roteiros e Salvos: título grande `:370`, `:588`, `:459`. Detalhes: inline `:661`, `:861` | Mesma função, padrões diferentes | Um padrão para as quatro abas (título grande) e outro para detalhes (inline) |
| CS-04 | Média | Duas buscas e dois estados de filtro | Início usa `SearchBar` com `@State query` local (`:54`, `:89`). Explorar usa `SearchBar` ligado a `catalog.query` (`:338`), que persiste entre abas. Sheets usam `.searchable` nativo (`:744`, `:1482`) | Busca de Início ignora região e cozinha. Estado muda conforme a aba | Um componente de busca (preferir `.searchable` nativo) e um estado de filtros único (struct `ExploreFilters`) |
| CS-05 | Média | Favorito com aparências diferentes | `FavoriteButton`: inativo em `.secondary`, ativo em terracota (`:1415` a `:1417`). Botão da ficha: sempre terracota (`:869` a `:870`) | Mesmo conceito, dois visuais | Inativo em `textSecondary`, ativo em terracota, nos dois lugares |
| CS-06 | Média | Hierarquia de botões na ficha | "Adicionar a um roteiro" prominent (`:945` a `:951`); "Ligar" bordered em forest (`:963` a `:969`); "Ver ficha online" bordered (`:977` a `:983`); quick actions tintados (`:954` a `:960`, `:989` a `:1007`); copiar bordered (`:972`, `:975`) | Na captura 03, "Ligar" tem o mesmo peso visual do CTA principal. São cinco estilos de botão | Um primário (roteiro). Secundários agrupados (Ligar, Ver mapa). Terciários em lista (copiar, ficha online) |
| CS-07 | Média | Dica de reordenação enganosa | `:650` ("arraste para reordenar"); `.onMove` `:648`; `EditButton` `:663` | Em `List` do SwiftUI, a alça de reordenação só aparece no modo Editar. A captura 06 mostra a dica sem alças e com o botão "Editar" | Trocar o texto por "Toque em Editar para reordenar", ou mostrar a dica só quando houver 2 ou mais lugares |
| CS-08 | Média | Avaliações em três formatos | HeroCard "· 5,4 mil" `:1395`; RestaurantCard "(591)" `:1354`; ficha "591 avaliações" `:928`; grade de cozinhas `:278` | Mesma métrica com formatos diferentes | Um helper único. Nos cards: "4,8 · 5,4 mil avaliações" ou "(5,4 mil)" em lista compacta, sempre com o mesmo formato |
| CS-09 | Baixa | Raios e espaçamentos sem tokens | Seções 1.4 e 1.5 | Seis raios e dezenas de valores literais | Tokens (seção 3.5) |
| CS-10 | Baixa | Código morto | `Theme.ink` (`Theme.swift:10`) e `Theme.ipeSoft` (`:8`) sem uso. `showFavorite` (`:1336`) passado em 6 lugares e nunca lido | Ruído, e o parâmetro engana quem lê | Remover ou usar |
| CS-11 | Alta | Capturas de loja não refletem o código atual | `store-kit/screenshots/iphone/04`, `05`, `06` e `ipad/01` | Capturas commitadas em 17/10/2026. `ContentView.swift` alterado em 15/12/2026 ("Polish navigation and prepare 2.0.0"). Listas das capturas mostram tiles pastel com ícone pequeno, mas o código gera gradiente (`:1311` a `:1332`). A ficha mostra "Ver mapa no app", mas o código diz "Ver mapa" (`:957`) | Refazer as capturas a partir do build que será enviado, pelo pipeline de CI. Conferir antes de submeter |
| CS-12 | Baixa | Critério de ordenação invisível | Menu de ordenação em `:375` a `:385` | O critério ativo ("Melhores", "A–Z") só aparece dentro do menu | Mostrar no contador: "240 lugares · Melhores" |

### 2.7 Estados vazios, erro e carregamento

| ID | Sev. | Onde | Referência | Problema | Correção sugerida |
|---|---|---|---|---|---|
| ES-01 | Média | Estados vazios sem saída | Salvos vazio `:468` a `:473` e Visitados vazio `:496` a `:501` (sem botão). Roteiro vazio `:621` a `:622` (só na toolbar) | Usuário não sabe o próximo passo | `EmptyStateView` com CTA: "Explorar restaurantes" (troca de aba) e "Adicionar lugares" |
| ES-02 | Média | Busca sem resultado nas sheets | `AddRestaurantsSheet` `:717` a `:739` (lista vazia sem mensagem). `OptionPicker` `:1468` | Tela em branco | `ContentUnavailableView.search(text:)` |
| ES-03 | Média | Mapa e modo offline | `RestaurantMapSheet` `:1250` a `:1264`; mensagem `:1257` | O app é offline, mas a busca de ponto e os tiles do MapKit dependem de rede. Sem rede, a mensagem culpa o local ("Não encontramos um ponto exato") | Detectar falha de rede e mostrar "Sem internet: o mapa precisa de conexão." com o endereço copiável e "Abrir no Mapas" |
| ES-04 | Média | Exclusão sem confirmação em listas | Roteiros: `onDelete` `:578` a `:582`, sem confirmação (a ficha confirma em `:692` a `:699`). Remoção de lugar do roteiro `:636` a `:637` | Perda de dados por swipe ou toque | `confirmationDialog` ou "Desfazer" em toast |
| ES-05 | Baixa | Carregamento não tratado | `RestaurantCatalog` `:18`, `:27` a `:29` (carrega de forma síncrona no init, então `.loading` nunca aparece). Loader do mapa é só texto `:1203` | Sem impacto hoje. Bloqueia evolução, como um catálogo remoto | Tratar `.loading` com `ProgressView` ou skeleton. `ProgressView` no mapa |
| ES-06 | Baixa | Erro sem ação | "Catálogo indisponível" `:92`, `:347` | Beco sem saída | Botão "Tentar de novo" |

Itens que passam: alerta de recuperação de dados (`:34` a `:44`); confirmação de exclusão de visita (`:885` a `:887`).

### 2.8 Arte nativa por categoria (239 de 240 sem foto)

| ID | Sev. | Onde | Referência | Problema | Correção sugerida |
|---|---|---|---|---|---|
| AR-01 | Alta | Catálogo quase todo com arte genérica | `CategoryArtwork` `:1278` a `:1309`; `RestaurantArtwork` `:1311` a `:1332`; `HeroCard` `:1374` a `:1379` | Só 1 foto (`duogourmet-verona-ristorante`). Cada categoria tem um símbolo e um gradiente. Hamburgueria (37) e Pizzaria (29) se repetem muito, e todos os "garfo e faca" (Italiana, Brasileira, Peruana) são iguais. A lista parece um catálogo de placeholders | (a) Monograma com iniciais na cor da categoria, em listas. (b) Ilustrações vetoriais por família de cozinha (cerca de 12) no Asset Catalog. (c) Símbolos específicos onde existem (hambúrguer, taça, cerveja). (d) Manter foto quando houver licença (`PHOTO_RIGHTS.md`) |
| AR-02 | Média | Gradiente lamacento | `:1286` a `:1290`: `[tint, tint.opacity(0.82), Theme.forestDeep]` | Na captura 03 (Sorveteria), o gradiente vai de salmão a marrom e a verde escuro. A mistura gera tons sujos | Gradiente tone-on-tone (tint para tint escurecido em HSB). Testar contraste do símbolo (CT-05) |
| AR-03 | Média | Arte pequena e repetitiva em lista | `RestaurantArtwork` de 60 pt com ícone de 24 pt (`:1324`). `HeroCard` de 180×110 com ícone de 40 pt (`:1377`) | Em lista, a arte genérica pesa mais que o nome | Monograma de 56 pt em lista. Arte com nome sobreposto no carrossel |

### 2.9 iPad e layout adaptativo

| ID | Sev. | Onde | Referência | Problema | Correção sugerida |
|---|---|---|---|---|---|
| IP-01 | Média | Nenhum layout para largura regular | `project.yml:9` (`TARGETED_DEVICE_FAMILY "1,2"`). Zero usos de `horizontalSizeClass`. Listas `:351` a `:362`, `:476` a `:485`, `:563` a `:584`, `:624` a `:652`; ficha `:831` a `:858`; carrosséis `:249` a `:259` | Captura ipad/04: linhas de Explorar com ~1.500 pt, texto longo e coração distante. Captura ipad/01: cards de "Boas apostas" com alturas diferentes (HeroCard sem altura fixa, `:1372` a `:1404`). Grade de cozinhas para na metade (`:266`) | `frame(maxWidth: 720)` centralizado, ou `containerRelativeFrame`. `LazyVGrid(.adaptive)` nas listas. Ficha em duas colunas em largura regular (hero e info de um lado, ações do outro). Cards com altura igual (`frame(maxHeight: .infinity, alignment: .top)`) |
| IP-02 | Baixa | Paisagem permitida no iPhone sem teste | `Info.plist` (`UISupportedInterfaceOrientations`) | Hero de 220 pt e a tab bar comprimem a tela | Testar. Se não houver suporte, limitar a retrato no iPhone |

---

## 3. Proposta para novas funcionalidades

### 3.0 Pré-requisitos (dados, permissão e privacidade)

- **Coordenadas.** `catalog.json` não tem latitude nem longitude (0 de 240). Mapa geral e distância dependem disso. Ação: geocodificar os 240 endereços uma vez, com revisão manual, e gravar `latitude` e `longitude` no catálogo. Adicionar os campos opcionais em `RestaurantModels.swift`. Como fallback, usar o centro do bairro (26 bairros) e rotular como "distância aproximada".
- **Permissão.** O `Info.plist` não tem `NSLocationWhenInUseUsageDescription` (verificado nas chaves). Adicionar a string em pt-BR. A localização fica no aparelho, então declarar no `PrivacyInfo.xcprivacy` e no rótulo de privacidade da App Store como não coletada (confirmar a regra vigente). Atualizar `PRIVACY_POLICY.md`.
- **Clusterização.** O `Map` do SwiftUI na versão mínima iOS 17 não oferece clusterização. Opções: `MKMapView` via `UIViewRepresentable` com `clusteringIdentifier`, ou agrupamento próprio por grade a cada mudança de zoom.

### 3.1 Mapa geral com pins e clusters

Entrada: segmentado "Lista | Mapa" dentro de Explorar. Não criar uma quinta aba.

```
+----------------------------------------------+
| Explorar                          [Ordenar]  |
| [ Lista | Mapa ]                              |
| [ Buscar lugar, cozinha ou região        ]   |
| (Região) (Cozinha) (Nota 4,5+) (Telefone)    |
+----------------------------------------------+
|                                              |
|         (37)                  (12)           |
|    (P)                 (H)                   |
|          (C)      (S)              (P)       |
|                                              |
|                              (o) voce        |
|                                              |
|  +------------------------------------------+|
|  | [ic] Berry's Iced Food                   ||
|  |      Sorveteria · Águas Claras · 5,0     ||
|  |      1,2 km                  [Ficha >]   ||
|  +------------------------------------------+|
+----------------------------------------------+
Legenda: (P) pin da categoria, 36 pt
         (37) cluster com contagem
         [ic] arte do card, 40 pt
```

- Pin: círculo de 36 pt com símbolo da categoria, borda branca e cor com contraste de 3:1 sobre o mapa. Cada pin tem label ("Berry's Iced Food, Sorveteria").
- Cluster: número e a palavra "lugares" no label. Toque aproxima o zoom.
- Toque no pin abre um card compacto (`MapRestaurantCard`), que leva à ficha.
- Respeita os filtros atuais. Botão "Centralizar em mim" aparece só com permissão.
- Acessibilidade: o mapa não é a alternativa de VoiceOver. A lista continua completa e um atalho "Ver como lista" deve estar sempre visível.
- Componentes: `MapPin`, `ClusterBadge`, `MapRestaurantCard`, `RestaurantMapView` (UIViewRepresentable).

### 3.2 "Perto de mim" com distância nos cards

Entrada: seção nova no topo de Início, antes de "Boas apostas", e ordenação "Mais perto" em Explorar.

```
+--------------------------------------------+
| BRASÍLIA À MESA                            |
| Qual é a sua fome hoje?                    |
| [ Buscar lugar, cozinha ou região       ]  |
|                                            |
| Perto de você                 Ver todos >  |
| +----------+ +----------+ +----------+     |
| |  [arte]  | |  [arte]  | |  [arte]  |  >  |
| | 350 m    | | 1,2 km   | | 2,8 km   |     |
| | Nome     | | Nome     | | Nome     |     |
| +----------+ +----------+ +----------+     |
|                                            |
| Lista com distância:                       |
| [ic] Berry's Iced Food (Águas Claras)      |
|      Sorveteria · Águas Claras             |
|      5,0 (591)                  1,2 km     |
+--------------------------------------------+
```

- Distância calculada no aparelho com `CLLocation.distance(from:)`. Formato pt-BR: "350 m" abaixo de 1 km, "1,2 km" acima.
- Sem permissão: seção vira "Ative a localização para ver o que está perto" com botão para Ajustes (`UIApplication.openSettingsURLString`). Em Explorar, "Mais perto" fica desabilitado com explicação.
- Ordenação por distância com desempate pela nota.
- Acessibilidade: a distância entra no label do card ("a 1,2 quilômetro").
- Funciona offline, pois o GPS não depende de rede.

### 3.3 Filtros extras e ordenação

Substitui os dois chips atuais e o menu de ordenação por uma barra de chips e uma sheet.

```
Barra de chips (Explorar):
(Região: Asa Sul) (Cozinha) (Nota 4,5+) (Tel.) >

Sheet de filtros:
+--------------------------------------------+
|  Cancelar        Filtros          Limpar   |
|--------------------------------------------|
|  REGIÃO                                    |
|    Asa Sul                            (v)  |
|  COZINHA                                   |
|    Pizzaria                           (v)  |
|  NOTA MÍNIMA                               |
|    [ Qualquer ] [ 4,0+ ] [ 4,5+ ] [ 4,8+ ] |
|  Somente com telefone           ( o--- )   |
|  ORDENAR POR                               |
|    (o) Melhores   ( ) Mais avaliados       |
|    ( ) A–Z        ( ) Mais perto           |
|--------------------------------------------|
|          [ Mostrar 37 lugares ]           |
+--------------------------------------------+
```

- Dados: nota em 235 de 240 restaurantes. Com filtro de nota, os 5 sem nota somem, e a UI deve dizer isso ("5 lugares sem nota ficam ocultos"). Telefone em 208 de 240 (87%).
- Estado único: struct `ExploreFilters` (busca, região, cozinha, nota mínima, telefone, ordenação). Início e Explorar usam o mesmo estado.
- Contador do botão "Mostrar N lugares" recalcula em tempo real com `RestaurantCatalog.filter`.
- Ordenação "Mais perto" aparece só com permissão.

### 3.4 Estatísticas do diário

Entrada: terceiro segmento "Diário" dentro de Salvos.

```
+--------------------------------------------+
| Salvos                                     |
| [Favoritos | Visitados | Diário]           |
|--------------------------------------------|
|  +--------+ +--------+ +--------+          |
|  |   12   | |    9   | | 4,2 ★  |          |
|  | visitas| | lugares| | sua    |          |
|  |        | | distin.| | média  |          |
|  +--------+ +--------+ +--------+          |
|                                            |
|  Visitas por mês                           |
|   3 |        #                             |
|   2 |   #    #  #                          |
|   1 | #  #   #  #  #                       |
|     +-----------------                     |
|      jan fev mar abr mai                   |
|                                            |
|  Cozinha mais visitada: Pizzaria (4)       |
|  Bairro mais visitado: Asa Sul (5)         |
|  Você já conhece 9 de 240 lugares (4%)     |
+--------------------------------------------+
```

- Dados já existentes: `DiningVisit` (data, nota pessoal, observação, restaurante) e `DiningRoute`. Cruzar com o catálogo para categoria e bairro. Não há campo de preço ou acompanhantes; não adicionar sem novo campo.
- Gráfico com Swift Charts (`BarMark`, iOS 16+). Dar descrição acessível com `accessibilityChartDescriptor` e também uma lista equivalente.
- Estado vazio: "Registrar primeira visita" como CTA.
- Tudo local, sem envio, o que combina com a política de privacidade atual.

### 3.5 Tokens e componentes novos

Cores (com contraste medido):

| Token | Claro | Escuro | Uso | Contraste |
|---|---|---|---|---|
| `Theme.accent` | #12362B | #9ED9BC | Texto, ícone e tint de ação | 13,29:1 sobre branco; 11,27:1 sobre canvas escuro |
| `Theme.terracottaText` | #B5543B (tom mais escuro para folga) | a definir (≥ 4,5:1) | "Limpar", ações de texto | 4,50:1 sobre canvas claro (limite) |
| `Theme.textSecondary` | #5E5E64 | a definir (≥ 4,5:1) | Subtítulos, endereços, contagens | 5,93:1 sobre canvas claro |
| `Theme.rating` | `ipe` (#E6A33D) | `ipe` | Estrela (gráfico, sempre com número em texto) | 2,00:1, aceito só como redundância |
| `Theme.stroke` | preto 8% | branco 14% | Bordas de card e campo | substitui `.quaternary` |
| `Theme.elevated` | = surface | #2A2E2A (a validar) | Superfície elevada no escuro | hoje surface vs canvas é 1,15:1 |
| `Theme.categoryText(for:)` | derivado | derivado | Texto da categoria | ≥ 4,5:1 sobre surface, por construção |

Espaçamento, raio e layout:

| Token | Valores |
|---|---|
| `Space` | 4, 8, 12, 16, 20, 24, 32. Margem de tela 16 (iPhone) e 20 (iPad) |
| `Radius` | sm 10, md 14, lg 18, xl 24. Cápsula para chips |
| `Font` | `pageTitle` (largeTitle serif), `sectionTitle` (title3 serif bold), `cardTitle` (headline), `meta` (caption) |
| `Layout.minTarget` | 44 pt |
| `Layout.contentMaxWidth` | 720 pt (iPad e largura regular) |
| `Icon` | tamanhos via `@ScaledMetric`, sem `.system(size:)` |

Componentes novos ou refatorados:

| Componente | Substitui ou usa | Onde |
|---|---|---|
| `RestaurantRow` | unifica `RestaurantCard` e `HeroCard` (`:1334`, `:1367`) | Início, Explorar, Salvos, Roteiros |
| `RatingLabel` | padroniza nota e contagem (CS-08) | cards, ficha, diário |
| `CategoryTag` | badge com texto legível (CT-01) | cards, ficha |
| `DistanceLabel` | "350 m" / "1,2 km" | Perto de mim, Explorar |
| `Monogram` | arte de lista (AR-01a) | listas, sheets |
| `EmptyStateView` | `ContentUnavailableView` com CTA (ES-01) | Salvos, Roteiros, sheets |
| `SectionHeader` | título de seção padronizado (CS-03) | Início, Diário |
| `FilterChip`, `FilterSheet` | substitui `chip` de Explorar e menu de ordenação | Explorar, Início |
| `IconButton44` | wrapper com alvo de 44 pt (TT-01 a TT-03) | favorito, remover, lixeira, limpar |
| `PrimaryButtonStyle`, `SecondaryButtonStyle` | hierarquia da ficha (CS-06) | ficha, sheets |
| `SelectableRow` | estado com `.isSelected` (AC-05) | RoutePicker, OptionPicker |
| `MapPin`, `ClusterBadge`, `MapRestaurantCard` | mapa geral (3.1) | Explorar, modo mapa |
| `StatTile` | números do diário (3.4) | Diário |
| `ArtworkView` | arte por categoria, com gradiente tone-on-tone (AR-02) | cards, carrossel, ficha |

Organização: mover os componentes privados de `ContentView.swift` para `Sources/Components/` e as telas para `Sources/Screens/`. Hoje há 24 tipos `private` no mesmo arquivo.

---

## 4. Backlog priorizado

Esforço (ordem de grandeza, sem compilar): **P** = até 1 dia; **M** = 2 a 4 dias; **G** = mais de 1 semana.

| ID | Prioridade | Item | Resolve | Esforço |
|---|---|---|---|---|
| B-01 | P0 | `Theme.accent` adaptativo e troca de `forest` em texto, ícone e tint | DM-01, DM-03 | P |
| B-02 | P0 | Texto de categoria legível (ponto ou ícone colorido, ou `categoryText`) | CT-01, CT-05 | P |
| B-03 | P0 | Corrigir lookup de categoria com acento e teste unitário | CS-01 | P |
| B-04 | P0 | Refazer capturas de loja a partir do build que será enviado | CS-11 | P |
| B-05 | P0 | Combinar cards, ocultar decorativos e nomear o botão de adicionar | AC-01, AC-02, AC-03 | M |
| B-06 | P0 | Alvos de 44 pt em ações destrutivas e no favorito | TT-01, TT-02 | P |
| B-07 | P1 | Tokens de texto secundário e terracota com contraste AA | CT-02, CT-03, CT-04 | P |
| B-08 | P1 | Dynamic Type nos botões, cards e linhas de metadados | DT-01, DT-02, DT-03 | M |
| B-09 | P1 | Estados vazios com CTA, busca vazia nas sheets e confirmação na exclusão de roteiros | ES-01, ES-02, ES-04 | P |
| B-10 | P1 | Tratamento de falta de rede no mapa | ES-03 | P |
| B-11 | P1 | Unificar fundo de listas, cabeçalhos e busca | CS-02, CS-03, CS-04 | M |
| B-12 | P1 | Hierarquia de botões na ficha e favorito consistente | CS-05, CS-06 | P |
| B-13 | P1 | Corrigir a dica de reordenação e anunciar a cópia | CS-07, AC-06 | P |
| B-14 | P1 | Layout adaptativo para iPad | IP-01 | M |
| B-15 | P1 | Gradiente tone-on-tone e monograma em lista | AR-02, AR-03, AR-01a | M |
| B-16 | P1 | Separar `ContentView` em arquivos e criar os tokens | CS-09, CS-10, seção 3.5 | M |
| B-17 | P1 | Coordenadas no catálogo (geocodificação e revisão dos 240) | pré-requisito 3.0 | M |
| B-18 | P2 | "Perto de mim" com permissão e privacidade | seção 3.2 | M |
| B-19 | P2 | Filtros extras e ordenação em sheet | seção 3.3 | M |
| B-20 | P2 | Estatísticas do diário com Swift Charts | seção 3.4 | M |
| B-21 | P2 | Mapa geral com pins e clusters | seção 3.1 | G |
| B-22 | P2 | Ilustrações vetoriais por família de cozinha | AR-01b, AR-01c | G |
| B-23 | P2 | Edição de visita e estrelas tocáveis (hoje só há excluir; a nota é um Picker de 1 a 5) | `VisitEditorSheet` `:1156` a `:1161` | M |
| B-24 | P2 | Testes de UI em modo escuro e tamanho grande, reduce motion | DM-04, AC-07 | P |
| B-25 | P2 | Estado de carregamento, retry e remoção de código morto | ES-05, ES-06, CS-10, CS-12, IP-02 | P |

---

## 5. Como validar sem Mac

- **CI.** O repositório já tem pipeline no GitHub Actions e `UITests/PhotoVisualReviewUITests.swift`. Adicionar um teste que rode a Home e a ficha com `-ui-test-appearance dark` (hook DEBUG do app, porque o argumento de sistema para modo escuro não funciona no simulador do CI) e com `-UIPreferredContentSizeCategoryName` num tamanho de acessibilidade. Salvar as capturas como artefato.
- **Accessibility Inspector** (Xcode, em qualquer Mac ou Xcode Cloud) para auditar contraste, rótulos e alvos.
- **Teste unitário** para `CuisineStyle` (todas as categorias do catálogo com ícone próprio) e para a função de razão de contraste dos tokens.
- Os itens desta auditoria que dependem de comportamento de runtime (alturas de botões, medição de `.secondary`, layout em iPad) devem ser confirmados no CI ou no simulador antes de virar tarefa.

## Apêndice: números usados

| Métrica | Valor | Fonte |
|---|---|---|
| Restaurantes | 240 | `catalog.json` |
| Com foto | 1 (`duogourmet-verona-ristorante`) | `photo_asset` |
| Com nota | 235 | `rating` |
| Com telefone | 208 (87%) | `phone` |
| Com coordenadas | 0 | campos do JSON |
| Categorias distintas | 34 | `category` |
| Bairros distintos | 26 | `neighborhood` |
| Restaurantes com categoria abaixo de 4,5:1 | 129 (54%) | cálculo sobre tint e branco |
| Restaurantes afetados pelo bug de acento | 24 | cálculo sobre `CuisineStyle` |
| Contraste `forest` no escuro | ~1,4:1 (canvas), ~1,0:1 (softSurface) | fórmula WCAG |
| Contraste `ipe` sobre branco | 2,17:1 | fórmula WCAG |
| Contraste `.secondary` | ~3,3 a 3,4:1 (estimado) | cor do sistema, validar |

Método: luminância relativa WCAG 2.x sobre os valores RGB do Theme e as cores aproximadas do sistema. Os valores de `.secondary` são aproximações, por isso estão marcados como estimados.
