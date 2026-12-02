package hx.filters;

import hx.display.BitmapData;
import hx.display.Image;

/**
 * 使用位图渲染的渲染滤镜，可以将渲染对象渲染为位图进行显示；该滤镜的位图渲染尺寸会保持与舞台尺寸一致，不会因为渲染对象的尺寸而改变。
 */
class StageBitmapRenderFilter extends RenderFilter {
	/**
	 * 位图渲染数据
	 */
	public var bitmapData:BitmapData;

	public var keep:Bool = false;

	// 归属在初始化时确定，不能通过修改 keep 将借用位图变成自有位图。
	private var ownsBitmapData:Bool;

	public function new(keep:Bool = false) {
		this.keep = keep;
		super();
	}

	override function init() {
		super.init();
		isStageRenderFilter = true;
		ownsBitmapData = keep;
		if (ownsBitmapData)
			bitmapData = FilterBitmap.resizeToStage(null);
		else
			bitmapData = new StageBitmapData();
		var image = new Image();
		image.data = bitmapData;
		this.render = image;
	}

	override function dispose():Void {
		if (bitmapData != null) {
			// 池位图的 dispose 只断开借用，不负责释放池中纹理。
			bitmapData.dispose();
			bitmapData = null;
		}
		super.dispose();
	}

	override function updateStageSize() {
		super.updateStageSize();
		if (ownsBitmapData && bitmapData != null)
			FilterBitmap.resizeToStage(bitmapData);
	}
}
