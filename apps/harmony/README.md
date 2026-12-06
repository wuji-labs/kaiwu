<!-- Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs) -->
# 无极开物 · 鸿蒙原生赋能客户端 (Kaiwu for HarmonyOS NEXT v0.4.0)

本工程为 **无极开物（Kaiwu）** 面向 **HarmonyOS NEXT（API 12–18 / HarmonyOS 5.0–5.1+ Stage 模型）** 的官方原生赋能壳工程（`com.wujilabs.kaiwu`）。

---

## 一、 v0.4.0 架构总览

本版本彻底移除旧版未引用的冗余离线静态包负担（`rawfile/` 仅保留极简双色离线兜底页与清单），升级为与 iOS / Android 统一对齐的 **`window.__KAIWU_NATIVE__` v2 异步赋能壳架构**：

| 模块 | 职责与核心能力 |
|---|---|
| `entryability/EntryAbility.ets` | Stage 生命周期、沉浸式全屏与挖孔安全区避让、`onNewWant` 深链/分享热接收、`onForeground`/`onBackground` 后台时长追踪、`KeyboardAvoidMode.RESIZE` + `keyboardHeightChange` 监听、`onConfigurationUpdate` 系统深浅色联动 |
| `bridge/KaiwuNativeBridge.ets` | `javaScriptOnDocumentStart` + `onPageBegin` 双保险注入 `window.__KAIWU_NATIVE__`（`platform: 'harmony'`, `version: '0.4.0'`, `bridgeVersion: 2`），兼容 v1 同步入口并统一异步 Promise `invoke(method, params)` 与 `kaiwu:native-event` 事件派发 |
| `services/OfflineCacheManager.ets` | 挂接 ArkWeb `.onInterceptRequest()`：磁盘缓存 `/assets/*` 与 `/plugins/*` 不可变静态资产（80MB / 600 项 LRU）、断网主帧自动降级至 `rawfile/offline-fallback.html`、支持 `offlineCache.status` / `offlineCache.clear` |
| `services/WindowThemeService.ets` | 实时同步状态栏/导航栏底色与文字颜色（瓷白 `#F6F6F3` / 曜石 `#050507`），持久化主题偏好与主机列表 |
| `services/HapticsService.ets` | `@kit.SensorServiceKit` `vibrator.startVibration` 触觉反馈（`impact` / `notification` / `selection`，支持 preset → time 优雅降级） |
| `services/ScannerService.ets` | `@kit.ScanKit` `scanBarcode.startScanForResult` 二维码/条码扫码，识别 `kaiwu://` 与开物域名后自动路由 |
| `services/BiometricService.ets` | `@kit.UserAuthenticationKit` `userAuth` 人脸 → 指纹 → 锁屏密码阶梯探测认证 |
| `services/SecureStoreService.ets` | `@kit.AssetStoreKit` 关键资产存储优先，硬件服务不可用时平滑降级至私有沙箱 `@kit.ArkData` `preferences` |
| `services/PushNotificationService.ets` | `@kit.PushKit` Token 注册 + `@kit.NotificationKit` 角标同步与审批分类交互按钮通知（批准 / 拒绝回跳） |
| `services/LiveViewAdapter.ets` | `@kit.LiveViewKit` 实况窗 `start`/`update`/`end` 封装；未获实况窗权益或关闭时自动无缝降级为 `NotificationKit` `downloadTemplate` 持续进度通知 |
| `services/AudioSessionService.ets` | `@kit.AudioKit` `AudioSessionManager` 音频焦点并发策略与蓝牙/有线耳机路由感知 |
| `services/FileShareService.ets` | `@kit.ShareKit` `systemShare` 发起/接收系统分享、`@kit.CoreFileKit` `DocumentViewPicker` 保存 Blob/文件、`@kit.MediaLibraryKit` `PhotoViewPicker` & `@kit.CameraKit` `cameraPicker` 支持 Web 文件/相册/拍照多选 |
| `services/ClipboardService.ets` | `@kit.BasicServicesKit` `pasteboard` + `@kit.ImageKit` 图片与文本剪贴板读写 |
| `pages/Index.ets` | ArkWeb 安全加固（`MixedMode.None`）、30 秒 3 次渲染进程崩溃自愈 + 原生恢复视图、动态相机/麦克风授权、完整 `WebDownloadDelegate` 进度与导出、Cookie 持久化、原生主机连接抽屉与注销清数设置抽屉 |

---

## 二、 `window.__KAIWU_NATIVE__` v2 桥接协议

- **元信息**：
  - `platform`: `'harmony'`
  - `version`: `'0.4.0'`
  - `bridgeVersion`: `2`
  - `capabilities`: `['haptics', 'theme', 'scanner', 'biometric', 'secureStore', 'push', 'liveActivity', 'audioSession', 'file', 'share', 'clipboard', 'offlineCache', 'deepLink', 'connectionSheet', 'settings']`
- **v1 同步兼容方法**：`openConnectionSheet()`、`openSettings()`、`openScanner()`、`setTheme(mode)`、`showToast(msg)`、`log(level, msg)`
- **v2 异步 Promise 方法**（`window.__KAIWU_NATIVE__.invoke(method, params)`）：
  - `haptics.impact` / `haptics.notification` / `haptics.selection`
  - `theme.set` / `theme.get`
  - `scanner.scan`
  - `biometric.authenticate`
  - `secureStore.set` / `secureStore.get` / `secureStore.delete`
  - `push.register` / `push.setBadge` / `push.showLocal`
  - `liveActivity.start` / `liveActivity.update` / `liveActivity.end`
  - `audioSession.configure` / `audioSession.status`
  - `file.saveBlob` / `share.present`
  - `clipboard.readImage` / `clipboard.writeImage` / `clipboard.readText` / `clipboard.writeText`
  - `offlineCache.status` / `offlineCache.clear`
  - `shell.openConnectionSheet` / `shell.openSettings` / `shell.getInfo`
