// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { promptAction } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { WindowThemeService } from '../services/WindowThemeService';
import { OfflineCacheManager } from '../services/OfflineCacheManager';
import { HapticsService } from '../services/HapticsService';
import { ScannerService, ScanPayload } from '../services/ScannerService';
import { BiometricService } from '../services/BiometricService';
import { SecureStoreService } from '../services/SecureStoreService';
import { PushNotificationService, LocalNotificationParams } from '../services/PushNotificationService';
import { LiveViewAdapter, LiveActivityInput } from '../services/LiveViewAdapter';
import { AudioSessionService, AudioSessionConfig, AudioRouteInfo } from '../services/AudioSessionService';
import { FileShareService, SaveBlobInput, SharePresentInput } from '../services/FileShareService';
import { ClipboardService } from '../services/ClipboardService';

const DOMAIN = 0x0000;
const TAG = 'KaiwuNativeBridge';

export const SHELL_PLATFORM = 'harmony';
export const SHELL_VERSION = '0.4.0';
export const BRIDGE_VERSION = 2;

export const NATIVE_CAPABILITIES: Array<string> = [
  'haptics',
  'theme',
  'scanner',
  'biometric',
  'secureStore',
  'push',
  'liveActivity',
  'audioSession',
  'file',
  'share',
  'clipboard',
  'offlineCache',
  'deepLink',
  'connectionSheet',
  'settings'
];

export interface BridgeHostCallbacks {
  onOpenConnectionSheet: () => void;
  onOpenSettings: () => void;
  onThemeUpdated: (isDark: boolean, mode: string) => void;
  onScannerLinkCaptured: (url: string) => void;
}

export interface ShellInfoPayload {
  platform: string;
  version: string;
  bridgeVersion: number;
  capabilities: Array<string>;
  themeMode: string;
  isDarkTheme: boolean;
  activeHostUrl: string;
}

export interface SimpleOkPayload {
  ok: boolean;
}

class BridgeParams {
  private data: Record<string, Object>;

  constructor(rawJson: string) {
    let parsed: Record<string, Object> = {};
    if (rawJson && rawJson.trim().length > 0) {
      try {
        const obj = JSON.parse(rawJson) as Record<string, Object>;
        if (obj !== null && typeof obj === 'object') {
          parsed = obj;
        }
      } catch (e) {
        parsed = {};
      }
    }
    this.data = parsed;
  }

  getString(key: string, fallback: string = ''): string {
    const val = this.data[key];
    if (typeof val === 'string') {
      return val;
    }
    if (typeof val === 'number' || typeof val === 'boolean') {
      return String(val);
    }
    return fallback;
  }

  getFirstString(keys: Array<string>, fallback: string = ''): string {
    for (let i = 0; i < keys.length; i++) {
      const value = this.getString(keys[i], '');
      if (value.length > 0) {
        return value;
      }
    }
    return fallback;
  }

  getNumber(key: string, fallback: number = 0): number {
    const val = this.data[key];
    if (typeof val === 'number' && Number.isFinite(val)) {
      return val;
    }
    if (typeof val === 'string' && val.trim().length > 0) {
      const n = Number(val);
      if (Number.isFinite(n)) {
        return n;
      }
    }
    return fallback;
  }

  getBoolean(key: string, fallback: boolean = false): boolean {
    const val = this.data[key];
    if (typeof val === 'boolean') {
      return val;
    }
    if (typeof val === 'string') {
      if (val === 'true' || val === '1') {
        return true;
      }
      if (val === 'false' || val === '0') {
        return false;
      }
    }
    return fallback;
  }
}

export class HarmonyJsProxy {
  private bridge: KaiwuNativeBridge;

  constructor(bridge: KaiwuNativeBridge) {
    this.bridge = bridge;
  }

  invokeAsync(callId: string, method: string, paramsJson: string): void {
    this.bridge.handleInvokeAsync(callId, method, paramsJson);
  }

  openConnectionSheet(): void {
    this.bridge.openConnectionSheet();
  }

  openSettings(): void {
    this.bridge.openSettings();
  }

  openScanner(): void {
    this.bridge.openScannerSyncEntry();
  }

  setTheme(mode: string): void {
    this.bridge.applyThemeFromWeb(mode);
  }

  showToast(message: string): void {
    this.bridge.showToast(message);
  }

