package hx.filters;

import hx.display.Image;
import hx.display.DisplayObject;

/**
 * 泛光滤镜
 */
class BloomFilter extends StageBitmapRenderFilter {
	private var __thresholdImage:Image;

	private var __bloomImage:Image;

	override function init() {
		super.init();
		// 高光图
		__thresholdImage = new Image();
		FilterBitmap.resizeStageImage(__thresholdImage);
		__thresholdImage.shader = new hx.shader.ColorThresholdShader(0.8);

		// 泛光图
		__bloomImage = new Image();
		FilterBitmap.resizeStageImage(__bloomImage);
		__bloomImage.shader = new hx.shader.KawaseBloomShader(24);
	}

	override function updateStageSize() {
		super.updateStageSize();
		if (__thresholdImage.data != null)
			FilterBitmap.resizeStageImage(__thresholdImage);
		if (__bloomImage.data != null)
			FilterBitmap.resizeStageImage(__bloomImage);
	}

	override function dispose():Void {
		FilterBitmap.releaseImage(__thresholdImage);
		FilterBitmap.releaseImage(__bloomImage);
		__thresholdImage.shader = null;
		__bloomImage.shader = null;
		super.dispose();
	}

	override function update(display:DisplayObject, dt:Float) {
		super.update(display, dt);
		// 先提取泛光区域的颜色
		__thresholdImage.data.clear();
		__thresholdImage.data.draw(display);
		// 渲染原始图
		this.bitmapData.clear();
		this.bitmapData.draw(display);
		// 将泛光区域叠加上去
		__bloomImage.data.clear();
		__bloomImage.data.draw(__thresholdImage);
		this.bitmapData.draw(__bloomImage);
	}
}
