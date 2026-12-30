# dilidili

`dilidili` 是一个基于 Flutter 开发的 Bilibili 第三方客户端（项目包名为 `bilibili`），当前版本为 `1.0.1+32`。

## 项目优势

- **免登录**：打开即可浏览和观看视频。
- **免登录 1080p**：支持免登录观看 1080p 视频，具体画质以视频资源为准。
- **免登录订阅**：无需登录即可订阅喜欢的 UP 主。
- **无直播**：专注视频内容，不包含直播功能。
- **无广告**：简洁清爽，专注观看体验。

## 主要功能

- 热门视频
- 视频播放
- 搜索
- 关注
- UP 主主页
- 观看历史
- 设置

## 界面展示

| 热门视频 | 视频播放与弹幕 | 设置 |
| :---: | :---: | :---: |
| ![热门视频](docs/screenshots/popular.png) | ![视频播放与弹幕](docs/screenshots/danmaku.png) | ![设置](docs/screenshots/settings.png) |

## 下载与发布

后续将在 GitHub Releases 发布预构建的 Android（APK）与 iOS（IPA）安装包，其他平台支持用户自行构建。

## 环境要求与快速开始

环境要求：Flutter（Dart SDK `^3.13.7`）。

```bash
flutter pub get
flutter run
```

## 构建说明

### 已内置平台

当前仓库已内置 iOS 平台支持：

```bash
# iOS
flutter build ios --release
flutter build ipa --release
```

### 其他平台

当前仓库尚未内置 Android、Windows、Linux 与 Web 平台目录。Flutter 本身支持这些平台，如需构建，请先补齐对应平台目录：

```bash
flutter create --platforms=android,windows,linux,web .
```

该命令不会覆盖已有目录（如 `lib/`、`ios/`）。补全平台目录后，可运行对应构建命令：

```bash
flutter build apk --release      # Android
flutter build windows --release  # Windows
flutter build linux --release    # Linux
flutter build web --release      # Web
```

若部分依赖涉及原生平台差异，首次构建时需注意插件兼容性。

## 免责声明

本项目仅供学习与交流使用。
