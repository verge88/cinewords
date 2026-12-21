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

## Movie player

CineWords is the default for films and episodes. Choose **Профиль → Настройки →
Плеер фильмов и сериалов** to switch to the source player on this device.
The second button on a title opens the other mode for one viewing.

Embedded sources still provide the stream. Start playback in the video if
the source requires a tap. When a controllable video becomes available,
CineWords offers seeking, speed control (0.5×–2×) and interactive lines.
Double-tap either side to skip five seconds. Use CC to select English,
Russian, both or no on-screen captions. The transcript remains available
for study. In source mode only the provider's controls and captions are used.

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

## Provider API proxy

Kinopoisk and YouTube Data API requests go through the authenticated Supabase
Edge Function `provider-proxy`. The upstream API keys must only be stored in
Supabase Edge Function Secrets as `KINOPOISK_API_KEY` and `YOUTUBE_API_KEY`.
Rotate any keys that were previously committed to source control.

After adding the secrets in the Supabase Dashboard, link the local project and
deploy the rate-limit migration and function:

```sh
supabase login
supabase link --project-ref <project-ref>
supabase db push
supabase functions deploy provider-proxy
```

The function accepts requests only from signed-in users, limits each account
to 60 requests per minute, and only forwards the supported Kinopoisk and YouTube
operations. Do not put upstream API keys in the Flutter app or web build.

When SubDL has no track, the movie WebView automatically reads the embedded
player's English/Russian captions (HTML text tracks and JW Player VTT/SRT files).
Requests run inside the player frame, retaining normal browser session and CORS
behaviour. No extra API key is needed for this fallback. Captions discovered
after pressing Play are imported automatically; changing source or episode
invalidates pending responses. Buffered streaming cues are accumulated but are
not cached as a complete episode. If the embedded source exposes no readable
caption track, replicas remain unavailable.

```sh
flutter --no-version-check test --no-pub test/providers/movie_subtitle_fallback_test.dart test/services/embedded_subtitle_bridge_test.dart
node test/services/embedded_subtitle_script_test.cjs
node test/services/movie_media_bridge_script_test.cjs
```

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
