import { AppLanguage } from '../model/Models';
import type { MonitorInfo } from '../model/Models';
import {
  KBM_MAX_CONTROLS,
  KBM_MAX_SHARE_BYTES,
  KbmImportErrorCode,
} from '../input/VirtualKbmModels';
import type { KbmStrings } from '../input/VirtualKbmModels';
import { MobileUiStrings } from './MobileUiSpec';

export interface RcStringsData {
  readonly isEn: boolean;

  // Common
  readonly back: string;
  readonly close: string;
  readonly cancel: string;
  readonly confirm: string;
  readonly retry: string;
  readonly settings: string;
  readonly rotateScreen: string;
  readonly savedTick: string;

  // Settings
  readonly secAppearance: string;
  readonly themeTitle: string;
  readonly themeSystem: string;
  readonly themeLight: string;
  readonly themeDark: string;
  readonly langTitle: string;
  readonly langSystem: string;
  readonly langZh: string;
  readonly langEn: string;
  readonly secThisDevice: string;
  readonly deviceNameLabel: string;
  readonly deviceIdLabel: string;
  readonly copyBtn: string;
  readonly copiedTick: string;
  readonly deviceNameFootnote: string;
  readonly secPrimaryRelay: string;
  readonly relayAuto: string;
  readonly relayPrimaryFootnote: string;
  readonly relayAutoFootnote: string;
  readonly secNetwork: string;
  readonly netCheckTitle: string;
  readonly netCheckIdle: string;
  readonly netCheckRunning: string;
  readonly netCheckFailedPrefix: string;
  readonly netCheckStart: string;
  readonly netCheckBusy: string;
  readonly netCheckExpand: string;
  readonly netCheckCollapse: string;
  readonly netCheckRetest: string;
  readonly netCheckCopyReport: string;
  readonly netCheckFootnote: string;
  readonly secAbout: string;
  readonly updIdle: string;
  readonly updChecking: string;
  readonly updUpToDate: string;
  readonly updFoundPrefix: string;
  readonly updDownloadingPrefix: string;
  readonly updReadySuffix: string;
  readonly updFailedPrefix: string;
  readonly updCheckBtn: string;
  readonly updCheckingBtn: string;
  readonly updRecheckBtn: string;
  readonly updNowBtn: string;
  readonly updUpdatingBtn: string;
  readonly updInstallBtn: string;

  // Devices Home
  readonly addComputerDesc: string;
  readonly pullToRefresh: string;
  readonly releaseToRefresh: string;
  readonly scanningLan: string;
  readonly availableComputers: string;
  readonly offlineComputers: string;
  readonly scanningLanEmpty: string;
  readonly unitDevices: string;
  readonly homeFootnote: string;
  readonly initFailedPrefix: string;
  readonly statusAsking: string;
  readonly statusSentRemember: string;
  readonly statusChecking: string;
  readonly statusUnreachable: string;
  readonly statusRefused: string;
  readonly statusOffline: string;
  readonly statusTryingDirect: string;
  readonly statusDirect: string;
  readonly statusLanDirect: string;
  readonly statusRelay: string;
  readonly statusLan: string;
  readonly btnRefuse: string;
  readonly btnAgree: string;
  readonly btnRemember: string;
  readonly menuRename: string;
  readonly menuForget: string;
  readonly menuRemove: string;
  readonly menuRecheck: string;
  readonly addSheetTitle: string;
  readonly scanHeroTitle: string;
  readonly scanHeroSubtitle: string;
  readonly addSheetOr: string;
  readonly pastePlaceholder: string;
  readonly pasteFromClipboard: string;
  readonly btnAdd: string;

  // QR Scanner
  readonly scannerTitle: string;
  readonly scannerTorch: string;
  readonly scannerAlignHint: string;
  readonly scannerInvalidCode: string;
  readonly scannerRecognized: string;
  readonly scannerPhotoPicker: string;
  readonly scannerSwitchPaste: string;
  readonly scannerPermTitle: string;
  readonly scannerPermSubtitle: string;
  readonly scannerPermGrant: string;
  readonly scannerNoQrInPhoto: string;

  // Hub
  readonly hubAllApps: string;
  readonly hubEnterFullscreen: string;
  readonly hubTapFullscreen: string;
  readonly hubMinimized: string;
  readonly hubWaitingWindows: string;
  readonly hubConnecting: string;
  readonly hubWaitingConsent: string;
  readonly hubLoadingFrame: string;
  readonly hubDisconnected: string;
  readonly hubReconnect: string;
  readonly hubWaitingDirect: string;
  readonly hubConnected: string;
  readonly hubConnFailed: string;
  readonly monPrimary: string;
  readonly monScreen: string;
  readonly monVirtual: string;
  readonly monKindPersistent: string;
  readonly monKindTemp: string;
  readonly monKindAuto: string;
  readonly closeVirtualDisplay: string;
  readonly privacyScreen: string;
  readonly privacyActive: string;
  readonly privacyStarting: string;
  readonly privacyStopping: string;
  readonly privacyTimeout: string;
  readonly privacyOnDesc: string;
  readonly privacyOffDesc: string;
  readonly privacyTurnOnBtn: string;
  readonly privacyNoPerm: string;
  readonly privacyAutoEnable: string;
  readonly lockOnDisconnect: string;
  readonly lockOnDisconnectForcedDesc: string;
  readonly createVirtualDisplay: string;

  // Fullscreen
  readonly fsTrackpad: string;
  readonly fsDirectTouch: string;
  readonly fsKeyboard: string;
  readonly fsGamepad: string;
  readonly fsMenu: string;
  readonly gamepadDriverMissing: string;
  readonly gamepadDriverInstalling: string;
  readonly gamepadDriverInstalled: string;
  readonly gamepadDriverFailed: string;
  readonly btnInstallGamepadDriver: string;
  readonly fsDisconnect: string;
  readonly fsDisplay: string;
  readonly fsQuality: string;
  readonly fsResolution: string;
  readonly fsFps: string;
  readonly fsBitrate: string;
  readonly fsAuto: string;
  readonly fsNative: string;
  readonly fsAudio: string;
  readonly fsPhoneSpeaker: string;
  readonly fsPcVolume: string;
  readonly fsLossless: string;
  readonly fsStereo: string;
  readonly fsMono: string;
  readonly fsRelayOnly: string;
  readonly fsStatsHud: string;
  readonly fsVpnDegradeHint: string;
  readonly fsReturnHub: string;

  // Fullscreen Control Center (P2 1+4)
  readonly fsCurrentDisplay: string;
  readonly fsManage: string;
  readonly fsHostSpeaker: string;
  readonly fsStreamToPhone: string;
  readonly fsClipboardAuto: string;
  readonly fsClipboardSend: string;
  readonly fsClipboardUnavailable: string;
  readonly fsNavDisplayTitle: string;
  readonly fsNavDisplaySub: string;
  readonly fsNavDisplaySubMac: string;
  readonly fsNavDisplayTitleMac: string;
  readonly fsNavQualityTitle: string;
  readonly fsNavQualitySub: string;
  readonly fsNavGamepadTitle: string;
  readonly fsNavGamepadSub: string;
  readonly fsNavSecurityTitle: string;
  readonly fsNavSecuritySub: string;
  readonly fsStateOn: string;
  readonly fsStateOff: string;
  readonly fsPrivacyOnShort: string;
  readonly fsSystemControlShort: string;
  readonly fsAllDisplays: string;
  readonly fsCurrentBadge: string;
  readonly fsInUse: string;
  readonly fsSwitch: string;
  readonly fsRemove: string;
  readonly fsBitrateLimit: string;
  readonly fsRelayOnlyTitle: string;
  readonly fsRelayOnlySub: string;
  readonly fsShowStatsHudTitle: string;
  readonly fsAudioSubTitle: string;
  readonly fsAudioCodec: string;
  readonly fsAudioChannel: string;
  readonly fsAudioStd: string;
  readonly fsAudioLosslessShort: string;
  readonly fsShowGamepad: string;
  readonly fsShowGamepadSub: string;
  readonly fsEditGamepadLayout: string;
  readonly fsEditGamepadLayoutHint: string;
  readonly fsGpOpacity: string;
  readonly fsGpButtonHaptic: string;
  readonly fsGpGameRumble: string;
  readonly fsGpHapticStyle: string;
  readonly fsGpStickEdge: string;
  readonly fsGpStickEdgeSub: string;
  readonly fsGpDriverTitle: string;
  readonly fsGpDriverReadySub: string;
  readonly fsGpDriverReadyBadge: string;
  readonly fsGpDriverMissingSub: string;
  readonly fsGpDriverInstallingSub: string;
  readonly fsGpDriverFailedSub: string;
  readonly fsGpDriverUnknownSub: string;
  readonly fsGpDriverOldBadge: string;
  readonly fsPrivacyLockedBadge: string;
  readonly fsPrivacyForcedLockSub: string;
  readonly fsLockOnDiscNormalSub: string;
  readonly fsLockOnDiscMacSub: string;
  readonly fsSendCtrlAltDel: string;
  readonly fsSecurityScreenHint: string;
  readonly fsSentCtrlAltDel: string;
  readonly fsForceQuitMac: string;
  readonly fsSentForceQuitMac: string;
  readonly fsDisconnectRemote: string;

  // Virtual Display & MainActivity
  readonly vdModalTitle: string;
  readonly vdModeAuto: string;
  readonly vdModeCustom: string;
  readonly vdCreateBtn: string;
  readonly vdNoDisplayTitle: string;
  readonly vdNoDisplayMacHint: string;
  readonly vdNoDriverTitle: string;
  readonly vdInstallingDriver: string;
  readonly vdInstallDriverBtn: string;
  readonly vdDriverFailed: string;
  readonly toastBackAgain: string;
  readonly toastRechecking: string;
  readonly incomingAskTitleFmt: string;
  readonly incomingAskSubtitle: string;
}

