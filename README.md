# cinewords

A new Flutter project.

## Movie subtitles

Movie subtitles are searched through SubDL. Create a free API key in the
[SubDL developer panel](https://subdl.com/developers), then pass it when
building or running the app:

```sh
flutter run --dart-define=SUBDL_API_KEY=your_key
```

Keep the key out of source control. Direct subtitle URLs supplied by a video
provider are still used before searching SubDL.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
