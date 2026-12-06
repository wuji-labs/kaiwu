// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { common } from '@kit.AbilityKit';
import { asset } from '@kit.AssetStoreKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'KaiwuSecureStore';
const FALLBACK_PREFS_NAME = 'kaiwu_secure_fallback_store';
const KEY_PREFIX = 'kw_sec_v2_';
const ASSET_NOT_FOUND_CODE = 24000002;

export interface SecureStoreWriteResult {
  ok: boolean;
  key: string;
  backend: string;
}

export interface SecureStoreReadResult {
  found: boolean;
  key: string;
  value: string | null;
  backend: string;
}

export interface SecureStoreDeleteResult {
  deleted: boolean;
  key: string;
  backend: string;
}

export class SecureStoreService {
  private context: common.UIAbilityContext | null = null;
  private fallbackPrefs: preferences.Preferences | null = null;

  init(context: common.UIAbilityContext): void {
    this.context = context;
    try {
      const options: preferences.Options = { name: FALLBACK_PREFS_NAME };
      this.fallbackPrefs = preferences.getPreferencesSync(context, options);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Init fallback secure preferences failed: %{public}s', JSON.stringify(e));
    }
  }

  async set(key: string, value: string): Promise<SecureStoreWriteResult> {
    const alias = this.buildAlias(key);
    try {
      const attr: asset.AssetMap = new Map();
      attr.set(asset.Tag.ALIAS, this.stringToBytes(alias));
      attr.set(asset.Tag.SECRET, this.stringToBytes(value));
      attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
      await asset.add(attr);
      // 清除可能遗留的降级副本，保持单一真相源
      await this.removeFallbackKey(alias);
      const okAsset: SecureStoreWriteResult = {
        ok: true,
        key: key,
        backend: 'assetStore'
      };
      return okAsset;
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'AssetStore.add failed (code=%{public}d), falling back to preferences',
        err.code ?? -1);
    }

    if (this.fallbackPrefs !== null) {
      try {
        this.fallbackPrefs.putSync(alias, value);
        await this.fallbackPrefs.flush();
        const okFallback: SecureStoreWriteResult = {
          ok: true,
          key: key,
          backend: 'preferencesFallback'
        };
        return okFallback;
      } catch (prefErr) {
        hilog.error(DOMAIN, TAG, 'Preferences fallback set failed: %{public}s', JSON.stringify(prefErr));
      }
    }

    const failed: SecureStoreWriteResult = {
      ok: false,
      key: key,
      backend: 'none'
    };
    return failed;
  }

  async get(key: string): Promise<SecureStoreReadResult> {
    const alias = this.buildAlias(key);
    try {
      const query: asset.AssetMap = new Map();
      query.set(asset.Tag.ALIAS, this.stringToBytes(alias));
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const list: Array<asset.AssetMap> = await asset.query(query);
      if (list && list.length > 0) {
        const secretBytes = list[0].get(asset.Tag.SECRET) as Uint8Array;
        if (secretBytes && secretBytes.byteLength >= 0) {
          const decoded = this.bytesToString(secretBytes);
          const foundAsset: SecureStoreReadResult = {
            found: true,
            key: key,
            value: decoded,
            backend: 'assetStore'
          };
          return foundAsset;
        }
      }
    } catch (e) {
      const err = e as BusinessError;
      if (err.code !== ASSET_NOT_FOUND_CODE) {
        hilog.debug(DOMAIN, TAG, 'AssetStore.query fallback triggered (code=%{public}d)', err.code ?? -1);
      }
    }

    if (this.fallbackPrefs !== null) {
      try {
        if (this.fallbackPrefs.hasSync(alias)) {
          const val = this.fallbackPrefs.getSync(alias, '') as string;
          const foundPref: SecureStoreReadResult = {
            found: true,
            key: key,
            value: val,
            backend: 'preferencesFallback'
          };
          return foundPref;
        }
      } catch (prefErr) {
        hilog.warn(DOMAIN, TAG, 'Preferences fallback get failed: %{public}s', JSON.stringify(prefErr));
      }
    }

    const notFound: SecureStoreReadResult = {
      found: false,
      key: key,
      value: null,
      backend: 'assetStore'
    };
    return notFound;
  }

  async delete(key: string): Promise<SecureStoreDeleteResult> {
    const alias = this.buildAlias(key);
    let removedAsset = false;
    try {
      const query: asset.AssetMap = new Map();
      query.set(asset.Tag.ALIAS, this.stringToBytes(alias));
      await asset.remove(query);
      removedAsset = true;
    } catch (e) {
      const err = e as BusinessError;
      if (err.code !== ASSET_NOT_FOUND_CODE) {
        hilog.debug(DOMAIN, TAG, 'AssetStore.remove returned code=%{public}d', err.code ?? -1);
      }
    }

    const removedPref = await this.removeFallbackKey(alias);
    const result: SecureStoreDeleteResult = {
      deleted: removedAsset || removedPref,
      key: key,
      backend: removedAsset ? 'assetStore' : (removedPref ? 'preferencesFallback' : 'none')
    };
    return result;
  }

  async clearAll(): Promise<void> {
    try {
      const query: asset.AssetMap = new Map();
      await asset.remove(query);
    } catch (e) {
      const err = e as BusinessError;
      if (err.code !== ASSET_NOT_FOUND_CODE) {
        hilog.debug(DOMAIN, TAG, 'AssetStore clearAll skipped: code=%{public}d', err.code ?? -1);
      }
    }

    if (this.fallbackPrefs !== null) {
      try {
        await this.fallbackPrefs.clear();
        await this.fallbackPrefs.flush();
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'Fallback preferences clearAll failed: %{public}s', JSON.stringify(e));
      }
    }
  }

  private async removeFallbackKey(alias: string): Promise<boolean> {
    if (this.fallbackPrefs === null) {
      return false;
    }
    try {
      if (this.fallbackPrefs.hasSync(alias)) {
        this.fallbackPrefs.deleteSync(alias);
        await this.fallbackPrefs.flush();
        return true;
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'Remove fallback key failed: %{public}s', JSON.stringify(e));
    }
    return false;
  }

  private buildAlias(key: string): string {
    return KEY_PREFIX + key.trim();
  }

  private stringToBytes(text: string): Uint8Array {
    const encoder = new util.TextEncoder();
    return encoder.encodeInto(text);
  }

  private bytesToString(bytes: Uint8Array): string {
    const decoder = util.TextDecoder.create('utf-8');
    return decoder.decodeToString(bytes);
  }
}
