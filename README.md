# JellyPics

**A personal photo & video gallery app backed by your Jellyfin server.**

JellyPics connects to your self-hosted [Jellyfin](https://jellyfin.org) server and gives you a beautiful, fast gallery experience — like Google Photos or Immich, but using Jellyfin as the backend. It also shows your local device photos alongside your server media, all in one unified timeline.

> Available on **Windows** and **Android**.

---

## Screenshots

<!-- Add screenshots here -->

---

## Features

- **Unified timeline** — local photos and server media merged in a single chronological view
- **Album browser** — navigate your Jellyfin libraries and folders
- **Full-screen viewer** — smooth photo zoom, video playback with quality selection
- **Import to server** — upload local photos/videos to your Jellyfin server via the JellyPics plugin
- **Sync** — batch import all local photos taken after a chosen date
- **Selection mode** — multi-select to download, share or import
- **Folder exclusions** — hide specific local or server folders from the timeline
- **Bilingual** — French 🇫🇷 and English 🇬🇧

---

## Requirements

| Requirement | Details |
|---|---|
| Jellyfin server | 10.8 or later |
| JellyPics plugin | Required for import/sync features |
| Windows | 10 or later (x64) |
| Android | 8.0 (API 26) or later |

---

## Installation

### Windows
Download the latest `.msix` installer from the [Releases](../../releases) page or install directly from the **Microsoft Store** *(coming soon)*.

### Android
Download the latest `.apk` from the [Releases](../../releases) page or install from **Google Play** *(coming soon)*.

---

## Getting started

1. Install and configure a [Jellyfin](https://jellyfin.org) server
2. Install the **JellyPics plugin** on your server (required for import features)
3. Open JellyPics, enter your server URL and credentials
4. Your media library appears instantly in the timeline

---

## Build from source

**Prerequisites:** Flutter 3.22+, Dart 3.3+

```bash
git clone https://github.com/Lucas-ravane/jellypics.git
cd jellypics
flutter pub get
dart run build_runner build --delete-conflicting-outputs

# Windows
flutter build windows --release

# Android
flutter build apk --release
```

---

## Tech stack

- [Flutter](https://flutter.dev) — cross-platform UI
- [Riverpod](https://riverpod.dev) — state management
- [media_kit](https://github.com/media-kit/media-kit) — video playback
- [Dio](https://pub.dev/packages/dio) — HTTP client
- [go_router](https://pub.dev/packages/go_router) — navigation
- [photo_manager](https://pub.dev/packages/photo_manager) — local media access

---

## Privacy

JellyPics communicates **only with your own Jellyfin server**. No data is collected, no analytics, no third-party services. See the full [Privacy Policy](privacy_policy.html).

---

## License

MIT License — see [LICENSE](LICENSE) for details.

---

*Made with ❤️ by [Lucas Ravane](https://github.com/Lucas-ravane)*
