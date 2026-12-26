#!/bin/sh
# TorrentStream: установка и обновление сайта на сервере.
#
#   wget -qO- https://raw.githubusercontent.com/mtapkanov/torrent-stream.releases/master/install.sh | sh
#   (на macOS вместо wget -qO- напиши curl -fsSL)
#
# Версия по умолчанию последняя, другую можно указать в конце: ... | sh -s -- 1.0.0
# Папка: /opt/torrentstream для root, иначе ~/torrentstream. Своя - через TORRENTSTREAM_DIR. Некоторым Docker
# (например, из snap) /opt недоступна даже от root, тогда это torrentstream-site в домашней папке того, кто вызвал sudo.
# Образы закрытые: понадобится токен Docker Hub с правом чтения. Он сохранится в .env (DOCKERHUB_TOKEN), поэтому для
# установки на другую машину достаточно положить этот .env рядом.
#
# Если в папке, откуда запущена команда, лежит .env с настройками сайта, скрипт возьмёт их оттуда и спросит только
# недостающее. Повторный запуск обновляет сайт. Если TorrentStream уже запущен на этой машине из другой папки, скрипт
# предложит продолжить с его данными.
set -eu

# Всё в функции: если скачивание оборвётся, половина скрипта не выполнится.
main() {
  image=${TORRENTSTREAM_IMAGE:-marat2785/torrentstream.cinema}
  user=${image%%/*}
  version=${1:-latest}
  version=${version#v}
  case $version in *[!0-9A-Za-z.-]*) fail "Неверная версия: $version" ;; esac
  if [ "$(id -u)" = 0 ]; then dir=/opt/torrentstream; else dir=$HOME/torrentstream; fi
  (: < /dev/tty) 2> /dev/null || fail "Нужен терминал: скрипт задаёт вопросы. По SSH подключись с ключом -t."

  if ! command -v docker > /dev/null; then install_docker; fi
  spare=
  if [ -n "${TORRENTSTREAM_DIR:-}" ]; then
    dir=$TORRENTSTREAM_DIR
  elif [ "$(id -u)" = 0 ] && [ ! -f "$dir/VERSION" ]; then
    spare=$(home_dir)
    # Прошлый запуск уже выбрал домашнюю папку.
    if [ -n "$spare" ] && [ -f "$spare/VERSION" ]; then dir=$spare; spare=; fi
  fi
  check_free
  docker info > /dev/null 2>&1 || fail "Docker не запущен или нет прав на него. Запусти Docker или повтори через sudo sh."
  docker compose version > /dev/null 2>&1 || fail "Нет Docker Compose v2: https://docs.docker.com/compose/install/linux/"
  compose=$(docker compose version --short); compose=${compose#v}
  major=${compose%%.*}; minor=${compose#*.}; minor=${minor%%.*}
  if [ "$major" -lt 2 ] || { [ "$major" -eq 2 ] && [ "$minor" -lt 24 ]; }; then
    fail "Нужен Docker Compose 2.24 или новее, установлен $compose."
  fi

  from=$(pwd -P)
  token=
  echo "Скачиваю TorrentStream ($version)..."
  if ! docker pull -q "$image:server-$version" > /dev/null 2>&1; then
    token=$(saved_token "$dir/.env")
    [ -n "$token" ] || token=$(saved_token "$from/.env")
    if [ -z "$token" ] || ! login; then
      [ -z "$token" ] || echo "Токен из .env больше не подходит."
      ask_token
      login || fail "Войти не удалось: проверь токен."
    fi
    docker pull -q "$image:server-$version" > /dev/null || fail "Версия $version не найдена."
  fi

  container=$(docker create "$image:server-$version" none)
  if [ -n "$spare" ] && ! unpack 2> /dev/null; then
    rmdir "$dir" 2> /dev/null || true
    echo "Docker не может писать в $dir, ставлю в $spare."
    dir=$spare
    check_free
  fi
  unpack || { docker rm "$container" > /dev/null; fail "Не удалось записать файлы в $dir. Укажи другую папку: ... | sudo TORRENTSTREAM_DIR=/home/имя/torrentstream-site sh"; }
  docker rm "$container" > /dev/null

  cd "$dir"
  # И при прерванной настройке: ответы к этому моменту уже в .env.
  trap save_token EXIT
  trap 'exit 1' INT TERM
  TORRENTSTREAM_FROM=$from ./setup.sh
  save_token
  ./deploy.sh "$(cat VERSION)"
  clean_images "$(cat VERSION)"
  echo "Папка: $dir. Журналы: cd $dir && docker compose logs cinema-api"
  echo "При первом запуске в этом журнале лежит одноразовая ссылка для создания администратора."
}

fail() { echo "$1" >&2; exit 1; }

# Чужие файлы не перезаписываем: в папке с .env, но без VERSION, стоит что-то другое, например запуск из исходников.
check_free() {
  if [ -f "$dir/.env" ] && [ ! -f "$dir/VERSION" ]; then
    fail "Папка $dir уже занята. Укажи другую: ... | sudo TORRENTSTREAM_DIR=/путь/к/папке sh"
  fi
}

unpack() { mkdir -p "$dir" && docker cp "$container:/server/." "$dir" > /dev/null; }

home_dir() {
  [ -n "${SUDO_USER:-}" ] || return 0
  home=$(getent passwd "$SUDO_USER" | cut -d: -f6)
  case $home in /home/*) echo "$home/torrentstream-site" ;; esac
}

# После успешного запуска: образы прошлых версий сайта и собранные из исходников этой же установкой. Чужие образы,
# тома и данные не трогаем. Образ, который нужен хоть одному контейнеру, Docker без -f не удалит.
clean_images() {
  project=$(sed -n 's/^COMPOSE_PROJECT_NAME=//p' .env | tail -n 1 | tr -d "'\"")
  count=0
  for old in $(
    docker images "$image" --format '{{.Tag}} {{.ID}}' | while read -r tag id; do
      case $tag in
        *-"$1" | server-latest) ;;
        "<none>") echo "$id" ;;
        *) echo "$image:$tag" ;;
      esac
    done
    if [ -n "$project" ]; then
      docker images --filter "label=com.docker.compose.project=$project" --format '{{.Repository}}:{{.Tag}}' | grep -v '<none>' || true
      # Безымянные остаются от пересборок. Новый Docker показывает их только по отдельному запросу.
      docker images -q --filter dangling=true --filter "label=com.docker.compose.project=$project"
      for service in cinema-api media-cache torrent-engine transcoder notifications chat web; do
        docker images "$project-$service" --format '{{.Repository}}:{{.Tag}}' | grep -v '<none>' || true
      done
    fi
  ); do
    if docker rmi "$old" > /dev/null 2>&1; then count=$((count + 1)); fi
  done
  [ "$count" = 0 ] || echo "Удалил старые образы TorrentStream: $count."
}

saved_token() { [ ! -f "$1" ] || sed -n 's/^DOCKERHUB_TOKEN=//p' "$1" | tail -n 1 | tr -d "'\""; }

ask_token() {
  echo "Нужен токен Docker Hub аккаунта $user с правом Read-only: Account settings → Personal access tokens."
  trap 'stty echo < /dev/tty' EXIT
  trap 'exit 1' INT TERM
  printf 'Токен (ввод не показывается): ' > /dev/tty
  stty -echo < /dev/tty
  IFS= read -r token < /dev/tty || token=
  stty echo < /dev/tty
  echo > /dev/tty
  trap - EXIT INT TERM
  case $token in "" | *[!0-9A-Za-z_-]*) fail "Это не похоже на токен." ;; esac
}

login() { printf '%s' "$token" | docker login -u "$user" --password-stdin > /dev/null 2>&1; }

save_token() {
  if [ -z "$token" ] || [ ! -f .env ] || [ "$(saved_token .env)" = "$token" ]; then return 0; fi
  settings=$(sed '/^DOCKERHUB_TOKEN=/d' .env)
  printf "%s\nDOCKERHUB_TOKEN='%s'\n" "$settings" "$token" > .env
}

install_docker() {
  [ "$(uname -s)" = Linux ] || fail "Сначала установи Docker: https://docs.docker.com/get-docker/"
  [ "$(id -u)" = 0 ] || fail "Docker не установлен. Повтори через sudo sh, чтобы поставить его."
  printf 'Docker не установлен. Поставить официальным скриптом get.docker.com? [y/N] ' > /dev/tty
  read -r answer < /dev/tty
  case $answer in y | Y | yes | д | Д | да) ;; *) fail "Без Docker сайт не запустить." ;; esac
  script=$(mktemp)
  if command -v wget > /dev/null; then wget -qO "$script" https://get.docker.com; else curl -fsSL https://get.docker.com -o "$script"; fi
  sh "$script"
  rm -f "$script"
}

main "$@"
