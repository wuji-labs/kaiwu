// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'KaiwuWindowTheme';
const PREFS_NAME = 'kaiwu_shell_preferences';
const KEY_THEME_MODE = 'theme_mode';
const KEY_HOST_URL = 'host_url';
const KEY_RECENT_HOSTS = 'recent_hosts';

export const DEFAULT_KAIWU_HOST = 'https://kaiwu.wujilabs.cn';
export const LIGHT_BG_COLOR = '#F6F6F3';
export const DARK_BG_COLOR = '#050507';
export const LIGHT_BAR_CONTENT = '#131111';
export const DARK_BAR_CONTENT = '#F6F6F3';

export interface ThemeApplyResult {
  mode: string;
  resolved: string;
  isDark: boolean;
  statusBarContentColor: string;
  backgroundColor: string;
}

export class WindowThemeService {
  private static instance: WindowThemeService | null = null;
  private mainWindow: window.Window | null = null;
  private abilityContext: common.UIAbilityContext | null = null;
  private currentMode: string = 'system';
  private systemIsDark: boolean = false;
  private prefs: preferences.Preferences | null = null;

  static getInstance(): WindowThemeService {
    if (WindowThemeService.instance === null) {
      WindowThemeService.instance = new WindowThemeService();
    }
    return WindowThemeService.instance;
  }

  initContext(context: common.UIAbilityContext): void {
    this.abilityContext = context;
    try {
      const colorMode = context.config.colorMode;
      this.systemIsDark = colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Read initial colorMode failed: %{public}s', JSON.stringify(e));
    }

    try {
      const options: preferences.Options = { name: PREFS_NAME };
      this.prefs = preferences.getPreferencesSync(context, options);
      const savedMode = this.prefs.getSync(KEY_THEME_MODE, 'system') as string;
      if (savedMode === 'dark' || savedMode === 'light' || savedMode === 'system') {
        this.currentMode = savedMode;
      }
      const savedHost = this.prefs.getSync(KEY_HOST_URL, DEFAULT_KAIWU_HOST) as string;
      const validHost = this.normalizeHostUrl(savedHost);
      AppStorage.setOrCreate('activeHostUrl', validHost);
      AppStorage.setOrCreate('recentHostUrls', this.getRecentHosts());
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Init preferences failed: %{public}s', JSON.stringify(e));
      AppStorage.setOrCreate('activeHostUrl', DEFAULT_KAIWU_HOST);
      AppStorage.setOrCreate('recentHostUrls', [DEFAULT_KAIWU_HOST]);
    }

    this.syncAppStorageTheme();
  }

  attachMainWindow(win: window.Window): void {
    this.mainWindow = win;
    void this.applyTheme(this.currentMode, false);
  }

  getContext(): common.UIAbilityContext | null {
    return this.abilityContext;
  }

  getMainWindow(): window.Window | null {
    return this.mainWindow;
  }

  onSystemColorModeChanged(colorMode: ConfigurationConstant.ColorMode | undefined): void {
    this.systemIsDark = colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    if (this.currentMode === 'system') {
      void this.applyTheme('system', false);
    }
  }

  getThemeMode(): string {
    return this.currentMode;
  }

  isDarkTheme(): boolean {
    if (this.currentMode === 'dark') {
      return true;
    }
    if (this.currentMode === 'light') {
      return false;
    }
    return this.systemIsDark;
  }

  async applyTheme(mode: string, persist: boolean = true): Promise<ThemeApplyResult> {
    let normalized = 'system';
    if (mode === 'dark' || mode === 'light' || mode === 'system') {
      normalized = mode;
    }
    this.currentMode = normalized;

    if (persist && this.prefs !== null) {
      try {
        this.prefs.putSync(KEY_THEME_MODE, normalized);
        await this.prefs.flush();
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'Persist theme mode failed: %{public}s', JSON.stringify(e));
      }
    }

