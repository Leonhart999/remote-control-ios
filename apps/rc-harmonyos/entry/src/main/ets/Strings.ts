export type AppLanguage = 'system' | 'zh' | 'en';

export interface RcStrings {
  isEn: boolean;
  // Common
  cancel: string;
  confirm: string;
  save: string;
  retry: string;
  settings: string;
  copied: string;

  // Settings
  secThisDevice: string;
  deviceNameLabel: string;
  deviceIdLabel: string;
  secAppearance: string;
  themeTitle: string;
  themeSystem: string;
  themeLight: string;
  themeDark: string;
  langTitle: string;
  langSystem: string;
  langZh: string;
  langEn: string;
  secPrimaryRelay: string;
  relayAuto: string;
  relayRemove: string;
  secNetwork: string;
  relayOnlyTitle: string;
  relayOnlySub: string;
  netCheckTitle: string;
  netCheckRunning: string;
  netCheckFailedPrefix: string;
  netCheckStart: string;
  netCheckBusy: string;
  netCheckRetest: string;
  netCheckCopyReport: string;
  netCheckParseError: string;
  secAbout: string;

  // Devices Home
  availableComputers: string;
  offlineComputers: string;
  scanningLanEmpty: string;
  unitDevices: string;
  homeFootnote: string;
  initFailedPrefix: string;
  initFailedGeneric: string;
  lobbyUpdateError: string;
  statusAsking: string;
  statusSentRemember: string;
  statusChecking: string;
  statusUnreachable: string;
  statusRefused: string;
  statusOffline: string;
  statusDirect: string;
  statusRelay: string;
  statusOnline: string;
  btnRefuse: string;
  btnAgree: string;
  btnRemember: string;
  menuRename: string;
  menuRemember: string;
  menuCancelAsk: string;
  menuForget: string;
  menuRemove: string;
  menuRecheck: string;
  removeConfirmTitlePrefix: string;
  removeConfirmMsg: string;
  addSheetTitle: string;
  scanHeroTitle: string;
  scanHeroSubtitle: string;
  addSheetOr: string;
  pastePlaceholder: string;
  btnAdd: string;
  pasteEmptyError: string;
  pasteChecking: string;
  pasteAccepted: string;
  pasteRejected: string;
  pasteParseError: string;
  pastePermissionError: string;
  scanInvalidCode: string;
  scanUnavailable: string;

  // Session
  sessionConnecting: string;
  sessionWaitingVideo: string;
  sessionDisconnected: string;
  sessionDisconnect: string;
  sessionSwipeBackAgain: string;
  sessionKeyboard: string;
  sessionHideInput: string;
  sessionMute: string;
  sessionUnmute: string;
  sessionCopyRemote: string;
  sessionCopiedRemote: string;
  sessionCopyFailed: string;
  sessionRightClick: string;
  sessionScrollUp: string;
  sessionScrollDown: string;
  sessionTypePlaceholder: string;
  sessionTypeBtn: string;
  sessionCopyToPcBtn: string;
  sessionUpdateError: string;
}

