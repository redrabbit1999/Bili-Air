import 'package:material_ui/material_ui.dart';

import '../../theme/app_colors.dart';

// 展示作者头像，并在图片缺失或加载失败时提供占位图。

class AuthorAvatar extends StatelessWidget {
  const AuthorAvatar({super.key, required this.url, this.radius = 22});

  final String url;
  final double radius;

  static const _placeholder = ColoredBox(
    color: AppColors.darkGrey,
    child: Icon(Icons.person),
  );

  @override
  Widget build(BuildContext context) {
    final cacheSize = (radius * 2 * MediaQuery.devicePixelRatioOf(context))
        .ceil()
        .clamp(32, 256)
        .toInt();
    return ClipOval(
      child: SizedBox(
        width: radius * 2,
        height: radius * 2,
        child: url.isEmpty
            ? _placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                cacheWidth: cacheSize,
                cacheHeight: cacheSize,
                headers: const {'Referer': 'https://www.bilibili.com/'},
                errorBuilder: (_, _, _) => _placeholder,
              ),
      ),
    );
  }
}
