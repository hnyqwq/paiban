// 账户区：星河通行证登录 + 云端同步（UI 与逻辑移植自 video-LTSC 星河通行证登录体系）
import { common, Want } from '@kit.AbilityKit';
import { authentication, loginComponentManager, LoginWithHuaweiIDButton } from '@kit.AccountKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { promptAction } from '@kit.ArkUI';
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
const SITE_BASE_URL = 'https://user.hnyqwq.cn';
const HUAWEI_AUTH_AGREEMENT_URL =
  'https://privacy.consumer.huawei.com/legal/id/authentication-terms.htm?code=CN&language=zh-CN';
const HW_ERR_AGREEMENT_NOT_ACCEPTED = 1005300001;
const HW_ERR_NOT_LOGGED_IN = 1001502001;
const HW_ERR_USER_CANCEL = 1001502012;
const HW_ERR_NO_PERMISSION = 1001502014;
const AGREEMENT_TIP: Resource = $r('app.string.acc_agree_tip');

@Component
export struct AccountSection {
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
  @State userProfile: UserProfile = new UserProfile();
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
  private service: ScheduleService = ScheduleService.getInstance();
  private smsTimer: number = -1;
  private loginTimerId: number = -1;
  private regTimerId: number = -1;
  private regEmailTimerId: number = -1;
  private authCheckTimer: number = -1;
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
    this.loadLoginState();
    this.refreshHuaweiButtonEnabled();
    // token 过期(401)时与服务端登录态保持一致：强制回到未登录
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
        this.saveLoginState(true, nickname, HttpHelper.getToken(), avatar, profile.email, profile.phone, this.loginMethod);
      }
    } catch (err) {
      hilog.info(0, 'AccountSection', 'Profile fetch skipped');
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

  // ===== 登录/注册动作 =====

  private async doPasswordLogin(): Promise<void> {
    if (this.loginUsername.length === 0 || this.loginPassword.length === 0) {
      promptAction.showToast({ message: $r('app.string.acc_enter_username_password') });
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
        this.handleAuthManagerLoginSuccess(result.data, 'password');
      } else {
        this.tryShowBindPanel(result);
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.acc_network_error') });
    } finally {
      this.loading = false;
    }
  }

  private async doCodeLogin(): Promise<void> {
    const type = this.detectAccount(this.loginAccount);
    if (type === '') {
      promptAction.showToast({ message: $r('app.string.acc_enter_valid_phone_or_email') });
      return;
    }
    if (!/^\d{6}$/.test(this.loginCode)) {
      promptAction.showToast({ message: $r('app.string.acc_enter_6digit_code') });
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
        this.handleAuthManagerLoginSuccess(result.data, 'code');
      } else {
        this.tryShowBindPanel(result);
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.acc_network_error') });
    } finally {
      this.loading = false;
    }
  }

  private async doRegister(): Promise<void> {
    if (this.regUsername.length === 0 || this.regPassword.length === 0) {
      promptAction.showToast({ message: $r('app.string.acc_enter_username_password') });
      return;
    }
    if (!USERNAME_RE.test(this.regUsername)) {
      promptAction.showToast({ message: $r('app.string.acc_username_rule') });
      return;
    }
    if (this.regPassword.length < 6) {
      promptAction.showToast({ message: $r('app.string.acc_password_min_length') });
      return;
    }
    if (!PHONE_RE.test(this.regPhone)) {
      promptAction.showToast({ message: $r('app.string.acc_enter_valid_phone') });
      return;
    }
    if (!/^\d{6}$/.test(this.regSmsCode)) {
      promptAction.showToast({ message: $r('app.string.acc_enter_6digit_sms_code') });
      return;
    }
    if (this.regEmail.length > 0) {
      if (!EMAIL_RE.test(this.regEmail)) {
        promptAction.showToast({ message: $r('app.string.acc_enter_valid_email') });
        return;
      }
      if (!/^\d{6}$/.test(this.regEmailCode)) {
        promptAction.showToast({ message: $r('app.string.acc_enter_6digit_email_code') });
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
        promptAction.showToast({ message: $r('app.string.acc_register_success') });
        'register';
      } else {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.acc_register_failed') });
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.acc_network_error') });
    } finally {
      this.loading = false;
    }
  }

  // 待绑定不强依赖状态码：响应携带 bindToken 即弹绑定手机号界面
  private tryShowBindPanel(result: HttpResponse): void {
    const data: Record<string, Object> = (result.data as Record<string, Object>) ?? {};
    const bindToken: string = (data['bindToken'] as string) ?? '';
    if (bindToken.length > 0) {
      this.bindToken = bindToken;
      this.bindIsHuawei = false;
      this.bindPhone = '';
      this.bindSmsCode = '';
      this.showBindPhone = true;
      this.showLoginPanel = false;
    } else {
      promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.acc_login_failed') });
    }
  }

  private async sendLoginCode(): Promise<void> {
    const type = this.detectAccount(this.loginAccount);
    if (type === '') {
      promptAction.showToast({ message: $r('app.string.acc_enter_valid_phone_or_email') });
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
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.acc_code_sent') });
        this.startCooldown('login');
      } else {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.acc_send_failed') });
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.acc_network_error') });
    }
  }

  private async sendRegisterCode(): Promise<void> {
    if (!PHONE_RE.test(this.regPhone)) {
      promptAction.showToast({ message: $r('app.string.acc_enter_valid_phone') });
      return;
    }
    if (this.regCodeCooldown > 0) {
      return;
    }
    try {
      const result: HttpResponse = await AuthManager.sendSmsCode(this.regPhone);
      if (result.code === 200) {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.acc_code_sent') });
        this.startCooldown('reg');
      } else {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.acc_send_failed') });
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.acc_network_error') });
    }
  }

  private async sendRegisterEmailCode(): Promise<void> {
    if (!EMAIL_RE.test(this.regEmail)) {
      promptAction.showToast({ message: $r('app.string.acc_enter_valid_email') });
      return;
    }
    if (this.regEmailCooldown > 0) {
      return;
    }
    try {
      const result: HttpResponse = await AuthManager.sendEmailCode(this.regEmail);
      if (result.code === 200) {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.acc_email_code_sent') });
        this.startCooldown('regEmail');
      } else {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.acc_send_failed') });
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.acc_network_error') });
    }
  }

  private async sendBindCode(): Promise<void> {
    if (!PHONE_RE.test(this.bindPhone)) {
      promptAction.showToast({ message: $r('app.string.acc_enter_11digit_phone') });
      return;
    }
    if (this.smsCooldown > 0) {
      return;
    }
    try {
      const result: HttpResponse = await AuthManager.sendSmsCode(this.bindPhone);
      if (result.code === 200) {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.acc_code_sent') });
        this.startCooldown('bind');
      } else {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.acc_send_failed') });
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.acc_network_error') });
    }
  }

  private async doBindPhone(): Promise<void> {
    if (this.bindPhone.length !== 11 || this.bindSmsCode.length === 0) {
      promptAction.showToast({ message: $r('app.string.acc_enter_phone_code') });
      return;
    }
    try {
      let result: HttpResponse;
      if (this.bindIsHuawei) {
        result = await AuthManager.huaweiBindPhone(this.bindPhone, this.bindSmsCode, this.bindToken,
          this.bindUnionId, this.bindOpenId, this.bindNickName, this.bindAvatarUri);
      } else {
        result = await AuthManager.bindPhone(this.bindPhone, this.bindSmsCode, this.bindToken);
      }
      if (result.code === 200) {
        this.showBindPhone = false;
        this.handleAuthManagerLoginSuccess(result.data, 'huawei');
      } else {
        promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.acc_bind_failed') });
      }
    } catch (err) {
      promptAction.showToast({ message: $r('app.string.acc_network_error') });
    }
  }

  // ===== 华为账号登录 =====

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
      title: $r('app.string.acc_hw_agreement_title'),
      message: $r('app.string.acc_hw_agreement_msg'),
      autoCancel: false,
      alignment: DialogAlignment.Center,
      buttons: [
        { value: $r('app.string.acc_cancel'), fontColor: $r('sys.color.font_secondary'), action: () => {} },
        {
          value: $r('app.string.acc_agree_login'),
          fontColor: '#0A59F7',
          action: () => {
            this.setHuaweiAgreement(true);
            this.hwLoginController.continueLogin((error: BusinessError) => {
              if (error) {
                hilog.error(0, 'AccountSection', 'Huawei continueLogin failed: %{public}d %{public}s', error.code, error.message);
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
    if (!this.agreeQq || !this.agreeHuawei) {
      promptAction.showToast({ message: AGREEMENT_TIP });
      this.refreshHuaweiButtonEnabled();
      return;
    }
    if (error) {
      hilog.error(0, 'AccountSection', 'Huawei button login failed: %{public}d %{public}s', error.code, error.message);
      if (error.code === HW_ERR_AGREEMENT_NOT_ACCEPTED) {
        this.showHuaweiAgreementDialog();
      } else if (error.code === HW_ERR_NOT_LOGGED_IN) {
        this.fallbackWebLogin();
      } else if (error.code === HW_ERR_NO_PERMISSION) {
        promptAction.showToast({ message: $r('app.string.acc_hw_no_permission') });
      } else if (error.code !== HW_ERR_USER_CANCEL) {
        promptAction.showToast({ message: $r('app.string.acc_hw_login_failed') });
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
        this.handleAuthManagerLoginSuccess(result.data, 'huawei');
      } else {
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
          promptAction.showToast({ message: result.message.length > 0 ? result.message : $r('app.string.acc_hw_login_failed') });
        }
      }
    } catch (err) {
      hilog.error(0, 'AccountSection', 'Huawei phone login request failed: %{public}s', JSON.stringify(err));
      promptAction.showToast({ message: $r('app.string.acc_network_error') });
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
      promptAction.showToast({ message: $r('app.string.acc_cannot_open_browser') });
    }
  }

  // ===== QQ 登录 =====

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
      promptAction.showToast({ message: $r('app.string.acc_qq_init_failed') });
      return;
    }
    this.loading = true;
    try {
      const result: AuthResult = await api.login(QQLoginHelper.buildAuthOptions());
      if (result.type === AuthResultType.Success) {
        const authCode: string = result.authResponse?.authCode ?? '';
        if (authCode.length === 0) {
          promptAction.showToast({ message: $r('app.string.acc_qq_login_failed') });
          return;
        }
        const loginResult: HttpResponse = await AuthManager.qqLogin(authCode, QQLoginHelper.getAppId());
        if (loginResult.code === 200) {
          this.handleAuthManagerLoginSuccess(loginResult.data, 'qq');
        } else {
          this.tryShowBindPanel(loginResult);
        }
      } else if (result.type === AuthResultType.Cancel) {
        // 用户取消，静默
      } else {
        promptAction.showToast({ message: result.message && result.message.length > 0 ? result.message : $r('app.string.acc_qq_login_failed') });
      }
    } catch (err) {
      hilog.error(0, 'AccountSection', 'QQ login failed: %{public}s', JSON.stringify(err));
      promptAction.showToast({ message: $r('app.string.acc_qq_login_failed') });
    } finally {
      this.loading = false;
    }
  }

  // ===== 云端同步 =====

  private async uploadToCloud(): Promise<void> {
    if (this.syncing) {
      return;
    }
    this.syncing = true;
    try {
      const code: number = await CloudSync.uploadAll(this.service);
      promptAction.showToast({ message: code === 0 ? $r('app.string.acc_upload_ok') : $r('app.string.acc_upload_failed') });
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
  AgreementCheckRow(checked: boolean, onChange: (v: boolean) => void) {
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
        Span($r('app.string.acc_agree_prefix'))
        Span($r('app.string.acc_user_agreement'))
          .fontColor('#0A59F7')
          .onClick(() => {
            this.openUrl(SITE_BASE_URL + '/agreement.html');
          })
        Span($r('app.string.acc_agree_and'))
        Span($r('app.string.acc_privacy'))
          .fontColor('#0A59F7')
          .onClick(() => {
            this.openUrl(SITE_BASE_URL + '/privacy.html');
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
        Span($r('app.string.acc_hw_agree_prefix'))
        Span($r('app.string.acc_hw_agreement'))
          .fontColor('#0A59F7')
          .onClick(() => {
            this.openUrl(HUAWEI_AUTH_AGREEMENT_URL);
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
  SendCodeButton(cooldown: number, onSend: () => void) {
    Button(cooldown > 0 ? $r('app.string.acc_code_sent_countdown', cooldown) : $r('app.string.acc_send_code'))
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
  UserCard() {
    Row() {
      SymbolGlyph($r('sys.symbol.person'))
        .fontSize(48)
        .fontColor([$r('sys.color.font_tertiary')])
      Column() {
        Text(this.isLoggedIn ? this.userName : $r('app.string.acc_app_title'))
          .fontWeight(700)
          .fontSize(16)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.isLoggedIn ? $r('app.string.acc_logged_in') : $r('app.string.acc_login_hint'))
          .fontWeight(400)
          .fontSize(12)
          .fontColor($r('sys.color.font_secondary'))
          .margin({ top: 2 })
      }
      .margin({ left: 12 })
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.isLoggedIn) {
        Text($r('app.string.acc_logout'))
          .fontSize(13)
          .fontColor('#0A59F7')
          .onClick(() => {
            this.getUIContext().showAlertDialog({
              title: $r('app.string.acc_logout_title'),
              message: $r('app.string.acc_logout_confirm'),
              autoCancel: true,
              buttons: [
                { value: $r('app.string.acc_cancel'), fontColor: $r('sys.color.font_secondary'), action: () => {} },
                {
                  value: $r('app.string.acc_logout'),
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
  LoginPanel() {
    Column() {
      Row() {
        Text('password')
          .fontSize(14)
          .fontWeight(this.loginTab === 0 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.loginTab === 0 ? $r('sys.color.font_primary') : $r('sys.color.font_secondary'))
          .padding({ bottom: 6 })
          .borderWidth({ bottom: this.loginTab === 0 ? 2 : 0 })
          .borderColor('#0A59F7')
          .onClick(() => { this.loginTab = 0; })
        Text('code')
          .fontSize(14)
          .fontWeight(this.loginTab === 1 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.loginTab === 1 ? $r('sys.color.font_primary') : $r('sys.color.font_secondary'))
          .margin({ left: 20 })
          .padding({ bottom: 6 })
          .borderWidth({ bottom: this.loginTab === 1 ? 2 : 0 })
          .borderColor('#0A59F7')
          .onClick(() => { this.loginTab = 1; })
        Text($r('app.string.acc_tab_register'))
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
        TextInput({ placeholder: $r('app.string.acc_hint_username'), text: $$this.loginUsername })
          .height(44)
          .margin({ bottom: 10 })
          .borderRadius(10)
        TextInput({ placeholder: $r('app.string.acc_hint_password'), text: $$this.loginPassword })
          .height(44)
          .type(InputType.Password)
          .margin({ bottom: 14 })
          .borderRadius(10)
        this.AgreementCheckRow(this.agreePassword, (v: boolean) => {
          this.agreePassword = v;
        })
        Button(this.loading ? $r('app.string.acc_logging_in') : $r('app.string.acc_btn_login'))
          .width('100%')
          .height(44)
          .backgroundColor('#CF0A59F7')
          .fontColor(Color.White)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .borderRadius(10)
          .enabled(!this.loading)
          .onClick(() => { this.doPasswordLogin(); })
        Text($r('app.string.acc_no_account'))
          .fontSize(13)
          .fontColor('#0A59F7')
          .margin({ top: 10 })
          .onClick(() => { this.loginTab = 2; })
      }

      if (this.loginTab === 1) {
        TextInput({ placeholder: $r('app.string.acc_hint_account'), text: $$this.loginAccount })
          .height(44)
          .margin({ bottom: 10 })
          .borderRadius(10)
        Row() {
          TextInput({ placeholder: $r('app.string.acc_hint_code_6'), text: $$this.loginCode })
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
        Button(this.loading ? $r('app.string.acc_logging_in') : $r('app.string.acc_btn_login'))
          .width('100%')
          .height(44)
          .backgroundColor('#CF0A59F7')
          .fontColor(Color.White)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .borderRadius(10)
          .enabled(!this.loading)
          .onClick(() => { this.doCodeLogin(); })
        Text($r('app.string.acc_no_account'))
          .fontSize(13)
          .fontColor('#0A59F7')
          .margin({ top: 10 })
          .onClick(() => { this.loginTab = 2; })
      }

      if (this.loginTab === 2) {
        TextInput({ placeholder: $r('app.string.acc_hint_reg_username'), text: $$this.regUsername })
          .height(44)
          .maxLength(20)
          .margin({ bottom: 10 })
          .borderRadius(10)
        TextInput({ placeholder: $r('app.string.acc_hint_reg_password'), text: $$this.regPassword })
          .height(44)
          .type(InputType.Password)
          .margin({ bottom: 10 })
          .borderRadius(10)
        TextInput({ placeholder: $r('app.string.acc_hint_phone'), text: $$this.regPhone })
          .height(44)
          .type(InputType.PhoneNumber)
          .maxLength(11)
          .margin({ bottom: 10 })
          .borderRadius(10)
        Row() {
          TextInput({ placeholder: $r('app.string.acc_hint_sms_code'), text: $$this.regSmsCode })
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
        TextInput({ placeholder: $r('app.string.acc_hint_email'), text: $$this.regEmail })
          .height(44)
          .type(InputType.Email)
          .margin({ bottom: 10 })
          .borderRadius(10)
        if (this.regEmail.length > 0) {
          Row() {
            TextInput({ placeholder: $r('app.string.acc_hint_email_code'), text: $$this.regEmailCode })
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
        Button(this.loading ? $r('app.string.acc_registering') : $r('app.string.acc_btn_register'))
          .width('100%')
          .height(44)
          .backgroundColor('#CF0A59F7')
          .fontColor(Color.White)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .borderRadius(10)
          .enabled(!this.loading)
          .onClick(() => { this.doRegister(); })
        Text($r('app.string.acc_has_account'))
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
      Text($r('app.string.acc_bind_phone_title'))
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .margin({ bottom: 8 })
      Text($r('app.string.acc_bind_phone_hint'))
        .fontSize(12)
        .fontColor($r('sys.color.font_secondary'))
        .margin({ bottom: 16 })
      TextInput({ placeholder: $r('app.string.acc_hint_phone'), text: $$this.bindPhone })
        .height(44)
        .type(InputType.PhoneNumber)
        .margin({ bottom: 10 })
        .borderRadius(10)
      Row() {
        TextInput({ placeholder: $r('app.string.acc_hint_sms_code'), text: $$this.bindSmsCode })
          .height(44)
          .type(InputType.Number)
          .layoutWeight(1)
          .borderRadius(10)
        Button(this.smsCooldown > 0 ? $r('app.string.acc_code_sent_countdown', this.smsCooldown) : $r('app.string.acc_send_code'))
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
      Button($r('app.string.acc_btn_bind'))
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
  SyncCard() {
    Column() {
      Row() {
        Text($r('app.string.acc_cloud_title'))
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
        Blank()
        Text($r('app.string.acc_cloud_app'))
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
    .padding({ left: 12, right: 12, top: 12, bottom: 12 })
    .borderRadius(12)
    .backgroundColor($r('sys.color.background_primary'))
    .border({ width: 0.5, color: $r('sys.color.comp_divider') })
  }

  build() {
    Column({ space: 8 }) {
      this.UserCard()

      if (!this.isLoggedIn) {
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
            Button($r('app.string.acc_qq_login'))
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
        .margin({ top: 4 })

        this.AgreementCheckRow(this.agreeQq, (v: boolean) => {
          this.agreeQq = v;
          this.refreshHuaweiButtonEnabled();
        })
        this.HuaweiAgreementRow()

        Text(this.showLoginPanel ? $r('app.string.acc_collapse_other') : $r('app.string.acc_expand_other'))
          .fontSize(13)
          .fontColor('#0A59F7')
          .margin({ top: 8, bottom: 4 })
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
        this.SyncCard()
      }
    }
    .width('100%')
  }
}
