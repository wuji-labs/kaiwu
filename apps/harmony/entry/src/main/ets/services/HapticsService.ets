// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { vibrator } from '@kit.SensorServiceKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'KaiwuHaptics';

export interface HapticResult {
  triggered: boolean;
  mode: string;
  fallbackUsed: boolean;
}

export class HapticsService {
  async impact(style: string): Promise<HapticResult> {
    let effectId = 'haptic.effect.soft';
    let duration = 18;
    let intensity = 70;

    if (style === 'heavy' || style === 'rigid') {
      effectId = 'haptic.effect.hard';
      duration = 35;
      intensity = 100;
    } else if (style === 'medium') {
      effectId = 'haptic.effect.sharp';
      duration = 25;
      intensity = 85;
    } else if (style === 'light' || style === 'soft') {
      effectId = 'haptic.effect.soft';
      duration = 14;
      intensity = 60;
    }

    return await this.triggerPresetOrTime(effectId, intensity, duration, 'impact:' + style);
  }

  async notification(type: string): Promise<HapticResult> {
    if (type === 'error') {
      const first = await this.triggerPresetOrTime('haptic.effect.hard', 100, 32, 'notification:error');
      await this.sleep(60);
      await this.triggerPresetOrTime('haptic.effect.hard', 100, 32, 'notification:error');
      return first;
    }
    if (type === 'warning') {
      return await this.triggerPresetOrTime('haptic.effect.sharp', 90, 28, 'notification:warning');
    }
    return await this.triggerPresetOrTime('haptic.effect.soft', 80, 20, 'notification:success');
  }

  async selection(): Promise<HapticResult> {
    return await this.triggerPresetOrTime('haptic.clock.timer', 55, 10, 'selection');
  }

  private async triggerPresetOrTime(
    effectId: string,
    intensity: number,
    fallbackDurationMs: number,
    modeLabel: string
  ): Promise<HapticResult> {
    const presetEffect: vibrator.VibratePreset = {
      type: 'preset',
      effectId: effectId,
      count: 1,
      intensity: intensity
    };
    const attr: vibrator.VibrateAttribute = {
      id: 0,
      usage: 'touch'
    };

    try {
      await vibrator.startVibration(presetEffect, attr);
      const okResult: HapticResult = {
        triggered: true,
        mode: modeLabel,
        fallbackUsed: false
      };
      return okResult;
    } catch (presetErr) {
      const err = presetErr as BusinessError;
      hilog.debug(DOMAIN, TAG, 'Preset vibration unavailable (%{public}d), falling back to timed vibration',
        err.code ?? -1);
    }

    try {
      const timeEffect: vibrator.VibrateTime = {
        type: 'time',
        duration: fallbackDurationMs
      };
      await vibrator.startVibration(timeEffect, attr);
      const fallbackResult: HapticResult = {
        triggered: true,
        mode: modeLabel,
        fallbackUsed: true
      };
      return fallbackResult;
    } catch (timeErr) {
      const err = timeErr as BusinessError;
      hilog.warn(DOMAIN, TAG, 'Timed vibration failed: code=%{public}d, msg=%{public}s',
        err.code ?? -1, err.message ?? '');
      const failResult: HapticResult = {
        triggered: false,
        mode: modeLabel,
        fallbackUsed: true
      };
      return failResult;
    }
  }

  private sleep(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }
}