- **事件总线**：统一经 `window.addEventListener('kaiwu:native-event', handler)` 接收 `{ type, payload, platform, version, timestamp }`，涵盖 `theme.changed`、`deepLink`、`share.received`、`scanner.result`、`push.token`、`push.action`、`keyboard.heightChange`、`app.lifecycle`、`audioSession.routeChanged`、`download.progress`、`download.completed`、`render.recovered`。

---

## 三、 `rawfile/` 瘦身与离线降级

`entry/src/main/resources/rawfile/` 仅保留 3 个最小化文件，杜绝数十 MB 陈旧 Web 资产白占 HAP 包体：

- `.gitkeep`
- `offline-fallback.html`（曜石 `#050507` / 瓷白 `#F6F6F3` 双色自适应、零外部依赖离线兜底与重试页）
- `manifest.json`（离线壳与缓存策略清单）

若旧工作目录中仍残留历史 `sync:dist` 导出的未追踪冗余文件，可执行：

```powershell
cd apps/harmony
npm run clean:rawfile
```

该脚本按白名单清理一切非保留文件并汇报释放的磁盘空间。

---

## 四、 工程目录结构

```text
apps/harmony/
├── AppScope/
│   ├── app.json5                                 # bundleName: com.wujilabs.kaiwu, versionName: 0.4.0, versionCode: 4000000
│   └── resources/base/
├── entry/
│   ├── build-profile.json5
│   ├── oh-package.json5
│   └── src/main/
│       ├── module.json5                          # 权限声明 + kaiwu:// / https 深链 + Share Kit 接收 skills
│       ├── resources/
│       │   ├── base/element/{color,string}.json  # 瓷白日间色系与权限文案
│       │   ├── dark/element/color.json           # 深色模式自动切换曜石色系
│       │   └── rawfile/{offline-fallback.html,manifest.json,.gitkeep}
│       └── ets/
│           ├── entryability/EntryAbility.ets
│           ├── bridge/KaiwuNativeBridge.ets
│           ├── services/
│           │   ├── AudioSessionService.ets
│           │   ├── BiometricService.ets
│           │   ├── ClipboardService.ets
│           │   ├── FileShareService.ets
│           │   ├── HapticsService.ets
│           │   ├── LiveViewAdapter.ets
│           │   ├── OfflineCacheManager.ets
│           │   ├── PushNotificationService.ets
│           │   ├── ScannerService.ets
│           │   ├── SecureStoreService.ets
│           │   └── WindowThemeService.ets
│           └── pages/Index.ets
├── scripts/sync-web-dist.mjs                     # 白名单 rawfile 清理工具
├── build-profile.json5                           # HarmonyOS 5.0.0(12) ~ 5.1.0(18)
└── package.json
```

---

## 五、 构建与签名发版前置条件

### 1. 本地调试构建（DevEco Studio / HarmonyOS CLT 5.1.0+）
1. 使用 DevEco Studio 5.0+ 打开 `apps/harmony`，或使用 HarmonyOS Command Line Tools (`5.1.0.840+`)；
2. 安装依赖并编译无签名 HAP：
   ```powershell
   cd apps/harmony
   ohpm install --all
   hvigorw assembleHap --mode module -p product=default -p buildMode=release --no-daemon
   ```
3. 真机调试安装（需先在 DevEco Studio `File → Project Structure → Signing Configs` 自动生成调试签名）：
   ```powershell
   hdc app install entry/build/default/outputs/default/entry-default-signed.hap
   ```

### 2. 生产签名与上架华为应用市场前置条件
在推送至生产分发 / 启用全部系统级云端权益前，需在华为 **AppGallery Connect (AGC)** 控制台完成以下前置配置：

1. **应用证书与 Profile 签名素材**：
   - 在 AGC 创建应用 `com.wujilabs.kaiwu`，生成发布证书（`.cer`）、私钥库（`.p12`）与发布 Profile（`.p7b`），填入 CI Secrets 或 `build-profile.json5` 的 `signingConfigs`（切勿提交明文密钥入库）；
2. **Push Kit 推送服务**：
   - 在 AGC 开通「推送服务（Push Kit）」，并下载 `agconnect-services.json` 配置对应 `client_id` 至 `entry/src/main/module.json5` 的 `metadata`；未开通时 `push.register` 会优雅降级，本地通知仍可正常使用；
3. **Live View Kit 实况窗权益**：
   - 需在 AGC 提交实况窗场景权益申请；未申请或用户关闭系统开关时，`LiveViewAdapter` 会自动平滑降级为 `NotificationKit` `downloadTemplate` 进度通知；
4. **App Linking 域名校验（可选增强）**：
   - 在 `https://kaiwu.wujilabs.cn/.well-known/applinking.json` 部署 `appIdentifier`，实现浏览器/微信外链一步直达鸿蒙开物客户端；
5. **版本对齐提醒**：
   - 云端 CI 流水线（`.github/workflows/build-harmony-hap.yml`）会校验 `apps/harmony/AppScope/app.json5` 的 `versionName` 与 `apps/ui/package.json` 一致，合并发布前需保持主工程版本号同步。
