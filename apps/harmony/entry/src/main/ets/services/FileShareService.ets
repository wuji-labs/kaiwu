// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { common, Want } from '@kit.AbilityKit';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { picker, fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'KaiwuFileShare';

export interface SaveBlobInput {
  fileName: string;
  mimeType: string;
  base64Data: string;
  textContent: string;
}

export interface SaveBlobResult {
  saved: boolean;
  cancelled: boolean;
  uri: string;
  bytesWritten: number;
  errorMessage?: string;
}

export interface SharePresentInput {
  title: string;
  text: string;
  url: string;
  fileName: string;
  mimeType: string;
  base64Data: string;
}

export interface SharePresentResult {
  shared: boolean;
  errorMessage?: string;
}

export interface IncomingSharedItem {
  utd: string;
  title: string;
  content: string;
  uri: string;
  description: string;
}

export class FileShareService {
  async saveBlob(context: common.UIAbilityContext | null, input: SaveBlobInput): Promise<SaveBlobResult> {
    if (context === null) {
      return {
        saved: false,
        cancelled: true,
        uri: '',
        bytesWritten: 0,
        errorMessage: 'AbilityContext unavailable'
      };
    }

    const safeFileName = this.sanitizeFileName(input.fileName.length > 0 ? input.fileName : 'kaiwu-export.txt');
    const saveOptions = new picker.DocumentSaveOptions();
    saveOptions.newFileNames = [safeFileName];

    let file: fs.File | null = null;
    try {
      const docPicker = new picker.DocumentViewPicker(context);
      const uris: Array<string> = await docPicker.save(saveOptions);
      if (!uris || uris.length === 0) {
        return {
          saved: false,
          cancelled: true,
          uri: '',
          bytesWritten: 0
        };
      }

      const targetUri = uris[0];
      const payloadBytes = this.decodePayload(input.base64Data, input.textContent);
      const exactBuffer = payloadBytes.buffer.slice(payloadBytes.byteOffset, payloadBytes.byteOffset + payloadBytes.byteLength);
      file = fs.openSync(targetUri, fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      const bytesWritten = fs.writeSync(file.fd, exactBuffer);
      return {
        saved: true,
        cancelled: false,
        uri: targetUri,
        bytesWritten: bytesWritten
      };
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'saveBlob failed: code=%{public}d, msg=%{public}s',
        err.code ?? -1, err.message ?? '');
      return {
        saved: false,
        cancelled: false,
        uri: '',
        bytesWritten: 0,
        errorMessage: err.message ?? '文件保存失败'
      };
    } finally {
      if (file !== null) {
        try {
          fs.closeSync(file);
        } catch (closeErr) {
          hilog.debug(DOMAIN, TAG, 'Close saved document ignored');
        }
      }
    }
  }

