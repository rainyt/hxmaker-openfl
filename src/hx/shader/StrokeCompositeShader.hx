package hx.shader;

import hx.shader.StrokeShader.StrokeShaderGLSL;
import hx.utils.ColorUtils;
import openfl.display.ShaderParameter;
import VectorMath.ceil;
import VectorMath.clamp;
import VectorMath.length;
import VectorMath.max;
import VectorMath.vec2;

/** 保留原图颜色的外描边着色器。 */
class StrokeCompositeShader extends MultiTextureShader {
	public static inline var MAX_RADIUS = 11;

	@:glFragmentHeader("
	uniform vec2 strokeTexel;
	uniform float strokeRadius;
	uniform vec4 strokeColor;
	")
	public function new() {
		super(new GLSLSource(StrokeShaderGLSL.vertexSource, StrokeCompositeGLSL.fragmentSource));
	}

	public function configure(width:Int, height:Int, radius:Float, color:UInt):Void {
		var texelParam:ShaderParameter<Float> = this.data.strokeTexel;
		texelParam.value = [1. / width, 1. / height];
		var radiusParam:ShaderParameter<Float> = this.data.strokeRadius;
		radiusParam.value = [radius];
		var rgb = ColorUtils.toShaderColor(color);
		var colorParam:ShaderParameter<Float> = this.data.strokeColor;
		colorParam.value = [rgb.r, rgb.g, rgb.b, 1.];
	}
}

private class StrokeCompositeGLSL extends GLSL {
	@:uniform var strokeTexel:Vec2;
	@:uniform var strokeRadius:Float;
	@:uniform var strokeColor:Vec4;

	@:precision("highp float")
	override function fragment():Void {
		super.fragment();
		if (color.a < 1. && strokeRadius > 0.) {
			var coverage:Float = color.a;
			// 小半径逐纹素采样；更宽的描边仍覆盖整个圆盘，而不是只沿八个方向取样。
			// 最多检查 15×15 的网格，限制大字号和高 DPI 下的离屏开销。
			var stride:Float = max(1., strokeRadius / 7.);
			var edge:Float = strokeRadius + 1.;
			var span:Int = int(ceil(edge / stride)) - 1;
			for (y in -7...8) {
				if (y > span || coverage >= 1.)
					break;
				if (y >= -span) {
					for (x in -7...8) {
						if (x > span || coverage >= 1.)
							break;
						if (x >= -span && (x != 0 || y != 0)) {
							var offset:Vec2 = vec2(float(x), float(y)) * stride;
							// 外圈保留一纹素的覆盖率渐变，避免边缘变成硬阶梯。
							var weight:Float = clamp(edge - length(offset), 0., 1.);
							if (weight > coverage)
								coverage = max(coverage, readColor(gl_openfl_TextureCoordv + offset * strokeTexel).a * weight);
						}
					}
				}
			}
			// 扩张覆盖率已经包含原字，只用描边颜色补足新增的覆盖率。
			gl_FragColor += strokeColor * ((coverage - color.a) * gl_openfl_Alphav);
		}
	}
}
