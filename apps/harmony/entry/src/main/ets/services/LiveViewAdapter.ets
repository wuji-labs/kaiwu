// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { liveViewManager } from '@kit.LiveViewKit';
import { notificationManager } from '@kit.NotificationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'KaiwuLiveView';
const BUNDLE_NAME = 'com.wujilabs.kaiwu';
const ABILITY_NAME = 'EntryAbility';
const LIVE_VIEW_BASE_ID = 8600;

export interface LiveActivityInput {
  id: string;
  title: string;
  subtitle: string;
  progress: number;
  statusText?: string;
}

export interface LiveActivityResult {
  ok: boolean;
  id: string;
  channel: string;
  sequence: number;
  fallbackReason?: string;
}

interface ActivityRecord {
  numericId: number;
  sequence: number;
  channel: string;
}

export class LiveViewAdapter {
  private activities: Map<string, ActivityRecord> = new Map<string, ActivityRecord>();
  private nextNumericId: number = LIVE_VIEW_BASE_ID;

  async start(context: common.UIAbilityContext | null, input: LiveActivityInput): Promise<LiveActivityResult> {
    const key = input.id.length > 0 ? input.id : 'default';
    const existing = this.activities.get(key);
    const numericId = existing !== undefined ? existing.numericId : (this.nextNumericId++);
    const sequence = existing !== undefined ? (existing.sequence + 1) : 1;

    const liveRes = await this.tryStartOrUpdateLiveView(numericId, sequence, input, true);
    if (liveRes.ok) {
      this.activities.set(key, {
        numericId: numericId,
        sequence: sequence,
        channel: 'liveViewKit'
      });
      return liveRes;
    }

    await this.publishProgressNotification(context, numericId, input, false);
    this.activities.set(key, {
      numericId: numericId,
      sequence: sequence,
      channel: 'notificationProgress'
    });
    const fallback: LiveActivityResult = {
      ok: true,
      id: key,
      channel: 'notificationProgress',
      sequence: sequence,
      fallbackReason: liveRes.fallbackReason
    };
    return fallback;
  }

  async update(context: common.UIAbilityContext | null, input: LiveActivityInput): Promise<LiveActivityResult> {
    const key = input.id.length > 0 ? input.id : 'default';
    const existing = this.activities.get(key);
    if (existing === undefined) {
      return await this.start(context, input);
    }

    const nextSeq = existing.sequence + 1;
    if (existing.channel === 'liveViewKit') {
      const liveRes = await this.tryStartOrUpdateLiveView(existing.numericId, nextSeq, input, false);
      if (liveRes.ok) {
        existing.sequence = nextSeq;
        return liveRes;
      }
      existing.channel = 'notificationProgress';
    }

    await this.publishProgressNotification(context, existing.numericId, input, false);
    existing.sequence = nextSeq;
    const fallback: LiveActivityResult = {
      ok: true,
      id: key,
      channel: 'notificationProgress',
      sequence: nextSeq
    };
    return fallback;
  }

  async end(context: common.UIAbilityContext | null, input: LiveActivityInput): Promise<LiveActivityResult> {
    const key = input.id.length > 0 ? input.id : 'default';
    const existing = this.activities.get(key);
    if (existing === undefined) {
      const noop: LiveActivityResult = {
        ok: true,
        id: key,
        channel: 'none',
        sequence: 0
      };
      return noop;
    }

    const finalSeq = existing.sequence + 1;
    if (existing.channel === 'liveViewKit') {
      await this.tryStopLiveView(existing.numericId, finalSeq, input);
    } else {
      await this.cancelOrFinishNotification(context, existing.numericId, input);
    }

    this.activities.delete(key);
    const ended: LiveActivityResult = {
      ok: true,
      id: key,
      channel: existing.channel,
      sequence: finalSeq
    };
    return ended;
  }

  private async tryStartOrUpdateLiveView(
    numericId: number,
    sequence: number,
    input: LiveActivityInput,
    isCreate: boolean
  ): Promise<LiveActivityResult> {
    try {
      const enabled = await liveViewManager.isLiveViewEnabled();
      if (!enabled) {
        const disabled: LiveActivityResult = {
          ok: false,
          id: input.id,
          channel: 'liveViewKit',
          sequence: sequence,
          fallbackReason: 'LiveView switch disabled by user or system'
        };
        return disabled;
      }

      const clickAction = await this.buildClickWantAgent(numericId, input.id);
      if (clickAction === undefined) {
        const noAgent: LiveActivityResult = {
          ok: false,
          id: input.id,
          channel: 'liveViewKit',
          sequence: sequence,
          fallbackReason: 'Unable to construct click WantAgent'
        };
        return noAgent;
      }

      const clampedProgress = this.clampProgress(input.progress);
      const statusBadge = input.statusText && input.statusText.length > 0
        ? input.statusText
        : clampedProgress.toString() + '%';
      const contentText = input.subtitle.length > 0
        ? input.subtitle
        : '任务执行中 · ' + statusBadge;

      const primaryContent: Array<liveViewManager.RichText> = [
        {
          text: contentText
        }
      ];
      const extensionData: liveViewManager.ExtensionData = {
        type: liveViewManager.ExtensionType.EXTENSION_TYPE_COMMON_TEXT,
        text: statusBadge
      };
      const layoutData: liveViewManager.LayoutData = {
        layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_DEFAULT
      };
      const primaryData: liveViewManager.PrimaryData = {
        title: input.title.length > 0 ? input.title : '无极开物任务',
        content: primaryContent,
        keepTime: 15,
        clickAction: clickAction,
        extensionData: extensionData,
        layoutData: layoutData
      };
      const liveView: liveViewManager.LiveView = {
        id: numericId,
        event: 'PROGRESS',
        sequence: sequence,
        isMute: !isCreate,
        liveViewData: {
          primary: primaryData
        }
      };

      if (isCreate) {
        await liveViewManager.startLiveView(liveView);
      } else {
        await liveViewManager.updateLiveView(liveView);
      }

      const success: LiveActivityResult = {
        ok: true,
        id: input.id,
        channel: 'liveViewKit',
        sequence: sequence
      };
      return success;
    } catch (e) {
      const err = e as BusinessError;
      hilog.info(DOMAIN, TAG, 'LiveViewKit fallback to progress notification (code=%{public}d): %{public}s',
        err.code ?? -1, err.message ?? '');
      const failed: LiveActivityResult = {
        ok: false,
        id: input.id,
        channel: 'liveViewKit',
        sequence: sequence,
        fallbackReason: 'LiveViewKit code=' + String(err.code ?? -1) + ' ' + (err.message ?? '')
      };
      return failed;
    }
  }

