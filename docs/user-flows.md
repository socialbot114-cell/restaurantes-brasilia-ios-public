# Fluxos de usuário: Restaurantes Brasília (2.0.0)

**Escopo:** leitura de `Sources/ContentView.swift`, `Sources/DiningExperienceStore.swift`, `Sources/FavoritesStore.swift`, `Sources/RestaurantCatalog.swift`, `Sources/RestaurantModels.swift`, dos testes em `Tests/` e de `UITests/ExampleAppUITests.swift`. Como contexto, também foram lidos `Resources/Catalog/catalog.json`, `Info.plist`, `project.yml` e `PRIVACY_POLICY.md`.

**Base:** branch `codex/ios-2-0-0`, commit `7f3ce7e`, em 2026-12-24.

**Limite:** o projeto não foi compilado nem executado (máquina Linux, sem Swift). Comportamentos marcados *(inferido)* vêm da leitura do código e precisam de confirmação no simulador ou no aparelho. As referências são `arquivo:linha`, com caminhos relativos à raiz do repositório.

**Convenções:** "toque" é um tap. Digitação e gestos (arrastar, deslizar) são contados à parte. As contagens partem da tela já aberta, salvo indicação. Quando a troca de aba conta, ela aparece explicitamente.

---

## Resumo dos achados principais

- Os fluxos centrais são curtos: busca na Início em 2 toques, "Surpreenda-me" em 1 toque, favoritar em 1 toque.
- **Perda de dados sem volta:** deslizar para excluir um roteiro na lista apaga na hora, sem confirmação nem desfazer (`ContentView.swift:578-582`). A ficha do roteiro, em contraste, pede confirmação (`ContentView.swift:692-699`).
- **Diário sem correção:** não existe editar visita. Só há excluir, e não há exportação de nenhum dado (`DiningExperienceStore.swift:157-160`).
- **Promessa não acionável:** o alerta de recuperação diz que "uma cópia original foi preservada", mas o usuário não tem como acessá-la (`DiningExperienceStore.swift:64`).
- **Favoritos sem proteção:** `FavoritesStore` não tem recuperação de dados corrompidos, backup nem testes (`FavoritesStore.swift:8-10`, `16`).
- **Estado vazio enganoso:** com o catálogo em erro, Salvos e Visitados mostram "Nada salvo ainda" ou "Nenhuma visita registrada" mesmo com dados guardados (`ContentView.swift:496`, `469-474`, `497-502`).
- **Nota padrão de visita em 5 estrelas** (`ContentView.swift:1148`) distorce o diário e qualquer estatística futura.
- **Testes de UI sem isolamento:** `app.launch()` não reseta dados, então roteiros e visitas se acumulam entre execuções (`UITests/ExampleAppUITests.swift:6`, `77`) *(inferido)*.
- **Para "Perto de mim":** falta `NSLocationWhenInUseUsageDescription` em `Info.plist`, e `lat`, `lon` e `geo_precision` precisam entrar em `CodingKeys` (`RestaurantModels.swift:22-33`).

---

## 1. Mapa de navegação

O app tem quatro abas (`ContentView.swift:19-32`). Cada aba tem seu próprio `NavigationStack`. A ficha (`RestaurantDetailView`, `ContentView.swift:814`) é empurrada dentro da pilha da aba de origem.

```mermaid
flowchart TD
  APP["RestaurantesBrasiliaApp (ExampleAppApp.swift:4)"] --> TAB["ContentView: TabView (ContentView.swift:19)"]
  TAB --> INI["Início: HomeView (linha 51)"]
  TAB --> EXP["Explorar: ExploreView (linha 315)"]
  TAB --> ROT["Roteiros: DiningRoutesView (linha 542)"]
  TAB --> SAL["Salvos: FavoritesView (linha 433)"]
  TAB -.-> ALERTA["Alerta: Dados locais preservados (linha 35)"]

  INI -->|"busca, chips, cartões, Surpreenda-me"| FICHA["Ficha: RestaurantDetailView (linha 814)"]
  EXP -->|"cartão"| FICHA
  SAL -->|"Favoritos ou Visitados: cartão"| FICHA
  ROT -->|"linha do roteiro"| RDET["Detalhe do roteiro (linha 606)"]
  RDET -->|"cartão do lugar"| FICHA

  EXP -->|"chip Região"| S_REG["Sheet Região (OptionPicker, linha 1453)"]
  EXP -->|"chip Cozinha"| S_COZ["Sheet Cozinha (OptionPicker)"]
  EXP -->|"ícone Ordenar"| MENU["Menu Ordenar (linha 376)"]
  ROT -->|"+ ou Criar roteiro"| S_NOVO["Sheet nome do roteiro (RouteNameSheet, linha 775)"]
  RDET -->|"+ Adicionar lugares"| S_ADD["Sheet Adicionar lugares (linha 703)"]
  RDET -->|"menu: Renomear"| S_REN["Sheet renomear (RouteNameSheet)"]
  RDET -->|"menu: Excluir"| D_ROT["Diálogo Excluir roteiro (linha 692)"]

  FICHA -->|"Adicionar a um roteiro"| S_PICK["Sheet Adicionar ao roteiro (RoutePickerSheet, linha 1078)"]
  S_PICK -->|"Criar roteiro"| S_NOVO2["Sheet nome, aninhado (linha 1128)"]
  FICHA -->|"Registrar visita"| S_VIS["Sheet Registrar visita (linha 1143)"]
  FICHA -->|"Ver mapa"| S_MAP["Sheet Mapa interno (linha 1192)"]
  FICHA -->|"lixeira em uma visita"| D_VIS["Diálogo Excluir visita (linha 885)"]
  FICHA -->|"Compartilhar"| SHARE["Folha de compartilhamento do iOS (linha 864)"]
  FICHA -->|"Ligar, se houver telefone válido"| TEL["App Telefone via tel: (linha 964)"]
  FICHA -->|"Ver ficha online"| WEB["Safari, sai do app (linha 978)"]
  S_MAP -->|"Traçar rota no Mapas"| MAPS["App Mapas (linha 1221)"]
```

**Sheets e diálogos:**

| Destino | Gatilho | Referência |
|---|---|---|
| Região, Cozinha | Chips da Explorar | `ContentView.swift:387-392`, `1453-1485` |
| Ordenar | Ícone na Explorar | `ContentView.swift:376-386`, `308-313` |
| Novo roteiro | Aba Roteiros (+ ou "Criar roteiro") | `ContentView.swift:597-601`, `775-810` |
| Adicionar lugares | Detalhe do roteiro, botão + | `ContentView.swift:682-686`, `703-773` |
| Renomear roteiro | Detalhe, menu, "Renomear roteiro" | `ContentView.swift:687-691` |
| Excluir roteiro | Detalhe, menu, "Excluir roteiro" | `ContentView.swift:692-699` |
| Adicionar ao roteiro | Ficha, "Adicionar a um roteiro" | `ContentView.swift:878-880`, `1078-1141` |
| Registrar visita | Ficha, "Registrar visita" | `ContentView.swift:875-877`, `1143-1184` |
| Mapa interno | Ficha, "Ver mapa" | `ContentView.swift:881-883`, `1192-1266` |
| Excluir visita | Ficha, lixeira ao lado da visita | `ContentView.swift:885-887` |
| Alerta de recuperação | Abertura do app, se houver dados corrompidos | `ContentView.swift:35-45` |

