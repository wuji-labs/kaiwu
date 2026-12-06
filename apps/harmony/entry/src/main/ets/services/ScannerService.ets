// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { common } from '@kit.AbilityKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'KaiwuScanner';
const SCAN_ERROR_USER_CANCELLED = 1000500001;

export interface ScanPayload {
  cancelled: boolean;
  text: string;
  scanType: number;
  errorMessage?: string;
}

export class ScannerService {
  async scan(context: common.UIAbilityContext | null, enableAlbum: boolean = true): Promise<ScanPayload> {
    if (context === null) {
      const noCtx: ScanPayload = {
        cancelled: true,
        text: '',
        scanType: 0,
        errorMessage: 'AbilityContext unavailable'
      };
      return noCtx;
    }

    const options: scanBarcode.ScanOptions = {
      scanTypes: [scanCore.ScanType.ALL],
      enableMultiMode: false,
      enableAlbum: enableAlbum
    };

    try {
      const result: scanBarcode.ScanResult = await scanBarcode.startScanForResult(context, options);
      const value = result && result.originalValue ? result.originalValue : '';
      const scanType = result && typeof result.scanType === 'number' ? result.scanType : 0;
      const payload: ScanPayload = {
        cancelled: value.length === 0,
        text: value,
        scanType: scanType
      };
      return payload;
    } catch (e) {
      const err = e as BusinessError;
      if (err.code === SCAN_ERROR_USER_CANCELLED) {
        const cancelledPayload: ScanPayload = {
          cancelled: true,
          text: '',
          scanType: 0
        };
        return cancelledPayload;
      }
      hilog.warn(DOMAIN, TAG, 'ScanKit failed: code=%{public}d, msg=%{public}s',
        err.code ?? -1, err.message ?? '');
      const errorPayload: ScanPayload = {
        cancelled: true,
        text: '',
        scanType: 0,
        errorMessage: err.message ?? '扫码服务当前不可用'
      };
      return errorPayload;
    }
  }
}
