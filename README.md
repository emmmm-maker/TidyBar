# TidyBar

面向现代 macOS（含 **macOS 27 `MenuBarAgent`** 架构）的轻量、开源、纯 Swift 菜单栏管理工具（MIT License）。

## 为什么做 TidyBar

- **全语言原生兼容**：扫描菜单栏项时完全不依赖英文 `AXRoleDescription == "status menu"` 硬编码，优先通过标准 `AXExtrasMenuBar`、次级 `AXMenuBar` 结构与几何位置识别，在简体中文、繁体中文、日文、英文等任意系统语言下均可稳定发现第三方与系统菜单栏图标。
- **macOS 27 友好架构**：提供可插拔隐藏引擎（`macOS 27 协同模式` 与 `macOS 14–26 经典分隔符模式` 自动切换），避免超宽 `NSStatusItem` 在 macOS 27 下被裁剪或引起 `MenuBarAgent` 高占用。
- **零侵入与透明权限**：无追踪 SDK、无闭源依赖；屏幕录制为纯可选权限（关闭时自动降级展示高清晰度应用图标）；写入 `com.apple.MenuBar.plist` 前自动备份原始位置并支持一键回滚。

## 核心功能

- **三分区拖拽布局**：支持「显示 / 隐藏 / 始终隐藏」拖拽编排、快捷筛选与右键菜单操作。
- **毛玻璃悬浮栏**：左键菜单栏主图标弹出原生 `NSVisualEffectView` 悬浮栏，`Option + 左键` 展示全部项目（含始终隐藏），支持自动隐藏与悬停防收起。
- **快速搜索浮窗**：全局快捷键 `⌃⌥⌘K` 呼出 Spotlight 风格搜索面板，方向键选择、回车直接触发对应应用菜单。
- **多布局预设**：支持新建、复制、快速切换与 JSON 导入/导出（适配笔记本刘海屏、外接大屏、录屏演示等场景）。
- **自动触发器**：支持根据电池电量、网络连通性与前台应用状态临时展示隐藏项。
- **内建诊断面板**：实时查看扫描耗时、各应用原始 AX 属性与来源，一键复制脱敏诊断报告。

## 构建与运行

无需安装完整 Xcode，仅需 macOS Command Line Tools（Swift 6+）：

```bash
# 运行核心单元测试（兼容仅安装 Command Line Tools 的环境）
./Scripts/run-tests.sh

# 编译并打包成标准 macOS .app（输出至 build/TidyBar.app）
./Scripts/build-app.sh release

# 安装到应用程序文件夹并启动
cp -R build/TidyBar.app /Applications/
open -a TidyBar
```

> 提示：如需启用“开机自启”，请将打包好的 `TidyBar.app` 放入 `/Applications/` 后再开启开关。如需分发签名版本，可传入证书标识：`CODESIGN_IDENTITY="Developer ID Application: ..." ./Scripts/build-app.sh release`。

## 项目结构

- `Sources/TidyBarCore/`：独立可测核心库（模型、权限管理、多语言 AX 扫描器、点击代理、截图服务、隐藏引擎、触发器、全局快捷键、JSON 持久化）。
- `Sources/TidyBar/`：原生 AppKit + SwiftUI 界面层（菜单栏控制、毛玻璃悬浮栏、快速搜索浮窗、首次权限引导、设置与诊断窗口）。
- `Tests/TidyBarCoreTests/`：多语言扫描分类、持久化与触发器单元测试。

## 开源协议

基于 [MIT License](LICENSE) 开源。
