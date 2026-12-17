import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../services/watch_history_service.dart';
import '../widgets/aura_vector_assets.dart';

class VideoPlayerScreen extends StatefulWidget {
  final String title;
  final String videoUrl;
  final String? subtitleUrl;
  final int? movieId;
  final int episodeId;
  final String? posterUrl;
  final String type;
  final int initialPositionSeconds;

  const VideoPlayerScreen({
    super.key,
    required this.title,
    required this.videoUrl,
    this.subtitleUrl,
    this.movieId,
    this.episodeId = 0,
    this.posterUrl,
    this.type = 'movie',
    this.initialPositionSeconds = 0,
  });

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  final WatchHistoryService _watchHistoryService = WatchHistoryService();

  WebViewController? _webController;
  VideoPlayerController? _nativeController;

  late final String _targetUrl;
  bool _isLoading = true;
  String? _nativeError;
  bool _codecProblem = false;
  String? _nativeErrorDetail;
  bool _isLandscape = false;
  bool _useNativePlayer = false;
  bool _showControls = true;
  bool _isMuted = false;
  double _playbackSpeed = 1.0;

  List<_SubtitleCue> _subtitleCues = const [];
  bool _subtitlesEnabled = true;

  Timer? _extractTimer;
  Timer? _hideControlsTimer;
  Timer? _progressSyncTimer;
  int _extractAttempts = 0;
  bool _isTryingNativeInit = false;
  bool _hasRecordedInitialWatch = false;
  int _lastSavedPositionSec = -1;

  static const Color _accentOrange = Color(0xFFFF9F1C);
  static const Color _bgDark = Color(0xFF0B0B0F);

  static const _streamtapeDomains = [
    'streamtape',
    'stape',
    'strcloud',
    'tapecontent',
    'strtape',
  ];

  static const _blockedHosts = [
    'doubleclick.net',
    'googlesyndication.com',
    'googleadservices.com',
    'adservice.google.',
    'popads.net',
    'popcash.net',
    'propellerads.com',
    'hilltopads.net',
    'exoclick.com',
    'exosrv.com',
    'juicyads.com',
    'trafficjunky.',
    'clickadu.com',
    'adsterra.com',
    'tsyndicate.com',
    'moatads.com',
    'revcontent.com',
    'mgid.com',
    'outbrain.com',
    'taboola.com',
    'yllix.com',
    'admaven.com',
    'highperformanceformat.com',
  ];

