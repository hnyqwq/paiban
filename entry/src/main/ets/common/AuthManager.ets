// 星河通行证认证管理（移植自 video-LTSC，应用标识为 paiban）
import { HttpHelper, HttpResponse } from './HttpHelper'
import { UserProfile } from '../model/UserProfile'
import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { deviceInfo } from '@kit.BasicServicesKit'
import { fileIo } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'

const PREFS_NAME: string = 'auth_state'
const KEY_USER_PROFILE: string = 'user_profile'

export const APP_ID: string = 'paiban'

export class AuthManager {
  private static extractToken(data: Object | undefined): string {
    if (data === undefined) return ''
    const record: Record<string, Object> = data as Record<string, Object>
    const tokenVal: Object | undefined = record['token']
    if (typeof tokenVal === 'string') {
      return tokenVal as string
    }
    return ''
  }

  private static extractUserRecord(data: Object): Record<string, Object> {
    const record: Record<string, Object> = data as Record<string, Object>
    const userObj: Object | undefined = record['user']
    if (userObj !== undefined && typeof userObj === 'object') {
      return userObj as Record<string, Object>
    }
    return record
  }

  static async login(username: string, password: string): Promise<HttpResponse> {
    const result: HttpResponse = await HttpHelper.post('/login', { 'username': username, 'password': password }, false)
    if (result.code === 200 || result.code === 211) {
      const token: string = AuthManager.extractToken(result.data)
      if (token.length > 0) {
        HttpHelper.saveToken(token)
      }
      if (result.data !== undefined) {
        AuthManager.saveUserProfile(result.data)
      }
    }
    return result
  }

  static async loginSms(phone: string, code: string): Promise<HttpResponse> {
    const result: HttpResponse = await HttpHelper.post('/login-sms', { 'phone': phone, 'code': code }, false)
    if (result.code === 200 || result.code === 211) {
      const token: string = AuthManager.extractToken(result.data)
      if (token.length > 0) {
        HttpHelper.saveToken(token)
      }
      if (result.data !== undefined) {
        AuthManager.saveUserProfile(result.data)
      }
    }
    return result
  }

  static async loginEmail(email: string, code: string): Promise<HttpResponse> {
    const result: HttpResponse = await HttpHelper.post('/login-email', { 'email': email, 'code': code }, false)
    if (result.code === 200 || result.code === 211) {
      const token: string = AuthManager.extractToken(result.data)
      if (token.length > 0) {
        HttpHelper.saveToken(token)
      }
      if (result.data !== undefined) {
        AuthManager.saveUserProfile(result.data)
      }
    }
    return result
  }

  static async huaweiPhoneLogin(authorizationCode: string, openID: string,
    unionID: string, nickName: string, avatarUri: string): Promise<HttpResponse> {
    const result: HttpResponse = await HttpHelper.post('/huawei-phone-login', {
      'authorizationCode': authorizationCode,
      'openID': openID,
      'unionID': unionID,
      'nickName': nickName,
      'avatarUri': avatarUri,
    }, false)
    if (result.code === 200 || result.code === 211) {
      const token: string = AuthManager.extractToken(result.data)
      if (token.length > 0) {
        HttpHelper.saveToken(token)
      }
      if (result.data !== undefined) {
        AuthManager.saveUserProfile(result.data)
      }
    }
    return result
  }

  static async huaweiBindPhone(phone: string, code: string, bindToken: string,
    unionID: string, openID: string, nickName: string, avatarUri: string): Promise<HttpResponse> {
    const result: HttpResponse = await HttpHelper.post('/huawei-bind-phone', {
      'phone': phone,
      'code': code,
      'bindToken': bindToken,
      'unionID': unionID,
      'openID': openID,
      'nickName': nickName,
      'avatarUri': avatarUri,
    })
    if (result.code === 200) {
      const token: string = AuthManager.extractToken(result.data)
      if (token.length > 0) {
        HttpHelper.saveToken(token)
      }
      if (result.data !== undefined) {
        AuthManager.saveUserProfile(result.data)
      }
    }
    return result
  }

  static async qqLogin(authCode: string, appId: number): Promise<HttpResponse> {
    const result: HttpResponse = await HttpHelper.post('/qq-app-login', {
      'authCode': authCode,
      'appId': appId.toString(),
    }, false)
    if (result.code === 200) {
      const token: string = AuthManager.extractToken(result.data)
      if (token.length > 0) {
        HttpHelper.saveToken(token)
      }
      if (result.data !== undefined) {
        AuthManager.saveUserProfile(result.data)
      }
    }
    return result
  }