    const isDark = this.isDarkTheme();
    const bgColor = isDark ? DARK_BG_COLOR : LIGHT_BG_COLOR;
    const contentColor = isDark ? DARK_BAR_CONTENT : LIGHT_BAR_CONTENT;

    this.syncAppStorageTheme();

    if (this.mainWindow !== null) {
      try {
        const sysBarProps: window.SystemBarProperties = {
          statusBarColor: '#00000000',
          navigationBarColor: '#00000000',
          statusBarContentColor: contentColor,
          navigationBarContentColor: contentColor
        };
        await this.mainWindow.setWindowSystemBarProperties(sysBarProps);
      } catch (e) {
        const err = e as BusinessError;
        hilog.warn(DOMAIN, TAG, 'setWindowSystemBarProperties failed: code=%{public}d, msg=%{public}s',
          err.code ?? -1, err.message ?? '');
      }

      try {
        this.mainWindow.setWindowBackgroundColor(bgColor);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'setWindowBackgroundColor ignored: %{public}s', JSON.stringify(e));
      }
    }

    const result: ThemeApplyResult = {
      mode: this.currentMode,
      resolved: isDark ? 'dark' : 'light',
      isDark: isDark,
      statusBarContentColor: contentColor,
      backgroundColor: bgColor
    };
    return result;
  }

  getActiveHostUrl(): string {
    if (this.prefs !== null) {
      try {
        const raw = this.prefs.getSync(KEY_HOST_URL, DEFAULT_KAIWU_HOST) as string;
        return this.normalizeHostUrl(raw);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'Read activeHostUrl failed: %{public}s', JSON.stringify(e));
      }
    }
    return DEFAULT_KAIWU_HOST;
  }

  async setActiveHostUrl(rawUrl: string): Promise<string> {
    const normalized = this.normalizeHostUrl(rawUrl);
    const recents = this.getRecentHosts();
    const updated: Array<string> = [normalized];
    for (let i = 0; i < recents.length; i++) {
      if (recents[i] !== normalized && updated.length < 6) {
        updated.push(recents[i]);
      }
    }

    if (this.prefs !== null) {
      try {
        this.prefs.putSync(KEY_HOST_URL, normalized);
        this.prefs.putSync(KEY_RECENT_HOSTS, JSON.stringify(updated));
        await this.prefs.flush();
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'Save activeHostUrl failed: %{public}s', JSON.stringify(e));
      }
    }

    AppStorage.setOrCreate('activeHostUrl', normalized);
    AppStorage.setOrCreate('recentHostUrls', updated);
    return normalized;
  }

  getRecentHosts(): Array<string> {
    const fallback: Array<string> = [DEFAULT_KAIWU_HOST];
    if (this.prefs === null) {
      return fallback;
    }
    try {
      const raw = this.prefs.getSync(KEY_RECENT_HOSTS, '') as string;
      if (raw.length === 0) {
        return fallback;
      }
      const parsed = JSON.parse(raw) as Array<string>;
      if (!Array.isArray(parsed) || parsed.length === 0) {
        return fallback;
      }
      const cleaned: Array<string> = [];
      for (let i = 0; i < parsed.length; i++) {
        const item = parsed[i];
        if (typeof item === 'string' && item.length > 0) {
          cleaned.push(item);
        }
      }
      return cleaned.length > 0 ? cleaned : fallback;
    } catch (e) {
      return fallback;
    }
  }

  normalizeHostUrl(input: string): string {
    let trimmed = input.trim();
    if (trimmed.length === 0) {
      return DEFAULT_KAIWU_HOST;
    }
    if (!trimmed.startsWith('https://') && !trimmed.startsWith('http://')) {
      trimmed = 'https://' + trimmed;
    }
    while (trimmed.endsWith('/') && trimmed.length > 8) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  private syncAppStorageTheme(): void {
    const isDark = this.isDarkTheme();
    AppStorage.setOrCreate('appThemeMode', this.currentMode);
    AppStorage.setOrCreate('isDarkTheme', isDark);
  }
}
