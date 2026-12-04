# setup-v1

Одна команда для установки n8n на Ubuntu: Docker Compose, PostgreSQL и Caddy с автоматическим HTTPS. После установки вся работа с workflow выполняется в интерфейсе n8n. Node.js, pnpm и инструменты разработки на сервер не устанавливаются.

## Какой сервер взять

Для личных автоматизаций: **Ubuntu 24.04 LTS, 2 vCPU, 4 ГБ RAM, 40–60 ГБ SSD, публичный IP**. Это практический стартовый размер, а не гарантированный минимум для любого workflow. Для больших файлов, тяжёлых Code nodes и нескольких параллельных задач: 4 vCPU, 8 ГБ RAM и от 80 ГБ SSD.

Установщик поддерживает Ubuntu 22.04, 24.04 и 26.04 LTS с systemd на amd64/arm64. На хосте нужны доступ в интернет и root либо sudo.

## Установка одной командой

Репозиторий: [Dmitriy129/setup-v1](https://github.com/Dmitriy129/setup-v1). В команде замените `n8n.example.com` на свой домен.

До запуска:

1. Создайте DNS-запись **A** для домена на IPv4 сервера. Если есть AAAA, она тоже должна указывать на этот сервер с работающим IPv6; иначе удалите её.
2. Откройте входящие **TCP 80 и 443** в firewall провайдера и на сервере. Они должны быть свободны. SSH-порт оставьте доступным. Для запросов к реестрам образов и центру сертификации нужен исходящий HTTPS.
3. Дождитесь применения DNS. Если используете Cloudflare, на этапе установки используйте режим **DNS only**.

Выполните на сервере (для скачивания нужен `curl`):

```bash
curl -fsSL --retry 3 https://raw.githubusercontent.com/Dmitriy129/setup-v1/main/bootstrap.sh -o bootstrap.sh && sudo bash bootstrap.sh n8n.example.com
```

Весь подготовительный код находится в `bootstrap.sh`: он скачивает `install.sh` и запускает установку с PostgreSQL и часовым поясом Europe/Moscow по умолчанию. Оба скрипта выполняются только после успешного полного скачивания. Если вы уже root, можно убрать `sudo`.

Если на минимальном образе Ubuntu нет `curl`, сначала выполните `sudo apt-get update && sudo apt-get install -y ca-certificates curl`.

По завершении откройте **`https://ВАШ_ДОМЕН`**, создайте владельца n8n и начинайте собирать workflow. Это штатная первичная регистрация n8n. Не оставляйте новую инсталляцию с незавершённой регистрацией владельца.

Установщик:

- Скачивает репозиторий в `/opt/setup-v1`.
- Создаёт `.env` с независимыми случайными паролями и ключами, права `600`.
- Устанавливает Docker Engine и Compose plugin из официального apt-репозитория Docker, если Docker отсутствует.
- Включает автозагрузку Docker и запускает контейнеры.
- Ждёт готовности n8n и PostgreSQL, затем проверяет HTTPS с проверкой доверия сертификату. Сообщение «Готово» появляется только после успешной проверки.

Caddy сам получает и продлевает сертификат, HTTP перенаправляет на HTTPS. Проверка установщика обращается к Caddy на этом сервере с вашим доменом и SNI; доступность из внешней сети также зависит от DNS и firewall.

## Что внутри

| Сервис | Назначение | Порты на сервере |
| --- | --- | --- |
| `caddy` | Входящий HTTP/HTTPS, сертификаты и проксирование | 80, 443 |
| `n8n` | Интерфейс, workflow, подключения и расписания | Не публикуются |
| `runners` | Исполнение Code nodes, созданных в интерфейсе n8n | Не публикуются |
| `postgres` | База n8n, отдельный контейнер | Не публикуются |

Контейнер `runners` — штатная часть n8n для Code nodes; отдельного проекта со своими скриптами здесь нет. Его версия совпадает с версией n8n.

Данные n8n, PostgreSQL и Caddy находятся в именованных Docker-томах. Для PostgreSQL n8n использует отдельного пользователя без superuser-прав. В интернет опубликован только Caddy. Контейнеры не получают Docker socket или доступ к файловой системе хоста, кроме необходимых конфигураций.

Логи Docker ротируются: до трёх файлов по 10 МБ на сервис. История завершённых запусков n8n очищается по сроку 7 дней и лимиту 10 000 записей; workflow и credentials при этом сохраняются. Настройки очистки находятся в `compose.yaml`.

Для каждого сервиса установлено `restart: unless-stopped`: после перезагрузки сервера и запуска Docker он поднимется автоматически. Если вручную выполнить `docker compose stop`, контейнеры останутся остановленными до `docker compose up -d`. После `down` их тоже нужно создать командой `up`.

## Параметры

`bootstrap.sh` принимает домен первым аргументом, затем необязательные параметры `--repo`, `--ref`, `--modules`, `--timezone`, `--dir`. Например:

```bash
sudo bash bootstrap.sh n8n.example.com --timezone UTC --modules postgres
```

Он использует `Dmitriy129/setup-v1` и `main` по умолчанию и передаёт параметры основному установщику:

| Параметр `install.sh` | Значение |
| --- | --- |
| `--repo OWNER/REPO` | Публичный GitHub-репозиторий, обязательный |
| `--ref main` | Ветка или тег; тот же ref должен быть в URL скачивания |
| `--domain n8n.example.com` | Ваш домен, обязательный для первой установки |
| `--dir /opt/setup-v1` | Каталог установки |
| `--timezone Europe/Moscow` | Часовой пояс расписаний и контейнеров |
| `--modules postgres` | Модули через запятую; PostgreSQL включён по умолчанию |

Для воспроизводимой установки опубликуйте релизный тег, замените `main` в URL скачивания на него и добавьте `--ref ИМЯ_ТЕГА` к запуску `bootstrap.sh`. При использовании форка также измените репозиторий в URL и передайте `--repo OWNER/REPO`. Версии n8n, Caddy и PostgreSQL уже зафиксированы в сгенерированном `.env`; повторная установка не меняет их.

`--modules none` позволяет **при первой установке** использовать встроенную SQLite без PostgreSQL. Основной рекомендуемый сценарий — PostgreSQL. Изменять тип базы повторным запуском нельзя: это требует отдельной миграции workflow и credentials, которую установщик намеренно не выполняет.

Повторный запуск с тем же каталогом сохраняет данные, ключи и пароли и использует существующий checkout. Он **не выполняет git pull/reset** и не заменяет ваши изменения; `--ref` при этом не применяется. Если установка прервалась, исправьте указанную ошибку и повторите команду.

## Управление

Все команды выполняются из каталога установки:

```bash
cd /opt/setup-v1
sudo docker compose ps
sudo docker compose logs -f --tail=100 n8n
sudo docker compose logs -f --tail=100 caddy
sudo docker compose restart n8n
```

Чтобы проверить готовность и HTTPS повторно:

```bash
sudo bash scripts/start.sh
```

Смена домена после настройки его DNS:

```bash
sudo bash scripts/configure.sh --domain new-n8n.example.com
sudo bash scripts/start.sh
```

После смены домена проверьте callback URL в OAuth-приложениях и webhook URL у внешних сервисов.

## Обновление и сохранность данных

Перед обновлением сохраняйте `.env`, логический dump PostgreSQL и том `n8n_data`. Ключ `N8N_ENCRYPTION_KEY` необходим для расшифровки сохранённых подключений. Потеря этого ключа не исправляется восстановлением одной только базы.

Пример резервной копии для стандартной установки с PostgreSQL (на время копирования n8n остановлен):

```bash
cd /opt/setup-v1
sudo bash <<'BACKUP'
set -euo pipefail
umask 077
backup="backups/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$backup"
docker compose stop n8n runners
trap 'docker compose start n8n runners' EXIT
cp .env "$backup/env"
docker compose exec -T postgres pg_dump -U postgres -d n8n -Fc > "$backup/n8n.dump"
docker cp "$(docker compose ps -aq n8n)":/home/node/.n8n "$backup/n8n-data"
BACKUP
```

Скопируйте backup на другой носитель/сервер. Для новых модулей добавляйте резервное копирование их данных. Для варианта SQLite логический dump PostgreSQL не нужен: база входит в `n8n_data`, который копируют при остановленном n8n. Сертификаты Caddy можно перевыпустить; для полного переноса дополнительно сохраняйте `caddy_data` и `caddy_config`.

Обновляйте код командой `sudo git pull --ff-only` из каталога проекта. После изучения release notes вручную измените версии образов в `.env`, затем выполните `sudo bash scripts/start.sh`. n8n и runners используют общую переменную `N8N_VERSION`. Обновления не запускаются автоматически.

**Не меняйте major-версию PostgreSQL простой заменой тега:** требуется dump/restore либо pg_upgrade. Не меняйте `PGDATA` на существующей установке. Изменение пароля в `.env` само по себе не изменяет пароль уже созданной базы.

**Не выполняйте `docker compose down -v`, `docker volume prune` и не удаляйте `.env` для «переустановки»: это может уничтожить данные или доступ к credentials.** Смена `COMPOSE_PROJECT_NAME` также создаёт другой набор томов.

## Как добавить модуль

Создайте `modules/ИМЯ/compose.yaml` с дополнительными сервисами, томами и нужными переменными. Пути внутри Compose-модулей указываются относительно корневого `compose.yaml`. Для постоянно работающих сервисов добавляйте `restart: unless-stopped`, healthcheck и ограничение логов. Подключайте их к `backend`, если n8n должен обращаться к ним по имени сервиса.

После добавления, например, модуля `redis`:

```bash
sudo bash scripts/configure.sh --modules postgres,redis
sudo bash scripts/start.sh
```

Модуль должен реально существовать в репозитории. Сейчас реализован только `postgres`. Список активных Compose-файлов сохраняется в `.env`, поэтому обычный `docker compose` автоматически использует выбранные модули. Пользовательские переменные в `.env` сохраняются при повторной конфигурации. Не экспортируйте конфликтующие `COMPOSE_FILE`, `COMPOSE_PROJECT_NAME` или секреты в окружение shell: Compose отдаёт окружению приоритет над `.env`.

Удаление модуля из списка не удаляет автоматически его контейнеры и данные. Остановите его сервисы вручную; тома удаляйте только осознанно после backup.

## Проверки проекта

```bash
bash tests/check.sh
```

Для этих проверок на машине разработчика нужны Python 3 и Docker CLI с Compose; Docker daemon не требуется. На целевом сервере Python не нужен. Проверяются синтаксис Bash, параметры, права `.env`, сохранение секретов, отказ от неявной смены базы и обе конфигурации Compose.

GitHub Actions дополнительно запускает реальные контейнеры для PostgreSQL и SQLite, проверяет готовность n8n и сохранность тома при пересоздании контейнера. Выпуск публичного TLS-сертификата проверяется установщиком на целевом сервере с реальным доменом.

Для первой публикации создайте пустой публичный репозиторий и выполните в этом проекте:

```bash
git init -b main
git add .
git commit -m "Initialize n8n Docker setup"
git remote add origin https://github.com/YOUR_GITHUB/setup-v1.git
git push -u origin main
```

## Если установка остановилась

- **HTTPS не готов:** проверьте A/AAAA и TCP 80/443, затем `sudo docker compose logs --tail=100 caddy`. Если домен имеет CAA-записи, они должны разрешать используемый Caddy центр сертификации.
- **Порт уже занят:** освободите 80/443 от другого прокси или веб-сервера. Установщик не удаляет чужие сервисы.
- **n8n не готов:** `sudo docker compose logs --tail=100 n8n postgres runners` и `sudo docker compose ps`.
- **Docker есть, Compose отсутствует:** установите Compose plugin для своего Docker. Существующую инсталляцию Docker установщик не заменяет автоматически.
- **Ошибка скачивания образа:** проверьте доступ к Docker Hub и `docker.n8n.io`, корректность версии в `.env`, затем повторите запуск.

Firewall хоста установщик не изменяет. Опубликованные Docker-порты могут обходить правила UFW; используйте firewall провайдера или согласованные правила Docker. Не публикуйте порты PostgreSQL и n8n без отдельной необходимости.

## Документация компонентов

- [Docker Engine на Ubuntu](https://docs.docker.com/engine/install/ubuntu/)
- [Автозапуск контейнеров](https://docs.docker.com/engine/containers/start-containers-automatically/)
- [n8n: Docker Compose](https://docs.n8n.io/deploy/host-n8n/install-options/install-using-docker-compose.md)
- [n8n: task runners](https://docs.n8n.io/deploy/host-n8n/configure-n8n/set-up-task-runners.md)
- [n8n: URL за reverse proxy](https://docs.n8n.io/deploy/host-n8n/configure-n8n/basic-configuration/configuration-examples/configure-webhook-urls-with-reverse-proxy.md)
- [Caddy: автоматический HTTPS](https://caddyserver.com/docs/automatic-https)