/** 1-based sequential ordinal among virtual displays in the current monitor list (matching Windows viewer). */
export function virtualMonitorOrdinal(monitors: readonly MonitorInfo[], pos: number): number {
  if (pos < 0 || pos >= monitors.length || !monitors[pos].isVirtual) {
    return 0;
  }
  let count = 0;
  for (let i = 0; i <= pos; i++) {
    if (monitors[i].isVirtual) {
      count++;
    }
  }
  return count;
}

/** 1-based sequential ordinal among physical (non-virtual) displays in the current monitor list. */
export function physicalMonitorOrdinal(monitors: readonly MonitorInfo[], pos: number): number {
  if (pos < 0 || pos >= monitors.length || monitors[pos].isVirtual) {
    return 0;
  }
  let count = 0;
  for (let i = 0; i <= pos; i++) {
    if (!monitors[i].isVirtual) {
      count++;
    }
  }
  return count;
}

export class RcStrings implements RcStringsData {
  readonly isEn: boolean;

  // Common
  readonly back: string;
  readonly close: string;
  readonly cancel: string;
  readonly confirm: string;
  readonly retry: string;
  readonly settings: string;
  readonly rotateScreen: string;
  readonly savedTick: string;

  // Settings
  readonly secAppearance: string;
  readonly themeTitle: string;
  readonly themeSystem: string;
  readonly themeLight: string;
  readonly themeDark: string;
  readonly langTitle: string;
  readonly langSystem: string;
  readonly langZh: string;
  readonly langEn: string;
  readonly secThisDevice: string;
  readonly deviceNameLabel: string;
  readonly deviceIdLabel: string;
  readonly copyBtn: string;
  readonly copiedTick: string;
  readonly deviceNameFootnote: string;
  readonly secPrimaryRelay: string;
  readonly relayAuto: string;
  readonly relayPrimaryFootnote: string;
  readonly relayAutoFootnote: string;
  readonly secNetwork: string;
  readonly netCheckTitle: string;
  readonly netCheckIdle: string;
  readonly netCheckRunning: string;
  readonly netCheckFailedPrefix: string;
  readonly netCheckStart: string;
  readonly netCheckBusy: string;
  readonly netCheckExpand: string;
  readonly netCheckCollapse: string;
  readonly netCheckRetest: string;
  readonly netCheckCopyReport: string;
  readonly netCheckFootnote: string;
  readonly secAbout: string;
  readonly updIdle: string;
  readonly updChecking: string;
  readonly updUpToDate: string;
  readonly updFoundPrefix: string;
  readonly updDownloadingPrefix: string;
  readonly updReadySuffix: string;
  readonly updFailedPrefix: string;
  readonly updCheckBtn: string;
  readonly updCheckingBtn: string;
  readonly updRecheckBtn: string;
  readonly updNowBtn: string;
  readonly updUpdatingBtn: string;
  readonly updInstallBtn: string;

  // Devices Home
  readonly addComputerDesc: string;
  readonly pullToRefresh: string;
  readonly releaseToRefresh: string;
  readonly scanningLan: string;
  readonly availableComputers: string;
  readonly offlineComputers: string;
  readonly scanningLanEmpty: string;
  readonly unitDevices: string;
  readonly homeFootnote: string;
  readonly initFailedPrefix: string;
  readonly statusAsking: string;
  readonly statusSentRemember: string;
  readonly statusChecking: string;
  readonly statusUnreachable: string;
  readonly statusRefused: string;
  readonly statusOffline: string;
  readonly statusTryingDirect: string;
  readonly statusDirect: string;
  readonly statusLanDirect: string;
  readonly statusRelay: string;
  readonly statusLan: string;
  readonly btnRefuse: string;
  readonly btnAgree: string;
  readonly btnRemember: string;
  readonly menuRename: string;
  readonly menuForget: string;
  readonly menuRemove: string;
  readonly menuRecheck: string;
  readonly addSheetTitle: string;
  readonly scanHeroTitle: string;
  readonly scanHeroSubtitle: string;
  readonly addSheetOr: string;
  readonly pastePlaceholder: string;
  readonly pasteFromClipboard: string;
  readonly btnAdd: string;

  // QR Scanner
  readonly scannerTitle: string;
  readonly scannerTorch: string;
  readonly scannerAlignHint: string;
  readonly scannerInvalidCode: string;
  readonly scannerRecognized: string;
  readonly scannerPhotoPicker: string;
  readonly scannerSwitchPaste: string;
  readonly scannerPermTitle: string;
  readonly scannerPermSubtitle: string;
  readonly scannerPermGrant: string;
  readonly scannerNoQrInPhoto: string;

  // Hub
  readonly hubAllApps: string;
  readonly hubEnterFullscreen: string;
  readonly hubTapFullscreen: string;
  readonly hubMinimized: string;
  readonly hubWaitingWindows: string;
  readonly hubConnecting: string;
  readonly hubWaitingConsent: string;
  readonly hubLoadingFrame: string;
  readonly hubDisconnected: string;
  readonly hubReconnect: string;
  readonly hubWaitingDirect: string;
  readonly hubConnected: string;
  readonly hubConnFailed: string;
  readonly monPrimary: string;
  readonly monScreen: string;
  readonly monVirtual: string;
  readonly monKindPersistent: string;
  readonly monKindTemp: string;
  readonly monKindAuto: string;
  readonly closeVirtualDisplay: string;
  readonly privacyScreen: string;
  readonly privacyActive: string;
  readonly privacyStarting: string;
  readonly privacyStopping: string;
  readonly privacyTimeout: string;
  readonly privacyOnDesc: string;
  readonly privacyOffDesc: string;
  readonly privacyTurnOnBtn: string;
  readonly privacyNoPerm: string;
  readonly privacyAutoEnable: string;
  readonly lockOnDisconnect: string;
  readonly lockOnDisconnectForcedDesc: string;
  readonly createVirtualDisplay: string;

  // Fullscreen
  readonly fsTrackpad: string;
  readonly fsDirectTouch: string;
  readonly fsKeyboard: string;
  readonly fsGamepad: string;
  readonly fsMenu: string;
  readonly gamepadDriverMissing: string;
  readonly gamepadDriverInstalling: string;
  readonly gamepadDriverInstalled: string;
  readonly gamepadDriverFailed: string;
  readonly btnInstallGamepadDriver: string;
  readonly fsDisconnect: string;
  readonly fsDisplay: string;
  readonly fsQuality: string;
  readonly fsResolution: string;
  readonly fsFps: string;
  readonly fsBitrate: string;
  readonly fsAuto: string;
  readonly fsNative: string;
  readonly fsAudio: string;
  readonly fsPhoneSpeaker: string;
  readonly fsPcVolume: string;
  readonly fsLossless: string;
  readonly fsStereo: string;
  readonly fsMono: string;
  readonly fsRelayOnly: string;
  readonly fsStatsHud: string;
  readonly fsVpnDegradeHint: string;
  readonly fsReturnHub: string;

  // Fullscreen Control Center (P2 1+4)
  readonly fsCurrentDisplay: string;
  readonly fsManage: string;
  readonly fsHostSpeaker: string;
  readonly fsStreamToPhone: string;
  readonly fsClipboardAuto: string;
  readonly fsClipboardSend: string;
  readonly fsClipboardUnavailable: string;
  readonly fsNavDisplayTitle: string;
  readonly fsNavDisplaySub: string;
  readonly fsNavDisplaySubMac: string;
  readonly fsNavDisplayTitleMac: string;
  readonly fsNavQualityTitle: string;
  readonly fsNavQualitySub: string;
  readonly fsNavGamepadTitle: string;
  readonly fsNavGamepadSub: string;
  readonly fsNavSecurityTitle: string;
  readonly fsNavSecuritySub: string;
  readonly fsStateOn: string;
  readonly fsStateOff: string;
  readonly fsPrivacyOnShort: string;
  readonly fsSystemControlShort: string;
  readonly fsAllDisplays: string;
  readonly fsCurrentBadge: string;
  readonly fsInUse: string;
  readonly fsSwitch: string;
  readonly fsRemove: string;
  readonly fsBitrateLimit: string;
  readonly fsRelayOnlyTitle: string;
  readonly fsRelayOnlySub: string;
  readonly fsShowStatsHudTitle: string;
  readonly fsAudioSubTitle: string;
  readonly fsAudioCodec: string;
  readonly fsAudioChannel: string;
  readonly fsAudioStd: string;
  readonly fsAudioLosslessShort: string;
  readonly fsShowGamepad: string;
  readonly fsShowGamepadSub: string;
  readonly fsEditGamepadLayout: string;
  readonly fsEditGamepadLayoutHint: string;
  readonly fsGpOpacity: string;
  readonly fsGpButtonHaptic: string;
  readonly fsGpGameRumble: string;
  readonly fsGpHapticStyle: string;
  readonly fsGpStickEdge: string;
  readonly fsGpStickEdgeSub: string;
  readonly fsGpDriverTitle: string;
  readonly fsGpDriverReadySub: string;
  readonly fsGpDriverReadyBadge: string;
  readonly fsGpDriverMissingSub: string;
  readonly fsGpDriverInstallingSub: string;
  readonly fsGpDriverFailedSub: string;
  readonly fsGpDriverUnknownSub: string;
  readonly fsGpDriverOldBadge: string;
  readonly fsPrivacyLockedBadge: string;
  readonly fsPrivacyForcedLockSub: string;
  readonly fsLockOnDiscNormalSub: string;
  readonly fsLockOnDiscMacSub: string;
  readonly fsSendCtrlAltDel: string;
  readonly fsSecurityScreenHint: string;
  readonly fsSentCtrlAltDel: string;
  readonly fsForceQuitMac: string;
  readonly fsSentForceQuitMac: string;
  readonly fsDisconnectRemote: string;

