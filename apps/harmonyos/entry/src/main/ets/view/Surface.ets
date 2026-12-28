import { hilog } from '@kit.PerformanceAnalysisKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import lazy { uiMaterial } from '@kit.ArkUI';

// 只给悬浮控件使用材质，长列表和地图本身无需逐帧模糊。
export enum SurfaceRole {
  Overlay,
  NavigationTitle
}

export class FloatingSurface implements AttributeModifier<CommonAttribute> {
  private role: SurfaceRole;

  constructor(role: SurfaceRole = SurfaceRole.Overlay) {
    this.role = role;
  }

  private static reported: boolean = false;

  private report(mode: string): void {
    if (!FloatingSurface.reported) {
      hilog.info(0, 'RunnerSurface', 'API %{public}d, material: %{public}s', deviceInfo.sdkApiVersion, mode);
      FloatingSurface.reported = true;
    }
  }

  applyNormalAttribute(node: CommonAttribute): void {
    // 普通浮层不在系统材质作用域内，即使能力检测通过也会被静默忽略。
    if (this.role === SurfaceRole.NavigationTitle && deviceInfo.sdkApiVersion >= 26) {
      try {
        if (uiMaterial.isImmersiveMaterialSupported()) {
          node.systemMaterial(new uiMaterial.ImmersiveMaterial({
            style: uiMaterial.ImmersiveStyle.REGULAR,
            interactive: true,
            applyShadow: true,
            lightEffect: { color: Color.White }
          }));
          this.report('immersive');
          return;
        }
      } catch {
        this.report('material service unavailable');
      }
    }
    if (this.role === SurfaceRole.NavigationTitle) {
      this.report('blur fallback');
    }
    node.backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: ThemeColorMode.SYSTEM })
      .border({ width: 1, color: $r('app.color.glass_edge') })
      .shadow({ radius: 16, offsetY: 4, color: '#29122546' });
  }
}

export function reveal(): TransitionEffect {
  return TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 8 }))
    .animation({ duration: 200, curve: Curve.EaseOut });
}
