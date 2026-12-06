// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { common, Want, abilityAccessCtrl, Permissions } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { promptAction } from '@kit.ArkUI';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { KaiwuNativeBridge, SHELL_VERSION } from '../bridge/KaiwuNativeBridge';
import {
  WindowThemeService,
  DEFAULT_KAIWU_HOST,
  LIGHT_BG_COLOR,
  DARK_BG_COLOR
} from '../services/WindowThemeService';
import { OfflineCacheManager, OfflineCacheStatus } from '../services/OfflineCacheManager';
import { IncomingSharedItem } from '../services/FileShareService';

const DOMAIN = 0x0000;
const TAG = 'KaiwuIndexPage';
const RENDER_CRASH_WINDOW_MS = 30000;
const RENDER_CRASH_MAX_RETRIES = 3;

interface DeepLinkEventPayload {
  url: string;
  scheme: string;
  path: string;
}

interface ShareReceivedEventPayload {
  items: Array<IncomingSharedItem>;
}

interface PushActionEventPayload {
  action: string;
  approvalId: string;
  deepLink: string;
}

interface LifecycleEventPayload {
  state: string;
  backgroundDurationMs: number;
}

interface KeyboardEventPayload {
  heightVp: number;
  visible: boolean;
}

interface DownloadEventPayload {
  guid: string;
  fileName: string;
  percent: number;
  receivedBytes: number;
  totalBytes: number;
  localPath: string;
  state: string;
}

interface RenderRecoveryEventPayload {
  attempt: number;
  reason: number;
  url: string;
}

@Entry
@Component
struct Index {
  @StorageProp('topSafeHeight') topSafeHeight: number = 0;
  @StorageProp('bottomSafeHeight') bottomSafeHeight: number = 0;
  @StorageProp('isDarkTheme') isDarkTheme: boolean = false;
  @StorageProp('appThemeMode') appThemeMode: string = 'system';
  @StorageProp('activeHostUrl') activeHostUrl: string = DEFAULT_KAIWU_HOST;
  @StorageProp('recentHostUrls') recentHostUrls: Array<string> = [DEFAULT_KAIWU_HOST];

  @StorageProp('appLaunchWant') @Watch('onLaunchWantChanged') launchWant: Want | undefined = undefined;
  @StorageProp('appLaunchWantSeq') @Watch('onLaunchWantChanged') launchWantSeq: number = 0;
  @StorageProp('keyboardHeightVp') @Watch('onKeyboardHeightChanged') keyboardHeightVp: number = 0;
  @StorageProp('appForegroundSeq') @Watch('onAppForegroundChanged') appForegroundSeq: number = 0;
  @StorageProp('lastBackgroundDurationMs') lastBackgroundDurationMs: number = 0;

  private webController: webview.WebviewController = new webview.WebviewController();
  private downloadDelegate: webview.WebDownloadDelegate = new webview.WebDownloadDelegate();
  private themeService: WindowThemeService = WindowThemeService.getInstance();
  private offlineCache: OfflineCacheManager = new OfflineCacheManager();
  private nativeBridge: KaiwuNativeBridge = new KaiwuNativeBridge(
    this.webController,
    this.offlineCache,
    {
      onOpenConnectionSheet: (): void => {
        this.hostInputText = this.themeService.getActiveHostUrl();
        this.showSettingsSheet = false;
        this.showConnectionSheet = true;
      },
      onOpenSettings: (): void => {
        this.refreshCacheMetrics();
        this.confirmLogoutStep = false;
        this.showConnectionSheet = false;
        this.showSettingsSheet = true;
      },
      onThemeUpdated: (_isDark: boolean, _mode: string): void => {
        // AppStorage 自动同步至 @StorageProp('isDarkTheme') / @StorageProp('appThemeMode')
      },
      onScannerLinkCaptured: (scannedUrl: string): void => {
        this.consumeDeepLinkUrl(scannedUrl);
      }
    }
  );
  private abilityContext: common.UIAbilityContext | null = null;
  private documentStartScripts: Array<ScriptItem> = [];

  private renderCrashTimestamps: Array<number> = [];
  private lastConsumedWantSeq: number = -1;
  private pendingDeepLinks: Array<string> = [];
  private pendingShares: Array<Array<IncomingSharedItem>> = [];
  private pendingPushActions: Array<PushActionEventPayload> = [];
  private webReady: boolean = false;
  private activeDownloadPaths: Map<string, string> = new Map<string, string>();
  private activeDownloadNames: Map<string, string> = new Map<string, string>();

  @State private pageUrl: string = DEFAULT_KAIWU_HOST;
  @State private currentLoadedUrl: string = DEFAULT_KAIWU_HOST;
  @State private isLoading: boolean = true;
  @State private loadProgress: number = 0;
  @State private hasError: boolean = false;
  @State private errorMessage: string = '';
  @State private renderCrashLimitReached: boolean = false;
  @State private renderCrashReasonText: string = '';
  @State private splashOpacity: number = 1.0;

  @State private showConnectionSheet: boolean = false;
  @State private showSettingsSheet: boolean = false;
  @State private hostInputText: string = DEFAULT_KAIWU_HOST;
  @State private confirmLogoutStep: boolean = false;
  @State private cacheFileCount: number = 0;
  @State private cacheTotalBytes: number = 0;

  @State private downloadBannerVisible: boolean = false;
  @State private downloadFileName: string = '';
  @State private downloadPercent: number = 0;
  @State private downloadCompletedPath: string = '';
  @State private downloadFinished: boolean = false;