---

## 2. Fluxos principais

### 2.1 Descobrir restaurante por busca

**Passos (Início):**
1. Toque no campo "Restaurante, categoria ou região" (`ContentView.swift:90`, `1427-1451`). *Toque 1.*
2. Digite. Os resultados aparecem ao vivo, ordenados por qualidade (`ContentView.swift:78-82`). A busca cobre nome, categoria, bairro e endereço (`RestaurantModels.swift:77-79`). Sem resultado, aparece "Nada por aqui" (`ContentView.swift:165-166`).
3. Toque no cartão (`ContentView.swift:296-300`). *Toque 2.* Abre a ficha.

**Contagem:** 2 toques e digitação. Pela Explorar, também 2 toques (`ContentView.swift:339`, `355`), mais 1 para trocar de aba.

```mermaid
flowchart LR
  A["Aba Início aberta"] -->|"toque 1: campo de busca"| B["Digitar texto"]
  B -->|"resultados ao vivo"| C["Lista filtrada por qualidade"]
  B -->|"sem resultado"| N["Nada por aqui"]
  N -->|"Limpar (toque)"| A
  C -->|"toque 2: cartão"| D["Ficha"]
```

**Atritos ligados:** D1 (buscas separadas entre Início e Explorar), D2 (chips somem ao buscar), C4.

### 2.2 Filtrar em Explorar (região, cozinha, ordenação)

**Passos:**
1. Aba Explorar.
2. Toque no chip "Região" (`ContentView.swift:399`). Abre a lista de bairros (`ContentView.swift:1453-1485`). Toque no bairro: aplica e fecha (`ContentView.swift:1470-1471`). *2 toques.*
3. Para cozinha, o chip "Cozinha" (`ContentView.swift:400`) faz o mesmo. *2 toques.* Com os dois filtros, são *4 toques*.
4. Limpar: o botão "Limpar" aparece quando há filtro (`ContentView.swift:401-409`). *1 toque.*
5. Ordenar: menu no canto (`ContentView.swift:376-386`). Opções: Melhores, Mais avaliados, A–Z (`ContentView.swift:308-313`). *2 toques.*

**Observações:** a busca, a região e a cozinha ficam em `RestaurantCatalog` (`RestaurantCatalog.swift:19-21`), então persistem ao trocar de aba. A lista de cozinhas tem 34 opções e a de bairros, 26 (inclui "Distrito Federal" como fallback). As duas listas têm busca interna (`ContentView.swift:1482`), mas são longas.

```mermaid
flowchart LR
  A["Aba Explorar"] -->|"toque 1: chip Região"| R["Sheet Região"]
  R -->|"toque 2: bairro, aplica e fecha"| A
  A -->|"toque 1: chip Cozinha"| K["Sheet Cozinha"]
  K -->|"toque 2: cozinha, aplica e fecha"| A
  A -->|"toque: Limpar"| A
  A -->|"toque 1: ícone Ordenar"| O["Menu Ordenar"]
  O -->|"toque 2: critério"| A
  A -->|"toque: cartão"| F["Ficha"]
```

**Atritos ligados:** F7 (categorias e bairros fragmentados), D1, D2.

### 2.3 "Surpreenda-me"

**Passos:**
1. Aba Início. O botão "Surpreenda-me" aparece logo após os chips, quando há lugares avaliados (`ContentView.swift:191-192`, `203-226`). Pode exigir rolagem.
2. Toque no botão (`ContentView.swift:204-205`). Sorteia um item de `catalog.topRated.prefix(60)` e abre a ficha (`ContentView.swift:114-116`). *1 toque.*
3. Para sortear de novo: Voltar e tocar outra vez. *2 toques.*

**Observações:** o sorteio sai só dos 60 primeiros de 235 lugares avaliados. Os outros 175 nunca aparecem (`ContentView.swift:205`, `RestaurantCatalog.swift:48-50`). O sorteio não respeita nenhum filtro.

```mermaid
flowchart LR
  I["Aba Início"] -->|"toque 1: Surpreenda-me"| S["Sorteio entre os 60 melhores"]
  S --> F["Ficha"]
  F -->|"Voltar"| I
  I -->|"toque 2: sortear de novo"| S
```

**Atritos ligados:** G6.

### 2.4 Abrir ficha e agir (ligar, site, mapa e rota, compartilhar, favoritar)

**Chegar à ficha:** 1 toque em qualquer cartão.

| Ação | Toques | Condição | Referência |
|---|---|---|---|
| Ligar | 1 (o iOS pode pedir confirmação; validar) | Só com telefone válido. Hoje, 208 de 240 | `ContentView.swift:962-971`, `RestaurantModels.swift:38-51` |
| Copiar telefone | 1 | Só com telefone | `ContentView.swift:972` |
| Copiar endereço | 1 | Endereço presente (todos têm) | `ContentView.swift:974-976` |
| Ver ficha online | 1 (abre Safari e sai do app) | Site presente (todos têm) | `ContentView.swift:977-985` |
| Mapa e rota | 2: "Ver mapa" e "Traçar rota no Mapas" | A rota só aparece se o MapKit achar o ponto | `ContentView.swift:957-959`, `1219-1231`, `1249-1265` |
| Compartilhar | 2: botão na barra e destino na folha do iOS | Texto em `RestaurantModels.swift:64-76` | `ContentView.swift:864-867` |
| Favoritar | 1: coração na barra da ficha, ou coração no cartão da lista | Sempre | `ContentView.swift:868-872`, `1407-1425` |
| Adicionar a roteiro | 2: botão e escolha do roteiro | Com roteiros existentes | `ContentView.swift:945-951`, `1098-1102` |

```mermaid
flowchart TD
  F["Ficha"] -->|"1: Ligar"| TEL["Discador"]
  F -->|"1: Ver ficha online"| WEB["Safari"]
  F -->|"1: Ver mapa"| MS["Sheet mapa: MKLocalSearch"]
  MS -->|"achou ponto"| ROTA["2: Traçar rota no Mapas"]
  MS -->|"não achou ou sem rede"| SEMR["Só Fechar: beco sem saída"]
  F -->|"2: Compartilhar, depois destino"| SH["Folha do iOS"]
  F -->|"1: coração"| FAV["Salvo em Salvos"]
  F -->|"2: Adicionar a roteiro, depois escolha"| ROT["Roteiro com o lugar"]
```

**Atritos ligados:** C1 (mapa sem saída), F4 (sem telefone), G2 (sem feedback ao adicionar a roteiro), H2 (dependência de rede).

### 2.5 Criar roteiro e adicionar restaurantes

Há dois caminhos.

