import { common } from '@kit.AbilityKit';
import { TouchMode } from '../model/Models';
import { getPrefsStoreSync, mobileRpc } from '../state/AppPrefs';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import { scaleGlassBlurRadius } from './GlassBackdrop';
import {
  HairlineDivider,
  LiquidGlassGroup,
  RcSymbols,
  StatusBadge,
} from './DesignSystem';
import { GuideRowItem, GuideSection, macGuideSections } from './MacHostUi';
import { DarkRcPalette, getRcPalette, RcPalette } from './Theme';

export enum OnboardingModule {
  HubFling = 'hub_fling',
  FullscreenTouch = 'fullscreen_touch',
  MorphKeyboard = 'morph_keyboard',
  VirtualGamepad = 'virtual_gamepad',
}

const LEGACY_PREF_FILES: ReadonlyArray<string> = [
  'rc_settings',
  'rc_quality_prefs',
  'rc_fullscreen_capsule_v2',
  'rc_virtual_gamepad_layout',
];

const NOOP_CALLBACK: () => void = () => {};

export class OnboardingStore {
  private static legacySettings(context: common.Context): boolean {
    return LEGACY_PREF_FILES.some((key: string): boolean =>
      Object.keys(getPrefsStoreSync(context, key).getAllSync()).length > 0);
  }

  static shouldShow(context: common.Context | undefined, mod: OnboardingModule): boolean {
    const legacy = mod === OnboardingModule.FullscreenTouch && context !== undefined && OnboardingStore.legacySettings(context);
    return mobileRpc({ 'op': 'guide_decision', 'guide': mod, 'legacy_settings': legacy })['decision'] === 'show';
  }

  static markSeen(_context: common.Context | undefined, mod: OnboardingModule): void {
    mobileRpc({ 'op': 'guide_seen', 'guide': mod });
  }

  static resetAll(_context: common.Context | undefined): void { mobileRpc({ 'op': 'guide_replay' }); }
}

function guideRow(action: string, detail: string): GuideRowItem {
  return { action: action, detail: detail };
}