  log(level: string, message: string): void {
    hilog.info(DOMAIN, TAG, '[Web %{public}s] %{public}s', level, message);
  }

  getPlatform(): string {
    return SHELL_PLATFORM;
  }

  getApiVersion(): number {
    return 18;
  }
}

export class KaiwuNativeBridge {
  private webController: webview.WebviewController;
  private callbacks: BridgeHostCallbacks;
  private context: common.UIAbilityContext | null = null;
  private proxy: HarmonyJsProxy;

  private themeService: WindowThemeService = WindowThemeService.getInstance();
  private offlineCache: OfflineCacheManager;
  private haptics: HapticsService = new HapticsService();
  private scanner: ScannerService = new ScannerService();
  private biometric: BiometricService = new BiometricService();
  private secureStore: SecureStoreService = new SecureStoreService();
  private pushService: PushNotificationService = new PushNotificationService();
  private liveView: LiveViewAdapter = new LiveViewAdapter();
  private audioSession: AudioSessionService = new AudioSessionService();
  private fileShare: FileShareService = new FileShareService();
  private clipboard: ClipboardService = new ClipboardService();

  constructor(
    webController: webview.WebviewController,
    offlineCache: OfflineCacheManager,
    callbacks: BridgeHostCallbacks
  ) {
    this.webController = webController;
    this.offlineCache = offlineCache;
    this.callbacks = callbacks;
    this.proxy = new HarmonyJsProxy(this);

    this.audioSession.setRouteChangeListener((info: AudioRouteInfo) => {
      this.emitEvent('audioSession.routeChanged', info);
    });
  }

  initContext(context: common.UIAbilityContext): void {
    this.context = context;
    this.secureStore.init(context);
  }

  getJsProxy(): HarmonyJsProxy {
    return this.proxy;
  }

  getJsProxyMethodList(): Array<string> {
    return [
      'invokeAsync',
      'openConnectionSheet',
      'openSettings',
      'openScanner',
      'setTheme',
      'showToast',
      'log',
      'getPlatform',
      'getApiVersion'
    ];
  }

  getFileShareService(): FileShareService {
    return this.fileShare;
  }

  getSecureStoreService(): SecureStoreService {
    return this.secureStore;
  }

  dispose(): void {
    this.audioSession.dispose();
  }

