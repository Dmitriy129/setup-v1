#!/usr/bin/env bash
set -Eeuo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/lib.sh
source "$ROOT/scripts/lib.sh"
[[ $EUID -eq 0 ]] || die 'Запустите через sudo'
[[ -f /etc/os-release ]] || die 'Нужна Ubuntu LTS с systemd'
# shellcheck source=/dev/null
source /etc/os-release
[[ "$ID" == ubuntu ]] || die 'Автоустановка поддерживает только Ubuntu'
case "$VERSION_ID" in 22.04|24.04|26.04) ;; *) die 'Поддерживаются Ubuntu 22.04 / 24.04 / 26.04 LTS' ;; esac
case "$(dpkg --print-architecture)" in amd64|arm64) ;; *) die 'Нужна архитектура amd64 или arm64' ;; esac
[[ -d /run/systemd/system ]] || die 'Нужен сервер с systemd'

if command -v docker >/dev/null 2>&1; then
  docker compose version >/dev/null 2>&1 || die 'Docker уже установлен, но отсутствует Compose v2 plugin; установите его и повторите'
  log 'Использую установленный Docker'
else
  for package in docker.io docker-compose docker-compose-v2 docker-doc docker-buildx podman-docker containerd runc; do
    if dpkg-query -W -f='${Status}' "$package" 2>/dev/null | grep -q 'install ok installed'; then
      die "Обнаружен конфликтующий пакет $package; согласуйте его удаление вручную"
    fi
  done
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y ca-certificates curl
  install -m 0755 -d /etc/apt/keyrings
  curl --proto '=https' --tlsv1.2 -fsSL --retry 3 https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod 0644 /etc/apt/keyrings/docker.asc
  cat > /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${UBUNTU_CODENAME:-$VERSION_CODENAME}
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
  apt-get update
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi
systemctl enable --now docker.service containerd.service
docker info >/dev/null
docker compose up --help | grep -q -- '--wait' || die 'Обновите Docker Compose: требуется поддержка up --wait'
log 'Docker запущен и добавлен в автозагрузку'

