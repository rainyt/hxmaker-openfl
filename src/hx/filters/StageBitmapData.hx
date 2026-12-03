package hx.filters;

import hx.core.Hxmaker;
import hx.core.OpenFlBitmapData;
import hx.display.IBitmapData;
import hx.display.BitmapData;
import hx.display.Quad;
import hx.geom.Matrix;

/**
 * 舞台位图数据，它们之间会进行共享，以便提高性能
 */
class StageBitmapData extends BitmapData {
	private static var __pool:Array<IBitmapData> = [];
	private static var __poolIndex:Int = 0;
	private static var __cacheSize:Int = 0;

	/**
	 * 缓存位图数据池的数量
	 * @param size 
	 */
	public static function cacheSize(size:Int):Void {
		__cacheSize = size < 0 ? 0 : size;
		// 缓存好了之后，进行一次简易的绘制进行激活
		var quad = new Quad(10, 10, 0xff0000);
		for (i in 0...__cacheSize) {
			if (__pool[i] == null) {
				__pool[i] = createRenderTarget();
				__pool[i].clear();
				__pool[i].draw(quad, new Matrix());
			}
		}
	}

	/**
	 * 获取当前缓存的位图数据数量
	 */
	public static var counts(get, never):Int;

	private static function get_counts():Int {
		return __pool.length;
	}

	/**
	 * 重置位图数据池
	 */
	public static function resetPool():Void {
		__poolIndex = 0;
	}

	private static var __lastUpdateTime:Float = 0;

	/**
	 * 更新位图数据池，持续6秒，超过6秒未被使用的位图数据会被释放
	 * @param dt 时间间隔
	 */
	public static function update(dt:Float):Void {
		// 舞台未重绘时，上一轮的绘制命令仍可能在取样，不能按帧统计判断闲置。
		if (__poolIndex > 0) {
			__lastUpdateTime = 0;
			return;
		}
		__lastUpdateTime += dt;
		if (__lastUpdateTime > 6) {
			disposeAll();
		}
	}

	/**
	 * 回收闲置池槽位；强制模式同时清除已借用和预缓存的位图
	 */
	public static function disposeAll(force:Bool = false):Void {
		var keep = force ? 0 : (__cacheSize > __poolIndex ? __cacheSize : __poolIndex);
		if (force) {
			resetPool();
			__lastUpdateTime = 0;
		}
		if (__pool.length <= keep)
			return;
		for (index in keep...__pool.length) {
			var bitmap = __pool[index];
			if (bitmap != null)
				bitmap.dispose();
		}
		__pool.resize(keep);
	}

	private static function createRenderTarget():IBitmapData {
		return OpenFlBitmapData.createRenderTarget(Std.int(Hxmaker.engine.stageWidth), Std.int(Hxmaker.engine.stageHeight));
	}

	public function new() {
		super();
	}

	/** 只结束借用，底层纹理由纹理池统一释放。 */
	override public function dispose():Void {
		data = null;
	}

	override function clear() {
		if (__pool[__poolIndex] == null) {
			__pool[__poolIndex] = createRenderTarget();
		}
		this.data = __pool[__poolIndex];
		__poolIndex++;
		super.clear();
	}
}
