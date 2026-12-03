# CainiaoLite

菜鸟 iOS 客户端极简插件。插件最低部署版本为 iOS 14.0，同一 IPA 在 iOS 14 使用传统 UIKit 按钮，在 iOS 15–18 使用系统填充或着色按钮，在 iOS 26 及以上启用原生 Liquid Glass。iOS 14 的登录和包裹同步仍待真机验证。

> **免责声明**：本项目仅包含原创 Objective-C 插件源码及打包脚本，**不包含**任何菜鸟官方二进制文件或 IPA 安装包。请仅在个人已合法获取的脱壳包上学习与测试使用。

## 功能特性

- **极简三底栏（取件 · 寄件 · 我的）**
  - **取件**：直接承载原生纯包裹列表 `CNAllPackageListViewController`，不加载首页信息流与营销模块；左上角改为液态玻璃 `+` 按钮支持手动/扫码添单，未登录时展示液态玻璃登录卡片。
  - **寄件**：懒加载承载菜鸟原生寄件页 `CNNormalWebViewController`（`openType = 1`），登录状态变更自动刷新，附带液态玻璃刷新按钮。
  - **我的**：原生 `UITableViewStyleInsetGrouped` 液态玻璃大标题账号页，接入菜鸟消费端真实登录体系（`ALBBLoginCenter` / `CNLoginBarrier` / `CNGHomeBeforeLoginViewController`，支持手机号验证码、淘宝快捷登录、Apple ID 等）、退出登录及自动识单设置。
- **iOS 26 原生 Liquid Glass 液态玻璃适配**
  - 将 `Info.plist` 中的 `UIDesignRequiresCompatibility` 设为 `false`，启用原生 iOS 26 Liquid Glass。
  - 移除遮挡在底栏上的不透明自定义 `CNBTabBarGroupView`，恢复原生悬浮液态玻璃 `UITabBar` 与 SF Symbols 图标。
  - 为顶栏搜索胶囊、新增按钮、登录引导卡及悬浮提示药丸适配 `UIGlassEffect` 与 `UIButtonConfiguration glassButtonConfiguration`（弱链接兼容低版本 iOS）。
- **打开 App 自动识别剪贴板快递单号并添加**
  - 启动或切回前台时监听 `UIPasteboard.changeCount` 变化，结合国内主流快递单号正则与内置 `isLegalMailNo:` 预过滤，排除手机号与时间戳误识别。
  - 自动调用菜鸟内置 `queryMultiPackageInfoWithContent:` 与 `savePackageToListWithItemList:` 静默识别并批量写入包裹列表，顶部弹出液态玻璃药丸提示并自动刷新列表，支持本地去重与最近导入记录查看。
- **广告与弹窗屏蔽**
  - 关闭开屏广告及第三方广告 SDK 开关（`CNSplashAdsSwitch`），屏蔽首页弹窗（`CNBHomeAlertManager`）、底部悬浮广告条（`CNBHomeBottomFloatTask`）、Poplayer 及原版剪贴板拦截弹窗。
  - 彻底清除快递详情页内的横幅推广广告（`CNLDAdsService` / `CNLogisticsDetailBannerCardModel` / `CNLogisticsDetailNewBannerView`）、地图悬浮广告、品牌弹窗以及底部双列信息流与激励广告（`CNLogisticsRecommendModel` / `CNAdRecommendController` / `CNAdRecommendModel` / `CNAdRecommendRewardManager`），并将广告区域高度折叠为 0。

## 目录结构

```text
CainiaoLite/
├── Sources/
│   ├── CNLiteHeaders.h                 # 运行时桥接声明与共享常量
│   ├── CNLiteGlassUI.h/.m              # iOS 26 UIGlassEffect 与悬浮药丸提示
│   ├── CNLiteAutoImporter.h/.m         # 剪贴板识单、去重与自动添加
│   ├── CNLiteAccountViewController.h/.m# 原生液态玻璃「我的」与登录页
│   └── CNLiteTweak.m                   # 主入口 Hook、三底栏宿主与广告屏蔽
├── build.sh                            # 编译最低部署版本为 iOS 14 的 arm64 动态库
└── repack_ipa.py                       # 注入 LC_LOAD_DYLIB 并重打包 IPA 脚本
```

## 编译与注入

### 环境要求
- macOS + Xcode（带 iOS 26 SDK，推荐 Xcode 26.2+）
- Python 3
- 自行准备已脱壳的菜鸟 iOS IPA（已基于 `8.11.1105` 版本验证）

### 1. 编译动态库

```bash
chmod +x build.sh
./build.sh
```

编译产物位于 `Build/CainiaoLite.dylib`。

### 2. 注入并重打包 IPA

```bash
python3 repack_ipa.py \
  --ipa /path/to/decrypted_cainiao.ipa \
  --dylib Build/CainiaoLite.dylib \
  --out Build/CainiaoLite_patched.ipa
```

打包时会取宿主声明、主程序与插件三者中最高的最低系统版本。默认移除 `PlugIns/` 小组件扩展以方便侧载安装。如需保留，可追加 `--keep-plugins`。

## 安装与使用说明

1. **Bundle ID 与签名**：脚本默认保留原 Bundle ID `com.cainiao.cnwireless`（阿里 SecurityGuard 与原 Bundle ID 绑定）。推荐使用 **TrollStore**、**LiveContainer** 或支持保留原 Bundle ID 的证书安装。
2. **开启自动识单**：在「我的」中打开自动识单，复制快递单号或取件短信后回到菜鸟。若系统弹出粘贴授权提示，请允许粘贴。系统设置中有「从其他 App 粘贴」选项时，也可在此调整。

## License

MIT