  buildBootstrapScript(): string {
    const capsJson = JSON.stringify(NATIVE_CAPABILITIES);
    return `(function(){
  if (window.__KAIWU_NATIVE__ && window.__KAIWU_NATIVE__.bridgeVersion === ${BRIDGE_VERSION} && window.__KAIWU_NATIVE__.platform === '${SHELL_PLATFORM}') {
    return;
  }
  var pending = new Map();
  var listeners = new Set();
  var seq = 0;
  var LONG_METHODS = {
    'scanner.scan': 120000,
    'biometric.authenticate': 120000,
    'file.saveBlob': 120000,
    'share.present': 120000,
    'push.register': 45000
  };
  function getProxy() {
    return window.__kaiwuHarmonyProxy || null;
  }
  function invoke(method, params) {
    return new Promise(function(resolve, reject) {
      var proxy = getProxy();
      if (!proxy || typeof proxy.invokeAsync !== 'function') {
        reject(new Error('KAIWU_BRIDGE_UNAVAILABLE'));
        return;
      }
      var id = 'kw_hm_' + (++seq) + '_' + Date.now();
      var timeoutMs = LONG_METHODS[method] || 20000;
      var timer = setTimeout(function() {
        if (pending.has(id)) {
          pending.delete(id);
          var err = new Error('Native bridge timeout: ' + method);
          err.code = 'BRIDGE_TIMEOUT';
          reject(err);
        }
      }, timeoutMs);
      pending.set(id, { resolve: resolve, reject: reject, timer: timer });
      try {
        var serialized = JSON.stringify(params === undefined || params === null ? {} : params);
        proxy.invokeAsync(id, String(method || ''), serialized);
      } catch (e) {
        clearTimeout(timer);
        pending.delete(id);
        reject(e);
      }
    });
  }
  function resolveCall(callId, ok, data, errorCode, errorMessage) {
    var entry = pending.get(callId);
    if (!entry) return;
    clearTimeout(entry.timer);
    pending.delete(callId);
    if (ok) {
      entry.resolve(data);
    } else {
      var err = new Error(errorMessage || 'Native invoke failed');
      err.code = errorCode || 'NATIVE_ERROR';
      entry.reject(err);
    }
  }
  function emitEvent(eventType, payload) {
    var detail = {
      type: eventType,
      payload: payload === undefined ? null : payload,
      platform: '${SHELL_PLATFORM}',
      version: '${SHELL_VERSION}',
      timestamp: Date.now()
    };
    try {
      window.dispatchEvent(new CustomEvent('kaiwu:native-event', { detail: detail }));
    } catch (e) {}
    listeners.forEach(function(fn) {
      try { fn(detail); } catch (e) {}
    });
  }
  var bridge = {
    platform: '${SHELL_PLATFORM}',
    version: '${SHELL_VERSION}',
    bridgeVersion: ${BRIDGE_VERSION},
    capabilities: ${capsJson},
    invoke: invoke,
    openConnectionSheet: function() {
      var p = getProxy();
      if (p && typeof p.openConnectionSheet === 'function') p.openConnectionSheet();
    },
    openSettings: function() {
      var p = getProxy();
      if (p && typeof p.openSettings === 'function') p.openSettings();
    },
    openScanner: function() {
      var p = getProxy();
      if (p && typeof p.openScanner === 'function') p.openScanner();
    },
    setTheme: function(mode) {
      var p = getProxy();
      if (p && typeof p.setTheme === 'function') p.setTheme(String(mode || 'system'));
    },
    showToast: function(msg) {
      var p = getProxy();
      if (p && typeof p.showToast === 'function') p.showToast(String(msg || ''));
    },
    log: function(level, msg) {
      var p = getProxy();
      if (p && typeof p.log === 'function') p.log(String(level || 'info'), String(msg || ''));
    },
    getPlatform: function() { return '${SHELL_PLATFORM}'; },
    getApiVersion: function() { return 18; },
    on: function(fn) {
      if (typeof fn === 'function') listeners.add(fn);
      return function() { listeners.delete(fn); };
    },
    off: function(fn) { listeners.delete(fn); },
    _resolve: resolveCall,
    _emit: emitEvent
  };
  try {
    Object.defineProperty(window, '__KAIWU_NATIVE__', {
      value: bridge,
      writable: false,
      configurable: true
    });
  } catch (e) {
    window.__KAIWU_NATIVE__ = bridge;
  }
  window.KaiwuNative = bridge;
})();`;
  }

