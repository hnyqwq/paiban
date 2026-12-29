// 账户区：星河通行证登录 + 云端同步（UI 与逻辑完整照抄 video-LTSC MinePage 登录体系）
import { common, Want } from '@kit.AbilityKit';
import { authentication, loginComponentManager, LoginWithHuaweiIDButton } from '@kit.AccountKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { promptAction } from '@kit.ArkUI';
import { http } from '@kit.NetworkKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import dataPreferences from '@ohos.data.preferences';
import { AuthManager } from '../common/AuthManager';
import { HttpHelper, HttpResponse } from '../common/HttpHelper';
import { QQLoginHelper } from '../common/QQLoginHelper';
import { AuthResult, AuthResultType } from '@tencent/qq-open-sdk/Index';
import { UserProfile } from '../model/UserProfile';
import { CloudSync } from '../service/CloudSync';
import { ScheduleService } from '../service/ScheduleService';

const PHONE_RE = /^1[3-9]\d{9}$/;
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const USERNAME_RE = /^[A-Za-z0-9_]{3,20}$/;
const AGREEMENT_TIP: Resource = $r('app.string.agreement_tip');
const SITE_BASE_URL = 'https://user.hnyqwq.cn';
const HUAWEI_AUTH_AGREEMENT = '《华为账号用户认证协议》';
const HUAWEI_AUTH_AGREEMENT_URL =
  'https://privacy.consumer.huawei.com/legal/id/authentication-terms.htm?code=CN&language=zh-CN';
const HW_ERR_AGREEMENT_NOT_ACCEPTED = 1005300001;
const HW_ERR_NOT_LOGGED_IN = 1001502001;
const HW_ERR_USER_CANCEL = 1001502012;
const HW_ERR_NO_PERMISSION = 1001502014;

@Component
export struct AccountSection {
  @StorageProp('isWideLayout') isWideLayout: boolean = false; // 大屏（≥lg 断点）双栏布局
  @State isLoggedIn: boolean = false;
  @State userName: string = '';
  @State userAvatarUri: string = '';
  @State loginToken: string = '';
  @State userEmail: string = '';
  @State userPhone: string = '';
  @State userPhoneMasked: string = '';
  @State loginMethod: string = '';
  @State userId: string = '';
  @State userUsername: string = '';
  @State userBio: string = '';
  @State emailVerified: boolean = false;
  @State phoneVerified: boolean = false;
  @State userProfile: UserProfile = new UserProfile();
  @State showSheet: boolean = false;
  @State currentSheet: string = 'none';
  @State sheetUrl: string = '';
  @State sheetTitle: string = '';
  @State agreementSheetShow: boolean = false;
  private sheetClosing: boolean = false;
  private pendingSheet: string | null = null;
  @State editNickname: string = '';
  @State editBio: string = '';
  @State editMessage: string = '';
  @State editMessageType: string = '';
  @State editBusy: boolean = false;
  @State newUsername: string = '';
  @State avatarBusy: boolean = false;
  private authRequest: authentication.AuthorizationWithHuaweiIDRequest | null = null;
  private authRequestState: string = '';
  @State showLoginPanel: boolean = false;
  @State showBindPhone: boolean = false;
  @State loginTab: number = 0;
  @State loginUsername: string = '';
  @State loginPassword: string = '';
  @State loginAccount: string = '';
  @State loginCode: string = '';
  @State regUsername: string = '';
  @State regPassword: string = '';
  @State regPhone: string = '';
  @State regSmsCode: string = '';
  @State regEmail: string = '';
  @State regEmailCode: string = '';
  @State bindPhone: string = '';
  @State bindSmsCode: string = '';
  @State bindToken: string = '';
  @State bindIsHuawei: boolean = false;
  @State bindIsQq: boolean = false; // QQ 登录未绑定时用 /qq-app-bind-phone，action 为 qq_bind_phone 的 bindToken 走通用 /bind-phone 会被拒绝
  @State bindUnionId: string = '';
  @State bindOpenId: string = '';
  @State bindNickName: string = '';
  @State bindAvatarUri: string = '';
  @State agreePassword: boolean = false;
  @State agreeSmsLogin: boolean = false;
  @State agreeRegister: boolean = false;
  @State agreeQq: boolean = false;
  @State agreeHuawei: boolean = false;
  @State loading: boolean = false;
  @State loginCodeCooldown: number = 0;
  @State regCodeCooldown: number = 0;
  @State regEmailCooldown: number = 0;
  @State smsCooldown: number = 0;
  @State syncing: boolean = false;
  @State lastSyncText: string = '';
  private service: ScheduleService = ScheduleService.getInstance();
  private smsTimer: number = -1;
  private loginTimerId: number = -1;
  private regTimerId: number = -1;
  private regEmailTimerId: number = -1;
  private authCheckTimer: number = -1;
  private webController: webview.WebviewController = new webview.WebviewController();
  private hwLoginController: loginComponentManager.LoginWithHuaweiIDButtonController =
    new loginComponentManager.LoginWithHuaweiIDButtonController()
      .setAgreementStatus(loginComponentManager.AgreementStatus.NOT_ACCEPTED)
      .onClickLoginWithHuaweiIDButton((error: BusinessError | undefined,
        data: loginComponentManager.HuaweiIDCredential) => {
        this.handleHuaweiButtonLogin(error, data);
      })
      .onClickEvent((error: BusinessError, clickEvent: loginComponentManager.ClickEvent) => {
        if (!error) {
          this.hwLoginController.setEnabled(false);
        }
      });

  aboutToAppear(): void {
    this.lastSyncText = CloudSync.getLastSyncTimeText();
    this.loadLoginState();
    // 初始两个协议勾均未选：华为登录按钮禁用
    this.refreshHuaweiButtonEnabled();
    // token 过期(401)时与服务端登录态保持一致：强制回到未登录，避免界面卡在已登录状态
    HttpHelper.onAuthExpired = (): void => {
      this.saveLoginState(false, '', '', '', '', '', '');
      this.showBindPhone = false;
      this.showLoginPanel = false;
      this.loginTab = 0;
    };
  }

  aboutToDisappear(): void {
    this.clearTimers();
  }

  private clearTimers(): void {
    if (this.loginTimerId !== -1) {
      clearInterval(this.loginTimerId);
      this.loginTimerId = -1;
    }
    if (this.regTimerId !== -1) {
      clearInterval(this.regTimerId);
      this.regTimerId = -1;
    }
    if (this.regEmailTimerId !== -1) {
      clearInterval(this.regEmailTimerId);
      this.regEmailTimerId = -1;
    }
    if (this.smsTimer !== -1) {
      clearInterval(this.smsTimer);
      this.smsTimer = -1;
    }
    if (this.authCheckTimer !== -1) {
      clearTimeout(this.authCheckTimer);
      this.authCheckTimer = -1;
    }
  }

  async loadLoginState(): Promise<void> {
    try {
      const context = AppStorage.get<common.UIAbilityContext>('context');
      if (context === undefined) {
        return;
      }
      const preferences = dataPreferences.getPreferencesSync(context, { name: 'account_state' });
      const loggedIn = await preferences.get('loggedIn', false) as boolean;
      if (loggedIn) {
        this.loginToken = await preferences.get('loginToken', '') as string;
        this.userName = await preferences.get('userName', '') as string;
        this.userAvatarUri = await preferences.get('userAvatarUri', '') as string;
        this.userEmail = await preferences.get('userEmail', '') as string;
        this.userPhone = await preferences.get('userPhone', '') as string;
        this.loginMethod = await preferences.get('loginMethod', '') as string;
        this.isLoggedIn = this.loginToken.length > 0;
        if (this.isLoggedIn) {
          this.fetchUserProfile();
        }
      } else {
        this.isLoggedIn = false;
      }
    } catch (err) {
      hilog.error(0, 'AccountSection', 'Failed to load login state: %{public}s', JSON.stringify(err));
    }
  }

  async saveLoginState(loggedIn: boolean, name: string, token: string, avatarUri: string,
    email: string, phone: string, method: string): Promise<void> {
    try {
      const context = AppStorage.get<common.UIAbilityContext>('context');
      if (context === undefined) {
        return;
      }
      const preferences = dataPreferences.getPreferencesSync(context, { name: 'account_state' });
      await preferences.put('loggedIn', loggedIn);
      await preferences.put('loginToken', token);
      await preferences.put('userName', name);
      await preferences.put('userAvatarUri', avatarUri);
      await preferences.put('userEmail', email);
      await preferences.put('userPhone', phone);
      await preferences.put('loginMethod', method);
      await preferences.flush();
      this.isLoggedIn = loggedIn;
      this.userName = name;
      this.loginToken = token;
      this.userAvatarUri = avatarUri;
      this.userEmail = email;
      this.userPhone = phone;
      this.loginMethod = method;
      if (!loggedIn) {
        HttpHelper.clearToken();
      }
    } catch (err) {
      hilog.error(0, 'AccountSection', 'Failed to save login state: %{public}s', JSON.stringify(err));
    }
  }

