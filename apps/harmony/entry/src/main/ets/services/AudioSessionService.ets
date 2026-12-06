// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'KaiwuAudioSession';

export interface AudioSessionConfig {
  active: boolean;
  concurrencyMode: string;
  preferBluetooth: boolean;
  preferSpeaker: boolean;
}

export interface AudioRouteInfo {
  active: boolean;
  concurrencyMode: string;
  bluetoothConnected: boolean;
  wiredHeadsetConnected: boolean;
  outputDevices: Array<string>;
}

export class AudioSessionService {
  private audioManager: audio.AudioManager | null = null;
  private sessionManager: audio.AudioSessionManager | null = null;
  private routingManager: audio.AudioRoutingManager | null = null;
  private listenersAttached: boolean = false;
  private onRouteChangedCallback: ((info: AudioRouteInfo) => void) | null = null;
  private lastMode: string = 'duck';

  setRouteChangeListener(callback: (info: AudioRouteInfo) => void): void {
    this.onRouteChangedCallback = callback;
  }

  async configure(config: AudioSessionConfig): Promise<AudioRouteInfo> {
    this.ensureManagers();
    this.lastMode = config.concurrencyMode;

    if (this.sessionManager !== null) {
      try {
        if (config.active) {
          const strategy: audio.AudioSessionStrategy = {
            concurrencyMode: this.mapConcurrencyMode(config.concurrencyMode)
          };
          await this.sessionManager.activateAudioSession(strategy);
        } else if (this.sessionManager.isAudioSessionActivated()) {
          await this.sessionManager.deactivateAudioSession();
        }
      } catch (e) {
        const err = e as BusinessError;
        hilog.warn(DOMAIN, TAG, 'AudioSession configure warning: code=%{public}d, msg=%{public}s',
          err.code ?? -1, err.message ?? '');
      }
    }

    const routeInfo = this.inspectRoute();
    if (this.routingManager !== null && config.active && !routeInfo.bluetoothConnected && !routeInfo.wiredHeadsetConnected) {
      try {
        await this.routingManager.setCommunicationDevice(
          audio.CommunicationDeviceType.SPEAKER,
          config.preferSpeaker
        );
      } catch (e) {
        hilog.debug(DOMAIN, TAG, 'setCommunicationDevice ignored: %{public}s', JSON.stringify(e));
      }
    }

    return this.inspectRoute();
  }

  inspectRoute(): AudioRouteInfo {
    this.ensureManagers();
    let bluetoothConnected = false;
    let wiredHeadsetConnected = false;
    const outputNames: Array<string> = [];

    if (this.routingManager !== null) {
      try {
        const devices = this.routingManager.getDevicesSync(audio.DeviceFlag.OUTPUT_DEVICES_FLAG);
        for (let i = 0; i < devices.length; i++) {
          const dev = devices[i];
          const label = this.describeDeviceType(dev.deviceType);
          outputNames.push(label);
          if (
            dev.deviceType === audio.DeviceType.BLUETOOTH_A2DP ||
            dev.deviceType === audio.DeviceType.BLUETOOTH_SCO
          ) {
            bluetoothConnected = true;
          } else if (
            dev.deviceType === audio.DeviceType.WIRED_HEADSET ||
            dev.deviceType === audio.DeviceType.WIRED_HEADPHONES ||
            dev.deviceType === audio.DeviceType.USB_HEADSET
          ) {
            wiredHeadsetConnected = true;
          }
        }
      } catch (e) {
        hilog.debug(DOMAIN, TAG, 'Inspect audio output devices failed: %{public}s', JSON.stringify(e));
      }
    }

    let isActive = false;
    if (this.sessionManager !== null) {
      try {
        isActive = this.sessionManager.isAudioSessionActivated();
      } catch (e) {
        isActive = false;
      }
    }

    const info: AudioRouteInfo = {
      active: isActive,
      concurrencyMode: this.lastMode,
      bluetoothConnected: bluetoothConnected,
      wiredHeadsetConnected: wiredHeadsetConnected,
      outputDevices: outputNames
    };
    return info;
  }

  dispose(): void {
    if (this.sessionManager !== null) {
      try {
        this.sessionManager.off('audioSessionDeactivated');
      } catch (e) {
        hilog.debug(DOMAIN, TAG, 'Remove audioSessionDeactivated listener ignored');
      }
    }
    if (this.routingManager !== null) {
      try {
        this.routingManager.off('deviceChange');
      } catch (e) {
        hilog.debug(DOMAIN, TAG, 'Remove deviceChange listener ignored');
      }
    }
    this.listenersAttached = false;
  }

  private ensureManagers(): void {
    if (this.audioManager === null) {
      try {
        this.audioManager = audio.getAudioManager();
        this.sessionManager = this.audioManager.getSessionManager();
        this.routingManager = this.audioManager.getRoutingManager();
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'Initialize AudioManager failed: %{public}s', JSON.stringify(e));
      }
    }

    if (!this.listenersAttached && this.sessionManager !== null && this.routingManager !== null) {
      this.listenersAttached = true;
      try {
        this.sessionManager.on('audioSessionDeactivated', (event: audio.AudioSessionDeactivatedEvent) => {
          hilog.info(DOMAIN, TAG, 'AudioSession deactivated, reason=%{public}d', event.reason);
          if (this.onRouteChangedCallback !== null) {
            this.onRouteChangedCallback(this.inspectRoute());
          }
        });
        this.routingManager.on('deviceChange', audio.DeviceFlag.OUTPUT_DEVICES_FLAG, () => {
          if (this.onRouteChangedCallback !== null) {
            this.onRouteChangedCallback(this.inspectRoute());
          }
        });
      } catch (e) {
        hilog.debug(DOMAIN, TAG, 'Attach audio listeners ignored: %{public}s', JSON.stringify(e));
      }
    }
  }

  private mapConcurrencyMode(mode: string): audio.AudioConcurrencyMode {
    if (mode === 'mix') {
      return audio.AudioConcurrencyMode.CONCURRENCY_MIX_WITH_OTHERS;
    }
    if (mode === 'pause' || mode === 'exclusive') {
      return audio.AudioConcurrencyMode.CONCURRENCY_PAUSE_OTHERS;
    }
    if (mode === 'duck') {
      return audio.AudioConcurrencyMode.CONCURRENCY_DUCK_OTHERS;
    }
    return audio.AudioConcurrencyMode.CONCURRENCY_DEFAULT;
  }

  private describeDeviceType(devType: audio.DeviceType): string {
    if (devType === audio.DeviceType.BLUETOOTH_A2DP) {
      return 'bluetooth_a2dp';
    }
    if (devType === audio.DeviceType.BLUETOOTH_SCO) {
      return 'bluetooth_sco';
    }
    if (devType === audio.DeviceType.WIRED_HEADSET || devType === audio.DeviceType.WIRED_HEADPHONES) {
      return 'wired_headset';
    }
    if (devType === audio.DeviceType.USB_HEADSET) {
      return 'usb_headset';
    }
    if (devType === audio.DeviceType.EARPIECE) {
      return 'earpiece';
    }
    if (devType === audio.DeviceType.SPEAKER) {
      return 'speaker';
    }
    return 'device_' + String(devType);
  }
}
