# Bili Air

`Bili Air` 是一个基于 Flutter 开发的 Bilibili 第三方客户端（项目包名为 `bili_air`），当前版本为 `1.0.3+34`。

## 项目优势

- **免登录**：打开即可浏览和观看视频。
- **免登录**：支持免登录观看 1080p 视频，具体画质以视频资源为准。
- **免登录**：无需登录即可订阅喜欢的 UP 主。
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

预构建的 iOS（IPA）与 Android（APK）安装包请按对应 GitHub Release 中实际提供的资产获取，并非每个版本都会同时提供两个平台的安装包。若所需平台未提供预构建包，可按“构建说明”在本地构建；其他平台支持用户自行构建。

## iOS 安装教程（使用 BariStore）

Bili Air 的 IPA 可通过第三方开源项目 [BariStore](https://github.com/barismd/BariStore)（仓库地址：<https://github.com/barismd/BariStore>）签名并安装。BariStore 并非本项目的一部分，相关脚本与工具均由第三方提供。

- **iOS/iPadOS 27 及以上**：无需电脑，配对、签名和安装均可在设备上完成。
- **iOS/iPadOS 17.4 至低于 iOS 27（含 26.x）**：首次配对需用电脑生成配对文件，之后的安装与续签均在设备上完成。
- **普通 Apple ID 即可**：无需付费开发者账号，建议使用不常用的 Apple ID 或新注册的小号；签名有效期通常为 **7 天**，到期前在设备上通过 BariStore 刷新续签即可继续使用。

1. **确认系统与准备配对文件**：BariStore 要求 iOS/iPadOS 17.4 及以上。iOS/iPadOS 27 及以上可免电脑完成配对、签名和安装；17.4 至低于 iOS 27 需先使用电脑按 [BariStore 配对文件文档](https://github.com/barismd/BariStore/blob/HEAD/docs/pairing.md) 一次性生成配对文件，后续无需电脑。
2. **准备 IPA**：从对应 GitHub Release 中下载实际提供的预构建 iOS IPA；若该版本未提供 IPA，可按“构建说明”自行构建。
3. **安装依赖应用**：在 App Store 安装 a-Shell 或 a-Shell mini，并安装 Clash Mi。
4. **配置本地回环 VPN**：按 [BariStore 本地回环配置说明](https://barismd.github.io/BariStore/#loopback) 完成 Clash Mi 的连接配置。
5. **安装并启动 BariStore**：打开 a-Shell，执行以下命令，然后运行 `baristore`，根据工具提示完成开发者模式、配对及 Apple ID 设置：

   ```sh
   curl -fsSL https://barismd.github.io/BariStore/install.sh | sh
   ```

6. **签名并安装 IPA**：在 BariStore 中通过添加 IPA 从文件选择已下载的 IPA，按提示完成签名和安装。操作过程中请保持 a-Shell 在前台。
7. **到期前刷新续签**：使用普通 Apple ID 签名时，有效期通常为 7 天，请在到期前通过 BariStore 按工具提示刷新续签以继续使用；一般会保留应用数据。其他证书或账户类型的规则请以工具为准。

> **安全提醒**：你可以将本项目和 [BariStore](https://github.com/barismd/BariStore) 的仓库地址发给可信 AI，辅助审查源代码。

## 环境要求与快速开始

环境要求：Flutter（Dart SDK `^3.13.7`）。

```bash
flutter pub get
flutter run
```

## 构建说明

### 已内置平台

当前仓库已内置 iOS 与 Android 平台支持：

```bash
# iOS
flutter build ios --release
flutter build ipa --release

# Android
flutter build apk --release
```

### Android 发布签名配置

Android 构建需要本机安装 JDK 17 与 Android SDK，并确保 `flutter doctor` 的 Android toolchain 检查通过。

Android release 构建从本地 `android/key.properties` 读取签名信息。该文件与密钥文件已加入 `.gitignore`，请勿提交。密钥库及密码必须妥善保管并独立备份，建议存放在离线或加密的安全位置，切勿提交到 Git 仓库或公开分享；一旦丢失，将无法覆盖升级已安装的应用。文件缺失或任一字段为空时，release 构建会直接失败，不会回退到 debug 签名。

1. 在本地生成上传密钥（路径与别名可自行调整，请将密钥库与密码安全备份）：

   ```bash
   keytool -genkey -v -keystore ~/bili-air-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

2. 创建 `android/key.properties`（将占位内容替换为本地实际配置）：

   ```properties
   storePassword=<密钥库密码>
   keyPassword=<密钥密码>
   keyAlias=upload
   storeFile=/absolute/path/to/bili-air-upload.jks
   ```

   `storeFile` 可填写绝对路径，或相对于 `android/` 目录的路径。

3. 执行 `flutter build apk --release`，APK 默认输出到 `build/app/outputs/flutter-apk/app-release.apk`。版本号由 `pubspec.yaml` 的 `version`（当前 `1.0.3+34`）映射为 Android 的 `versionName` 与 `versionCode`。

### 其他平台

当前仓库尚未内置 Windows、Linux 与 Web 平台目录。Flutter 本身支持这些平台，如需构建，请先补齐对应平台目录：

```bash
flutter create --platforms=windows,linux,web .
```

该命令不会覆盖已有目录（如 `lib/`、`ios/`、`android/`）。补全平台目录后，可运行对应构建命令：

```bash
flutter build windows --release  # Windows
flutter build linux --release    # Linux
flutter build web --release      # Web
```

若部分依赖涉及原生平台差异，首次构建时需注意插件兼容性。

## 免责声明

本项目仅供学习与交流使用。
