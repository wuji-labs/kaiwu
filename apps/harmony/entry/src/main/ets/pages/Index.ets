import webview from '@ohos.web.webview';
import promptAction from '@ohos.promptAction';
import hilog from '@ohos.hilog';
import connection from '@ohos.net.connection';

const DOMAIN = 0x0000;
const TAG = 'KaiwuIndexPage';

// 暴露给 Web 层的原生桥接对象
class KaiwuNativeBridge {
  getPlatform(): string {
    return 'harmonyos';
  }

  getApiVersion(): number {
    return 26; // OpenHarmony 7.0
  }

  showToast(message: string): void {
    promptAction.showToast({
      message: message,
      duration: 2000
    });
  }

  log(level: string, message: string): void {
    hilog.info(DOMAIN, TAG, '[WebBridge %{public}s] %{public}s', level, message);
  }
}

@Entry
@Component
struct Index {
  @StorageProp('topSafeHeight') topSafeHeight: number = 0;
  @StorageProp('bottomSafeHeight') bottomSafeHeight: number = 0;

  private webController: webview.WebviewController = new webview.WebviewController();
  private nativeBridge: KaiwuNativeBridge = new KaiwuNativeBridge();

  @State private pageUrl: string = 'https://kaiwu.wujilabs.cn';
  @State private isLoading: boolean = true;
  @State private loadProgress: number = 0;
  @State private hasError: boolean = false;
  @State private errorMessage: string = '';
  @State private splashOpacity: number = 1.0;

  aboutToAppear(): void {
    try {
      webview.WebviewController.setWebDebuggingAccess(false);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'setWebDebuggingAccess ignored: %{public}s', JSON.stringify(e));
    }
  }

  // 拦截系统返回键/手势：优先后退网页历史，而非直接退出应用
  onBackPress(): boolean {
    if (this.webController.accessBackward()) {
      this.webController.backward();
      return true;
    }
    return false;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 1. 核心 Web 容器
      Web({ src: this.pageUrl, controller: this.webController })
        .width('100%')
        .height('100%')
        .domStorageAccess(true)
        .fileAccess(true)
        .imageAccess(true)
        .onlineImageAccess(true)
        .javaScriptAccess(true)
        .mixedMode(MixedMode.All)
        .cacheMode(CacheMode.Default)
        .zoomAccess(false)
        .geolocationAccess(true)
        .databaseAccess(true)
        .backgroundColor('#F5F5F5')
        .javaScriptProxy({
          object: this.nativeBridge,
          name: 'KaiwuNative',
          methodList: ['getPlatform', 'getApiVersion', 'showToast', 'log'],
          controller: this.webController
        })
        .onProgressChange((event) => {
          if (event) {
            this.loadProgress = event.newProgress;
            if (event.newProgress >= 100) {
              this.hideSplash();
            }
          }
        })
        .onPageBegin(() => {
          hilog.info(DOMAIN, TAG, 'Web page begin loading');
        })
        .onPageEnd(() => {
          hilog.info(DOMAIN, TAG, 'Web page finished loading');
          this.hideSplash();
        })
        .onErrorReceive((event) => {
          if (event) {
            const errCode = event.error.getErrorCode();
            const errInfo = event.error.getErrorInfo();
            hilog.error(DOMAIN, TAG, 'Web load error: code=%{public}d, info=%{public}s', errCode, errInfo);
            // 忽略非关键子资源加载错误
            if (event.request.isMainFrame()) {
              this.hasError = true;
              this.errorMessage = `连接失败 (${errCode}): ${errInfo}`;
            }
          }
        })
        .onHttpErrorReceive((event) => {
          if (event && event.request.isMainFrame()) {
            const status = event.response.getResponseCode();
            hilog.warn(DOMAIN, TAG, 'HTTP error status: %{public}d', status);
            if (status >= 500) {
              this.hasError = true;
              this.errorMessage = `中继服务异常 (HTTP ${status})`;
            }
          }
        })

      // 2. 原生启动屏 / 骨架遮罩（彻底杜绝白屏现象）
      if (this.isLoading && !this.hasError) {
        Column() {
          Blank().height(this.topSafeHeight)

          Column({ space: 24 }) {
            // 开物标志与标题
            Image($r('app.media.splash'))
              .width(96)
              .height(96)
              .objectFit(ImageFit.Contain)

            Text('无极开物')
              .fontSize(28)
              .fontWeight(FontWeight.Bold)
              .fontColor('#131111')
              .letterSpacing(2)

            Text('AI 原生协作终端')
              .fontSize(14)
              .fontColor('#666666')
              .letterSpacing(1)

            // 优雅加载圈
            LoadingProgress()
              .color('#131111')
              .width(36)
              .height(36)
              .margin({ top: 32 })

            if (this.loadProgress > 0) {
              Text(`正在同步状态… ${this.loadProgress}%`)
                .fontSize(12)
                .fontColor('#999999')
            }
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)

          Text('HarmonyOS NEXT · 乾元無極')
            .fontSize(11)
            .fontColor('#BBBBBB')
            .margin({ bottom: this.bottomSafeHeight + 20 })
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#F5F5F5')
        .opacity(this.splashOpacity)
        .animation({ duration: 300, curve: Curve.EaseOut })
      }

      // 3. 网络故障优雅重试屏
      if (this.hasError) {
        Column({ space: 18 }) {
          Blank().height(this.topSafeHeight)

          Column({ space: 16 }) {
            Text('⚠️')
              .fontSize(48)

            Text('无法连接到开物服务')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor('#131111')

            Text(this.errorMessage || '请检查移动网络连接或中继服务状态')
              .fontSize(13)
              .fontColor('#888888')
              .textAlign(TextAlign.Center)
              .padding({ left: 32, right: 32 })

            Button('重新连接')
              .fontSize(15)
              .fontColor('#F5F5F5')
              .backgroundColor('#131111')
              .height(44)
              .width(160)
              .borderRadius(22)
              .margin({ top: 20 })
              .onClick(() => {
                this.hasError = false;
                this.isLoading = true;
                this.splashOpacity = 1.0;
                this.loadProgress = 0;
                this.webController.loadUrl(this.pageUrl);
              })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)

          Blank().height(this.bottomSafeHeight + 40)
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#F5F5F5')
      }
    }
    .width('100%')
    .height('100%')
  }

  private hideSplash(): void {
    if (!this.isLoading) return;
    animateTo({ duration: 300, curve: Curve.EaseOut }, () => {
      this.splashOpacity = 0.0;
    });
    setTimeout(() => {
      this.isLoading = false;
    }, 320);
  }
}
