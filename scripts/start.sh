#!/usr/bin/env bash
set -Eeuo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/lib.sh
source "$ROOT/scripts/lib.sh"
cd "$ROOT"
[[ -f .env ]] || die 'Сначала выполните bash scripts/configure.sh --domain n8n.example.com'
docker compose config --quiet
docker compose pull
docker compose up -d --wait --wait-timeout 240
docker compose ps
url=$(env_get PUBLIC_URL)
log "Ожидаю действительный TLS-сертификат и ответ n8n: $url"
domain=$(env_get DOMAIN)
for ((attempt=1; attempt<=36; attempt++)); do
  # Connect to this host, not some other server in stale DNS; verify TLS normally.
  if curl --noproxy '*' --resolve "$domain:443:127.0.0.1" --proto '=https' \
    -fsS --connect-timeout 3 --max-time 5 "$url/healthz/readiness" >/dev/null 2>&1; then
    log "Готово: $url — HTTPS работает. Откройте адрес и создайте владельца n8n."
    exit 0
  fi
  sleep 5
done
die "HTTPS пока недоступен. Проверьте DNS A/AAAA, TCP 80/443 и sudo docker compose logs --tail=100 caddy. Контейнеры сохранены; после исправления повторите bash scripts/start.sh."

