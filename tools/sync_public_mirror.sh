#!/usr/bin/env bash
# Sincroniza o espelho público (sem histórico) usado para rodar o CI gratuito.
#
# Uso: tools/sync_public_mirror.sh [--push] [-m "mensagem"]
#   (sem --push)  dry-run: monta o snapshot em diretório temporário, mostra
#                 git status/diff stat contra o clone do espelho e não faz push.
#   --push        commita as mudanças no clone do espelho e faz git push origin main.
#
# Variáveis de ambiente:
#   PUBLIC_MIRROR_DIR         clone do espelho (padrão: $HOME/.cache/restaurantes-brasilia-public-mirror)
#   SYNC_DRY_SNAPSHOT_ONLY=1  só monta o snapshot e roda as guardas (sem clone, sem commit, sem push)
set -euo pipefail

PUBLIC_URL="https://github.com/socialbot114-cell/restaurantes-brasilia-ios-public.git"
MIRROR="${PUBLIC_MIRROR_DIR:-$HOME/.cache/restaurantes-brasilia-public-mirror}"
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ALLOWED_IMAGESET="VeronaRistorante.imageset"
SIZE_WARN_MB=30
# Workflows com credenciais Apple: removidos do espelho. screenshots.yml fica de
# propósito (não usa segredos; disparo manual com `gh workflow run screenshots.yml`).
# A guarda (f) reprova qualquer workflow restante que contenha `secrets.`.
REMOVED_WORKFLOWS=(release.yml submit-app-store-review.yml xcode-cloud-build.yml)

PUSH=0
MSG="Sync public mirror snapshot"
TMP=""
SNAP=""
MIRROR_DIRTY=0

die() { echo "ERRO: $*" >&2; exit 1; }
log() { echo "==> $*"; }

usage() {
  cat <<EOF
Uso: $0 [--push] [-m "mensagem"]

  (sem --push)  dry-run: monta o snapshot, mostra git status/diff stat contra o
                clone do espelho, sem commit e sem push.
  --push        commita as mudanças no clone do espelho e faz git push origin main.

Variáveis: PUBLIC_MIRROR_DIR (clone do espelho), SYNC_DRY_SNAPSHOT_ONLY=1 (só snapshot + guardas).
EOF
}

cleanup() {
  local rc=$?
  if (( MIRROR_DIRTY )) && [[ -d "$MIRROR/.git" ]]; then
    echo "Restaurando clone do espelho ao HEAD (snapshot não publicado descartado)..." >&2
    git -C "$MIRROR" reset -q --hard HEAD || true
    git -C "$MIRROR" clean -fdxq || true
  fi
  if [[ -n "$TMP" ]]; then
    rm -rf -- "$TMP"
  fi
  exit "$rc"
}
trap cleanup EXIT

check_tools() {
  local cmd
  for cmd in git rsync sed grep find du mktemp cut wc; do
    command -v "$cmd" >/dev/null 2>&1 || die "ferramenta obrigatória ausente: $cmd"
  done
}

build_snapshot() {
  log "Montando snapshot a partir de $SRC"
  rsync -a \
    --exclude=/.git \
    --exclude=/artefatos/ \
    --exclude=/reports/ \
    --exclude=/.venv/ \
    --exclude=/.pytest_cache/ \
    --exclude=__pycache__/ \
    --exclude='*.pyc' \
    --exclude=/tools/.geocode_cache.json \
    --exclude='*.xcodeproj' \
    "$SRC"/ "$SNAP"/

  local wf
  for wf in "${REMOVED_WORKFLOWS[@]}"; do
    rm -f -- "$SNAP/.github/workflows/$wf"
  done
  log "Workflows com credenciais Apple removidos: ${REMOVED_WORKFLOWS[*]}"

  sanitize_paths
}

# Troca o diretório pessoal (e o diretório do banco de fotos) por placeholders.
# O caminho vem de $HOME em tempo de execução para que este script não contenha
# o caminho literal. Se HOME não estiver em /home/<usuário>, a guarda (c) reprova.
sanitize_paths() {
  case "${HOME:-}" in
    /home/?*) ;;
    *)
      echo "AVISO: HOME='${HOME:-}' não está em /home/<usuário>; a guarda (c) é o único filtro" >&2
      return 0
      ;;
  esac

  local home_re db_re f
  home_re="$(sed_escape "$HOME")"
  db_re="$(sed_escape "$HOME/Documentos/db brasilia")"
  while IFS= read -r -d '' f; do
    sed -i \
      -e "s|$db_re|<db-brasilia>|g" \
      -e "s|$home_re|<home>|g" \
      -- "$f"
  done < <(grep -rIlFZ -e "$HOME" -- "$SNAP" || true)
}

sed_escape() {
  printf '%s' "$1" | sed -e 's/[][\.*^$|]/\\&/g'
}

