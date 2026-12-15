class MovieDetail {
  final int id;
  final String title;
  final String? description;
  final String image;
  final String? year;
  final String type;
  final String? genre;
  final String? language;
  final bool watchWithSub;
  final bool isAdFree;
  final String? streamUrl;
  final String? embedUrl;
  final String? trailerUrl;
  final String? trailerEmbedUrl;
  final String? subtitleUrl;
  final Map<String, String?> downloads;
  /// Download buttons the server offers. The real links are never sent: the app asks the
  /// download gate (sign-in + Free/Premium limits) for the link when a button is tapped.
  final List<DownloadOption> downloadOptions;
  final bool downloadGate;
  final List<String> gallery;
  final List<EpisodeItem> episodes;

  static const String r2BaseUrl =
      'https://pub-63df71478cdb4786a59eae41e51254b1.r2.dev';

  MovieDetail({
    required this.id,
    required this.title,
    this.description,
    required this.image,
    this.year,
    required this.type,
    this.genre,
    this.language,
    required this.watchWithSub,
    this.isAdFree = false,
    this.streamUrl,
    this.embedUrl,
    this.trailerUrl,
    this.trailerEmbedUrl,
    this.subtitleUrl,
    required this.downloads,
    this.downloadOptions = const [],
    this.downloadGate = false,
    required this.gallery,
    required this.episodes,
  });

  factory MovieDetail.fromJson(Map<String, dynamic> json) {
    final rawDownloads = (json['downloads'] as Map<String, dynamic>?) ?? {};
    final downloadsMap = <String, String?>{
      '480p': rawDownloads['480p']?.toString(),
      '720p': rawDownloads['720p']?.toString(),
      '1080p': rawDownloads['1080p']?.toString(),
      'Telegram': rawDownloads['telegram']?.toString(),
    };

    final rawOptions = (json['download_options'] as List<dynamic>?) ?? [];
    final options = rawOptions
        .whereType<Map>()
        .map((e) => DownloadOption.fromJson(Map<String, dynamic>.from(e)))
        .where((o) => o.key.isNotEmpty)
        .toList();

    final rawGallery = (json['gallery'] as List<dynamic>?) ?? [];
    final rawEpisodes = (json['episodes'] as List<dynamic>?) ?? [];

    return MovieDetail(
      id: json['id'] ?? 0,
      title: json['title']?.toString() ?? 'Unknown',
      description: json['description']?.toString(),
      image: json['image']?.toString() ?? '',
      year: json['year']?.toString(),
      type: json['type']?.toString() ?? 'movie',
      genre: json['genre']?.toString(),
      language: json['language']?.toString(),
      watchWithSub: json['watch_with_sub'] == true,
      isAdFree: json['is_ad_free'] == true || json['is_ad_free'] == 1,
      streamUrl: _cleanUrl(json['stream_url']),
      embedUrl: _playerUrl(_cleanUrl(json['embed_url'])),
      trailerUrl: _cleanUrl(json['trailer_url']),
      trailerEmbedUrl: _cleanUrl(json['trailer_embed_url']),
      subtitleUrl: _cleanUrl(json['subtitle_url']),
      downloads: downloadsMap,
      downloadOptions: options,
      downloadGate: json['download_gate'] == true,
      gallery: rawGallery
          .map((e) => e?.toString() ?? '')
          .where((e) => e.isNotEmpty)
          .toList(),
      episodes: rawEpisodes
          .whereType<Map<String, dynamic>>()
          .map((e) => EpisodeItem.fromJson(e))
          .toList(),
    );
  }

  static String? _cleanUrl(dynamic val) {
    if (val == null) return null;
    final s = val.toString().trim();
    return s.isEmpty ? null : s;
  }

  static String? _playerUrl(String? url) =>
      url == null ? null : normalizePlayerUrl(url);

  static bool isR2DirectVideo(String? url) {
    if (url == null || url.trim().isEmpty) return false;
    final uri = Uri.tryParse(url.trim().replaceAll(' ', '%20'));
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    final path = uri.path.toLowerCase();
    final isR2Host =
        host.endsWith('.r2.dev') || host.endsWith('.r2.cloudflarestorage.com');
    final isVideoExt =
        path.endsWith('.mp4') || path.endsWith('.m3u8') || path.endsWith('.webm');
    return isR2Host && isVideoExt;
  }

  bool get effectiveAdFree => isAdFree || isR2DirectVideo(streamUrl);

  String get fullImageUrl =>
      image.startsWith('http') ? image : '$r2BaseUrl/$image';

  String? get fullTrailerUrl {
    if (trailerUrl == null) return null;
    if (trailerUrl!.startsWith('http')) return trailerUrl;
    return '$r2BaseUrl/$trailerUrl';
  }

  String? get effectiveTrailerUrl => trailerEmbedUrl ?? fullTrailerUrl;

  List<String> get fullGalleryUrls => gallery
      .map((path) => path.startsWith('http') ? path : '$r2BaseUrl/$path')
      .toList();

  /// R2 Ad-Free direct video takes priority over Streamtape embed.
  String? get watchUrl {
    if (isR2DirectVideo(streamUrl)) return streamUrl;
    return embedUrl ?? streamUrl;
  }

  String get displayYear {
    if (year != null && year!.isNotEmpty) return year!;
    final match = RegExp(r'\((\d{4})\)').firstMatch(title);
    return match?.group(1) ?? '2026';
  }

  String? get fullSubtitleUrl {
    if (subtitleUrl == null || subtitleUrl!.isEmpty) return null;
    if (subtitleUrl!.startsWith('http')) return subtitleUrl;
    return '$r2BaseUrl/$subtitleUrl';
  }
}

