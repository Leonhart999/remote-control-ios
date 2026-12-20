import { paletteFor, RcColorPalette } from '../Theme';

@Component
export struct AmbientBackdrop {
  @Prop isDark: boolean = false;

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 180,
          colors: [
            [this.c().wallpaperTop, 0.0],
            [this.c().wallpaperMid, 0.5],
            [this.c().wallpaperBottom, 1.0],
          ],
        })
      Column()
        .width(420)
        .height(420)
        .radialGradient({
          center: ['50%', '50%'],
          radius: '50%',
          colors: [[this.isDark ? '#142563EB' : '#1893C5FD', 0.0], ['#00000000', 1.0]],
        })
        .position({ x: -130, y: -100 })
      Column()
        .width(380)
        .height(380)
        .radialGradient({
          center: ['50%', '50%'],
          radius: '50%',
          colors: [[this.isDark ? '#126366F1' : '#16FDBA74', 0.0], ['#00000000', 1.0]],
        })
        .position({ x: '48%', y: '58%' })
    }
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .hitTestBehavior(HitTestMode.None)
  }
}

@Component
export struct StatusDot {
  @Prop dotColor: string = '#34C759';
  @Prop @Watch('onBreathingChange') breathing: boolean = false;
  @State private pulse: boolean = false;

  private onBreathingChange(): void {
    this.pulse = this.breathing;
  }

  build() {
    Column()
      .width(7)
      .height(7)
      .borderRadius(4)
      .backgroundColor(this.dotColor)
      .opacity(this.breathing && this.pulse ? 0.35 : 1.0)
      .animation(this.breathing ? {
        duration: 900,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
      } : undefined)
      .onAppear(() => {
        if (this.breathing) {
          this.pulse = true;
        }
      })
  }
}

@Component
export struct DeviceFormTile {
  @Prop form: string = '';
  @Prop isDark: boolean = false;
  @Prop offline: boolean = false;
  @Prop askIn: boolean = false;
  @Prop remembered: boolean = false;

  private c(): RcColorPalette {
    return paletteFor(this.isDark);
  }

  private glyphColor(): string {
    if (this.askIn) return this.c().warnText;
    if (this.offline) return this.c().label3;
    return this.c().label;
  }

  @Builder
  desktopGlyph() {
    Column({ space: 2 }) {
      Column()
        .width(20)
        .height(13)
        .borderRadius(2.5)
        .border({ width: 1.6, color: this.glyphColor() })
      Row()
        .width(9)
        .height(1.8)
        .borderRadius(1)
        .backgroundColor(this.glyphColor())
    }
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  laptopGlyph() {
    Column({ space: 1.5 }) {
      Column()
        .width(18)
        .height(12)
        .borderRadius({ topLeft: 2.5, topRight: 2.5, bottomLeft: 1, bottomRight: 1 })
        .border({ width: 1.6, color: this.glyphColor() })
      Row()
        .width(22)
        .height(2)
        .borderRadius(1)
        .backgroundColor(this.glyphColor())
    }
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.form === 'phone') {
          SymbolGlyph($r('sys.symbol.phone'))
            .fontSize(20)
            .fontColor([this.glyphColor()])
        } else if (this.form === 'tablet') {
          SymbolGlyph($r('sys.symbol.pad'))
            .fontSize(20)
            .fontColor([this.glyphColor()])
        } else if (this.form === 'laptop') {
          this.laptopGlyph()
        } else {
          this.desktopGlyph()
        }
      }
      .width(40)
      .height(40)
      .borderRadius(11)
      .backgroundColor(this.offline ? this.c().iconTileOff : Color.Transparent)
      .linearGradient(this.offline ? undefined : {
        angle: 180,
        colors: this.askIn
          ? [['#42FFAA32', 0.0], ['#1FFFAA32', 1.0]]
          : [[this.c().iconTileTop, 0.0], [this.c().iconTileBottom, 1.0]],
      })
      .border({
        width: 0.75,
        color: this.askIn ? '#55FFAA32' : (this.offline ? this.c().iconTileRing : this.c().iconTileRim),
      })

      if (this.remembered && !this.offline && !this.askIn) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(8)
            .fontWeight(FontWeight.Bold)
            .fontColor([this.c().trustFg])
        }
        .width(15)
        .height(15)
        .borderRadius(8)
        .backgroundColor(this.c().trustBg)
        .border({ width: 1.5, color: this.c().trustCut })
        .offset({ x: 3, y: 3 })
      }
    }
    .width(40)
    .height(40)
  }
}
