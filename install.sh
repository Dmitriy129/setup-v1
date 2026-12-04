#!/usr/bin/env bash
# Standalone bootstrap, downloaded from your public GitHub repository.
set -Eeuo pipefail
fail() { printf 'Ошибка: %s\n' "$*" >&2; exit 1; }
usage() {
  cat <<'HELP'
Usage: sudo bash install.sh --repo OWNER/REPO [--ref main] [--dir /opt/setup-v1]
       --domain n8n.example.com [--modules postgres] [--timezone Europe/Moscow]

Downloads a public GitHub repository, configures it, installs Docker on Ubuntu
LTS and starts Compose. Existing checkouts are reused, never reset or pulled.
Use the SAME --ref in the raw download URL and here. --ref accepts a branch/tag.
HELP
}
repo='' ref=main target=/opt/setup-v1
configure_args=()
while (($#)); do
  case "$1" in
    --repo|--ref|--dir|--domain|--modules|--timezone)
      (($# >= 2)) && [[ -n "$2" && "$2" != --* ]] || fail "Нет значения для $1"
      case "$1" in
        --repo) repo=$2 ;;
        --ref) ref=$2 ;;
        --dir) target=$2 ;;
        *) configure_args+=("$1" "$2") ;;
      esac
      shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) fail "Неизвестный параметр: $1" ;;
  esac
done
[[ "$repo" =~ ^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9][A-Za-z0-9._-]*$ && "$repo" != *.git ]] || fail 'Укажите --repo OWNER/REPO без .git'
[[ "$ref" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ && "$ref" != *..* ]] || fail 'Некорректный --ref'
[[ "$target" =~ ^/[A-Za-z0-9_/-]+$ && "$target" != / && "$target" != */ ]] || fail '--dir должен быть абсолютным путём без пробелов и завершающего /'
[[ $EUID -eq 0 ]] || fail 'Запустите через sudo'
[[ -f /etc/os-release ]] || fail 'Нужна Ubuntu LTS'
# shellcheck source=/dev/null
source /etc/os-release
[[ "$ID" == ubuntu ]] || fail 'Автоустановка поддерживает только Ubuntu'
case "$VERSION_ID" in 22.04|24.04|26.04) ;; *) fail 'Поддерживаются Ubuntu 22.04 / 24.04 / 26.04 LTS' ;; esac
[[ -d /run/systemd/system ]] || fail 'Нужен systemd'

export DEBIAN_FRONTEND=noninteractive
if ! command -v git >/dev/null 2>&1 || ! command -v curl >/dev/null 2>&1; then
  apt-get update
  apt-get install -y ca-certificates curl git
fi
url="https://github.com/$repo.git"
if [[ -e "$target" ]]; then
  [[ -d "$target/.git" && ! -L "$target" ]] || fail "$target уже существует и не является checkout проекта"
  [[ "$(git -C "$target" remote get-url origin)" == "$url" ]] || fail 'В каталоге другой репозиторий'
  printf '[setup-v1] Использую существующий checkout без обновления: %s (--ref не применяется)\n' "$target"
else
  mkdir -p -- "$(dirname -- "$target")"
  staging=$(mktemp -d "$(dirname -- "$target")/.setup-v1.XXXXXX")
  trap 'rm -rf -- "$staging"' EXIT
  git clone --depth 1 --branch "$ref" -- "$url" "$staging"
  mv -- "$staging" "$target"
  trap - EXIT
fi
[[ -f "$target/compose.yaml" && -f "$target/scripts/configure.sh" ]] || fail 'В репозитории нет файлов setup-v1'
bash "$target/scripts/configure.sh" "${configure_args[@]}"
bash "$target/scripts/install-docker.sh"
bash "$target/scripts/start.sh"