export const ZhRcStrings: RcStrings = {
  isEn: false,
  cancel: '取消',
  confirm: '确定',
  save: '保存',
  retry: '重试',
  settings: '设置',
  copied: '已复制',

  secThisDevice: '本机',
  deviceNameLabel: '设备名称',
  deviceIdLabel: '设备 ID',
  secAppearance: '外观与语言',
  themeTitle: '外观主题',
  themeSystem: '跟随系统',
  themeLight: '浅色',
  themeDark: '深色',
  langTitle: '语言',
  langSystem: '跟随系统',
  langZh: '中文',
  langEn: 'English',
  secPrimaryRelay: '首选中转',
  relayAuto: '不设首选（自动）',
  relayRemove: '移除',
  secNetwork: '网络',
  relayOnlyTitle: '仅走中转',
  relayOnlySub: '跳过直连，固定通过中转连接电脑',
  netCheckTitle: '网络检测',
  netCheckRunning: '正在检测，约 3~5 秒…',
  netCheckFailedPrefix: '检测失败：',
  netCheckStart: '开始检测',
  netCheckBusy: '检测中…',
  netCheckRetest: '重测',
  netCheckCopyReport: '复制诊断报告',
  netCheckParseError: '网络检测结果解析失败，请重试',
  secAbout: '关于',

  availableComputers: '发现设备',
  offlineComputers: '离线',
  scanningLanEmpty: '正在扫描局域网内的电脑…',
  unitDevices: '台',
  homeFootnote: '下拉刷新局域网电脑 · 远程连接点右上角 +（长按直接扫码）',
  initFailedPrefix: '初始化失败：',
  initFailedGeneric: '无法启动 Remote Control，请重试',
  lobbyUpdateError: '刷新设备列表失败',
  statusAsking: '请求互相记住',
  statusSentRemember: '已发送记住请求 · 等待电脑端同意',
  statusChecking: '检测连接中…',
  statusUnreachable: '无法连接',
  statusRefused: '对方拒绝连接',
  statusOffline: '离线',
  statusDirect: '直连',
  statusRelay: '中转',
  statusOnline: '在线',
  btnRefuse: '拒绝',
  btnAgree: '同意',
  btnRemember: '记住',
  menuRename: '重命名',
  menuRemember: '记住这台电脑',
  menuCancelAsk: '取消记住请求',
  menuForget: '忘记此电脑',
  menuRemove: '从列表移除',
  menuRecheck: '重新检测连接',
  removeConfirmTitlePrefix: '移除 ',
  removeConfirmMsg: '移除后可能需要重新输入连接码添加。',
  addSheetTitle: '添加电脑或中转',
  scanHeroTitle: '扫一扫连接',
  scanHeroSubtitle: '对准电脑屏幕二维码，或从相册选择图片',
  addSheetOr: '或粘贴文字连接码 / 中转码',
  pastePlaceholder: '粘贴 rc1… 连接码或 rcr1… 中转码',
  btnAdd: '添加',
  pasteEmptyError: '请先粘贴连接码或自建中转码',
  pasteChecking: '正在验证…',
  pasteAccepted: '已识别',
  pasteRejected: '连接码无效',
  pasteParseError: '解析失败，请重试',
  pastePermissionError: '无法读取剪贴板，请直接在输入框中粘贴',
  scanInvalidCode: '这不是 Remote Control 连接码或中转码',
  scanUnavailable: '扫码不可用，请改用手动粘贴连接码',

  sessionConnecting: '连接中…',
  sessionWaitingVideo: '正在加载画面…',
  sessionDisconnected: '连接已断开',
  sessionDisconnect: '断开连接',
  sessionSwipeBackAgain: '再滑一次断开并返回电脑列表',
  sessionKeyboard: '键盘',
  sessionHideInput: '收起输入',
  sessionMute: '静音',
  sessionUnmute: '开启声音',
  sessionCopyRemote: '复制远端文本',
  sessionCopiedRemote: '已复制远端文本',
  sessionCopyFailed: '复制失败',
  sessionRightClick: '右键',
  sessionScrollUp: '上滚',
  sessionScrollDown: '下滚',
  sessionTypePlaceholder: '输入或粘贴要发送到电脑的文字',
  sessionTypeBtn: '输入',
  sessionCopyToPcBtn: '发剪贴板',
  sessionUpdateError: '会话状态更新失败',
};