  static async bindPhone(phone: string, code: string, bindToken: string): Promise<HttpResponse> {
    const result: HttpResponse = await HttpHelper.post('/bind-phone', {
      'phone': phone,
      'code': code,
      'token': bindToken,
    })
    if (result.code === 200) {
      const token: string = AuthManager.extractToken(result.data)
      if (token.length > 0) {
        HttpHelper.saveToken(token)
      }
      if (result.data !== undefined) {
        AuthManager.saveUserProfile(result.data)
      }
    }
    return result
  }

  static async register(username: string, password: string, phone: string, code: string,
    email?: string, emailCode?: string): Promise<HttpResponse> {
    const body: Record<string, string> = {
      'username': username,
      'password': password,
      'phone': phone,
      'code': code,
    }
    if (email !== undefined && email.length > 0) {
      body['email'] = email
    }
    if (emailCode !== undefined && emailCode.length > 0) {
      body['emailCode'] = emailCode
    }
    const result: HttpResponse = await HttpHelper.post('/register', body as Record<string, Object>, false)
    if (result.code === 200) {
      const token: string = AuthManager.extractToken(result.data)
      if (token.length > 0) {
        HttpHelper.saveToken(token)
      }
      if (result.data !== undefined) {
        AuthManager.saveUserProfile(result.data)
      }
    }
    return result
  }

  static async sendSmsCode(phone: string): Promise<HttpResponse> {
    return HttpHelper.post('/send-code', { 'phone': phone }, false)
  }

  static async sendEmailCode(email: string): Promise<HttpResponse> {
    return HttpHelper.post('/send-email-code', { 'email': email }, false)
  }

  static async getProfile(): Promise<HttpResponse> {
    const result: HttpResponse = await HttpHelper.get('/profile')
    if (result.code === 200 && result.data !== undefined) {
      AuthManager.saveUserProfile(result.data)
    }
    return result
  }

  private static applyRotatedToken(result: HttpResponse): void {
    if (result.code === 200) {
      const token: string = AuthManager.extractToken(result.data)
      if (token.length > 0) {
        HttpHelper.saveToken(token)
      }
    }
  }

  static async updateProfile(nickname: string, bio: string): Promise<HttpResponse> {
    const result: HttpResponse = await HttpHelper.put('/profile', { 'nickname': nickname, 'bio': bio })
    // 服务端可能在响应中轮换 token，必须及时保存，
    // 否则编辑成功后客户端仍持旧 token，后续请求 401 导致自动登出
    AuthManager.applyRotatedToken(result)
    return result
  }

  static async changeUsername(username: string): Promise<HttpResponse> {
    const result: HttpResponse = await HttpHelper.put('/username', { 'username': username })
    AuthManager.applyRotatedToken(result)
    return result
  }

  static async qqBindPhone(phone: string, code: string, bindToken: string): Promise<HttpResponse> {
    const result: HttpResponse = await HttpHelper.post('/qq-app-bind-phone', {
      'phone': phone,
      'code': code,
      'bindToken': bindToken,
    })
    if (result.code === 200) {
      const token: string = AuthManager.extractToken(result.data)
      if (token.length > 0) {
        HttpHelper.saveToken(token)
      }
      if (result.data !== undefined) {
        AuthManager.saveUserProfile(result.data)
      }
    }
    return result
  }

