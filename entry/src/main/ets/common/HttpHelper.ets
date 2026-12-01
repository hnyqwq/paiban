// 网络请求助手（移植自星河通行证登录体系）
import { http } from '@kit.NetworkKit'
import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'

const API_BASE_URL: string = 'https://user.hnyqwq.cn/api/auth'
const PREFS_NAME: string = 'auth_state'
const KEY_TOKEN: string = 'loginToken'

export class HttpResponse {
  code: number = 0
  message: string = ''
  data: Object | undefined = undefined

  static create(code: number, message: string): HttpResponse {
    const r: HttpResponse = new HttpResponse()
    r.code = code
    r.message = message
    return r
  }
}

export class HttpHelper {
  static onAuthExpired: (() => void) | null = null

  private static getContext(): common.UIAbilityContext | undefined {
    return AppStorage.get<common.UIAbilityContext>('context')
  }

  private static handleResponse(response: http.HttpResponse, withAuth: boolean): HttpResponse {
    if (response.responseCode === 200 || response.responseCode === 201) {
      const result: Object = response.result
      if (typeof result === 'object' && result !== null) {
        const record: Record<string, Object> = result as Record<string, Object>
        const resp: HttpResponse = new HttpResponse()
        const codeVal: Object | undefined = record['code']
        if (typeof codeVal === 'number') {
          resp.code = codeVal as number
        } else {
          resp.code = response.responseCode
        }
        const msgVal: Object | undefined = record['message']
        resp.message = (typeof msgVal === 'string' ? msgVal as string : '')
        resp.data = record['data']
        return resp
      }
      return HttpResponse.create(500, '请求失败')
    }
    if (response.responseCode === 401 && withAuth) {
      // 仅携带登录态的请求才把 401 视为登录过期；登录/注册等匿名接口的 401 按服务端原文返回
      HttpHelper.clearToken()
      if (HttpHelper.onAuthExpired !== null) {
        HttpHelper.onAuthExpired()
      }
      return HttpResponse.create(401, '登录已过期，请重新登录')
    }
    const errResult: Object = response.result
    if (typeof errResult === 'object' && errResult !== null) {
      const record: Record<string, Object> = errResult as Record<string, Object>
      const resp: HttpResponse = new HttpResponse()
      const codeVal: Object | undefined = record['code']
      resp.code = (typeof codeVal === 'number' ? codeVal as number : response.responseCode)
      const msgVal: Object | undefined = record['message']
      resp.message = (typeof msgVal === 'string' ? msgVal as string : '请求失败')
      return resp
    }
    return HttpResponse.create(response.responseCode, '请求失败')
  }

  static request(method: http.RequestMethod, path: string,
    body?: Record<string, Object>, withAuth: boolean = true): Promise<HttpResponse> {
    const url: string = API_BASE_URL + path
    const header: Record<string, string> = {
      'Content-Type': 'application/json',
    }
    // 登录/注册等匿名接口不携带本地 token：过期 token 会让服务端直接拒绝登录请求
    if (withAuth) {
      const token: string = HttpHelper.getToken()
      if (token.length > 0) {
        header['Authorization'] = 'Bearer ' + token
      }
    }
    const options: http.HttpRequestOptions = {
      method: method,
      header: header,
      expectDataType: http.HttpDataType.OBJECT,
      connectTimeout: 15000,
      readTimeout: 15000,
    }
    if (body !== undefined) {
      options.extraData = body
    }
    const request = http.createHttp()
    return request.request(url, options).then((response: http.HttpResponse) => {
      return HttpHelper.handleResponse(response, withAuth)
    }).catch((e: Error) => {
      return HttpResponse.create(500, '网络错误: ' + e.message)
    }).finally(() => {
      request.destroy()
    })
  }

  static upload(path: string, data: ArrayBuffer, contentType: string): Promise<HttpResponse> {
    const url: string = API_BASE_URL + path
    const header: Record<string, string> = {
      'Content-Type': contentType,
    }
    const token: string = HttpHelper.getToken()
    if (token.length > 0) {
      header['Authorization'] = 'Bearer ' + token
    }
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.POST,
      header: header,
      expectDataType: http.HttpDataType.OBJECT,
      connectTimeout: 30000,
      readTimeout: 60000,
      extraData: data,
    }
    const request = http.createHttp()
    return request.request(url, options).then((response: http.HttpResponse) => {
      return HttpHelper.handleResponse(response, true)
    }).catch((e: Error) => {
      return HttpResponse.create(500, '网络错误: ' + e.message)
    }).finally(() => {
      request.destroy()
    })
  }

  static get(path: string): Promise<HttpResponse> {
    return HttpHelper.request(http.RequestMethod.GET, path)
  }

  static post(path: string, body: Record<string, Object>, withAuth: boolean = true): Promise<HttpResponse> {
    return HttpHelper.request(http.RequestMethod.POST, path, body, withAuth)
  }

  static put(path: string, body: Record<string, Object>): Promise<HttpResponse> {
    return HttpHelper.request(http.RequestMethod.PUT, path, body)
  }

  static getToken(): string {
    try {
      const context = HttpHelper.getContext()
      if (context === undefined) return ''
      const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: PREFS_NAME })
      return store.getSync(KEY_TOKEN, '') as string
    } catch (e) {
      return ''
    }
  }

  static saveToken(token: string): void {
    try {
      const context = HttpHelper.getContext()
      if (context === undefined) return
      const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: PREFS_NAME })
      store.putSync(KEY_TOKEN, token)
      store.flush()
    } catch (e) {
      console.error('saveToken error: ' + (e as Error).message)
    }
  }

  static clearToken(): void {
    try {
      const context = HttpHelper.getContext()
      if (context === undefined) return
      const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: PREFS_NAME })
      store.deleteSync(KEY_TOKEN)
      store.flush()
    } catch (e) {
      console.error('clearToken error: ' + (e as Error).message)
    }
  }
}