/// Streamtape "/v/<id>" is the Streamtape website page (login screen), not the player.
/// The player is "/e/<id>". The website does the same conversion, so series episodes
/// pasted as "/v/" links play on the site but showed the Streamtape page in the app.
String normalizePlayerUrl(String url) {
  final trimmed = url.trim();
  final match = RegExp(
    r'^https?://(?:www\.)?streamtape\.(?:com|to|net)/(?:v|e)/([a-zA-Z0-9_-]+)',
    caseSensitive: false,
  ).firstMatch(trimmed);

  return match == null ? trimmed : 'https://streamtape.com/e/${match.group(1)}';
}

/// One download button (for example "720p HD"). [key] is what the download gate understands.
class DownloadOption {
  final String key;
  final String label;
  final String badge;

  const DownloadOption({required this.key, required this.label, this.badge = ''});

  bool get isTelegram => key == 'telegram';

  factory DownloadOption.fromJson(Map<String, dynamic> json) {
    return DownloadOption(
      key: json['key']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      badge: json['badge']?.toString() ?? '',
    );
  }
}

class EpisodeItem {
  final int id;
  final int number;
  final String url;
  final String? subtitleUrl;
  final String? downloadUrl;
  final String? telegramUrl;
  /// Download-gate keys (set by the new server; the raw links above are then empty).
  final String? downloadKey;
  final String? telegramKey;

  EpisodeItem({
    required this.id,
    required this.number,
    required this.url,
    this.subtitleUrl,
    this.downloadUrl,
    this.telegramUrl,
    this.downloadKey,
    this.telegramKey,
  });

  factory EpisodeItem.fromJson(Map<String, dynamic> json) {
    return EpisodeItem(
      id: json['id'] ?? 0,
      number: json['number'] ?? 1,
      url: normalizePlayerUrl(json['url']?.toString() ?? ''),
      subtitleUrl: json['subtitle_url']?.toString(),
      downloadUrl: json['download_url']?.toString(),
      telegramUrl: json['telegram_url']?.toString(),
      downloadKey: _nonEmpty(json['download_key']),
      telegramKey: _nonEmpty(json['telegram_key']),
    );
  }

  static String? _nonEmpty(dynamic v) {
    final text = v?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }
}