**Caminho A: pela aba Roteiros.** Com a aba aberta:
1. Toque em "+ Novo roteiro" ou "Criar roteiro" (`ContentView.swift:557`, `589-596`). *1.*
2. Toque no campo de nome (`ContentView.swift:787`). O campo não recebe foco automático. *2.*
3. Digite o nome e toque "Criar roteiro" (rótulo em `ContentView.swift:598-600`, botão em `798-804`). *3.* O roteiro entra no topo da lista (`DiningExperienceStore.swift:77`) e **não abre**.
4. Toque no roteiro na lista. *4.*
5. Toque em "+ Adicionar lugares" (`ContentView.swift:665-668`). *5.*
6. Para cada lugar, toque no "+" (`ContentView.swift:726-733`). *n toques.*
7. Toque em "Adicionar (n)" (`ContentView.swift:750-756`). *1.*

**Contagem:** 6 + n toques a partir da aba Roteiros. Com 1 lugar, são 7 toques.

**Caminho B: a partir da ficha.** Quando o lugar já está na pauta:
1. "Adicionar a um roteiro" (`ContentView.swift:945-951`). *1.*
2. "Criar roteiro" (`ContentView.swift:1094`). *2.*
3. Toque no campo e digite o nome (`ContentView.swift:787`). *3.*
4. "Criar e adicionar" (`ContentView.swift:1131-1136`). *4.* Cria o roteiro com o lugar e fecha tudo. Não abre o roteiro.

**Contagem:** 4 toques para criar e já adicionar um lugar.

```mermaid
flowchart LR
  T["Aba Roteiros"] -->|"1: + Novo roteiro"| N["Sheet nome"]
  N -->|"2: toque no campo"| N2["Digitar nome"]
  N2 -->|"3: Criar roteiro"| L["Lista: roteiro no topo, não abre"]
  L -->|"4: abrir roteiro"| D["Detalhe vazio"]
  D -->|"5: + Adicionar lugares"| A["Sheet Adicionar lugares"]
  A -->|"6 a 5+n: + em cada lugar"| A
  A -->|"6+n: Adicionar (n)"| D2["Detalhe com os lugares"]
```

```mermaid
flowchart LR
  F["Ficha"] -->|"1: Adicionar a um roteiro"| P["RoutePickerSheet"]
  P -->|"2: Criar roteiro"| N["Sheet nome"]
  N -->|"3: campo, digitar"| N2["Nome preenchido"]
  N2 -->|"4: Criar e adicionar"| X["Roteiro criado com o lugar, sheets fecham"]
```

**Atritos ligados:** G3 (não abre o roteiro criado), B3 (sem foco automático), G2, C5.

### 2.6 Reordenar, renomear e excluir roteiro

Os passos partem da aba Roteiros.

| Ação | Toques | Confirmação | Desfazer | Referência |
|---|---|---|---|---|
| Reordenar | 3 toques e 1 arrastar: roteiro, "Editar", arrastar a alça, "Concluído" | Não | Não | `ContentView.swift:648`, `663`, `650` |
| Renomear | 5 toques e digitar: roteiro, menu, "Renomear roteiro", campo, "Salvar" | Não | Não | `ContentView.swift:669-673`, `687-691`, `802` |
| Excluir pelo detalhe | 4 toques: roteiro, menu, "Excluir roteiro", confirmar | **Sim** | Não | `ContentView.swift:674`, `692-699` |
| Excluir deslizando na lista | 1 toque e 1 gesto: deslizar e "Excluir" | **Não** | Não | `ContentView.swift:578-582` |
| Remover um lugar | 2 toques: roteiro, "−" | **Não** | Não | `ContentView.swift:636-641` |

**Observação sobre reordenar:** o cabeçalho diz "arraste para reordenar" (`ContentView.swift:650`), mas só há alças depois de tocar em "Editar" (`ContentView.swift:663`). *(inferido: é o comportamento padrão de `List` com `onMove`.)*

```mermaid
flowchart TD
  L["Lista Roteiros"] -->|"toque no roteiro"| D["Detalhe"]
  D -->|"Editar"| E["Modo edição com alças"]
  E -->|"arrastar"| E
  E -->|"Concluído"| D
  D -->|"menu, Renomear"| R["Sheet nome"]
  R -->|"Salvar"| D
  D -->|"menu, Excluir"| C{"Confirmação"}
  C -->|"Excluir roteiro"| L
  C -->|"Cancelar"| D
  L -.->|"deslizar, Excluir: sem confirmação"| X["Roteiro apagado sem desfazer"]
  D -->|"minus no lugar: sem confirmação"| D
```

**Atritos ligados:** A1 (principal), A2, G4.

### 2.7 Registrar visita com nota

**Passos (a partir da ficha):**
1. "Registrar visita" (`ContentView.swift:954-956`). *1 toque.*
2. Data: vem com hoje. Só aceita datas até hoje (`ContentView.swift:1155`). Pode ser alterada.
3. Minha nota: vem com **5 estrelas** (`ContentView.swift:1148`, `1156-1160`). Para mudar, abra o seletor e escolha (*2 toques*).
4. Anotações: toque no campo e digite (`ContentView.swift:1164`). *1 toque.*
5. "Salvar" (`ContentView.swift:1174-1178`). *1 toque.* A visita aparece em "Meu diário" na ficha e em Salvos > Visitados.

**Contagem:** mínimo 2 toques (registrar e salvar), com a nota padrão de 5. Com anotação escrita, 3. Com nota diferente de 5, 5.

```mermaid
flowchart LR
  F["Ficha"] -->|"1: Registrar visita"| V["Sheet: data, nota (padrão 5), anotação"]
  V -->|"toque em Minha nota, escolher"| V
  V -->|"Salvar"| F2["Ficha com Meu diário atualizado"]
  V -.->|"Cancelar, ou arrastar para fechar: rascunho perdido"| F
```

**Atritos ligados:** G1 (nota padrão), B2 (rascunho perdido), A3 (sem edição).

### 2.8 Ver visitados (diário)

**Passos:**
1. Aba Salvos (`ContentView.swift:29-31`). Segmento "Visitados" (`ContentView.swift:442-448`). *1 toque.*
2. Toque no cartão do restaurante (`ContentView.swift:507-514`). *2 toques.* A ficha mostra "Meu diário" com todas as visitas (`ContentView.swift:1025-1064`).
3. Excluir uma visita: lixeira na visita (`ContentView.swift:1046-1047`), depois "Excluir visita" (`ContentView.swift:885-887`). *2 toques.*

**Contagem:** ver o diário, 2 toques a partir de Salvos. Excluir uma visita, 4 toques a partir de Salvos. Não há como editar.

```mermaid
flowchart LR
  S["Aba Salvos"] -->|"toque 1: segmento Visitados"| VL["Lista de visitados com última visita"]
  VL -->|"toque 2: cartão"| F["Ficha: Meu diário"]
  F -->|"toque 3: lixeira"| C{"Confirmar exclusão"}
  C -->|"toque 4: Excluir visita"| F
  C -->|"Cancelar"| F
```

**Atritos ligados:** A3 (sem edição e sem desfazer), A4 (rótulo divergente), C2 (visitados some com erro de catálogo).

