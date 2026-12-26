# TorrentStream Desktop

**Десктопная версия TorrentStream** - торрент-клиент, который устанавливается на компьютер с macOS, Windows или Linux.

Здесь только готовые установщики десктопного приложения, исходного кода в этом репозитории нет. Кроме них есть [скрипт установки сайта](#сайт-на-сервере).

**[Скачать TorrentStream Desktop](https://github.com/mtapkanov/torrent-stream.releases/releases/latest)**

| Система | Файл |
|---|---|
| macOS, Apple Silicon | `.dmg` |
| Windows, x64 | `.exe` |
| Linux, x64 | `.AppImage` |

Сборки не подписаны, поэтому при первом запуске система предупредит о неизвестном разработчике.

- **macOS:** перенесите приложение в «Программы» и выполните `xattr -cr /Applications/TorrentStream.app`.
- **Windows:** в окне SmartScreen нажмите «Подробнее», затем «Выполнить в любом случае».
- **Linux:** сделайте файл исполняемым: `chmod +x TorrentStream-*.AppImage`.

## Сайт на сервере

Отдельно от десктопной версии есть сайт TorrentStream. Его образы закрытые, для установки нужен токен доступа.

```sh
wget -qO- https://raw.githubusercontent.com/mtapkanov/torrent-stream.releases/master/install.sh | sh
```

## English

**The desktop version of TorrentStream** - a BitTorrent client you install on a macOS, Windows or Linux computer.

This repository holds the installers of the desktop app only, not the source code.

**[Download TorrentStream Desktop](https://github.com/mtapkanov/torrent-stream.releases/releases/latest)**

The builds are not signed, so the system warns about an unknown developer on the first launch.

- **macOS (Apple Silicon):** move the app to Applications and run `xattr -cr /Applications/TorrentStream.app`.
- **Windows (x64):** in the SmartScreen window choose "More info", then "Run anyway".
- **Linux (x64):** make the file executable: `chmod +x TorrentStream-*.AppImage`.

`install.sh` sets up the TorrentStream web site on a server. Its images are private and need an access token.
