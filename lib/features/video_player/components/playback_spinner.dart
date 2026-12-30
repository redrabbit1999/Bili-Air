import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';

// 播放器与小窗共用的 26px 白色细圈加载指示。
class PlaybackSpinner extends StatelessWidget {
  const PlaybackSpinner({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 26,
    child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.white),
  );
}
