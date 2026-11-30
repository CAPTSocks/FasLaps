import 'dart:math' as math;
import 'package:flutter/material.dart';

const Color _medianColor = Colors.purpleAccent;

class _MedianResult {
  final double time;
  final int lapIndex;
  final int excludedCount;

  const _MedianResult({
    required this.time,
    required this.lapIndex,
    required this.excludedCount,
  });
}

_MedianResult _calculateMedian(List<double> lapTimes) {
  // Sort indices so the bars stay in their original chronological order.
  final sortedIndices = List<int>.generate(lapTimes.length, (index) => index);

  sortedIndices.sort((a, b) {
    final comparison = lapTimes[a].compareTo(lapTimes[b]);
    return comparison != 0 ? comparison : a.compareTo(b);
  });

  // Keep all laps when there are three or fewer.
  final excludedCount = sortedIndices.length > 3 ? 3 : 0;

  if (excludedCount > 0) {
    sortedIndices.removeRange(
      sortedIndices.length - excludedCount,
      sortedIndices.length,
    );
  }

  final middle = sortedIndices.length ~/ 2;

  if (sortedIndices.length.isOdd) {
    final medianIndex = sortedIndices[middle];

    return _MedianResult(
      time: lapTimes[medianIndex],
      lapIndex: medianIndex,
      excludedCount: excludedCount,
    );
  }

  // With two middle laps, use their average for the line and highlight
  // the faster middle lap, which corresponds to an actual bar.
  final lowerIndex = sortedIndices[middle - 1];
  final upperIndex = sortedIndices[middle];

  return _MedianResult(
    time: (lapTimes[lowerIndex] + lapTimes[upperIndex]) / 2,
    lapIndex: lowerIndex,
    excludedCount: excludedCount,
  );
}

class HistoryLapTimeGraph extends StatefulWidget {
  final List<double> lapTimes;

  const HistoryLapTimeGraph({super.key, required this.lapTimes});

  @override
  State<HistoryLapTimeGraph> createState() => _HistoryLapTimeGraphState();
}

class _HistoryLapTimeGraphState extends State<HistoryLapTimeGraph> {
  static const int maxVisibleLaps = 30;
  static const double axisWidth = 40.0;

  final ScrollController _scrollController = ScrollController();