check_snapshot() {
  local hits rc=0 size_kb files
  log "Rodando guardas no snapshot"

  hits="$(find "$SNAP" -name '*.imageset' ! -name "$ALLOWED_IMAGESET" -print)"
  [[ -z "$hits" ]] || die "guarda (a): imageset além de $ALLOWED_IMAGESET no snapshot:
$hits"

  hits="$(find "$SNAP" \( -name '*.p8' -o -name '*.pem' -o -name '*.key' \
    -o -name '*.mobileprovision' -o -name '.env' -o -name '.env.*' \) -print)"
  [[ -z "$hits" ]] || die "guarda (b): chave, perfil ou .env no snapshot:
$hits"

  hits="$(grep -rlE -- '/home/[a-z]+' "$SNAP")" || rc=$?
  if (( rc == 0 )); then
    die "guarda (c): caminho /home/<usuário> presente após a sanitização:
$hits"
  elif (( rc != 1 )); then
    die "guarda (c): falha ao executar grep (código $rc)"
  fi

  size_kb="$(du -sk "$SNAP" | cut -f1)"
  if (( size_kb > SIZE_WARN_MB * 1024 )); then
    echo "AVISO (e): snapshot com $((size_kb / 1024)) MB, acima de ${SIZE_WARN_MB} MB" >&2
  fi

  # Workflows restantes não podem depender de segredos (credenciais Apple).
  if [[ -d "$SNAP/.github/workflows" ]]; then
    rc=0
    hits="$(grep -rlF -- 'secrets.' "$SNAP/.github/workflows")" || rc=$?
    if (( rc == 0 )); then
      die "guarda (f): workflow restante usa 'secrets.' (credenciais); inclua-o em REMOVED_WORKFLOWS ou remova a dependência de segredos:
$hits"
    elif (( rc != 1 )); then
      die "guarda (f): falha ao executar grep (código $rc)"
    fi
  fi

  files="$(find "$SNAP" -type f | wc -l)"
  log "Guardas OK: $files arquivos, $((size_kb / 1024)) MB no snapshot"
}

check_origin() {
  local fetch_url push_url
  fetch_url="$(git -C "$MIRROR" config --get remote.origin.url || true)"
  push_url="$(git -C "$MIRROR" config --get remote.origin.pushurl || true)"
  [[ -n "$push_url" ]] || push_url="$fetch_url"
  if [[ "$fetch_url" != "$PUBLIC_URL" || "$push_url" != "$PUBLIC_URL" ]]; then
    die "guarda (d): origin de $MIRROR é '$fetch_url' (push: '$push_url'); esperado exatamente $PUBLIC_URL"
  fi
}

prepare_mirror() {
  if [[ -d "$MIRROR/.git" ]]; then
    check_origin
    if [[ -n "$(git -C "$MIRROR" status --porcelain)" ]]; then
      die "clone do espelho tem alterações não commitadas: $MIRROR (apague o diretório e rode de novo)"
    fi
    log "Atualizando clone do espelho: $MIRROR"
    git -C "$MIRROR" pull --ff-only --quiet origin main
  elif [[ -e "$MIRROR" && -n "$(ls -A "$MIRROR")" ]]; then
    die "$MIRROR existe e não é um clone do espelho; use outro PUBLIC_MIRROR_DIR"
  else
    log "Clonando espelho por HTTPS em $MIRROR"
    mkdir -p "$(dirname "$MIRROR")"
    git clone --quiet "$PUBLIC_URL" "$MIRROR"
  fi
}

sync_mirror() {
  log "Sincronizando snapshot para o clone (preservando .git)"
  MIRROR_DIRTY=1
  rsync -a --delete --exclude=/.git "$SNAP"/ "$MIRROR"/
  git -C "$MIRROR" add -A
}

main() {
  while (( $# > 0 )); do
    case "$1" in
      --push) PUSH=1; shift ;;
      -m)
        (( $# >= 2 )) && [[ -n "$2" ]] || die "-m exige uma mensagem não vazia"
        MSG="$2"
        shift 2
        ;;
      -h|--help) usage; exit 0 ;;
      *) usage >&2; die "opção desconhecida: $1" ;;
    esac
  done

  check_tools

  TMP="$(mktemp -d "${TMPDIR:-/tmp}/sync-public-mirror.XXXXXX")"
  SNAP="$TMP/snapshot"
  mkdir -p "$SNAP"
  build_snapshot
  check_snapshot

  if [[ "${SYNC_DRY_SNAPSHOT_ONLY:-0}" == 1 ]]; then
    log "SYNC_DRY_SNAPSHOT_ONLY=1: snapshot montado e validado; sem clone, commit ou push."
    exit 0
  fi

  prepare_mirror
  sync_mirror

  local changed=0 rc=0
  log "Estado do clone do espelho ($MIRROR) após sincronizar:"
  git -C "$MIRROR" diff --cached --quiet || rc=$?
  case "$rc" in
    0) echo "(sem mudanças em relação ao espelho publicado)" ;;
    1)
      changed=1
      git -C "$MIRROR" status --short
      echo
      git -C "$MIRROR" diff --cached --stat
      ;;
    *) die "git diff falhou ao comparar o clone do espelho (código $rc)" ;;
  esac

  if (( ! PUSH )); then
    log "DRY-RUN: nada foi commitado nem enviado. O clone volta ao HEAD ao sair."
    log "Para publicar: $0 --push -m \"mensagem\""
    exit 0
  fi

  if (( changed )); then
    git -C "$MIRROR" var GIT_AUTHOR_IDENT >/dev/null 2>&1 \
      && git -C "$MIRROR" var GIT_COMMITTER_IDENT >/dev/null 2>&1 \
      || die "git sem identidade configurada (user.name/user.email); configure antes de usar --push"
    git -C "$MIRROR" commit -q -m "$MSG"
    MIRROR_DIRTY=0
    log "Commit criado: $(git -C "$MIRROR" log -1 --oneline)"
  else
    MIRROR_DIRTY=0
    log "Sem mudanças novas; envia apenas commits pendentes, se houver"
  fi

  log "git push origin main"
  git -C "$MIRROR" push origin main
  log "Push concluído."
}

main "$@"
