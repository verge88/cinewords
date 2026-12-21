import 'movie.dart';

class MoviePage {
  const MoviePage({required this.movies, required this.hasMore});

  final List<Movie> movies;
  final bool hasMore;
}
