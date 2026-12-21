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
  close: string;
  done: string;
  clear: string;

  // Settings
  secThisDevice: string;
  deviceNameLabel: string;
  deviceIdLabel: string;
  secAppearance: string;
  themeTitle: string;
  themeSystem: string;
  themeLight: string;
  themeDark: string;
  liveGlassTitle: string;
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
  secPlugins: string;
  etSubtitleOff: string;
  etSubtitleOn: string;
  etSubtitleUnavailable: string;
  etRoomName: string;
  etRoomNamePlaceholder: string;
  etRoomPassword: string;
  etRoomPasswordPlaceholder: string;
  etAdvancedNodes: string;
  etNodesSelectedPrefix: string;
  etNodesSelectedSuffix: string;
  etScanQr: string;
  etSaved: string;
  etFormNeedRoom: string;
  etFormInvalid: string;
  etPublicNodesTitle: string;
  etCustomNodesTitle: string;
  etCustomNodesPlaceholder: string;
  etResetNodes: string;
  etImportTitle: string;
  etImportMsgPrefix: string;
  etImportConfirm: string;
  etImportedNotice: string;
  etInvalidRoomNotice: string;
  etUnavailableNotice: string;
  netCheckTitle: string;
  netCheckRunning: string;
  netCheckFailedPrefix: string;
  netCheckStart: string;
  netCheckBusy: string;
  netCheckRetest: string;
  netCheckCopyReport: string;
  netCheckParseError: string;
  secTouchFeedback: string;
  defaultTouchModeTitle: string;
  touchTrackpad: string;
  touchDirect: string;
  hapticOff: string;
  hapticLight: string;
  hapticMedium: string;
  hapticStrong: string;
  feedbackTrackpadRipple: string;
  feedbackTrackpadHoldRing: string;
  feedbackTrackpadHaptic: string;
  feedbackDirectRipple: string;
  feedbackDirectHoldRing: string;
  feedbackDirectHaptic: string;
  feedbackNativeTouchHaptic: string;
  feedbackUiHaptic: string;
  feedbackScrollWheel: string;
  feedbackPanWheel: string;
  feedbackThreeFingerIme: string;
  feedbackHoldCueWarn: string;
  secAutoUnlock: string;
  autoUnlockEmpty: string;
  autoUnlockAutoLabel: string;
  autoUnlockPin: string;
  autoUnlockPassword: string;
  autoUnlockClear: string;
  secGuide: string;
  guideOpen: string;
  guideTitle: string;
  guideStep1: string;
  guideStep2: string;
  guideStep3: string;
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
  menuSendFiles: string;
  menuSendPhotos: string;
  menuSendText: string;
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

  // Hub (Mission Control)
  hubEnterFullscreen: string;
  hubDisplays: string;
  hubWindows: string;
  hubAllApps: string;
  hubNoWindows: string;
  hubCreateVirtualDisplay: string;
  hubCloseVirtualDisplay: string;
  hubInstallVdriver: string;
  hubVdriverInstalling: string;
  hubMoveToMonitor: string;
  hubMinimized: string;
  hubLivePreview: string;
  hubVdisplayAutoSpec: string;
  hubVdisplayCustomSpec: string;
  hubVdisplayWidth: string;
  hubVdisplayHeight: string;
  hubVdisplayHz: string;
  hubVdisplayInvalidSpec: string;
  hubVdisplayCreateBtn: string;
  hubNoDisplayHint: string;

  // File Transfer
  fileIncomingTitle: string;
  fileAccept: string;
  fileDecline: string;
  fileSendTitle: string;
  fileSendTextPlaceholder: string;
  fileSendBtn: string;
  fileReceivedTextTitle: string;
  fileTransferSending: string;
  fileTransferReceiving: string;
  fileTransferDone: string;
  fileTransferFailed: string;
  fileTargetOffline: string;
  fileSavedToSandbox: string;
  fileExportSave: string;

  // Session & Control Center
  sessionConnecting: string;
  sessionWaitingVideo: string;
  sessionPhaseConnecting: string;
  sessionPhaseWaitingConsent: string;
  sessionPhasePaused: string;
  sessionPhaseWaitingFrame: string;
  sessionDisconnected: string;
  sessionDisconnect: string;
  sessionDisconnectConfirm: string;
  sessionBackToHub: string;
  sessionSwipeBackAgain: string;
  sessionSwipeBackToHubAgain: string;
  sessionReopenUnlock: string;
  sessionKeyboard: string;
  sessionFullKeyboard: string;
  sessionHideFullKeyboard: string;
  sessionAutoIme: string;
  sessionManualIme: string;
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
  ccTitle: string;
  ccDisplaySection: string;
  ccQualitySection: string;
  ccAudioSection: string;
  ccSecuritySection: string;
  ccInputSection: string;
  ccPeripheralsSection: string;
  ccResLabel: string;
  ccResAuto: string;
  ccResNative: string;
  ccFpsLabel: string;
  ccFpsAuto: string;
  ccBitrateLabel: string;
  ccBitrateAuto: string;
  ccYuv444: string;
  ccStatsHud: string;
  ccDpiScale: string;
  ccRememberDpi: string;
  ccLocalAudio: string;
  ccHostAudio: string;
  ccLosslessAudio: string;
  ccStereoAudio: string;
  ccMonoAudio: string;
  ccPrivacyScreen: string;
  ccAutoPrivacy: string;
  ccLockOnDisconnect: string;
  ccCtrlAltDel: string;
  ccMacForceQuit: string;
  ccNativeTouch: string;
  ccOrientation: string;
  ccOrientAuto: string;
  ccOrientLandscape: string;
  ccOrientPortrait: string;
  ccVirtualGamepad: string;
  ccVirtualKbm: string;
  ccInstallGamepadDriver: string;
  ccGamepadDriverInstalling: string;
  ccSendClipboardNow: string;
  ccAutoClipboardSync: string;
  ccRequestKeyframe: string;
  ccKeyframeRequested: string;
  ccSecureAttentionSent: string;
  ccMacForceQuitSent: string;
  ccGamepadDriverInstallSent: string;
  ccRelayOnlyActive: string;
  zoomReset: string;
  unlockTitle: string;
  unlockPlaceholder: string;
  unlockPlaceholderWindows: string;
  unlockPlaceholderMac: string;
  unlockPinMode: string;
  unlockPasswordMode: string;
  unlockRemember: string;
  unlockAuto: string;
  unlockSubmit: string;
  unlockSuccess: string;
  unlockFailed: string;
  unlockAlreadyUnlocked: string;
  unlockDisabled: string;
  unlockRateLimited: string;
  unlockTimeout: string;
  unlockStillLocked: string;
  unlockInvalid: string;
  hintRdp: string;
  hintMacPermission: string;
  hintElevated: string;
}