  // Virtual Display & MainActivity
  readonly vdModalTitle: string;
  readonly vdModeAuto: string;
  readonly vdModeCustom: string;
  readonly vdCreateBtn: string;
  readonly vdNoDisplayTitle: string;
  readonly vdNoDisplayMacHint: string;
  readonly vdNoDriverTitle: string;
  readonly vdInstallingDriver: string;
  readonly vdInstallDriverBtn: string;
  readonly vdDriverFailed: string;
  readonly toastBackAgain: string;
  readonly toastRechecking: string;
  readonly incomingAskTitleFmt: string;
  readonly incomingAskSubtitle: string;

  constructor(data: RcStringsData) {
    this.isEn = data.isEn;

    this.back = data.back;
    this.close = data.close;
    this.cancel = data.cancel;
    this.confirm = data.confirm;
    this.retry = data.retry;
    this.settings = data.settings;
    this.rotateScreen = data.rotateScreen;
    this.savedTick = data.savedTick;

    this.secAppearance = data.secAppearance;
    this.themeTitle = data.themeTitle;
    this.themeSystem = data.themeSystem;
    this.themeLight = data.themeLight;
    this.themeDark = data.themeDark;
    this.langTitle = data.langTitle;
    this.langSystem = data.langSystem;
    this.langZh = data.langZh;
    this.langEn = data.langEn;
    this.secThisDevice = data.secThisDevice;
    this.deviceNameLabel = data.deviceNameLabel;
    this.deviceIdLabel = data.deviceIdLabel;
    this.copyBtn = data.copyBtn;
    this.copiedTick = data.copiedTick;
    this.deviceNameFootnote = data.deviceNameFootnote;
    this.secPrimaryRelay = data.secPrimaryRelay;
    this.relayAuto = data.relayAuto;
    this.relayPrimaryFootnote = data.relayPrimaryFootnote;
    this.relayAutoFootnote = data.relayAutoFootnote;
    this.secNetwork = data.secNetwork;
    this.netCheckTitle = data.netCheckTitle;
    this.netCheckIdle = data.netCheckIdle;
    this.netCheckRunning = data.netCheckRunning;
    this.netCheckFailedPrefix = data.netCheckFailedPrefix;
    this.netCheckStart = data.netCheckStart;
    this.netCheckBusy = data.netCheckBusy;
    this.netCheckExpand = data.netCheckExpand;
    this.netCheckCollapse = data.netCheckCollapse;
    this.netCheckRetest = data.netCheckRetest;
    this.netCheckCopyReport = data.netCheckCopyReport;
    this.netCheckFootnote = data.netCheckFootnote;
    this.secAbout = data.secAbout;
    this.updIdle = data.updIdle;
    this.updChecking = data.updChecking;
    this.updUpToDate = data.updUpToDate;
    this.updFoundPrefix = data.updFoundPrefix;
    this.updDownloadingPrefix = data.updDownloadingPrefix;
    this.updReadySuffix = data.updReadySuffix;
    this.updFailedPrefix = data.updFailedPrefix;
    this.updCheckBtn = data.updCheckBtn;
    this.updCheckingBtn = data.updCheckingBtn;
    this.updRecheckBtn = data.updRecheckBtn;
    this.updNowBtn = data.updNowBtn;
    this.updUpdatingBtn = data.updUpdatingBtn;
    this.updInstallBtn = data.updInstallBtn;

    this.addComputerDesc = data.addComputerDesc;
    this.pullToRefresh = data.pullToRefresh;
    this.releaseToRefresh = data.releaseToRefresh;
    this.scanningLan = data.scanningLan;
    this.availableComputers = data.availableComputers;
    this.offlineComputers = data.offlineComputers;
    this.scanningLanEmpty = data.scanningLanEmpty;
    this.unitDevices = data.unitDevices;
    this.homeFootnote = data.homeFootnote;
    this.initFailedPrefix = data.initFailedPrefix;
    this.statusAsking = data.statusAsking;
    this.statusSentRemember = data.statusSentRemember;
    this.statusChecking = data.statusChecking;
    this.statusUnreachable = data.statusUnreachable;
    this.statusRefused = data.statusRefused;
    this.statusOffline = data.statusOffline;
    this.statusTryingDirect = data.statusTryingDirect;
    this.statusDirect = data.statusDirect;
    this.statusLanDirect = data.statusLanDirect;
    this.statusRelay = data.statusRelay;
    this.statusLan = data.statusLan;
    this.btnRefuse = data.btnRefuse;
    this.btnAgree = data.btnAgree;
    this.btnRemember = data.btnRemember;
    this.menuRename = data.menuRename;
    this.menuForget = data.menuForget;
    this.menuRemove = data.menuRemove;
    this.menuRecheck = data.menuRecheck;
    this.addSheetTitle = data.addSheetTitle;
    this.scanHeroTitle = data.scanHeroTitle;
    this.scanHeroSubtitle = data.scanHeroSubtitle;
    this.addSheetOr = data.addSheetOr;
    this.pastePlaceholder = data.pastePlaceholder;
    this.pasteFromClipboard = data.pasteFromClipboard;
    this.btnAdd = data.btnAdd;

    this.scannerTitle = data.scannerTitle;
    this.scannerTorch = data.scannerTorch;
    this.scannerAlignHint = data.scannerAlignHint;
    this.scannerInvalidCode = data.scannerInvalidCode;
    this.scannerRecognized = data.scannerRecognized;
    this.scannerPhotoPicker = data.scannerPhotoPicker;
    this.scannerSwitchPaste = data.scannerSwitchPaste;
    this.scannerPermTitle = data.scannerPermTitle;
    this.scannerPermSubtitle = data.scannerPermSubtitle;
    this.scannerPermGrant = data.scannerPermGrant;
    this.scannerNoQrInPhoto = data.scannerNoQrInPhoto;

    this.hubAllApps = data.hubAllApps;
    this.hubEnterFullscreen = data.hubEnterFullscreen;
    this.hubTapFullscreen = data.hubTapFullscreen;
    this.hubMinimized = data.hubMinimized;
    this.hubWaitingWindows = data.hubWaitingWindows;
    this.hubConnecting = data.hubConnecting;
    this.hubWaitingConsent = data.hubWaitingConsent;
    this.hubLoadingFrame = data.hubLoadingFrame;
    this.hubDisconnected = data.hubDisconnected;
    this.hubReconnect = data.hubReconnect;
    this.hubWaitingDirect = data.hubWaitingDirect;
    this.hubConnected = data.hubConnected;
    this.hubConnFailed = data.hubConnFailed;
    this.monPrimary = data.monPrimary;
    this.monScreen = data.monScreen;
    this.monVirtual = data.monVirtual;
    this.monKindPersistent = data.monKindPersistent;
    this.monKindTemp = data.monKindTemp;
    this.monKindAuto = data.monKindAuto;
    this.closeVirtualDisplay = data.closeVirtualDisplay;
    this.privacyScreen = data.privacyScreen;
    this.privacyActive = data.privacyActive;
    this.privacyStarting = data.privacyStarting;
    this.privacyStopping = data.privacyStopping;
    this.privacyTimeout = data.privacyTimeout;
    this.privacyOnDesc = data.privacyOnDesc;
    this.privacyOffDesc = data.privacyOffDesc;
    this.privacyTurnOnBtn = data.privacyTurnOnBtn;
    this.privacyNoPerm = data.privacyNoPerm;
    this.privacyAutoEnable = data.privacyAutoEnable;
    this.lockOnDisconnect = data.lockOnDisconnect;
    this.lockOnDisconnectForcedDesc = data.lockOnDisconnectForcedDesc;
    this.createVirtualDisplay = data.createVirtualDisplay;

    this.fsTrackpad = data.fsTrackpad;
    this.fsDirectTouch = data.fsDirectTouch;
    this.fsKeyboard = data.fsKeyboard;
    this.fsGamepad = data.fsGamepad;
    this.fsMenu = data.fsMenu;
    this.gamepadDriverMissing = data.gamepadDriverMissing;
    this.gamepadDriverInstalling = data.gamepadDriverInstalling;
    this.gamepadDriverInstalled = data.gamepadDriverInstalled;
    this.gamepadDriverFailed = data.gamepadDriverFailed;
    this.btnInstallGamepadDriver = data.btnInstallGamepadDriver;
    this.fsDisconnect = data.fsDisconnect;
    this.fsDisplay = data.fsDisplay;
    this.fsQuality = data.fsQuality;
    this.fsResolution = data.fsResolution;
    this.fsFps = data.fsFps;
    this.fsBitrate = data.fsBitrate;
    this.fsAuto = data.fsAuto;
    this.fsNative = data.fsNative;
    this.fsAudio = data.fsAudio;
    this.fsPhoneSpeaker = data.fsPhoneSpeaker;
    this.fsPcVolume = data.fsPcVolume;
    this.fsLossless = data.fsLossless;
    this.fsStereo = data.fsStereo;
    this.fsMono = data.fsMono;
    this.fsRelayOnly = data.fsRelayOnly;
    this.fsStatsHud = data.fsStatsHud;
    this.fsVpnDegradeHint = data.fsVpnDegradeHint;
    this.fsReturnHub = data.fsReturnHub;

    this.fsCurrentDisplay = data.fsCurrentDisplay;
    this.fsManage = data.fsManage;
    this.fsHostSpeaker = data.fsHostSpeaker;
    this.fsStreamToPhone = data.fsStreamToPhone;
    this.fsClipboardAuto = data.fsClipboardAuto;
    this.fsClipboardSend = data.fsClipboardSend;
    this.fsClipboardUnavailable = data.fsClipboardUnavailable;
    this.fsNavDisplayTitle = data.fsNavDisplayTitle;
    this.fsNavDisplaySub = data.fsNavDisplaySub;
    this.fsNavDisplaySubMac = data.fsNavDisplaySubMac;
    this.fsNavDisplayTitleMac = data.fsNavDisplayTitleMac;
    this.fsNavQualityTitle = data.fsNavQualityTitle;
    this.fsNavQualitySub = data.fsNavQualitySub;
    this.fsNavGamepadTitle = data.fsNavGamepadTitle;
    this.fsNavGamepadSub = data.fsNavGamepadSub;
    this.fsNavSecurityTitle = data.fsNavSecurityTitle;
    this.fsNavSecuritySub = data.fsNavSecuritySub;
    this.fsStateOn = data.fsStateOn;
    this.fsStateOff = data.fsStateOff;
    this.fsPrivacyOnShort = data.fsPrivacyOnShort;
    this.fsSystemControlShort = data.fsSystemControlShort;
    this.fsAllDisplays = data.fsAllDisplays;
    this.fsCurrentBadge = data.fsCurrentBadge;
    this.fsInUse = data.fsInUse;
    this.fsSwitch = data.fsSwitch;
    this.fsRemove = data.fsRemove;
    this.fsBitrateLimit = data.fsBitrateLimit;
    this.fsRelayOnlyTitle = data.fsRelayOnlyTitle;
    this.fsRelayOnlySub = data.fsRelayOnlySub;
    this.fsShowStatsHudTitle = data.fsShowStatsHudTitle;
    this.fsAudioSubTitle = data.fsAudioSubTitle;
    this.fsAudioCodec = data.fsAudioCodec;
    this.fsAudioChannel = data.fsAudioChannel;
    this.fsAudioStd = data.fsAudioStd;
    this.fsAudioLosslessShort = data.fsAudioLosslessShort;
    this.fsShowGamepad = data.fsShowGamepad;
    this.fsShowGamepadSub = data.fsShowGamepadSub;
    this.fsEditGamepadLayout = data.fsEditGamepadLayout;
    this.fsEditGamepadLayoutHint = data.fsEditGamepadLayoutHint;
    this.fsGpOpacity = data.fsGpOpacity;
    this.fsGpButtonHaptic = data.fsGpButtonHaptic;
    this.fsGpGameRumble = data.fsGpGameRumble;
    this.fsGpHapticStyle = data.fsGpHapticStyle;
    this.fsGpStickEdge = data.fsGpStickEdge;
    this.fsGpStickEdgeSub = data.fsGpStickEdgeSub;
    this.fsGpDriverTitle = data.fsGpDriverTitle;
    this.fsGpDriverReadySub = data.fsGpDriverReadySub;
    this.fsGpDriverReadyBadge = data.fsGpDriverReadyBadge;
    this.fsGpDriverMissingSub = data.fsGpDriverMissingSub;
    this.fsGpDriverInstallingSub = data.fsGpDriverInstallingSub;
    this.fsGpDriverFailedSub = data.fsGpDriverFailedSub;
    this.fsGpDriverUnknownSub = data.fsGpDriverUnknownSub;
    this.fsGpDriverOldBadge = data.fsGpDriverOldBadge;
    this.fsPrivacyLockedBadge = data.fsPrivacyLockedBadge;
    this.fsPrivacyForcedLockSub = data.fsPrivacyForcedLockSub;
    this.fsLockOnDiscNormalSub = data.fsLockOnDiscNormalSub;
    this.fsLockOnDiscMacSub = data.fsLockOnDiscMacSub;
    this.fsSendCtrlAltDel = data.fsSendCtrlAltDel;
    this.fsSecurityScreenHint = data.fsSecurityScreenHint;
    this.fsSentCtrlAltDel = data.fsSentCtrlAltDel;
    this.fsForceQuitMac = data.fsForceQuitMac;
    this.fsSentForceQuitMac = data.fsSentForceQuitMac;
    this.fsDisconnectRemote = data.fsDisconnectRemote;

    this.vdModalTitle = data.vdModalTitle;
    this.vdModeAuto = data.vdModeAuto;
    this.vdModeCustom = data.vdModeCustom;
    this.vdCreateBtn = data.vdCreateBtn;
    this.vdNoDisplayTitle = data.vdNoDisplayTitle;
    this.vdNoDisplayMacHint = data.vdNoDisplayMacHint;
    this.vdNoDriverTitle = data.vdNoDriverTitle;
    this.vdInstallingDriver = data.vdInstallingDriver;
    this.vdInstallDriverBtn = data.vdInstallDriverBtn;
    this.vdDriverFailed = data.vdDriverFailed;
    this.toastBackAgain = data.toastBackAgain;
    this.toastRechecking = data.toastRechecking;
    this.incomingAskTitleFmt = data.incomingAskTitleFmt;
    this.incomingAskSubtitle = data.incomingAskSubtitle;
  }

