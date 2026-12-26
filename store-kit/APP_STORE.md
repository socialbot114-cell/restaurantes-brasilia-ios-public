# Kit de Submissão — App Store Connect

App: **Restaurantes Brasília**

Este kit prepara a próxima versão, **2.0.0 (8)**. A versão **1.1.1 (7)** está publicada na App Store e segue como versão atual até a aprovação da atualização.

## Informações do App

- Nome: `Restaurantes Brasília`
- Subtítulo: `Guia de restaurantes do DF`
- Categoria principal: `Food & Drink`
- Categoria secundária: `Travel`
- Preço: `Gratuito`
- Bundle ID: `br.com.restaurantes.bsb`
- Copyright: `© 2026 HubTi` (mesmo titular exibido na ficha pública atual)

## Descrição

Restaurantes Brasília é um guia offline de restaurantes do Distrito Federal.

Descubra lugares para comer, consulte a ficha de cada restaurante e salve seus favoritos — tudo sem internet, sem conta e sem rastreamento.

Recursos:

- Diretório com busca e navegação por restaurantes.
- Ficha de cada restaurante com informações públicas.
- Favoritos salvos no aparelho.
- Funciona 100% offline.

## Palavras-chave

restaurantes,brasilia,comida,gastronomia,df,guia,onde comer

## URLs

- Suporte: https://github.com/socialbot114-cell/restaurantes-brasilia-ios/blob/main/SUPPORT.md
- Política de privacidade: https://github.com/socialbot114-cell/restaurantes-brasilia-ios/blob/main/PRIVACY_POLICY.md
- Notas da versão: `Redesenhamos a navegação para você chegar mais rápido ao próximo lugar. A busca, os filtros e as listas ganharam transições mais suaves, e as fichas foram refinadas para destacar as ações principais.`

## Privacidade

Selecione `Data Not Collected`. O app não coleta, transmite, vende, compartilha ou usa dados pessoais.

## Capturas

A ordem acompanha `APP_STORE_SCREENSHOTS` em `tools/submit_app_store_review.py`:

| Ordem | Arquivo | Tela |
| --- | --- | --- |
| 1 | `screenshots/iphone/01-restaurantes-home.png` / `screenshots/ipad/01-restaurantes-home.png` | Início |
| 2 | `screenshots/iphone/02-restaurantes-verona-busca.png` / `screenshots/ipad/02-restaurantes-verona-busca.png` | Busca por Verona |
| 3 | `screenshots/iphone/03-restaurantes-detalhe.png` / `screenshots/ipad/03-restaurantes-detalhe.png` | Ficha do restaurante |
| 4 | `screenshots/iphone/04-restaurantes-explore.png` / `screenshots/ipad/04-restaurantes-explore.png` | Explorar |
| 5 | `screenshots/iphone/05-restaurantes-mapa.png` / `screenshots/ipad/05-restaurantes-mapa.png` | Mapa geral |
| 6 | `screenshots/iphone/06-restaurantes-visitados.png` / `screenshots/ipad/06-restaurantes-visitados.png` | Salvos → Visitados |
| 7 | `screenshots/iphone/07-restaurantes-roteiro-planejado.png` / `screenshots/ipad/07-restaurantes-roteiro-planejado.png` | Roteiro planejado |

- `screenshots/iphone/` — 7 imagens, `1206 × 2622 px`.
- `screenshots/ipad/` — 7 imagens, `2064 × 2752 px`.

As capturas versionadas em `screenshots/` foram geradas em 2026-12-26 pelo workflow `screenshots.yml` (execução 51899336217 do espelho público, commit c0fb491, iPhone 17 e iPad Pro 13-inch (M5), iOS 26.5) a partir do build 2.0.0 e normalizadas para os tamanhos da loja. As telas 06 (Visitados, 3 visitas) e 07 (Roteiro planejado, 4 lugares) foram regeradas na execução 51967047037 (commit 500ac93) com dados de exemplo mais cheios. A tela 05 (Mapa) foi regerada na execução 51983708966 (commit a96fd6e), já com 111 de 240 lugares no mapa.

## Envio

- Versão/build de destino: `2.0.0 (8)`.
- Capturas novas: geradas para iPhone e iPad (7 imagens cada), revisadas visualmente.
- Build e envio para App Review: pendentes.

O release mantém a foto Verona autorizada e usa arte nativa por categoria nos outros restaurantes.
