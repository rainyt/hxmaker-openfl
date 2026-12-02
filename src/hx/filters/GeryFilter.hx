package hx.filters;

import hx.shader.GeryShader;
import hx.display.Image;
import hx.display.DisplayObject;

/**
 * 灰度滤镜
 */
class GeryFilter extends DisplayObjectFilter {
	private var image = new Image();
	private var input = new Image();

	override function update(display:DisplayObject, dt:Float) {
		super.update(display, dt);
		if (__dirty) {
			__dirty = false;
			var rect = display.getBounds();
			var width = Std.int(rect.width);
			var height = Std.int(rect.height);
			if (width <= 0 || height <= 0) {
				FilterBitmap.releaseImage(image);
				FilterBitmap.releaseImage(input);
				render = null;
				return;
			}
			FilterBitmap.resizeImage(image, width, height);
			FilterBitmap.resizeImage(input, width, height);
			input.data.clear();
			var oldShader = display.shader;
			display.shader = GeryShader.getInstance();
			this.drawToBitmapData(input.data, display);
			display.shader = oldShader;
			image.data.clear();
			image.data.draw(input);
			this.render = image;
			this.updateTransform(display);
		}
	}

	override function dispose():Void {
		FilterBitmap.releaseImage(image);
		FilterBitmap.releaseImage(input);
		super.dispose();
	}
}
