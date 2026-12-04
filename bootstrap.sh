#!/usr/bin/env bash
# Download the full installer before running it; usable without a checkout.
set -Eeuo pipefail

fail() { printf 'Ошибка: %s\n' "$*" >&2; exit 1; }
usage() {
  cat <<'HELP'
Usage: sudo bash bootstrap.sh DOMAIN [--repo OWNER/REPO] [--ref main]
       [--modules postgres] [--timezone Europe/Moscow] [--dir /opt/setup-v1]

Example: sudo bash bootstrap.sh n8n.example.com
Default repository: Dmitriy129/setup-v1. Default ref: main.
HELP
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  ''|-*) usage >&2; exit 1 ;;
esac
domain=$1
shift
repo=Dmitriy129/setup-v1
ref=main
install_args=()
while (($#)); do
  case "$1" in
    --repo|--ref|--modules|--timezone|--dir)
      (($# >= 2)) && [[ -n "$2" && "$2" != --* ]] || fail "Нет значения для $1"
      case "$1" in
        --repo) repo=$2 ;;
        --ref) ref=$2 ;;
        *) install_args+=("$1" "$2") ;;
      esac
      shift 2 ;;
    *) fail "Неизвестный параметр: $1" ;;
  esac
done
[[ "$domain" =~ ^[A-Za-z0-9.-]+$ && "$domain" == *.* ]] || fail 'Укажите домен без https://, пути или порта'
[[ "$repo" =~ ^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9][A-Za-z0-9._-]*$ && "$repo" != *.git ]] || fail 'Укажите --repo OWNER/REPO без .git'
[[ "$ref" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ && "$ref" != *..* ]] || fail 'Некорректный --ref'
[[ $EUID -eq 0 ]] || fail 'Запустите через sudo bash bootstrap.sh DOMAIN'

if ! command -v curl >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y ca-certificates curl
fi

installer=$(mktemp)
trap 'rm -f -- "$installer"' EXIT
curl --proto '=https' --tlsv1.2 -fsSL --retry 3 \
  "https://raw.githubusercontent.com/$repo/$ref/install.sh" -o "$installer"
bash "$installer" --repo "$repo" --ref "$ref" --domain "$domain" "${install_args[@]}"

