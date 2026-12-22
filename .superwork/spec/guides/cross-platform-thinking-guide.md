# 本机与 CI

- macOS 上通过 Xcode 打开 `BilibiliLive.xcodeproj`，选择 `BilibiliLive` scheme。SwiftPM 解析应用依赖，Bundler 通过根目录的 `Gemfile` 和 `Gemfile.lock` 管理 Fastlane。
- 在项目根目录运行 `fastlane build_simulator`。该任务指定名为 `Apple TV` 的 tvOS 模拟器，需安装对应运行时。
- `.github/workflows/build.yml` 使用稳定版 Xcode 执行 `fastlane build_unsign_ipa`。该任务在根目录清理 Payload、*.xcarchive、*.ipa 和 *.zip，仅在没有待保留产物的工作区验证打包。
- Xcode 构建阶段通过 `BuildTools/Package.swift` 引入的 SwiftFormat 格式化源码，构建后检查 `git diff` 中的格式变动。
