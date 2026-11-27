# 无极开物 · 鸿蒙原生客户端 (Kaiwu for HarmonyOS NEXT)

本工程为 **无极开物（Kaiwu）** 面向华为 **HarmonyOS NEXT（OpenHarmony 7.0 / API 26，微内核架构）** 的官方原生客户端工程。

---

## 一、 背景与根因定性

### 1. 为什么 Android 安装包（APK）在 Mate 80 Pro Max 上白屏？
- **系统架构断层**：Mate 80 Pro Max 运行纯血鸿蒙（`HarmonyOS 7.0.0.109 SP6`，内核 `HongMeng Kernel 1.13.0`，`OpenHarmony 7.0`），彻底移除了 Linux 内核及 AOSP (Android) 兼容层。
- **动态库（.so）缺失**：原开物 Android 端包含 30 余个基于 Android Bionic 编译的原生 C++ 动态库（`libhermes.so`、`libNitroModules.so`、`libVisionCamera.so` 等）。在鸿蒙的兼容沙箱中，Bionic 系统调用与 JNI 符号无法链接，导致 React Native 进程初始化阻塞。
- **OTA 热更新阻塞**：开物原生端配置了 `checkAutomatically: "ON_LOAD"`，冷启动时阻塞式检查并下载 67MB JS 资产包，网络沙箱受阻引发无限白屏。

### 2. 本工程解决方案（ArkUI + ArkWeb 原生架构）
- **真正的原生鸿蒙包**：基于 OpenHarmony Stage 模型开发，产物为原生 `.hap` 包，完全兼容 Mate 80 Pro Max（Kirin 9030 Pro / HarmonyOS 7.0+）。
- **零白屏启动体验**：由 ArkUI 编写原生启动屏（`Stack` 顶层覆盖），带「无极开物」品牌徽标、流体加载动效与实时加载进度。直到 Web 引擎首帧渲染完毕（`onPageEnd` / `progress >= 100`）才平滑淡出，彻底杜绝白屏。
- **沉浸式避让**：监听系统 `windowAvoidArea`，自动避让 Mate 80 屏幕顶部居中挖孔/灵动区域与底部手势导航栏。
- **手势后退拦截**：接管鸿蒙侧滑返回手势（`onBackPress`），支持应用内会话/页面后退，防止手势直接退出 App。
- **双模运行能力**：
  - **云端直连模式**：直连 `https://kaiwu.wujilabs.cn`，永远保持与集团最新中继节点及会话同步；
  - **离线预置模式**：执行 `npm run sync:dist` 可将前端预编译包同步至 `resources/rawfile/`，支持完全离线无网启动。

---

## 二、 工程目录结构

```
apps/harmony/
├── AppScope/                      # 全局应用配置
│   ├── app.json5                  # 应用包名 (com.wujilabs.kaiwu)、版本号与图标声明
│   └── resources/base/            # 应用级基础资源 (app_icon.png, string.json)
├── entry/                         # 主功能模块
│   ├── build-profile.json5        # 模块构建配置
│   ├── hvigorfile.ts              # 模块自动化构建脚本
│   └── src/main/
│       ├── module.json5           # 权限声明 (INTERNET, GET_NETWORK_INFO, MICROPHONE) 与能力配置
│       ├── resources/             # 界面媒体与文字资源
│       │   ├── base/media/        # 图标、启动 Splash 图
│       │   └── rawfile/           # 离线 Web Bundle 资源（由 sync:dist 生成）
│       └── ets/
│           ├── entryability/      # EntryAbility 生命周期、沉浸式全屏与安全区监听
│           │   └── EntryAbility.ets
│           └── pages/             # 主页面 (ArkUI Webview 容器、启动过渡屏、故障重试屏)
│               └── Index.ets
├── scripts/
│   └── sync-web-dist.mjs          # 将 apps/ui/dist 离线资源同步至 rawfile 的脚本
├── build-profile.json5            # 顶层 Hvigor 产物配置
├── hvigorfile.ts                  # 顶层构建配置
└── package.json                   # 依赖与快捷命令
```

---

## 三、 构建与安装指引

### 1. 环境准备
- 安装 **DevEco Studio**（推荐 5.0 Release 或支持 HarmonyOS NEXT / OpenHarmony 7.0 的版本）；
- 打开 DevEco Studio，选择 **Open Project**，打开目录：`D:\Projects\kaiwu\apps\harmony`。

### 2. 离线资源打包（可选）
若需要将 Web 资源直接打包进安装包（0 网络延迟启动）：
```powershell
cd D:\Projects\kaiwu
yarn workspace @happier-dev/app web
node apps/harmony/scripts/sync-web-dist.mjs
```

### 3. 生成签名与打包
1. 在 DevEco Studio 中打开：`File` → `Project Structure` → `Signing Configs`；
2. 勾选 **Automatically generate signature**（自动生成调试证书与 profile 文件）；
3. 确保你的 Mate 80 Pro Max 已开启 **开发者模式** 并连接电脑：
   - 手机进入：`设置` → `关于本机` → 连续点击「软件版本」7 次进入开发者模式；
   - 进入：`系统和更新` → `开发人员选项` → 开启「USB 调试」。
4. 点击 DevEco Studio 菜单栏 **Build** → **Build Hap(s) / APP(s)** → **Build Hap(s)**。

### 4. 命令行一键安装至手机
编译生成的 `.hap` 位于：
`apps/harmony/entry/build/default/outputs/default/entry-default-signed.hap`

使用 OpenHarmony 开发工具链执行：
```powershell
hdc app install entry-default-signed.hap
```
安装完成后，在 Mate 80 桌面点击「无极开物」图标即可启动。

---

## 四、 鸿蒙版本演进路线

1. **第一阶段（当前）**：
   - [x] ArkUI 原生骨架屏与启动动画容器（杜绝白屏）；
   - [x] 沉浸式状态栏与挖孔避让适配；
   - [x] 生产中继 `https://kaiwu.wujilabs.cn` 联调与离线缓存。
2. **第二阶段**：
   - [ ] 接入 `@ohos.notificationManager` 实现后台 Agent 任务完成原生横幅通知；
   - [ ] 接入 `@ohos.multimedia.audio` 实现鸿蒙端原生高保真实时语音流交互；
   - [ ] 接入 `@ohos.distributedHardware`（分布式软总线），支持手机开物与 WUJI 工作站本地会话的近场一键流转。