---

## 3. Atritos e lacunas

**Severidade:** Alta = perda de dados ou promessa falsa; Média = fluxo quebrado ou confuso em caso comum; Baixa = polimento ou caso raro.

### A. Ações destrutivas sem confirmação ou desfazer

| ID | Sev. | Onde | Atrito | Sugestão |
|---|---|---|---|---|
| A1 | Alta | `ContentView.swift:578-582` | Deslizar para excluir roteiro apaga na hora. Não há confirmação nem desfazer. A exclusão pelo detalhe confirma (`:692-699`), então o comportamento é inconsistente. | Usar a mesma confirmação. Ou aplicar a exclusão com um aviso "Roteiro excluído. Desfazer" por alguns segundos. |
| A2 | Média | `ContentView.swift:636-641` | O botão "−" remove o lugar do roteiro sem confirmação nem desfazer. | Aviso com "Desfazer" (snackbar) ou confirmação. |
| A3 | Média | `ContentView.swift:885-887`; `DiningExperienceStore.swift:157-160` | Excluir visita tem confirmação, mas não há desfazer. Também não há edição: `DiningVisit` tem campos `var` (`DiningExperienceStore.swift:14-16`), mas não existe `updateVisit`. Para corrigir data ou nota, é preciso excluir e recriar. | Adicionar edição de visita. Adicionar desfazer para exclusão. |
| A4 | Baixa | `ContentView.swift:1052` e `885` | O botão se chama "Excluir anotação" (accessibilityLabel), mas o diálogo fala em "Excluir esta visita do diário?". | Usar "Excluir visita" nos dois. |
| A5 | Baixa | `ContentView.swift:868-872` | O coração da barra da ficha não tem háptico. O coração dos cartões tem (`ContentView.swift:1422`). | Adicionar `sensoryFeedback` também na ficha. |

### B. Rascunhos perdidos

| ID | Sev. | Onde | Atrito | Sugestão |
|---|---|---|---|---|
| B1 | Média | `ContentView.swift:703-758`, `745-748` | Arrastar para fechar "Adicionar lugares" descarta a seleção sem aviso. A seleção só vale ao tocar em "Adicionar (n)". | `interactiveDismissDisabled` enquanto houver seleção, ou confirmar o descarte. |
| B2 | Média | `ContentView.swift:1143-1184` | Arrastar para fechar o registro de visita perde a anotação digitada, sem aviso. | Igual a B1. |
| B3 | Baixa | `ContentView.swift:775-810`, campo em `787` | O campo de nome do roteiro não recebe foco ao abrir. Exige um toque extra. | `@FocusState` ao aparecer. |

### C. Becos sem saída e estados vazios

| ID | Sev. | Onde | Atrito | Sugestão |
|---|---|---|---|---|
| C1 | Média | `ContentView.swift:1255-1258`, `1219-1231` | No mapa interno, se o `MKLocalSearch` falha, a mensagem é "Não encontramos um ponto exato". Sem internet, o erro cai nesse mesmo caso. Sem ponto, não há "Traçar rota" e o único botão é "Fechar". | Separar erro de rede de "sem resultado". Oferecer "Abrir no Mapas pelo endereço" e "Tentar de novo". Com `lat` e `lon`, pinar direto (seção 4). |
| C2 | Média | `ContentView.swift:92-93`, `347-348`, `496`, `466-474`, `497-502` | Com catálogo em erro, Início e Explorar mostram "Catálogo indisponível" sem botão para tentar de novo. Em Salvos e Visitados, a lista fica vazia (porque o nome vem do catálogo) e mostra "Nada salvo ainda" ou "Nenhuma visita registrada", mesmo com dados guardados. | Mostrar "Não foi possível carregar os lugares. Você tem N salvos e M visitas." Adicionar "Tentar novamente". |
| C3 | Baixa | `ContentView.swift:621-622` | O estado "Roteiro vazio" não tem botão. A ação "Adicionar lugares" fica só na barra (`:665-668`). | Botão "Adicionar lugares" dentro do estado vazio. |
| C4 | Baixa | `ContentView.swift:165-166` | "Nada por aqui" só tem texto. O botão "Limpar" existe (`:155-160`), mas não há sugestões. | Sugerir categorias populares ou bairros. |
| C5 | Média | `ContentView.swift:627`, `570`, `650` | Se um restaurante do roteiro não existe mais no catálogo, ele some da lista, mas a contagem ("3 lugares") continua contando. Risco real se a geocodificação mudar IDs. | Mostrar "Lugar indisponível" no lugar, e contar só os válidos ou avisar. Manter os IDs estáveis (seção 4.0). |

### D. Estado e coerência entre telas

| ID | Sev. | Onde | Atrito | Sugestão |
|---|---|---|---|---|
| D1 | Média | `ContentView.swift:55` e `339`; `RestaurantCatalog.swift:19-21` | A busca da Início usa `@State` próprio. A da Explorar usa `catalog.query`. O que se digita numa não aparece na outra. Os filtros da Explorar persistem ao trocar de aba. | Usar uma busca só, ou deixar claro que são telas diferentes. |
| D2 | Média | `ContentView.swift:94-98`, `155-160` | Ao digitar na Início, os chips de cozinha somem. Não dá para combinar busca e cozinha. "Limpar" zera tudo. | Manter os chips visíveis e permitir combinar. |
| D3 | Baixa | `ContentView.swift:16`, `19-32` | O `TabView` preserva o `@State` entre trocas de aba, então não encontrei perda ao trocar. Mas o app sempre reabre na Início, sem restaurar a pilha de navegação. *(inferido, validar no aparelho.)* | Restaurar última aba e busca com `@SceneStorage`, se fizer sentido. |

### E. Dados locais: backup, exportação e recuperação

| ID | Sev. | Onde | Atrito | Sugestão |
|---|---|---|---|---|
| E1 | Alta | `DiningExperienceStore.swift:25-28`, `181`, `186`; `FavoritesStore.swift:6`, `16` | Favoritos, roteiros e visitas ficam só em `UserDefaults`. Não há exportação, importação nem backup visível. Reinstalar ou trocar de aparelho pode apagar tudo. *(inferido: o comportamento de backup depende do iOS; confirmar.)* | Exportar e importar JSON (seção 4.4). |
| E2 | Alta | `DiningExperienceStore.swift:64`, `27-28`, `199-203` | O alerta diz "Uma cópia original foi preservada", mas o usuário não tem tela, exportação nem como acessar essa cópia. A promessa não é acionável. | Oferecer "Exportar dados preservados" (compartilhar o backup). Ou reescrever a mensagem. |
| E3 | Média | `DiningExperienceStore.swift:33-65` | Enquanto a chave corrompida não for sobrescrita, o alerta reaparece a cada abertura. A chave só muda quando o usuário cria ou altera algo daquela seção. *(inferido do código.)* | Depois de guardar o backup, oferecer "Descartar dados corrompidos" ou marcar o aviso como lido. |
| E4 | Média | `FavoritesStore.swift:6`, `8-10`, `14-17` | Favoritos não têm recuperação. Se o valor não for um array de texto, `stringArray` devolve `nil`, o conjunto fica vazio em silêncio, e o próximo toque sobrescreve. Não há backup, aviso nem versão de chave (`"favorite-restaurant-ids"`, sem `.v1` como as outras). | Usar o mesmo padrão de `decode` com backup de `DiningExperienceStore` (`:189-206`), ou migrar para o mesmo JSON versionado. |
| E5 | Média | `FavoritesStore.swift:8`, `16` | `UserDefaults.standard` é fixo. Não é possível injetar uma suíte isolada nos testes. `DiningExperienceStore` já aceita `defaults:` (`:30`). | Aceitar `defaults:` no init, como o outro store. |
| E6 | Baixa | `DiningExperienceStore.swift:180`, `185` | Falha no encode é ignorada (`try?` com `return`). A UI mostra a mudança, mas ela não é salva. Pouco provável com tipos simples. | Registrar o erro e avisar o usuário. |

