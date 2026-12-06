// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { pushService } from '@kit.PushKit';
import { notificationManager } from '@kit.NotificationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'KaiwuPushNotification';
const BUNDLE_NAME = 'com.wujilabs.kaiwu';
const ABILITY_NAME = 'EntryAbility';

export interface PushRegisterResult {
  registered: boolean;
  permissionGranted: boolean;
  token: string;
  provider: string;
  reason?: string;
}

export interface LocalNotificationParams {
  id: number;
  title: string;
  body: string;
  subtitle?: string;
  category?: string;
  approvalId?: string;
  deepLink?: string;
  badgeDelta?: number;
}

export interface LocalNotificationResult {
  published: boolean;
  id: number;
  category: string;
  errorMessage?: string;
}

export interface BadgeResult {
  ok: boolean;
  count: number;
}

export class PushNotificationService {
  private nextNotificationId: number = 2000;

  async register(context: common.UIAbilityContext | null): Promise<PushRegisterResult> {
    let permissionGranted = false;
    if (context !== null) {
      permissionGranted = await this.ensureNotificationPermission(context);
    }

    try {
      const token: string = await pushService.getToken();
      const result: PushRegisterResult = {
        registered: token.length > 0,
        permissionGranted: permissionGranted,
        token: token,
        provider: 'hms-pushkit'
      };
      return result;
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'PushKit getToken unavailable (code=%{public}d): %{public}s',
        err.code ?? -1, err.message ?? '');
      const fallback: PushRegisterResult = {
        registered: false,
        permissionGranted: permissionGranted,
        token: '',
        provider: 'hms-pushkit',
        reason: err.message ?? 'PushKit 需配置华为 AGC 签名与推送权益后启用（本地通知可用）'
      };
      return fallback;
    }
  }

  async setBadge(count: number): Promise<BadgeResult> {
    const safeCount = count < 0 ? 0 : Math.floor(count);
    try {
      await notificationManager.setBadgeNumber(safeCount);
      const ok: BadgeResult = {
        ok: true,
        count: safeCount
      };
      return ok;
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'setBadgeNumber failed: code=%{public}d, msg=%{public}s',
        err.code ?? -1, err.message ?? '');
      const failed: BadgeResult = {
        ok: false,
        count: safeCount
      };
      return failed;
    }
  }

  async showLocal(
    context: common.UIAbilityContext | null,
    params: LocalNotificationParams
  ): Promise<LocalNotificationResult> {
    const notifId = params.id > 0 ? params.id : (this.nextNotificationId++);
    const category = params.category ?? 'general';

    if (context !== null) {
      await this.ensureNotificationPermission(context);
    }

    try {
      const tapAgent = await this.createActionWantAgent(
        notifId,
        'open',
        params.approvalId ?? '',
        params.deepLink ?? ''
      );

      const actionButtons: Array<notificationManager.NotificationActionButton> = [];
      if (category === 'approval') {
        const approveAgent = await this.createActionWantAgent(
          notifId * 10 + 1,
          'approve',
          params.approvalId ?? String(notifId),
          params.deepLink ?? ''
        );
        const rejectAgent = await this.createActionWantAgent(
          notifId * 10 + 2,
          'reject',
          params.approvalId ?? String(notifId),
          params.deepLink ?? ''
        );
        if (approveAgent !== undefined) {
          actionButtons.push({
            title: '批准执行',
            wantAgent: approveAgent
          });
        }
        if (rejectAgent !== undefined) {
          actionButtons.push({
            title: '拒绝',
            wantAgent: rejectAgent
          });
        }
      }

      const request: notificationManager.NotificationRequest = {
        id: notifId,
        notificationSlotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: params.title.length > 0 ? params.title : '无极开物',
            text: params.body.length > 0 ? params.body : '收到新协作动态',
            additionalText: params.subtitle ?? ''
          }
        },
        wantAgent: tapAgent,
        actionButtons: actionButtons.length > 0 ? actionButtons : undefined,
        badgeNumber: params.badgeDelta && params.badgeDelta > 0 ? params.badgeDelta : undefined
      };

      await notificationManager.publish(request);
      const ok: LocalNotificationResult = {
        published: true,
        id: notifId,
        category: category
      };
      return ok;
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'showLocal notification failed: code=%{public}d, msg=%{public}s',
        err.code ?? -1, err.message ?? '');
      const failed: LocalNotificationResult = {
        published: false,
        id: notifId,
        category: category,
        errorMessage: err.message ?? '本地通知发布失败'
      };
      return failed;
    }
  }

  private async ensureNotificationPermission(context: common.UIAbilityContext): Promise<boolean> {
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      if (enabled) {
        return true;
      }
      await notificationManager.requestEnableNotification(context);
      return await notificationManager.isNotificationEnabled();
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'Notification permission check/request skipped: %{public}s', JSON.stringify(e));
      return false;
    }
  }

  private async createActionWantAgent(
    requestCode: number,
    action: string,
    approvalId: string,
    deepLink: string
  ): Promise<WantAgent | undefined> {
    try {
      const parameters: Record<string, Object> = {
        'kaiwuPushAction': action,
        'kaiwuApprovalId': approvalId,
        'kaiwuDeepLink': deepLink
      };
      const wantInfo: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: BUNDLE_NAME,
            abilityName: ABILITY_NAME,
            parameters: parameters
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: requestCode,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      return await wantAgent.getWantAgent(wantInfo);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'createActionWantAgent failed: %{public}s', JSON.stringify(e));
      return undefined;
    }
  }
}
