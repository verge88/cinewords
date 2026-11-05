# cinewords

A new Flutter project.

## Training

Open **Тренировки / Practice** from Home or Vocabulary. The Vocabulary practice
button also opens this lesson flow directly, including due-word reviews.

- Daily sessions contain 5, 10 or 15 initial exercises, mixing saved vocabulary,
  grammar and listening. An empty vocabulary uses built-in material.
- Word reviews respect existing due dates and send grades to the existing SM-2
  backend, including mastered words when they become due again. A word's lowest
  grade in a session is submitted once; a successful
  immediate retry does not increase its interval as a second review.
- Incorrect and assisted answers receive one delayed retry. Unresolved items
  remain in Mistake review. Accuracy counts unassisted first attempts only.
- Sessions, mistakes, completed-lesson history, XP and practice streaks are stored
  on this device under the signed-in account's ID. The daily practice goal is
  10 original items in completed lessons; retries do not inflate it.
- Unsent word reviews survive an app restart. Use **Retry sync** after reconnecting.
  Acknowledged reviews are removed from the queue. The existing review endpoint
  has no idempotency key: a response lost after a server commit can still cause
  a repeated update on retry. Cross-device lesson/history sync is not implemented.
- English speech uses the device's TTS voice at normal or slower speed. Shadowing
  remains self-assessed free practice, without automated pronunciation scoring.

The new flow follows the app's light/dark/color settings and Russian/English UI
language. Additional free-practice tools remain available in **Explore more**
and are separate from lesson statistics.

```sh
flutter --no-version-check test --no-pub test/providers/training_provider_test.dart test/widgets/training_flow_test.dart
```

Optional UI previews are exported to `build/training_previews`:

```sh
flutter --no-version-check test --no-pub --dart-define=TRAINING_PREVIEWS=true test/widgets/training_flow_test.dart
```

## Movie subtitles

The **Фильмы и сериалы** catalogue includes separate movie and series tabs.
Series retain their content type from Kinopoisk and open provider TV endpoints
with an explicit season and episode, rather than the movie endpoint.
Choose an episode on its detail page or tap `S01E01` in the player to switch.
Season metadata comes from Kinopoisk; manual entry remains available if the
metadata service is unavailable. Provider availability can vary by episode.

Episode transcripts use separate IDs and SubDL TV queries. Packed season
subtitles are matched to the chosen episode instead of using the first file.

```sh
flutter --no-version-check test --no-pub test/services/series_playback_test.dart test/widgets/series_episode_picker_test.dart test/services/subdl_service_test.dart
```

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