  String _resolvedUrl(String raw) {
    final trimmed = raw
        .trim()
        .replaceAll(' ', '%20')
        .replaceAll('[', '%5B')
        .replaceAll(']', '%5D');
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('/')) {
      return 'https://auracinema.duckdns.org$trimmed';
    }
    return 'https://pub-63df71478cdb4786a59eae41e51254b1.r2.dev/$trimmed';
  }

  bool _isYouTube(String url) {
    final lower = url.toLowerCase();
    return lower.contains('youtube.com') || lower.contains('youtu.be');
  }

  bool _isStreamtape(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return _streamtapeDomains.any((d) => host.contains(d));
  }

  bool _isDirectVideoFile(String url) {
    final lower = url.toLowerCase().split('?').first;
    return lower.endsWith('.mp4') ||
        lower.endsWith('.m3u8') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.mov');
  }

  String _normalizeStreamtapeEmbedUrl(String url) {
    return url.replaceFirst(
      RegExp(r'(streamtape\.[a-z]+|stape\.[a-z]+|strcloud\.[a-z]+)/v/'),
      r'$1/e/',
    );
  }

  @override
  void initState() {
    super.initState();
    _targetUrl = _resolvedUrl(widget.videoUrl);
    _recordInitialWatch();

    if (_isDirectVideoFile(_targetUrl)) {
      _initNativePlayer(_targetUrl, fromInit: true);
    } else if (_isStreamtape(_targetUrl)) {
      _initStreamtape(_normalizeStreamtapeEmbedUrl(_targetUrl));
    } else {
      _initWebView(_targetUrl);
    }
  }

  void _recordInitialWatch() {
    final movieId = widget.movieId;
    if (movieId == null || movieId <= 0 || _hasRecordedInitialWatch) return;
    _hasRecordedInitialWatch = true;

    unawaited(
      _watchHistoryService.saveProgress(
        movieId: movieId,
        episodeId: widget.episodeId,
        title: widget.title,
        posterUrl: widget.posterUrl,
        type: widget.type,
        positionSeconds: widget.initialPositionSeconds,
      ),
    );
  }

  void _startProgressSyncTimer() {
    _progressSyncTimer?.cancel();
    if (widget.movieId == null || widget.movieId! <= 0) return;

    _progressSyncTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      final c = _nativeController;
      if (mounted && c != null && c.value.isInitialized && c.value.isPlaying) {
        unawaited(_syncNativeProgress());
      }
    });
  }

  Future<void> _syncNativeProgress({bool force = false}) async {
    final movieId = widget.movieId;
    final c = _nativeController;
    if (movieId == null || movieId <= 0 || c == null || !c.value.isInitialized) {
      return;
    }

    final posSec = c.value.position.inSeconds;
    final durSec = c.value.duration.inSeconds;
    if (!force && (posSec - _lastSavedPositionSec).abs() < 5) {
      return;
    }

    _lastSavedPositionSec = posSec;
    await _watchHistoryService.saveProgress(
      movieId: movieId,
      episodeId: widget.episodeId,
      title: widget.title,
      posterUrl: widget.posterUrl,
      type: widget.type,
      positionSeconds: posSec,
      durationSeconds: durSec,
    );
  }

  Future<void> _loadSubtitlesInBackground({
    String? inlineSubText,
    String? streamtapeSubUrl,
    Map<String, String>? headers,
  }) async {
    if (inlineSubText != null && inlineSubText.trim().isNotEmpty) {
      final cues = _parseSubtitles(inlineSubText);
      if (cues.isNotEmpty && mounted) {
        setState(() => _subtitleCues = cues);
        return;
      }
    }

    final candidates = <String>[
      if (widget.subtitleUrl != null && widget.subtitleUrl!.trim().isNotEmpty)
        _resolvedUrl(widget.subtitleUrl!),
      if (streamtapeSubUrl != null && streamtapeSubUrl.trim().isNotEmpty)
        streamtapeSubUrl.trim(),
    ];

    for (final url in candidates) {
      try {
        final res = await http
            .get(Uri.parse(url), headers: headers)
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          final text = utf8.decode(res.bodyBytes, allowMalformed: true).trim();
          if (text.isNotEmpty && !text.toLowerCase().startsWith('<!doctype')) {
            final cues = _parseSubtitles(text);
            if (cues.isNotEmpty && mounted) {
              setState(() => _subtitleCues = cues);
              return;
            }
          }
        }
      } catch (_) {}
    }
  }

  List<_SubtitleCue> _parseSubtitles(String raw) {
    final normalized = raw
        .replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();

    if (normalized.isEmpty) return const [];

    final blocks = normalized.split(RegExp(r'\n\s*\n'));
    final cues = <_SubtitleCue>[];

    for (final block in blocks) {
      final lines = block
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.length < 2) continue;

      int timeLineIdx = -1;
      for (int i = 0; i < lines.length; i++) {
        if (lines[i].contains('-->')) {
          timeLineIdx = i;
          break;
        }
      }
      if (timeLineIdx == -1 || timeLineIdx + 1 >= lines.length) continue;

      final parts = lines[timeLineIdx].split('-->');
      if (parts.length != 2) continue;

      final start = _parseTimestamp(parts[0]);
      final end = _parseTimestamp(parts[1]);
      if (start == null || end == null) continue;

      final text = lines
          .sublist(timeLineIdx + 1)
          .join('\n')
          .replaceAll(RegExp(r'<[^>]*>'), '')
          .trim();

      if (text.isNotEmpty) {
        cues.add(_SubtitleCue(start: start, end: end, text: text));
      }
    }

    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }

  Duration? _parseTimestamp(String raw) {
    final token = raw.trim().split(RegExp(r'\s+')).first.replaceAll(',', '.');
    final segs = token.split(':');
    if (segs.length < 2 || segs.length > 3) return null;

    int hours = 0;
    int minutes = 0;
    String secPart = '';

    if (segs.length == 3) {
      hours = int.tryParse(segs[0]) ?? 0;
      minutes = int.tryParse(segs[1]) ?? 0;
      secPart = segs[2];
    } else {
      minutes = int.tryParse(segs[0]) ?? 0;
      secPart = segs[1];
    }

    final secSplit = secPart.split('.');
    final seconds = int.tryParse(secSplit[0]) ?? 0;
    final millisStr = secSplit.length > 1
        ? secSplit[1].padRight(3, '0').substring(0, 3)
        : '0';
    final millis = int.tryParse(millisStr) ?? 0;

    return Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      milliseconds: millis,
    );
  }

  String _findCurrentCaption(Duration position) {
    if (_subtitleCues.isEmpty) return '';
    int low = 0;
    int high = _subtitleCues.length - 1;

    while (low <= high) {
      final mid = (low + high) >> 1;
      final cue = _subtitleCues[mid];
      if (position < cue.start) {
        high = mid - 1;
      } else if (position > cue.end) {
        low = mid + 1;
      } else {
        return cue.text;
      }
    }
    return '';
  }

  Future<void> _initNativePlayer(
    String streamUrl, {
    Map<String, String>? headers,
    String? inlineSubText,
    String? streamtapeSubUrl,
    bool fromInit = false,
  }) async {
    if (_isTryingNativeInit) return;
    _isTryingNativeInit = true;

    if (!fromInit && mounted) {
      setState(() {
        _nativeError = null;
        _nativeErrorDetail = null;
        _codecProblem = false;
        _isLoading = true;
      });
    }

    VideoPlayerController? controller;
    try {
      final resolved = _resolvedUrl(streamUrl);
      final parsedUri = Uri.parse(resolved);
      final reqHeaders = <String, String>{
        'Accept': '*/*',
        if (headers != null) ...headers,
      };

      controller = VideoPlayerController.networkUrl(
        parsedUri,
        httpHeaders: reqHeaders,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
      );

      await controller.initialize().timeout(const Duration(seconds: 45));
      // Audio plays but there is no picture: the phone cannot decode this
      // video track (H.265 / 10-bit / HDR). Treat it as a codec problem.
      if (controller.value.size.isEmpty) {
        throw StateError('MediaCodecVideoRenderer: video track not supported');
      }
      if (!mounted) {
        await controller.dispose();
        return;
      }

      final previous = _nativeController;
      _extractTimer?.cancel();
      _webController?.loadRequest(Uri.parse('about:blank'));

      // Bageta balapu thanak thiyenawa nam ethanata seek karanawa
      if (widget.initialPositionSeconds > 0) {
        final totalSec = controller.value.duration.inSeconds;
        if (totalSec == 0 || widget.initialPositionSeconds < totalSec - 5) {
          await controller.seekTo(
            Duration(seconds: widget.initialPositionSeconds),
          );
        }
      }

      setState(() {
        _nativeController = controller;
        _useNativePlayer = true;
        _isLoading = false;
        _showControls = true;
        _nativeError = null;
        _nativeErrorDetail = null;
      });

      if (previous != null && previous != controller) {
        unawaited(previous.dispose());
      }

      await controller.play();
      _startHideControlsTimer();
      _startProgressSyncTimer();

      unawaited(
        _loadSubtitlesInBackground(
          inlineSubText: inlineSubText,
          streamtapeSubUrl: streamtapeSubUrl,
          headers: headers,
        ),
      );
    } catch (e) {
      _isTryingNativeInit = false;
      if (controller != null) {
        unawaited(controller.dispose());
      }
      if (!mounted) return;
      if (_isDirectVideoFile(streamUrl) && _webController == null) {
        final rawErr = e.toString().replaceAll('\n', ' ').trim();
        final shortErr =
            rawErr.length > 150 ? '${rawErr.substring(0, 150)}...' : rawErr;
        final lower = rawErr.toLowerCase();
        final codecProblem = lower.contains('mediacodec') ||
            lower.contains('decoder') ||
            lower.contains('exceeds_capabilities') ||
            lower.contains('format_supported') ||
            lower.contains('video track not supported');
        setState(() {
          _useNativePlayer = false;
          _isLoading = false;
          _nativeError = codecProblem
              ? 'මේ video file එකේ format එක (H.265 / 10-bit) ඔයාගේ phone එකට play කරන්න බැහැ.\nExternal player (VLC / MX Player) එකෙන් බලන්න.'
              : 'Video එක play කරන්න බැරි වුණා.\nRetry ඔබන්න, නැත්නම් Web Player / External Player එකෙන් බලන්න.';
          _nativeErrorDetail = shortErr;
          _codecProblem = codecProblem;
        });
      } else if (_webController == null) {
        _initWebView(_targetUrl);
      } else {
        setState(() {
          _useNativePlayer = false;
          _isLoading = false;
        });
      }
    }
  }

  void _openHtml5FallbackPlayer() {
    // '<' is escaped so a link can never close the <script> tag (XSS).
    final safeVideo = jsonEncode(_targetUrl).replaceAll('<', r'\u003C');
    final rawSub = (widget.subtitleUrl != null &&
            widget.subtitleUrl!.trim().isNotEmpty)
        ? _resolvedUrl(widget.subtitleUrl!)
        : '';
    final safeSub = jsonEncode(rawSub).replaceAll('<', r'\u003C');

    final html = '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<style>
  html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; display: flex; align-items: center; justify-content: center; }
  video { width: 100%; height: 100%; background: #000; object-fit: contain; }
  video::cue { background: rgba(0,0,0,0.82); color: #fff; font-size: 16px; line-height: 1.4; }
</style>
</head>
<body>
<video id="v" controls playsinline autoplay crossorigin="anonymous"></video>
<script>
(async function() {
  var videoUrl = $safeVideo;
  var subUrl = $safeSub;
  var v = document.getElementById('v');
  v.src = videoUrl;
  if (subUrl) {
    try {
      var res = await fetch(subUrl, { mode: 'cors' });
      if (res.ok) {
        var text = (await res.text()).replace(/^\uFEFF/, '').replace(/\r\n|\r/g, '\n').trim();
        if (text && !/^WEBVTT/i.test(text)) {
          text = 'WEBVTT\n\n' + text.replace(/(\d{1,2}:\d{2}:\d{2}),(\d{3})/g, '\$1.\$2') + '\n';
        }
        var blob = new Blob([text], { type: 'text/vtt; charset=utf-8' });
        var track = document.createElement('track');
        track.kind = 'captions';
        track.label = 'Sinhala';
        track.srclang = 'si';
        track.src = URL.createObjectURL(blob);
        track.default = true;
        v.appendChild(track);
        v.addEventListener('loadedmetadata', function() {
          for (var i = 0; i < v.textTracks.length; i++) v.textTracks[i].mode = 'showing';
        });
      }
    } catch (_) {}
  }
  v.play().catch(function(){});
})();
</script>
</body>
</html>
''';

    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
          },
        ),
      )
      ..loadHtmlString(html, baseUrl: 'https://auracinema.duckdns.org/');

    setState(() {
      _webController = ctrl;
      _useNativePlayer = false;
      _nativeError = null;
      _nativeErrorDetail = null;
      _isLoading = true;
    });
  }

  void _initStreamtape(String embedUrl) {
    _initWebView(embedUrl);

    // Fast checks first (video usually shows up right after Play), then slower ones for about a minute,
    // so tapping Play late still switches to the smooth native player.
    void schedule(Duration every) {
      _extractTimer?.cancel();
      _extractTimer = Timer.periodic(every, (_) async {
        if (!mounted || _useNativePlayer) {
          _extractTimer?.cancel();
          return;
        }

        _extractAttempts++;
        if (_extractAttempts == 12) {
          schedule(const Duration(seconds: 2));
        }
        if (_extractAttempts > 38) {
          _extractTimer?.cancel();
          return;
        }

        await _tryExtractStreamtapeMp4();
      });
    }

    schedule(const Duration(milliseconds: 600));
  }

  Future<void> _tryExtractStreamtapeMp4() async {
    final controller = _webController;
    if (controller == null || _isTryingNativeInit) return;

    try {
      final rawResult = await controller.runJavaScriptReturningResult('''
        (async function() {
          try {
            var videoEl = document.querySelector('video');
            var sourceEl = document.querySelector('video source');
            var candidates = [
              videoEl ? videoEl.currentSrc : '',
              videoEl ? videoEl.src : '',
              sourceEl ? sourceEl.src : '',
              document.getElementById('robotlink') ? document.getElementById('robotlink').textContent : '',
              document.getElementById('norobotlink') ? document.getElementById('norobotlink').textContent : '',
              document.getElementById('ideoolink') ? document.getElementById('ideoolink').textContent : ''
            ];
            var foundUrl = '';
            for (var i = 0; i < candidates.length; i++) {
              var val = (candidates[i] || '').trim();
              if (val && (val.includes('get_video?') || val.includes('tapecontent') || val.includes('.mp4'))) {
                foundUrl = val;
                break;
              }
            }
            if (!foundUrl) return '';

            var tracks = document.querySelectorAll('track');
            var subUrl = '';
            for (var j = 0; j < tracks.length; j++) {
              var tSrc = (tracks[j].getAttribute('src') || tracks[j].src || '').trim();
              if (tSrc) {
                subUrl = tSrc;
                var lbl = (tracks[j].label || tracks[j].srclang || '').toLowerCase();
                if (lbl.includes('si') || lbl.includes('sinhala') || lbl.includes('singhalese')) {
                  break;
                }
              }
            }

            var subText = '';
            if (subUrl) {
              try {
                var ctrl = new AbortController();
                var tid = setTimeout(function() { ctrl.abort(); }, 2500);
                var resp = await fetch(subUrl, { signal: ctrl.signal });
                clearTimeout(tid);
                if (resp.ok) {
                  subText = await resp.text();
                }
              } catch (e) {}
            }

            return JSON.stringify({
              url: foundUrl,
              subUrl: subUrl,
              subText: subText,
              ua: navigator.userAgent
            });
          } catch (e) {}
          return '';
        })();
      ''');

      dynamic decoded = rawResult;
      if (decoded is String && decoded.isNotEmpty) {
        decoded = jsonDecode(decoded);
        if (decoded is String && decoded.isNotEmpty) {
          decoded = jsonDecode(decoded);
        }
      }

      if (decoded is Map && decoded['url'] != null) {
        String extractedUrl = decoded['url'].toString().trim();
        String extractedSubUrl = (decoded['subUrl'] ?? '').toString().trim();
        final extractedSubText = (decoded['subText'] ?? '').toString();
        final userAgent = decoded['ua']?.toString() ?? '';

        if (extractedUrl.isEmpty || extractedUrl.startsWith('blob:')) return;
        if (extractedUrl.startsWith('//')) {
          extractedUrl = 'https:$extractedUrl';
        } else if (extractedUrl.startsWith('/')) {
          extractedUrl = 'https://streamtape.com$extractedUrl';
        }
        if (extractedUrl.contains('get_video?') &&
            !extractedUrl.contains('stream=1')) {
          extractedUrl = '$extractedUrl&stream=1';
        }

        if (extractedSubUrl.startsWith('//')) {
          extractedSubUrl = 'https:$extractedSubUrl';
        } else if (extractedSubUrl.startsWith('/')) {
          extractedSubUrl = 'https://streamtape.com$extractedSubUrl';
        }

        await _initNativePlayer(
          extractedUrl,
          inlineSubText: extractedSubText,
          streamtapeSubUrl: extractedSubUrl,
          headers: {
            'Referer': 'https://streamtape.com/',
            if (userAgent.isNotEmpty) 'User-Agent': userAgent,
          },
        );
      }
    } catch (_) {}
  }

  void _initWebView(String urlToLoad) {
    final isStape = _isStreamtape(urlToLoad);

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final url = request.url.toLowerCase();
            final host = Uri.tryParse(url)?.host ?? '';

            if (_blockedHosts.any((b) => host.contains(b) || url.contains(b))) {
              return NavigationDecision.prevent;
            }

            if (isStape &&
                (url.startsWith('http://') || url.startsWith('https://'))) {
              final isAllowedStape =
                  _streamtapeDomains.any((d) => host.contains(d));
              if (!isAllowedStape) {
                return NavigationDecision.prevent;
              }
            }

            if (url.startsWith('http://') ||
                url.startsWith('https://') ||
                url.startsWith('data:') ||
                url.startsWith('about:') ||
                url.startsWith('blob:')) {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
          onPageStarted: (_) {
            _injectSafeAntiAdScript();
          },
          onPageFinished: (_) {
            if (!mounted) return;
            setState(() => _isLoading = false);
            _injectSafeAntiAdScript();
            if (isStape) {
              _tryExtractStreamtapeMp4();
            }
          },
        ),
      );

    if (_isYouTube(urlToLoad)) {
      controller.loadRequest(
        Uri.parse(urlToLoad),
        headers: const {'Referer': 'https://auracinema.duckdns.org/'},
      );
    } else {
      controller.loadRequest(Uri.parse(urlToLoad));
    }

    _webController = controller;
  }

  void _injectSafeAntiAdScript() {
    _webController?.runJavaScript('''
      (function() {
        try {
          window.open = function() { return null; };
          window.alert = function() {};
          window.confirm = function() { return true; };
          window.prompt = function() { return null; };

          function cleanSafe() {
            document.querySelectorAll('a[target="_blank"], a[href^="http"]').forEach(function(a) {
              var href = (a.href || '').toLowerCase();
              if (href &&
                  !href.includes('streamtape') &&
                  !href.includes('stape') &&
                  !href.includes('strcloud') &&
                  !href.includes('tapecontent') &&
                  !href.includes('youtube') &&
                  !href.includes('auracinema')) {
                a.removeAttribute('href');
                a.setAttribute('target', '_self');
                a.style.pointerEvents = 'none';
              }
            });

            document.querySelectorAll('iframe').forEach(function(f) {
              var s = (f.src || '').toLowerCase();
              if (s &&
                  !s.includes('streamtape') &&
                  !s.includes('stape') &&
                  !s.includes('youtube')) {
                f.remove();
              }
            });
          }

          cleanSafe();
          if (!window.__auraSafeCleaner) {
            window.__auraSafeCleaner = true;
            var pending = null;
            var schedule = function() {
              if (pending) return;
              pending = setTimeout(function() { pending = null; cleanSafe(); }, 700);
            };
            // Only newly added elements matter; the player's clock/progress updates do not trigger a scan.
            new MutationObserver(schedule).observe(document.documentElement, { childList: true, subtree: true });
            setInterval(cleanSafe, 4000);
          }
        } catch (e) {}
      })();
    ''');
  }

  void _startHideControlsTimer() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted &&
          _nativeController != null &&
          _nativeController!.value.isPlaying) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) {
      _startHideControlsTimer();
    }
  }

  void _toggleSubtitles() {
    if (_subtitleCues.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('මෙම චිත්‍රපටය සඳහා subtitle file එකක් හමු නොවීය.'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    final next = !_subtitlesEnabled;
    setState(() => _subtitlesEnabled = next);
    _startHideControlsTimer();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(next ? 'Sinhala Subtitles ON' : 'Subtitles OFF'),
        duration: const Duration(milliseconds: 1100),
      ),
    );
  }

  Future<void> _setLandscape(bool enable) async {
    if (enable) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  Future<void> _toggleOrientation() async {
    final next = !_isLandscape;
    setState(() => _isLandscape = next);
    await _setLandscape(next);
  }

  Future<void> _openExternally() async {
    final uri = Uri.tryParse(_targetUrl);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  Future<void> _seekRelative(int seconds) async {
    final c = _nativeController;
    if (c == null) return;
    final current = c.value.position;
    final max = c.value.duration;
    var target = current + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (target > max) target = max;
    await c.seekTo(target);
    _startHideControlsTimer();
    unawaited(_syncNativeProgress(force: true));
  }

  Future<void> _cycleSpeed() async {
    final c = _nativeController;
    if (c == null) return;
    const speeds = [1.0, 1.25, 1.5, 2.0];
    final nextIdx = (speeds.indexOf(_playbackSpeed) + 1) % speeds.length;
    final nextSpeed = speeds[nextIdx];
    await c.setPlaybackSpeed(nextSpeed);
    setState(() => _playbackSpeed = nextSpeed);
    _startHideControlsTimer();
  }

  Widget _buildNativePlayerBody() {
    final controller = _nativeController!;

    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final duration = value.duration;
        final position = value.position;
        final totalMs = duration.inMilliseconds;
        final currentMs =
            position.inMilliseconds.clamp(0, totalMs > 0 ? totalMs : 1);
        final hasSub = _subtitleCues.isNotEmpty;
        final isSubActive = hasSub && _subtitlesEnabled;
        final captionText = isSubActive ? _findCurrentCaption(position) : '';

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: AspectRatio(
                  aspectRatio:
                      value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
                  child: VideoPlayer(controller),
                ),
              ),
              if (value.isBuffering)
                const Center(
                  child: CircularProgressIndicator(color: _accentOrange),
                ),
              if (captionText.isNotEmpty)
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: _showControls ? 88 : 24,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          captionText,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: _isLandscape ? 17 : 14,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                            shadows: const [
                              Shadow(
                                color: Colors.black,
                                blurRadius: 4,
                                offset: Offset(1, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_showControls)
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.75),
                        Colors.transparent,
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.85),
                      ],
                      stops: const [0.0, 0.25, 0.7, 1.0],
                    ),
                  ),
                  child: SafeArea(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              if (_isLandscape)
                                IconButton(
                                  icon: const Icon(
                                    Icons.arrow_back_rounded,
                                    color: Colors.white,
                                  ),
                                  onPressed: () => Navigator.pop(context),
                                ),
                              if (_isLandscape)
                                Expanded(
                                  child: Text(
                                    widget.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                )
                              else
                                const Spacer(),
                              if (hasSub) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _accentOrange.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: _accentOrange,
                                      width: 0.8,
                                    ),
                                  ),
                                  child: const Text(
                                    'SINHALA SUB',
                                    style: TextStyle(
                                      color: _accentOrange,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF10B981)
                                      .withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFF10B981),
                                    width: 0.8,
                                  ),
                                ),
                                child: const Text(
                                  'AD-FREE',
                                  style: TextStyle(
                                    color: Color(0xFF10B981),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              iconSize: 36,
                              color: Colors.white,
                              icon: const Icon(Icons.replay_10_rounded),
                              onPressed: () => _seekRelative(-10),
                            ),
                            const SizedBox(width: 28),
                            Container(
                              decoration: const BoxDecoration(
                                color: _accentOrange,
                                shape: BoxShape.circle,
                              ),
                              child: IconButton(
                                iconSize: 42,
                                color: Colors.black,
                                icon: Icon(
                                  value.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                ),
                                onPressed: () async {
                                  if (value.isPlaying) {
                                    await controller.pause();
                                    _hideControlsTimer?.cancel();
                                    unawaited(_syncNativeProgress(force: true));
                                  } else {
                                    await controller.play();
                                    _startHideControlsTimer();
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 28),
                            IconButton(
                              iconSize: 36,
                              color: Colors.white,
                              icon: const Icon(Icons.forward_10_rounded),
                              onPressed: () => _seekRelative(10),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  activeTrackColor: _accentOrange,
                                  inactiveTrackColor: Colors.white24,
                                  thumbColor: _accentOrange,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6,
                                  ),
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 12,
                                  ),
                                  trackHeight: 3,
                                ),
                                child: Slider(
                                  value: currentMs.toDouble(),
                                  min: 0,
                                  max: (totalMs > 0 ? totalMs : 1).toDouble(),
                                  onChanged: (val) {
                                    controller.seekTo(
                                      Duration(milliseconds: val.toInt()),
                                    );
                                    _startHideControlsTimer();
                                  },
                                  onChangeEnd: (_) {
                                    unawaited(_syncNativeProgress(force: true));
                                  },
                                ),
                              ),
                              Row(
                                children: [
                                  Text(
                                    '${_formatDuration(position)} / ${_formatDuration(duration)}',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const Spacer(),
                                  GestureDetector(
                                    onTap: _toggleSubtitles,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isSubActive
                                            ? _accentOrange
                                                .withValues(alpha: 0.22)
                                            : Colors.white12,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: isSubActive
                                              ? _accentOrange
                                              : Colors.transparent,
                                          width: 0.9,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.closed_caption_rounded,
                                            size: 14,
                                            color: isSubActive
                                                ? _accentOrange
                                                : Colors.white54,
                                          ),
                                          const SizedBox(width: 3),
                                          Text(
                                            'CC',
                                            style: TextStyle(
                                              color: isSubActive
                                                  ? _accentOrange
                                                  : Colors.white54,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  GestureDetector(
                                    onTap: _cycleSpeed,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white12,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '${_playbackSpeed}x',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 34,
                                      minHeight: 34,
                                    ),
                                    icon: Icon(
                                      _isMuted
                                          ? Icons.volume_off_rounded
                                          : Icons.volume_up_rounded,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                    onPressed: () async {
                                      final next = !_isMuted;
                                      await controller.setVolume(next ? 0 : 1);
                                      setState(() => _isMuted = next);
                                      _startHideControlsTimer();
                                    },
                                  ),
                                  IconButton(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 34,
                                      minHeight: 34,
                                    ),
                                    icon: Icon(
                                      _isLandscape
                                          ? Icons.fullscreen_exit_rounded
                                          : Icons.fullscreen_rounded,
                                      color: _accentOrange,
                                      size: 24,
                                    ),
                                    onPressed: _toggleOrientation,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _extractTimer?.cancel();
    _hideControlsTimer?.cancel();
    _progressSyncTimer?.cancel();

    final movieId = widget.movieId;
    final c = _nativeController;
    if (movieId != null && movieId > 0 && c != null && c.value.isInitialized) {
      final posSec = c.value.position.inSeconds;
      final durSec = c.value.duration.inSeconds;
      unawaited(
        _watchHistoryService.saveProgress(
          movieId: movieId,
          episodeId: widget.episodeId,
          title: widget.title,
          posterUrl: widget.posterUrl,
          type: widget.type,
          positionSeconds: posSec,
          durationSeconds: durSec,
        ),
      );
    }

    _nativeController?.dispose();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  /// Web (embed) player layout.
  /// Portrait: a 16:9 box in the middle of the screen, kept inside the safe
  /// area, so the player's own bottom bar (settings, time) is never hidden
  /// behind the Android navigation bar. Landscape: full screen (system bars
  /// are hidden).
  Widget _buildWebBody() {
    final web = WebViewWidget(controller: _webController!);

    if (_isLandscape) {
      return SafeArea(top: false, bottom: false, child: web);
    }

    return SafeArea(
      top: false,
      child: Align(
        alignment: Alignment.center,
        child: AspectRatio(aspectRatio: 16 / 9, child: web),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: _isLandscape
            ? null
            : AppBar(
                backgroundColor: _bgDark,
                foregroundColor: Colors.white,
                title: Text(
                  widget.title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                actions: [
                  IconButton(
                    icon: const Icon(
                      Icons.open_in_browser_rounded,
                      color: Colors.white70,
                      size: 22,
                    ),
                    tooltip: 'Open External',
                    onPressed: _openExternally,
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.fullscreen_rounded,
                      color: _accentOrange,
                      size: 26,
                    ),
                    tooltip: 'Horizontal Fullscreen',
                    onPressed: _toggleOrientation,
                  ),
                ],
              ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (_useNativePlayer && _nativeController != null)
              _buildNativePlayerBody()
            else if (_webController != null)
              _buildWebBody()
            else if (_nativeError != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AuraAlertIcon(
                        color: _accentOrange,
                        size: 46,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _nativeError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                      if (_nativeErrorDetail != null &&
                          _nativeErrorDetail!.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white10,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _nativeErrorDetail!,
                            textAlign: TextAlign.center,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 10.5,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          if (!_codecProblem)
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _accentOrange,
                              foregroundColor: Colors.black,
                              shape: const StadiumBorder(),
                            ),
                            onPressed: () => _initNativePlayer(_targetUrl),
                            icon: const AuraRefreshIcon(
                              color: Colors.black,
                              size: 16,
                            ),
                            label: const Text(
                              'Retry',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          if (!_codecProblem)
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white30),
                              shape: const StadiumBorder(),
                            ),
                            onPressed: _openHtml5FallbackPlayer,
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 18,
                            ),
                            label: const Text('Web Player'),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white30),
                              shape: const StadiumBorder(),
                            ),
                            onPressed: _openExternally,
                            icon: const Icon(
                              Icons.open_in_browser_rounded,
                              size: 17,
                            ),
                            label: const Text('External'),
                          ),
                          if (_codecProblem)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white30),
                                shape: const StadiumBorder(),
                              ),
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: _targetUrl),
                                );
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Link copied - VLC / MX Player එකේ Network Stream එකට paste කරන්න',
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.copy_rounded, size: 16),
                              label: const Text('Copy link'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 450),
                child: _isLoading
                    ? _PlayerLoader(
                        key: const ValueKey('player-loader'),
                        posterUrl: widget.posterUrl,
                        title: widget.title,
                        accent: _accentOrange,
                      )
                    : const SizedBox.shrink(key: ValueKey('player-ready')),
              ),
            ),
            if (_isLandscape && !_useNativePlayer)
              Positioned(
                top: 14,
                right: 14,
                child: SafeArea(
                  child: Material(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(24),
                    child: IconButton(
                      icon: const Icon(
                        Icons.fullscreen_exit_rounded,
                        color: _accentOrange,
                        size: 26,
                      ),
                      tooltip: 'Exit Fullscreen',
                      onPressed: _toggleOrientation,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SubtitleCue {
  final Duration start;
  final Duration end;
  final String text;

  const _SubtitleCue({
    required this.start,
    required this.end,
    required this.text,
  });
}
/// Loading overlay shown while the player starts: blurred poster, pulsing
/// Aura logo and a spinning ring. Pure Dart, so it is Shorebird patch-safe.
class _PlayerLoader extends StatefulWidget {
  final String? posterUrl;
  final String title;
  final Color accent;

  const _PlayerLoader({
    super.key,
    required this.posterUrl,
    required this.title,
    required this.accent,
  });

  @override
  State<_PlayerLoader> createState() => _PlayerLoaderState();
}

class _PlayerLoaderState extends State<_PlayerLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final poster = widget.posterUrl;
    final hasPoster = poster != null && poster.isNotEmpty;

    return RepaintBoundary(
      child: SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFF05070D)),
          if (hasPoster)
            CachedNetworkImage(
              imageUrl: poster,
              fit: BoxFit.cover,
              color: Colors.black.withValues(alpha: 0.72),
              colorBlendMode: BlendMode.darken,
              memCacheWidth: 240, // small decode: it is only a backdrop
              errorWidget: (_, _, _) => const SizedBox.shrink(),
              placeholder: (_, _) => const SizedBox.shrink(),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.35),
                  Colors.black.withValues(alpha: 0.75),
                ],
              ),
            ),
          ),
          Center(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final t = _controller.value;
                final pulse = 0.94 + 0.06 * math.sin(t * 2 * math.pi);
                final textOpacity =
                    0.55 + 0.45 * (0.5 + 0.5 * math.sin(t * 2 * math.pi));

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 96,
                      height: 96,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CustomPaint(
                            size: const Size(96, 96),
                            painter: _LoaderRingPainter(
                              progress: t,
                              color: widget.accent,
                            ),
                          ),
                          Transform.scale(
                            scale: pulse,
                            child: const AuraBlueLogo(size: 46),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Opacity(
                      opacity: textOpacity,
                      child: const Text(
                        'Loading player...',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _LoaderRingPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _LoaderRingPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(3, 3, size.width - 6, size.height - 6);

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Colors.white.withValues(alpha: 0.14);
    canvas.drawArc(rect, 0, 2 * math.pi, false, track);

    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.5
      ..color = color;
    canvas.drawArc(rect, progress * 2 * math.pi - math.pi / 2, math.pi * 1.1,
        false, arc);
  }

  @override
  bool shouldRepaint(covariant _LoaderRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