  injectIntoCurrentDocument(): void {
    try {
      this.webController.runJavaScript(this.buildBootstrapScript()).catch((err: BusinessError) => {
        hilog.debug(DOMAIN, TAG, 'Idempotent bridge inject skipped: %{public}s', err.message ?? '');
      });
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'runJavaScript unavailable during early lifecycle');
    }
  }

  emitEvent(eventType: string, payload: Object | null): void {
    const safeType = this.escapeJsonForJs(JSON.stringify(eventType));
    const safePayload = this.escapeJsonForJs(JSON.stringify(payload));
    const script = `try{window.__KAIWU_NATIVE__&&window.__KAIWU_NATIVE__._emit(${safeType},${safePayload});}catch(e){}`;
    try {
      this.webController.runJavaScript(script).catch((err: BusinessError) => {
        hilog.debug(DOMAIN, TAG, 'emitEvent %{public}s deferred/ignored: %{public}s', eventType, err.message ?? '');
      });
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'emitEvent skipped while webController detached');
    }
  }

  openConnectionSheet(): void {
    this.callbacks.onOpenConnectionSheet();
  }

  openSettings(): void {
    this.callbacks.onOpenSettings();
  }

  openScannerSyncEntry(): void {
    void this.runScannerAndNotify(true);
  }

  applyThemeFromWeb(mode: string): void {
    void this.themeService.applyTheme(mode, true).then((res) => {
      this.callbacks.onThemeUpdated(res.isDark, res.mode);
      this.emitEvent('theme.changed', res);
    });
  }

  showToast(message: string): void {
    if (message.trim().length === 0) {
      return;
    }
    try {
      promptAction.showToast({
        message: message,
        duration: 2000
      });
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'showToast failed: %{public}s', JSON.stringify(e));
    }
  }

  handleInvokeAsync(callId: string, method: string, paramsJson: string): void {
    const params = new BridgeParams(paramsJson);
    void this.dispatchInvoke(method, params)
      .then((result: Object) => {
        this.resolveWebCall(callId, true, result, '', '');
      })
      .catch((err: Object) => {
        const bErr = err as BusinessError;
        const code = bErr && bErr.code !== undefined ? String(bErr.code) : 'NATIVE_ERROR';
        const message = bErr && bErr.message ? bErr.message : String(err);
        this.resolveWebCall(callId, false, null, code, message);
      });
  }

  private async runScannerAndNotify(enableAlbum: boolean): Promise<ScanPayload> {
    const result = await this.scanner.scan(this.context, enableAlbum);
    if (!result.cancelled && result.text.length > 0) {
      this.emitEvent('scanner.result', result);
      const trimmed = result.text.trim();
      if (trimmed.startsWith('kaiwu://') || trimmed.startsWith('https://kaiwu.')) {
        this.callbacks.onScannerLinkCaptured(trimmed);
      }
    }
    return result;
  }

  private async dispatchInvoke(method: string, params: BridgeParams): Promise<Object> {
    if (method === 'haptics.impact') {
      return await this.haptics.impact(params.getString('style', 'light'));
    }
    if (method === 'haptics.notification') {
      return await this.haptics.notification(params.getString('type', 'success'));
    }
    if (method === 'haptics.selection') {
      return await this.haptics.selection();
    }
    if (method === 'setTheme' || method === 'theme.set') {
      const mode = params.getFirstString(['mode', 'theme'], 'system');
      const res = await this.themeService.applyTheme(mode, true);
      this.callbacks.onThemeUpdated(res.isDark, res.mode);
      this.emitEvent('theme.changed', res);
      return res;
    }
    if (method === 'theme.get') {
      return await this.themeService.applyTheme(this.themeService.getThemeMode(), false);
    }
    if (method === 'scanner.scan') {
      const enableAlbum = params.getBoolean('enableAlbum', true);
      return await this.runScannerAndNotify(enableAlbum);
    }
    if (method === 'biometric.authenticate') {
      const reason = params.getString('reason', '验证身份以继续开物敏感操作');
      const allowPin = params.getBoolean('allowPinFallback', true);
      return await this.biometric.authenticate(reason, allowPin);
    }
    if (method === 'secureStore.set') {
      const key = params.getString('key', '');
      const value = params.getString('value', '');
      if (key.length === 0) {
        throw new Error('secureStore.set requires non-empty key');
      }
      return await this.secureStore.set(key, value);
    }
    if (method === 'secureStore.get') {
      const key = params.getString('key', '');
      if (key.length === 0) {
        throw new Error('secureStore.get requires non-empty key');
      }
      return await this.secureStore.get(key);
    }
    if (method === 'secureStore.delete') {
      const key = params.getString('key', '');
      if (key.length === 0) {
        throw new Error('secureStore.delete requires non-empty key');
      }
      return await this.secureStore.delete(key);
    }
    if (method === 'push.register') {
      const reg = await this.pushService.register(this.context);
      if (reg.registered && reg.token.length > 0) {
        this.emitEvent('push.token', reg);
      }
      return reg;
    }
    if (method === 'push.setBadge') {
      const count = params.getNumber('count', 0);
      return await this.pushService.setBadge(count);
    }
    if (method === 'push.showLocal') {
      const notifParams: LocalNotificationParams = {
        id: params.getNumber('id', 0),
        title: params.getString('title', '无极开物'),
        body: params.getFirstString(['body', 'text', 'message'], ''),
        subtitle: params.getString('subtitle', ''),
        category: params.getString('category', 'general'),
        approvalId: params.getString('approvalId', ''),
        deepLink: params.getString('deepLink', ''),
        badgeDelta: params.getNumber('badgeDelta', 0)
      };
      return await this.pushService.showLocal(this.context, notifParams);
    }
    if (method === 'liveActivity.start' || method === 'liveActivity.update' || method === 'liveActivity.end') {
      const input: LiveActivityInput = {
        id: params.getString('id', 'default'),
        title: params.getString('title', '无极开物任务'),
        subtitle: params.getFirstString(['subtitle', 'body', 'detail'], ''),
        progress: params.getNumber('progress', 0),
        statusText: params.getString('statusText', '')
      };
      if (method === 'liveActivity.start') {
        return await this.liveView.start(this.context, input);
      }
      if (method === 'liveActivity.update') {
        return await this.liveView.update(this.context, input);
      }
      return await this.liveView.end(this.context, input);
    }
    if (method === 'audioSession.configure') {
      const cfg: AudioSessionConfig = {
        active: params.getBoolean('active', true),
        concurrencyMode: params.getFirstString(['concurrencyMode', 'mode'], 'duck'),
        preferBluetooth: params.getBoolean('preferBluetooth', true),
        preferSpeaker: params.getBoolean('preferSpeaker', true)
      };
      return await this.audioSession.configure(cfg);
    }
    if (method === 'audioSession.status') {
      return this.audioSession.inspectRoute();
    }
    if (method === 'file.saveBlob') {
      const saveInput: SaveBlobInput = {
        fileName: params.getFirstString(['fileName', 'filename', 'name'], 'kaiwu-export.txt'),
        mimeType: params.getString('mimeType', 'application/octet-stream'),
        base64Data: params.getFirstString(['base64Data', 'base64', 'dataUrl', 'data'], ''),
        textContent: params.getString('text', '')
      };
      return await this.fileShare.saveBlob(this.context, saveInput);
    }
    if (method === 'share.present') {
      const shareInput: SharePresentInput = {
        title: params.getString('title', '无极开物'),
        text: params.getFirstString(['text', 'content', 'description'], ''),
        url: params.getString('url', ''),
        fileName: params.getFirstString(['fileName', 'filename'], ''),
        mimeType: params.getString('mimeType', ''),
        base64Data: params.getFirstString(['base64Data', 'base64', 'dataUrl'], '')
      };
      return await this.fileShare.presentShare(this.context, shareInput);
    }
    if (method === 'clipboard.readImage') {
      return await this.clipboard.readImage();
    }
    if (method === 'clipboard.writeImage') {
      const data = params.getFirstString(['base64Data', 'base64', 'dataUrl'], '');
      if (data.length === 0) {
        throw new Error('clipboard.writeImage requires base64 image data');
      }
      return await this.clipboard.writeImage(data);
    }
    if (method === 'clipboard.readText') {
      return await this.clipboard.readText();
    }
    if (method === 'clipboard.writeText') {
      return await this.clipboard.writeText(params.getString('text', ''));
    }
    if (method === 'offlineCache.status') {
      return this.offlineCache.getStatus();
    }
    if (method === 'offlineCache.clear') {
      return await this.offlineCache.clear(this.webController);
    }
    if (method === 'shell.openConnectionSheet' || method === 'openConnectionSheet') {
      this.callbacks.onOpenConnectionSheet();
      const ok: SimpleOkPayload = { ok: true };
      return ok;
    }
    if (method === 'shell.openSettings' || method === 'openSettings') {
      this.callbacks.onOpenSettings();
      const ok: SimpleOkPayload = { ok: true };
      return ok;
    }
    if (method === 'shell.getInfo') {
      const info: ShellInfoPayload = {
        platform: SHELL_PLATFORM,
        version: SHELL_VERSION,
        bridgeVersion: BRIDGE_VERSION,
        capabilities: NATIVE_CAPABILITIES,
        themeMode: this.themeService.getThemeMode(),
        isDarkTheme: this.themeService.isDarkTheme(),
        activeHostUrl: this.themeService.getActiveHostUrl()
      };
      return info;
    }

    throw new Error('Unsupported native method: ' + method);
  }

  private resolveWebCall(
    callId: string,
    ok: boolean,
    data: Object | null,
    errorCode: string,
    errorMessage: string
  ): void {
    const idJs = this.escapeJsonForJs(JSON.stringify(callId));
    const dataJs = this.escapeJsonForJs(JSON.stringify(data));
    const codeJs = this.escapeJsonForJs(JSON.stringify(errorCode));
    const msgJs = this.escapeJsonForJs(JSON.stringify(errorMessage));
    const script =
      `try{window.__KAIWU_NATIVE__&&window.__KAIWU_NATIVE__._resolve(${idJs},${ok ? 'true' : 'false'},${dataJs},${codeJs},${msgJs});}catch(e){}`;
    try {
      this.webController.runJavaScript(script).catch((err: BusinessError) => {
        hilog.warn(DOMAIN, TAG, 'Resolve bridge call %{public}s failed: %{public}s', callId, err.message ?? '');
      });
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'WebController detached while resolving call %{public}s', callId);
    }
  }

  private escapeJsonForJs(jsonText: string): string {
    return jsonText.replace(/\u2028/g, '\\u2028').replace(/\u2029/g, '\\u2029');
  }
}
