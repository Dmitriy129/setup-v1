#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/lib.sh
source "$ROOT/scripts/lib.sh"
cd "$ROOT"

usage() {
  cat <<'HELP'
Usage: bash scripts/configure.sh --domain n8n.example.com
       [--modules postgres | --modules none] [--timezone Europe/Moscow]

Creates/updates .env only; does not install packages or start containers.
Default modules: postgres. Existing settings and secrets are preserved.
HELP
}

domain='' modules='' timezone=''
while (($#)); do
  case "$1" in
    --domain|--modules|--timezone)
      (($# >= 2)) && [[ -n "$2" && "$2" != --* ]] || die "Нет значения для $1"
      case "$1" in
        --domain) domain=$2 ;;
        --modules) modules=$2 ;;
        --timezone) timezone=$2 ;;
      esac
      shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Неизвестный параметр: $1" ;;
  esac
done

[[ ! -L .env ]] || die '.env не должен быть символической ссылкой'
domain=${domain:-$(env_get DOMAIN)}
domain=$(printf '%s' "$domain" | tr '[:upper:]' '[:lower:]')
valid_domain "$domain" || die 'Укажите --domain: публичный домен без https://, пути или порта (IDN — в punycode)'
modules=${modules:-$(env_get SETUP_MODULES)}
modules=${modules:-postgres}
timezone=${timezone:-$(env_get TIMEZONE)}
timezone=${timezone:-Europe/Moscow}
[[ "$timezone" =~ ^[A-Za-z0-9_+/-]+$ && "$timezone" != *..* && -f "/usr/share/zoneinfo/$timezone" ]] || die "Некорректная timezone: $timezone"

compose_files=compose.yaml
if [[ "$modules" != none ]]; then
  [[ "$modules" =~ ^[a-z][a-z0-9-]*(,[a-z][a-z0-9-]*)*$ ]] || die 'Модули задаются через запятую, без пробелов'
  selected=()
  IFS=, read -r -a selected <<< "$modules"
  seen=,
  for module in "${selected[@]}"; do
    [[ "$seen" != *",$module,"* ]] || die "Модуль повторяется: $module"
    [[ -f "modules/$module/compose.yaml" ]] || die "Не найден modules/$module/compose.yaml"
    seen+="$module,"
    compose_files+=":modules/$module/compose.yaml"
  done
fi

old_modules=$(env_get SETUP_MODULES)
if [[ -f .env ]]; then
  [[ -n "$old_modules" ]] || die 'Существующий .env не создан этим установщиком; перенесите настройки вручную'
  # Changing DB_TYPE does not migrate workflows or credentials.
  if has_module "$old_modules" postgres; then old_db=postgres; else old_db=sqlite; fi
  if has_module "$modules" postgres; then new_db=postgres; else new_db=sqlite; fi
  [[ "$old_db" == "$new_db" ]] || die 'Смена SQLite/Postgres требует миграции данных; автоматическое переключение запрещено'
fi

public_url="https://$domain"

mkdir .setup.lock 2>/dev/null || die 'Конфигурация уже выполняется; если процесс завершён, удалите .setup.lock'
temp=$(mktemp "$ROOT/.env.XXXXXX")
trap 'rm -f -- "$temp" "$temp.next"; rmdir "$ROOT/.setup.lock"' EXIT
if [[ -f .env ]]; then cp .env "$temp"; fi

for pair in "SETUP_MODULES=$modules" "COMPOSE_FILE=$compose_files" \
  "COMPOSE_PATH_SEPARATOR=:" "DOMAIN=$domain" "TIMEZONE=$timezone" \
  "PUBLIC_URL=$public_url"; do
  env_set "${pair%%=*}" "${pair#*=}" "$temp"
done

# Explicit image versions: rerunning the installer must not upgrade databases.
for pair in 'COMPOSE_PROJECT_NAME=setup-v1' 'N8N_VERSION=3.4.4' \
  'CADDY_VERSION=2.11.9-alpine' 'POSTGRES_VERSION=18.7-alpine'; do
  key=${pair%%=*}
  [[ -n "$(env_get "$key" "$temp")" ]] || env_set "$key" "${pair#*=}" "$temp"
done

for key in N8N_ENCRYPTION_KEY RUNNERS_AUTH_TOKEN POSTGRES_PASSWORD N8N_DB_PASSWORD; do
  value=$(env_get "$key" "$temp")
  if [[ -z "$value" ]]; then
    [[ ! -f .env ]] || die "В .env отсутствует $key; восстановите из backup, не генерируйте заново"
    value=$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')
    env_set "$key" "$value" "$temp"
  fi
done
chmod 600 "$temp"
mv "$temp" .env
log "Конфигурация готова: $public_url; модули: $modules. Секреты сохранены в .env (600)."