  static async uploadAvatar(photoUri: string): Promise<HttpResponse> {
    const knownExts: string[] = ['.jpg', '.jpeg', '.png', '.gif', '.webp']
    let ext: string = '.jpg'
    const dotIndex: number = photoUri.lastIndexOf('.')
    if (dotIndex > 0) {
      const candidate: string = photoUri.substring(dotIndex).toLowerCase()
      if (candidate.length <= 5 && knownExts.includes(candidate)) {
        ext = candidate
      }
    }
    const mimeMap: Record<string, string> = {
      '.jpg': 'image/jpeg',
      '.jpeg': 'image/jpeg',
      '.png': 'image/png',
      '.gif': 'image/gif',
      '.webp': 'image/webp'
    }
    const mime: string = mimeMap[ext] ?? 'image/jpeg'
    const boundary: string = '----XHTBBoundary' + Date.now().toString()
    let srcFile: fileIo.File | null = null
    try {
      srcFile = fileIo.openSync(photoUri, fileIo.OpenMode.READ_ONLY)
      const size: number = fileIo.statSync(srcFile.fd).size
      if (size > 5 * 1024 * 1024) {
        const ctx = AppStorage.get<common.UIAbilityContext>('context')
        const msg: string = ctx === undefined ? '' : ctx.resourceManager.getStringSync($r('app.string.image_too_large').id)
        return HttpResponse.create(400, msg)
      }
      const fileBuf: ArrayBuffer = new ArrayBuffer(size)
      fileIo.readSync(srcFile.fd, fileBuf)
      const head: string = `--${boundary}\r\nContent-Disposition: form-data; name="avatar"; filename="avatar${ext}"\r\nContent-Type: ${mime}\r\n\r\n`
      const tail: string = `\r\n--${boundary}--\r\n`
      const encoder: util.TextEncoder = new util.TextEncoder()
      const headBytes: Uint8Array = encoder.encodeInto(head)
      const tailBytes: Uint8Array = encoder.encodeInto(tail)
      const merged: Uint8Array = new Uint8Array(headBytes.length + size + tailBytes.length)
      merged.set(headBytes, 0)
      merged.set(new Uint8Array(fileBuf), headBytes.length)
      merged.set(tailBytes, headBytes.length + size)
      return await HttpHelper.upload('/avatar', merged.buffer as ArrayBuffer,
        'multipart/form-data; boundary=' + boundary)
    } catch (e) {
      const ctx = AppStorage.get<common.UIAbilityContext>('context')
      const msg: string = ctx === undefined ? '' : ctx.resourceManager.getStringSync($r('app.string.read_image_failed').id)
      return HttpResponse.create(500, msg)
    } finally {
      if (srcFile !== null) {
        fileIo.closeSync(srcFile)
      }
    }
  }

  static async logout(): Promise<void> {
    HttpHelper.clearToken()
  }

  static async reportAppLogin(): Promise<void> {
    try {
      await HttpHelper.post('/app-login-log', {
        'appId': APP_ID,
        'marketName': deviceInfo.marketName,
        'productModel': deviceInfo.productModel,
        'deviceType': deviceInfo.deviceType.toString(),
        'osVersion': deviceInfo.distributionOSVersion,
        'sdkApiVersion': deviceInfo.sdkApiVersion.toString(),
        'chipType': deviceInfo.chipType,
      } as Record<string, Object>)
    } catch (e) {
      console.error('report app login error')
    }
  }

  private static saveUserProfile(data: Object): void {
    try {
      const context = AppStorage.get<common.UIAbilityContext>('context')
      if (context === undefined) return
      const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: PREFS_NAME })
      store.putSync(KEY_USER_PROFILE, JSON.stringify(data))
      store.flush()
    } catch (e) {
      console.error('saveUserProfile error: ' + (e as Error).message)
    }
  }

  static parseProfile(data: Object | undefined): UserProfile {
    const profile: UserProfile = new UserProfile()
    if (data === undefined) return profile
    const userRecord: Record<string, Object> = AuthManager.extractUserRecord(data)
    const idVal: Object | undefined = userRecord['id']
    profile.id = (typeof idVal === 'number' ? idVal as number : 0)
    const usernameVal: Object | undefined = userRecord['username']
    profile.username = (typeof usernameVal === 'string' ? usernameVal as string : '')
    const nicknameVal: Object | undefined = userRecord['nickname']
    profile.nickname = (typeof nicknameVal === 'string' ? nicknameVal as string : '')
    const emailVal: Object | undefined = userRecord['email']
    profile.email = (typeof emailVal === 'string' ? emailVal as string : '')
    const emailVerifiedVal: Object | undefined = userRecord['email_verified']
    profile.emailVerified = (typeof emailVerifiedVal === 'number' && emailVerifiedVal as number === 1)
    const phoneVal: Object | undefined = userRecord['phone']
    profile.phone = (typeof phoneVal === 'string' ? phoneVal as string : '')
    const phoneVerifiedVal: Object | undefined = userRecord['phone_verified']
    profile.phoneVerified = (typeof phoneVerifiedVal === 'number' && phoneVerifiedVal as number === 1)
    const avatarVal: Object | undefined = userRecord['avatar']
    profile.avatar = (typeof avatarVal === 'string' ? avatarVal as string : '')
    const bioVal: Object | undefined = userRecord['bio']
    profile.bio = (typeof bioVal === 'string' ? bioVal as string : '')
    const createdAtVal: Object | undefined = userRecord['created_at']
    profile.createdAt = (typeof createdAtVal === 'string' ? createdAtVal as string : '')
    return profile
  }
}