  get ccNativeTouch(): string {
    const label = MobileUiStrings['session.ccNativeTouch'];
    return this.isEn ? label.en : label.zh;
  }

  get ccFiles(): string {
    const label = MobileUiStrings['session.ccFiles'];
    return this.isEn ? label.en : label.zh;
  }

  get ccClipboard(): string {
    const label = MobileUiStrings['session.ccClipboard'];
    return this.isEn ? label.en : label.zh;
  }

  get hevcRetryConnection(): string {
    return this.isEn ? 'HEVC decoding is unavailable. Try reconnecting.' : 'HEVC 解码不可用，请重试连接';
  }

  get unlockCredSaved(): string {
    return this.isEn ? 'Unlock credential saved securely' : '已加密保存解锁凭据';
  }

  get unlockCredSaveFailed(): string {
    return this.isEn ? 'Failed to save unlock credential' : '保存解锁凭据失败';
  }

  get unlockCredCleared(): string {
    return this.isEn ? 'Unlock credential cleared' : '已清除解锁凭据';
  }

  get unlockCredMissing(): string {
    return this.isEn ? 'No unlock credential saved for this device' : '尚未为该设备保存解锁凭据';
  }

  unlockResultError(reasonCode: number): string {
    switch (reasonCode) {
      case 2:
        return this.isEn
          ? 'Host does not support remote auto-unlock (requires background service)'
          : '被控端不支持远程自动解锁（需安装后台服务）';
      case 3:
        return this.isEn ? 'Unlock rate-limited, try again shortly' : '解锁尝试过于频繁，请稍后重试';
      case 4:
        return this.isEn ? 'Lock screen did not respond in time' : '等待锁屏输入框超时';
      case 5:
        return this.isEn
          ? 'Unlock failed — check your PIN or password'
          : '自动解锁未成功，请核对 PIN 或密码';
      default:
        return this.isEn ? 'Unlock failed' : '远程解锁失败';
    }
  }

  // Privacy Mode
  get privacyModeLabel(): string {
    return this.isEn ? 'Privacy Mode' : '隐私方式';
  }
  get privacyModeSwitchHint(): string {
    return this.isEn ? 'Turn off to switch' : '关闭隐私屏后可切换';
  }
  get privacyModeOverlay(): string {
    return this.isEn ? 'Black Overlay' : '黑屏遮罩';
  }
  get privacyModePhysical(): string {
    return this.isEn ? 'Physical Off' : '物理熄屏';
  }
  get privacyModeOverlayDesc(): string {
    return this.isEn
      ? 'Covers screen in black & hides cursor; keeps display layout, best compatibility'
      : '叠加黑幕并隐藏光标，不改显示器布局，兼容性最好';
  }
  get privacyModePhysicalDesc(): string {
    return this.isEn
      ? 'Switches to virtual display & disconnects physical monitors; falls back to overlay if unavailable'
      : '切到虚拟屏并断开本地物理屏，不可用时自动回退遮罩';
  }

  // Touch & Feedback Matrix
  get secTouchFeedback(): string {
    return this.isEn ? 'Touch & Feedback' : '触控与反馈';
  }
  get fbColMode(): string {
    return this.isEn ? 'Mode' : '操作方式';
  }
  get fbColRipple(): string {
    return this.isEn ? 'Ripple' : '波纹';
  }
  get fbColHoldRing(): string {
    return this.isEn ? 'Hold Ring' : '长按圈';
  }
  get fbColHaptic(): string {
    return this.isEn ? 'Haptic' : '震动';
  }
  get fbRowTrackpad(): string {
    return this.isEn ? 'Trackpad' : '触控板';
  }
  get fbRowDirect(): string {
    return this.isEn ? 'Direct Touch' : '模拟直触';
  }
  get fbRowNative(): string {
    return this.isEn ? 'Native Touch' : '原生多点';
  }
  get fbRowKeysWheel(): string {
    return this.isEn ? 'Keys & Wheel' : '键盘与滚轮';
  }
  get fbRowUi(): string {
    return this.isEn ? 'UI Controls' : '界面按钮';
  }
  get fbToggleOn(): string {
    return this.isEn ? 'On' : '开';
  }
  get fbToggleOff(): string {
    return this.isEn ? 'Off' : '关';
  }
  get fbHapticOff(): string {
    return this.isEn ? 'Off' : '无';
  }
  get fbHapticLight(): string {
    return this.isEn ? 'Light' : '轻';
  }
  get fbHapticMedium(): string {
    return this.isEn ? 'Med' : '中';
  }
  get fbHapticStrong(): string {
    return this.isEn ? 'Strong' : '强';
  }
  get fbNativeNote(): string {
    return this.isEn
      ? 'Native multi-touch circles are drawn by Windows and are not controlled here.'
      : '原生多点触控的画面圆圈由 Windows 系统绘制，不受此处控制';
  }
  get fbHoldCueWarning(): string {
    return this.isEn
      ? 'Long-press right-click currently has no visual or haptic cue.'
      : '长按右键当前无视觉和震动提示';
  }
  get fbResetDefault(): string {
    return this.isEn ? 'Reset' : '恢复默认';
  }
  get fbNavSubtitle(): string {
    return this.isEn ? 'Ripple · hold ring · haptic strength' : '波纹 · 长按圈 · 震动强度';
  }
  get fbScrollWheelTitle(): string {
    return this.isEn ? 'Floating Scroll Wheel' : '悬浮滚轮';
  }
  get fbScrollWheelSubtitle(): string {
    return this.isEn ? 'Bottom-right one-handed scroll wheel' : '右下角单手滚动轮盘';
  }
  get fbPanWheelTitle(): string {
    return this.isEn ? 'Zoom Pan Wheel' : '缩放平移轮盘';
  }
  get fbPanWheelSubtitle(): string {
    return this.isEn ? 'Bottom-left pan joystick when zoomed in Trackpad mode' : '触控板放大时显示左下角平移摇杆';
  }
  get fbThreeFingerAutoImeTitle(): string {
    return this.isEn ? '3/4-Finger Tap System Keyboard' : '三指 / 四指轻点弹出系统键盘';
  }
  get fbThreeFingerAutoImeSubtitle(): string {
    return this.isEn
      ? 'Also open system keyboard in Direct & Trackpad modes (4-finger avoids system screenshot; off: toolbar only)'
      : '直触与触控板模式下同步弹出系统键盘，支持四指避开系统截屏（关闭仅展开工具栏）';
  }
  get fbTapTextAutoImeTitle(): string {
    return this.isEn ? 'Auto-Open Keyboard on Text Tap' : '点击输入框自动弹出系统键盘';
  }
  get fbTapTextAutoImeSubtitle(): string {
    return this.isEn
      ? 'Open the system keyboard automatically when tapping a remote text field (off by default)'
      : '点击远程文本输入区域时自动弹出系统键盘（默认关闭）';
  }
  get fbAppearanceTitle(): string {
    return this.isEn ? 'Appearance' : '界面外观';
  }
  get fbCapsuleSizeTitle(): string {
    return this.isEn ? 'Capsule Size' : '胶囊大小';
  }
  get fbCapsuleSizeSmall(): string {
    return this.isEn ? 'Small' : '小';
  }
  get fbCapsuleSizeMedium(): string {
    return this.isEn ? 'Medium' : '中';
  }
  get fbCapsuleSizeLarge(): string {
    return this.isEn ? 'Large' : '大';
  }
  get fbGlassTranslucencyTitle(): string {
    return this.isEn ? 'Background Translucency' : '背景通透度';
  }
  get fbGlassBlurTitle(): string {
    return this.isEn ? 'Glass Blur' : '背景磨砂';
  }

