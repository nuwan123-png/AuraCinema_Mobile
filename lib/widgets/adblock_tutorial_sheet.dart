import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../services/app_config_service.dart';
import '../theme/aura_theme.dart';

// NOTE: no new Material icons here on purpose. A Shorebird patch cannot ship new icon-font glyphs,
// so this file only uses emoji, text and Icons.play_arrow_rounded (already in the installed app).
const Color _tutorialGreen = Color(0xFF10B981);

/// "Ads වැඩියි ද?" strip. It looks the tutorial up by itself and shows nothing
/// when the website has no tutorial video published.
class AdblockTutorialStrip extends StatefulWidget {
  const AdblockTutorialStrip({super.key});

  @override
  State<AdblockTutorialStrip> createState() => _AdblockTutorialStripState();
}

class _AdblockTutorialStripState extends State<AdblockTutorialStrip> {
  AdblockTutorial? _tutorial;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final tutorial = await AppConfigService().fetchAdblockTutorial();
    if (mounted && tutorial != null) {
      setState(() => _tutorial = tutorial);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tutorial = _tutorial;
    if (tutorial == null) return const SizedBox.shrink();

    final glass = Theme.of(context).extension<AuraGlassColors>()!;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => showAdblockTutorialSheet(context, tutorial),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: _tutorialGreen.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _tutorialGreen.withValues(alpha: 0.32)),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _tutorialGreen.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text('🛡️', style: TextStyle(fontSize: 18)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ads වැඩියි ද?',
                      style: TextStyle(
                        color: glass.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Ad Blocker දාගන්න හැටි video එක බලන්න',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: glass.textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.fromLTRB(6, 5, 11, 5),
                decoration: BoxDecoration(
                  color: _tutorialGreen,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.play_arrow_rounded,
                        color: Color(0xFF05140E), size: 18),
                    SizedBox(width: 2),
                    Text(
                      'Watch',
                      style: TextStyle(
                        color: Color(0xFF05140E),
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showAdblockTutorialSheet(
  BuildContext context,
  AdblockTutorial tutorial,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AdblockTutorialSheet(tutorial: tutorial),
  );
}

class _AdblockTutorialSheet extends StatefulWidget {
  final AdblockTutorial tutorial;

  const _AdblockTutorialSheet({required this.tutorial});

  @override
  State<_AdblockTutorialSheet> createState() => _AdblockTutorialSheetState();
}

class _AdblockTutorialSheetState extends State<_AdblockTutorialSheet> {
  VideoPlayerController? _controller;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final controller =
        VideoPlayerController.networkUrl(Uri.parse(widget.tutorial.url));
    _controller = controller;
    try {
      await controller.initialize().timeout(const Duration(seconds: 15));
      if (!mounted) return;
      setState(() {});
      await controller.play();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _retry() async {
    final old = _controller;
    setState(() {
      _controller = null;
      _failed = false;
    });
    await old?.dispose();
    await _start();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  String _format(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$minutes:$seconds' : '$minutes:$seconds';
  }

  Widget _buildVideoArea(VideoPlayerController? controller, bool ready) {
    if (_failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Video එක load කරන්න බැරි වුණා.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              TextButton(
                onPressed: _retry,
                child: const Text(
                  'නැවත try කරන්න',
                  style: TextStyle(
                    color: _tutorialGreen,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (!ready || controller == null) {
      final poster = widget.tutorial.posterUrl;
      return Stack(
        fit: StackFit.expand,
        children: [
          if (poster != null)
            Image.network(
              poster,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          const ColoredBox(color: Color(0x66000000)),
          const Center(
            child: CircularProgressIndicator(color: _tutorialGreen),
          ),
        ],
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (controller.value.isPlaying) {
          controller.pause();
        } else {
          controller.play();
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          VideoPlayer(controller),
          ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: controller,
            builder: (_, value, _) {
              if (value.isPlaying) return const SizedBox.shrink();
              return Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black54,
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 40,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<AuraGlassColors>()!;
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized && !_failed;
    final media = MediaQuery.of(context);
    final videoRatio = (controller != null &&
            ready &&
            controller.value.aspectRatio > 0)
        ? controller.value.aspectRatio
        : 16 / 9;

    return Container(
      decoration: BoxDecoration(
        color: glass.modalSurface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(top: BorderSide(color: glass.glassBorder)),
      ),
      padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + media.padding.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: glass.glassBorder,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _tutorialGreen.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text('🛡️', style: TextStyle(fontSize: 18)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ad Blocker එකක් දාගන්නේ කොහොමද?',
                        style: TextStyle(
                          color: glass.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Video එක බලලා ඒ විදිහටම කරන්න.',
                        style: TextStyle(
                          color: glass.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      '✕',
                      style: TextStyle(
                        color: glass.textSecondary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: media.size.height * 0.5),
                child: AspectRatio(
                  aspectRatio: videoRatio,
                  child: ColoredBox(
                    color: Colors.black,
                    child: _buildVideoArea(controller, ready),
                  ),
                ),
              ),
            ),
            if (controller != null && ready) ...[
              VideoProgressIndicator(
                controller,
                allowScrubbing: true,
                padding: const EdgeInsets.symmetric(vertical: 10),
                colors: const VideoProgressColors(
                  playedColor: _tutorialGreen,
                  bufferedColor: Colors.white24,
                  backgroundColor: Colors.white12,
                ),
              ),
              ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: controller,
                builder: (_, value, _) => Text(
                  '${_format(value.position)} / ${_format(value.duration)}',
                  style: TextStyle(color: glass.textSecondary, fontSize: 11.5),
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _tutorialGreen,
                  foregroundColor: const Color(0xFF05140E),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: const StadiumBorder(),
                ),
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text(
                  'හරි, තේරුණා',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
