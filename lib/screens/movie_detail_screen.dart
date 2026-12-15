import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../models/movie_detail_model.dart';
import '../models/movie_model.dart';
import '../services/auth_service.dart';
import '../services/download_service.dart';
import '../services/watchlist_service.dart';
import '../theme/aura_theme.dart';
import '../widgets/adblock_tutorial_sheet.dart';
import '../widgets/auto_scroll_gallery.dart';
import '../widgets/glass_widgets.dart';
import 'user_auth_screen.dart';
import 'video_player_screen.dart';

class MovieDetailScreen extends StatefulWidget {
  final Movie movie;
  final int initialPositionSeconds;

  const MovieDetailScreen({
    super.key,
    required this.movie,
    this.initialPositionSeconds = 0,
  });

  @override
  State<MovieDetailScreen> createState() => _MovieDetailScreenState();
}

class _MovieDetailScreenState extends State<MovieDetailScreen> {
  static const Color badgeGreen = Color(0xFF10B981);
  static const Color heartRose = Color(0xFFF43F5E);

  final AuthService _authService = AuthService();
  final WatchlistService _watchlistService = WatchlistService();
  final DownloadService _downloadService = DownloadService();

  // Plan / downloads: Free accounts get a few downloads, Premium is unlimited.
  bool _signedIn = false;
  DownloadQuota? _quota;
  String? _upgradeUrl;
  String? _downloadingKey;