export const ZhRcStrings: RcStrings = {
  isEn: false,
  cancel: '取消',
  confirm: '确定',
  save: '保存',
  retry: '重试',
  settings: '设置',
  copied: '已复制',
  close: '关闭',
  done: '完成',
  clear: '清除',

  secThisDevice: '本机',
  deviceNameLabel: '设备名称',
  deviceIdLabel: '设备 ID',
  secAppearance: '外观与语言',
  themeTitle: '外观主题',
  themeSystem: '跟随系统',
  themeLight: '浅色',
  themeDark: '深色',
  liveGlassTitle: '实时玻璃效果',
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
  secPlugins: '插件',
  etSubtitleOff: '未启用',
  etSubtitleOn: '已开启',
  etSubtitleUnavailable: '当前安装包未内置插件库',
  etRoomName: '房间名',
  etRoomNamePlaceholder: '输入房间名',
  etRoomPassword: '房间密码',
  etRoomPasswordPlaceholder: '输入房间密码',
  etAdvancedNodes: '高级节点',
  etNodesSelectedPrefix: '已选 ',
  etNodesSelectedSuffix: ' 个',
  etScanQr: '扫码同步',
  etSaved: '已保存',
  etFormNeedRoom: '请先填写房间名和密码，再点击保存',
  etFormInvalid: '请填写房间名和密码（节点地址需有效）',
  etPublicNodesTitle: '公共节点',
  etCustomNodesTitle: '自定义节点',
  etCustomNodesPlaceholder: '每行或空格分隔，例如 tcp://example.com:11010',
  etResetNodes: '恢复默认',
  etImportTitle: '导入 EasyTier 房间？',
  etImportMsgPrefix: '房间名：',
  etImportConfirm: '导入并启用',
  etImportedNotice: '已导入并启用 EasyTier 房间',
  etInvalidRoomNotice: '无效的 EasyTier 房间二维码',
  etUnavailableNotice: '当前构建未内置 EasyTier 插件库',
  netCheckTitle: '网络检测',
  netCheckRunning: '正在检测，约 3~5 秒…',
  netCheckFailedPrefix: '检测失败：',
  netCheckStart: '开始检测',
  netCheckBusy: '检测中…',
  netCheckRetest: '重测',
  netCheckCopyReport: '复制诊断报告',
  netCheckParseError: '网络检测结果解析失败，请重试',
  secTouchFeedback: '触控与反馈',
  defaultTouchModeTitle: '默认触控模式',
  touchTrackpad: '触控板',
  touchDirect: '直触',
  hapticOff: '关',
  hapticLight: '轻',
  hapticMedium: '中',
  hapticStrong: '强',
  feedbackTrackpadRipple: '触控板点击涟漪',
  feedbackTrackpadHoldRing: '触控板长按光环',
  feedbackTrackpadHaptic: '触控板触感强度',
  feedbackDirectRipple: '直触点击涟漪',
  feedbackDirectHoldRing: '直触长按光环',
  feedbackDirectHaptic: '直触触感强度',
  feedbackNativeTouchHaptic: '原生多点触感',
  feedbackUiHaptic: '按键与菜单触感',
  feedbackScrollWheel: '右侧滚轮条',
  feedbackPanWheel: '放大平移轮盘',
  feedbackThreeFingerIme: '三指轻点呼出键盘',
  feedbackHoldCueWarn: '长按光环与触感同时关闭时，长按右键将无提示',
  secAutoUnlock: '远端自动解锁凭据',
  autoUnlockEmpty: '尚未保存任何电脑的解锁凭据',
  autoUnlockAutoLabel: '锁屏自动解锁',
  autoUnlockPin: 'PIN 码',
  autoUnlockPassword: '密码',
  autoUnlockClear: '删除',
  secGuide: '使用指南',
  guideOpen: '查看手势与连接引导',
  guideTitle: '快速上手',
  guideStep1: '1. 局域网会自动发现电脑；跨网可点右上角 + 扫码或粘贴连接码。',
  guideStep2: '2. 触控板模式单指移动光标、轻点左键、双指轻点右键、双指滑动滚轮、双指捏合缩放。',
  guideStep3: '3. 全屏右上角可打开控制中心，切换显示器、画质、声音、隐私屏与虚拟手柄/键鼠。',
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
  menuSendFiles: '发送文件',
  menuSendPhotos: '发送相册图片',
  menuSendText: '发送文本',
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
  scanInvalidCode: '这不是 Remote Control 连接码、中转码或房间码',
  scanUnavailable: '扫码不可用，请改用手动粘贴连接码',

  hubEnterFullscreen: '进入全屏控制',
  hubDisplays: '显示器',
  hubWindows: '运行中的窗口',
  hubAllApps: '全部',
  hubNoWindows: '当前未检测到可切换的桌面窗口',
  hubCreateVirtualDisplay: '新建虚拟屏',
  hubCloseVirtualDisplay: '关闭虚拟屏',
  hubInstallVdriver: '安装虚拟屏驱动',
  hubVdriverInstalling: '正在安装虚拟屏驱动…',
  hubMoveToMonitor: '移到显示器',
  hubMinimized: '已最小化',
  hubLivePreview: '实时画面',
  hubVdisplayAutoSpec: '适配本机屏幕',
  hubVdisplayCustomSpec: '自定义规格',
  hubVdisplayWidth: '宽度',
  hubVdisplayHeight: '高度',
  hubVdisplayHz: '刷新率',
  hubVdisplayInvalidSpec: '长边需 1280~3840、短边 720~2160、刷新率 60~240 Hz',
  hubVdisplayCreateBtn: '创建虚拟屏',
  hubNoDisplayHint: '电脑当前无物理显示器，可一键创建虚拟显示器。',

  fileIncomingTitle: '收到文件传输请求',
  fileAccept: '接收',
  fileDecline: '拒绝',
  fileSendTitle: '发送文本到 ',
  fileSendTextPlaceholder: '输入要发送的文字或链接…',
  fileSendBtn: '发送',
  fileReceivedTextTitle: '收到远端文本',
  fileTransferSending: '发送中',
  fileTransferReceiving: '接收中',
  fileTransferDone: '传输完成',
  fileTransferFailed: '传输失败',
  fileTargetOffline: '目标电脑当前不在线',
  fileSavedToSandbox: '已保存到应用接收目录',
  fileExportSave: '另存为',

  sessionConnecting: '连接中…',
  sessionWaitingVideo: '正在加载画面…',
  sessionPhaseConnecting: '正在握手连接…',
  sessionPhaseWaitingConsent: '等待电脑端点击允许…',
  sessionPhasePaused: '画面已暂停，正在优化连接…',
  sessionPhaseWaitingFrame: '已连接，等待首帧画面…',
  sessionDisconnected: '连接已断开',
  sessionDisconnect: '断开连接',
  sessionDisconnectConfirm: '再点一次断开连接',
  sessionBackToHub: '概览',
  sessionSwipeBackAgain: '再滑一次断开并返回电脑列表',
  sessionSwipeBackToHubAgain: '再滑一次返回概览',
  sessionReopenUnlock: '解锁电脑',
  sessionKeyboard: '键盘',
  sessionFullKeyboard: '全键盘',
  sessionHideFullKeyboard: '收起全键盘',
  sessionAutoIme: '自动弹出',
  sessionManualIme: '手动弹出',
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
  ccTitle: '控制中心',
  ccDisplaySection: '显示与缩放',
  ccQualitySection: '画质与帧率',
  ccAudioSection: '声音',
  ccSecuritySection: '隐私与安全',
  ccInputSection: '触控与方向',
  ccPeripheralsSection: '游戏外设与工具',
  ccResLabel: '分辨率',
  ccResAuto: '自动',
  ccResNative: '原生',
  ccFpsLabel: '帧率上限',
  ccFpsAuto: '自动',
  ccBitrateLabel: '码率上限',
  ccBitrateAuto: '自动',
  ccYuv444: '文字清晰模式 (4:4:4)',
  ccStatsHud: '常驻实时帧率/延迟角标',
  ccDpiScale: '显示器缩放',
  ccRememberDpi: '记住此电脑缩放',
  ccLocalAudio: '本机声音',
  ccHostAudio: '电脑扬声器',
  ccLosslessAudio: '无损 PCM 音频',
  ccStereoAudio: '立体声',
  ccMonoAudio: '单声道',
  ccPrivacyScreen: '隐私黑屏',
  ccAutoPrivacy: '连接时自动开启隐私屏',
  ccLockOnDisconnect: '断开时自动锁屏',
  ccCtrlAltDel: '发送 Ctrl+Alt+Del',
  ccMacForceQuit: '强制退出 (⌥⌘Esc)',
  ccNativeTouch: '原生多点触控',
  ccOrientation: '屏幕方向',
  ccOrientAuto: '自动',
  ccOrientLandscape: '横屏',
  ccOrientPortrait: '竖屏',
  ccVirtualGamepad: '虚拟手柄',
  ccVirtualKbm: '虚拟键鼠',
  ccInstallGamepadDriver: '安装手柄驱动',
  ccGamepadDriverInstalling: '正在安装手柄驱动…',
  ccSendClipboardNow: '同步本机剪贴板到电脑',
  ccAutoClipboardSync: '自动双向剪贴板同步',
  ccRequestKeyframe: '刷新画面关键帧',
  ccKeyframeRequested: '已请求刷新关键帧',
  ccSecureAttentionSent: '已发送 Ctrl+Alt+Del',
  ccMacForceQuitSent: '已发送强制退出快捷键',
  ccGamepadDriverInstallSent: '已请求安装手柄驱动',
  ccRelayOnlyActive: '仅中转路径',
  zoomReset: '重置缩放',
  unlockTitle: '电脑已锁屏',
  unlockPlaceholder: '输入登录凭据',
  unlockPlaceholderWindows: '输入 Windows PIN 或密码',
  unlockPlaceholderMac: '输入 Mac 登录密码',
  unlockPinMode: 'PIN',
  unlockPasswordMode: '密码',
  unlockRemember: '加密保存凭据',
  unlockAuto: '下次自动解锁',
  unlockSubmit: '解锁',
  unlockSuccess: '已发送解锁指令',
  unlockFailed: '解锁失败，请检查凭据',
  unlockAlreadyUnlocked: '电脑已处于解锁状态',
  unlockDisabled: '电脑端未开启远程解锁',
  unlockRateLimited: '尝试次数过多，请稍后再试',
  unlockTimeout: '等待锁屏响应超时，请重试',
  unlockStillLocked: '解锁失败，请检查 PIN 或密码是否正确',
  unlockInvalid: '凭据格式无效，请重新输入',
  hintRdp: '电脑正处于远程桌面会话，部分画面采集可能受限',
  hintMacPermission: '请在 Mac 系统设置中授予屏幕录制与辅助功能权限',
  hintElevated: '当前聚焦管理员权限窗口，若无法点击请以管理员身份运行被控端',
};