### F. Catálogo e dados de restaurante

| ID | Sev. | Onde | Atrito | Sugestão |
|---|---|---|---|---|
| F1 | Média | `RestaurantCatalog.swift:78`, `86`, `90` | Mensagens de erro fixas, sem nova tentativa e sem log. A chance é baixa (catálogo embarcado), mas a falha derruba toda a descoberta. | Registrar o erro. Adicionar teste com arquivo ausente. |
| F2 | Média | `RestaurantCatalog.swift:94` | IDs duplicados são descartados em silêncio (vence o primeiro). Como favoritos, roteiros e visitas apontam pelo ID, uma duplicata da geocodificação pode trocar o lugar errado. | Validar unicidade no build (script) e em teste. |
| F3 | Baixa | `RestaurantModels.swift:36`, `ContentView.swift:388` | Um restaurante sem bairro (`duogourmet-ourico-restaurante-farol`) cai em "Distrito Federal" e vira um bairro na lista de Região. | Rótulo "Bairro não informado", ou bucket separado. |
| F4 | Média | `ContentView.swift:962-973`; `RestaurantModels.swift:38-51` | **32 de 240 (13%) sem telefone.** A ficha esconde "Ligar" e "Copiar telefone" sem explicar. | Linha "Telefone não cadastrado", com "Buscar no Mapas" como alternativa. |
| F5 | Baixa | `ContentView.swift:848`, `1350`, `1391`; `RestaurantModels.swift:53-55` | **5 de 240 (2%) sem nota.** A linha de nota some, sem texto. No "Melhores" eles ficam no fim, porque `qualityScore` vale 0 sem nota (`RestaurantModels.swift:54`). IDs: `duogourmet-acai-da-18`, `duogourmet-casa-de-marias`, `duogourmet-feijuca-no-balde-jardim-botanico`, `duogourmet-maria-pitanga-acaiteria-aguas-claras`, `duogourmet-mr-nutty`. | Badge "Sem avaliações ainda". |
| F6 | Baixa | `ContentView.swift:391`, `1453-1485` | Dados: 34 categorias, 13 com até 2 lugares e 10 com só 1. Há fragmentação: Doces (10), Confeitaria (4), Sorveteria (6), Gelateria (8). "Taguatinga" (7) e "Taguatinga Sul" (5) aparecem separados. | Agrupar categorias na curadoria. Confirmar se Taguatinga Sul é região separada. |
| F7 | Baixa | `Resources/Catalog/catalog.json` | Só 1 de 240 restaurantes tem foto (`duogourmet-verona-ristorante`). Quase todos os cartões usam arte genérica. Não é atrito de fluxo, mas pesa na descoberta. | Registrar a fonte das fotos com o processo de direitos (`PHOTO_RIGHTS.md`). |

### G. Roteiro, visita e descoberta

| ID | Sev. | Onde | Atrito | Sugestão |
|---|---|---|---|---|
| G1 | Média | `ContentView.swift:1148`, `1156-1160` | Nota padrão de 5 estrelas. Uma visita sem avaliação real vira 5 e distorce "Meu diário" e as estatísticas futuras. | Começar sem nota (nil) e exigir a escolha, ou aceitar "sem nota". |
| G2 | Média | `ContentView.swift:1098-1102`, `1110-1114` | Adicionar a roteiro, a partir da ficha, fecha o sheet sem feedback. A ficha também não mostra em quais roteiros o lugar já está. | Linha "No roteiro: X, Y" na ficha. Feedback curto com "Desfazer". |
| G3 | Baixa | `ContentView.swift:598-600`, `1131-1136` | Criar roteiro pela aba Roteiros não abre o roteiro novo. O usuário precisa achá-lo no topo da lista. | Abrir o detalhe logo após criar. |
| G4 | Baixa | `ContentView.swift:650`, `663` | O cabeçalho pede "arraste para reordenar", mas reordenar só funciona depois de tocar em "Editar". | Trocar o texto para "Toque em Editar para reordenar". |
| G5 | Baixa | `ContentView.swift:1219-1223` | A rota abre só no modo de carro (`MKLaunchOptionsDirectionsModeDriving`). Não há a pé nem transporte público. | Deixar escolher o modo. |
| G6 | Baixa | `ContentView.swift:205`; `RestaurantCatalog.swift:48-50` | "Surpreenda-me" sorteia só entre os 60 melhores de 235 avaliados. Os outros 175 nunca aparecem. Não respeita filtros. Sortear de novo exige voltar. | Sorteio com o filtro atual. Pool maior ou um botão "Outro" no topo da ficha. |

### H. Deep link, compartilhamento e rede

| ID | Sev. | Onde | Atrito | Sugestão |
|---|---|---|---|---|
| H1 | Média | `ExampleAppApp.swift:4-9`; `Info.plist:1-17` | Não há deep link: nada de `onOpenURL`, `NSUserActivity` nem `CFBundleURLTypes`. O texto de compartilhamento não tem link para o app (`RestaurantModels.swift:74`). | Esquema próprio (`restaurantesbsb://restaurante/<id>` e `.../roteiro/<id>`) com `.onOpenURL`. Incluir link da App Store no texto quando houver. |
| H2 | Baixa | `ContentView.swift:1195-1200`, `1249-1265` | O app se diz offline, mas o mapa e a busca de local exigem rede (MapKit). A ficha, as listas e os roteiros funcionam sem rede. | Documentar. Com `lat` e `lon`, reduzir a dependência de busca. |

### J. Testes