  // File transfer
  fileSendTo(count: number): string {
    return this.isEn ? `Send to a computer (${count})` : `发送 ${count} 项到电脑`;
  }
  get fileOffline(): string {
    return this.isEn ? 'No online computers found yet' : '暂未发现在线电脑';
  }
  get fileRefresh(): string {
    return this.isEn ? 'Refresh' : '刷新';
  }
  get fileSend(): string {
    return this.isEn ? 'Files' : '文件';
  }
  get textTile(): string {
    return this.isEn ? 'Text' : '文字';
  }
  get textSend(): string {
    return this.isEn ? 'Send' : '发送';
  }
  textSendTo(name: string): string {
    return this.isEn ? `Send text to ${name}` : `发文字给 ${name}`;
  }
  get textChooseTarget(): string {
    return this.isEn ? 'Send text to a computer' : '发送文字到电脑';
  }
  get textInvalid(): string {
    return this.isEn ? 'Enter valid text up to 64 KiB' : '请输入有效文字，最多 64 KiB';
  }
  get textOpenLink(): string {
    return this.isEn ? 'Open link' : '打开链接';
  }
  get textReceived(): string {
    return this.isEn ? 'Incoming text' : '收到文字';
  }
  textFrom(name: string): string {
    return this.isEn ? `Text from ${name}` : `${name} 发来文字`;
  }
  get textInputPlaceholder(): string {
    return this.isEn ? 'Enter text or link to send' : '输入要发送的文字或链接';
  }
  get textTapToPreview(): string {
    return this.isEn ? 'Tap to preview' : '点按查看全文';
  }
  get textPreviewTitle(): string {
    return this.isEn ? 'Received text' : '收到的文字';
  }
  get textActionFailed(): string {
    return this.isEn ? 'Action failed. Try again.' : '操作失败，请重试';
  }
  get textReceiptFailed(): string {
    return this.isEn ? 'Could not send receipt' : '未能确认收件';
  }
  get fileIncomingSection(): string {
    return this.isEn ? 'Transfers' : '收发记录';
  }
  get fileClearFinished(): string {
    return this.isEn ? 'Clear' : '清空';
  }
  get fileConfirmCountdown(): string {
    return this.isEn ? 'Expires in 30s' : '30 秒后自动取消';
  }
  get fileChooseDeviceHint(): string {
    return this.isEn ? 'Choose an online computer' : '选择一台在线电脑';
  }
  get filePreparing(): string {
    return this.isEn ? 'Preparing...' : '准备中…';
  }
  get fileRunning(): string {
    return this.isEn ? 'Transferring' : '传输中';
  }
  get fileReconnecting(): string {
    return this.isEn ? 'Reconnecting...' : '正在重连…';
  }
  get fileComplete(): string {
    return this.isEn ? 'Completed' : '已完成';
  }
  get fileCancelled(): string {
    return this.isEn ? 'Cancelled' : '已取消';
  }
  fileOpenFailed(reason: string | null): string {
    return this.isEn ? `Cannot open: ${reason}` : `无法打开：${reason}`;
  }
  get fileNoViewer(): string {
    return this.isEn
      ? 'No app can open this item. Find it in Files.'
      : '没有应用可打开此项，请在系统文件管理器中查看';
  }
  get fileOpen(): string {
    return this.isEn ? 'Open' : '打开';
  }
  get fileNoItems(): string {
    return this.isEn ? 'Nothing to send' : '没有可发送的内容';
  }
  get fileUnreadable(): string {
    return this.isEn ? 'Cannot read selected files' : '无法读取所选文件';
  }
  fileSkipped(count: number): string {
    return this.isEn ? `Skipped: ${count} unreadable` : `跳过 ${count} 个无法读取的文件`;
  }
  get fileCacheError(): string {
    return this.isEn ? 'Cannot create a temporary folder' : '无法创建缓存目录';
  }
  get fileStartError(): string {
    return this.isEn ? 'Could not start the transfer' : '未能启动文件传输';
  }
  get fileFailed(): string {
    return this.isEn ? 'Transfer failed' : '传输失败';
  }
  fileTransferError(reason: string | null): string {
    if (reason === null || reason.trim().length === 0) {
      return this.fileFailed;
    }
    return this.isEn ? `${this.fileFailed}: ${reason}` : `${this.fileFailed}：${reason}`;
  }
  fileSaveError(reason: string | null): string {
    return this.isEn ? `Save failed: ${reason}` : `保存失败：${reason}`;
  }
  get fileOpenFolder(): string {
    return this.isEn ? 'Folder' : '打开目录';
  }
  fileOpenFolderFailed(dirPath: string): string {
    return this.isEn ? `Saved to: ${dirPath}` : `接收目录：${dirPath}`;
  }
  get fileSending(): string {
    return this.isEn ? 'Transferring' : '正在传输';
  }
  get fileNotification(): string {
    return this.isEn ? 'Transfer in progress' : '传输中';
  }
  get fileTargetOffline(): string {
    return this.isEn ? 'This computer is offline. Turn it on before sending.' : '目标电脑未在线，请开机后再发';
  }
  get fileTargetNotConnected(): string {
    return this.isEn ? 'Not connected to this computer yet. Try again.' : '当前未连上目标电脑，请稍后重试';
  }
  fileTargetUnavailable(status: string): string {
    return status === 'offline' ? this.fileTargetOffline : this.fileTargetNotConnected;
  }
  get pasteEmptyError(): string {
    return this.isEn
      ? 'Please paste a connection code or relay code first'
      : '请先粘贴连接码或自建中转码';
  }
  get pasteParseError(): string {
    return this.isEn ? 'Failed to parse code' : '解析失败';
  }
  localizeNativeMessage(raw: string): string {
    if (!this.isEn) {
      return raw;
    }
    if (raw === '连接码已识别，正在与对方握手…') {
      return 'Connection code recognized, handshaking...';
    }
    if (raw === '连接码已识别。中转未响应，正在尝试直连电脑…') {
      return 'Relay unreachable; trying direct connection...';
    }
    if (raw === '连接码已识别，但中转未响应，也没有可用的直连地址。请让两台设备连同一 Wi-Fi，或检查中转网络后重试。') {
      return 'Relay unreachable and no direct address available. Connect both devices to the same Wi-Fi or check the relay network.';
    }
    if (raw.startsWith('中转未接受该连接码') || raw.startsWith('中转未找到有效邀请')) {
      return 'Relay rejected the connection code (used, expired, or device removed from relay). Confirm the PC is still on this relay and generate a new code.';
    }
    const relayHandshakePrefix: string = '连接码已识别，但中转握手失败：';
    if (raw.startsWith(relayHandshakePrefix)) {
      return `Connection code recognized, but relay handshake failed: ${raw.slice(relayHandshakePrefix.length)}`;
    }
    if (raw === '对方已把这台设备从设备列表中删除') {
      return 'The computer removed this device from its list';
    }
    if (raw === '连接码已过期（超过 1 小时），请在对方重新复制') {
      return 'Connection code expired (> 1 hour). Copy a new one on the PC.';
    }
    if (raw === '连接码已被其他设备使用，请在对方重新复制') {
      return 'Connection code was already used. Copy a new one on the PC.';
    }
    if (raw === '连接码无效或对方软件已重启，请重新复制') {
      return 'Connection code is invalid or the computer restarted. Copy a new one.';
    }
    return raw;
  }
  get fileReceiveTitle(): string {
    return this.isEn ? 'Accept these files?' : '接收这些文件？';
  }
  get fileReceive(): string {
    return this.isEn ? 'Receive' : '接收';
  }
  get fileInstall(): string {
    return this.isEn ? 'Install' : '安装';
  }
  filePendingSummary(name: string, count: number, size: string): string {
    return this.isEn ? `${name} · ${count} to receive · ${size}` : `${name} · 待收 ${count} 项 · ${size}`;
  }
  fileReceived(name: string): string {
    return this.isEn ? `Received: ${name}` : `已接收：${name}`;
  }

