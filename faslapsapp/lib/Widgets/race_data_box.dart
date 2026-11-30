import 'package:flutter/material.dart';
import 'package:faslapsapp/Theme/app_colors.dart';
import 'dart:ui' show FontFeature;

class RaceDataBox extends StatelessWidget {
  final String title;
  final String value;

  const RaceDataBox({
    super.key,
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final bool hasTitle = title.trim().isNotEmpty;

    return Container(
      padding: EdgeInsets.symmetric(
        vertical: hasTitle ? 14 : 1,
        horizontal: 8,
      ),
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        gradient: LinearGradient(
          colors: [AppColors.primaryGradiant, AppColors.primary],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: hasTitle
          ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    fontFeatures: [
                      FontFeature.tabularFigures(),
                    ]
                  ),
                ),
              ],
            )
          : Center(
              child: Text(
                value,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 62,
                  fontWeight: FontWeight.bold,
                     fontFeatures: [
                      FontFeature.tabularFigures(),
                    ]
                ),
              ),
            ),
    );
  }
}
