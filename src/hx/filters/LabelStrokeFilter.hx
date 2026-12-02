package hx.filters;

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
		if (!__dirty)
			return;
		__dirty = false;
		var bounds = display.getBounds();
		if (bounds.width <= 0 || bounds.height <= 0) {
			FilterBitmap.releaseImage(source);
			FilterBitmap.releaseImage(output);
			render = null;
			return;
		}

		// 两侧各留一圈透明像素，避免纹理边缘被拉伸。
		var padding = radius + 1;
		var width = Math.ceil(bounds.width) + 2 * padding;
		var height = Math.ceil(bounds.height) + 2 * padding;
		translateX = bounds.x - padding;
		translateY = bounds.y - padding;
		FilterBitmap.resizeImage(source, width, height);
		FilterBitmap.resizeImage(output, width, height);
		source.data.clear();

		var matrix = new Matrix();
		matrix.translate(-translateX, -translateY);
		var world = display.__worldTransform.clone();
		var alpha = display.__worldAlpha;
		display.__worldTransform.identity();
		display.__worldAlpha = 1;
		source.data.draw(display, matrix, null, false);
		display.__worldTransform.copyFrom(world);
		display.__worldAlpha = alpha;

		output.data.clear();
		shader.configure(width, height, radius, color);
		source.shader = shader;
		output.data.draw(source);
		render = output;
		updateTransform(display);
	}

	override function dispose():Void {
		FilterBitmap.releaseImage(source);
		FilterBitmap.releaseImage(output);
		source.shader = null;
		super.dispose();
	}
}