  async presentShare(context: common.UIAbilityContext | null, input: SharePresentInput): Promise<SharePresentResult> {
    if (context === null) {
      return {
        shared: false,
        errorMessage: 'AbilityContext unavailable'
      };
    }

    try {
      let record: systemShare.SharedRecord;
      let previewMode = systemShare.SharePreviewMode.DEFAULT;

      if (input.base64Data.length > 0) {
        const tempPath = this.writeTempShareFile(context, input.fileName, input.base64Data);
        const shareUri = fileUri.getUriFromPath(tempPath);
        const resolvedUtd = this.resolveUtdFromMimeOrName(input.mimeType, input.fileName);
        if (input.mimeType.startsWith('image/') || input.mimeType.startsWith('video/')) {
          previewMode = systemShare.SharePreviewMode.DETAIL;
        }
        record = {
          utd: resolvedUtd,
          uri: shareUri,
          title: input.title.length > 0 ? input.title : input.fileName,
          description: input.text
        };
      } else if (input.url.length > 0) {
        record = {
          utd: utd.UniformDataType.HYPERLINK,
          content: input.url,
          title: input.title.length > 0 ? input.title : '无极开物链接',
          description: input.text
        };
      } else {
        const content = input.text.length > 0 ? input.text : input.title;
        if (content.length === 0) {
          return {
            shared: false,
            errorMessage: '分享内容不能为空'
          };
        }
        record = {
          utd: utd.UniformDataType.PLAIN_TEXT,
          content: content,
          title: input.title.length > 0 ? input.title : '来自无极开物'
        };
      }

      const sharedData = new systemShare.SharedData(record);
      const controller = new systemShare.ShareController(sharedData);
      const options: systemShare.ShareControllerOptions = {
        previewMode: previewMode,
        selectionMode: systemShare.SelectionMode.SINGLE
      };
      await controller.show(context, options);
      return { shared: true };
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'ShareKit present failed: code=%{public}d, msg=%{public}s',
        err.code ?? -1, err.message ?? '');
      return {
        shared: false,
        errorMessage: err.message ?? '系统分享面板拉起失败'
      };
    }
  }

  async extractIncomingShare(want: Want): Promise<Array<IncomingSharedItem>> {
    const items: Array<IncomingSharedItem> = [];
    try {
      const sharedData: systemShare.SharedData = await systemShare.getSharedData(want);
      const records: Array<systemShare.SharedRecord> = sharedData.getRecords();
      for (let i = 0; i < records.length; i++) {
        const rec = records[i];
        items.push({
          utd: rec.utd ?? '',
          title: rec.title ?? '',
          content: rec.content ?? '',
          uri: rec.uri ?? '',
          description: rec.description ?? ''
        });
      }
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'Want has no ShareKit payload: %{public}s', JSON.stringify(e));
    }
    return items;
  }

  async pickFilesForWeb(
    context: common.UIAbilityContext | null,
    acceptTypes: Array<string>,
    allowMultiple: boolean,
    preferCapture: boolean
  ): Promise<Array<string>> {
    if (context === null) {
      return [];
    }

    const wantsImage = this.matchesMediaAccept(acceptTypes, 'image');
    const wantsVideo = this.matchesMediaAccept(acceptTypes, 'video');
    const onlyMedia = acceptTypes.length > 0 && this.isMediaOnlyAccept(acceptTypes);

    if (preferCapture && (wantsImage || wantsVideo)) {
      const captured = await this.tryCaptureCamera(context, wantsImage, wantsVideo);
      if (captured.length > 0) {
        return captured;
      }
    }

    if (onlyMedia) {
      return await this.pickFromPhotoAlbum(wantsImage, wantsVideo, allowMultiple);
    }

    return await this.pickFromDocuments(context, acceptTypes, allowMultiple);
  }

  async copyDownloadedFileToUserDocument(
    context: common.UIAbilityContext | null,
    localPath: string,
    suggestedName: string
  ): Promise<SaveBlobResult> {
    if (context === null) {
      return {
        saved: false,
        cancelled: true,
        uri: '',
        bytesWritten: 0,
        errorMessage: 'AbilityContext unavailable'
      };
    }

    let srcFile: fs.File | null = null;
    let dstFile: fs.File | null = null;
    try {
      const safeName = this.sanitizeFileName(suggestedName.length > 0 ? suggestedName : 'download.bin');
      const saveOptions = new picker.DocumentSaveOptions();
      saveOptions.newFileNames = [safeName];
      const docPicker = new picker.DocumentViewPicker(context);
      const uris: Array<string> = await docPicker.save(saveOptions);
      if (!uris || uris.length === 0) {
        return {
          saved: false,
          cancelled: true,
          uri: '',
          bytesWritten: 0
        };
      }

      const targetUri = uris[0];
      const stat = fs.statSync(localPath);
      srcFile = fs.openSync(localPath, fs.OpenMode.READ_ONLY);
      dstFile = fs.openSync(targetUri, fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      const buf = new ArrayBuffer(stat.size);
      fs.readSync(srcFile.fd, buf);
      const written = fs.writeSync(dstFile.fd, buf);
      return {
        saved: true,
        cancelled: false,
        uri: targetUri,
        bytesWritten: written
      };
    } catch (e) {
      const err = e as BusinessError;
      return {
        saved: false,
        cancelled: false,
        uri: '',
        bytesWritten: 0,
        errorMessage: err.message ?? '导出下载文件失败'
      };
    } finally {
      if (srcFile !== null) {
        try {
          fs.closeSync(srcFile);
        } catch (e) {
          hilog.debug(DOMAIN, TAG, 'Close src download ignored');
        }
      }
      if (dstFile !== null) {
        try {
          fs.closeSync(dstFile);
        } catch (e) {
          hilog.debug(DOMAIN, TAG, 'Close dst document ignored');
        }
      }
    }
  }

  sanitizeFileName(name: string): string {
    const cleaned = name.replace(/[\\/:*?"<>|]/g, '_').trim();
    return cleaned.length > 0 ? cleaned : 'kaiwu-file.bin';
  }

  private async tryCaptureCamera(
    context: common.UIAbilityContext,
    wantsImage: boolean,
    wantsVideo: boolean
  ): Promise<Array<string>> {
    try {
      const mediaTypes: Array<cameraPicker.PickerMediaType> = [];
      if (wantsImage) {
        mediaTypes.push(cameraPicker.PickerMediaType.PHOTO);
      }
      if (wantsVideo) {
        mediaTypes.push(cameraPicker.PickerMediaType.VIDEO);
      }
      if (mediaTypes.length === 0) {
        mediaTypes.push(cameraPicker.PickerMediaType.PHOTO);
      }
      const profile: cameraPicker.PickerProfile = {
        cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK
      };
      const result: cameraPicker.PickerResult = await cameraPicker.pick(context, mediaTypes, profile);
      if (result && result.resultCode === 0 && result.resultUri && result.resultUri.length > 0) {
        return [result.resultUri];
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'CameraPicker unavailable, falling back to gallery: %{public}s', JSON.stringify(e));
    }
    return [];
  }

  private async pickFromPhotoAlbum(
    wantsImage: boolean,
    wantsVideo: boolean,
    allowMultiple: boolean
  ): Promise<Array<string>> {
    try {
      const options = new photoAccessHelper.PhotoSelectOptions();
      if (wantsImage && !wantsVideo) {
        options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      } else if (wantsVideo && !wantsImage) {
        options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.VIDEO_TYPE;
      } else {
        options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_VIDEO_TYPE;
      }
      options.maxSelectNumber = allowMultiple ? 9 : 1;

      const photoPicker = new photoAccessHelper.PhotoViewPicker();
      const result = await photoPicker.select(options);
      if (result && Array.isArray(result.photoUris)) {
        return result.photoUris;
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'PhotoViewPicker failed: %{public}s', JSON.stringify(e));
    }
    return [];
  }

  private async pickFromDocuments(
    context: common.UIAbilityContext,
    acceptTypes: Array<string>,
    allowMultiple: boolean
  ): Promise<Array<string>> {
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = allowMultiple ? 10 : 1;
      const suffixFilters: Array<string> = [];
      for (let i = 0; i < acceptTypes.length; i++) {
        const item = acceptTypes[i].trim();
        if (item.startsWith('.')) {
          suffixFilters.push(item);
        }
      }
      if (suffixFilters.length > 0) {
        options.fileSuffixFilters = suffixFilters;
      }
      const docPicker = new picker.DocumentViewPicker(context);
      const uris: Array<string> = await docPicker.select(options);
      return Array.isArray(uris) ? uris : [];
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'DocumentViewPicker failed: %{public}s', JSON.stringify(e));
      return [];
    }
  }

  private matchesMediaAccept(acceptTypes: Array<string>, prefix: string): boolean {
    for (let i = 0; i < acceptTypes.length; i++) {
      const lower = acceptTypes[i].trim().toLowerCase();
      if (lower.startsWith(prefix + '/')) {
        return true;
      }
      if (prefix === 'image' && (lower === '.png' || lower === '.jpg' || lower === '.jpeg' || lower === '.webp' || lower === '.gif')) {
        return true;
      }
      if (prefix === 'video' && (lower === '.mp4' || lower === '.mov' || lower === '.webm')) {
        return true;
      }
    }
    return false;
  }

  private isMediaOnlyAccept(acceptTypes: Array<string>): boolean {
    for (let i = 0; i < acceptTypes.length; i++) {
      const lower = acceptTypes[i].trim().toLowerCase();
      if (lower.length === 0) {
        continue;
      }
      const isImg = lower.startsWith('image/') || lower === '.png' || lower === '.jpg'
        || lower === '.jpeg' || lower === '.webp' || lower === '.gif';
      const isVid = lower.startsWith('video/') || lower === '.mp4' || lower === '.mov' || lower === '.webm';
      if (!isImg && !isVid) {
        return false;
      }
    }
    return true;
  }

  private writeTempShareFile(context: common.UIAbilityContext, fileName: string, base64Data: string): string {
    const shareDir = context.cacheDir + '/kaiwu-share-tmp';
    if (!fs.accessSync(shareDir)) {
      fs.mkdirSync(shareDir, true);
    }
    const safeName = this.sanitizeFileName(fileName.length > 0 ? fileName : 'share-' + Date.now().toString() + '.bin');
    const fullPath = shareDir + '/' + safeName;
    const bytes = this.decodePayload(base64Data, '');
    const exactBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
    let file: fs.File | null = null;
    try {
      file = fs.openSync(fullPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, exactBuffer);
    } finally {
      if (file !== null) {
        fs.closeSync(file);
      }
    }
    return fullPath;
  }

  private decodePayload(base64Data: string, textContent: string): Uint8Array {
    if (base64Data.length > 0) {
      const commaIdx = base64Data.indexOf(',');
      const pureBase64 = commaIdx >= 0 ? base64Data.substring(commaIdx + 1) : base64Data;
      const helper = new util.Base64Helper();
      return helper.decodeSync(pureBase64.trim());
    }
    const encoder = new util.TextEncoder();
    return encoder.encodeInto(textContent);
  }

  private resolveUtdFromMimeOrName(mimeType: string, fileName: string): string {
    try {
      if (mimeType.length > 0) {
        const byMime = utd.getUniformDataTypeByMIMEType(mimeType);
        if (byMime && byMime.length > 0) {
          return byMime;
        }
      }
      const dotIdx = fileName.lastIndexOf('.');
      if (dotIdx >= 0 && dotIdx < fileName.length - 1) {
        const ext = fileName.substring(dotIdx);
        const byExt = utd.getUniformDataTypeByFilenameExtension(ext);
        if (byExt && byExt.length > 0) {
          return byExt;
        }
      }
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'Resolve UTD fallback to GENERAL_FILE');
    }
    return utd.UniformDataType.FILE;
  }
}
