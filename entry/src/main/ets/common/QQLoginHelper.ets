// QQ 互联登录助手（移植自 video-LTSC，星河排班专用 App ID）
import { IQQOpenApi, OpenApiConfig, QQOpenApiFactory, AuthReqOptions } from '@tencent/qq-open-sdk/Index'
import { Want } from '@kit.AbilityKit'

const QQ_APP_ID: number = 1906571199

export class QQLoginHelper {
  private static api: IQQOpenApi | null = null

  static init(): void {
    if (QQLoginHelper.api === null) {
      const config: OpenApiConfig = new OpenApiConfig()
      config.forceEnableWeb = false
      QQLoginHelper.api = QQOpenApiFactory.createApi(QQ_APP_ID, config)
    }
  }

  static getApi(): IQQOpenApi | null {
    return QQLoginHelper.api
  }

  static getAppId(): number {
    return QQ_APP_ID
  }

  static handleResult(want: Want): void {
    if (QQLoginHelper.api !== null) {
      QQLoginHelper.api.handleResult(want)
    }
  }

  static buildAuthOptions(): AuthReqOptions {
    const options: AuthReqOptions = new AuthReqOptions()
    options.scope = 'all'
    options.forceWebLogin = false
    options.useQrCode = false
    options.networkTimeout = 0
    return options
  }
}