export class GuideCatalog {
  static sections(activeMode: TouchMode, isEn: boolean, hostMac: boolean = false): GuideSection[] {
    if (hostMac) {
      return macGuideSections(activeMode, isEn);
    }
    const active: string = isEn ? 'Active' : '当前';
    const scroll: GuideRowItem = isEn
      ? guideRow('Swipe two fingers together', 'Scroll the remote page, or use the wheel at the bottom right')
      : guideRow('双指同向滑', '滚动远端页面，也可用右下角轮盘');
    const zoom: GuideRowItem = isEn
      ? guideRow('Pinch or spread', 'Zoom the local view. Keep both fingers down and drag to pan')
      : guideRow('双指张合', '缩放本地画面，捏住不松手可平移');
    const threeFinger: GuideRowItem = isEn
      ? guideRow('3 or 4-finger tap', 'Open keyboard bar and system keyboard')
      : guideRow('三指 / 四指轻点', '展开键盘工具栏并弹出系统键盘');

    const direct: GuideSection = {
      title: isEn ? 'Direct Touch' : '直触模式',
      icon: RcSymbols.TOUCHPAD,
      badge: activeMode === TouchMode.Direct ? active : undefined,
      items: isEn
        ? [
          guideRow('Single tap', 'Instant left-click; tap twice to double-click'),
          guideRow('One-finger swipe', 'After zooming in, drag to pan without moving files'),
          guideRow('Hold 0.3s', 'Release in place for right-click, or drag out for left-drag & text selection'),
          guideRow('Two-finger tap', 'Right-click'),
          scroll,
          zoom,
          threeFinger,
        ]
        : [
          guideRow('单指轻点', '即时左键单击，连点即原生双击'),
          guideRow('单指滑动', '放大后可拖动画布，不会误拖文件'),
          guideRow('按住 0.3 秒', '震动后原地松手右键，拖走切蓝环左键划选或拖拽'),
          guideRow('双指轻点', '点击右键'),
          scroll,
          zoom,
          threeFinger,
        ],
    };

    const trackpad: GuideSection = {
      title: isEn ? 'Trackpad Mode' : '触控板模式',
      icon: RcSymbols.TOUCHPAD,
      badge: activeMode === TouchMode.Trackpad ? active : undefined,
      items: isEn
        ? [
          guideRow('Move & tap', 'Slide to move cursor; single tap for left-click'),
          guideRow('Double-tap & drag', 'Double-tap and hold to lock left button for dragging or text selection'),
          guideRow('2-finger tap / hold', '2-finger tap or hold-and-release for right-click'),
          scroll,
          zoom,
          threeFinger,
        ]
        : [
          guideRow('单指滑动 / 轻点', '移动远程光标，轻点即左键单击'),
          guideRow('双击并拖拽', '双击按住不放锁定左键，拖动窗口、文件或划选文字'),
          guideRow('双指轻点 / 长按松手', '呼出右键菜单'),
          scroll,
          zoom,
          threeFinger,
        ],
    };

    const hub: GuideSection = {
      title: isEn ? 'Hub, Capsule & Keyboard' : '导播台、悬浮胶囊与键盘',
      icon: RcSymbols.KEYBOARD,
      items: isEn
        ? [
          guideRow('Fling window to display', 'In Hub, long-press any window card and drag it into a top display to move it'),
          guideRow('Floating capsule', 'Switches Touch/Trackpad, Keyboard, Rotate & Control Center (⋯); drag to snap edges'),
          guideRow('Control Center · Native multi-touch', 'In Direct mode, this sends touches to Windows and locks the local view at 1:1'),
          guideRow('Dual input & 6-dot grip', 'Draft edits multiline text; Aa streams live; drag right 6-dot grip to move bar'),
          guideRow('Modifier keys', 'Tap once to arm, double-tap to lock, or hold with another key for a live combo'),
          guideRow('Custom keys & width', 'Landscape bar defaults to 80% width; reorder keys & live-preview width in Control Center'),
        ]
        : [
          guideRow('甩卡片投屏', '导播台首页长按窗口卡片，直接拖进顶部显示器即可把窗口移过去'),
          guideRow('悬浮胶囊', '切触控模式、开键盘、旋转与进控制中心（⋯）；长按拖动可贴边停靠'),
          guideRow('控制中心 · 原生多点触控', '仅直触模式可用。开启后手势直传 Windows，本地画面锁定 1:1'),
          guideRow('双输入与 6 点把手', '草稿框多行编辑再发；Aa 实时直输；拖最右侧 6 点把手移动键盘条'),
          guideRow('修饰键（Ctrl/Alt/Shift）', '单击待命一次，双击锁定连发，或按住搭配其他键实时组合'),
          guideRow('自定义键位与宽度', '横屏默认 80% 宽度，在控制中心可排快捷键并 1:1 实时预览宽度'),
        ],
    };

    const mouse: GuideSection = {
      title: isEn ? 'External Mouse & Game Mode' : '外接键鼠与游戏鼠标',
      icon: RcSymbols.DISPLAY,
      items: isEn
        ? [
          guideRow('Auto by default', 'Most 3D games switch automatically; menus restore the cursor'),
          guideRow('Camera won\'t turn', 'Enable Game mouse in Control Center (⋯) or press Ctrl+Alt+Shift+G'),
          guideRow('Esc & force release', 'Tap Esc to send to the game; hold Esc 1s to release the mouse'),
        ]
        : [
          guideRow('默认全自动', '大部分 3D 游戏自动切视角，按 M / Esc 开菜单自动恢复指针'),
          guideRow('视角转不动', '在控制中心（⋯）点「游戏鼠标」或按 Ctrl+Alt+Shift+G 手动开启'),
          guideRow('短按 / 长按 Esc', '短按 Esc 直接发给电脑游戏；长按 Esc 1 秒强制释放鼠标'),
        ],
    };

    const gamepad: GuideSection = {
      title: isEn ? 'Virtual Gamepad & KBM' : '虚拟手柄与虚拟键鼠',
      icon: RcSymbols.GAMEPAD,
      items: isEn
        ? [
          guideRow('Open & exit', 'Open via ⋯ → Gamepad (once enabled, a shortcut appears on the capsule); tap capsule or Back anytime to exit'),
          guideRow('Layout & Test mode', 'Edit button positions, sizes & haptics in Control Center; tap Test to feel before saving'),
          guideRow('Per-orientation layout', 'Edit button position, size & visibility independently for portrait and landscape'),
          guideRow('Trigger & stick haptics', 'Tune button haptic strength, stick edge tick & game rumble in Control Center'),
          guideRow('Virtual KBM profiles', 'Switch FPS / MMO templates or import/export custom JSON share codes'),
        ]
        : [
          guideRow('开启与退出', '在 ⋯ → 虚拟手柄 中开启（开启后胶囊会显示快捷按钮），点胶囊或系统返回键随时退出纯手柄模式'),
          guideRow('自定义与试用', '在控制中心可调每个按键位置、大小与震动，编辑模式可先点「试用」测手感'),
          guideRow('横竖屏独立布局', '可在编辑模式分别调整横屏与竖屏按键位置、大小和显隐'),
          guideRow('震动与手感调节', '在控制中心可调按键触感强度、摇杆边缘轻触与游戏震动反馈'),
          guideRow('虚拟键鼠方案', '内置 FPS / MMO 模板，支持自定义改键与 JSON 分享码导入导出'),
        ],
    };

    return activeMode === TouchMode.Direct
      ? [direct, trackpad, hub, mouse, gamepad]
      : [trackpad, direct, hub, mouse, gamepad];
  }
}