  MovieDetail? _detail;
  bool _isLoading = true;
  bool _isInWatchlist = false;
  bool _isTogglingWatchlist = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchDetails();
    _checkWatchlistStatus();
    _loadPlan();
  }

  Future<void> _loadPlan() async {
    final signedIn = await _authService.isUserLoggedIn();
    PlanInfo? plan;
    if (signedIn) plan = await _downloadService.fetchPlan();
    if (!mounted) return;
    setState(() {
      _signedIn = signedIn;
      if (plan != null) {
        _quota = plan.quota;
        _upgradeUrl = plan.upgradeUrl;
      }
    });
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _promptSignIn() async {
    final goSignIn = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign in to download'),
        content: const Text(
          'Downloads need a free account. Free accounts can download a few movies every month; Premium is unlimited.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign in'),
          ),
        ],
      ),
    );
    if (goSignIn == true && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const UserAuthScreen()),
      );
      if (mounted) await _loadPlan();
    }
  }

  Future<void> _showLimitDialog(DownloadException e) async {
    final upgrade = e.upgradeUrl ?? _upgradeUrl;
    final goPremium = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Free download limit reached'),
        content: Text(e.message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not now'),
          ),
          if (upgrade != null)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Go Premium'),
            ),
        ],
      ),
    );
    if (goPremium == true && upgrade != null) await _openExternalLink(upgrade);
  }

  /// Every official download goes through the server's download gate.
  Future<void> _startDownload(String key) async {
    if (_downloadingKey != null) return;

    if (!await _authService.isUserLoggedIn()) {
      await _promptSignIn();
      return;
    }

    setState(() => _downloadingKey = key);
    try {
      final grant = await _downloadService.request(movieId: widget.movie.id, key: key);
      if (!mounted) return;
      if (grant.quota != null) setState(() => _quota = grant.quota);
      await _openExternalLink(grant.url);
      final quota = grant.quota;
      if (quota != null && !quota.unlimited) _snack(quota.summaryText);
    } on DownloadException catch (e) {
      if (!mounted) return;
      if (e.quota != null) setState(() => _quota = e.quota);
      if (e.needsLogin) {
        await _promptSignIn();
      } else if (e.isLimitReached) {
        await _showLimitDialog(e);
      } else {
        _snack(e.message);
      }
    } catch (_) {
      _snack('Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _downloadingKey = null);
    }
  }

  Widget _planBanner(AuraGlassColors glass) {
    final quota = _quota;
    final String text;
    if (!_signedIn) {
      text = 'Sign in (free) to download. Free: a few downloads a month, Premium: unlimited.';
    } else if (quota != null) {
      text = quota.summaryText;
    } else {
      return const SizedBox.shrink();
    }
    final premium = quota?.unlimited == true;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: premium
            ? const Color(0xFF10B981).withValues(alpha: 0.12)
            : glass.cardSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: premium ? const Color(0xFF10B981).withValues(alpha: 0.4) : glass.glassBorder,
        ),
      ),
      child: Row(
        children: [
          Icon(
            premium ? Icons.workspace_premium_rounded : Icons.download_rounded,
            size: 18,
            color: premium ? const Color(0xFFFBBF24) : glass.textPrimary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12.5, color: glass.textPrimary),
            ),
          ),
          if (!premium && _signedIn && _upgradeUrl != null)
            TextButton(
              onPressed: () => _openExternalLink(_upgradeUrl!),
              child: const Text('Go Premium'),
            ),
          if (!_signedIn)
            TextButton(
              onPressed: _promptSignIn,
              child: const Text('Sign in'),
            ),
        ],
      ),
    );
  }

  Future<void> _checkWatchlistStatus() async {
    final inList = await _watchlistService.isInWatchlist(widget.movie.id);
    if (mounted) {
      setState(() => _isInWatchlist = inList);
    }
  }

  Future<void> _handleToggleWatchlist() async {
    if (_isTogglingWatchlist) return;

    final loggedIn = await _authService.isUserLoggedIn();
    if (!loggedIn) {
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const UserAuthScreen()),
      );
      if (mounted) await _checkWatchlistStatus();
      return;
    }

    setState(() => _isTogglingWatchlist = true);
    bool? result;
    String? errorMessage;
    try {
      result = await _watchlistService.toggleWatchlist(
        movieId: widget.movie.id,
        title: widget.movie.title,
        posterUrl: widget.movie.fullImageUrl,
        type: widget.movie.type,
        year: widget.movie.displayYear,
      );
    } on WatchlistException catch (e) {
      errorMessage = e.message;
    } catch (_) {
      errorMessage = 'Something went wrong. Please try again.';
    }

    if (!mounted) return;
    setState(() {
      _isTogglingWatchlist = false;
      if (result != null) _isInWatchlist = result;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          errorMessage ??
              (result == true
                  ? 'Watchlist එකට එකතු කළා!'
                  : 'Watchlist එකෙන් ඉවත් කළා.'),
        ),
        backgroundColor: errorMessage != null ? Colors.redAccent : null,
        duration: Duration(milliseconds: errorMessage != null ? 2600 : 1400),
      ),
    );
  }

  Future<void> _fetchDetails() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final uri = Uri.parse(
        'https://auracinema.duckdns.org/api/v1/movies/${widget.movie.id}',
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final jsonMap = json.decode(response.body) as Map<String, dynamic>;
        setState(() {
          _detail = MovieDetail.fromJson(jsonMap);
          _isLoading = false;
        });
      } else {
        throw Exception('Server error: ${response.statusCode}');
      }
    } catch (e) {
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _openExternalLink(String url) async {
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Link එක open කරන්න බැරි වුණා.')),
        );
      }
    }
  }

  void _openPlayer(
    String title,
    String url, {
    String? subtitleUrl,
    int? movieId,
    int episodeId = 0,
    String? posterUrl,
    String type = 'movie',
    int initialPositionSeconds = 0,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => VideoPlayerScreen(
          title: title,
          videoUrl: url,
          subtitleUrl: subtitleUrl,
          movieId: movieId,
          episodeId: episodeId,
          posterUrl: posterUrl,
          type: type,
          initialPositionSeconds: initialPositionSeconds,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<AuraGlassColors>()!;
    final bgBase = glass.backgroundGradient.first;
    final detail = _detail;
    final isAdFree = widget.movie.isAdFree || (detail?.effectiveAdFree ?? false);
    // New server: buttons come from download_options and the link is requested from the download gate.
    // Old server (or old cache): the links were in `downloads` and are opened directly.
    final gateOptions = detail?.downloadOptions ?? const <DownloadOption>[];
    final availableDownloads = gateOptions.isNotEmpty
        ? <MapEntry<String, String?>>[]
        : (detail?.downloads.entries
                .where((e) => e.value != null && e.value!.isNotEmpty)
                .toList() ??
            []);
    final hasDownloads = gateOptions.isNotEmpty || availableDownloads.isNotEmpty;

    return AuraGradientScaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverAppBar(
            expandedHeight: 340,
            pinned: true,
            backgroundColor: bgBase.withValues(alpha: 0.85),
            foregroundColor: glass.textPrimary,
            leading: Padding(
              padding: const EdgeInsets.all(8.0),
              child: GlassPanel(
                borderRadius: 999,
                blur: 16,
                padding: EdgeInsets.zero,
                onTap: () => Navigator.pop(context),
                child: Center(
                  child: Icon(
                    Icons.arrow_back_rounded,
                    color: glass.textPrimary,
                    size: 20,
                  ),
                ),
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Center(
                  child: GlassPanel(
                    borderRadius: 999,
                    blur: 16,
                    padding: const EdgeInsets.all(9),
                    onTap: _handleToggleWatchlist,
                    child: Icon(
                      _isInWatchlist
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: _isInWatchlist ? heartRose : glass.textPrimary,
                      size: 20,
                    ),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(right: 12),
                child: Center(child: AuraThemeToggleButton()),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  Image.network(
                    widget.movie.fullImageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        Container(color: glass.cardSurface),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.32),
                          Colors.transparent,
                          bgBase.withValues(alpha: 0.88),
                          bgBase,
                        ],
                        stops: const [0.0, 0.4, 0.85, 1.0],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GlassPanel(
                    borderRadius: 24,
                    blur: 24,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.movie.title,
                          style: TextStyle(
                            color: glass.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _buildTag(
                              widget.movie.displayYear,
                              glass.glassFill,
                              glass.textPrimary,
                              borderColor: glass.glassBorder,
                            ),
                            if (isAdFree)
                              _buildTag('ADS FREE', badgeGreen, Colors.white),
                            if (widget.movie.watchWithSub)
                              _buildTag(
                                  'SINHALA SUB', badgeGreen, Colors.white),
                            _buildTag(
                              widget.movie.type.toUpperCase(),
                              glass.secondaryAccent.withValues(alpha: 0.18),
                              glass.secondaryAccent,
                              borderColor:
                                  glass.secondaryAccent.withValues(alpha: 0.45),
                            ),
                          ],
                        ),
                        if (!_isLoading &&
                            _error == null &&
                            detail != null &&
                            (detail.watchUrl != null ||
                                detail.effectiveTrailerUrl != null)) ...[
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              if (detail.watchUrl != null)
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: isAdFree
                                          ? badgeGreen
                                          : glass.primaryAccent,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 14),
                                      shape: const StadiumBorder(),
                                    ),
                                    onPressed: () => _openPlayer(
                                      detail.title,
                                      detail.watchUrl!,
                                      subtitleUrl: detail.fullSubtitleUrl,
                                      movieId: widget.movie.id,
                                      posterUrl: widget.movie.fullImageUrl,
                                      type: widget.movie.type,
                                      initialPositionSeconds:
                                          widget.initialPositionSeconds,
                                    ),
                                    icon: const Icon(Icons.play_arrow_rounded,
                                        size: 24),
                                    label: Text(
                                      widget.initialPositionSeconds > 0
                                          ? 'Resume'
                                          : (isAdFree
                                              ? 'Watch Now (Ad-Free)'
                                              : 'Watch Now'),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15),
                                    ),
                                  ),
                                ),
                              if (detail.watchUrl != null &&
                                  detail.effectiveTrailerUrl != null)
                                const SizedBox(width: 10),
                              if (detail.effectiveTrailerUrl != null)
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: glass.textPrimary,
                                      side:
                                          BorderSide(color: glass.glassBorder),
                                      backgroundColor: glass.glassFill,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 14),
                                      shape: const StadiumBorder(),
                                    ),
                                    onPressed: () => _openPlayer(
                                      '${detail.title} - Trailer',
                                      detail.effectiveTrailerUrl!,
                                    ),
                                    icon: Icon(Icons.ondemand_video_rounded,
                                        color: glass.secondaryAccent, size: 20),
                                    label: const Text(
                                      'Trailer',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor:
                                  _isInWatchlist ? heartRose : glass.textPrimary,
                              side: BorderSide(
                                color: _isInWatchlist
                                    ? heartRose.withValues(alpha: 0.65)
                                    : glass.glassBorder,
                              ),
                              backgroundColor: _isInWatchlist
                                  ? heartRose.withValues(alpha: 0.14)
                                  : glass.glassFill,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: const StadiumBorder(),
                            ),
                            onPressed: _handleToggleWatchlist,
                            icon: Icon(
                              _isInWatchlist
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color:
                                  _isInWatchlist ? heartRose : glass.secondaryAccent,
                              size: 20,
                            ),
                            label: Text(
                              _isInWatchlist
                                  ? 'In Watchlist'
                                  : 'Add to Watchlist',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                        if (!_isLoading &&
                            _error == null &&
                            detail?.watchUrl != null) ...[
                          const SizedBox(height: 10),
                          if (isAdFree)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: badgeGreen.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: badgeGreen.withValues(alpha: 0.45)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.bolt_rounded,
                                      color: badgeGreen, size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '100% Ads Free · කිසිදු Ad බාධාවකින් තොරව නරඹන්න.',
                                      style: TextStyle(
                                        color: glass.textPrimary,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            const AdblockTutorialStrip(),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (_isLoading)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: CircularProgressIndicator(
                            color: glass.primaryAccent),
                      ),
                    )
                  else if (_error != null)
                    GlassPanel(
                      child: Center(
                        child: Column(
                          children: [
                            Text(_error!,
                                style: TextStyle(color: glass.textSecondary)),
                            const SizedBox(height: 12),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: glass.primaryAccent,
                                foregroundColor: Colors.white,
                                shape: const StadiumBorder(),
                              ),
                              onPressed: _fetchDetails,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (detail != null) ...[
                    if (hasDownloads || detail.fullSubtitleUrl != null) ...[
                      const SizedBox(height: 6),
                      _sectionHeader('Download Links', glass),
                      const SizedBox(height: 10),
                      if (gateOptions.isNotEmpty) _planBanner(glass),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          ...gateOptions.map((option) {
                            final isTg = option.isTelegram;
                            final busy = _downloadingKey == option.key;
                            return ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isTg
                                    ? const Color(0xFF0088CC)
                                    : glass.cardSurface,
                                foregroundColor:
                                    isTg ? Colors.white : glass.textPrimary,
                                elevation: 0,
                                side: BorderSide(
                                  color: isTg
                                      ? Colors.transparent
                                      : badgeGreen.withValues(alpha: 0.5),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                shape: const StadiumBorder(),
                              ),
                              onPressed: _downloadingKey == null
                                  ? () => _startDownload(option.key)
                                  : null,
                              icon: busy
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : Icon(
                                      isTg
                                          ? Icons.telegram_rounded
                                          : Icons.download_rounded,
                                      color: isTg ? Colors.white : badgeGreen,
                                      size: 18,
                                    ),
                              label: Text(
                                isTg ? 'Telegram' : 'Download ${option.label}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 13),
                              ),
                            );
                          }),
                          ...availableDownloads.map((entry) {
                            final isTg = entry.key == 'Telegram';
                            return ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isTg
                                    ? const Color(0xFF0088CC)
                                    : glass.cardSurface,
                                foregroundColor:
                                    isTg ? Colors.white : glass.textPrimary,
                                elevation: 0,
                                side: BorderSide(
                                  color: isTg
                                      ? Colors.transparent
                                      : badgeGreen.withValues(alpha: 0.5),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                shape: const StadiumBorder(),
                              ),
                              onPressed: () => _openExternalLink(entry.value!),
                              icon: Icon(
                                isTg
                                    ? Icons.telegram_rounded
                                    : Icons.download_rounded,
                                color: isTg ? Colors.white : badgeGreen,
                                size: 18,
                              ),
                              label: Text(
                                isTg ? 'Telegram' : 'Download ${entry.key}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 13),
                              ),
                            );
                          }),
                          if (detail.fullSubtitleUrl != null)
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: glass.cardSurface,
                                foregroundColor: glass.textPrimary,
                                elevation: 0,
                                side: BorderSide(
                                  color: glass.secondaryAccent
                                      .withValues(alpha: 0.55),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                shape: const StadiumBorder(),
                              ),
                              onPressed: () =>
                                  _openExternalLink(detail.fullSubtitleUrl!),
                              icon: Icon(
                                Icons.subtitles_rounded,
                                color: glass.secondaryAccent,
                                size: 18,
                              ),
                              label: const Text(
                                'Download Subtitle',
                                style: TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 13),
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (detail.episodes.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      _sectionHeader(
                          'Episodes (${detail.episodes.length})', glass),
                      const SizedBox(height: 10),
                      ...detail.episodes.map((ep) => Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: glass.cardSurface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: glass.glassBorder),
                            ),
                            child: ListTile(
                              onTap: () => _openPlayer(
                                '${detail.title} - EP ${ep.number}',
                                ep.url,
                                subtitleUrl: ep.subtitleUrl,
                                movieId: widget.movie.id,
                                episodeId: ep.number,
                                posterUrl: widget.movie.fullImageUrl,
                                type: widget.movie.type,
                              ),
                              leading: CircleAvatar(
                                backgroundColor:
                                    glass.primaryAccent.withValues(alpha: 0.18),
                                child: Text(
                                  '${ep.number}',
                                  style: TextStyle(
                                    color: glass.primaryAccent,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              title: Text(
                                'Episode ${ep.number}',
                                style: TextStyle(
                                    color: glass.textPrimary,
                                    fontWeight: FontWeight.w600),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: Icon(Icons.play_circle_fill,
                                        color: glass.primaryAccent),
                                    onPressed: () => _openPlayer(
                                      '${detail.title} - EP ${ep.number}',
                                      ep.url,
                                      subtitleUrl: ep.subtitleUrl,
                                      movieId: widget.movie.id,
                                      episodeId: ep.number,
                                      posterUrl: widget.movie.fullImageUrl,
                                      type: widget.movie.type,
                                    ),
                                  ),
                                  if (ep.subtitleUrl != null &&
                                      ep.subtitleUrl!.trim().isNotEmpty)
                                    IconButton(
                                      icon: Icon(Icons.subtitles_rounded,
                                          color: glass.secondaryAccent),
                                      onPressed: () => _openExternalLink(
                                          ep.subtitleUrl!.trim()),
                                    ),
                                  if (ep.downloadKey != null)
                                    IconButton(
                                      tooltip: 'Download episode',
                                      icon: _downloadingKey == ep.downloadKey
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            )
                                          : const Icon(Icons.download_rounded,
                                              color: badgeGreen),
                                      onPressed: _downloadingKey == null
                                          ? () => _startDownload(ep.downloadKey!)
                                          : null,
                                    )
                                  else if (ep.downloadUrl != null &&
                                      ep.downloadUrl!.trim().isNotEmpty)
                                    IconButton(
                                      icon: const Icon(Icons.download_rounded,
                                          color: badgeGreen),
                                      onPressed: () => _openExternalLink(
                                          ep.downloadUrl!.trim()),
                                    ),
                                ],
                              ),
                            ),
                          )),
                    ],
                    if (detail.fullGalleryUrls.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      _sectionHeader('Gallery', glass),
                      const SizedBox(height: 10),
                      AutoScrollGallery(
                        urls: detail.fullGalleryUrls,
                        borderColor: glass.glassBorder,
                        placeholderColor: glass.cardSurface,
                      ),
                    ],
                    if (detail.description != null &&
                        detail.description!.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      _sectionHeader('Storyline', glass),
                      const SizedBox(height: 10),
                      GlassPanel(
                        borderRadius: 16,
                        blur: 16,
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          detail.description!,
                          style: TextStyle(
                            color: glass.textPrimary.withValues(alpha: 0.88),
                            fontSize: 13.5,
                            height: 1.55,
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, AuraGlassColors glass) {
    return Row(
      children: [
        Container(
          width: 3.5,
          height: 18,
          decoration: BoxDecoration(
            color: glass.primaryAccent,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            color: glass.textPrimary,
            fontSize: 16.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _buildTag(String text, Color bg, Color fg, {Color? borderColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: borderColor != null ? Border.all(color: borderColor) : null,
      ),
      child: Text(
        text,
        style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}