  private startAuthCheck(): void {
    const doCheck = () => {
      if (!this.isLoggedIn || this.loginToken.length === 0) {
        return;
      }
      AuthManager.getProfile().then((result: HttpResponse) => {
        if (result.code === 401) {
          this.saveLoginState(false, '', '', '', '', '', '');
          this.showBindPhone = false;
          this.showLoginPanel = false;
          this.loginTab = 0;
          return;
        }
        this.authCheckTimer = setTimeout(doCheck, 300000) as number;
      }).catch(() => {
        this.authCheckTimer = setTimeout(doCheck, 300000) as number;
      });
    };
    this.authCheckTimer = setTimeout(doCheck, 300000) as number;
  }

  private handleAuthManagerLoginSuccess(data: Object | undefined, method: string): void {
    if (data === undefined) return;
    const profile: UserProfile = AuthManager.parseProfile(data);
    this.userProfile = profile;
    const token: string = HttpHelper.getToken();
    const avatar: string = profile.getAvatarUrl(SITE_BASE_URL);
    const name: string = profile.getDisplayName();
    this.userId = profile.id.toString();
    this.userUsername = profile.username;
    this.userEmail = profile.email;
    this.userPhone = profile.phone;
    this.userPhoneMasked = profile.phone.length >= 11 ?
      profile.phone.substring(0, 3) + '****' + profile.phone.substring(7) : profile.phone;
    this.emailVerified = profile.emailVerified;
    this.phoneVerified = profile.phoneVerified;
    this.userBio = profile.bio;
    this.saveLoginState(true, name, token, avatar, profile.email, profile.phone, method);
    if (token.length > 0) {
      AuthManager.reportAppLogin();
      this.startAuthCheck();
    }
    this.showLoginPanel = false;
  }

  private async fetchUserProfile(): Promise<void> {
    try {
      const result: HttpResponse = await AuthManager.getProfile();
      if (result.code === 200 && result.data !== undefined) {
        const profile: UserProfile = AuthManager.parseProfile(result.data);
        this.userProfile = profile;
        const nickname: string = profile.getDisplayName();
        const avatar: string = profile.getAvatarUrl(SITE_BASE_URL);
        this.userId = profile.id.toString();
        this.userUsername = profile.username;
        this.userEmail = profile.email;
        this.userPhone = profile.phone;
        this.userPhoneMasked = profile.phone.length >= 11 ?
          profile.phone.substring(0, 3) + '****' + profile.phone.substring(7) : profile.phone;
        this.emailVerified = profile.emailVerified;
        this.phoneVerified = profile.phoneVerified;
        this.userBio = profile.bio;
        this.userName = nickname;
        this.userAvatarUri = avatar;
        this.saveLoginState(true, nickname, HttpHelper.getToken(), avatar, profile.email, profile.phone, this.loginMethod);
      }
    } catch (err) {
      hilog.info(0, 'AccountSection', 'Profile fetch skipped');
    }
  }

  private getDisplayAvatar(): string {
    if (this.userAvatarUri.length > 0) {
      return this.userAvatarUri;
    }
    return '';
  }