  countDevices(n: number): string {
    return this.isEn ? `${n}` : `${n} ${this.unitDevices}`;
  }
  incomingAskTitle(name: string): string {
    return (this.isEn
      ? MobileUiStrings['devices.incomingAskTitle'].en
      : MobileUiStrings['devices.incomingAskTitle'].zh).replace('{name}', () => name);
  }
  monitorTitle(
    index: number,
    primary: boolean,
    isVirtual: boolean,
    virtualOrdinal: number,
    physicalOrdinal: number = 0,
  ): string {
    if (isVirtual) {
      return virtualOrdinal > 0 ? `${this.monVirtual} ${virtualOrdinal}` : `${this.monVirtual} ${index + 1}`;
    }
    const num: number = physicalOrdinal > 0 ? physicalOrdinal : index + 1;
    if (primary) {
      return `${this.monPrimary} ${num}`;
    }
    return `${this.monScreen} ${num}`;
  }
  monitorTitleAt(monitors: readonly MonitorInfo[], position: number): string {
    if (position < 0 || position >= monitors.length) {
      return '';
    }
    const cur: MonitorInfo = monitors[position];
    return this.monitorTitle(
      cur.index,
      cur.primary,
      cur.isVirtual,
      virtualMonitorOrdinal(monitors, position),
      physicalMonitorOrdinal(monitors, position),
    );
  }
  monitorKind(kind: number): string {
    switch (kind) {
      case 1:
        return this.monKindPersistent;
      case 2:
        return this.monKindTemp;
      case 3:
        return this.monKindAuto;
      default:
        return '';
    }
  }

  get kbmStrings(): KbmStrings {
    return this.isEn ? EnKbmStrings : ZhKbmStrings;
  }
}

export type AppStrings = RcStrings;

export function kbmRedo(strings: KbmStrings): string {
  return strings.isEn ? 'Redo' : '重做';
}

export function kbmDiscardOtherLayout(strings: KbmStrings): string {
  return strings.isEn
    ? 'Discard unsaved changes to the other orientation? Rotate back to keep editing it.'
    : '放弃另一屏幕方向的布局改动？旋转回去可继续编辑。';
}

export function kbmShareError(strings: KbmStrings, code: KbmImportErrorCode | null): string {
  const isEn: boolean = strings.isEn;
  switch (code) {
    case KbmImportErrorCode.TOO_LARGE:
      return isEn
        ? `Share code exceeds ${Math.floor(KBM_MAX_SHARE_BYTES / 1024)} KiB`
        : `分享码超过 ${Math.floor(KBM_MAX_SHARE_BYTES / 1024)} KiB`;
    case KbmImportErrorCode.INVALID_JSON:
      return isEn ? 'Invalid or incomplete JSON' : '分享码不完整或 JSON 格式有误';
    case KbmImportErrorCode.UNSUPPORTED_VERSION:
      return isEn ? 'Unsupported share code version' : '不支持此版本的分享码';
    case KbmImportErrorCode.INVALID_SCHEMA:
      return isEn ? 'Invalid profile format' : '方案格式有误';
    case KbmImportErrorCode.TOO_MANY_CONTROLS:
      return isEn
        ? `Limit: ${KBM_MAX_CONTROLS} controls per layout`
        : `每个布局最多允许 ${KBM_MAX_CONTROLS} 个控件`;
    case KbmImportErrorCode.INVALID_KEY_BINDING:
      return isEn ? 'Invalid key binding' : '按键绑定无效';
    case KbmImportErrorCode.INVALID_NUMBER:
      return isEn ? 'Invalid numeric value' : '方案中包含无效数值';
    case null:
    default:
      return isEn ? 'Could not copy the share code. Try again.' : '无法复制分享码，请重试';
  }
}

export const ZhKbmStrings: KbmStrings = {
  isEn: false,
  title: '虚拟键鼠',
  subtitle: 'WASD · 镜头 · 轮盘 · 自定义方案',
  back: '返回',
  showToggleTitle: '显示虚拟键鼠',
  showToggleSub: '支持横竖屏独立布局，与虚拟手柄互斥',
  stateOn: '已开启',
  stateOff: '已关闭',
  currentProfile: '当前方案',
  manageProfiles: '管理方案',
  cameraModeLabel: '空白区视角模式',
  cameraFps: 'FPS 镜头',
  cameraMmoRmb: 'MMO 右键拖',
  cameraPassthrough: '透传触控',
  sensitivityLabel: '镜头灵敏度',
  opacityLabel: '按键不透明度',
  editLayoutTitle: '编辑按键布局',
  editLayoutHint: '拖动 · 改键 · 缩放 · 测试',
  profilesTitle: '方案管理',
  newProfile: '新建方案',
  customSection: '自定义方案',
  templatesSection: '内置模板',
  emptyCustomHint: '暂无自定义方案，点击右上角新建或直接编辑内置模板',
  rename: '重命名',
  duplicate: '复制',
  delete: '删除',
  undo: '撤销',
  deletedToast: '已删除',
  copyShareCode: '复制当前方案分享码',
  importShareCode: '导入方案分享码',
  importDialogTitle: '导入虚拟键鼠方案',
  importDialogPlaceholder: '粘贴 JSON 分享码',
  confirm: '确定',
  cancel: '取消',
  shareCopied: '已复制方案分享码',
  importSuccess: '已导入为新方案',
  importFailed: '导入失败',
  unlockCursor: '解锁指针',
  restoreKbm: '恢复键鼠',
  addControl: '添加控件',
  testMode: '测试',
  backToEdit: '返回编辑',
  done: '完成',
  typeKey: '按键 / 鼠标键',
  typeFireAim: '开火瞄准',
  typeLookOrb: '右键视角球',
  typeStick: 'WASD 摇杆',
  typeWheel: '6 格快捷轮盘',
  propBind: '改键',
  propSectors: '轮盘改键',
  propMode: '模式',
  propSize: '大小',
  propClone: '复制',
  propFixed: '固定',
  triggerTap: '点按',
  triggerHold: '按住',
  triggerToggle: '切换',
  stickFixed: '固定摇杆',
  stickFree: '自由摇杆',
  pickerTabCommon: '常用',
  pickerTabFull: '全键盘',
  pickerMouseSection: '鼠标操作',
  pickerGameKeysSection: '常用游戏键',
  pickerCombosSection: '常用组合键',
  pickerLabelPlaceholder: '自定义简称',
  pickerClear: '清空',
  pickerNoKey: '未绑定',
  templateFpsName: 'FPS 射击',
  templateMmoName: 'MMO / ARPG',
  customSuffix: '自定义',
  blankTapTitle: '空白区点击左键',
  blankTapSubtitle: '轻点发左键 · 长按持续按住左键',
  editorTestingBadge: '试玩中 · 返回编辑',
  editorSizeLabel: '大小',
  editorResetLabel: '重置',
  editorDiscardTitle: '放弃未保存的布局改动？',
  editorKeepEditing: '继续编辑',
  editorDiscardAction: '放弃修改',
  capsuleKbmDesc: '虚拟键鼠设置',
  gyroModeLabel: '陀螺仪辅助瞄准',
  gyroOff: '关闭',
  gyroAlways: '始终开启',
  gyroAimOrFire: '开镜 / 开火时',
  gyroSensitivityLabel: '陀螺仪灵敏度',
  gyroUnavailableHint: '当前设备无陀螺仪传感器',
  pickerModifiersHint: '组合修饰键',
  triggerTurbo: '连发',
  turboRateLabel: '频率',
  turboRateUnit: 'Hz',
  turboAntiCheatHint: '连发为模拟输入，请勿在强反作弊联机游戏中使用，以免触发封号风险',
  riskNoticeTitle: '虚拟键鼠使用风险提示',
  riskNoticeBody:
    '虚拟键鼠通过模拟键盘和鼠标输入工作，适合单机、PVE 与日常桌面操作。\n\n请勿在启用强反作弊系统（如 ACE、Vanguard、EAC、BattlEye 等）的联机竞技游戏中使用。模拟输入、组合键或连发功能可能触发反作弊检测，导致账号被封禁。',
  riskNoticeConfirm: '我知道了，继续使用',
  riskNoticeCancel: '取消',
  hapticOff: '关',
  hapticLight: '轻',
  hapticMedium: '中',
  hapticStrong: '强',
  editorHapticLabel: '震动',
};

