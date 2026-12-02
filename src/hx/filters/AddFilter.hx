package hx.filters;

import hx.display.DisplayObject;
import hx.display.Image;

/**
 * 加法滤镜，这是提供给图层容器的滤镜，如果非容器，则直接使用`ADD`渲染即可
 */
class AddFilter extends StageBitmapRenderFilter {
	public var displayImage:Image;

	override function init() {
		super.init();
		displayImage = new Image(FilterBitmap.resizeToStage(null));
		this.render = displayImage;
		this.render.blendMode = ADD;
	}

	override function updateStageSize() {
		super.updateStageSize();
		if (displayImage != null)
			FilterBitmap.resizeStageImage(displayImage);
	}

	override function dispose():Void {
		FilterBitmap.releaseImage(displayImage);
		displayImage = null;
		super.dispose();
	}

	override function update(display:DisplayObject, dt:Float) {
		super.update(display, dt);
		displayImage.data.clear();
		displayImage.data.draw(display);
	}
}