export const EnRcStrings: RcStrings = {
  isEn: true,
  cancel: 'Cancel',
  confirm: 'Confirm',
  save: 'Save',
  retry: 'Retry',
  settings: 'Settings',
  copied: 'Copied',
  close: 'Close',
  done: 'Done',
  clear: 'Clear',

  secThisDevice: 'This Device',
  deviceNameLabel: 'Device Name',
  deviceIdLabel: 'Device ID',
  secAppearance: 'Appearance & Language',
  themeTitle: 'Theme',
  themeSystem: 'Auto',
  themeLight: 'Light',
  themeDark: 'Dark',
  liveGlassTitle: 'Live glass effects',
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
  secPlugins: 'Plugins',
  etSubtitleOff: 'Off',
  etSubtitleOn: 'On',
  etSubtitleUnavailable: 'Plugin library not bundled',
  etRoomName: 'Room name',
  etRoomNamePlaceholder: 'Enter room name',
  etRoomPassword: 'Password',
  etRoomPasswordPlaceholder: 'Enter password',
  etAdvancedNodes: 'Advanced Nodes',
  etNodesSelectedPrefix: '',
  etNodesSelectedSuffix: ' selected',
  etScanQr: 'Scan QR',
  etSaved: 'Saved',
  etFormNeedRoom: 'Enter room name and password, then tap Save.',
  etFormInvalid: 'Enter room name, password, and valid peer addresses.',
  etPublicNodesTitle: 'Public Nodes',
  etCustomNodesTitle: 'Custom Nodes',
  etCustomNodesPlaceholder: 'Space or newline separated, e.g. tcp://example.com:11010',
  etResetNodes: 'Reset',
  etImportTitle: 'Import EasyTier room?',
  etImportMsgPrefix: 'Room: ',
  etImportConfirm: 'Import & Enable',
  etImportedNotice: 'EasyTier room imported and enabled',
  etInvalidRoomNotice: 'Invalid EasyTier room QR code',
  etUnavailableNotice: 'EasyTier plugin library is not bundled in this build',
  netCheckTitle: 'Network Diagnostics',
  netCheckRunning: 'Running diagnostics (~3–5s)…',
  netCheckFailedPrefix: 'Failed: ',
  netCheckStart: 'Run Check',
  netCheckBusy: 'Checking…',
  netCheckRetest: 'Retest',
  netCheckCopyReport: 'Copy Report',
  netCheckParseError: 'Failed to read network check result. Try again.',
  secTouchFeedback: 'Touch & Haptics',
  defaultTouchModeTitle: 'Default Touch Mode',
  touchTrackpad: 'Trackpad',
  touchDirect: 'Direct',
  hapticOff: 'Off',
  hapticLight: 'Light',
  hapticMedium: 'Medium',
  hapticStrong: 'Strong',
  feedbackTrackpadRipple: 'Trackpad Tap Ripple',
  feedbackTrackpadHoldRing: 'Trackpad Hold Ring',
  feedbackTrackpadHaptic: 'Trackpad Haptic',
  feedbackDirectRipple: 'Direct Tap Ripple',
  feedbackDirectHoldRing: 'Direct Hold Ring',
  feedbackDirectHaptic: 'Direct Haptic',
  feedbackNativeTouchHaptic: 'Native Multi-Touch Haptic',
  feedbackUiHaptic: 'UI & Key Haptic',
  feedbackScrollWheel: 'Right Scroll Wheel',
  feedbackPanWheel: 'Zoom Pan Wheel',
  feedbackThreeFingerIme: '3-Finger Tap for Keyboard',
  feedbackHoldCueWarn: 'Both hold ring and haptic are off — right-click hold will have no cue.',
  secAutoUnlock: 'Remote Auto-Unlock Vault',
  autoUnlockEmpty: 'No saved unlock credentials yet',
  autoUnlockAutoLabel: 'Auto-unlock on lock screen',
  autoUnlockPin: 'PIN',
  autoUnlockPassword: 'Password',
  autoUnlockClear: 'Remove',
  secGuide: 'Guide',
  guideOpen: 'View Gestures & Quick Start',
  guideTitle: 'Quick Start',
  guideStep1: '1. LAN computers appear automatically. Tap + (or long-press to scan) for remote codes.',
  guideStep2: '2. Trackpad mode: 1-finger move, tap left-click, 2-finger tap right-click, 2-finger scroll, pinch zoom.',
  guideStep3: '3. Open Control Center in fullscreen for displays, quality, audio, privacy screen, and gamepad/KBM.',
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
  menuSendFiles: 'Send Files',
  menuSendPhotos: 'Send Photos',
  menuSendText: 'Send Text',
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
  scanInvalidCode: 'Not a Remote Control connection, relay, or room QR code',
  scanUnavailable: 'Scan unavailable. Paste a code instead.',

  hubEnterFullscreen: 'Enter Fullscreen',
  hubDisplays: 'Displays',
  hubWindows: 'Running Windows',
  hubAllApps: 'All',
  hubNoWindows: 'No switchable desktop windows detected',
  hubCreateVirtualDisplay: 'New Virtual Display',
  hubCloseVirtualDisplay: 'Close Virtual Display',
  hubInstallVdriver: 'Install Display Driver',
  hubVdriverInstalling: 'Installing display driver…',
  hubMoveToMonitor: 'Move to Display',
  hubMinimized: 'Minimized',
  hubLivePreview: 'Live Preview',
  hubVdisplayAutoSpec: 'Match Device Screen',
  hubVdisplayCustomSpec: 'Custom Spec',
  hubVdisplayWidth: 'Width',
  hubVdisplayHeight: 'Height',
  hubVdisplayHz: 'Refresh Hz',
  hubVdisplayInvalidSpec: 'Long side 1280–3840, short side 720–2160, 60–240 Hz',
  hubVdisplayCreateBtn: 'Create Display',
  hubNoDisplayHint: 'No physical display detected. Create a virtual display to continue.',

  fileIncomingTitle: 'Incoming File Transfer',
  fileAccept: 'Accept',
  fileDecline: 'Decline',
  fileSendTitle: 'Send Text to ',
  fileSendTextPlaceholder: 'Type text or link to send…',
  fileSendBtn: 'Send',
  fileReceivedTextTitle: 'Received Text',
  fileTransferSending: 'Sending',
  fileTransferReceiving: 'Receiving',
  fileTransferDone: 'Completed',
  fileTransferFailed: 'Failed',
  fileTargetOffline: 'Target computer is offline',
  fileSavedToSandbox: 'Saved to app received folder',
  fileExportSave: 'Save As',

  sessionConnecting: 'Connecting…',
  sessionWaitingVideo: 'Loading video…',
  sessionPhaseConnecting: 'Handshaking…',
  sessionPhaseWaitingConsent: 'Waiting for approval on PC…',
  sessionPhasePaused: 'Stream paused while optimizing…',
  sessionPhaseWaitingFrame: 'Connected, waiting for first frame…',
  sessionDisconnected: 'Disconnected',
  sessionDisconnect: 'Disconnect',
  sessionDisconnectConfirm: 'Tap again to disconnect',
  sessionBackToHub: 'Hub',
  sessionSwipeBackAgain: 'Swipe back again to disconnect',
  sessionSwipeBackToHubAgain: 'Swipe back again to return to Hub',
  sessionReopenUnlock: 'Unlock PC',
  sessionKeyboard: 'Keyboard',
  sessionFullKeyboard: 'Full keyboard',
  sessionHideFullKeyboard: 'Hide keys',
  sessionAutoIme: 'Auto IME',
  sessionManualIme: 'Manual IME',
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
  ccTitle: 'Control Center',
  ccDisplaySection: 'Display & Scale',
  ccQualitySection: 'Quality & FPS',
  ccAudioSection: 'Audio',
  ccSecuritySection: 'Privacy & Security',
  ccInputSection: 'Touch & Orientation',
  ccPeripheralsSection: 'Peripherals & Tools',
  ccResLabel: 'Resolution',
  ccResAuto: 'Auto',
  ccResNative: 'Native',
  ccFpsLabel: 'Max FPS',
  ccFpsAuto: 'Auto',
  ccBitrateLabel: 'Max Bitrate',
  ccBitrateAuto: 'Auto',
  ccYuv444: 'Crisp Text (YUV 4:4:4)',
  ccStatsHud: 'Always-On Stats HUD',
  ccDpiScale: 'Display Scale',
  ccRememberDpi: 'Remember Scale for Host',
  ccLocalAudio: 'Local Audio',
  ccHostAudio: 'Host Speakers',
  ccLosslessAudio: 'Lossless PCM Audio',
  ccStereoAudio: 'Stereo',
  ccMonoAudio: 'Mono',
  ccPrivacyScreen: 'Privacy Screen',
  ccAutoPrivacy: 'Auto Privacy on Connect',
  ccLockOnDisconnect: 'Lock Host on Disconnect',
  ccCtrlAltDel: 'Send Ctrl+Alt+Del',
  ccMacForceQuit: 'Force Quit (⌥⌘Esc)',
  ccNativeTouch: 'Native Multi-Touch',
  ccOrientation: 'Orientation',
  ccOrientAuto: 'Auto',
  ccOrientLandscape: 'Landscape',
  ccOrientPortrait: 'Portrait',
  ccVirtualGamepad: 'Virtual Gamepad',
  ccVirtualKbm: 'Virtual KBM',
  ccInstallGamepadDriver: 'Install Gamepad Driver',
  ccGamepadDriverInstalling: 'Installing Gamepad Driver…',
  ccSendClipboardNow: 'Push Local Clipboard to PC',
  ccAutoClipboardSync: 'Auto Bidirectional Clipboard',
  ccRequestKeyframe: 'Refresh Keyframe',
  ccKeyframeRequested: 'Keyframe refresh requested',
  ccSecureAttentionSent: 'Sent Ctrl+Alt+Del',
  ccMacForceQuitSent: 'Sent Force Quit shortcut',
  ccGamepadDriverInstallSent: 'Gamepad driver install requested',
  ccRelayOnlyActive: 'Relay-only path',
  zoomReset: 'Reset Zoom',
  unlockTitle: 'Computer Locked',
  unlockPlaceholder: 'Enter login credential',
  unlockPlaceholderWindows: 'Enter Windows PIN or password',
  unlockPlaceholderMac: 'Enter Mac login password',
  unlockPinMode: 'PIN',
  unlockPasswordMode: 'Password',
  unlockRemember: 'Save Credential',
  unlockAuto: 'Auto-Unlock Next Time',
  unlockSubmit: 'Unlock',
  unlockSuccess: 'Unlock request sent',
  unlockFailed: 'Unlock failed. Check your credential.',
  unlockAlreadyUnlocked: 'Computer is already unlocked',
  unlockDisabled: 'Remote unlock is disabled on the host',
  unlockRateLimited: 'Too many unlock attempts. Try again later.',
  unlockTimeout: 'Timed out waiting for lock screen response',
  unlockStillLocked: 'Still locked. Check your PIN or password.',
  unlockInvalid: 'Invalid credential format',
  hintRdp: 'Host is in an RDP session; capture may be limited.',
  hintMacPermission: 'Grant Screen Recording & Accessibility permissions on Mac.',
  hintElevated: 'Focused window is elevated; run host as admin to click it.',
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
  if (!s.isEn) {
    if (raw === 'Could not open the protected device identity. Unlock this device and retry.') {
      return '无法读取受保护的设备身份。请解锁本机后重试，勿清除应用数据。';
    }
    if (raw === 'File transfer updates delayed; check pending files') return '文件传输更新延迟，请检查待接收文件。';
    if (raw === 'Video surface unavailable') return '视频渲染表面不可用';
    if (raw === 'Switching to H.264') return '正在切换至 H.264 编码';
    if (raw === 'Video decoder failed. Requesting a new keyframe.') return '视频解码异常，正在请求新的关键帧';
    if (raw === 'Audio playback unavailable') return '音频播放不可用';
    if (raw === 'Engine error') return '底层引擎错误';
    if (raw === 'Operation cancelled') return '操作已取消';
    if (raw === 'Cannot schedule operation') return '无法调度该操作，请重试';
    return raw;
  }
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
