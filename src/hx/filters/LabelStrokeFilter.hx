package hx.filters;

import hx.core.Hxmaker;
import hx.core.Render;
import hx.display.DisplayObject;
import hx.display.Image;
import hx.geom.Matrix;
import hx.shader.StrokeCompositeShader;

/** 保留原文字颜色和字形覆盖率的描边滤镜。 */
@:access(hx.display.DisplayObject)
class LabelStrokeFilter extends DisplayObjectFilter {
	private static var shader:StrokeCompositeShader;
	private final source = new Image();
	private final output = new Image();
	private final radius:Int;
	private final color:UInt;
	private var cacheScale:Float = 1.;

	public function new(size:Int, color:UInt) {
		this.radius = Std.int(Math.max(0, Math.min(size, StrokeCompositeShader.MAX_RADIUS)));
		this.color = color;
		super();
	}

	override function init():Void {
		if (shader == null)
			shader = new StrokeCompositeShader();
	}

	override function update(display:DisplayObject, dt:Float):Void {
		super.update(display, dt);
		var renderer = Hxmaker.engine == null ? null : Hxmaker.engine.renderer;
		var scale = renderer == null ? 1. : cast(renderer, Render).__labelFilterScale;
		if (!__dirty && cacheScale == scale)
			return;
		__dirty = false;
		cacheScale = scale;
		var bounds = display.getBounds();
		if (bounds.width <= 0 || bounds.height <= 0) {
			FilterBitmap.releaseImage(source);
			FilterBitmap.releaseImage(output);
			render = null;
			return;
		}

		// 两侧各留一圈透明像素，避免纹理边缘被拉伸。
		var texelRadius = radius * scale;
		var padding = Math.ceil(texelRadius) + 1;
		var width = Math.ceil(bounds.width * scale) + 2 * padding;
		var height = Math.ceil(bounds.height * scale) + 2 * padding;
		translateX = bounds.x - padding / scale;
		translateY = bounds.y - padding / scale;
		FilterBitmap.resizeImage(source, width, height);
		FilterBitmap.resizeImage(output, width, height);
		source.data.clear();

		var matrix = new Matrix(scale, 0, 0, scale, -translateX * scale, -translateY * scale);
		var world = display.__worldTransform.clone();
		var alpha = display.__worldAlpha;
		display.__worldTransform.identity();
		display.__worldAlpha = 1;
		source.data.draw(display, matrix, null, false);
		display.__worldTransform.copyFrom(world);
		display.__worldAlpha = alpha;

		output.data.clear();
		shader.configure(width, height, texelRadius, color);
		source.shader = shader;
		output.data.draw(source);
		render = output;
		updateTransform(display);
	}

	override function updateTransform(display:DisplayObject):Void {
		if (render == null)
			return;
		var world = display.__worldTransform;
		var inverseScale = 1. / cacheScale;
		// 先把纹素转回本地逻辑坐标，再应用原文字的世界变换。
		var result = render.__worldTransform;
		result.a = world.a * inverseScale;
		result.b = world.b * inverseScale;
		result.c = world.c * inverseScale;
		result.d = world.d * inverseScale;
		result.tx = world.a * translateX + world.c * translateY + world.tx;
		result.ty = world.b * translateX + world.d * translateY + world.ty;
		render.__worldAlpha = display.__worldAlpha;
	}

	override function dispose():Void {
		FilterBitmap.releaseImage(source);
		FilterBitmap.releaseImage(output);
		source.shader = null;
		super.dispose();
	}
}