| ID | Sev. | Onde | Atrito | Sugestão |
|---|---|---|---|---|
| J1 | Média | `Tests/` (nenhum arquivo) | `FavoritesStore` não tem nenhum teste. `ContentView` também não tem: a lógica de `results`, `hasFilters`, `visitedList` e do sorteio fica dentro das views. | Mover a lógica para funções puras no catálogo ou nos stores, e testar. |
| J2 | Média | `UITests/ExampleAppUITests.swift:6`, `77`; `PhotoVisualReviewUITests.swift:6` | `app.launch()` não reseta dados. Não há `launchArguments` nem `launchEnvironment` no projeto. Roteiros e visitas se acumulam entre execuções. Seletores `firstMatch` (`:57`, `:61`, `:120`) podem pegar dados antigos. *(inferido.)* | Argumento `-uiTesting` que usa suíte de `UserDefaults` efêmera e catálogo de teste. |
| J3 | Baixa | `UITests/ExampleAppUITests.swift:35-38` | Favoritar é condicional (`if add.waitForExistence`) e não tem asserção. O teste passa mesmo sem favoritar. | Tornar a ação obrigatória e checar o resultado em Salvos. |
| J4 | Baixa | `UITests/ExampleAppUITests.swift:57`; `ContentView.swift:1438` | O prefixo `route-` também casa `route-menu` e `route-name-field`. O campo `restaurant-search-field` é o mesmo na Início e na Explorar (`ContentView.swift:90`, `339`). | Identificadores únicos por tela (ex.: `home-search-field`, `explore-search-field`). |
| J5 | Baixa | `Tests/ExampleAppTests.swift:4-6` | Teste placeholder (`XCTAssertTrue(true)`). Não protege nada. | Remover ou substituir por teste real. |
| J6 | Média | `UITests/` | Fluxos destrutivos, de filtro e de erro não têm teste de UI (lista completa na seção 5.6). | Ver seção 5. |

---

## 4. Fluxos novos propostos

### 4.0 Requisitos comuns: catálogo geocodificado

O catálogo recebe campos novos por restaurante: `lat`, `lon` e `geo_precision`.

- **Modelo:** adicionar `var lat: Double? = nil`, `var lon: Double? = nil` e `var geoPrecision: String? = nil` depois de `photoAttribution` (`RestaurantModels.swift:20`). Usar `var` com valor padrão mantém o init memberwise dos testes (`RestaurantDomainTests.swift:6`, `39-57`). Incluir as chaves `lat`, `lon` e `geo_precision` em `CodingKeys` (`RestaurantModels.swift:22-33`), senão são ignoradas.
- **Valores de `geo_precision`:** definir o conjunto (sugestão: `rooftop`, `street`, `neighborhood`, `approx`). Valor desconhecido vira `approx`. Na UI, precisão inferior a `street` mostra o selo "aprox.".
- **Validação:** coordenada fora da caixa aproximada do DF (confirmar os limites com os dados) vira "sem localização". Não derrubar o catálogo por causa de uma coordenada ruim.
- **IDs estáveis:** `id` é a chave de favoritos, roteiros e visitas. A geocodificação não pode mudar IDs. Um teste deve comparar os IDs com uma lista de referência. Pode-se incluir `catalog_version` no JSON.
- **Retrocompatibilidade:** o JSON atual, sem coordenadas, continua decodificando. O teste de legado (`RestaurantDomainTests.swift:64-66`) cobre isso e deve ser mantido.
- **Uso:** pinos, distância e rota devem usar as coordenadas do catálogo, e não o `MKLocalSearch` (ver C1 e H2).

### 4.1 "Perto de mim": permissão de localização só em uso

**Objetivo:** mostrar a distância até os lugares, sem pedir localização no lançamento do app.

**Pontos de entrada:** opção "Perto de mim" no menu Ordenar (`ContentView.swift:376-386`) e, opcionalmente, um chip na Início.

**Regras:**
- Pedir permissão somente quando o usuário toca em "Perto de mim". Nunca no lançamento.
- Usar `NSLocationWhenInUseUsageDescription` (não existe em `Info.plist`; o projeto tem `GENERATE_INFOPLIST_FILE: NO`, então a chave entra no arquivo direto). Texto sugerido, em pt-BR: "Usamos sua localização para mostrar os restaurantes mais próximos."
- Pedir uma localização só (`requestLocation`). Não usar localização contínua.
- Tratar a precisão reduzida (iOS 14+) como autorizado, com o selo "localização aproximada".
- Negado ou restrito: não bloquear o app. Mostrar uma explicação com "Abrir Ajustes" e manter as outras ordenações.
- Atualizar quando o app volta dos Ajustes (`scenePhase`).
- Não enviar a localização a nenhum serviço: nem ao `MKLocalSearch` (com `region`), nem a outros.

```mermaid
stateDiagram-v2
  [*] --> SemPedido
  SemPedido --> Pedindo : toque em Perto de mim
  Pedindo --> Autorizado : permitir ao usar o app
  Pedindo --> Aproximada : permitir localização aproximada
  Pedindo --> Negado : não permitir
  Pedindo --> Restrito : restrição do aparelho
  Autorizado --> Ordenado : uma localização, ordenar por distância
  Aproximada --> Ordenado : distância com selo aproximado
  Negado --> Explica : texto e botão Abrir Ajustes
  Restrito --> Explica : texto sem botão
  Explica --> Autorizado : usuário autoriza nos Ajustes
  Ordenado --> Ordenado : Atualizar
```

**Dados e código afetados:** `Info.plist`, um serviço de localização novo, `RestaurantCatalog` (ordenação), `ContentView.swift:308-313` e `376-386`, `PRIVACY_POLICY.md:5-11`, `Resources/PrivacyInfo.xcprivacy` (declaração de dados coletados, se houver).

**Riscos:** a política diz "não coleta nem transmite dados pessoais" (`PRIVACY_POLICY.md:5-6`). Se a localização ficar no aparelho, a frase continua valendo, mas precisa dizer isso. Atualizar também a declaração de privacidade no App Store Connect.

**Testes:** ver 5.5 e 5.6.

### 4.2 Mapa geral com todos os restaurantes e filtros

**Objetivo:** ver todos os lugares no mapa e filtrar por bairro, cozinha e busca.

**Entrada:** na Explorar, um controle segmentado "Lista | Mapa". Assim o app continua com quatro abas.

**Regras:**
- O mapa usa os mesmos filtros de `catalog` (`RestaurantCatalog.swift:19-21`). Trocar de Lista para Mapa não muda o resultado.
- Pinos só para lugares com coordenadas válidas. O contador mostra "N no mapa · M sem localização", e toque nisso mostra a lista desses M.
- Agrupar pinos próximos (clustering). Confirmar se `Marker` com `clusteringIdentifier` está disponível no iOS 17.
- Enquadramento inicial no DF (o padrão atual é Plano Piloto, `ContentView.swift:1195-1200`).
- Toque no pino: cartão com nome, cozinha e nota, e o botão "Ver ficha".

```mermaid
flowchart LR
  E["Explorar"] -->|"segmento Lista ou Mapa"| M["Mapa com pinos"]
  M -->|"filtros de catalog: busca, bairro, cozinha"| M
  M -->|"toque no pino"| C["Cartão: nome, cozinha, nota"]
  C -->|"Ver ficha"| F["Ficha"]
  M -->|"contador: M sem localização"| L["Lista dos lugares sem coordenadas"]
```

**Riscos:** o mapa precisa de rede para os tiles do MapKit. Não é offline. Com muitos pinos, a performance depende do clustering.

### 4.3 Ordenar por distância

**Objetivo:** ordenar a lista pela proximidade do usuário.