  private async tryStopLiveView(numericId: number, sequence: number, input: LiveActivityInput): Promise<void> {
    try {
      const clickAction = await this.buildClickWantAgent(numericId, input.id);
      const liveView: liveViewManager.LiveView = {
        id: numericId,
        event: 'PROGRESS',
        sequence: sequence,
        isMute: true,
        liveViewData: {
          primary: {
            title: input.title.length > 0 ? input.title : '任务已完成',
            content: [
              {
                text: input.subtitle.length > 0 ? input.subtitle : '点击查看最新执行结果'
              }
            ],
            keepTime: 0,
            clickAction: clickAction,
            layoutData: {
              layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_DEFAULT
            }
          }
        }
      };
      await liveViewManager.stopLiveView(liveView);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'stopLiveView failed: %{public}s', JSON.stringify(e));
    }
  }

  private async publishProgressNotification(
    context: common.UIAbilityContext | null,
    numericId: number,
    input: LiveActivityInput,
    finished: boolean
  ): Promise<void> {
    if (context !== null) {
      try {
        const enabled = await notificationManager.isNotificationEnabled();
        if (!enabled) {
          await notificationManager.requestEnableNotification(context);
        }
      } catch (permErr) {
        hilog.debug(DOMAIN, TAG, 'Notification permission check ignored');
      }
    }

    const percent = finished ? 100 : this.clampProgress(input.progress);
    const clickAction = await this.buildClickWantAgent(numericId, input.id);

    let supportsTemplate = false;
    try {
      supportsTemplate = await notificationManager.isSupportTemplate('downloadTemplate');
    } catch (e) {
      supportsTemplate = false;
    }

    try {
      const templateData: Record<string, Object> = {
        'title': input.title.length > 0 ? input.title : '无极开物任务',
        'fileName': input.subtitle.length > 0 ? input.subtitle : '正在执行…',
        'progressValue': percent,
        'progressMaxValue': 100
      };

      const request: notificationManager.NotificationRequest = {
        id: numericId,
        isOngoing: !finished,
        isUnremovable: !finished,
        notificationSlotType: notificationManager.SlotType.SERVICE_INFORMATION,
        wantAgent: clickAction,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: input.title.length > 0 ? input.title : '无极开物任务',
            text: (input.subtitle.length > 0 ? input.subtitle : '执行中') + ' (' + percent.toString() + '%)',
            additionalText: input.statusText ?? ''
          }
        },
        template: supportsTemplate
          ? {
            name: 'downloadTemplate',
            data: templateData
          }
          : undefined
      };
      await notificationManager.publish(request);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'publishProgressNotification failed: %{public}s', JSON.stringify(e));
    }
  }

  private async cancelOrFinishNotification(
    context: common.UIAbilityContext | null,
    numericId: number,
    input: LiveActivityInput
  ): Promise<void> {
    if (input.title.length > 0 || input.subtitle.length > 0) {
      await this.publishProgressNotification(context, numericId, input, true);
      setTimeout(() => {
        notificationManager.cancel(numericId).catch(() => {});
      }, 4500);
      return;
    }
    try {
      await notificationManager.cancel(numericId);
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'Cancel progress notification ignored');
    }
  }

  private async buildClickWantAgent(requestCode: number, activityId: string): Promise<WantAgent | undefined> {
    try {
      const parameters: Record<string, Object> = {
        'kaiwuLiveActivityId': activityId
      };
      const info: wantAgent.WantAgentInfo = {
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
      return await wantAgent.getWantAgent(info);
    } catch (e) {
      return undefined;
    }
  }

  private clampProgress(value: number): number {
    if (!Number.isFinite(value)) {
      return 0;
    }
    if (value <= 1 && value > 0) {
      return Math.round(value * 100);
    }
    if (value < 0) {
      return 0;
    }
    if (value > 100) {
      return 100;
    }
    return Math.round(value);
  }
}
