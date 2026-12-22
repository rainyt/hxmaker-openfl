package hx.render3d.openfl;

import haxe.io.Bytes;
import haxe.io.Float32Array;
import hx.material3d.Texture3D;

/** P3 云层与云影共用的平铺密度场。每次纹理读取同时取得两档密度和水平坡度。 */
class VolumeNoise3D {
	public static inline var MIN_SIZE:Int = 128;
	public static inline var SIZE:Int = 256;
	private static inline var REPEAT:Int = 10497;
	private static inline var LINEAR:Int = 9729;

	public static function create(maxTextureSize:Int = SIZE):Texture3D {
		var size:Int = maxTextureSize >= SIZE ? SIZE : MIN_SIZE;
		var bytes:Bytes = Bytes.alloc(size * size * 4);
		var large:CloudLattice = new CloudLattice(4, 17463);
		var mid:CloudLattice = new CloudLattice(8, 93181);
		var bend:CloudLattice = new CloudLattice(12, 21427);
		var puff:CloudLattice = new CloudLattice(13, 31121);
		var tuft:CloudLattice = new CloudLattice(29, 43331);
		var detail:CloudLattice = new CloudLattice(55, 70111);
		var grain:CloudLattice = new CloudLattice(101, 52951);
		var offset:Int = 0;
		for (row in 0...size) {
			var v:Float = (row + 0.5) / size;
			for (col in 0...size) {
				var u:Float = (col + 0.5) / size;
				// 扭曲采样坐标打散规则网格，粗细两档共用云团位置。
				var x:Float = u + (bend.sample(u, v) - 0.5) * 0.046;
				var y:Float = v + (bend.sample(v + 0.27, u + 0.53) - 0.5) * 0.046;
				var body:Float = 0.5 + (large.sample(x, y) - 0.5) * 0.67 + (mid.sample(x, y) - 0.5) * 0.48;
				var fine:Float = detail.sample(x, y) - 0.5;
				var wisps:Float = grain.sample(x, y) - 0.5;
				var lobes:Float = puff.billow(x + fine * 0.012, y + wisps * 0.008) - 0.55;
				var edges:Float = tuft.billow(x + wisps * 0.006, y - fine * 0.006) - 0.55;
				bytes.set(offset, toByte(body + lobes * 0.31 + edges * 0.17 + fine * 0.13 + wisps * 0.075));
				bytes.set(offset + 1, toByte(body + lobes * 0.15));
				offset += 4;
			}
		}
		// 跨贴图边界取差分，存入 BA。着色时按实际主光方向计算亮面，不额外向太阳步进。
		var mask:Int = size - 1;
		var slope:Float = size / SIZE * (1.65 / 255);
		for (row in 0...size) {
			var base:Int = row * size;
			var above:Int = ((row - 1) & mask) * size;
			var below:Int = ((row + 1) & mask) * size;
			for (col in 0...size) {
				var dx:Int = bytes.get((base + ((col - 1) & mask)) * 4) - bytes.get((base + ((col + 1) & mask)) * 4);
				var dz:Int = bytes.get((above + col) * 4) - bytes.get((below + col) * 4);
				var i:Int = (base + col) * 4;
				bytes.set(i + 2, toByte(0.5 + dx * slope));
				bytes.set(i + 3, toByte(0.5 + dz * slope));
			}
		}
		return new Texture3D(size, size, bytes, REPEAT, REPEAT, true, LINEAR);
	}

	private static inline function toByte(value:Float):Int {
		var n:Int = Std.int(value * 255 + 0.5);
		return n < 0 ? 0 : n > 255 ? 255 : n;
	}
}

/** 固定种子的周期格点。仅在生成噪声纹理期间使用，预先复制边界以减少循环内取模。 */
private class CloudLattice {
	private var _period:Int;
	private var _stride:Int;
	private var _values:Float32Array;

	public function new(period:Int, seed:Int) {
		_period = period;
		_stride = period + 3;
		_values = new Float32Array(_stride * _stride);
		var state:Int = seed;
		for (row in 0...period) for (col in 0...period) {
			state ^= state << 13;
			state ^= state >>> 17;
			state ^= state << 5;
			_values[(row + 1) * _stride + col + 1] = (state >>> 8) / 16777216.0;
		}
		for (row in 0..._stride) for (col in 0..._stride) {
			if (row >= 1 && row <= period && col >= 1 && col <= period) continue;
			var y:Int = 1 + (row - 1 + period) % period;
			var x:Int = 1 + (col - 1 + period) % period;
			_values[row * _stride + col] = _values[y * _stride + x];
		}
	}

	public function sample(u:Float, v:Float):Float {
		var x:Float = (u - Math.floor(u)) * _period;
		var y:Float = (v - Math.floor(v)) * _period;
		var i:Int = Std.int(x), j:Int = Std.int(y);
		var index:Int = (j + 1) * _stride + i + 1;
		x -= i;
		y -= j;
		x *= x * (3 - 2 * x);
		y *= y * (3 - 2 * y);
		var a:Float = _values[index] + (_values[index + 1] - _values[index]) * x;
		index += _stride;
		var b:Float = _values[index] + (_values[index + 1] - _values[index]) * x;
		return a + (b - a) * y;
	}

	/** 以周围九个格点中的最近距离塑造圆润的云瓣。 */
	public function billow(u:Float, v:Float):Float {
		var x:Float = (u - Math.floor(u)) * _period;
		var y:Float = (v - Math.floor(v)) * _period;
		var i:Int = Std.int(x), j:Int = Std.int(y);
		x -= i;
		y -= j;
		var nearest:Float = 1;
		for (row in 0...3) {
			var index:Int = (j + row) * _stride + i;
			for (col in 0...3) {
				var dx:Float = col - 0.92 + 0.84 * _values[index] - x;
				var dy:Float = row - 0.92 + 0.84 * _values[index + _stride] - y;
				nearest = Math.min(nearest, dx * dx + dy * dy);
				index++;
			}
		}
		return Math.max(0, 1 - nearest * 2.45);
	}
}