**Passos:** Explorar, menu Ordenar, "Mais perto" (novo caso em `RestaurantSort`, `ContentView.swift:308-313`).

**Regras:**
- Sem permissão, a opção aparece com o texto "Permitir localização", que leva ao fluxo de 4.1.
- Ordenar por `CLLocation.distance` (metros). Mostrar em km com vírgula decimal ("2,4 km").
- Lugares sem coordenadas vão para o fim, com "distância indisponível".
- Função pura de ordenação, testável sem GPS (ver 5.5).

```mermaid
flowchart LR
  O["Menu Ordenar"] -->|"Mais perto"| P{"Autorizado?"}
  P -->|"sim"| D["Lista por distância, em km"]
  P -->|"não"| PM["Fluxo 4.1"]
  PM --> D
  D -->|"sem coordenadas"| FIM["Fim da lista: distância indisponível"]
```

### 4.4 Exportar e importar dados

**Objetivo:** levar favoritos, roteiros e visitas para outro aparelho, e ter uma cópia de segurança.

**Formato (JSON, versão 1):**

```
{
  "schemaVersion": 1,
  "exportedAt": "<data ISO 8601>",
  "favorites": ["<id>", "..."],
  "routes": [{ "id", "name", "restaurantIDs", "createdAt" }],
  "visits": [{ "id", "restaurantID", "visitedAt", "personalRating", "note" }]
}
```

**Exportar:** `ShareLink` ou `fileExporter`, com nome de arquivo com a data. Local sugerido: barra de Salvos. Se houver uma tela de ajustes no futuro, também ali.

**Importar:** `fileImporter`, depois validação:
1. JSON inválido ou `schemaVersion` desconhecido: mensagem de erro, nada é alterado.
2. Prévia com contagens: N favoritos, N roteiros, N visitas, N IDs desconhecidos (que não existem no catálogo).
3. Escolha: **Mesclar** (união de favoritos; roteiros e visitas por `id`, sem duplicar) ou **Substituir** (com confirmação explícita). Cancelar não altera nada.

```mermaid
flowchart TD
  X["Salvos: Exportar"] --> J["Gera JSON versão 1"] --> SH["Folha de compartilhar ou Arquivos"]
  I["Importar arquivo"] --> V{"JSON válido e versão conhecida?"}
  V -->|"não"| E1["Erro: nada é alterado"]
  V -->|"sim"| PR["Prévia: contagens e IDs desconhecidos"]
  PR -->|"Mesclar"| M["Une sem duplicar"]
  PR -->|"Substituir"| CF{"Confirmar substituição"}
  CF -->|"confirmar"| R["Troca tudo"]
  CF -->|"cancelar"| PR
  PR -->|"Cancelar"| FIM["Nada alterado"]
```

**Riscos:** o arquivo tem notas pessoais. A ficha diz hoje que as anotações "ficam salvas somente neste aparelho" (`ContentView.swift:1035`). Esse texto precisa mudar, e a política também. IDs desconhecidos após uma atualização do catálogo não podem sumir em silêncio: manter e avisar.

### 4.5 Compartilhar roteiro inteiro

**Objetivo:** mandar um roteiro para outra pessoa em um só gesto.

**Passos:** detalhe do roteiro, barra, `ShareLink` (`ContentView.swift:662-681`). Toque em compartilhar e escolher o destino.

**Texto gerado:**

```
Roteiro: Sábado em Brasília
1. Nome do lugar, Categoria · Bairro (tel.: ...)
2. ...
Encontrado no app Restaurantes Brasília
```

**Regras:**
- Manter a ordem de `restaurantIDs`.
- IDs que não existem no catálogo: omitir e avisar na tela ("2 lugares não estão mais no catálogo").
- Com coordenadas, incluir um link do Apple Maps por lugar: `https://maps.apple.com/?ll=LAT,LON&q=NOME`. Esse link é web e não depende do app.

```mermaid
flowchart LR
  D["Detalhe do roteiro"] -->|"compartilhar"| T["Texto em ordem, sem IDs órfãos"]
  T --> SYS["Folha do iOS"]
  T -.->|"ID sem restaurante"| AV["Omitir e avisar"]
```

**Riscos:** o texto envia dados do roteiro para fora do app, por ação do usuário. Atualizar a política na mesma versão.

### 4.6 Estatísticas do diário

**Objetivo:** mostrar o resumo do que o usuário já visitou.

**Onde:** em Salvos, como cabeçalho da lista Visitados (`ContentView.swift:441-458`), ou como tela a partir dele.

**Métricas sugeridas:**
- total de visitas e de lugares distintos;
- nota pessoal média (ignorando visitas sem nota);
- cozinha e bairro mais visitados;
- visitas por mês (últimos 12 meses);
- salvos ainda não visitados.

**Pré-requisito:** resolver G1 antes. Com a nota padrão de 5, a média fica inflada.

**Implementação:** funções puras sobre `DiningExperienceStore.visits` e o catálogo, testáveis sem UI (ver 5.5).

```mermaid
flowchart LR
  S["Salvos: cabeçalho Visitados"] --> A["Agregação sobre visits e catálogo"]
  A --> K["Cartões: visitas, lugares, nota média, cozinha, bairro, meses"]
  K -->|"toque"| L["Lista de visitas ou ficha"]
```

---

## 5. Casos de teste que faltam

Os testes existentes estão em `Tests/DiningExperienceStoreTests.swift`, `Tests/RestaurantDomainTests.swift` e `Tests/ExampleAppTests.swift` (placeholder). Em UI, há `UITests/ExampleAppUITests.swift` e `UITests/PhotoVisualReviewUITests.swift`.

### 5.1 Unitários: `DiningExperienceStore` (lacunas)

- `removeRestaurant` persiste ao recriar a store e não mexe nos outros lugares do roteiro.
- `deleteRoute` persiste e não altera outros roteiros.
- `deleteVisit` apaga só a visita indicada, inclusive quando o mesmo lugar tem duas visitas.
- `moveRestaurants`: índice fora do intervalo, `IndexSet` vazio, mover para o início, mover para o fim, roteiro inexistente.
- `addRestaurant` em roteiro inexistente retorna `false`.
- `recordVisit`: nota 0 vira 1; nota vazia ou só espaços; data futura (a store hoje aceita).
- `visits(for:)` ordenado por data, da mais recente para a mais antiga.
- Corrupção: segunda abertura não duplica o backup (`DiningExperienceStore.swift:200`); visitas corrompidas com backup preservado após nova visita; as duas seções corrompidas juntas geram o aviso "roteiros e visitas".
- Corrupção com a seção reaparecendo: o aviso volta na abertura seguinte enquanto a chave não for sobrescrita (ver E3).

### 5.2 Unitários: `FavoritesStore` (depois de injetar `defaults:`, E5)

- `toggle` adiciona e remove, e persiste ao recriar a store.
- Valor de tipo errado (ex.: string em vez de array) é tratado e preservado num backup (depois de E4).
- IDs que não existem mais no catálogo não quebram a lista de Salvos.

### 5.3 Unitários: modelos e catálogo

