// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { userAuth } from '@kit.UserAuthenticationKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'KaiwuBiometric';

export interface BiometricAuthResult {
  authenticated: boolean;
  cancelled: boolean;
  resultCode: number;
  authType: string;
  message: string;
}

export class BiometricService {
  async authenticate(reason: string, allowPinFallback: boolean = true): Promise<BiometricAuthResult> {
    const authTypes = this.resolveAvailableAuthTypes(allowPinFallback);
    if (authTypes.length === 0) {
      const unavailable: BiometricAuthResult = {
        authenticated: false,
        cancelled: false,
        resultCode: userAuth.UserAuthResultCode.NOT_ENROLLED,
        authType: 'none',
        message: '当前设备未启用生物识别或锁屏认证'
      };
      return unavailable;
    }

    const challenge = this.generateChallengeBytes();
    const authParam: userAuth.AuthParam = {
      challenge: challenge,
      authType: authTypes,
      authTrustLevel: userAuth.AuthTrustLevel.ATL3
    };
    const widgetParam: userAuth.WidgetParam = {
      title: reason.length > 0 ? reason : '验证身份以继续开物敏感操作'
    };

    return await new Promise<BiometricAuthResult>((resolve: (value: BiometricAuthResult) => void) => {
      let settled = false;
      try {
        const authInstance = userAuth.getUserAuthInstance(authParam, widgetParam);
        authInstance.on('result', {
          onResult: (result: userAuth.UserAuthResult): void => {
            if (settled) {
              return;
            }
            settled = true;
            try {
              authInstance.off('result');
            } catch (offErr) {
              hilog.debug(DOMAIN, TAG, 'authInstance.off ignored');
            }

            const code = result.result;
            const success = code === userAuth.UserAuthResultCode.SUCCESS;
            const cancelled = code === userAuth.UserAuthResultCode.CANCELED
              || code === userAuth.UserAuthResultCode.CANCELED_FROM_WIDGET;
            const payload: BiometricAuthResult = {
              authenticated: success,
              cancelled: cancelled,
              resultCode: code,
              authType: this.describePrimaryAuthType(authTypes),
              message: success ? '身份验证通过' : (cancelled ? '用户已取消验证' : '身份验证未通过 (' + code.toString() + ')')
            };
            resolve(payload);
          }
        });
        authInstance.start();
      } catch (e) {
        if (settled) {
          return;
        }
        settled = true;
        const err = e as BusinessError;
        hilog.warn(DOMAIN, TAG, 'UserAuth failed: code=%{public}d, msg=%{public}s',
          err.code ?? -1, err.message ?? '');
        const failed: BiometricAuthResult = {
          authenticated: false,
          cancelled: false,
          resultCode: err.code ?? -1,
          authType: 'none',
          message: err.message ?? '生物识别服务调用失败'
        };
        resolve(failed);
      }
    });
  }

  private resolveAvailableAuthTypes(allowPinFallback: boolean): Array<userAuth.UserAuthType> {
    const candidates: Array<userAuth.UserAuthType> = [
      userAuth.UserAuthType.FACE,
      userAuth.UserAuthType.FINGERPRINT
    ];
    if (allowPinFallback) {
      candidates.push(userAuth.UserAuthType.PIN);
    }

    const available: Array<userAuth.UserAuthType> = [];
    for (let i = 0; i < candidates.length; i++) {
      const candidate = candidates[i];
      try {
        userAuth.getAvailableStatus(candidate, userAuth.AuthTrustLevel.ATL3);
        available.push(candidate);
      } catch (e) {
        hilog.debug(DOMAIN, TAG, 'AuthType %{public}d not available on this device', candidate);
      }
    }
    return available;
  }

  private describePrimaryAuthType(types: Array<userAuth.UserAuthType>): string {
    if (types.length === 0) {
      return 'none';
    }
    if (types[0] === userAuth.UserAuthType.FACE) {
      return 'face';
    }
    if (types[0] === userAuth.UserAuthType.FINGERPRINT) {
      return 'fingerprint';
    }
    return 'pin';
  }

  private generateChallengeBytes(): Uint8Array {
    try {
      const rand = cryptoFramework.createRandom();
      const blob = rand.generateRandomSync(16);
      if (blob && blob.data && blob.data.byteLength > 0) {
        return blob.data;
      }
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'cryptoFramework random fallback triggered');
    }

    const fallback = new Uint8Array(16);
    const seed = Date.now();
    for (let i = 0; i < 16; i++) {
      fallback[i] = ((seed >>> (i % 8)) ^ Math.floor(Math.random() * 256)) & 0xff;
    }
    return fallback;
  }
}