  double _scrollProgress = 0.0;
  bool _isScrollable = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_updateScrollProgress);
  }

  void _updateScrollProgress() {
    if (!_scrollController.hasClients) return;

    final maxExtent = _scrollController.position.maxScrollExtent;

    setState(() {
      _isScrollable = maxExtent > 0;
      _scrollProgress = maxExtent > 0
          ? (_scrollController.offset / maxExtent).clamp(0.0, 1.0).toDouble()
          : 0.0;
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_updateScrollProgress);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.lapTimes.isEmpty) {
      return const SizedBox(
        height: 110,
        child: Center(
          child: Text(
            'No lap times available',
            style: TextStyle(color: Colors.grey),
          ),
        ),
      );
    }

    final lapTimes = widget.lapTimes;
    final median = _calculateMedian(lapTimes);

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        final graphViewportWidth = availableWidth - axisWidth;

        final lapWidth = graphViewportWidth / maxVisibleLaps;

        final graphWidth = math.max(
          graphViewportWidth,
          lapWidth * lapTimes.length,
        );

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollController.hasClients) return;

          final scrollable = _scrollController.position.maxScrollExtent > 0;

          if (_isScrollable != scrollable) {
            setState(() {
              _isScrollable = scrollable;
            });
          }
        });

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 130,
              child: Row(
                children: [
                  // Fixed Y-axis labels.
                  SizedBox(
                    width: axisWidth,
                    height: 130,
                    child: CustomPaint(
                      painter: HistoryLapTimeAxisPainter(lapTimes: lapTimes),
                    ),
                  ),

                  // Scrollable graph bars.
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: graphWidth,
                        height: 130,
                        child: CustomPaint(
                          painter: HistoryLapTimeGraphPainter(
                            lapTimes: lapTimes,
                            medianTime: median.time,
                            medianLapIndex: median.lapIndex,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Scroll position indicator.
            if (_isScrollable)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: _scrollProgress,
                    minHeight: 3,
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color.fromARGB(255, 10, 113, 240),
                    ),
                  ),
                ),
              ),

            const SizedBox(height: 1),

            // Median legend with a long-press explanation.
            Tooltip(
              triggerMode: TooltipTriggerMode.longPress,
              showDuration: const Duration(seconds: 8),
              message:
                  'The median is the middle lap time after sorting laps '
                  'from fastest to slowest.\n\n'
                  '${median.excludedCount > 0 ? 'The three slowest laps are excluded from the calculation to reduce the impact of unusually slow laps.' : 'When three or fewer laps are available, all laps are included.'}\n\n'
                  'If there are two middle laps, their average is used '
                  'and the faster middle lap is highlighted in purple.',
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 8,
                  horizontal: 8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Purple dashed line legend.
                    SizedBox(
                      width: 26,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: List.generate(
                          3,
                          (_) => Container(
                            width: 6,
                            height: 2,
                            color: _medianColor,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Median: ${median.time.toStringAsFixed(3)}s',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.info_outline,
                      size: 16,
                      color: Colors.grey,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class HistoryLapTimeAxisPainter extends CustomPainter {
  final List<double> lapTimes;

  HistoryLapTimeAxisPainter({required this.lapTimes});

  @override
  void paint(Canvas canvas, Size size) {
    const topPadding = 20.0;
    const bottomPadding = 18.0;

    if (lapTimes.isEmpty) return;

    final longestLap = lapTimes.reduce(math.max);
    final maxTime = math.max(1.0, (longestLap * 1.15).ceilToDouble());

    final graphHeight = size.height - topPadding - bottomPadding;

    const divisions = 4;

    final gridPaint = Paint()
      ..color = Colors.grey.withOpacity(0.25)
      ..strokeWidth = 1;

    for (int i = 0; i <= divisions; i++) {
      final fraction = i / divisions;
      final y = size.height - bottomPadding - fraction * graphHeight;

      // Draw the grid line up to the edge of the axis.
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);

      final timeValue = maxTime * fraction;

      final label = timeValue == timeValue.roundToDouble()
          ? '${timeValue.toInt()}s'
          : '${timeValue.toStringAsFixed(1)}s';

      final text = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(color: Colors.grey, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      );

      text.layout();

      text.paint(
        canvas,
        Offset(size.width - text.width - 4, y - text.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant HistoryLapTimeAxisPainter oldDelegate) {
    if (oldDelegate.lapTimes.length != lapTimes.length) {
      return true;
    }

    for (int i = 0; i < lapTimes.length; i++) {
      if (oldDelegate.lapTimes[i] != lapTimes[i]) {
        return true;
      }
    }

    return false;
  }
}

class HistoryLapTimeGraphPainter extends CustomPainter {
  final List<double> lapTimes;
  final double medianTime;
  final int medianLapIndex;

  HistoryLapTimeGraphPainter({
    required this.lapTimes,
    required this.medianTime,
    required this.medianLapIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const rightPadding = 4.0;
    const topPadding = 20.0;
    const bottomPadding = 18.0;

    if (lapTimes.isEmpty) return;

    final graphRect = Rect.fromLTRB(
      0,
      topPadding,
      size.width - rightPadding,
      size.height - bottomPadding,
    );

    final gridPaint = Paint()
      ..color = Colors.grey.withOpacity(0.25)
      ..strokeWidth = 1;

    final barPaint = Paint()..style = PaintingStyle.fill;

    final longestLap = lapTimes.reduce(math.max);
    final maxTime = math.max(1.0, (longestLap * 1.15).ceilToDouble());

    final graphHeight = graphRect.height;
    final graphWidth = graphRect.width;

    // Draw horizontal grid lines.
    const divisions = 4;

    for (int i = 0; i <= divisions; i++) {
      final fraction = i / divisions;
      final y = graphRect.bottom - fraction * graphHeight;

      canvas.drawLine(
        Offset(graphRect.left, y),
        Offset(graphRect.right, y),
        gridPaint,
      );
    }

    // Calculate bar dimensions.
    final barSlotWidth = graphWidth / lapTimes.length;
    final barWidth = barSlotWidth * 0.62;

    final fastestLap = lapTimes.reduce(math.min);

    // Draw bars in their original chronological order.
    for (int i = 0; i < lapTimes.length; i++) {
      final lapTime = lapTimes[i];
      final barHeight = (lapTime / maxTime) * graphHeight;
      final centerX = graphRect.left + (i * barSlotWidth) + (barSlotWidth / 2);
      final barTop = graphRect.bottom - barHeight;

      final barRect = Rect.fromLTRB(
        centerX - barWidth / 2,
        barTop,
        centerX + barWidth / 2,
        graphRect.bottom,
      );

      if (i == medianLapIndex) {
        barPaint.color = _medianColor;
      } else if (lapTime == fastestLap) {
        barPaint.color = Colors.orange;
      } else {
        barPaint.color = const Color(0xFF3987C9);
      }

      canvas.drawRRect(
        RRect.fromRectAndCorners(
          barRect,
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        ),
        barPaint,
      );
    }

    // Draw the dashed median line once, over the bars.
    final medianY = graphRect.bottom - (medianTime / maxTime) * graphHeight;

    final medianPaint = Paint()
      ..color = _medianColor
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    const dashWidth = 6.0;
    const dashSpace = 4.0;

    double startX = graphRect.left;

    while (startX < graphRect.right) {
      final endX = math.min(startX + dashWidth, graphRect.right);

      canvas.drawLine(
        Offset(startX, medianY),
        Offset(endX, medianY),
        medianPaint,
      );

      startX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant HistoryLapTimeGraphPainter oldDelegate) {
    if (oldDelegate.medianTime != medianTime ||
        oldDelegate.medianLapIndex != medianLapIndex) {
      return true;
    }

    if (oldDelegate.lapTimes.length != lapTimes.length) {
      return true;
    }

    for (int i = 0; i < lapTimes.length; i++) {
      if (oldDelegate.lapTimes[i] != lapTimes[i]) {
        return true;
      }
    }

    return false;
  }
}