- `phoneCallURL`: celular de 11 dígitos; fixo de 10; com `+55` e 13 dígitos; com 8 dígitos (nil); com letras misturadas.
- `normalizeWebsiteURL`: `HTTP://EXEMPLO.COM` (normaliza o esquema); `mailto:` e `ftp://` (nil); `https://` sem host (nil).
- `searchableText`: "Brasília" e "brasilia" casam; "Guará" casa com "guara"; busca por endereço.
- `qualityScore`: sem nota vale 0; nota com 0 avaliações vale exatamente 4,0 (prior bayesiano, `RestaurantModels.swift:56-58`).
- `hasRating`: nota sem `reviewCount` é falso.
- `formattedRating`: vírgula decimal sempre, mesmo com `locale` diferente.
- `shareText` sem telefone, sem endereço, sem nota e sem site; e com tudo.
- `RestaurantCatalog.filter`: busca vazia com bairro e cozinha em "Todos"; combinação sem resultado; restaurante sem bairro aparece em "Distrito Federal".
- `neighborhoods` e `categories`: sem duplicatas e com "Todos" primeiro.
- `topRated` exclui quem não tem nota; `mostReviewed` exclui quem tem 0 avaliações.
- IDs duplicados no JSON: vence o primeiro (`RestaurantCatalog.swift:94`). Hoje não há teste.
- Arquivo ausente no bundle: `loadState` é `.failed` com a mensagem certa (`RestaurantCatalog.swift:78`).

### 5.4 Unitários: dados embarcados (`catalog.json`)

- Todas as categorias dos chips da Início existem no catálogo: Cafeteria, Pizzaria, Hamburgueria, Japonesa, Brasileira, Doces, Saudável e Italiana (`ContentView.swift:65-74`). Hoje todas existem. O teste evita chip sem resultado.
- IDs únicos e não vazios; nomes não vazios.
- `photo_asset` aponta para um asset que existe (`VeronaRistorante`).
- Limites de regressão: sem telefone no máximo 32; sem nota no máximo 5. Mudanças grandes nos dados precisam de revisão.
- Quando existirem `lat` e `lon`: coordenadas dentro da caixa do DF, e `geo_precision` dentro do conjunto conhecido.
- Os IDs do catálogo são os mesmos da versão anterior (teste de compatibilidade com uma lista de referência).

### 5.5 Unitários: lógica dos novos fluxos

- **Surpreenda-me:** função pura do tipo `surpriseCandidate(from:random:)`. Nunca retorna quem não tem nota; retorna `nil` quando a lista está vazia. Hoje o sorteio está dentro da view (`ContentView.swift:205`).
- **Distância:** ordenação com coordenadas; sem coordenadas no fim; formatação "2,4 km" e "850 m".
- **Estado de permissão:** mapeamento de `autorizado`, `aproximada`, `negado`, `restrito` e `não determinado` para o texto e o botão da UI.
- **Mapa:** pinos só para coordenadas válidas; contagem de "sem localização".
- **Exportação:** ida e volta (exportar e importar) sem perda; `schemaVersion` desconhecido é rejeitado; JSON inválido não altera a store.
- **Importação:** "Mesclar" não duplica roteiros nem visitas por `id`; IDs desconhecidos são contados e mantidos; "Substituir" troca tudo.
- **Estatísticas:** média ignora visitas sem nota; lugares distintos; empate de cozinha; visitas por mês; salvos sem visita.
- **Texto do roteiro:** ordem preservada; IDs sem restaurante omitidos.

### 5.6 UI (XCUITest): lacunas

**Início**
- Busca sem resultado mostra "Nada por aqui"; "Limpar" volta à descoberta.
- Chip de cozinha abre a lista; "Limpar" volta; a categoria "Doces" mostra o número certo.
- "Surpreenda-me" abre uma ficha; sortear de novo abre outra (pode ser instável; usar um catálogo de teste com um único lugar).

**Explorar**
- Região e Cozinha combinados mostram o contador certo; "Limpar" zera tudo.
- Busca sem resultado mostra "Nenhum resultado".
- Ordenação A–Z muda a ordem do primeiro item.

**Ficha**
- "Ligar" aparece quando há telefone e não aparece sem telefone (exige catálogo de teste).
- "Ver ficha online" abre o link.
- "Compartilhar" abre a folha de compartilhamento (`share-restaurant` já existe).
- Favoritar na ficha aparece em Salvos; desfavoritar em Salvos esvazia a lista com "Nada salvo ainda".

**Roteiros**
- Criar e cancelar não cria roteiro; nome vazio desabilita "Criar roteiro" e "Salvar".
- Renomear: nome vazio desabilita "Salvar"; cancelar mantém o nome antigo.
- Excluir pelo menu pede confirmação; "Cancelar" preserva o roteiro.
- Excluir deslizando: quando corrigido (A1), pede confirmação.
- Remover um lugar: some da lista.
- Reordenar com "Editar" e "Concluído" muda a ordem.
- Lugar já incluído aparece desabilitado em "Adicionar lugares".

**Visitas**
- Salvar com nota aparece em Visitados e em "Meu diário".
- Nota padrão (5 estrelas) e alteração para outra nota.
- Excluir visita: "Cancelar" mantém; "Excluir visita" remove.
- Visitados com duas visitas mostra "2 visitas".

**Fluxos cruzados**
- "Adicionar a um roteiro" a partir da ficha; "Criar e adicionar" cria, adiciona e fecha.
- Relançar o app mantém roteiros e visitas (exige reset controlado, ver 5.7).
- Abrir com dados corrompidos mostra o alerta "Dados locais preservados" e "Continuar" fecha.
- Catálogo indisponível: Início mostra o erro; Salvos não mostra "Nada salvo" quando há favoritos.
- Mapa interno: sem rede, a mensagem de erro é diferente de "sem resultado" (exige stub de rede).

**Permissões (quando existir "Perto de mim")**
- Negar, permitir, permitir aproximada e restrita, usando `addUIInterruptionMonitor` para o alerta do sistema.
- Voltar dos Ajustes atualiza a ordenação.

### 5.7 Infraestrutura de testes

- Argumento de lançamento (ex.: `-uiTesting`) que usa uma `UserDefaults` efêmera e um catálogo de teste. Hoje não existe (`UITests/ExampleAppUITests.swift:6`, `77`).
- Identificadores únicos por tela (ex.: `home-search-field` e `explore-search-field`), e identificadores para "Ligar", "Ver ficha online", "Ver mapa" e "Traçar rota no Mapas", que hoje não têm.
- Remover `Tests/ExampleAppTests.swift` ou substituí-lo (J5).

---

## Premissas e limites

- Nada foi executado. Os números de catálogo (240 lugares; 32 sem telefone; 5 sem nota; 1 sem bairro; 208 com ligação válida; 235 avaliados; 60 no sorteio) vêm de `catalog.json` lido diretamente.
- Os comportamentos marcados como *(inferido)* dependem de como o SwiftUI e o iOS se comportam no aparelho. Confirmar no simulador antes de decidir.
- Este documento não altera código. Nenhum arquivo existente foi editado.