export const EnRcStrings: RcStrings = {
  isEn: true,
  cancel: 'Cancel',
  confirm: 'Confirm',
  save: 'Save',
  retry: 'Retry',
  settings: 'Settings',
  copied: 'Copied',

  secThisDevice: 'This Device',
  deviceNameLabel: 'Device Name',
  deviceIdLabel: 'Device ID',
  secAppearance: 'Appearance & Language',
  themeTitle: 'Theme',
  themeSystem: 'Auto',
  themeLight: 'Light',
  themeDark: 'Dark',
  langTitle: 'Language',
  langSystem: 'Auto',
  langZh: '中文',
  langEn: 'English',
  secPrimaryRelay: 'Primary Relay',
  relayAuto: 'Auto (Fastest)',
  relayRemove: 'Remove',
  secNetwork: 'Network',
  relayOnlyTitle: 'Relay Only',
  relayOnlySub: 'Skip direct path and always connect via relay',
  netCheckTitle: 'Network Diagnostics',
  netCheckRunning: 'Running diagnostics (~3–5s)…',
  netCheckFailedPrefix: 'Failed: ',
  netCheckStart: 'Run Check',
  netCheckBusy: 'Checking…',
  netCheckRetest: 'Retest',
  netCheckCopyReport: 'Copy Report',
  netCheckParseError: 'Failed to read network check result. Try again.',
  secAbout: 'About',

  availableComputers: 'Discovered Devices',
  offlineComputers: 'Offline',
  scanningLanEmpty: 'Scanning for computers on LAN…',
  unitDevices: '',
  homeFootnote: 'Pull to refresh LAN · Tap + to connect remotely (long-press to scan)',
  initFailedPrefix: 'Init failed: ',
  initFailedGeneric: 'Could not start Remote Control. Try again.',
  lobbyUpdateError: 'Failed to refresh device list.',
  statusAsking: 'Wants to remember each other',
  statusSentRemember: 'Request sent · waiting for approval',
  statusChecking: 'Checking connection…',
  statusUnreachable: 'Unreachable',
  statusRefused: 'Connection refused',
  statusOffline: 'Offline',
  statusDirect: 'Direct',
  statusRelay: 'Relay',
  statusOnline: 'Online',
  btnRefuse: 'Decline',
  btnAgree: 'Accept',
  btnRemember: 'Trust',
  menuRename: 'Rename',
  menuRemember: 'Remember Computer',
  menuCancelAsk: 'Cancel Request',
  menuForget: 'Forget Computer',
  menuRemove: 'Remove',
  menuRecheck: 'Retry Connection',
  removeConfirmTitlePrefix: 'Remove ',
  removeConfirmMsg: 'You may need a new code to add it again.',
  addSheetTitle: 'Add Computer or Relay',
  scanHeroTitle: 'Scan QR Code',
  scanHeroSubtitle: 'Point at a desktop QR code or pick an image from Photos',
  addSheetOr: 'Or paste a connection / relay code',
  pastePlaceholder: 'Paste rc1… or rcr1… code',
  btnAdd: 'Add',
  pasteEmptyError: 'Please paste a connection code or relay code first',
  pasteChecking: 'Checking code…',
  pasteAccepted: 'Code accepted',
  pasteRejected: 'Code not accepted',
  pasteParseError: 'Failed to parse code. Try again.',
  pastePermissionError: 'Clipboard access denied. Paste directly into the field.',
  scanInvalidCode: 'Not a Remote Control connection or relay QR code',
  scanUnavailable: 'Scan unavailable. Paste a code instead.',

  sessionConnecting: 'Connecting…',
  sessionWaitingVideo: 'Loading video…',
  sessionDisconnected: 'Disconnected',
  sessionDisconnect: 'Disconnect',
  sessionSwipeBackAgain: 'Swipe back again to disconnect',
  sessionKeyboard: 'Keyboard',
  sessionHideInput: 'Hide input',
  sessionMute: 'Mute',
  sessionUnmute: 'Unmute',
  sessionCopyRemote: 'Copy remote text',
  sessionCopiedRemote: 'Copied remote text',
  sessionCopyFailed: 'Could not copy text',
  sessionRightClick: 'Right click',
  sessionScrollUp: 'Scroll up',
  sessionScrollDown: 'Scroll down',
  sessionTypePlaceholder: 'Type or paste text to send',
  sessionTypeBtn: 'Type',
  sessionCopyToPcBtn: 'Clipboard',
  sessionUpdateError: 'Failed to update session state.',
};

export function stringsFor(isEn: boolean): RcStrings {
  return isEn ? EnRcStrings : ZhRcStrings;
}

export function resolveStrings(lang: AppLanguage, systemEn: boolean): RcStrings {
  if (lang === 'en') return EnRcStrings;
  if (lang === 'zh') return ZhRcStrings;
  return stringsFor(systemEn);
}

export function countDevicesText(s: RcStrings, count: number): string {
  return s.isEn ? `${count}` : `${count} ${s.unitDevices}`;
}

export function localizeNativeMessage(s: RcStrings, raw: string): string {
  if (!s.isEn) return raw;
  if (raw === '连接码已识别，正在与对方握手…') return 'Connection code recognized, handshaking…';
  if (raw === '连接码已识别。中转未响应，正在尝试直连电脑…') return 'Relay unreachable; trying direct connection…';
  if (raw.startsWith('中转未接受该连接码') || raw.startsWith('中转未找到有效邀请')) {
    return 'Relay rejected the connection code (used, expired, or removed). Generate a new code on the PC.';
  }
  if (raw.startsWith('连接码已识别，但中转握手失败：')) {
    return 'Relay handshake failed: ' + raw.slice('连接码已识别，但中转握手失败：'.length);
  }
  if (raw === '对方已把这台设备从设备列表中删除') return 'The computer removed this device from its list';
  if (raw === '连接码已过期（超过 1 小时），请在对方重新复制') return 'Connection code expired (> 1 hour). Copy a new one on the PC.';
  if (raw === '连接码已被其他设备使用，请在对方重新复制') return 'Connection code was already used. Copy a new one on the PC.';
  if (raw === '连接码无效或对方软件已重启，请重新复制') return 'Connection code is invalid or the computer restarted. Copy a new one.';
  return raw;
}
