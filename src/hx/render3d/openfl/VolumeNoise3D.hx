package hx.render3d.openfl;

import haxe.io.Bytes;
import hx.material3d.Texture3D;

/** P3 体积云与云影共享的确定性 128² 可平铺噪声源（RGBA8 原始数据约 64 KiB），仅在首次实际需要时生成。 */
class VolumeNoise3D {
	public static inline var SIZE:Int = 128;
	private static inline var REPEAT:Int = 10497;
	private static inline var LINEAR:Int = 9729;

	public static function create():Texture3D {
		var bytes:Bytes = Bytes.alloc(SIZE * SIZE * 4);
		var offset:Int = 0;
		for (row in 0...SIZE) {
			var y:Float = (row + 0.5) / SIZE;
			for (col in 0...SIZE) {
				var x:Float = (col + 0.5) / SIZE;
				// 各通道使用不同周期的可平铺值噪声：R 大尺度覆盖，G 中频形状，B 细节侵蚀，A 大范围变化。
				var r:Float = sample(x, y, 6, 17) * 0.58 + sample(x, y, 12, 29) * 0.28 + sample(x, y, 24, 43) * 0.14;
				var g:Float = sample(x, y, 12, 61) * 0.48 + sample(x, y, 24, 73) * 0.32 + sample(x, y, 48, 89) * 0.20;
				var b:Float = billow(x, y, 24, 103) * 0.52 + sample(x, y, 48, 127) * 0.30 + sample(x, y, 64, 149) * 0.18;
				var a:Float = sample(x, y, 4, 167) * 0.62 + sample(x, y, 8, 191) * 0.38;
				bytes.set(offset++, toByte(r));
				bytes.set(offset++, toByte(g));
				bytes.set(offset++, toByte(b));
				bytes.set(offset++, toByte(a));
			}
		}
		return new Texture3D(SIZE, SIZE, bytes, REPEAT, REPEAT, true, LINEAR);
	}

	private static inline function toByte(value:Float):Int {
		var n:Int = Std.int(value * 255 + 0.5);
		return n < 0 ? 0 : n > 255 ? 255 : n;
	}

	private static function billow(x:Float, y:Float, period:Int, seed:Int):Float {
		var n:Float = sample(x, y, period, seed);
		return 1 - Math.abs(n * 2 - 1);
	}

	private static function sample(x:Float, y:Float, period:Int, seed:Int):Float {
		var px:Float = x * period, py:Float = y * period;
		var ix:Int = Std.int(Math.floor(px)), iy:Int = Std.int(Math.floor(py));
		var fx:Float = px - ix, fy:Float = py - iy;
		var ux:Float = fx * fx * (3 - 2 * fx);
		var uy:Float = fy * fy * (3 - 2 * fy);
		var x0:Int = wrap(ix, period), x1:Int = wrap(ix + 1, period);
		var y0:Int = wrap(iy, period), y1:Int = wrap(iy + 1, period);
		var a:Float = hash(x0, y0, seed), b:Float = hash(x1, y0, seed);
		var c:Float = hash(x0, y1, seed), d:Float = hash(x1, y1, seed);
		var top:Float = a + (b - a) * ux;
		var bottom:Float = c + (d - c) * ux;
		return top + (bottom - top) * uy;
	}

	private static inline function wrap(value:Int, period:Int):Int {
		var v:Int = value % period;
		return v < 0 ? v + period : v;
	}

	private static inline function hash(x:Int, y:Int, seed:Int):Float {
		var n:Int = (x * 127 + y * 311 + seed * 74) & 0xffff;
		n = (n ^ (n >> 7)) * 269;
		n = (n ^ (n >> 9)) & 0xffff;
		return n / 65535.0;
	}
}
