package hx.filters;

import hx.core.Hxmaker;
import hx.core.OpenFlBitmapData;
import hx.display.BitmapData;
import hx.display.Image;

/** 滤镜独占的离屏位图；不要把纹理池的借用位图传给这些方法。 */
class FilterBitmap {
	public static function resize(bitmap:BitmapData, width:Int, height:Int):BitmapData {
		if (bitmap == null)
			bitmap = new BitmapData();
		if (bitmap.data == null || bitmap.width != width || bitmap.height != height) {
			var replacement = OpenFlBitmapData.createRenderTarget(width, height);
			bitmap.dispose();
			bitmap.data = replacement;
		}
		return bitmap;
	}

	public static inline function resizeToStage(bitmap:BitmapData):BitmapData {
		return resize(bitmap, Std.int(Hxmaker.engine.stageWidth), Std.int(Hxmaker.engine.stageHeight));
	}

	public static function resizeImage(image:Image, width:Int, height:Int):Void {
		var previous = image.data;
		var bitmap = resize(previous, width, height);
		if (previous != bitmap)
			image.data = bitmap;
	}

	public static inline function resizeStageImage(image:Image):Void {
		resizeImage(image, Std.int(Hxmaker.engine.stageWidth), Std.int(Hxmaker.engine.stageHeight));
	}

	public static function releaseImage(image:Image):Void {
		if (image != null && image.data != null) {
			image.data.dispose();
			image.data = null;
		}
	}
}
