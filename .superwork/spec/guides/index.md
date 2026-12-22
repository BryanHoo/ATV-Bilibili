# ATV-Bilibili 开发检查

先按[目录分工](../shared/directory-structure.md)定位受影响的调用方，再按改动选择检查项。

- 新增页面、控件或播放行为时，查阅[组件复用](code-reuse-thinking-guide.md)。
- 修改接口、列表或播放数据时，查阅[跨层契约](cross-layer-thinking-guide.md)。
- 修改依赖、构建或发布流程时，查阅[本机与 CI](cross-platform-thinking-guide.md)。

日常构建使用 `fastlane build_simulator`。按[质量检查](../shared/quality-guidelines.md)验证受影响的用户操作。
