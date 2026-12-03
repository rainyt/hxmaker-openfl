package hx.core;

import openfl.geom.Rectangle;
import hx.display.BlendMode;
import hx.geom.Matrix;
import hx.display.DisplayObject;
import openfl.display.BitmapData;
import hx.display.IBitmapData;

/**
 * OpenFL纹理
 */
class OpenFlBitmapData implements IBitmapData {
	/**
	 * 通过`openfl.display.BitmapData`创建`hx.display.BitmapData`
	 * @param bitmapData 
	 * @return hx.display.BitmapData
	 */
	public static function fromBitmapData(bitmapData:BitmapData):hx.display.BitmapData {
		return hx.display.BitmapData.formData(new OpenFlBitmapData(bitmapData));
	}

	/**
	 * 创建一个指定大小的`hx.display.BitmapData`
	 * @param width 宽度
	 * @param height 高度
	 * @param transparent 是否透明
	 * @param fillColor 填充颜色
	 * @return hx.display.BitmapData
	 */
	public static function fromSize(width:Int, height:Int, transparent:Bool = false, fillColor:Int = 0xffffff):hx.display.BitmapData {
		return fromBitmapData(new BitmapData(width, height, transparent, fillColor));
	}

	/** 独占的离屏目标，不会和外部位图共享硬件纹理。 */
	@:allow(hx.filters)
	private static function createRenderTarget(width:Int, height:Int):OpenFlBitmapData {
		var target = new OpenFlBitmapData(new BitmapData(width, height, true, 0x0));
		target.__ownsRenderTexture = true;
		return target;
	}

	private var __ownsRenderTexture:Bool = false;

	private static var __bitmapDataRender:Render;

	public static function getBitmapDataRender():Render {
		if (__bitmapDataRender == null) {
			__bitmapDataRender = new Render();
		}
		return __bitmapDataRender;
	}

	private var __root:BitmapData;

	public function new(root:BitmapData) {
		this.__root = root;
	}

	public function getTexture():Dynamic {
		return __root;
	}

	public function getWidth():Int {
		return __root != null ? __root.width : 0;
	}

	public function getHeight():Int {
		return __root != null ? __root.height : 0;
	}

	public function draw(source:DisplayObject, matrix:Matrix, ?blendMode:BlendMode, updateTransform:Bool = true):Void {
		var render = getBitmapDataRender();
		render.enableRenderFilterDisplayObject = source;
		render.clear();
		if (__root.readable) {
			__root.disposeImage();
		}
		if (updateTransform) {
			if (source.stage != null && @:privateAccess source.stage.__transformDirty) {
				@:privateAccess source.stage.__updateTransform(null);
			} else if (@:privateAccess source.__transformDirty) {
				@:privateAccess source.__updateTransform(null);
			}
		}
		render.renderDisplayObject(source);
		render.endFill();
		render.enableRenderFilterDisplayObject = null;
		__root.draw(render.stage, new openfl.geom.Matrix(matrix.a, matrix.b, matrix.c, matrix.d, matrix.tx, matrix.ty), null);
		render.clear();
		// for (data in render.imageBufferData) {
		// data.drawDisplayList = [];
		// }
	}

	/**
	 * 清除当前位图数据
	 */
	public function clear(?rect:hx.geom.Rectangle):Void {
		if (__root.readable) {
			__root.disposeImage();
		}
		__root.fillRect(rect != null ? new Rectangle(rect.x, rect.y, rect.width, rect.height) : __root.rect, 0);
	}

	/**
	 * 释放位图数据
	 */
	public function dispose():Void {
		#if !flash
		if (__ownsRenderTexture) {
			var texture = @:privateAccess __root.__texture;
			if (texture != null) {
				// 兼容会自行释放纹理的 OpenFL 版本，避免后续 BitmapData.dispose 重复释放。
				@:privateAccess __root.__texture = null;
				texture.dispose();
			}
		}
		#end
		__root.dispose();
	}
}