enum GestureAnimKind {
  Tap = 0,
  Pan = 1,
  HoldRightOrSelect = 2,
  TwoFinger = 3,
  TrackpadMoveTap = 4,
  DoubleTapDrag = 5,
  TwoFingerRight = 6,
  Fling = 7,
}

interface GestureDemoTile {
  title: string;
  desc: string;
  anim: GestureAnimKind;
}

// The render service interpolates these keyframes. Removing the visible child
// stops its timeline; no Canvas timer or per-frame ArkTS callback survives it.
@ComponentV2
struct GuideMotion {
  @Param kind: GestureAnimKind = GestureAnimKind.Tap;
  @Local x: number = 0;
  @Local y: number = 0;
  @Local spread: number = 8;
  @Local pulse: number = 1;
  @Local selected: boolean = false;

  private pose(step: number): void {
    const fling = this.kind === GestureAnimKind.Fling;
    const hold = this.kind === GestureAnimKind.HoldRightOrSelect;
    const double = this.kind === GestureAnimKind.DoubleTapDrag;
    const moving = fling || hold || double || this.kind === GestureAnimKind.Pan || this.kind === GestureAnimKind.TrackpadMoveTap;
    this.selected = (hold || double || fling) && step >= 2 && step < 5;
    this.x = moving ? (step < 3 ? -24 : 24) : 0;
    this.y = fling ? (step < 3 ? 27 : -24) : 0;
    this.spread = this.kind === GestureAnimKind.TwoFinger && step >= 2 && step < 5 ? 23 : 9;
    this.pulse = step === 1 || step === 3 ? 1.8 : 1;
  }

  private start(): void {
    this.pose(0);
    this.getUIContext().keyframeAnimateTo({ iterations: -1 }, [
      { duration: 190, event: (): void => this.pose(1) },
      { duration: 220, event: (): void => this.pose(2) },
      { duration: 560, curve: Curve.EaseInOut, event: (): void => this.pose(3) },
      { duration: 280, event: (): void => this.pose(4) },
      { duration: 260, event: (): void => this.pose(0) },
    ]);
  }

  @Builder
  finger(offset: number) {
    Stack() {
      Circle().width(13).height(13).fill(Color.Transparent).stroke('#9AFFFFFF').strokeWidth(1.5)
        .scale({ x: this.pulse, y: this.pulse })
      Circle().width(8).height(8).fill(this.selected ? '#FF3B82F6' : '#FFFFFFFF')
    }.translate({ x: this.x + offset, y: this.y })
  }

  build() {
    Stack() {
      if (this.kind === GestureAnimKind.Fling) {
        Row({ space: 10 }) {
          ForEach([0, 1], (n: number) => {
            SymbolGlyph(RcSymbols.DISPLAY).fontSize(33).fontColor([n === 1 && this.selected ? '#FF7CA9FF' : '#99FFFFFF'])
          })
        }.translate({ y: -24 })
        Rect().width(42).height(23).radius(5).fill('#CC6685B8').translate({ x: this.x, y: this.y })
      }
      if (this.kind === GestureAnimKind.TwoFinger || this.kind === GestureAnimKind.TwoFingerRight) {
        this.finger(-this.spread)
        this.finger(this.spread)
      } else {
        this.finger(0)
      }
    }.width('100%').height('100%').onAppear(() => this.start())
  }
}

@ComponentV2
struct GuideDemo {
  @Param kind: GestureAnimKind = GestureAnimKind.Tap;
  @Local inView: boolean = false;
  private env: WindowEnvStore = windowEnv;
  build() {
    Stack() {
      if (this.inView && this.env.pageVisible) { GuideMotion({ kind: this.kind }) }
    }.width('100%').height('100%').hitTestBehavior(HitTestMode.None)
    .onVisibleAreaChange([0], (visible: boolean): void => { this.inView = visible; })
  }
}

@ComponentV2
struct GestureMiniCard {
  @Param kind: GestureAnimKind = GestureAnimKind.Tap;
  @Param title: string = '';
  @Param detail: string = '';
  @Param compact: boolean = false;

  build() {
    Column({ space: this.compact ? 4 : 6 }) {
      Stack() {
        GuideDemo({ kind: this.kind })
      }
      .width('100%')
      .height(this.compact ? 44 : 54)
      .borderRadius(10)
      .clip(true)
      .backgroundColor('#8A0B0C10')

      Text(this.title)
        .fontSize(12)
        .fontWeight(600)
        .fontColor('#FFFFFFFF')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.detail)
        .fontSize(10.5)
        .fontColor('#ADEBEBF5')
        .lineHeight(14)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 10, right: 10, top: this.compact ? 7 : 9, bottom: this.compact ? 7 : 9 })
    .borderRadius(14)
    .backgroundColor('#12FFFFFF')
    .border({ width: 0.5, color: '#26FFFFFF', radius: 14 })
    .width('100%')
  }
}

