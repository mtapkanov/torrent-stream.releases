#!/bin/sh
# TorrentStream: установка и обновление сайта на сервере.
#
#   wget -qO- https://raw.githubusercontent.com/mtapkanov/torrent-stream.releases/master/install.sh | sh
#
# Версия по умолчанию последняя, другую можно указать в конце: ... | sh -s -- 1.0.0
# Папка: /opt/torrentstream для root, иначе ~/torrentstream. Своя - через TORRENTSTREAM_DIR.
# Образы закрытые: понадобится токен Docker Hub с правом чтения.
#
# Если в папке, откуда запущена команда, лежит .env с настройками сайта, скрипт возьмёт их оттуда и спросит только
# недостающее. Уже установленный сайт сохраняет свой .env.
set -eu

# Всё в функции: если скачивание оборвётся, половина скрипта не выполнится.
main() {
  image=${TORRENTSTREAM_IMAGE:-marat2785/torrentstream.cinema}
  user=${image%%/*}
  version=${1:-latest}
  version=${version#v}
  case $version in *[!0-9A-Za-z.-]*) fail "Неверная версия: $version" ;; esac
  if [ "$(id -u)" = 0 ]; then dir=/opt/torrentstream; else dir=$HOME/torrentstream; fi
  dir=${TORRENTSTREAM_DIR:-$dir}
  (: < /dev/tty) 2> /dev/null || fail "Нужен терминал: скрипт задаёт вопросы. По SSH подключись с ключом -t."

  if ! command -v docker > /dev/null; then install_docker; fi
  docker info > /dev/null 2>&1 || fail "Docker не запущен или нет прав на него. Запусти Docker или повтори через sudo sh."
  docker compose version > /dev/null 2>&1 || fail "Нет Docker Compose v2: https://docs.docker.com/compose/install/linux/"
  compose=$(docker compose version --short); compose=${compose#v}
  major=${compose%%.*}; minor=${compose#*.}; minor=${minor%%.*}
  if [ "$major" -lt 2 ] || { [ "$major" -eq 2 ] && [ "$minor" -lt 24 ]; }; then
    fail "Нужен Docker Compose 2.24 или новее, установлен $compose."
  fi

  echo "Скачиваю TorrentStream ($version)..."
  if ! docker pull -q "$image:server-$version" > /dev/null 2>&1; then
    echo "Вход в Docker Hub как $user: вместо пароля вставь токен с правом чтения."
    docker login -u "$user" < /dev/tty || fail "Войти не удалось."
    docker pull -q "$image:server-$version" > /dev/null || fail "Версия $version не найдена."
  fi

  mkdir -p "$dir"
  if [ -f .env ] && [ "$(pwd -P)" != "$(cd "$dir" && pwd -P)" ]; then
    if [ -f "$dir/.env" ]; then
      echo "Настройки уже есть в $dir/.env, файл .env из этой папки не использую."
    elif grep -qE '^(TMDB_API_KEY|POSTGRES_PASSWORD)=' .env; then
      (umask 077; cat .env > "$dir/.env")
      echo "Беру настройки из $(pwd)/.env"
    fi
  fi
  container=$(docker create "$image:server-$version" none)
  docker cp "$container:/server/." "$dir" > /dev/null || { docker rm "$container" > /dev/null; fail "Не удалось записать файлы в $dir."; }
  docker rm "$container" > /dev/null

  cd "$dir"
  ./setup.sh
  ./deploy.sh "$(cat VERSION)"
  echo "Папка: $dir. Журналы: cd $dir && docker compose logs cinema-api"
  echo "При первом запуске в этом журнале лежит одноразовая ссылка для создания администратора."
}

fail() { echo "$1" >&2; exit 1; }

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