export const EnKbmStrings: KbmStrings = {
  isEn: true,
  title: 'Virtual KBM',
  subtitle: 'WASD · Look · Wheel · Custom Profiles',
  back: 'Back',
  showToggleTitle: 'Show Virtual KBM',
  showToggleSub: 'Per-orientation layouts; mutually exclusive with Gamepad',
  stateOn: 'On',
  stateOff: 'Off',
  currentProfile: 'Active Profile',
  manageProfiles: 'Manage',
  cameraModeLabel: 'Blank-Area Camera',
  cameraFps: 'FPS Look',
  cameraMmoRmb: 'MMO RMB Drag',
  cameraPassthrough: 'Passthrough',
  sensitivityLabel: 'Look Sensitivity',
  opacityLabel: 'Control Opacity',
  editLayoutTitle: 'Edit Layout',
  editLayoutHint: 'Drag · Rebind · Scale · Test',
  profilesTitle: 'Manage Profiles',
  newProfile: 'New Profile',
  customSection: 'Custom Profiles',
  templatesSection: 'Built-in Templates',
  emptyCustomHint: 'No custom profiles yet. Create one or edit any template.',
  rename: 'Rename',
  duplicate: 'Duplicate',
  delete: 'Delete',
  undo: 'Undo',
  deletedToast: 'Deleted',
  copyShareCode: 'Copy Share Code',
  importShareCode: 'Import Share Code',
  importDialogTitle: 'Import Virtual KBM Profile',
  importDialogPlaceholder: 'Paste JSON share code',
  confirm: 'Confirm',
  cancel: 'Cancel',
  shareCopied: 'Share code copied',
  importSuccess: 'Imported as new profile',
  importFailed: 'Import failed',
  unlockCursor: 'Unlock Cursor',
  restoreKbm: 'Restore KBM',
  addControl: 'Add',
  testMode: 'Test',
  backToEdit: 'Back to Edit',
  done: 'Done',
  typeKey: 'Key / Mouse',
  typeFireAim: 'Fire + Aim',
  typeLookOrb: 'RMB Look Orb',
  typeStick: 'WASD Stick',
  typeWheel: '6-Sector Wheel',
  propBind: 'Bind',
  propSectors: 'Sectors',
  propMode: 'Mode',
  propSize: 'Size',
  propClone: 'Clone',
  propFixed: 'Fixed',
  triggerTap: 'Tap',
  triggerHold: 'Hold',
  triggerToggle: 'Toggle',
  stickFixed: 'Fixed Stick',
  stickFree: 'Free Stick',
  pickerTabCommon: 'Common',
  pickerTabFull: 'Full Keys',
  pickerMouseSection: 'Mouse Actions',
  pickerGameKeysSection: 'Common Game Keys',
  pickerCombosSection: 'Common Combos',
  pickerLabelPlaceholder: 'Custom Label',
  pickerClear: 'Clear',
  pickerNoKey: 'Unbound',
  templateFpsName: 'FPS Shooter',
  templateMmoName: 'MMO / ARPG',
  customSuffix: 'Custom',
  blankTapTitle: 'Blank-area left click',
  blankTapSubtitle: 'Tap left click · Hold for continuous left click',
  editorTestingBadge: 'Testing · Back to Edit',
  editorSizeLabel: 'Size',
  editorResetLabel: 'Reset',
  editorDiscardTitle: 'Discard unsaved layout changes?',
  editorKeepEditing: 'Keep editing',
  editorDiscardAction: 'Discard',
  capsuleKbmDesc: 'Virtual KBM settings',
  gyroModeLabel: 'Gyro Aiming',
  gyroOff: 'Off',
  gyroAlways: 'Always',
  gyroAimOrFire: 'Aim / Fire',
  gyroSensitivityLabel: 'Gyro Sensitivity',
  gyroUnavailableHint: 'Gyroscope not available on this device',
  pickerModifiersHint: 'Modifiers',
  triggerTurbo: 'Turbo',
  turboRateLabel: 'Rate',
  turboRateUnit: 'Hz',
  turboAntiCheatHint:
    'Turbo uses simulated input. Do not use in competitive games with strict anti-cheat to avoid bans.',
  riskNoticeTitle: 'Virtual KBM Anti-Cheat Notice',
  riskNoticeBody:
    'Virtual KBM works via simulated keyboard and mouse input and is intended for single-player, PVE, and desktop use.\n\nDo not use it in online competitive games with strict anti-cheat (such as ACE, Vanguard, EAC, or BattlEye). Simulated input, key combos, or Turbo may trigger anti-cheat and result in account bans.',
  riskNoticeConfirm: 'I Understand, Continue',
  riskNoticeCancel: 'Cancel',
  hapticOff: 'Off',
  hapticLight: 'Light',
  hapticMedium: 'Med',
  hapticStrong: 'Strong',
  editorHapticLabel: 'Haptic',
};