@ComponentV2
struct TutorialBullet {
  @Param title: string = '';
  @Param body: string = '';

  build() {
    Column({ space: 2 }) {
      Text(this.title)
        .fontSize(11.5)
        .fontWeight(600)
        .fontColor('#FFF5F5F7')
        .width('100%')
      Text(this.body)
        .fontSize(11)
        .fontColor('#B3EBEBF5')
        .lineHeight(15)
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 10, right: 10, top: 7, bottom: 7 })
    .borderRadius(12)
    .backgroundColor('#10FFFFFF')
  }
}

@ComponentV2
export struct HubFlingTutorialOverlay {
  @Param visible: boolean = false;
  @Event onDismiss: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;
  build() {
    if (this.visible) {
      Stack({ alignContent: Alignment.Center }) {
        Column({ space: 12 }) {
          Row({ space: 8 }) {
            SymbolGlyph(RcSymbols.DISPLAY)
              .fontSize(18)
              .fontColor(['#FFF5F5F7'])
              .renderingStrategy(SymbolRenderingStrategy.SINGLE)
              .hitTestBehavior(HitTestMode.None)

            Text(!this.env.isChinese ? 'Fling Window to Any Display' : '甩卡片，秒分屏')
              .fontSize(15.5)
              .fontWeight(600)
              .fontColor('#FFFFFFFF')
          }
          .alignItems(VerticalAlign.Center)

          // 126vp animated fling-to-monitor demonstration
          Stack() {
            GuideDemo({ kind: GestureAnimKind.Fling })
          }
          .width('100%')
          .height(126)
          .borderRadius(16)
          .clip(true)
          .backgroundColor('#990B0C10')
          .border({ width: 0.5, color: '#26FFFFFF', radius: 16 })

          Text(
            !this.env.isChinese
              ? 'Long-press any running window card below and drag it onto a top display pill or preview to move it there instantly.'
              : '长按下方任意运行中的窗口卡片，直接拖进顶部显示器或画面预览框，就能把窗口秒移过去。',
          )
            .fontSize(12.5)
            .fontColor('#CCEBEBF5')
            .lineHeight(18)
            .width('100%')

          Stack({ alignContent: Alignment.Center }) {
            Text(!this.env.isChinese ? 'Got it' : '知道了')
              .fontSize(13)
              .fontWeight(600)
              .fontColor('#FF141519')
          }
          .width('100%')
          .height(40)
          .borderRadius(999)
          .backgroundColor('#FFF5F5F7')
          .onClick(() => {
            this.onHaptic();
            this.onDismiss();
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: 360 })
        .padding(18)
        .borderRadius(24)
        .clip(true)
        .backdropBlur(Math.max(0, Math.round(scaleGlassBlurRadius(28, this.env.glassBlur))))
        .backgroundColor('#F217181E')
        .border({ width: 0.75, color: '#3DFFFFFF', radius: 24 })
        .alignItems(HorizontalAlign.Center)
        .onClick(() => {
          // Absorb taps inside card.
        })
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#A6000000')
      .padding({
        top: 20 + this.env.safeTop,
        bottom: 20 + this.env.safeBottom,
        left: 20 + this.env.safeLeft,
        right: 20 + this.env.safeRight,
      })
      .onClick(() => this.onDismiss())
    }
  }
}

@ComponentV2
export struct FullscreenGestureTutorialOverlay {
  @Param visible: boolean = false;
  @Param initialMode: TouchMode = TouchMode.Trackpad;
  @Event onSelectMode: (mode: TouchMode) => void = () => {};
  @Event onDismiss: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private previewMode: TouchMode = TouchMode.Trackpad;
  private env: WindowEnvStore = windowEnv;

  aboutToAppear(): void {
    this.previewMode = this.initialMode;
  }

  @Monitor('visible', 'initialMode')
  onVisibleChanged(): void {
    if (this.visible) {
      this.previewMode = this.initialMode;
    }
  }

  @Computed
  get isLandscape(): boolean {
    return this.env.windowWidthVp > this.env.windowHeightVp;
  }

  @Computed
  get tiles(): GestureDemoTile[] {
    const isEn: boolean = !this.env.isChinese;
    const twoFinger: GestureDemoTile = {
      title: isEn ? 'Two Fingers' : '双指手势',
      desc: isEn
        ? 'Swipe together or use the wheel to scroll remotely. Pinch to zoom locally; drag while pinching to pan.'
        : '同向滑或用右下轮盘滚动远端页面。张合缩放本地画面，捏住可平移。',
      anim: GestureAnimKind.TwoFinger,
    };
    const tiles: GestureDemoTile[] = this.previewMode === TouchMode.Direct ? [
      { title: isEn ? 'Tap' : '轻点', desc: isEn ? 'Tap to click, double-tap to double-click. Two-finger tap: right-click.' : '单指轻点左键，连点双击；双指轻点右键', anim: GestureAnimKind.Tap },
      { title: isEn ? '1-Finger Swipe' : '单指滑动', desc: isEn ? 'Zoom in, then drag to pan the view' : '放大后可拖动画布', anim: GestureAnimKind.Pan },
      { title: isEn ? 'Hold 0.3s' : '按住 0.3 秒', desc: isEn ? 'Release for right-click; drag out for left-drag' : '松手右键；拖走切蓝环划选或拖拽', anim: GestureAnimKind.HoldRightOrSelect }
    ] : [
      { title: isEn ? 'Move & Tap' : '单指移光标', desc: isEn ? 'Slide to move cursor; tap for left-click' : '滑动控指针，轻点左键单击', anim: GestureAnimKind.TrackpadMoveTap },
      { title: isEn ? 'Double-Tap Drag' : '双击并拖拽', desc: isEn ? 'Double-tap & hold to lock left button & drag' : '双击按住锁定左键，拖拽或框选', anim: GestureAnimKind.DoubleTapDrag },
      { title: isEn ? 'Right-Click' : '呼出右键', desc: isEn ? '2-finger tap or hold-and-release' : '双指轻点或长按后松手', anim: GestureAnimKind.TwoFingerRight }
    ];
    tiles.push(twoFinger);
    return tiles;
  }

  @Builder
  private buildModePill(label: string, target: TouchMode): void {
    Stack({ alignContent: Alignment.Center }) {
      Text(label)
        .fontSize(11)
        .fontWeight(600)
        .fontColor(this.previewMode === target ? '#FF141519' : '#B8EBEBF5')
    }
    .padding({ left: 9, right: 9, top: 4, bottom: 4 })
    .borderRadius(999)
    .backgroundColor(this.previewMode === target ? '#FFF5F5F7' : '#00000000')
    .onClick(() => {
      this.onHaptic();
      this.previewMode = target;
    })
  }

  build() {
    if (this.visible) {
      Stack({ alignContent: Alignment.Center }) {
        Scroll() {
          Column({ space: 10 }) {
            // Header row: title + Direct/Trackpad segmented pill + Skip
            Row({ space: 8 }) {
              Text(!this.env.isChinese ? 'Touch Guide' : '触控手势教学')
                .fontSize(15.5)
                .fontWeight(600)
                .fontColor('#FFFFFFFF')
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })

              Row({ space: 8 }) {
                Row() {
                  this.buildModePill(!this.env.isChinese ? 'Direct' : '直触', TouchMode.Direct)
                  this.buildModePill(!this.env.isChinese ? 'Trackpad' : '触控板', TouchMode.Trackpad)
                }
                .padding(2)
                .borderRadius(999)
                .backgroundColor('#1CFFFFFF')

                Text(!this.env.isChinese ? 'Skip' : '跳过')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#99EBEBF5')
                  .padding({ left: 6, right: 6, top: 4, bottom: 4 })
                  .borderRadius(999)
                  .onClick(() => {
                    this.onHaptic();
                    this.onDismiss();
                  })
              }
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            // 2x2 animated gesture grid
            Column({ space: 8 }) {
              Row({ space: 8 }) {
                GestureMiniCard({
                  kind: this.tiles[0].anim,
                  title: this.tiles[0].title,
                  detail: this.tiles[0].desc,
                  compact: this.isLandscape,
                })
                  .layoutWeight(1)
                GestureMiniCard({
                  kind: this.tiles[1].anim,
                  title: this.tiles[1].title,
                  detail: this.tiles[1].desc,
                  compact: this.isLandscape,
                })
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)

              Row({ space: 8 }) {
                GestureMiniCard({
                  kind: this.tiles[2].anim,
                  title: this.tiles[2].title,
                  detail: this.tiles[2].desc,
                  compact: this.isLandscape,
                })
                  .layoutWeight(1)
                GestureMiniCard({
                  kind: this.tiles[3].anim,
                  title: this.tiles[3].title,
                  detail: this.tiles[3].desc,
                  compact: this.isLandscape,
                })
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
            }
            .width('100%')

            // Floating Capsule quick callout + inline Start pill
            Row({ space: 8 }) {
              SymbolGlyph(RcSymbols.SETTINGS)
                .fontSize(15)
                .fontColor(['#D9FFFFFF'])
                .renderingStrategy(SymbolRenderingStrategy.SINGLE)
                .hitTestBehavior(HitTestMode.None)

              Text(
                !this.env.isChinese
                  ? 'Top floating capsule switches Touch / Keyboard / Rotate & Control Center (⋯); drag to snap edges.'
                  : '顶部悬浮胶囊可随时切触控模式、开键盘、旋转与进控制中心（⋯）（长按拖动可贴边）。',
              )
                .fontSize(11)
                .fontColor('#CCEBEBF5')
                .lineHeight(15)
                .layoutWeight(1)

              Stack({ alignContent: Alignment.Center }) {
                Text(!this.env.isChinese ? 'Start' : '开始使用')
                  .fontSize(12)
                  .fontWeight(600)
                  .fontColor('#FF141519')
              }
              .height(34)
              .padding({ left: 16, right: 16 })
              .borderRadius(999)
              .backgroundColor('#FFF5F5F7')
              .onClick(() => {
                this.onHaptic();
                this.onDismiss();
              })
            }
            .width('100%')
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .borderRadius(14)
            .backgroundColor('#12FFFFFF')
            .border({ width: 0.5, color: '#24FFFFFF', radius: 14 })
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 14, bottom: 14 })
        }
        .scrollable(ScrollDirection.Vertical)
        .scrollBar(BarState.Off)
        .width('100%')
        .constraintSize({
          maxWidth: this.isLandscape ? 600 : 390,
          maxHeight: '100%',
        })
        .borderRadius(24)
        .clip(true)
        .backdropBlur(Math.max(0, Math.round(scaleGlassBlurRadius(28, this.env.glassBlur))))
        .backgroundColor('#F215161C')
        .border({ width: 0.75, color: '#3DFFFFFF', radius: 24 })
        .onClick(() => {
          // Absorb taps inside card.
        })
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#B3000000')
      .padding({
        top: this.env.safeTop + 14,
        bottom: this.env.safeBottom + 14,
        left: this.env.safeLeft + 16,
        right: this.env.safeRight + 16,
      })
      .onClick(() => this.onDismiss())
    }
  }
}

@ComponentV2
export struct TipsTutorialOverlay {
  @Param visible: boolean = false;
  @Param keyboard: boolean = false;
  @Param barBottomVp: number = 88;
  @Event onDismiss: () => void = () => {};
  @Event onHaptic: () => void = () => {};
  private env: WindowEnvStore = windowEnv;

  build() {
    if (this.visible) {
      Stack({ alignContent: this.keyboard ? Alignment.Top : Alignment.Center }) {
        Scroll() {
          Column({ space: this.keyboard ? 9 : 10 }) {
            Row({ space: 8 }) {
              SymbolGlyph(this.keyboard ? RcSymbols.KEYBOARD : RcSymbols.GAMEPAD)
                .fontSize(this.keyboard ? 17 : 18).fontColor(['#FFF5F5F7'])
                .renderingStrategy(SymbolRenderingStrategy.SINGLE).hitTestBehavior(HitTestMode.None)
              Text(this.keyboard ? (this.env.isChinese ? '变形键盘条玩法' : 'Floating Keyboard Bar')
                : (this.env.isChinese ? '虚拟手柄上手' : 'Virtual Gamepad Tips'))
                .fontSize(this.keyboard ? 14.5 : 15).fontWeight(600).fontColor('#FFFFFFFF')
            }.width('100%').alignItems(VerticalAlign.Center)
            if (this.keyboard) {
              TutorialBullet({
                title: !this.env.isChinese ? 'Draft · Aa · Full PC Keyboard' : '草稿框 · Aa 直输 · PC 全键盘',
                body: !this.env.isChinese
                  ? 'Tap the input box for multiline drafts; Aa streams keystrokes live; keyboard icon opens the full PC layout.'
                  : '点输入框可写多行草稿再发；点 Aa 实时直输上屏；右侧键盘图标呼出完整 PC 键盘。',
              })
              TutorialBullet({
                title: !this.env.isChinese ? 'Right 6-Dot Grip' : '最右侧 6 点把手',
                body: !this.env.isChinese
                  ? 'Hold & drag the 6-dot handle on the right edge to place the bar anywhere.'
                  : '按住最右侧 6 个点可直接拖到屏幕任意位置。',
              })
              TutorialBullet({
                title: !this.env.isChinese ? 'Modifier Keys' : '修饰键用法',
                body: !this.env.isChinese
                  ? 'Tap once to arm for the next key, double-tap to lock, or hold with another key for a live combo.'
                  : '单击待命一次，双击锁定连发，或按住搭配其他键实时组合。',
              })
              TutorialBullet({
                title: !this.env.isChinese ? 'Custom Shortcuts & Width' : '自定义键位与横屏宽度',
                body: !this.env.isChinese
                  ? 'Landscape width defaults to 80%. Reorder shortcuts or live-preview width in Control Center → Keyboard Shortcuts.'
                  : '横屏默认已加宽至 80%；想增删排序或微调宽度，进控制中心 → 自定义键盘快捷键即可 1:1 实时预览。',
              })
            } else {
              TutorialBullet({
                title: !this.env.isChinese ? 'Exit Anytime' : '随时退出不卡死',
                body: !this.env.isChinese
                  ? 'Tap the top floating capsule or press system Back anytime to leave pure gamepad mode.'
                  : '点顶部悬浮胶囊或按系统返回键，随时可以退出纯手柄模式。',
              })
              TutorialBullet({
                title: !this.env.isChinese ? 'Customize Layout & Haptics' : '自定义键位与震动',
                body: !this.env.isChinese
                  ? 'Open Control Center → Gamepad to adjust every button\'s position, size, opacity and vibration.'
                  : '进控制中心 → 虚拟手柄，可以逐个拖动按键位置、调大小、透明度和震动强度。',
              })
              TutorialBullet({
                title: !this.env.isChinese ? 'Try Before Saving' : '先「试用」再保存',
                body: !this.env.isChinese
                  ? 'Inside the layout editor, tap Test to try sticks & buttons locally before saving.'
                  : '编辑布局时点「试用」，可以先在本地直接测摇杆和按键手感，满意再保存。',
              })
            }
            Stack({ alignContent: Alignment.Center }) {
              Text(this.keyboard ? (this.env.isChinese ? '知道了' : 'Got it') : (this.env.isChinese ? '开始使用' : 'Start Playing'))
                .fontSize(12.5).fontWeight(600).fontColor('#FF141519')
            }.width('100%').height(this.keyboard ? 36 : 38).borderRadius(999).backgroundColor('#FFF5F5F7')
            .onClick(() => { this.onHaptic(); this.onDismiss(); })
          }.width('100%').padding(this.keyboard ? 15 : 16)
        }.scrollable(ScrollDirection.Vertical).scrollBar(BarState.Off).width('100%')
        .constraintSize({ maxWidth: this.keyboard ? 420 : 380, maxHeight: '100%' })
        .borderRadius(this.keyboard ? 20 : 22).clip(true)
        .backdropBlur(Math.max(0, Math.round(scaleGlassBlurRadius(28, this.env.glassBlur))))
        .backgroundColor('#F217181E').border({ width: 0.75, color: '#3DFFFFFF', radius: this.keyboard ? 20 : 22 })
        .onClick(() => {})
      }.width('100%').height('100%').backgroundColor(this.keyboard ? '#9E000000' : '#A6000000')
      .padding({ top: this.keyboard ? Math.max(56, Math.min(130, this.barBottomVp)) : 20 + this.env.safeTop,
        bottom: (this.keyboard ? 16 : 20) + this.env.safeBottom, left: (this.keyboard ? 16 : 20) + this.env.safeLeft,
        right: (this.keyboard ? 16 : 20) + this.env.safeRight })
      .onClick(() => this.onDismiss())
    }
  }
}

@ComponentV2
export struct ControlCenterGuidePage {
  @Param activeMode: TouchMode = TouchMode.Trackpad;
  @Param hostMac: boolean = false;
  @Param darkOverlay: boolean = true;
  @Param isDualColumn: boolean = false;
  @Event onReplayTutorials: () => void = NOOP_CALLBACK;
  @Event onReplayTouchDemo: () => void = NOOP_CALLBACK;
  @Event onResetGuide: () => void = NOOP_CALLBACK;
  @Event onHaptic: () => void = () => {};

  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return this.darkOverlay ? DarkRcPalette : getRcPalette(this.env.isDark);
  }

  @Computed
  get sections(): GuideSection[] {
    return GuideCatalog.sections(this.activeMode, !this.env.isChinese, this.hostMac);
  }

  @Computed
  get activeModeLabel(): string {
    if (this.activeMode === TouchMode.Direct) {
      return !this.env.isChinese ? 'Direct' : '直触模式';
    }
    return !this.env.isChinese ? 'Trackpad' : '触控板模式';
  }

  private triggerReplayTouchDemo(): void {
    if (this.onReplayTouchDemo !== NOOP_CALLBACK) {
      this.onReplayTouchDemo();
    } else if (this.onReplayTutorials !== NOOP_CALLBACK) {
      this.onReplayTutorials();
    }
  }

  private triggerResetGuide(): void {
    if (this.onResetGuide !== NOOP_CALLBACK) {
      this.onResetGuide();
    } else {
      const ctx = this.getUIContext().getHostContext() as common.Context | undefined;
      OnboardingStore.resetAll(ctx);
      if (this.onReplayTouchDemo === NOOP_CALLBACK && this.onReplayTutorials !== NOOP_CALLBACK && !this.darkOverlay) {
        this.onReplayTutorials();
      }
    }
  }

  @Builder
  private buildTutorialsAndTipsCard(): void {
    LiquidGlassGroup({ cornerRadius: 18, darkOverlay: this.darkOverlay }) {
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Text(!this.env.isChinese ? 'Tutorials & Tips' : '教学与提示')
            .fontSize(13.5)
            .fontWeight(600)
            .fontColor(this.palette.label)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Stack({ alignContent: Alignment.Center }) {
            Text(this.activeModeLabel)
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.label2)
          }
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(999)
          .backgroundColor(this.darkOverlay ? '#1DFFFFFF' : this.palette.bgField)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(
          !this.env.isChinese
            ? 'Replay the interactive touch animation anytime, or reset onboarding tips to show first-use guides again.'
            : '随时重看触控手势动画演示，或重置全部引导提示以便下次进入各模块时重新显示。',
        )
          .fontSize(11.5)
          .fontColor(this.palette.label2)
          .lineHeight(16.5)
          .width('100%')

        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.play_fill'))
            .fontSize(14)
            .fontColor([this.darkOverlay ? '#FF141519' : '#FFFFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
            .hitTestBehavior(HitTestMode.None)

          Text(!this.env.isChinese ? 'Play Animated Touch Tutorial' : '观看触控动画教学')
            .fontSize(12)
            .fontWeight(600)
            .fontColor(this.darkOverlay ? '#FF141519' : '#FFFFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .height(34)
        .padding({ left: 12, right: 12 })
        .borderRadius(999)
        .backgroundColor(this.darkOverlay ? '#FFFFFFFF' : this.palette.accent)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.onHaptic();
          this.triggerReplayTouchDemo();
        })

        Stack({ alignContent: Alignment.Center }) {
          Text(!this.env.isChinese ? 'Reset All Tutorials' : '重置全部教学提示')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.label)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .height(34)
        .padding({ left: 12, right: 12 })
        .borderRadius(999)
        .backgroundColor(this.darkOverlay ? '#18FFFFFF' : this.palette.bgField)
        .border({
          width: 0.5,
          color: this.darkOverlay ? '#26FFFFFF' : this.palette.rimHi,
          radius: 999,
        })
        .onClick(() => {
          this.onHaptic();
          this.triggerResetGuide();
        })
      }
      .width('100%')
      .padding(14)
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  private buildGuideSections(): void {
    Column({ space: 12 }) {
      ForEach(this.sections, (section: GuideSection) => {
        LiquidGlassGroup({ cornerRadius: 18, darkOverlay: this.darkOverlay }) {
          Column() {
            Row({ space: 10 }) {
              SymbolGlyph(section.icon)
                .fontSize(18)
                .fontColor([this.palette.accent])
                .renderingStrategy(SymbolRenderingStrategy.SINGLE)
                .hitTestBehavior(HitTestMode.None)

              Text(section.title)
                .fontSize(14.5)
                .fontWeight(600)
                .fontColor(this.palette.label)
                .layoutWeight(1)

              if (section.badge !== undefined && section.badge.length > 0) {
                StatusBadge({
                  text: section.badge,
                  tone: 'online',
                  compact: true,
                  showDot: false,
                  darkOverlay: this.darkOverlay,
                })
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 10 })
            .alignItems(VerticalAlign.Center)

            HairlineDivider({ insetStart: 14, insetEnd: 14, darkOverlay: this.darkOverlay })

            ForEach(section.items, (row: GuideRowItem, idx: number) => {
              Column() {
                if (idx > 0) {
                  HairlineDivider({ insetStart: 14, insetEnd: 14, darkOverlay: this.darkOverlay })
                }
                Column({ space: 2 }) {
                  Text(row.action)
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.label)
                  Text(row.detail)
                    .fontSize(12)
                    .fontColor(this.palette.label2)
                    .lineHeight(17)
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
                .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              }
              .width('100%')
            }, (row: GuideRowItem, idx: number) => `${idx}_${row.action}`)
          }
          .width('100%')
        }
      }, (section: GuideSection) => section.title)
    }
    .width('100%')
  }

  build() {
    if (this.isDualColumn) {
      Row({ space: 12 }) {
        Column() {
          this.buildTutorialsAndTipsCard()
        }
        .layoutWeight(36)

        Scroll() {
          this.buildGuideSections()
        }
        .layoutWeight(64)
        .constraintSize({ maxHeight: 310 })
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    } else {
      Column({ space: 10 }) {
        this.buildTutorialsAndTipsCard()
        this.buildGuideSections()
      }
      .width('100%')
    }
  }
}
