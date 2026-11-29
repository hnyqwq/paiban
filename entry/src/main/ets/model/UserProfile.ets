// 用户资料模型（移植自星河通行证登录体系）
@Observed
export class UserProfile {
  id: number = 0
  username: string = ''
  nickname: string = ''
  email: string = ''
  emailVerified: boolean = false
  phone: string = ''
  phoneVerified: boolean = false
  avatar: string = ''
  bio: string = ''
  createdAt: string = ''
  usernameChangedAt: string = ''

  getDisplayName(): string {
    if (this.nickname.length > 0) {
      return this.nickname
    }
    return this.username
  }

  getAvatarUrl(baseUrl: string): string {
    if (this.avatar.length > 0) {
      if (this.avatar.startsWith('http')) {
        return this.avatar
      }
      return baseUrl + this.avatar
    }
    return ''
  }

  canChangeUsername(): boolean {
    if (this.usernameChangedAt.length === 0) {
      return true
    }
    const changedAt = new Date(this.usernameChangedAt.replace(' ', 'T') + 'Z')
    if (isNaN(changedAt.getTime())) {
      return true
    }
    const daysLeft = Math.ceil(30 - (Date.now() - changedAt.getTime()) / 86400000)
    return daysLeft <= 0
  }

  getUsernameCooldownDays(): number {
    if (this.usernameChangedAt.length === 0) {
      return 0
    }
    const changedAt = new Date(this.usernameChangedAt.replace(' ', 'T') + 'Z')
    if (isNaN(changedAt.getTime())) {
      return 0
    }
    const daysLeft = Math.ceil(30 - (Date.now() - changedAt.getTime()) / 86400000)
    return daysLeft > 0 ? daysLeft : 0
  }
}
