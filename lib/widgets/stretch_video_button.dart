import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// 使用外部應用程式播放伸展影片，開啟失敗時顯示提示。
class StretchVideoButton extends StatelessWidget {
  const StretchVideoButton({
    super.key,
    required this.uri,
    this.title = '',
    this.gardenStyle = false,
  });

  final Uri uri;
  final String title;
  final bool gardenStyle;

  Future<void> _open(BuildContext context) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // 平台無法啟動播放器時，與回傳 false 使用相同提示。
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('無法開啟伸展影片。')));
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => _open(context),
    style: gardenStyle
        ? TextButton.styleFrom(
            foregroundColor: const Color(0xFF166534),
            padding: const EdgeInsets.symmetric(horizontal: 4),
          )
        : null,
    icon: gardenStyle
        ? const Icon(Icons.play_circle_outline_rounded)
        : const Icon(Icons.play_arrow_rounded, size: 18),
    label: Text(title.isEmpty ? '觀看伸展影片' : title),
  );
}
