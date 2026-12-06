// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { pasteboard, BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'KaiwuClipboard';

export interface ClipboardImageReadResult {
  hasImage: boolean;
  mimeType: string;
  base64Data: string;
  dataUrl: string;
  errorMessage?: string;
}

export interface ClipboardWriteResult {
  ok: boolean;
  errorMessage?: string;
}

export interface ClipboardTextReadResult {
  hasText: boolean;
  text: string;
}

export class ClipboardService {
  async readImage(): Promise<ClipboardImageReadResult> {
    let pixelMap: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      const systemBoard = pasteboard.getSystemPasteboard();
      const pasteData = await systemBoard.getData();
      if (!pasteData.hasType(pasteboard.MIMETYPE_PIXELMAP)) {
        return {
          hasImage: false,
          mimeType: '',
          base64Data: '',
          dataUrl: ''
        };
      }

      pixelMap = pasteData.getPrimaryPixelMap();
      if (pixelMap === null || pixelMap === undefined) {
        return {
          hasImage: false,
          mimeType: '',
          base64Data: '',
          dataUrl: ''
        };
      }

      packer = image.createImagePacker();
      const packOptions: image.PackingOption = {
        format: 'image/png',
        quality: 95
      };
      const packedBuffer: ArrayBuffer = await packer.packing(pixelMap, packOptions);
      const helper = new util.Base64Helper();
      const base64Str = helper.encodeToStringSync(new Uint8Array(packedBuffer));
      return {
        hasImage: true,
        mimeType: 'image/png',
        base64Data: base64Str,
        dataUrl: 'data:image/png;base64,' + base64Str
      };
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'readImage failed: code=%{public}d, msg=%{public}s',
        err.code ?? -1, err.message ?? '');
      return {
        hasImage: false,
        mimeType: '',
        base64Data: '',
        dataUrl: '',
        errorMessage: err.message ?? '读取剪贴板图片失败'
      };
    } finally {
      if (packer !== null) {
        try {
          await packer.release();
        } catch (relErr) {
          hilog.debug(DOMAIN, TAG, 'ImagePacker release ignored');
        }
      }
      if (pixelMap !== null) {
        try {
          await pixelMap.release();
        } catch (pmErr) {
          hilog.debug(DOMAIN, TAG, 'PixelMap release ignored');
        }
      }
    }
  }

  async writeImage(base64Input: string): Promise<ClipboardWriteResult> {
    let imageSource: image.ImageSource | null = null;
    let pixelMap: image.PixelMap | null = null;
    try {
      const commaIdx = base64Input.indexOf(',');
      const pureBase64 = commaIdx >= 0 ? base64Input.substring(commaIdx + 1) : base64Input;
      const helper = new util.Base64Helper();
      const bytes = helper.decodeSync(pureBase64.trim());
      const exactBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      imageSource = image.createImageSource(exactBuffer);
      pixelMap = await imageSource.createPixelMap();
      const data = pasteboard.createData(pasteboard.MIMETYPE_PIXELMAP, pixelMap);
      const systemBoard = pasteboard.getSystemPasteboard();
      await systemBoard.setData(data);
      return { ok: true };
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'writeImage failed: code=%{public}d, msg=%{public}s',
        err.code ?? -1, err.message ?? '');
      return {
        ok: false,
        errorMessage: err.message ?? '写入剪贴板图片失败'
      };
    } finally {
      if (pixelMap !== null) {
        try {
          await pixelMap.release();
        } catch (pmErr) {
          hilog.debug(DOMAIN, TAG, 'PixelMap release ignored');
        }
      }
      if (imageSource !== null) {
        try {
          await imageSource.release();
        } catch (srcErr) {
          hilog.debug(DOMAIN, TAG, 'ImageSource release ignored');
        }
      }
    }
  }

  async readText(): Promise<ClipboardTextReadResult> {
    try {
      const systemBoard = pasteboard.getSystemPasteboard();
      const data = await systemBoard.getData();
      if (!data.hasType(pasteboard.MIMETYPE_TEXT_PLAIN)) {
        return { hasText: false, text: '' };
      }
      const text = data.getPrimaryText();
      return { hasText: text.length > 0, text: text };
    } catch (e) {
      return { hasText: false, text: '' };
    }
  }

  async writeText(text: string): Promise<ClipboardWriteResult> {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      const systemBoard = pasteboard.getSystemPasteboard();
      await systemBoard.setData(data);
      return { ok: true };
    } catch (e) {
      const err = e as BusinessError;
      return {
        ok: false,
        errorMessage: err.message ?? '写入剪贴板文本失败'
      };
    }
  }
}
