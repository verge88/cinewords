import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/movie.dart';
import '../models/series_episode.dart';
import '../services/kinopoisk_service.dart';
import '../services/cinemeta_service.dart';

typedef SeasonsLoader = Future<List<SeriesSeason>> Function(int movieId);

/// Selection is always explicit, including when the catalogue has no metadata.
/// No guessed season sizes or episode numbers are added to the catalogue.
class SeriesEpisodePicker extends StatefulWidget {
  const SeriesEpisodePicker(
      {super.key,
      required this.movie,
      required this.selection,
      required this.onChanged,
      this.showPreviews = false,
      this.loadSeasons,
      this.onValidityChanged});
  final bool showPreviews;
  final Movie movie;
  final EpisodeSelection selection;
  final ValueChanged<EpisodeSelection> onChanged;
  final SeasonsLoader? loadSeasons;
  final ValueChanged<bool>? onValidityChanged;

  @override
  State<SeriesEpisodePicker> createState() => _SeriesEpisodePickerState();
}

class _SeriesEpisodePickerState extends State<SeriesEpisodePicker> {
  final _service = KinopoiskService();
  final _seasonInput = TextEditingController();
  final _episodeInput = TextEditingController();
  List<SeriesSeason> _seasons = [];
  bool _loading = false;
  String? _inputError;
  bool _manual = false;

  @override
  void initState() {
    super.initState();
    _seasons =
        widget.movie.seasons.where((s) => s.episodes.isNotEmpty).toList();
    _updateInputs();
    _load();
  }

  void _updateInputs() {
    _seasonInput.text = '${widget.selection.season}';
    _episodeInput.text = '${widget.selection.episode}';
  }

