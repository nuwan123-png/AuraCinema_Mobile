import 'dart:async';

import 'package:flutter/material.dart';

/// Horizontal picture strip that glides by itself, one picture at a time.
/// Stops while the user is touching it (and for a few seconds after),
/// and goes back to the start after the last picture.
class AutoScrollGallery extends StatefulWidget {
  final List<String> urls;
  final Color borderColor;
  final Color placeholderColor;
  final double height;
  final double itemWidth;
  final double gap;
  final Duration interval;

  const AutoScrollGallery({
    super.key,
    required this.urls,
    required this.borderColor,
    required this.placeholderColor,
    this.height = 115,
    this.itemWidth = 185,
    this.gap = 10,
    this.interval = const Duration(seconds: 3),
  });

  @override
  State<AutoScrollGallery> createState() => _AutoScrollGalleryState();
}

class _AutoScrollGalleryState extends State<AutoScrollGallery> {
  final ScrollController _controller = ScrollController();
  Timer? _timer;
  DateTime _lastTouch = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.interval, (_) => _advance());
  }

  void _advance() {
    if (!mounted || !_controller.hasClients) return;
    if (DateTime.now().difference(_lastTouch) < const Duration(seconds: 6)) {
      return;
    }

    final position = _controller.position;
    if (position.maxScrollExtent <= 0) return; // everything already fits

    final step = widget.itemWidth + widget.gap;
    final atEnd = position.pixels >= position.maxScrollExtent - 4;
    final target = atEnd
        ? 0.0
        : (position.pixels + step).clamp(0.0, position.maxScrollExtent);

    _controller.animateTo(
      target,
      duration: Duration(milliseconds: atEnd ? 700 : 450),
      curve: Curves.easeInOut,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      child: Listener(
        onPointerDown: (_) => _lastTouch = DateTime.now(),
        onPointerMove: (_) => _lastTouch = DateTime.now(),
        child: ListView.separated(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: widget.urls.length,
          separatorBuilder: (_, __) => SizedBox(width: widget.gap),
          itemBuilder: (context, index) {
            return Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: widget.borderColor),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Image.network(
                  widget.urls[index],
                  width: widget.itemWidth,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    width: widget.itemWidth,
                    color: widget.placeholderColor,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
