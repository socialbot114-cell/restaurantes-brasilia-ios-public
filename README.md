# Restaurantes Brasília iOS

MVP SwiftUI offline-first para descoberta de restaurantes no Distrito Federal.

- Bundle ID: `br.com.restaurantes.bsb`
- App Store ID: `6813989690`
- SKU: `restaurantes-brasilia`
- Projeto gerado com XcodeGen
- Catálogo local, busca, filtros, favoritos, "Surpreenda-me", roteiros, diário de visitas e mapa interno

## Desenvolvimento

```bash
xcodegen generate --spec project.yml
xcodebuild test -project RestaurantesBrasilia.xcodeproj -scheme RestaurantesBrasilia -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest'
python3 tools/jerv_cli.py validate app.yml
```

Depois de importar um novo catálogo, rode `python3 tools/normalize_neighborhoods.py` para unificar as grafias de regiões.

O release fica bloqueado até a origem e os direitos do catálogo serem revisados.

### Espelho público para CI

O CI gratuito roda num espelho público sem histórico, sem `artefatos/`, `reports/` e sem os três workflows que usam credenciais da Apple (`release.yml`, `submit-app-store-review.yml` e `xcode-cloud-build.yml`). O `screenshots.yml` permanece no espelho porque não usa segredos: gera as capturas da App Store e é disparado manualmente com `gh workflow run screenshots.yml -R socialbot114-cell/restaurantes-brasilia-ios-public`. Ele é sincronizado por:

```bash
tools/sync_public_mirror.sh                  # dry-run: monta o snapshot e mostra git status/diff stat, sem push
tools/sync_public_mirror.sh --push -m "msg"  # commita no clone do espelho e faz push para origin main
```

O clone fica em `PUBLIC_MIRROR_DIR` (padrão `~/.cache/restaurantes-brasilia-public-mirror`); sem `--push` é só dry-run. As guardas abortam se o snapshot tiver `*.imageset` extra, chaves, perfis ou `.env`, caminhos `/home/<usuário>`, ou algum workflow restante que contenha `secrets.`.

## Revisão visual de imagens

Os prints são normalizados para **1206 × 2622 px (iPhone 17)** e **2064 × 2752 px (iPad)** conforme `SCREENSHOT_REQUIREMENTS.md`.

O workflow **Restaurantes Brasília photo visual review** compila o app e executa um teste de UI no iPhone 17 e em um simulador de iPad disponível no runner. Ele captura início, busca, arte por categoria, lista Explorar, o detalhe Verona/Tripadvisor (a única foto autorizada) e Favoritos. Também decodifica as fotos autorizadas e gera contact sheets para inspeção visual.

Para iniciar manualmente, abra **GitHub → Actions → Restaurantes Brasília photo visual review → Run workflow**. Baixe os artefatos `restaurantes-brasilia-photo-review-iphone` e `restaurantes-brasilia-photo-review-ipad`; abra `index.html` em cada artefato para revisar as telas e as contact sheets. O workflow também roda quando assets, catálogo, UI ou o teste visual mudam.