  @override
  void didUpdateWidget(covariant SeriesEpisodePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selection != oldWidget.selection) _updateInputs();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final seasons = widget.loadSeasons == null && widget.movie.id < 0
          ? await CinemetaService.seasons(widget.movie.imdbId ?? '')
          : await (widget.loadSeasons ?? _service.getSeasons)(widget.movie.id);
      if (!mounted) return;
      if (seasons.isNotEmpty) {
        setState(() => _seasons = seasons);
      }
    } catch (_) {
      // A catalogue outage must not prevent watching a known episode.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyManual({bool unfocus = true}) {
    final season = int.tryParse(_seasonInput.text);
    final episode = int.tryParse(_episodeInput.text);
    if (season == null || episode == null || season < 1 || episode < 1) {
      setState(() {
        _manual = true;
        _inputError = 'Введите положительные номера сезона и серии';
      });
      widget.onValidityChanged?.call(false);
      return;
    }
    setState(() {
      _manual = true;
      _inputError = null;
    });
    if (unfocus) FocusScope.of(context).unfocus();
    widget.onValidityChanged?.call(true);
    widget.onChanged(EpisodeSelection(season: season, episode: episode));
  }

  @override
  void dispose() {
    _service.dispose();
    _seasonInput.dispose();
    _episodeInput.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selection;
    final matches = _seasons.where((s) => s.number == selected.season);
    final season = matches.isEmpty ? null : matches.first;
    final hasSelected =
        season?.episodes.any((e) => e.number == selected.episode) ?? false;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Сезоны и серии', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      if (_loading) ...[
        const LinearProgressIndicator(
            minHeight: 2, semanticsLabel: 'Загрузка сезонов'),
        const SizedBox(height: 12),
      ],
      if (_seasons.isNotEmpty && !_manual) ...[
        DropdownButtonFormField<int>(
          key: ValueKey('season-${selected.season}'),
          initialValue: season?.number,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Сезон'),
          hint: Text('Сезон ${selected.season}'),
          items: [
            for (final season in _seasons)
              DropdownMenuItem(
                  value: season.number, child: Text('Сезон ${season.number}'))
          ],
          onChanged: (value) {
            if (value == null) return;
            widget.onValidityChanged?.call(true);
            final next = _seasons.firstWhere((s) => s.number == value);
            widget.onChanged(EpisodeSelection(
                season: value, episode: next.episodes.first.number));
          },
        ),
        const SizedBox(height: 12),
        if (widget.showPreviews && season != null)
          SizedBox(
              height: 122 + MediaQuery.textScalerOf(context).scale(42),
              child: ListView.separated(
                  key: ValueKey('previews-${season.number}'),
                  scrollDirection: Axis.horizontal,
                  itemCount: season.episodes.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final episode = season.episodes[index];
                    final active = episode.number == selected.episode;
                    final cs = Theme.of(context).colorScheme;
                    final url = episode.previewUrl.isNotEmpty
                        ? episode.previewUrl
                        : widget.movie.backdropUrl.isNotEmpty
                            ? widget.movie.backdropUrl
                            : widget.movie.posterUrl;
                    final fallback = ColoredBox(
                        color: cs.surfaceContainerHighest,
                        child: const Center(child: Icon(Icons.movie_outlined)));
                    return Semantics(
                        selected: active,
                        button: true,
                        child: SizedBox(
                            width: 184,
                            child: Material(
                                color: active
                                    ? cs.primary
                                    : cs.surfaceContainerLow,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18)),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                    onTap: () {
                                      widget.onValidityChanged?.call(true);
                                      widget.onChanged(EpisodeSelection(
                                          season: season.number,
                                          episode: episode.number));
                                    },
                                    child: Padding(
                                        padding: const EdgeInsets.all(3),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(15),
                                                  child: SizedBox(
                                                      height: 100,
                                                      child: Stack(
                                                          fit: StackFit.expand,
                                                          children: [
                                                            if (url.isEmpty)
                                                              fallback
                                                            else
                                                              CachedNetworkImage(
                                                                  imageUrl: url,
                                                                  fit: BoxFit
                                                                      .cover,
                                                                  memCacheWidth:
                                                                      480,
                                                                  errorWidget: (_,
                                                                          __,
                                                                          ___) =>
                                                                      fallback),
                                                            if (active)
                                                              const Positioned(
                                                                  top: 8,
                                                                  right: 8,
                                                                  child: CircleAvatar(
                                                                      radius:
                                                                          13,
                                                                      backgroundColor:
                                                                          Colors
                                                                              .white,
                                                                      child: Icon(
                                                                          Icons
                                                                              .check_rounded,
                                                                          color: Colors
                                                                              .black,
                                                                          size:
                                                                              18))),
                                                          ]))),
                                              const SizedBox(height: 6),
                                              Padding(
                                                  padding: const EdgeInsets
                                                      .symmetric(horizontal: 9),
                                                  child: Text(
                                                      episode.name.isEmpty
                                                          ? 'Серия ${episode.number}'
                                                          : '${episode.number}. ${episode.name}',
                                                      maxLines: 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .titleSmall
                                                          ?.copyWith(
                                                              height: 1.3,
                                                              color: active
                                                                  ? cs.onPrimary
                                                                  : cs.onSurface))),
                                            ]))))));
                  }))
        else
          DropdownButtonFormField<int>(
            key: ValueKey('episode-${selected.season}-${selected.episode}'),
            initialValue: hasSelected ? selected.episode : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Серия'),
            hint: Text('Серия ${selected.episode}'),
            items: [
              for (final episode in season?.episodes ?? <SeriesEpisode>[])
                DropdownMenuItem(
                    value: episode.number,
                    child: Text(
                        '${episode.number}. ${episode.name.isEmpty ? 'Серия ${episode.number}' : episode.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis))
            ],
            onChanged: season == null
                ? null
                : (value) {
                    widget.onValidityChanged?.call(true);
                    if (value != null) {
                      widget.onChanged(EpisodeSelection(
                          season: selected.season, episode: value));
                    }
                  },
          ),
        const SizedBox(height: 8),
        TextButton(
            onPressed: () => setState(() => _manual = true),
            child: const Text('Ввести номер вручную')),
      ] else ...[
        if (!_loading)
          Text(
              'Можно выбрать серию по номеру, даже если каталог сезонов недоступен.',
              style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 12, children: [
          for (final field in [
            ('Сезон', _seasonInput),
            ('Серия', _episodeInput)
          ])
            SizedBox(
                width: 120,
                child: TextField(
                  controller: field.$2,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4)
                  ],
                  decoration: InputDecoration(labelText: field.$1),
                  onSubmitted: (_) => _applyManual(),
                  onChanged: (_) => _applyManual(unfocus: false),
                )),
        ]),
        if (_inputError != null)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_inputError!,
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.error))),
        const SizedBox(height: 8),
        OutlinedButton(
            onPressed: _applyManual, child: const Text('Выбрать серию')),
        if (!_loading)
          TextButton(
              onPressed: _seasons.isEmpty
                  ? _load
                  : () {
                      setState(() => _manual = false);
                      widget.onValidityChanged?.call(true);
                    },
              child: Text(_seasons.isEmpty
                  ? 'Обновить список сезонов'
                  : 'К списку сезонов')),
      ],
      const SizedBox(height: 8),
      Text('Выбрано: ${selected.label}',
          style: Theme.of(context).textTheme.labelLarge),
    ]);
  }
}

Future<EpisodeSelection?> showSeriesEpisodePicker(
  BuildContext context, {
  required Movie movie,
  required EpisodeSelection selection,
}) =>
    showModalBottomSheet<EpisodeSelection>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        var selected = selection;
        var valid = true;
        return StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                      24, 8, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SeriesEpisodePicker(
                            movie: movie,
                            selection: selected,
                            onValidityChanged: (value) =>
                                setState(() => valid = value),
                            onChanged: (value) =>
                                setState(() => selected = value)),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                            onPressed: valid
                                ? () => Navigator.pop(context, selected)
                                : null,
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Смотреть серию')),
                      ]),
                ));
      },
    );