  private async saveHuaweiAvatarLocal(avatarUri: string): Promise<void> {
    try {
      const context = AppStorage.get<common.UIAbilityContext>('context');
      if (context === undefined) {
        return;
      }
      const destPath: string = `${context.filesDir}/huawei_avatar.jpg`;
      if (avatarUri.startsWith('http')) {
        const httpRequest = http.createHttp();
        const responseData = await httpRequest.request(avatarUri, {
          method: http.RequestMethod.GET,
          expectDataType: http.HttpDataType.ARRAY_BUFFER
        });
        httpRequest.destroy();
        if (responseData.responseCode === 200 && responseData.result instanceof ArrayBuffer) {
          const dest = fileIo.openSync(destPath,
            fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
          fileIo.writeSync(dest.fd, responseData.result);
          fileIo.closeSync(dest);
        } else {
          promptAction.showToast({ message: $r('app.string.save_avatar_failed') });
          return;
        }
      } else {
        const src = fileIo.openSync(avatarUri, fileIo.OpenMode.READ_ONLY);
        const dest = fileIo.openSync(destPath,
          fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
        fileIo.copyFileSync(src.fd, dest.fd);
        fileIo.closeSync(src);
        fileIo.closeSync(dest);
      }
      this.userAvatarUri = 'file://' + destPath;
      const uploadResult: HttpResponse = await AuthManager.uploadAvatar(destPath);
      if (uploadResult.code === 200) {
        promptAction.showToast({ message: $r('app.string.huawei_avatar_used') });
        this.fetchUserProfile();
      } else {
        promptAction.showToast({ message: $r('app.string.huawei_avatar_used') });
      }
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(0, 'AccountSection', `Save huawei avatar failed: ${e.message}`);
      promptAction.showToast({ message: $r('app.string.save_avatar_failed') });
    }
  }

  private async authorizeHuaweiAvatar(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext();
      if (context === undefined) {
        promptAction.showToast({ message: $r('app.string.authorization_failed_retry') });
        return;
      }
      const cancelRequest = new authentication.HuaweiIDProvider().createCancelAuthorizationRequest();
      cancelRequest.state = util.generateRandomUUID();
      const cancelController = new authentication.AuthenticationController(context);
      try {
        await cancelController.executeRequest(cancelRequest);
      } catch (e) {
      }
      this.authRequest = new authentication.HuaweiIDProvider().createAuthorizationWithHuaweiIDRequest();
      this.authRequest.scopes = ['openid', 'profile'];
      this.authRequest.permissions = ['serviceauthcode'];
      this.authRequest.forceAuthorization = true;
      this.authRequestState = util.generateRandomUUID();
      this.authRequest.state = this.authRequestState;
      const controller = new authentication.AuthenticationController(context);
      controller.executeRequest(this.authRequest).then((data: authentication.AuthenticationResponse) => {
        const response = data as authentication.AuthorizationWithHuaweiIDResponse;
        const requestState: string = this.authRequest?.state ?? '';
        const responseState: string = response.state ?? '';
        if (requestState !== responseState) {
          promptAction.showToast({ message: $r('app.string.authorization_failed_retry') });
          return;
        }
        const credential = response?.data;
        if (!credential) {
          promptAction.showToast({ message: $r('app.string.huawei_account_info_not_found') });
          return;
        }
        const avatarUri: string = credential.avatarUri ?? '';
        if (avatarUri.length === 0) {
          promptAction.showToast({ message: $r('app.string.huawei_account_no_avatar') });
          return;
        }
        this.saveHuaweiAvatarLocal(avatarUri);
      }).catch((err: BusinessError) => {
        if (err.code === HW_ERR_USER_CANCEL) {
          return;
        }
        hilog.error(0, 'AccountSection', `Huawei avatar auth failed: ${err.code}, ${err.message}`);
        promptAction.showToast({ message: $r('app.string.authorization_failed_retry') });
      });
    } catch (err) {
      hilog.error(0, 'AccountSection', `Huawei avatar auth exception: ${err}`);
      promptAction.showToast({ message: $r('app.string.authorization_failed_retry') });
    }
  }

  private pickAvatarImage(): void {
    const picker = new photoAccessHelper.PhotoViewPicker();
    const options: photoAccessHelper.PhotoSelectOptions = {
      MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
      maxSelectNumber: 1
    };
    picker.select(options).then((result: photoAccessHelper.PhotoSelectResult) => {
      if (result.photoUris.length === 0) {
        return;
      }
      this.uploadAvatar(result.photoUris[0]);
    }).catch((err: BusinessError) => {
      hilog.error(0, 'AccountSection', `Pick avatar failed: ${err.code}, ${err.message}`);
    });
  }

  private async uploadAvatar(photoUri: string): Promise<void> {
    if (this.loginToken.length === 0) {
      promptAction.showToast({ message: $r('app.string.login_first_change_avatar') });
      return;
    }
    if (this.avatarBusy) {
      return;
    }
    this.avatarBusy = true;
    promptAction.showToast({ message: $r('app.string.uploading_avatar') });
    const result: HttpResponse = await AuthManager.uploadAvatar(photoUri);
    this.avatarBusy = false;
    if (result.code === 200) {
      promptAction.showToast({ message: $r('app.string.avatar_updated') });
      this.fetchUserProfile();
    } else {
      promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.upload_failed_retry') });
    }
  }

  private detectAccount(value: string): string {
    if (PHONE_RE.test(value)) {
      return 'phone';
    }
    if (EMAIL_RE.test(value)) {
      return 'email';
    }
    return '';
  }

  private startCooldown(key: 'login' | 'reg' | 'regEmail' | 'bind'): void {
    if (key === 'login') {
      this.loginCodeCooldown = 60;
      if (this.loginTimerId !== -1) clearInterval(this.loginTimerId);
      this.loginTimerId = setInterval(() => {
        this.loginCodeCooldown--;
        if (this.loginCodeCooldown <= 0) {
          this.loginCodeCooldown = 0;
          if (this.loginTimerId !== -1) clearInterval(this.loginTimerId);
          this.loginTimerId = -1;
        }
      }, 1000) as number;
    } else if (key === 'reg') {
      this.regCodeCooldown = 60;
      if (this.regTimerId !== -1) clearInterval(this.regTimerId);
      this.regTimerId = setInterval(() => {
        this.regCodeCooldown--;
        if (this.regCodeCooldown <= 0) {
          this.regCodeCooldown = 0;
          if (this.regTimerId !== -1) clearInterval(this.regTimerId);
          this.regTimerId = -1;
        }
      }, 1000) as number;
    } else if (key === 'regEmail') {
      this.regEmailCooldown = 60;
      if (this.regEmailTimerId !== -1) clearInterval(this.regEmailTimerId);
      this.regEmailTimerId = setInterval(() => {
        this.regEmailCooldown--;
        if (this.regEmailCooldown <= 0) {
          this.regEmailCooldown = 0;
          if (this.regEmailTimerId !== -1) clearInterval(this.regEmailTimerId);
          this.regEmailTimerId = -1;
        }
      }, 1000) as number;
    } else {
      this.smsCooldown = 60;
      if (this.smsTimer !== -1) clearInterval(this.smsTimer);
      this.smsTimer = setInterval(() => {
        this.smsCooldown--;
        if (this.smsCooldown <= 0) {
          this.smsCooldown = 0;
          if (this.smsTimer !== -1) clearInterval(this.smsTimer);
          this.smsTimer = -1;
        }
      }, 1000) as number;
    }
  }

  private openSheet(url: string, title: string): void {
    this.sheetUrl = url.startsWith('https') ? url : SITE_BASE_URL + url;
    this.sheetTitle = title;
    this.agreementSheetShow = true;
  }

  private async doPasswordLogin(): Promise<void> {
    if (this.loginUsername.length === 0 || this.loginPassword.length === 0) {
      promptAction.showToast({ message: $r('app.string.enter_username_and_password') });
      return;
    }
    if (!this.agreePassword) {
      promptAction.showToast({ message: AGREEMENT_TIP });
      return;
    }
    if (this.loading) {
      return;
    }
    this.loading = true;
    try {
      const result: HttpResponse = await AuthManager.login(this.loginUsername, this.loginPassword);
      if (result.code === 200) {
        this.handleAuthManagerLoginSuccess(result.data, getContext(this).resourceManager.getStringSync($r('app.string.password_login_method').id));
      } else {
        this.tryShowBindPanel(result);
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.network_error_retry') });
    } finally {
      this.loading = false;
    }
  }

  private async doCodeLogin(): Promise<void> {
    const type = this.detectAccount(this.loginAccount);
    if (type === '') {
      promptAction.showToast({ message: $r('app.string.enter_valid_phone_or_email') });
      return;
    }
    if (!/^\d{6}$/.test(this.loginCode)) {
      promptAction.showToast({ message: $r('app.string.enter_6digit_code') });
      return;
    }
    if (!this.agreeSmsLogin) {
      promptAction.showToast({ message: AGREEMENT_TIP });
      return;
    }
    if (this.loading) {
      return;
    }
    this.loading = true;
    try {
      const result: HttpResponse = type === 'phone'
        ? await AuthManager.loginSms(this.loginAccount, this.loginCode)
        : await AuthManager.loginEmail(this.loginAccount, this.loginCode);
      if (result.code === 200) {
        this.handleAuthManagerLoginSuccess(result.data, getContext(this).resourceManager.getStringSync($r('app.string.sms_login_method').id));
      } else {
        this.tryShowBindPanel(result);
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.network_error_retry') });
    } finally {
      this.loading = false;
    }
  }

  private async doRegister(): Promise<void> {
    if (this.regUsername.length === 0 || this.regPassword.length === 0) {
      promptAction.showToast({ message: $r('app.string.enter_username_and_password') });
      return;
    }
    if (!USERNAME_RE.test(this.regUsername)) {
      promptAction.showToast({ message: $r('app.string.username_rule') });
      return;
    }
    if (this.regPassword.length < 6) {
      promptAction.showToast({ message: $r('app.string.password_min_length') });
      return;
    }
    if (!PHONE_RE.test(this.regPhone)) {
      promptAction.showToast({ message: $r('app.string.enter_valid_phone') });
      return;
    }
    if (!/^\d{6}$/.test(this.regSmsCode)) {
      promptAction.showToast({ message: $r('app.string.enter_6digit_sms_code') });
      return;
    }
    if (this.regEmail.length > 0) {
      if (!EMAIL_RE.test(this.regEmail)) {
        promptAction.showToast({ message: $r('app.string.enter_valid_email') });
        return;
      }
      if (!/^\d{6}$/.test(this.regEmailCode)) {
        promptAction.showToast({ message: $r('app.string.enter_6digit_email_code') });
        return;
      }
    }
    if (!this.agreeRegister) {
      promptAction.showToast({ message: AGREEMENT_TIP });
      return;
    }
    if (this.loading) {
      return;
    }
    this.loading = true;
    try {
      const result: HttpResponse = await AuthManager.register(
        this.regUsername, this.regPassword, this.regPhone, this.regSmsCode,
        this.regEmail.length > 0 ? this.regEmail : undefined,
        this.regEmailCode.length > 0 ? this.regEmailCode : undefined
      );
      if (result.code === 200) {
        promptAction.showToast({ message: $r('app.string.register_success') });
        this.handleAuthManagerLoginSuccess(result.data, getContext(this).resourceManager.getStringSync($r('app.string.register_method').id));
      } else {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.register_failed') });
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.network_error_retry') });
    } finally {
      this.loading = false;
    }
  }

  // 待绑定不强依赖状态码：响应携带 bindToken 即弹绑定界面
  private tryShowBindPanel(result: HttpResponse): void {
    const data: Record<string, Object> = (result.data as Record<string, Object>) ?? {};
    const bindToken: string = (data['bindToken'] as string) ?? '';
    if (bindToken.length > 0) {
      this.bindToken = bindToken;
      this.bindIsHuawei = false;
      this.bindIsQq = false;
      this.bindPhone = '';
      this.bindSmsCode = '';
      this.showBindPhone = true;
      this.showLoginPanel = false;
    } else {
      promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.login_failed') });
    }
  }

  private async sendLoginCode(): Promise<void> {
    const type = this.detectAccount(this.loginAccount);
    if (type === '') {
      promptAction.showToast({ message: $r('app.string.enter_valid_phone_or_email') });
      return;
    }
    if (this.loginCodeCooldown > 0) {
      return;
    }
    try {
      const result: HttpResponse = type === 'phone'
        ? await AuthManager.sendSmsCode(this.loginAccount)
        : await AuthManager.sendEmailCode(this.loginAccount);
      if (result.code === 200) {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.code_sent') });
        this.startCooldown('login');
      } else {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.send_failed') });
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.network_error_retry') });
    }
  }

  private async sendRegisterCode(): Promise<void> {
    if (!PHONE_RE.test(this.regPhone)) {
      promptAction.showToast({ message: $r('app.string.enter_valid_phone') });
      return;
    }
    if (this.regCodeCooldown > 0) {
      return;
    }
    try {
      const result: HttpResponse = await AuthManager.sendSmsCode(this.regPhone);
      if (result.code === 200) {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.code_sent') });
        this.startCooldown('reg');
      } else {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.send_failed') });
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.network_error_retry') });
    }
  }

  private async sendRegisterEmailCode(): Promise<void> {
    if (!EMAIL_RE.test(this.regEmail)) {
      promptAction.showToast({ message: $r('app.string.enter_valid_email') });
      return;
    }
    if (this.regEmailCooldown > 0) {
      return;
    }
    try {
      const result: HttpResponse = await AuthManager.sendEmailCode(this.regEmail);
      if (result.code === 200) {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.email_code_sent') });
        this.startCooldown('regEmail');
      } else {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.send_failed') });
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.network_error_retry') });
    }
  }

  private async sendBindCode(): Promise<void> {
    if (!PHONE_RE.test(this.bindPhone)) {
      promptAction.showToast({ message: $r('app.string.enter_11digit_phone') });
      return;
    }
    if (this.smsCooldown > 0) {
      return;
    }
    try {
      const result: HttpResponse = await AuthManager.sendSmsCode(this.bindPhone);
      if (result.code === 200) {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.code_sent') });
        this.startCooldown('bind');
      } else {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.send_failed') });
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.network_error_retry') });
    }
  }

  private async doBindPhone(): Promise<void> {
    if (this.bindPhone.length !== 11 || this.bindSmsCode.length === 0) {
      promptAction.showToast({ message: $r('app.string.enter_11digit_phone_and_code') });
      return;
    }
    try {
      let result: HttpResponse;
      if (this.bindIsHuawei) {
        result = await AuthManager.huaweiBindPhone(this.bindPhone, this.bindSmsCode, this.bindToken,
          this.bindUnionId, this.bindOpenId, this.bindNickName, this.bindAvatarUri);
      } else if (this.bindIsQq) {
        // QQ 未绑定流程：bindToken 的 action 是 qq_bind_phone，必须走专用接口，
        // 通用 /bind-phone 会校验 action 不符而报「令牌类型错误」
        result = await AuthManager.qqBindPhone(this.bindPhone, this.bindSmsCode, this.bindToken);
      } else {
        result = await AuthManager.bindPhone(this.bindPhone, this.bindSmsCode, this.bindToken);
      }
      if (result.code === 200) {
        this.showBindPhone = false;
        const loginMethod: string = this.bindIsHuawei ? getContext(this).resourceManager.getStringSync($r('app.string.huawei_login_method').id) : this.loginMethod;
        this.handleAuthManagerLoginSuccess(result.data, loginMethod);
      } else {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.bind_failed') });
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.network_error_retry') });
    }
  }

  // 华为登录按钮：两个协议勾（QQ 行 + 华为行）都选上才可点
  private refreshHuaweiButtonEnabled(): void {
    this.hwLoginController.setEnabled(this.agreeQq && this.agreeHuawei);
  }

  private setHuaweiAgreement(accepted: boolean): void {
    this.agreeHuawei = accepted;
    this.hwLoginController.setAgreementStatus(accepted
      ? loginComponentManager.AgreementStatus.ACCEPTED
      : loginComponentManager.AgreementStatus.NOT_ACCEPTED);
    this.refreshHuaweiButtonEnabled();
  }

  private showHuaweiAgreementDialog(): void {
    this.getUIContext().showAlertDialog({
      title: $r('app.string.agreement_privacy_prompt'),
      message: $r('app.string.huawei_login_agreement_message'),
      autoCancel: false,
      alignment: DialogAlignment.Center,
      buttons: [
        { value: $r('app.string.acc_cancel'), fontColor: $r('sys.color.font_secondary'), action: () => {} },
        {
          value: $r('app.string.agree_and_login'),
          fontColor: '#0A59F7',
          action: () => {
            this.setHuaweiAgreement(true);
            this.hwLoginController.continueLogin((error: BusinessError) => {
              if (error) {
                hilog.error(0, 'AccountSection', `Huawei continueLogin failed: ${error.code}, ${error.message}`);
                this.refreshHuaweiButtonEnabled();
              }
            });
          }
        }
      ]
    });
  }

  private async handleHuaweiButtonLogin(error: BusinessError | undefined,
    data: loginComponentManager.HuaweiIDCredential): Promise<void> {
    // 两个协议勾未全选时不允许华为登录（SDK enabled 状态兜底）
    if (!this.agreeQq || !this.agreeHuawei) {
      promptAction.showToast({ message: AGREEMENT_TIP });
      this.refreshHuaweiButtonEnabled();
      return;
    }
    if (error) {
      hilog.error(0, 'AccountSection', `Huawei button login failed: ${error.code}, ${error.message}`);
      if (error.code === HW_ERR_AGREEMENT_NOT_ACCEPTED) {
        this.showHuaweiAgreementDialog();
      } else if (error.code === HW_ERR_NOT_LOGGED_IN) {
        this.fallbackWebLogin();
      } else if (error.code === HW_ERR_NO_PERMISSION) {
        promptAction.showToast({ message: $r('app.string.huawei_login_no_permission') });
      } else if (error.code !== HW_ERR_USER_CANCEL) {
        promptAction.showToast({ message: $r('app.string.huawei_login_failed') });
      }
      this.refreshHuaweiButtonEnabled();
      return;
    }
    try {
      await this.doHuaweiPhoneLogin(data.authorizationCode, data.openID, data.unionID, '', '');
    } finally {
      this.refreshHuaweiButtonEnabled();
    }
  }

  private async doHuaweiPhoneLogin(authCode: string, openId: string, unionId: string,
    nickName: string, avatarUri: string): Promise<void> {
    try {
      const result: HttpResponse = await AuthManager.huaweiPhoneLogin(authCode, openId, unionId, nickName, avatarUri);
      if (result.code === 200) {
        this.handleAuthManagerLoginSuccess(result.data, getContext(this).resourceManager.getStringSync($r('app.string.huawei_login_method').id));
      } else {
        // 待绑定不强依赖状态码：响应携带 bindToken 即弹绑定界面
        const data: Record<string, Object> = (result.data as Record<string, Object>) ?? {};
        const bindToken: string = (data['bindToken'] as string) ?? '';
        if (bindToken.length > 0) {
          this.bindToken = bindToken;
          this.bindIsHuawei = true;
          this.bindUnionId = unionId;
          this.bindOpenId = openId;
          this.bindNickName = nickName;
          this.bindAvatarUri = avatarUri;
          this.bindPhone = '';
          this.bindSmsCode = '';
          this.showBindPhone = true;
          this.showLoginPanel = false;
        } else {
          promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.huawei_login_failed') });
        }
      }
    } catch (err) {
      hilog.error(0, 'AccountSection', `Huawei phone login request failed: ${err}`);
      promptAction.showToast({ message: $r('app.string.network_error_retry') });
    }
  }

  private async doQqLogin(): Promise<void> {
    if (!this.agreeQq) {
      promptAction.showToast({ message: AGREEMENT_TIP });
      return;
    }
    if (this.loading) {
      return;
    }
    const api = QQLoginHelper.getApi();
    if (api === null) {
      promptAction.showToast({ message: $r('app.string.qq_login_failed') });
      return;
    }
    this.loading = true;
    try {
      const result: AuthResult = await api.login(QQLoginHelper.buildAuthOptions());
      if (result.type === AuthResultType.Success) {
        const authCode: string = result.authResponse?.authCode ?? '';
        if (authCode.length === 0) {
          promptAction.showToast({ message: $r('app.string.qq_login_failed') });
          return;
        }
        const loginResult: HttpResponse = await AuthManager.qqLogin(authCode, QQLoginHelper.getAppId());
        if (loginResult.code === 200) {
          this.handleAuthManagerLoginSuccess(loginResult.data, getContext(this).resourceManager.getStringSync($r('app.string.qq_login_method').id));
        } else {
          // 待绑定不强依赖状态码：响应携带 bindToken 即弹绑定界面
          const data: Record<string, Object> = (loginResult.data as Record<string, Object>) ?? {};
          const bindToken: string = (data['bindToken'] as string) ?? '';
          if (bindToken.length > 0) {
            this.bindToken = bindToken;
            this.bindIsHuawei = false;
            this.bindIsQq = true;
            this.bindPhone = '';
            this.bindSmsCode = '';
            this.showBindPhone = true;
            this.showLoginPanel = false;
          } else {
            promptAction.showToast({ message: loginResult.message.length > 0 ? loginResult.message : $r('app.string.qq_login_failed') });
          }
        }
      } else if (result.type === AuthResultType.Cancel) {
        // 用户取消，静默
      } else {
        promptAction.showToast({ message: result.message && result.message.length > 0 ? result.message : $r('app.string.qq_login_failed') });
      }
    } catch (err) {
      hilog.error(0, 'AccountSection', `QQ login failed: ${err}`);
      promptAction.showToast({ message: $r('app.string.qq_login_failed') });
    } finally {
      this.loading = false;
    }
  }

  private async fallbackWebLogin(): Promise<void> {
    const stateParam: string = Math.random().toString(36).substring(2, 15);
    const huaweiAuthUrl: string =
      `https://oauth-login.cloud.huawei.com/oauth2/v3/authorize?client_id=118104557&redirect_uri=https://user.hnyqwq.cn/api/auth/huawei/callback&response_type=code&scope=openid+profile+email&state=${stateParam}`;
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return;
    }
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.browsable'],
      uri: huaweiAuthUrl
    };
    try {
      await context.startAbility(want);
    } catch (e) {
      promptAction.showToast({ message: $r('app.string.cannot_open_browser') });
    }
  }

  private openEditSheet(kind: string): void {
    if (this.sheetClosing) {
      // 上一个半模态还在退场动画中，挂起本次打开，等 onDisappear 后再真正打开
      this.pendingSheet = kind;
      return;
    }
    this.currentSheet = kind;
    this.showSheet = true;
  }

  private copyToClipboard(text: string): void {
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    const systemPasteboard = pasteboard.getSystemPasteboard();
    systemPasteboard.setData(data).then(() => {
      promptAction.showToast({ message: $r('app.string.copied_id') });
    }).catch(() => {
      promptAction.showToast({ message: $r('app.string.copy_failed') });
    });
  }

  private getUsernameCooldownText(): string {
    if (this.userProfile.usernameChangedAt.length === 0) {
      return getContext(this).resourceManager.getStringSync($r('app.string.username_cooldown').id);
    }
    const daysLeft: number = this.userProfile.getUsernameCooldownDays();
    if (daysLeft <= 0) {
      return getContext(this).resourceManager.getStringSync($r('app.string.username_cooldown').id);
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.username_cooldown_days').id, daysLeft);
  }

  private closeEditSheet(): void {
    // 只改关闭状态；内容复位推迟到 onDisappear 完全消失后
    this.showSheet = false;
  }

  private resetEditSheet(): void {
    this.currentSheet = 'none';
    this.editMessage = '';
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (e) {
      // 忽略清焦点失败（键盘未抬起等场景）
    }
  }

  private async saveNickname(): Promise<void> {
    if (this.editNickname.length === 0) {
      this.editMessage = getContext(this).resourceManager.getStringSync($r('app.string.nickname_cannot_empty').id);
      this.editMessageType = 'error';
      return;
    }
    this.editBusy = true;
    try {
      const result: HttpResponse = await AuthManager.updateProfile(this.editNickname, this.userProfile.bio);
      if (result.code === 200) {
        promptAction.showToast({ message: $r('app.string.save_success') });
        this.userName = this.editNickname;
        this.userProfile.nickname = this.editNickname;
        this.saveLoginState(true, this.editNickname, this.loginToken, this.userAvatarUri, this.userEmail, this.userPhone, this.loginMethod);
        this.closeEditSheet();
      } else {
        this.editMessage = result.message.length > 0 ? result.message : getContext(this).resourceManager.getStringSync($r('app.string.save_failed').id);
        this.editMessageType = 'error';
      }
    } catch (e) {
      this.editMessage = getContext(this).resourceManager.getStringSync($r('app.string.network_error_retry').id);
      this.editMessageType = 'error';
    }
    this.editBusy = false;
  }

  private async saveBio(): Promise<void> {
    this.editBusy = true;
    try {
      const result: HttpResponse = await AuthManager.updateProfile(this.userProfile.nickname, this.editBio);
      if (result.code === 200) {
        promptAction.showToast({ message: $r('app.string.save_success') });
        this.userBio = this.editBio;
        this.userProfile.bio = this.editBio;
        // 昵称未设置时回退显示用户名，避免把顶部昵称栏清空
        this.saveLoginState(true, this.userProfile.getDisplayName(), this.loginToken, this.userAvatarUri, this.userEmail, this.userPhone, this.loginMethod);
        this.closeEditSheet();
      } else {
        this.editMessage = result.message.length > 0 ? result.message : getContext(this).resourceManager.getStringSync($r('app.string.save_failed').id);
        this.editMessageType = 'error';
      }
    } catch (e) {
      this.editMessage = getContext(this).resourceManager.getStringSync($r('app.string.network_error_retry').id);
      this.editMessageType = 'error';
    }
    this.editBusy = false;
  }

  private async submitUsername(): Promise<void> {
    const value: string = this.newUsername.trim();
    if (!USERNAME_RE.test(value)) {
      this.editMessage = getContext(this).resourceManager.getStringSync($r('app.string.username_invalid').id);
      this.editMessageType = 'error';
      return;
    }
    this.editBusy = true;
    try {
      const result: HttpResponse = await AuthManager.changeUsername(value);
      if (result.code === 200) {
        promptAction.showToast({ message: $r('app.string.username_change_success') });
        this.currentSheet = 'none';
        this.showSheet = false;
        this.userUsername = value;
        this.userProfile.username = value;
        this.userProfile.usernameChangedAt = new Date().toISOString();
      } else {
        this.editMessage = result.message.length > 0 ? result.message : getContext(this).resourceManager.getStringSync($r('app.string.modify_failed').id);
        this.editMessageType = 'error';
      }
    } catch (e) {
      this.editMessage = getContext(this).resourceManager.getStringSync($r('app.string.network_error_retry').id);
      this.editMessageType = 'error';
    }
    this.editBusy = false;
  }

  // ===== 云端同步 =====

  private async uploadToCloud(): Promise<void> {
    if (this.syncing) {
      return;
    }
    this.syncing = true;
    try {
      const code: number = await CloudSync.uploadAll(this.service);
      if (code === 0) {
        this.lastSyncText = CloudSync.getLastSyncTimeText();
      }
      if (code === 0) {
        promptAction.showToast({ message: $r('app.string.acc_upload_ok') });
      } else if (code === 4) {
        promptAction.showToast({ message: $r('app.string.acc_upload_empty') });
      } else {
        promptAction.showToast({ message: $r('app.string.acc_upload_failed') });
      }
    } catch (e) {
      promptAction.showToast({ message: $r('app.string.acc_upload_failed') });
    } finally {
      this.syncing = false;
    }
  }

  private async downloadFromCloud(): Promise<void> {
    if (this.syncing) {
      return;
    }
    this.syncing = true;
    try {
      const code: number = await CloudSync.downloadAll(this.service);
      if (code === 0) {
        this.lastSyncText = CloudSync.getLastSyncTimeText();
      }
      if (code === 0) {
        promptAction.showToast({ message: $r('app.string.acc_download_ok') });
      } else if (code === 1) {
        promptAction.showToast({ message: $r('app.string.acc_cloud_empty') });
      } else {
        promptAction.showToast({ message: $r('app.string.acc_download_failed') });
      }
    } catch (e) {
      promptAction.showToast({ message: $r('app.string.acc_download_failed') });
    } finally {
      this.syncing = false;
    }
  }

  @Builder
  UserCard() {
    Row() {
      Image(this.getDisplayAvatar().length > 0 ? this.getDisplayAvatar() : $r('app.media.startIcon'))
        .width(48)
        .height(48)
        .borderRadius(12)
      Column() {
        Text(this.isLoggedIn ? this.userName : $r('app.string.appname'))
          .fontWeight(700)
          .fontSize(16)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.isLoggedIn ? $r('app.string.xh_passport_logged_in') : $r('app.string.login_hint'))
          .fontWeight(400)
          .fontSize(12)
          .fontColor($r('sys.color.font_secondary'))
          .margin({ top: 2 })
      }
      .margin({ left: 12 })
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.isLoggedIn) {
        SymbolGlyph($r('sys.symbol.link_slash'))
          .fontSize(22)
          .fontColor([$r('sys.color.icon_primary')])
          .opacity(0.6)
          .onClick(() => {
            this.getUIContext().showAlertDialog({
              title: getContext(this).resourceManager.getStringSync($r('app.string.logout').id),
              message: getContext(this).resourceManager.getStringSync($r('app.string.logout_confirm_msg').id),
              autoCancel: true,
              buttons: [
                {
                  value: getContext(this).resourceManager.getStringSync($r('app.string.acc_cancel').id),
                  fontColor: $r('sys.color.font_secondary'),
                  action: () => {}
                },
                {
                  value: getContext(this).resourceManager.getStringSync($r('app.string.logout').id),
                  fontColor: '#DC2626',
                  action: () => {
                    this.saveLoginState(false, '', '', '', '', '', '');
                    this.showBindPhone = false;
                    this.showLoginPanel = false;
                    this.loginTab = 0;
                  }
                }
              ]
            });
          })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 16, bottom: 16 })
    .borderRadius(16)
    .backgroundColor($r('sys.color.background_primary'))
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  QqAgreementRow() {
    Row() {
      Checkbox()
        .select(this.agreeQq)
        .width(16)
        .height(16)
        .onChange((value: boolean) => {
          this.agreeQq = value;
          this.refreshHuaweiButtonEnabled();
        })
        .margin({ right: 6 })
      Text() {
        Span($r('app.string.agreement_prefix'))
        Span($r('app.string.agreement_user_protocol'))
          .fontColor('#0A59F7')
          .onClick(() => {
            this.openSheet('/agreement.html', getContext(this).resourceManager.getStringSync($r('app.string.user_agreement').id));
          })
        Span($r('app.string.agreement_and'))
        Span($r('app.string.agreement_privacy'))
          .fontColor('#0A59F7')
          .onClick(() => {
            this.openSheet('/privacy.html', getContext(this).resourceManager.getStringSync($r('app.string.privacy_policy').id));
          })
      }
      .fontSize(12)
      .fontColor($r('sys.color.font_secondary'))
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 8, right: 8 })
    .margin({ top: 10 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  HuaweiAgreementRow() {
    Row() {
      Checkbox()
        .select(this.agreeHuawei)
        .width(16)
        .height(16)
        .onChange((value: boolean) => {
          this.setHuaweiAgreement(value);
        })
        .margin({ right: 6 })
      Text() {
        Span($r('app.string.agreement_prefix'))
        Span($r('app.string.huawei_auth_agreement'))
          .fontColor('#0A59F7')
          .onClick(() => {
            this.openSheet(HUAWEI_AUTH_AGREEMENT_URL, getContext(this).resourceManager.getStringSync($r('app.string.huawei_account_auth_agreement').id));
          })
      }
      .fontSize(12)
      .fontColor($r('sys.color.font_secondary'))
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 8, right: 8 })
    .margin({ top: 8 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  AgreementCheckRow(checked: boolean, onChange: (value: boolean) => void) {
    Row() {
      Checkbox()
        .select(checked)
        .width(16)
        .height(16)
        .onChange((value: boolean) => {
          onChange(value);
        })
        .margin({ right: 6 })
      Text() {
        Span($r('app.string.agreement_prefix'))
        Span($r('app.string.agreement_user_protocol'))
          .fontColor('#0A59F7')
          .onClick(() => {
            this.openSheet('/agreement.html', getContext(this).resourceManager.getStringSync($r('app.string.user_agreement').id));
          })
        Span($r('app.string.agreement_and'))
        Span($r('app.string.agreement_privacy'))
          .fontColor('#0A59F7')
          .onClick(() => {
            this.openSheet('/privacy.html', getContext(this).resourceManager.getStringSync($r('app.string.privacy_policy').id));
          })
      }
      .fontSize(12)
      .fontColor($r('sys.color.font_secondary'))
      .layoutWeight(1)
    }
    .width('100%')
    .margin({ bottom: 12 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  SendCodeButton(cooldown: number, onSend: () => void) {
    Button(cooldown > 0 ? getContext(this).resourceManager.getStringSync($r('app.string.code_sent_countdown').id, cooldown) : $r('app.string.send_code'))
      .width(120)
      .height(44)
      .margin({ left: 8 })
      .backgroundColor(cooldown > 0 ? '#999999' : '#CF0A59F7')
      .fontColor(Color.White)
      .fontSize(13)
      .borderRadius(10)
      .enabled(cooldown === 0)
      .onClick(() => {
        onSend();
      })
  }

  @Builder
  LoginPanel() {
    Column() {
      Row() {
        Text($r('app.string.tab_password_login'))
          .fontSize(14)
          .fontWeight(this.loginTab === 0 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.loginTab === 0 ? $r('sys.color.font_primary') : $r('sys.color.font_secondary'))
          .padding({ bottom: 6 })
          .borderWidth({ bottom: this.loginTab === 0 ? 2 : 0 })
          .borderColor('#0A59F7')
          .onClick(() => { this.loginTab = 0; })
        Text($r('app.string.tab_sms_login'))
          .fontSize(14)
          .fontWeight(this.loginTab === 1 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.loginTab === 1 ? $r('sys.color.font_primary') : $r('sys.color.font_secondary'))
          .margin({ left: 20 })
          .padding({ bottom: 6 })
          .borderWidth({ bottom: this.loginTab === 1 ? 2 : 0 })
          .borderColor('#0A59F7')
          .onClick(() => { this.loginTab = 1; })
        Text($r('app.string.tab_register'))
          .fontSize(14)
          .fontWeight(this.loginTab === 2 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.loginTab === 2 ? $r('sys.color.font_primary') : $r('sys.color.font_secondary'))
          .margin({ left: 20 })
          .padding({ bottom: 6 })
          .borderWidth({ bottom: this.loginTab === 2 ? 2 : 0 })
          .borderColor('#0A59F7')
          .onClick(() => { this.loginTab = 2; })
      }
      .margin({ bottom: 16 })

      if (this.loginTab === 0) {
        TextInput({ placeholder: $r('app.string.hint_username'), text: $$this.loginUsername })
          .height(44)
          .margin({ bottom: 10 })
          .borderRadius(10)
        TextInput({ placeholder: $r('app.string.hint_password'), text: $$this.loginPassword })
          .height(44)
          .type(InputType.Password)
          .margin({ bottom: 14 })
          .borderRadius(10)
        this.AgreementCheckRow(this.agreePassword, (v: boolean) => {
          this.agreePassword = v;
        })
        Button(this.loading ? $r('app.string.logging_in') : $r('app.string.btn_login'))
          .width('100%')
          .height(44)
          .backgroundColor('#CF0A59F7')
          .fontColor(Color.White)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .borderRadius(10)
          .enabled(!this.loading)
          .onClick(() => { this.doPasswordLogin(); })
        Text($r('app.string.no_account_register'))
          .fontSize(13)
          .fontColor('#0A59F7')
          .margin({ top: 10 })
          .onClick(() => { this.loginTab = 2; })
      }

      if (this.loginTab === 1) {
        TextInput({ placeholder: $r('app.string.hint_login_account'), text: $$this.loginAccount })
          .height(44)
          .margin({ bottom: 10 })
          .borderRadius(10)
        Row() {
          TextInput({ placeholder: $r('app.string.hint_code_6'), text: $$this.loginCode })
            .height(44)
            .type(InputType.Number)
            .layoutWeight(1)
            .borderRadius(10)
            .maxLength(6)
          this.SendCodeButton(this.loginCodeCooldown, (): void => {
            this.sendLoginCode();
          })
        }
        .margin({ bottom: 14 })
        this.AgreementCheckRow(this.agreeSmsLogin, (v: boolean) => {
          this.agreeSmsLogin = v;
        })
        Button(this.loading ? $r('app.string.logging_in') : $r('app.string.btn_login'))
          .width('100%')
          .height(44)
          .backgroundColor('#CF0A59F7')
          .fontColor(Color.White)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .borderRadius(10)
          .enabled(!this.loading)
          .onClick(() => { this.doCodeLogin(); })
        Text($r('app.string.no_account_register'))
          .fontSize(13)
          .fontColor('#0A59F7')
          .margin({ top: 10 })
          .onClick(() => { this.loginTab = 2; })
      }

      if (this.loginTab === 2) {
        TextInput({ placeholder: $r('app.string.hint_reg_username'), text: $$this.regUsername })
          .height(44)
          .maxLength(20)
          .margin({ bottom: 10 })
          .borderRadius(10)
        TextInput({ placeholder: $r('app.string.hint_reg_password'), text: $$this.regPassword })
          .height(44)
          .type(InputType.Password)
          .margin({ bottom: 10 })
          .borderRadius(10)
        TextInput({ placeholder: $r('app.string.hint_phone_11'), text: $$this.regPhone })
          .height(44)
          .type(InputType.PhoneNumber)
          .maxLength(11)
          .margin({ bottom: 10 })
          .borderRadius(10)
        Row() {
          TextInput({ placeholder: $r('app.string.hint_code_6'), text: $$this.regSmsCode })
            .height(44)
            .type(InputType.Number)
            .layoutWeight(1)
            .borderRadius(10)
            .maxLength(6)
          this.SendCodeButton(this.regCodeCooldown, (): void => {
            this.sendRegisterCode();
          })
        }
        .margin({ bottom: 10 })
        TextInput({ placeholder: $r('app.string.hint_email'), text: $$this.regEmail })
          .height(44)
          .type(InputType.Email)
          .margin({ bottom: 10 })
          .borderRadius(10)
        if (this.regEmail.length > 0) {
          Row() {
            TextInput({ placeholder: $r('app.string.hint_email_code'), text: $$this.regEmailCode })
              .height(44)
              .type(InputType.Number)
              .layoutWeight(1)
              .borderRadius(10)
              .maxLength(6)
            this.SendCodeButton(this.regEmailCooldown, (): void => {
              this.sendRegisterEmailCode();
            })
          }
          .margin({ bottom: 10 })
        }
        this.AgreementCheckRow(this.agreeRegister, (v: boolean) => {
          this.agreeRegister = v;
        })
        Button(this.loading ? $r('app.string.registering') : $r('app.string.btn_register'))
          .width('100%')
          .height(44)
          .backgroundColor('#CF0A59F7')
          .fontColor(Color.White)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .borderRadius(10)
          .enabled(!this.loading)
          .onClick(() => { this.doRegister(); })
        Text($r('app.string.has_account_login'))
          .fontSize(13)
          .fontColor('#0A59F7')
          .margin({ top: 10 })
          .onClick(() => { this.loginTab = 0; })
      }
    }
    .width('100%')
    .padding(16)
    .borderRadius(16)
    .backgroundColor($r('sys.color.background_primary'))
  }

  @Builder
  BindPhonePanel() {
    Column() {
      Text($r('app.string.bind_phone_title'))
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .margin({ bottom: 8 })
      Text(this.bindIsHuawei ? $r('app.string.bind_phone_hint') : $r('app.string.bind_phone_after_login'))
        .fontSize(12)
        .fontColor($r('sys.color.font_secondary'))
        .margin({ bottom: 16 })
      TextInput({ placeholder: $r('app.string.hint_phone'), text: $$this.bindPhone })
        .height(44)
        .type(InputType.PhoneNumber)
        .margin({ bottom: 10 })
        .borderRadius(10)
      Row() {
        TextInput({ placeholder: $r('app.string.hint_sms_code'), text: $$this.bindSmsCode })
          .height(44)
          .type(InputType.Number)
          .layoutWeight(1)
          .borderRadius(10)
        Button(this.smsCooldown > 0 ? getContext(this).resourceManager.getStringSync($r('app.string.code_sent_countdown').id, this.smsCooldown) : $r('app.string.send_code'))
          .width(110)
          .height(44)
          .margin({ left: 8 })
          .backgroundColor(this.smsCooldown > 0 ? '#999999' : '#CF0A59F7')
          .fontColor(Color.White)
          .fontSize(13)
          .borderRadius(10)
          .enabled(this.smsCooldown === 0)
          .onClick(() => { this.sendBindCode(); })
      }
      .margin({ bottom: 14 })
      Button($r('app.string.btn_bind'))
        .width('100%')
        .height(44)
        .backgroundColor('#CF0A59F7')
        .fontColor(Color.White)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .borderRadius(10)
        .onClick(() => { this.doBindPhone(); })
    }
    .width('100%')
    .padding(16)
    .margin({ top: 12 })
    .borderRadius(16)
    .backgroundColor($r('sys.color.background_primary'))
  }

  @Builder
  AvatarSheetBuilder() {
    Column() {
      Text($r('app.string.change_avatar'))
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .width('100%')
      Row() {
        SymbolGlyph($r('sys.symbol.person'))
          .fontSize(24)
          .fontColor([$r('sys.color.icon_primary')])
        Text($r('app.string.authorize_huawei_avatar'))
          .fontSize(15)
          .margin({ left: 12 })
          .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([$r('sys.color.font_secondary')])
      }
      .width('100%')
      .height(54)
      .margin({ top: 12 })
      .onClick(() => {
        this.currentSheet = 'none';
        this.showSheet = false;
        this.authorizeHuaweiAvatar();
      })
      Row() {
        SymbolGlyph($r('sys.symbol.picture'))
          .fontSize(24)
          .fontColor([$r('sys.color.icon_primary')])
        Text($r('app.string.select_image'))
          .fontSize(15)
          .margin({ left: 12 })
          .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([$r('sys.color.font_secondary')])
      }
      .width('100%')
      .height(54)
      .margin({ top: 4 })
      .onClick(() => {
        this.currentSheet = 'none';
        this.showSheet = false;
        this.pickAvatarImage();
      })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 20, bottom: 28 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  SheetContentBuilder() {
    if (this.currentSheet === 'username') {
      this.UsernameSheetBuilder()
    } else if (this.currentSheet === 'bio') {
      this.BioSheetBuilder()
    } else if (this.currentSheet === 'nickname') {
      this.NicknameSheetBuilder()
    } else if (this.currentSheet === 'avatar') {
      this.AvatarSheetBuilder()
    }
  }

  @Builder
  UsernameSheetBuilder() {
    Column() {
      Text($r('app.string.change_username'))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .width('100%')

      Text(this.getUsernameCooldownText())
        .fontSize(12)
        .fontColor($r('sys.color.font_secondary'))
        .margin({ top: 8, bottom: 16 })
        .width('100%')

      TextInput({ placeholder: $r('app.string.username_rules_placeholder'), text: $$this.newUsername })
        .width('100%')
        .height(44)
        .fontSize(14)
        .padding({ left: 12 })
        .borderRadius(10)
        .backgroundColor($r('sys.color.background_primary'))
        .border({ width: 1, color: $r('sys.color.comp_divider') })
        .maxLength(20)
        .onChange((value: string) => { this.newUsername = value; this.editMessage = ''; })

      if (this.editMessage.length > 0) {
        Text(this.editMessage)
          .fontSize(13)
          .fontColor(this.editMessageType === 'success' ? '#28a745' : '#DC2626')
          .margin({ top: 8 })
          .width('100%')
      }

      Row() {
        Button($r('app.string.acc_cancel'))
          .type(ButtonType.Normal)
          .layoutWeight(1)
          .height(44)
          .backgroundColor($r('sys.color.background_primary'))
          .fontColor($r('sys.color.font_secondary'))
          .border({ width: 1, color: $r('sys.color.comp_divider') })
          .borderRadius(10)
          .onClick(() => { this.closeEditSheet(); })
        Button($r('app.string.confirm'))
          .layoutWeight(1)
          .height(44)
          .backgroundColor('#CF0A59F7')
          .fontColor(Color.White)
          .borderRadius(10)
          .margin({ left: 12 })
          .enabled(this.userProfile.canChangeUsername() && !this.editBusy)
          .onClick(() => { this.submitUsername(); })
      }
      .width('100%')
      .margin({ top: 16 })
    }
    .width('100%')
    .padding(20)
  }

  @Builder
  NicknameSheetBuilder() {
    Column() {
      Text($r('app.string.edit_nickname'))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .width('100%')

      TextInput({ placeholder: $r('app.string.nickname_placeholder'), text: this.editNickname })
        .width('100%')
        .height(44)
        .fontSize(14)
        .padding({ left: 12 })
        .borderRadius(10)
        .backgroundColor($r('sys.color.background_primary'))
        .border({ width: 1, color: $r('sys.color.comp_divider') })
        .maxLength(20)
        .margin({ top: 16 })
        .onChange((value: string) => { this.editNickname = value; this.editMessage = ''; })

      if (this.editMessage.length > 0) {
        Text(this.editMessage)
          .fontSize(13)
          .fontColor(this.editMessageType === 'success' ? '#28a745' : '#DC2626')
          .margin({ top: 8 })
          .width('100%')
      }

      Row() {
        Button($r('app.string.acc_cancel'))
          .type(ButtonType.Normal)
          .layoutWeight(1)
          .height(44)
          .backgroundColor($r('sys.color.background_primary'))
          .fontColor($r('sys.color.font_secondary'))
          .border({ width: 1, color: $r('sys.color.comp_divider') })
          .borderRadius(10)
          .onClick(() => { this.closeEditSheet(); })
        Button($r('app.string.save'))
          .layoutWeight(1)
          .height(44)
          .backgroundColor('#CF0A59F7')
          .fontColor(Color.White)
          .borderRadius(10)
          .margin({ left: 12 })
          .enabled(!this.editBusy)
          .onClick(() => { this.saveNickname(); })
      }
      .width('100%')
      .margin({ top: 16 })
    }
    .width('100%')
    .padding(20)
  }

  @Builder
  BioSheetBuilder() {
    Column() {
      Text($r('app.string.edit_bio'))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .width('100%')

      TextArea({ placeholder: $r('app.string.bio_placeholder'), text: this.editBio })
        .width('100%')
        .height(60)
        .fontSize(14)
        .padding({ left: 12, top: 8 })
        .borderRadius(10)
        .backgroundColor($r('sys.color.background_primary'))
        .border({ width: 1, color: $r('sys.color.comp_divider') })
        .maxLength(200)
        .margin({ top: 16 })
        .onChange((value: string) => { this.editBio = value; this.editMessage = ''; })

      if (this.editMessage.length > 0) {
        Text(this.editMessage)
          .fontSize(13)
          .fontColor(this.editMessageType === 'success' ? '#28a745' : '#DC2626')
          .margin({ top: 8 })
          .width('100%')
      }

      Row() {
        Button($r('app.string.acc_cancel'))
          .type(ButtonType.Normal)
          .layoutWeight(1)
          .height(44)
          .backgroundColor($r('sys.color.background_primary'))
          .fontColor($r('sys.color.font_secondary'))
          .border({ width: 1, color: $r('sys.color.comp_divider') })
          .borderRadius(10)
          .onClick(() => { this.closeEditSheet(); })
        Button($r('app.string.save'))
          .layoutWeight(1)
          .height(44)
          .backgroundColor('#CF0A59F7')
          .fontColor(Color.White)
          .borderRadius(10)
          .margin({ left: 12 })
          .enabled(!this.editBusy)
          .onClick(() => { this.saveBio(); })
      }
      .width('100%')
      .margin({ top: 16 })
    }
    .width('100%')
    .padding(20)
  }

  @Builder
  AgreementSheet() {
    Column() {
      Web({ src: this.sheetUrl, controller: this.webController })
        .darkMode(WebDarkMode.Auto)
        .width('100%')
        .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  UserInfoCard() {
    Column() {
      Row() {
        Image(this.getDisplayAvatar().length > 0 ? this.getDisplayAvatar() : $r('app.media.startIcon'))
          .width(44)
          .height(44)
          .borderRadius(22)
          .onClick(() => {
            this.openEditSheet('avatar');
          })
        Column() {
          Text(this.userName)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.userUsername.length > 0) {
            Text('@' + this.userUsername)
              .fontSize(11)
              .fontColor($r('sys.color.font_secondary'))
              .margin({ top: 1 })
          }
        }
        .margin({ left: 10 })
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text($r('app.string.logout'))
          .fontSize(13)
          .fontColor('#0A59F7')
          .onClick(() => {
            this.getUIContext().showAlertDialog({
              title: getContext(this).resourceManager.getStringSync($r('app.string.logout').id),
              message: getContext(this).resourceManager.getStringSync($r('app.string.logout_confirm_msg').id),
              autoCancel: true,
              buttons: [
                {
                  value: getContext(this).resourceManager.getStringSync($r('app.string.acc_cancel').id),
                  fontColor: $r('sys.color.font_secondary'),
                  action: () => {}
                },
                {
                  value: getContext(this).resourceManager.getStringSync($r('app.string.logout').id),
                  fontColor: '#DC2626',
                  action: () => {
                    this.saveLoginState(false, '', '', '', '', '', '');
                    this.showBindPhone = false;
                    this.showLoginPanel = false;
                    this.loginTab = 0;
                  }
                }
              ]
            });
          })
      }
      .alignItems(VerticalAlign.Center)

      Divider().color($r('sys.color.comp_divider')).margin({ top: 10, bottom: 8 })

      Row() {
        Column() {
          if (this.userId.length > 0) {
            Row() {
              Text('ID')
                .fontSize(11)
                .fontColor($r('sys.color.font_secondary'))
                .constraintSize({ minWidth: 48 })
                .margin({ right: 4 })
              Text(this.userId)
                .fontSize(12)
                .layoutWeight(1)
              Text($r('app.string.copy'))
                .fontSize(11)
                .fontColor('#0A59F7')
                .onClick(() => { this.copyToClipboard(this.userId); })
            }
            .width('100%')
            .margin({ bottom: 4 })
          }
          Row() {
            Text($r('app.string.username_label'))
              .fontSize(11)
              .fontColor($r('sys.color.font_secondary'))
              .constraintSize({ minWidth: 48 })
              .margin({ right: 4 })
            Text(this.userUsername.length > 0 ? this.userUsername : getContext(this).resourceManager.getStringSync($r('app.string.not_set').id))
              .fontSize(12)
              .fontColor(this.userUsername.length > 0 ? $r('sys.color.font_primary') : $r('sys.color.font_secondary'))
              .layoutWeight(1)
            Text($r('app.string.modify'))
              .fontSize(11)
              .fontColor('#0A59F7')
              .onClick(() => {
                this.newUsername = this.userUsername;
                this.editMessage = '';
                this.openEditSheet('username');
              })
          }
          .width('100%')
          .margin({ bottom: 4 })
          Row() {
            Text($r('app.string.nickname'))
              .fontSize(11)
              .fontColor($r('sys.color.font_secondary'))
              .constraintSize({ minWidth: 48 })
              .margin({ right: 4 })
            Text(this.userProfile.nickname.length > 0 ? this.userProfile.nickname : getContext(this).resourceManager.getStringSync($r('app.string.not_set').id))
              .fontSize(12)
              .fontColor(this.userProfile.nickname.length > 0 ? $r('sys.color.font_primary') : $r('sys.color.font_secondary'))
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text($r('app.string.modify'))
              .fontSize(11)
              .fontColor('#0A59F7')
              .onClick(() => {
                this.editNickname = this.userProfile.nickname;
                this.editMessage = '';
                this.openEditSheet('nickname');
              })
          }
          .width('100%')
          .margin({ bottom: 4 })
          Row() {
            Text($r('app.string.phone_label'))
              .fontSize(11)
              .fontColor($r('sys.color.font_secondary'))
              .constraintSize({ minWidth: 48 })
              .margin({ right: 4 })
            Text(this.userPhone.length > 0 ? this.userPhoneMasked : getContext(this).resourceManager.getStringSync($r('app.string.not_bound').id))
              .fontSize(12)
              .fontColor(this.userPhone.length > 0 ? $r('sys.color.font_primary') : $r('sys.color.font_secondary'))
              .layoutWeight(1)
            if (this.userPhone.length > 0 && this.phoneVerified) {
              Text($r('app.string.verified'))
                .fontSize(10)
                .fontColor('#28a745')
                .margin({ left: 2 })
            }
          }
          .width('100%')
          .margin({ bottom: 4 })
          Row() {
            Text($r('app.string.email_label'))
              .fontSize(11)
              .fontColor($r('sys.color.font_secondary'))
              .constraintSize({ minWidth: 48 })
              .margin({ right: 4 })
            Text(this.userEmail.length > 0 ? this.userEmail : getContext(this).resourceManager.getStringSync($r('app.string.not_bound').id))
              .fontSize(12)
              .fontColor(this.userEmail.length > 0 ? $r('sys.color.font_primary') : $r('sys.color.font_secondary'))
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.userEmail.length > 0 && this.emailVerified) {
              Text($r('app.string.verified'))
                .fontSize(10)
                .fontColor('#28a745')
                .margin({ left: 2 })
            }
          }
          .width('100%')
          .margin({ bottom: 4 })
          Row() {
            Text($r('app.string.bio_label'))
              .fontSize(11)
              .fontColor($r('sys.color.font_secondary'))
              .constraintSize({ minWidth: 48 })
              .margin({ right: 4 })
            Text(this.userBio.length > 0 ? this.userBio : getContext(this).resourceManager.getStringSync($r('app.string.not_set').id))
              .fontSize(12)
              .fontColor(this.userBio.length > 0 ? $r('sys.color.font_primary') : $r('sys.color.font_secondary'))
              .layoutWeight(1)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text($r('app.string.modify'))
              .fontSize(11)
              .fontColor('#0A59F7')
              .onClick(() => {
                this.editBio = this.userBio;
                this.editMessage = '';
                this.openEditSheet('bio');
              })
          }
          .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Divider().color($r('sys.color.comp_divider')).margin({ top: 8, bottom: 6 })

      Row() {
        Text($r('app.string.passport_user_agreement'))
          .fontSize(11)
          .fontColor('#0A59F7')
          .onClick(() => {
            this.openSheet('/agreement.html', getContext(this).resourceManager.getStringSync($r('app.string.user_agreement').id));
          })
        Text('·')
          .fontSize(11)
          .fontColor($r('sys.color.font_secondary'))
          .margin({ left: 4, right: 4 })
        Text($r('app.string.passport_privacy_policy'))
          .fontSize(11)
          .fontColor('#0A59F7')
          .onClick(() => {
            this.openSheet('/privacy.html', getContext(this).resourceManager.getStringSync($r('app.string.privacy_policy').id));
          })
        Text('·')
          .fontSize(11)
          .fontColor($r('sys.color.font_secondary'))
          .margin({ left: 4, right: 4 })
        Text($r('app.string.passport_app'))
          .fontSize(11)
          .fontColor('#0A59F7')
          .onClick(() => {
            this.openUrl('https://appgallery.huawei.com/app/detail?id=yylx.hny.video');
          })
        Text('·')
          .fontSize(11)
          .fontColor($r('sys.color.font_secondary'))
          .margin({ left: 4, right: 4 })
        Text($r('app.string.web_version'))
          .fontSize(11)
          .fontColor('#0A59F7')
          .onClick(() => {
            this.openUrl('https://user.hnyqwq.cn');
          })
      }
    }
    .width('100%')
    .margin({ top: 12 })
    .padding({ left: 14, right: 14, top: 12, bottom: 8 })
    .borderRadius(12)
    .backgroundColor($r('sys.color.background_primary'))
    .alignItems(HorizontalAlign.Center)
    .bindSheet(this.showSheet, this.SheetContentBuilder(), {
      preferType: this.isWideLayout ? SheetType.CENTER : SheetType.BOTTOM,
      height: this.currentSheet === 'avatar' ? 300 : SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: true,
      backgroundColor: $r('sys.color.background_primary'),
      onWillDisappear: () => {
        // 编程式关闭时状态已是 false，无需重复写入；仅蒙层/右上角关闭触发的退场需要复位
        if (this.showSheet) {
          this.showSheet = false;
        }
        this.sheetClosing = true;
      },
      onDisappear: () => {
        this.resetEditSheet();
        this.sheetClosing = false;
        if (this.pendingSheet !== null) {
          this.currentSheet = this.pendingSheet;
          this.pendingSheet = null;
          this.showSheet = true;
        }
      }
    })
  }

  private openUrl(url: string): void {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return;
    }
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.browsable'],
      uri: url
    };
    context.startAbility(want).catch((e: BusinessError) => {
      hilog.error(0, 'AccountSection', 'openUrl failed: %{public}d', e.code);
    });
  }

  @Builder
  SyncCard() {
    Column() {
      Row() {
        Text($r('app.string.acc_cloud_title'))
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
        Blank()
        Text(this.lastSyncText.length > 0 ? $r('app.string.acc_last_sync', this.lastSyncText) : '')
          .fontSize(11)
          .fontColor($r('sys.color.font_tertiary'))
      }
      .width('100%')

      Text($r('app.string.acc_cloud_desc'))
        .fontSize(12)
        .fontColor($r('sys.color.font_secondary'))
        .margin({ top: 6 })

      Row({ space: 8 }) {
        Button(this.syncing ? $r('app.string.acc_syncing') : $r('app.string.acc_upload'))
          .layoutWeight(1)
          .buttonStyle(ButtonStyleMode.EMPHASIZED)
          .fontSize(13)
          .margin({ top: 12 })
          .enabled(!this.syncing)
          .onClick(() => this.uploadToCloud())
        Button(this.syncing ? $r('app.string.acc_syncing') : $r('app.string.acc_download'))
          .layoutWeight(1)
          .buttonStyle(ButtonStyleMode.NORMAL)
          .fontSize(13)
          .margin({ top: 12 })
          .enabled(!this.syncing)
          .onClick(() => this.downloadFromCloud())
      }
      .width('100%')
    }
    .width('100%')
    .margin({ top: 12 })
    .padding({ left: 12, right: 12, top: 12, bottom: 12 })
    .borderRadius(12)
    .backgroundColor($r('sys.color.background_primary'))
    .border({ width: 0.5, color: $r('sys.color.comp_divider') })
  }

  build() {
    Column() {
      if (!this.isLoggedIn) {
        this.UserCard()
        Row() {
          Column() {
            LoginWithHuaweiIDButton({
              params: {
                style: loginComponentManager.Style.BUTTON_RED,
                loginType: loginComponentManager.LoginType.ID,
                borderRadius: 12,
                supportDarkMode: true,
                extraStyle: {
                  buttonStyle: new loginComponentManager.ButtonStyle()
                    .buttonSize({ width: '100%', height: 44 })
                    .fontSize(15)
                    .loadingStyle({ show: true })
                }
              },
              controller: this.hwLoginController
            })
          }
          .layoutWeight(1)

          Column() {
            Button($r('app.string.qq_login_button'))
              .width('100%')
              .height(44)
              .backgroundColor('#12B7F5')
              .fontColor(Color.White)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .borderRadius(12)
              .opacity(this.agreeQq && !this.loading ? 1 : 0.5)
              .enabled(!this.loading && this.agreeQq)
              .onClick(() => { this.doQqLogin(); })
          }
          .layoutWeight(1)
          .margin({ left: 12 })
        }
        .width('100%')
        .margin({ top: 12 })

        this.QqAgreementRow()
        this.HuaweiAgreementRow()

        Text(this.showLoginPanel ? $r('app.string.collapse_other_login') : $r('app.string.expand_other_login'))
          .fontSize(13)
          .fontColor('#0A59F7')
          .margin({ top: 16, bottom: 16 })
          .onClick(() => {
            this.showLoginPanel = !this.showLoginPanel;
          })
        if (this.showLoginPanel) {
          this.LoginPanel()
        }
        if (this.showBindPhone) {
          this.BindPhonePanel()
        }
      } else {
        this.UserInfoCard()
        this.SyncCard()
      }
    }
    .width('100%')
    .bindSheet(this.agreementSheetShow, this.AgreementSheet(), {
      height: SheetSize.LARGE,
      dragBar: true,
      title: { title: this.sheetTitle },
      onWillDisappear: () => {
        this.agreementSheetShow = false;
      }
    })
  }
}
