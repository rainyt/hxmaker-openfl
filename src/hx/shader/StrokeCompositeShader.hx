package hx.shader;

import hx.shader.StrokeShader.StrokeShaderGLSL;
import hx.utils.ColorUtils;
import openfl.display.ShaderParameter;
import VectorMath.ceil;
import VectorMath.clamp;
import VectorMath.length;
import VectorMath.max;
import VectorMath.min;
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
			if (strokeRadius <= 3.) {
				// 细描边用像素对齐的圆盘，最外一圈逐渐降低权重。
				var radius:Int = int(ceil(strokeRadius));
				for (y in -3...4) {
					if (y > radius || coverage >= 1.)
						break;
					if (y >= -radius) {
						for (x in -3...4) {
							if (x > radius || coverage >= 1.)
								break;
							if (x >= -radius && (x != 0 || y != 0)) {
								var offset:Vec2 = vec2(float(x), float(y));
								var weight:Float = clamp(strokeRadius + 1. - length(offset), 0., 1.);
								if (weight > 0.)
									coverage = max(coverage, readColor(gl_openfl_TextureCoordv + offset * strokeTexel).a * weight);
							}
						}
					}
				}
			} else {
				// 粗描边维持最多 11 圈，高清纹理增大半径时拉开环间距。
				var stride:Float = max(1., strokeRadius / 11.);
				for (i in 1...12) {
					if (float(i - 1) * stride >= strokeRadius || coverage >= 1.)
						break;
					var axis:Vec2 = strokeTexel * min(float(i) * stride, strokeRadius);
					var diagonal:Vec2 = axis * 0.70710678;
					coverage = max(coverage, readColor(gl_openfl_TextureCoordv + vec2(axis.x, 0.)).a);
					coverage = max(coverage, readColor(gl_openfl_TextureCoordv - vec2(axis.x, 0.)).a);
					coverage = max(coverage, readColor(gl_openfl_TextureCoordv + vec2(0., axis.y)).a);
					coverage = max(coverage, readColor(gl_openfl_TextureCoordv - vec2(0., axis.y)).a);
					coverage = max(coverage, readColor(gl_openfl_TextureCoordv + diagonal).a);
					coverage = max(coverage, readColor(gl_openfl_TextureCoordv - diagonal).a);
					coverage = max(coverage, readColor(gl_openfl_TextureCoordv + vec2(diagonal.x, -diagonal.y)).a);
					coverage = max(coverage, readColor(gl_openfl_TextureCoordv + vec2(-diagonal.x, diagonal.y)).a);
				}
			}
			// 扩张覆盖率已经包含原字，只用描边颜色补足新增的覆盖率。
			gl_FragColor += strokeColor * ((coverage - color.a) * gl_openfl_Alphav);
		}
	}
}