  aboutToAppear(): void {
    const ctx = this.themeService.getContext()
      ?? (this.getUIContext().getHostContext() as common.UIAbilityContext);
    this.abilityContext = ctx;
    this.offlineCache.init(ctx);

    const initialHost = this.themeService.getActiveHostUrl();
    this.pageUrl = initialHost;
    this.currentLoadedUrl = initialHost;
    this.hostInputText = initialHost;

    this.nativeBridge.initContext(ctx);

    this.documentStartScripts = [
      {
        script: this.nativeBridge.buildBootstrapScript(),
        scriptRules: ['*']
      }
    ];

    try {
      webview.WebviewController.setWebDebuggingAccess(false);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'setWebDebuggingAccess ignored: %{public}s', JSON.stringify(e));
    }

    this.refreshCacheMetrics();
    this.onLaunchWantChanged();
  }

  aboutToDisappear(): void {
    this.nativeBridge.dispose();
    this.persistCookiesSafely();
  }

  onPageHide(): void {
    this.persistCookiesSafely();
  }

  onBackPress(): boolean {
    if (this.showConnectionSheet) {
      this.showConnectionSheet = false;
      return true;
    }
    if (this.showSettingsSheet) {
      this.showSettingsSheet = false;
      this.confirmLogoutStep = false;
      return true;
    }
    try {
      if (this.webController.accessBackward()) {
        this.webController.backward();
        return true;
      }
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'accessBackward check ignored');
    }
    return false;
  }

  private onLaunchWantChanged(): void {
    if (this.launchWant === undefined || this.launchWantSeq === this.lastConsumedWantSeq) {
      return;
    }
    this.lastConsumedWantSeq = this.launchWantSeq;
    const want = this.launchWant;

    // 1. 通知审批按钮动作回跳
    if (want.parameters !== undefined) {
      const pushActionVal = want.parameters['kaiwuPushAction'];
      if (typeof pushActionVal === 'string' && pushActionVal.length > 0) {
        const approvalIdVal = want.parameters['kaiwuApprovalId'];
        const deepLinkVal = want.parameters['kaiwuDeepLink'];
        const actionPayload: PushActionEventPayload = {
          action: pushActionVal,
          approvalId: typeof approvalIdVal === 'string' ? approvalIdVal : '',
          deepLink: typeof deepLinkVal === 'string' ? deepLinkVal : ''
        };
        if (this.webReady) {
          this.nativeBridge.emitEvent('push.action', actionPayload);
        } else {
          this.pendingPushActions.push(actionPayload);
        }
        if (actionPayload.deepLink.length > 0) {
          this.consumeDeepLinkUrl(actionPayload.deepLink);
        }
      }
    }

    // 2. Share Kit 分享接收（文本 / 链接 / 图片 / 文件）
    if (want.action === 'ohos.want.action.sendData') {
      void this.nativeBridge.getFileShareService().extractIncomingShare(want).then((items: Array<IncomingSharedItem>) => {
        if (items.length === 0) {
          return;
        }
        if (this.webReady) {
          const shareEvent: ShareReceivedEventPayload = { items: items };
          this.nativeBridge.emitEvent('share.received', shareEvent);
        } else {
          this.pendingShares.push(items);
        }
      });
    }

    // 3. kaiwu:// 与 https://kaiwu.wujilabs.cn/... 深链路由
    if (typeof want.uri === 'string' && want.uri.trim().length > 0) {
      this.consumeDeepLinkUrl(want.uri.trim());
    }
  }

  private onKeyboardHeightChanged(): void {
    if (!this.webReady) {
      return;
    }
    const payload: KeyboardEventPayload = {
      heightVp: this.keyboardHeightVp,
      visible: this.keyboardHeightVp > 0
    };
    this.nativeBridge.emitEvent('keyboard.heightChange', payload);
  }

  private onAppForegroundChanged(): void {
    if (!this.webReady || this.appForegroundSeq <= 0) {
      return;
    }
    const payload: LifecycleEventPayload = {
      state: 'foreground',
      backgroundDurationMs: this.lastBackgroundDurationMs
    };
    this.nativeBridge.emitEvent('app.lifecycle', payload);
  }

  private consumeDeepLinkUrl(rawUrl: string): void {
    hilog.info(DOMAIN, TAG, 'Consuming deep link: %{public}s', rawUrl);
    if (rawUrl.startsWith('https://kaiwu.wujilabs.cn')) {
      this.currentLoadedUrl = rawUrl;
      this.hasError = false;
      this.renderCrashLimitReached = false;
      if (this.webReady) {
        try {
          this.webController.loadUrl(rawUrl);
        } catch (e) {
          this.pageUrl = rawUrl;
        }
      } else {
        this.pageUrl = rawUrl;
      }
      this.dispatchOrQueueDeepLink(rawUrl);
      return;
    }

    if (rawUrl.startsWith('kaiwu://')) {
      const serverParam = this.extractQueryParam(rawUrl, 'server');
      if (serverParam.length > 0 && (serverParam.startsWith('https://') || serverParam.startsWith('http://'))) {
        void this.themeService.setActiveHostUrl(serverParam).then((normalized: string) => {
          this.hostInputText = normalized;
          if (!this.webReady) {
            this.pageUrl = normalized;
            this.currentLoadedUrl = normalized;
          }
        });
      }
      this.dispatchOrQueueDeepLink(rawUrl);
    }
  }

  private dispatchOrQueueDeepLink(rawUrl: string): void {
    if (this.webReady) {
      this.nativeBridge.emitEvent('deepLink', this.parseDeepLinkPayload(rawUrl));
    } else {
      this.pendingDeepLinks.push(rawUrl);
    }
  }

  private flushPendingWebEvents(): void {
    while (this.pendingDeepLinks.length > 0) {
      const nextUrl = this.pendingDeepLinks.shift();
      if (nextUrl !== undefined) {
        this.nativeBridge.emitEvent('deepLink', this.parseDeepLinkPayload(nextUrl));
      }
    }
    while (this.pendingShares.length > 0) {
      const nextItems = this.pendingShares.shift();
      if (nextItems !== undefined) {
        const shareEvent: ShareReceivedEventPayload = { items: nextItems };
        this.nativeBridge.emitEvent('share.received', shareEvent);
      }
    }
    while (this.pendingPushActions.length > 0) {
      const nextAction = this.pendingPushActions.shift();
      if (nextAction !== undefined) {
        this.nativeBridge.emitEvent('push.action', nextAction);
      }
    }
  }

  private parseDeepLinkPayload(rawUrl: string): DeepLinkEventPayload {
    const idx = rawUrl.indexOf('://');
    const scheme = idx > 0 ? rawUrl.substring(0, idx) : '';
    const path = idx > 0 ? rawUrl.substring(idx + 3) : rawUrl;
    const payload: DeepLinkEventPayload = {
      url: rawUrl,
      scheme: scheme,
      path: path
    };
    return payload;
  }

  private extractQueryParam(url: string, key: string): string {
    const qIdx = url.indexOf('?');
    if (qIdx < 0) {
      return '';
    }
    const query = url.substring(qIdx + 1);
    const pairs = query.split('&');
    for (let i = 0; i < pairs.length; i++) {
      const kv = pairs[i].split('=');
      if (kv.length >= 2 && kv[0] === key) {
        try {
          return decodeURIComponent(kv[1]);
        } catch (e) {
          return kv[1];
        }
      }
    }
    return '';
  }

  private configureWebAfterAttach(): void {
    // 1. 显式启用 Cookie 持久化
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Configure WebCookieManager failed: %{public}s', JSON.stringify(e));
    }

    // 2. 注入开物鸿蒙端标识 UA 后缀
    try {
      const currentUa = this.webController.getUserAgent();
      if (currentUa.indexOf('KaiwuHarmony/') < 0) {
        this.webController.setCustomUserAgent(currentUa + ' KaiwuHarmony/' + SHELL_VERSION);
      }
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'setCustomUserAgent skipped: %{public}s', JSON.stringify(e));
    }

    // 3. 绑定 WebDownloadDelegate 实现完整下载进度与导出保存
    this.setupDownloadDelegate();
  }

  private setupDownloadDelegate(): void {
    const downloadDir = (this.abilityContext !== null ? this.abilityContext.cacheDir : '/data/storage/el2/base/cache')
      + '/kaiwu-downloads';
    try {
      if (!fs.accessSync(downloadDir)) {
        fs.mkdirSync(downloadDir, true);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Create download directory failed: %{public}s', JSON.stringify(e));
    }

    this.downloadDelegate.onBeforeDownload((item: webview.WebDownloadItem) => {
      const guid = item.getGuid();
      const suggested = item.getSuggestedFileName() || ('download-' + Date.now().toString() + '.bin');
      const safeName = this.nativeBridge.getFileShareService().sanitizeFileName(suggested);
      const targetPath = downloadDir + '/' + Date.now().toString() + '-' + safeName;

      this.activeDownloadPaths.set(guid, targetPath);
      this.activeDownloadNames.set(guid, safeName);
      this.downloadFileName = safeName;
      this.downloadPercent = 0;
      this.downloadCompletedPath = '';
      this.downloadFinished = false;
      this.downloadBannerVisible = true;

      try {
        item.start(targetPath);
        this.emitDownloadEvent(guid, safeName, 0, 0, item.getTotalBytes(), targetPath, 'started');
      } catch (e) {
        hilog.error(DOMAIN, TAG, 'WebDownloadItem.start failed: %{public}s', JSON.stringify(e));
      }
    });

    this.downloadDelegate.onDownloadUpdated((item: webview.WebDownloadItem) => {
      const guid = item.getGuid();
      const pct = item.getPercentComplete();
      const fileName = this.activeDownloadNames.get(guid) ?? item.getSuggestedFileName();
      const path = this.activeDownloadPaths.get(guid) ?? '';
      this.downloadFileName = fileName;
      this.downloadPercent = pct >= 0 ? pct : 0;
      this.downloadBannerVisible = true;
      this.emitDownloadEvent(guid, fileName, this.downloadPercent, item.getReceivedBytes(),
        item.getTotalBytes(), path, 'progress');
    });

    this.downloadDelegate.onDownloadFinish((item: webview.WebDownloadItem) => {
      const guid = item.getGuid();
      const fileName = this.activeDownloadNames.get(guid) ?? item.getSuggestedFileName();
      const localPath = this.activeDownloadPaths.get(guid) ?? item.getFullPath();
      this.downloadFileName = fileName;
      this.downloadPercent = 100;
      this.downloadCompletedPath = localPath;
      this.downloadFinished = true;
      this.downloadBannerVisible = true;
      this.emitDownloadEvent(guid, fileName, 100, item.getReceivedBytes(),
        item.getTotalBytes(), localPath, 'completed');
      this.showToast('已下载完成：' + fileName);
    });

    this.downloadDelegate.onDownloadFailed((item: webview.WebDownloadItem) => {
      const guid = item.getGuid();
      const fileName = this.activeDownloadNames.get(guid) ?? item.getSuggestedFileName();
      const localPath = this.activeDownloadPaths.get(guid) ?? '';
      this.downloadBannerVisible = false;
      this.emitDownloadEvent(guid, fileName, 0, item.getReceivedBytes(),
        item.getTotalBytes(), localPath, 'failed');
      this.showToast('下载失败：' + fileName);
    });

    try {
      this.webController.setDownloadDelegate(this.downloadDelegate);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'setDownloadDelegate failed: %{public}s', JSON.stringify(e));
    }
  }

  private emitDownloadEvent(
    guid: string,
    fileName: string,
    percent: number,
    receivedBytes: number,
    totalBytes: number,
    localPath: string,
    state: string
  ): void {
    const payload: DownloadEventPayload = {
      guid: guid,
      fileName: fileName,
      percent: percent,
      receivedBytes: receivedBytes,
      totalBytes: totalBytes,
      localPath: localPath,
      state: state
    };
    const eventName = state === 'completed' ? 'download.completed' : 'download.progress';
    this.nativeBridge.emitEvent(eventName, payload);
  }

  private handleRenderExited(exitReason: RenderExitReason): void {
    const now = Date.now();
    const recent: Array<number> = [];
    for (let i = 0; i < this.renderCrashTimestamps.length; i++) {
      if (now - this.renderCrashTimestamps[i] <= RENDER_CRASH_WINDOW_MS) {
        recent.push(this.renderCrashTimestamps[i]);
      }
    }
    recent.push(now);
    this.renderCrashTimestamps = recent;

    const reasonLabel = this.describeRenderExitReason(exitReason);
    hilog.error(DOMAIN, TAG, 'ArkWeb render process exited: reason=%{public}s, retriesIn30s=%{public}d',
      reasonLabel, recent.length);

    if (recent.length <= RENDER_CRASH_MAX_RETRIES) {
      const targetUrl = this.currentLoadedUrl.length > 0 ? this.currentLoadedUrl : this.pageUrl;
      this.isLoading = true;
      this.splashOpacity = 1.0;
      this.showToast('页面渲染进程已自动恢复（' + recent.length.toString() + '/' + RENDER_CRASH_MAX_RETRIES.toString() + '）');
      setTimeout(() => {
        try {
          this.webController.loadUrl(targetUrl);
          const payload: RenderRecoveryEventPayload = {
            attempt: recent.length,
            reason: exitReason,
            url: targetUrl
          };
          this.nativeBridge.emitEvent('render.recovered', payload);
        } catch (e) {
          this.renderCrashLimitReached = true;
          this.renderCrashReasonText = reasonLabel;
        }
      }, 350);
    } else {
      this.isLoading = false;
      this.renderCrashLimitReached = true;
      this.renderCrashReasonText = reasonLabel;
    }
  }

  private describeRenderExitReason(reason: RenderExitReason): string {
    if (reason === RenderExitReason.ProcessOom) {
      return '系统内存紧张导致渲染进程被回收 (OOM)';
    }
    if (reason === RenderExitReason.ProcessCrashed) {
      return '网页渲染进程异常崩溃 (CRASHED)';
    }
    if (reason === RenderExitReason.ProcessWasKilled) {
      return '渲染进程被系统安全策略终止 (KILLED)';
    }
    if (reason === RenderExitReason.ProcessAbnormalTermination) {
      return '渲染进程非正常退出 (ABNORMAL)';
    }
    return '渲染进程中断 (code=' + String(reason) + ')';
  }

  private handleWebPermissionRequest(request: PermissionRequest): void {
    const resources: Array<string> = request.getAccessibleResource();
    const requiredPerms: Array<Permissions> = [];
    for (let i = 0; i < resources.length; i++) {
      const res = resources[i].toUpperCase();
      if (res.indexOf('VIDEO') >= 0 && requiredPerms.indexOf('ohos.permission.CAMERA') < 0) {
        requiredPerms.push('ohos.permission.CAMERA');
      }
      if (res.indexOf('AUDIO') >= 0 && requiredPerms.indexOf('ohos.permission.MICROPHONE') < 0) {
        requiredPerms.push('ohos.permission.MICROPHONE');
      }
    }

    if (requiredPerms.length === 0) {
      request.grant(resources);
      return;
    }

    if (this.abilityContext === null) {
      request.deny();
      return;
    }

    const atManager = abilityAccessCtrl.createAtManager();
    atManager.requestPermissionsFromUser(this.abilityContext, requiredPerms)
      .then((permResult) => {
        let allGranted = permResult.authResults.length > 0;
        for (let i = 0; i < permResult.authResults.length; i++) {
          if (permResult.authResults[i] !== abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
            allGranted = false;
          }
        }
        if (allGranted) {
          request.grant(resources);
        } else {
          request.deny();
          this.showToast('未授予麦克风或相机权限，请在系统设置中开启');
        }
      })
      .catch((err: BusinessError) => {
        hilog.error(DOMAIN, TAG, 'requestPermissionsFromUser failed: %{public}s', err.message ?? '');
        request.deny();
      });
  }

  private handleShowFileSelector(result: FileSelectorResult, selector: FileSelectorParam): boolean {
    const acceptTypes = selector.getAcceptType();
    const mode = selector.getMode();
    const allowMultiple = mode === FileSelectorMode.FileOpenMultipleMode;
    const preferCapture = selector.isCapture();

    void this.nativeBridge.getFileShareService()
      .pickFilesForWeb(this.abilityContext, acceptTypes, allowMultiple, preferCapture)
      .then((uris: Array<string>) => {
        result.handleFileList(uris);
      })
      .catch((err: Object) => {
        hilog.warn(DOMAIN, TAG, 'File selector flow failed: %{public}s', JSON.stringify(err));
        result.handleFileList([]);
      });
    return true;
  }

  private async switchHostUrl(targetUrl: string): Promise<void> {
    const normalized = await this.themeService.setActiveHostUrl(targetUrl);
    this.hostInputText = normalized;
    this.pageUrl = normalized;
    this.currentLoadedUrl = normalized;
    this.showConnectionSheet = false;
    this.hasError = false;
    this.renderCrashLimitReached = false;
    this.isLoading = true;
    this.splashOpacity = 1.0;
    this.loadProgress = 0;
    try {
      this.webController.loadUrl(normalized);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'loadUrl after host switch failed: %{public}s', JSON.stringify(e));
    }
  }

  private async clearOfflineCacheAction(): Promise<void> {
    const res = await this.offlineCache.clear(this.webController);
    this.refreshCacheMetrics();
    this.showToast('已清理 ' + res.clearedFiles.toString() + ' 项缓存（释放 ' + this.formatBytes(res.freedBytes) + '）');
  }

  private async performFullLogoutClear(): Promise<void> {
    try {
      webview.WebCookieManager.clearAllCookiesSync();
      await webview.WebCookieManager.saveCookieAsync();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'clearAllCookiesSync warning: %{public}s', JSON.stringify(e));
    }

    try {
      webview.WebStorage.deleteAllData();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'WebStorage.deleteAllData warning: %{public}s', JSON.stringify(e));
    }

    await this.offlineCache.clear(this.webController);
    await this.nativeBridge.getSecureStoreService().clearAll();

    this.refreshCacheMetrics();
    this.confirmLogoutStep = false;
    this.showSettingsSheet = false;
    this.hasError = false;
    this.renderCrashLimitReached = false;
    this.isLoading = true;
    this.splashOpacity = 1.0;
    this.showToast('已彻底注销并清空本地会话数据');

    const freshHost = this.themeService.getActiveHostUrl();
    this.currentLoadedUrl = freshHost;
    try {
      this.webController.loadUrl(freshHost);
    } catch (e) {
      this.pageUrl = freshHost;
    }
  }

  private refreshCacheMetrics(): void {
    const status: OfflineCacheStatus = this.offlineCache.getStatus();
    this.cacheFileCount = status.fileCount;
    this.cacheTotalBytes = status.totalBytes;
  }

  private persistCookiesSafely(): void {
    try {
      webview.WebCookieManager.saveCookieAsync().catch(() => {});
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'saveCookieAsync skipped');
    }
  }

  private formatBytes(bytes: number): string {
    if (bytes <= 0) {
      return '0 KB';
    }
    if (bytes < 1024 * 1024) {
      return (bytes / 1024).toFixed(1) + ' KB';
    }
    return (bytes / (1024 * 1024)).toFixed(2) + ' MB';
  }

  private showToast(message: string): void {
    try {
      promptAction.showToast({
        message: message,
        duration: 2200
      });
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'showToast ignored');
    }
  }

  private surfaceBg(): string {
    return this.isDarkTheme ? DARK_BG_COLOR : LIGHT_BG_COLOR;
  }

  private cardBg(): string {
    return this.isDarkTheme ? '#121217' : '#FFFFFF';
  }

  private primaryTextColor(): string {
    return this.isDarkTheme ? '#F6F6F3' : '#131111';
  }

  private secondaryTextColor(): string {
    return this.isDarkTheme ? '#A4A49E' : '#6B6A66';
  }

  private borderLineColor(): string {
    return this.isDarkTheme ? '#26262E' : '#E6E5E0';
  }

  private buttonPrimaryBg(): string {
    return this.isDarkTheme ? '#F6F6F3' : '#131111';
  }

  private buttonPrimaryFg(): string {
    return this.isDarkTheme ? '#050507' : '#F6F6F3';
  }

  @Builder
  private buildRenderCrashOverlay() {
    Column({ space: 16 }) {
      Blank().height(this.topSafeHeight)

      Column({ space: 14 }) {
        Text('渲染引擎异常保护')
          .fontSize(21)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.primaryTextColor())

        Text(this.renderCrashReasonText || '网页渲染进程在短时间内多次中断，已暂停自动重载以防止循环闪退。')
          .fontSize(13)
          .fontColor(this.secondaryTextColor())
          .textAlign(TextAlign.Center)
          .padding({ left: 28, right: 28 })

        Button('重建并重新加载')
          .fontSize(15)
          .fontColor(this.buttonPrimaryFg())
          .backgroundColor(this.buttonPrimaryBg())
          .height(44)
          .width(200)
          .borderRadius(22)
          .margin({ top: 12 })
          .onClick(() => {
            this.renderCrashTimestamps = [];
            this.renderCrashLimitReached = false;
            this.hasError = false;
            this.isLoading = true;
            this.splashOpacity = 1.0;
            this.webController.loadUrl(this.currentLoadedUrl || this.pageUrl);
          })

        Button('清理缓存并重启会话')
          .fontSize(14)
          .fontColor(this.primaryTextColor())
          .backgroundColor(this.cardBg())
          .border({ width: 1, color: this.borderLineColor() })
          .height(42)
          .width(200)
          .borderRadius(21)
          .onClick(() => {
            void this.clearOfflineCacheAction().then(() => {
              this.renderCrashTimestamps = [];
              this.renderCrashLimitReached = false;
              this.isLoading = true;
              this.splashOpacity = 1.0;
              this.webController.loadUrl(this.themeService.getActiveHostUrl());
            });
          })

        Button('切换连接主机')
          .fontSize(13)
          .fontColor(this.secondaryTextColor())
          .backgroundColor(Color.Transparent)
          .height(38)
          .onClick(() => {
            this.hostInputText = this.themeService.getActiveHostUrl();
            this.showConnectionSheet = true;
          })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Blank().height(this.bottomSafeHeight + 32)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.surfaceBg())
  }

  @Builder
  private buildConnectionSheetOverlay() {
    Column() {
      Blank()
        .layoutWeight(1)
        .onClick(() => {
          this.showConnectionSheet = false;
        })

      Column({ space: 14 }) {
        Row() {
          Text('连接开物主机')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.primaryTextColor())
          Blank()
          Button('关闭')
            .fontSize(13)
            .fontColor(this.secondaryTextColor())
            .backgroundColor(Color.Transparent)
            .height(32)
            .onClick(() => {
              this.showConnectionSheet = false;
            })
        }
        .width('100%')

        TextInput({ text: this.hostInputText, placeholder: 'https://kaiwu.wujilabs.cn' })
          .width('100%')
          .height(44)
          .fontSize(14)
          .fontColor(this.primaryTextColor())
          .backgroundColor(this.surfaceBg())
          .border({ width: 1, color: this.borderLineColor(), radius: 12 })
          .onChange((val: string) => {
            this.hostInputText = val;
          })

        Row({ space: 10 }) {
          Button('连接此主机')
            .layoutWeight(1)
            .height(44)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.buttonPrimaryFg())
            .backgroundColor(this.buttonPrimaryBg())
            .borderRadius(12)
            .onClick(() => {
              void this.switchHostUrl(this.hostInputText);
            })

          Button('扫码配对')
            .height(44)
            .fontSize(14)
            .fontColor(this.primaryTextColor())
            .backgroundColor(this.surfaceBg())
            .border({ width: 1, color: this.borderLineColor(), radius: 12 })
            .onClick(() => {
              this.showConnectionSheet = false;
              this.nativeBridge.openScannerSyncEntry();
            })
        }
        .width('100%')

        if (this.recentHostUrls.length > 0) {
          Text('最近主机')
            .fontSize(12)
            .fontColor(this.secondaryTextColor())
            .width('100%')
            .margin({ top: 4 })

          ForEach(this.recentHostUrls, (item: string) => {
            Row() {
              Text(item)
                .fontSize(13)
                .fontColor(this.primaryTextColor())
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              if (item === this.activeHostUrl) {
                Text('当前')
                  .fontSize(11)
                  .fontColor(this.secondaryTextColor())
                  .margin({ left: 8 })
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .backgroundColor(this.surfaceBg())
            .border({ width: 1, color: this.borderLineColor(), radius: 10 })
            .onClick(() => {
              void this.switchHostUrl(item);
            })
          }, (item: string) => item)
        }
      }
      .width('100%')
      .padding({
        left: 20,
        right: 20,
        top: 20,
        bottom: this.bottomSafeHeight + 24
      })
      .backgroundColor(this.cardBg())
      .borderRadius({ topLeft: 24, topRight: 24 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
  }

  @Builder
  private buildSettingsSheetOverlay() {
    Column() {
      Blank()
        .layoutWeight(1)
        .onClick(() => {
          this.showSettingsSheet = false;
          this.confirmLogoutStep = false;
        })

      Column({ space: 14 }) {
        Row() {
          Text('原生终端设置')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.primaryTextColor())
          Blank()
          Button('完成')
            .fontSize(13)
            .fontColor(this.secondaryTextColor())
            .backgroundColor(Color.Transparent)
            .height(32)
            .onClick(() => {
              this.showSettingsSheet = false;
              this.confirmLogoutStep = false;
            })
        }
        .width('100%')

        // 外观主题切换
        Column({ space: 8 }) {
          Text('界面外观（同步状态栏）')
            .fontSize(12)
            .fontColor(this.secondaryTextColor())
            .width('100%')

          Row({ space: 8 }) {
            Button('跟随系统')
              .layoutWeight(1)
              .height(38)
              .fontSize(13)
              .fontColor(this.appThemeMode === 'system' ? this.buttonPrimaryFg() : this.primaryTextColor())
              .backgroundColor(this.appThemeMode === 'system' ? this.buttonPrimaryBg() : this.surfaceBg())
              .border({ width: 1, color: this.borderLineColor(), radius: 10 })
              .onClick(() => {
                this.nativeBridge.applyThemeFromWeb('system');
              })

            Button('瓷白浅色')
              .layoutWeight(1)
              .height(38)
              .fontSize(13)
              .fontColor(this.appThemeMode === 'light' ? this.buttonPrimaryFg() : this.primaryTextColor())
              .backgroundColor(this.appThemeMode === 'light' ? this.buttonPrimaryBg() : this.surfaceBg())
              .border({ width: 1, color: this.borderLineColor(), radius: 10 })
              .onClick(() => {
                this.nativeBridge.applyThemeFromWeb('light');
              })

            Button('曜石深色')
              .layoutWeight(1)
              .height(38)
              .fontSize(13)
              .fontColor(this.appThemeMode === 'dark' ? this.buttonPrimaryFg() : this.primaryTextColor())
              .backgroundColor(this.appThemeMode === 'dark' ? this.buttonPrimaryBg() : this.surfaceBg())
              .border({ width: 1, color: this.borderLineColor(), radius: 10 })
              .onClick(() => {
                this.nativeBridge.applyThemeFromWeb('dark');
              })
          }
          .width('100%')
        }
        .width('100%')

        // 连接主机入口
        Row() {
          Column({ space: 2 }) {
            Text('连接主机')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.primaryTextColor())
            Text(this.activeHostUrl)
              .fontSize(12)
              .fontColor(this.secondaryTextColor())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Button('切换')
            .height(34)
            .fontSize(12)
            .fontColor(this.primaryTextColor())
            .backgroundColor(this.surfaceBg())
            .border({ width: 1, color: this.borderLineColor(), radius: 8 })
            .onClick(() => {
              this.showSettingsSheet = false;
              this.hostInputText = this.activeHostUrl;
              this.showConnectionSheet = true;
            })
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.surfaceBg())
        .border({ width: 1, color: this.borderLineColor(), radius: 12 })

        // 离线缓存管理
        Row() {
          Column({ space: 2 }) {
            Text('静态资产离线缓存')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.primaryTextColor())
            Text(this.cacheFileCount.toString() + ' 项 · ' + this.formatBytes(this.cacheTotalBytes))
              .fontSize(12)
              .fontColor(this.secondaryTextColor())
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Button('清理缓存')
            .height(34)
            .fontSize(12)
            .fontColor(this.primaryTextColor())
            .backgroundColor(this.surfaceBg())
            .border({ width: 1, color: this.borderLineColor(), radius: 8 })
            .onClick(() => {
              void this.clearOfflineCacheAction();
            })
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.surfaceBg())
        .border({ width: 1, color: this.borderLineColor(), radius: 12 })

        // 彻底注销并清理 Cookie / Storage / 安全存储
        if (!this.confirmLogoutStep) {
          Button('彻底注销并清除所有本地数据')
            .width('100%')
            .height(44)
            .fontSize(14)
            .fontColor('#D93838')
            .backgroundColor(this.surfaceBg())
            .border({ width: 1, color: '#D93838', radius: 12 })
            .onClick(() => {
              this.confirmLogoutStep = true;
            })
        } else {
          Row({ space: 10 }) {
            Button('取消')
              .layoutWeight(1)
              .height(44)
              .fontSize(14)
              .fontColor(this.primaryTextColor())
              .backgroundColor(this.surfaceBg())
              .border({ width: 1, color: this.borderLineColor(), radius: 12 })
              .onClick(() => {
                this.confirmLogoutStep = false;
              })

            Button('确认清空 Cookie 与存储')
              .layoutWeight(1)
              .height(44)
              .fontSize(14)
              .fontColor('#FFFFFF')
              .backgroundColor('#D93838')
              .borderRadius(12)
              .onClick(() => {
                void this.performFullLogoutClear();
              })
          }
          .width('100%')
        }

        Text('无极开物 HarmonyOS NEXT · v' + SHELL_VERSION + ' (Bridge v2)')
          .fontSize(11)
          .fontColor(this.secondaryTextColor())
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ top: 4 })
      }
      .width('100%')
      .padding({
        left: 20,
        right: 20,
        top: 20,
        bottom: this.bottomSafeHeight + 24
      })
      .backgroundColor(this.cardBg())
      .borderRadius({ topLeft: 24, topRight: 24 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
  }

  @Builder
  private buildDownloadBanner() {
    Row({ space: 10 }) {
      Column({ space: 2 }) {
        Text(this.downloadFinished ? '下载完成' : ('正在下载 ' + this.downloadPercent.toString() + '%'))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.primaryTextColor())
        Text(this.downloadFileName)
          .fontSize(11)
          .fontColor(this.secondaryTextColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.downloadFinished && this.downloadCompletedPath.length > 0) {
        Button('另存为')
          .height(32)
          .fontSize(12)
          .fontColor(this.buttonPrimaryFg())
          .backgroundColor(this.buttonPrimaryBg())
          .borderRadius(8)
          .onClick(() => {
            void this.nativeBridge.getFileShareService()
              .copyDownloadedFileToUserDocument(this.abilityContext, this.downloadCompletedPath, this.downloadFileName)
              .then((res) => {
                if (res.saved) {
                  this.showToast('文件已保存至系统文件目录');
                  this.downloadBannerVisible = false;
                } else if (!res.cancelled) {
                  this.showToast(res.errorMessage ?? '保存失败');
                }
              });
          })
      }

      Button('关闭')
        .height(32)
        .fontSize(12)
        .fontColor(this.secondaryTextColor())
        .backgroundColor(Color.Transparent)
        .onClick(() => {
          this.downloadBannerVisible = false;
        })
    }
    .width('92%')
    .padding({ left: 14, right: 10, top: 10, bottom: 10 })
    .backgroundColor(this.cardBg())
    .border({ width: 1, color: this.borderLineColor(), radius: 14 })
    .margin({ left: '4%', bottom: this.bottomSafeHeight + 16 })
  }

  build() {
    Stack({ alignContent: Alignment.BottomStart }) {
      // 1. 核心 ArkWeb 容器（严格禁止 MixedMode，全套原生桥接/离线拦截/自愈/权限/文件/下载）
      Web({ src: this.pageUrl, controller: this.webController })
        .width('100%')
        .height('100%')
        .domStorageAccess(true)
        .fileAccess(true)
        .imageAccess(true)
        .onlineImageAccess(true)
        .javaScriptAccess(true)
        .mixedMode(MixedMode.None)
        .cacheMode(CacheMode.Default)
        .zoomAccess(false)
        .geolocationAccess(true)
        .databaseAccess(true)
        .backgroundColor(this.surfaceBg())
        .javaScriptOnDocumentStart(this.documentStartScripts)
        .javaScriptProxy({
          object: this.nativeBridge.getJsProxy(),
          name: '__kaiwuHarmonyProxy',
          methodList: this.nativeBridge.getJsProxyMethodList(),
          controller: this.webController
        })
        .onControllerAttached(() => {
          this.configureWebAfterAttach();
        })
        .onInterceptRequest((event) => {
          if (!event) {
            return null;
          }
          return this.offlineCache.handleInterceptRequest(
            event.request,
            this.themeService.getActiveHostUrl(),
            this.isDarkTheme
          );
        })
        .onRenderExited((event) => {
          if (event) {
            this.handleRenderExited(event.renderExitReason);
          }
        })
        .onPermissionRequest((event) => {
          if (event) {
            this.handleWebPermissionRequest(event.request);
          }
        })
        .onShowFileSelector((event) => {
          if (!event) {
            return false;
          }
          return this.handleShowFileSelector(event.result, event.fileSelector);
        })
        .onProgressChange((event) => {
          if (event) {
            this.loadProgress = event.newProgress;
            if (event.newProgress >= 100) {
              this.hideSplash();
            }
          }
        })
        .onPageBegin((event) => {
          if (event && event.url && (event.url.startsWith('https://') || event.url.startsWith('http://'))) {
            this.currentLoadedUrl = event.url;
          }
          this.nativeBridge.injectIntoCurrentDocument();
        })
        .onPageEnd((event) => {
          if (event && event.url && (event.url.startsWith('https://') || event.url.startsWith('http://'))) {
            this.currentLoadedUrl = event.url;
          }
          this.webReady = true;
          this.hasError = false;
          this.renderCrashLimitReached = false;
          this.hideSplash();
          this.persistCookiesSafely();
          this.nativeBridge.injectIntoCurrentDocument();
          this.flushPendingWebEvents();
        })
        .onErrorReceive((event) => {
          if (event && event.request.isMainFrame()) {
            const errCode = event.error.getErrorCode();
            const errInfo = event.error.getErrorInfo();
            hilog.error(DOMAIN, TAG, 'Web load error: code=%{public}d, info=%{public}s', errCode, errInfo);
            this.hasError = true;
            this.isLoading = false;
            this.errorMessage = '连接失败 (' + errCode.toString() + '): ' + errInfo;
          }
        })
        .onHttpErrorReceive((event) => {
          if (event && event.request.isMainFrame()) {
            const status = event.response.getResponseCode();
            hilog.warn(DOMAIN, TAG, 'HTTP error status: %{public}d', status);
            if (status >= 500) {
              this.hasError = true;
              this.isLoading = false;
              this.errorMessage = '开物服务节点暂时异常 (HTTP ' + status.toString() + ')';
            }
          }
        })

      // 2. 原生深浅自适应启动屏（曜石 #050507 / 瓷白 #F6F6F3）
      if (this.isLoading && !this.hasError && !this.renderCrashLimitReached) {
        Column() {
          Blank().height(this.topSafeHeight)

          Column({ space: 20 }) {
            Image($r('app.media.splash'))
              .width(88)
              .height(88)
              .objectFit(ImageFit.Contain)

            Text('无极开物')
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.primaryTextColor())
              .letterSpacing(2)

            Text('AI 原生协作终端')
              .fontSize(13)
              .fontColor(this.secondaryTextColor())
              .letterSpacing(1)

            LoadingProgress()
              .color(this.primaryTextColor())
              .width(34)
              .height(34)
              .margin({ top: 24 })

            if (this.loadProgress > 0) {
              Text('正在同步工作台… ' + this.loadProgress.toString() + '%')
                .fontSize(12)
                .fontColor(this.secondaryTextColor())
            }
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)

          Text('HarmonyOS NEXT · 乾元執中')
            .fontSize(11)
            .fontColor(this.secondaryTextColor())
            .opacity(0.7)
            .margin({ bottom: this.bottomSafeHeight + 20 })
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.surfaceBg())
        .opacity(this.splashOpacity)
        .animation({ duration: 280, curve: Curve.EaseOut })
      }

      // 3. 网络故障优雅重试屏（支持重连、切主机、打开设置）
      if (this.hasError && !this.renderCrashLimitReached) {
        Column({ space: 16 }) {
          Blank().height(this.topSafeHeight)

          Column({ space: 14 }) {
            Text('无法连接到开物服务')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.primaryTextColor())

            Text(this.errorMessage || '请检查网络连接状态或目标主机地址')
              .fontSize(13)
              .fontColor(this.secondaryTextColor())
              .textAlign(TextAlign.Center)
              .padding({ left: 32, right: 32 })

            Button('重新连接')
              .fontSize(15)
              .fontColor(this.buttonPrimaryFg())
              .backgroundColor(this.buttonPrimaryBg())
              .height(44)
              .width(180)
              .borderRadius(22)
              .margin({ top: 14 })
              .onClick(() => {
                this.hasError = false;
                this.isLoading = true;
                this.splashOpacity = 1.0;
                this.loadProgress = 0;
                this.webController.loadUrl(this.currentLoadedUrl || this.pageUrl);
              })

            Row({ space: 12 }) {
              Button('切换主机')
                .fontSize(13)
                .fontColor(this.primaryTextColor())
                .backgroundColor(this.cardBg())
                .border({ width: 1, color: this.borderLineColor(), radius: 18 })
                .height(38)
                .width(110)
                .onClick(() => {
                  this.hostInputText = this.themeService.getActiveHostUrl();
                  this.showConnectionSheet = true;
                })

              Button('原生设置')
                .fontSize(13)
                .fontColor(this.primaryTextColor())
                .backgroundColor(this.cardBg())
                .border({ width: 1, color: this.borderLineColor(), radius: 18 })
                .height(38)
                .width(110)
                .onClick(() => {
                  this.refreshCacheMetrics();
                  this.showSettingsSheet = true;
                })
            }
            .margin({ top: 6 })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)

          Blank().height(this.bottomSafeHeight + 36)
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.surfaceBg())
      }

      // 4. 渲染进程崩溃超限原生恢复视图
      if (this.renderCrashLimitReached) {
        this.buildRenderCrashOverlay()
      }

      // 5. 下载进度浮条
      if (this.downloadBannerVisible && !this.showConnectionSheet && !this.showSettingsSheet) {
        this.buildDownloadBanner()
      }

      // 6. 原生主机连接抽屉
      if (this.showConnectionSheet) {
        this.buildConnectionSheetOverlay()
      }

      // 7. 原生设置与注销清数抽屉
      if (this.showSettingsSheet) {
        this.buildSettingsSheetOverlay()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.surfaceBg())
  }

  private hideSplash(): void {
    if (!this.isLoading) {
      return;
    }
    animateTo({ duration: 280, curve: Curve.EaseOut }, () => {
      this.splashOpacity = 0.0;
    });
    setTimeout(() => {
      this.isLoading = false;
    }, 300);
  }
}