function buildRcStrings(isEn: boolean): RcStrings {
  const text = (key: string): string => {
    const entry = MobileUiStrings[key];
    return isEn ? entry.en : entry.zh;
  };
  return new RcStrings({
    isEn: isEn,
    back: text('common.back'),
    close: text('common.close'),
    cancel: text('common.cancel'),
    confirm: text('common.confirm'),
    retry: text('common.retry'),
    settings: text('common.settings'),
    rotateScreen: text('common.rotateScreen'),
    savedTick: text('common.savedTick'),

    secAppearance: text('settings.secAppearance'),
    themeTitle: text('settings.themeTitle'),
    themeSystem: text('settings.themeSystem'),
    themeLight: text('settings.themeLight'),
    themeDark: text('settings.themeDark'),
    langTitle: text('settings.langTitle'),
    langSystem: text('settings.langSystem'),
    langZh: text('settings.langZh'),
    langEn: text('settings.langEn'),
    secThisDevice: text('settings.secThisDevice'),
    deviceNameLabel: text('settings.deviceNameLabel'),
    deviceIdLabel: text('settings.deviceIdLabel'),
    copyBtn: text('settings.copyBtn'),
    copiedTick: text('settings.copiedTick'),
    deviceNameFootnote: text('settings.deviceNameFootnote'),
    secPrimaryRelay: text('settings.secPrimaryRelay'),
    relayAuto: text('settings.relayAuto'),
    relayPrimaryFootnote: text('settings.relayPrimaryFootnote'),
    relayAutoFootnote: text('settings.relayAutoFootnote'),
    secNetwork: text('settings.secNetwork'),
    netCheckTitle: text('settings.netCheckTitle'),
    netCheckIdle: text('settings.netCheckIdle'),
    netCheckRunning: text('settings.netCheckRunning'),
    netCheckFailedPrefix: text('settings.netCheckFailedPrefix'),
    netCheckStart: text('settings.netCheckStart'),
    netCheckBusy: text('settings.netCheckBusy'),
    netCheckExpand: text('settings.netCheckExpand'),
    netCheckCollapse: text('settings.netCheckCollapse'),
    netCheckRetest: text('settings.netCheckRetest'),
    netCheckCopyReport: text('settings.netCheckCopyReport'),
    netCheckFootnote: text('settings.netCheckFootnote'),
    secAbout: text('settings.secAbout'),
    updIdle: text('settings.updIdle'),
    updChecking: text('settings.updChecking'),
    updUpToDate: text('settings.updUpToDate'),
    updFoundPrefix: text('settings.updFoundPrefix'),
    updDownloadingPrefix: text('settings.updDownloadingPrefix'),
    updReadySuffix: text('settings.updReadySuffix'),
    updFailedPrefix: text('settings.updFailedPrefix'),
    updCheckBtn: text('settings.updCheckBtn'),
    updCheckingBtn: text('settings.updCheckingBtn'),
    updRecheckBtn: text('settings.updRecheckBtn'),
    updNowBtn: text('settings.updNowBtn'),
    updUpdatingBtn: text('settings.updUpdatingBtn'),
    updInstallBtn: text('settings.updInstallBtn'),

    addComputerDesc: text('devices.addComputerDesc'),
    pullToRefresh: text('devices.pullToRefresh'),
    releaseToRefresh: text('devices.releaseToRefresh'),
    scanningLan: text('devices.scanningLan'),
    availableComputers: text('devices.discoveredSection'),
    offlineComputers: text('devices.offlineSection'),
    scanningLanEmpty: text('devices.scanningLanEmpty'),
    unitDevices: isEn ? '' : '台',
    homeFootnote: text('devices.homeFootnote'),
    initFailedPrefix: text('devices.initFailedPrefix'),
    statusAsking: text('devices.remember.asking'),
    statusSentRemember: text('devices.remember.sent'),
    statusChecking: text('devices.status.checking'),
    statusUnreachable: text('devices.status.unreachable'),
    statusRefused: text('devices.status.refused'),
    statusOffline: text('devices.status.offline'),
    statusTryingDirect: text('devices.statusTryingDirect'),
    statusDirect: text('devices.status.direct'),
    statusLanDirect: text('devices.status.lanDirect'),
    statusRelay: text('devices.status.relay'),
    statusLan: text('devices.status.lan'),
    btnRefuse: text('devices.remember.decline'),
    btnAgree: text('devices.remember.accept'),
    btnRemember: text('devices.remember.trust'),
    menuRename: text('devices.action.rename'),
    menuForget: text('devices.action.forget'),
    menuRemove: text('devices.action.remove'),
    menuRecheck: text('devices.action.recheck'),
    addSheetTitle: text('devices.addSheetTitle'),
    scanHeroTitle: text('devices.scanHeroTitle'),
    scanHeroSubtitle: text('devices.scanHeroSubtitle'),
    addSheetOr: text('devices.addSheetOr'),
    pastePlaceholder: text('devices.pastePlaceholder'),
    pasteFromClipboard: text('devices.pasteFromClipboard'),
    btnAdd: text('devices.btnAdd'),

    scannerTitle: text('scanner.scannerTitle'),
    scannerTorch: text('scanner.scannerTorch'),
    scannerAlignHint: text('scanner.scannerAlignHint'),
    scannerInvalidCode: text('scanner.scannerInvalidCode'),
    scannerRecognized: text('scanner.scannerRecognized'),
    scannerPhotoPicker: text('scanner.scannerPhotoPicker'),
    scannerSwitchPaste: text('scanner.scannerSwitchPaste'),
    scannerPermTitle: text('scanner.scannerPermTitle'),
    scannerPermSubtitle: text('scanner.scannerPermSubtitle'),
    scannerPermGrant: text('scanner.scannerPermGrant'),
    scannerNoQrInPhoto: text('scanner.scannerNoQrInPhoto'),

    hubAllApps: text('hub.hubAllApps'),
    hubEnterFullscreen: text('hub.hubEnterFullscreen'),
    hubTapFullscreen: text('hub.hubTapFullscreen'),
    hubMinimized: text('hub.hubMinimized'),
    hubWaitingWindows: text('hub.hubWaitingWindows'),
    hubConnecting: text('hub.hubConnecting'),
    hubWaitingConsent: text('hub.hubWaitingConsent'),
    hubLoadingFrame: text('hub.hubLoadingFrame'),
    hubDisconnected: text('hub.hubDisconnected'),
    hubReconnect: text('hub.hubReconnect'),
    hubWaitingDirect: text('hub.hubWaitingDirect'),
    hubConnected: text('hub.hubConnected'),
    hubConnFailed: text('hub.hubConnFailed'),
    monPrimary: text('display.monPrimary'),
    monScreen: text('display.monScreen'),
    monVirtual: text('display.monVirtual'),
    monKindPersistent: text('display.monKindPersistent'),
    monKindTemp: text('display.monKindTemp'),
    monKindAuto: text('display.monKindAuto'),
    closeVirtualDisplay: text('display.closeVirtualDisplay'),
    privacyScreen: text('security.privacyScreen'),
    privacyActive: text('security.privacyActive'),
    privacyStarting: text('security.privacyStarting'),
    privacyStopping: text('security.privacyStopping'),
    privacyTimeout: text('security.privacyTimeout'),
    privacyOnDesc: text('security.privacyOnDesc'),
    privacyOffDesc: text('security.privacyOffDesc'),
    privacyTurnOnBtn: text('security.privacyTurnOnBtn'),
    privacyNoPerm: text('security.privacyNoPerm'),
    privacyAutoEnable: text('security.privacyAutoEnable'),
    lockOnDisconnect: text('security.lockOnDisconnect'),
    lockOnDisconnectForcedDesc: text('security.lockOnDisconnectForcedDesc'),
    createVirtualDisplay: text('display.createVirtualDisplay'),

    fsTrackpad: text('session.fsTrackpad'),
    fsDirectTouch: text('session.fsDirectTouch'),
    fsKeyboard: text('session.fsKeyboard'),
    fsGamepad: text('gamepad.fsGamepad'),
    fsMenu: text('session.fsMenu'),
    gamepadDriverMissing: text('gamepad.gamepadDriverMissing'),
    gamepadDriverInstalling: text('gamepad.gamepadDriverInstalling'),
    gamepadDriverInstalled: text('gamepad.gamepadDriverInstalled'),
    gamepadDriverFailed: text('gamepad.gamepadDriverFailed'),
    btnInstallGamepadDriver: text('gamepad.btnInstallGamepadDriver'),
    fsDisconnect: text('devices.action.disconnect'),
    fsDisplay: text('display.fsDisplay'),
    fsQuality: text('session.fsQuality'),
    fsResolution: text('session.fsResolution'),
    fsFps: text('session.fsFps'),
    fsBitrate: text('session.fsBitrate'),
    fsAuto: text('session.fsAuto'),
    fsNative: text('session.fsNative'),
    fsAudio: text('audio.fsAudio'),
    fsPhoneSpeaker: text('audio.fsPhoneSpeaker'),
    fsPcVolume: text('audio.fsPcVolume'),
    fsLossless: text('audio.fsLossless'),
    fsStereo: text('audio.fsStereo'),
    fsMono: text('audio.fsMono'),
    fsRelayOnly: text('session.fsRelayOnly'),
    fsStatsHud: text('session.fsStatsHud'),
    fsVpnDegradeHint: text('session.fsVpnDegradeHint'),
    fsReturnHub: text('session.fsReturnHub'),
    fsCurrentDisplay: text('display.fsCurrentDisplay'),
    fsManage: text('session.fsManage'),
    fsHostSpeaker: text('audio.fsHostSpeaker'),
    fsStreamToPhone: text('audio.fsStreamToPhone'),
    fsClipboardAuto: text('clipboard.fsClipboardAuto'),
    fsClipboardSend: text('clipboard.fsClipboardSend'),
    fsClipboardUnavailable: text('clipboard.fsClipboardUnavailable'),
    fsNavDisplayTitle: text('display.fsNavDisplayTitle'),
    fsNavDisplaySub: text('display.fsNavDisplaySub'),
    fsNavDisplaySubMac: text('display.fsNavDisplaySubMac'),
    fsNavDisplayTitleMac: text('display.fsNavDisplayTitleMac'),
    fsNavQualityTitle: text('session.fsNavQualityTitle'),
    fsNavQualitySub: isEn ? 'Resolution · FPS · Bitrate' : '分辨率 · 帧率 · 码率',
    fsNavGamepadTitle: text('gamepad.fsNavGamepadTitle'),
    fsNavGamepadSub: text('gamepad.fsNavGamepadSub'),
    fsNavSecurityTitle: text('security.fsNavSecurityTitle'),
    fsNavSecuritySub: text('security.fsNavSecuritySub'),
    fsStateOn: text('session.fsStateOn'),
    fsStateOff: text('session.fsStateOff'),
    fsPrivacyOnShort: text('security.fsPrivacyOnShort'),
    fsSystemControlShort: text('security.fsSystemControlShort'),
    fsAllDisplays: text('display.fsAllDisplays'),
    fsCurrentBadge: text('display.fsCurrentBadge'),
    fsInUse: text('display.fsInUse'),
    fsSwitch: text('display.fsSwitch'),
    fsRemove: text('display.fsRemove'),
    fsBitrateLimit: text('session.fsBitrateLimit'),
    fsRelayOnlyTitle: text('session.fsRelayOnlyTitle'),
    fsRelayOnlySub: text('session.fsRelayOnlySub'),
    fsShowStatsHudTitle: text('session.fsShowStatsHudTitle'),
    fsAudioSubTitle: text('audio.fsAudioSubTitle'),
    fsAudioCodec: text('audio.fsAudioCodec'),
    fsAudioChannel: text('audio.fsAudioChannel'),
    fsAudioStd: text('audio.fsAudioStd'),
    fsAudioLosslessShort: text('audio.fsAudioLosslessShort'),
    fsShowGamepad: text('gamepad.fsShowGamepad'),
    fsShowGamepadSub: text('gamepad.fsShowGamepadSub'),
    fsEditGamepadLayout: text('gamepad.fsEditGamepadLayout'),
    fsEditGamepadLayoutHint: text('gamepad.fsEditGamepadLayoutHint'),
    fsGpOpacity: text('gamepad.fsGpOpacity'),
    fsGpButtonHaptic: text('gamepad.fsGpButtonHaptic'),
    fsGpGameRumble: text('gamepad.fsGpGameRumble'),
    fsGpHapticStyle: text('gamepad.fsGpHapticStyle'),
    fsGpStickEdge: text('gamepad.fsGpStickEdge'),
    fsGpStickEdgeSub: text('gamepad.fsGpStickEdgeSub'),
    fsGpDriverTitle: text('gamepad.fsGpDriverTitle'),
    fsGpDriverReadySub: text('gamepad.fsGpDriverReadySub'),
    fsGpDriverReadyBadge: text('gamepad.fsGpDriverReadyBadge'),
    fsGpDriverMissingSub: text('gamepad.fsGpDriverMissingSub'),
    fsGpDriverInstallingSub: text('gamepad.fsGpDriverInstallingSub'),
    fsGpDriverFailedSub: text('gamepad.fsGpDriverFailedSub'),
    fsGpDriverUnknownSub: text('gamepad.fsGpDriverUnknownSub'),
    fsGpDriverOldBadge: text('gamepad.fsGpDriverOldBadge'),
    fsPrivacyLockedBadge: text('security.fsPrivacyLockedBadge'),
    fsPrivacyForcedLockSub: text('security.fsPrivacyForcedLockSub'),
    fsLockOnDiscNormalSub: text('security.fsLockOnDiscNormalSub'),
    fsLockOnDiscMacSub: text('security.fsLockOnDiscMacSub'),
    fsSendCtrlAltDel: text('security.fsSendCtrlAltDel'),
    fsSecurityScreenHint: text('security.fsSecurityScreenHint'),
    fsSentCtrlAltDel: text('security.fsSentCtrlAltDel'),
    fsForceQuitMac: text('security.fsForceQuitMac'),
    fsSentForceQuitMac: text('security.fsSentForceQuitMac'),
    fsDisconnectRemote: text('session.fsDisconnectRemote'),

    vdModalTitle: text('display.vdModalTitle'),
    vdModeAuto: text('display.vdModeAuto'),
    vdModeCustom: text('display.vdModeCustom'),
    vdCreateBtn: text('display.vdCreateBtn'),
    vdNoDisplayTitle: text('display.vdNoDisplayTitle'),
    vdNoDisplayMacHint: text('display.vdNoDisplayMacHint'),
    vdNoDriverTitle: text('display.vdNoDriverTitle'),
    vdInstallingDriver: text('display.vdInstallingDriver'),
    vdInstallDriverBtn: text('display.vdInstallDriverBtn'),
    vdDriverFailed: text('display.vdDriverFailed'),
    toastBackAgain: text('toast.toastBackAgain'),
    toastRechecking: text('toast.toastRechecking'),
    incomingAskTitleFmt: isEn ? '"%s" wants to remember this device' : '「%s」想记住这台手机',
    incomingAskSubtitle: text('devices.incomingAskSubtitle'),
  });
}

export const ZhRcStrings: RcStrings = buildRcStrings(false);
export const EnRcStrings: RcStrings = buildRcStrings(true);

export function resolveAppLanguage(pref: AppLanguage, systemIsChinese: boolean): 'zh' | 'en' {
  switch (pref) {
    case AppLanguage.Zh:
      return 'zh';
    case AppLanguage.En:
      return 'en';
    case AppLanguage.System:
    default:
      return systemIsChinese ? 'zh' : 'en';
  }
}

export function stringsFor(lang: 'zh' | 'en'): RcStrings {
  return lang === 'en' ? EnRcStrings : ZhRcStrings;
}

export function resolveRcStrings(lang: AppLanguage, systemIsChinese: boolean = true): RcStrings {
  return stringsFor(resolveAppLanguage(lang, systemIsChinese));
}
