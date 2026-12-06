// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { fileIo as fs } from '@kit.CoreFileKit';
import { connection, http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'KaiwuOfflineCache';
const CACHE_FOLDER_NAME = 'kaiwu-offline-cache';
const INDEX_FILE_NAME = 'cache-index.json';
const MAX_CACHE_BYTES = 80 * 1024 * 1024;
const MAX_CACHE_ENTRIES = 600;
const MAX_SINGLE_FILE_BYTES = 15 * 1024 * 1024;

export interface CacheIndexEntry {
  key: string;
  url: string;
  fileName: string;
  mimeType: string;
  size: number;
  cachedAt: number;
  lastAccessAt: number;
}

interface CacheIndexSchema {
  version: number;
  entries: Array<CacheIndexEntry>;
}

export interface OfflineCacheStatus {
  enabled: boolean;
  fileCount: number;
  totalBytes: number;
  maxBytes: number;
  maxEntries: number;
  hitCount: number;
  missCount: number;
  networkOnline: boolean;
  cacheDir: string;
}

export interface OfflineCacheClearResult {
  clearedFiles: number;
  freedBytes: number;
}

export class OfflineCacheManager {
  private context: common.UIAbilityContext | null = null;
  private cacheDirPath: string = '';
  private indexFilePath: string = '';
  private entries: Map<string, CacheIndexEntry> = new Map<string, CacheIndexEntry>();
  private inFlightUrls: Set<string> = new Set<string>();
  private hitCount: number = 0;
  private missCount: number = 0;
  private initialized: boolean = false;
  private fallbackHtmlCache: string = '';

  init(context: common.UIAbilityContext): void {
    if (this.initialized) {
      return;
    }
    this.context = context;
    this.cacheDirPath = context.cacheDir + '/' + CACHE_FOLDER_NAME;
    this.indexFilePath = this.cacheDirPath + '/' + INDEX_FILE_NAME;

    try {
      if (!fs.accessSync(this.cacheDirPath)) {
        fs.mkdirSync(this.cacheDirPath, true);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Ensure cache directory failed: %{public}s', JSON.stringify(e));
    }

    this.loadIndexFromDisk();
    this.preloadFallbackHtml();
    this.initialized = true;
  }

  isNetworkOnline(): boolean {
    try {
      return connection.hasDefaultNetSync();
    } catch (e) {
      return true;
    }
  }

  handleInterceptRequest(
    request: WebResourceRequest,
    activeHostUrl: string,
    isDarkTheme: boolean
  ): WebResourceResponse | null {
    const url = request.getRequestUrl();
    const method = request.getRequestMethod();
    const isMainFrame = request.isMainFrame();

    if (method !== 'GET') {
      return null;
    }

    const online = this.isNetworkOnline();

    // 1. 离线状态下拦截远程主帧导航，返回内置曜石/瓷白离线兜底页
    if (isMainFrame && !online && (url.startsWith('https://') || url.startsWith('http://'))) {
      hilog.info(DOMAIN, TAG, 'Offline main-frame intercepted, serving rawfile fallback for: %{public}s', url);
      return this.buildOfflineFallbackResponse(url, isDarkTheme, '当前设备无可用网络连接，已切换至本地离线兜底界面。');
    }

    // 2. 拦截不可变静态资产 (/assets/* 与 /plugins/*)
    if (!this.isCacheableImmutableAsset(url, activeHostUrl)) {
      return null;
    }

    const key = this.computeCacheKey(url);
    const cached = this.entries.get(key);
    if (cached !== undefined) {
      const cachedResp = this.tryReadCachedResponse(cached);
      if (cachedResp !== null) {
        this.hitCount += 1;
        cached.lastAccessAt = Date.now();
        return cachedResp;
      }
      this.entries.delete(key);
    }

    this.missCount += 1;
    if (online) {
      this.scheduleBackgroundCache(url, key);
    }
    return null;
  }

  buildOfflineFallbackResponse(targetUrl: string, isDarkTheme: boolean, reason: string): WebResourceResponse | null {
    const html = this.getFallbackHtmlWithContext(targetUrl, isDarkTheme, reason);
    if (html.length === 0) {
      return null;
    }
    const response = new WebResourceResponse();
    response.setResponseData(html);
    response.setResponseEncoding('utf-8');
    response.setResponseMimeType('text/html');
    response.setResponseCode(200);
    response.setReasonMessage('OK');
    response.setResponseIsReady(true);

    const headers: Array<Header> = [
      { headerKey: 'Cache-Control', headerValue: 'no-store' },
      { headerKey: 'X-Kaiwu-Offline-Fallback', headerValue: '1' }
    ];
    response.setResponseHeader(headers);
    return response;
  }

  getStatus(): OfflineCacheStatus {
    let totalBytes = 0;
    this.entries.forEach((entry: CacheIndexEntry) => {
      totalBytes += entry.size;
    });
    const status: OfflineCacheStatus = {
      enabled: this.initialized,
      fileCount: this.entries.size,
      totalBytes: totalBytes,
      maxBytes: MAX_CACHE_BYTES,
      maxEntries: MAX_CACHE_ENTRIES,
      hitCount: this.hitCount,
      missCount: this.missCount,
      networkOnline: this.isNetworkOnline(),
      cacheDir: this.cacheDirPath
    };
    return status;
  }

  async clear(webController?: webview.WebviewController): Promise<OfflineCacheClearResult> {
    let clearedFiles = 0;
    let freedBytes = 0;

    this.entries.forEach((entry: CacheIndexEntry) => {
      const fullPath = this.cacheDirPath + '/' + entry.fileName;
      try {
        if (fs.accessSync(fullPath)) {
          fs.unlinkSync(fullPath);
        }
        clearedFiles += 1;
        freedBytes += entry.size;
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'Remove cached file failed: %{public}s', entry.fileName);
      }
    });

    this.entries.clear();
    this.inFlightUrls.clear();
    this.hitCount = 0;
    this.missCount = 0;
    this.persistIndexToDisk();

    if (webController !== undefined) {
      try {
        webController.removeCache(true);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'webController.removeCache failed: %{public}s', JSON.stringify(e));
      }
    }

    const result: OfflineCacheClearResult = {
      clearedFiles: clearedFiles,
      freedBytes: freedBytes
    };
    return result;
  }

  private isCacheableImmutableAsset(url: string, activeHostUrl: string): boolean {
    if (!url.startsWith('https://') && !url.startsWith('http://')) {
      return false;
    }

    const cleanUrl = this.stripQueryAndHash(url);
    const origin = this.extractOrigin(cleanUrl);
    const trustedOrigin = this.extractOrigin(activeHostUrl);
    const isKaiwuHost = origin === trustedOrigin || origin === 'https://kaiwu.wujilabs.cn';
    if (!isKaiwuHost) {
      return false;
    }

    const pathPart = cleanUrl.substring(origin.length);
    if (!pathPart.startsWith('/assets/') && !pathPart.startsWith('/plugins/')) {
      return false;
    }
    if (pathPart.indexOf('/api/') >= 0 || url.indexOf('nocache=1') >= 0) {
      return false;
    }

    return this.resolveMimeType(pathPart).length > 0;
  }

  private tryReadCachedResponse(entry: CacheIndexEntry): WebResourceResponse | null {
    const filePath = this.cacheDirPath + '/' + entry.fileName;
    let file: fs.File | null = null;
    try {
      if (!fs.accessSync(filePath)) {
        return null;
      }
      const stat = fs.statSync(filePath);
      if (stat.size <= 0 || stat.size > MAX_SINGLE_FILE_BYTES) {
        return null;
      }
      file = fs.openSync(filePath, fs.OpenMode.READ_ONLY);
      const buffer = new ArrayBuffer(stat.size);
      fs.readSync(file.fd, buffer);

      const response = new WebResourceResponse();
      response.setResponseData(buffer);
      response.setResponseEncoding('utf-8');
      response.setResponseMimeType(entry.mimeType);
      response.setResponseCode(200);
      response.setReasonMessage('OK');
      response.setResponseIsReady(true);

      const headers: Array<Header> = [
        { headerKey: 'Cache-Control', headerValue: 'public, max-age=31536000, immutable' },
        { headerKey: 'X-Kaiwu-Cache', headerValue: 'HIT' },
        { headerKey: 'Access-Control-Allow-Origin', headerValue: '*' }
      ];
      response.setResponseHeader(headers);
      return response;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Read cached asset failed: %{public}s', JSON.stringify(e));
      return null;
    } finally {
      if (file !== null) {
        try {
          fs.closeSync(file);
        } catch (closeErr) {
          hilog.warn(DOMAIN, TAG, 'Close cached file failed');
        }
      }
    }
  }

  private scheduleBackgroundCache(url: string, key: string): void {
    if (!this.initialized || this.inFlightUrls.has(key)) {
      return;
    }
    this.inFlightUrls.add(key);

    const request = http.createHttp();
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      connectTimeout: 10000,
      readTimeout: 15000
    };

    request.request(url, options).then((res: http.HttpResponse) => {
      if (res.responseCode === 200 && res.result instanceof ArrayBuffer) {
        const payload = res.result as ArrayBuffer;
        if (payload.byteLength > 0 && payload.byteLength <= MAX_SINGLE_FILE_BYTES) {
          this.writeCacheFile(url, key, payload);
        }
      }
    }).catch((err: Object) => {
      hilog.debug(DOMAIN, TAG, 'Background asset cache skip for %{public}s: %{public}s', url, JSON.stringify(err));
    }).finally(() => {
      this.inFlightUrls.delete(key);
      try {
        request.destroy();
      } catch (destroyErr) {
        hilog.debug(DOMAIN, TAG, 'HttpRequest destroy ignored');
      }
    });
  }

  private writeCacheFile(url: string, key: string, buffer: ArrayBuffer): void {
    const cleanPath = this.stripQueryAndHash(url);
    const mimeType = this.resolveMimeType(cleanPath);
    if (mimeType.length === 0) {
      return;
    }

    const fileName = key + '.bin';
    const fullPath = this.cacheDirPath + '/' + fileName;
    const tempPath = fullPath + '.tmp';
    let file: fs.File | null = null;

    try {
      file = fs.openSync(tempPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, buffer);
      fs.closeSync(file);
      file = null;

      if (fs.accessSync(fullPath)) {
        fs.unlinkSync(fullPath);
      }
      fs.renameSync(tempPath, fullPath);

      const now = Date.now();
      const entry: CacheIndexEntry = {
        key: key,
        url: url,
        fileName: fileName,
        mimeType: mimeType,
        size: buffer.byteLength,
        cachedAt: now,
        lastAccessAt: now
      };
      this.entries.set(key, entry);
      this.enforceCapacityLimits();
      this.persistIndexToDisk();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Write cache file failed: %{public}s', JSON.stringify(e));
      if (file !== null) {
        try {
          fs.closeSync(file);
        } catch (closeErr) {
          hilog.debug(DOMAIN, TAG, 'Close temp file ignored');
        }
      }
      try {
        if (fs.accessSync(tempPath)) {
          fs.unlinkSync(tempPath);
        }
      } catch (rmErr) {
        hilog.debug(DOMAIN, TAG, 'Cleanup temp file ignored');
      }
    }
  }

  private enforceCapacityLimits(): void {
    let totalBytes = 0;
    const list: Array<CacheIndexEntry> = [];
    this.entries.forEach((entry: CacheIndexEntry) => {
      totalBytes += entry.size;
      list.push(entry);
    });

    if (totalBytes <= MAX_CACHE_BYTES && list.length <= MAX_CACHE_ENTRIES) {
      return;
    }

    list.sort((a: CacheIndexEntry, b: CacheIndexEntry) => a.lastAccessAt - b.lastAccessAt);

    let idx = 0;
    while (idx < list.length && (totalBytes > MAX_CACHE_BYTES || this.entries.size > MAX_CACHE_ENTRIES)) {
      const victim = list[idx];
      idx += 1;
      const fullPath = this.cacheDirPath + '/' + victim.fileName;
      try {
        if (fs.accessSync(fullPath)) {
          fs.unlinkSync(fullPath);
        }
      } catch (e) {
        hilog.debug(DOMAIN, TAG, 'Evict file ignored: %{public}s', victim.fileName);
      }
      this.entries.delete(victim.key);
      totalBytes -= victim.size;
    }
  }

  private loadIndexFromDisk(): void {
    let file: fs.File | null = null;
    try {
      if (!fs.accessSync(this.indexFilePath)) {
        return;
      }
      const stat = fs.statSync(this.indexFilePath);
      if (stat.size <= 0) {
        return;
      }
      file = fs.openSync(this.indexFilePath, fs.OpenMode.READ_ONLY);
      const buffer = new ArrayBuffer(stat.size);
      fs.readSync(file.fd, buffer);
      const decoder = util.TextDecoder.create('utf-8');
      const text = decoder.decodeToString(new Uint8Array(buffer));
      const parsed = JSON.parse(text) as CacheIndexSchema;
      if (parsed && Array.isArray(parsed.entries)) {
        for (let i = 0; i < parsed.entries.length; i++) {
          const item = parsed.entries[i];
          const assetPath = this.cacheDirPath + '/' + item.fileName;
          if (item.key && item.fileName && fs.accessSync(assetPath)) {
            this.entries.set(item.key, item);
          }
        }
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Load cache index failed, resetting index: %{public}s', JSON.stringify(e));
      this.entries.clear();
    } finally {
      if (file !== null) {
        try {
          fs.closeSync(file);
        } catch (closeErr) {
          hilog.debug(DOMAIN, TAG, 'Close index file ignored');
        }
      }
    }
  }

  private persistIndexToDisk(): void {
    const list: Array<CacheIndexEntry> = [];
    this.entries.forEach((entry: CacheIndexEntry) => {
      list.push(entry);
    });
    const schema: CacheIndexSchema = {
      version: 1,
      entries: list
    };
    const json = JSON.stringify(schema);
    let file: fs.File | null = null;
    try {
      file = fs.openSync(this.indexFilePath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, json);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Persist cache index failed: %{public}s', JSON.stringify(e));
    } finally {
      if (file !== null) {
        try {
          fs.closeSync(file);
        } catch (closeErr) {
          hilog.debug(DOMAIN, TAG, 'Close index write file ignored');
        }
      }
    }
  }

  private preloadFallbackHtml(): void {
    if (this.context === null) {
      return;
    }
    try {
      const rawBytes = this.context.resourceManager.getRawFileContentSync('offline-fallback.html');
      const decoder = util.TextDecoder.create('utf-8');
      this.fallbackHtmlCache = decoder.decodeToString(rawBytes);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Preload offline-fallback.html failed: %{public}s', JSON.stringify(e));
      this.fallbackHtmlCache = '';
    }
  }

  private getFallbackHtmlWithContext(targetUrl: string, isDarkTheme: boolean, reason: string): string {
    if (this.fallbackHtmlCache.length === 0) {
      this.preloadFallbackHtml();
    }
    if (this.fallbackHtmlCache.length === 0) {
      return '';
    }
    const themeTag = isDarkTheme ? 'dark' : 'light';
    const safeUrl = JSON.stringify(targetUrl);
    const safeReason = JSON.stringify(reason);
    const injectScript = `<script>document.documentElement.setAttribute("data-theme","${themeTag}");` +
      `window.addEventListener("DOMContentLoaded",function(){` +
      `var u=document.getElementById("target-url");if(u)u.textContent=${safeUrl};` +
      `var r=document.getElementById("reason");if(r)r.textContent=${safeReason};` +
      `var b=document.getElementById("btn-retry");if(b)b.onclick=function(){window.location.replace(${safeUrl});};` +
      `});</script></head>`;
    return this.fallbackHtmlCache.replace('</head>', injectScript);
  }

  private stripQueryAndHash(url: string): string {
    let end = url.length;
    const qIdx = url.indexOf('?');
    if (qIdx >= 0 && qIdx < end) {
      end = qIdx;
    }
    const hIdx = url.indexOf('#');
    if (hIdx >= 0 && hIdx < end) {
      end = hIdx;
    }
    return url.substring(0, end);
  }

  private extractOrigin(url: string): string {
    const schemeEnd = url.indexOf('://');
    if (schemeEnd < 0) {
      return '';
    }
    const slashIdx = url.indexOf('/', schemeEnd + 3);
    if (slashIdx < 0) {
      return url;
    }
    return url.substring(0, slashIdx);
  }

  private computeCacheKey(url: string): string {
    let h1 = 0x811c9dc5;
    let h2 = 0x9e3779b9;
    for (let i = 0; i < url.length; i++) {
      const ch = url.charCodeAt(i);
      h1 ^= ch;
      h1 = Math.imul(h1, 0x01000193);
      h2 ^= (ch + i);
      h2 = Math.imul(h2, 0x85ebca6b);
    }
    const p1 = (h1 >>> 0).toString(16).padStart(8, '0');
    const p2 = (h2 >>> 0).toString(16).padStart(8, '0');
    return 'asset_' + p1 + '_' + p2 + '_' + url.length.toString(16);
  }

  private resolveMimeType(cleanPath: string): string {
    const lower = cleanPath.toLowerCase();
    if (lower.endsWith('.js') || lower.endsWith('.mjs')) {
      return 'application/javascript';
    }
    if (lower.endsWith('.css')) {
      return 'text/css';
    }
    if (lower.endsWith('.woff2')) {
      return 'font/woff2';
    }
    if (lower.endsWith('.woff')) {
      return 'font/woff';
    }
    if (lower.endsWith('.ttf')) {
      return 'font/ttf';
    }
    if (lower.endsWith('.otf')) {
      return 'font/otf';
    }
    if (lower.endsWith('.svg')) {
      return 'image/svg+xml';
    }
    if (lower.endsWith('.png')) {
      return 'image/png';
    }
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    if (lower.endsWith('.webp')) {
      return 'image/webp';
    }
    if (lower.endsWith('.gif')) {
      return 'image/gif';
    }
    if (lower.endsWith('.ico')) {
      return 'image/x-icon';
    }
    if (lower.endsWith('.wasm')) {
      return 'application/wasm';
    }
    if (lower.endsWith('.json')) {
      return 'application/json';
    }
    return '';
  }
}
