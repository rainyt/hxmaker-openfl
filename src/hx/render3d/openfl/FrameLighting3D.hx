package hx.render3d.openfl;

import hx.display3d.Camera3D;
import hx.geom.Matrix3D;
import hx.geom.Vector3D;
import hx.light.Environment3D;
import hx.light.DirectionalLight3D;
import hx.light.PointLight3D;
import lime.utils.Float32Array;

/** 每帧只打包一次环境参数；网格共享，切换材质不重新计算灯光。 */
class FrameLighting3D {
	public var params(default, null):Float32Array = new Float32Array(32);
	public var local(default, null):Float32Array = new Float32Array(36);
	public var lightVP(default, null):Matrix3D = new Matrix3D();
	public var lightValues(default, null):Float32Array = new Float32Array(16);
	public var inverseVP(default, null):Float32Array = new Float32Array(16);
	/** P3 云影每帧打包参数；关闭时不使用也不上传。 */
	public var cloudShadowA:Float32Array = new Float32Array(4);
	public var cloudShadowB:Float32Array = new Float32Array(4);
	private var _scratch:Matrix3D = new Matrix3D();

	public function new() {}

	public static inline function color(out:Float32Array, i:Int, rgb:Int, power:Float):Void {
		var r:Float = ((rgb >> 16) & 255) / 255;
		var g:Float = ((rgb >> 8) & 255) / 255;
		var b:Float = (rgb & 255) / 255;
		out[i] = r * r * power;
		out[i + 1] = g * g * power;
		out[i + 2] = b * b * power;
	}

	/** localCount 为已计入画质上限的局部光数量，shadowEnabled 为画质与请求合并后的结果。 */
	public function update(env:Environment3D, camera:Camera3D, vp:Matrix3D, localCount:Int, shadowEnabled:Bool):Void {
		camera.copyWorldTo(_scratch);
		var m:Array<Float> = _scratch.rawData;
		var ortho:Bool = camera.orthographicHeight > 0;
		for (i in 0...3) params[i] = m[(ortho ? 8 : 12) + i];
		params[3] = ortho ? 1 : 0;
		var sun:DirectionalLight3D = env.sun;
		var len:Float = sun.direction.length;
		if (!(len > 0 && Math.isFinite(len))) throw "方向光方向无效";
		params[4] = -sun.direction.x / len;
		params[5] = -sun.direction.y / len;
		params[6] = -sun.direction.z / len;
		params[7] = Math.max(0, env.exposure);
		color(params, 8, sun.color, Math.max(0, sun.intensity));
		params[11] = env.toneMapping ? 1 : 0;
		color(params, 12, env.ambientColor, env.ambientIntensity);
		color(params, 16, env.groundColor, env.ambientIntensity);
		params[15] = env.fogStart;
		params[19] = env.fogEnd > env.fogStart ? 1 / (env.fogEnd - env.fogStart) : 0;
		color(params, 20, env.fogColor, 1);
		var count:Int = localCount < 0 ? 0 : localCount > Environment3D.MAX_LOCAL_LIGHTS ? Environment3D.MAX_LOCAL_LIGHTS : localCount;
		params[23] = count;
		for (index in 0...count) {
			var light:PointLight3D = env.lights[index];
			var i:Int = index * 12;
			local[i] = light.position.x;
			local[i + 1] = light.position.y;
			local[i + 2] = light.position.z;
			local[i + 3] = 1 / Math.max(0.0001, light.range * light.range);
			color(local, i + 4, light.color, light.range > 0 ? Math.max(0, light.intensity) : 0);
			var dir:Vector3D = light.direction;
			var mag:Float = dir == null ? 0 : dir.length;
			if (mag > 0) {
				local[i + 7] = Math.cos(light.innerAngle * Math.PI / 180);
				local[i + 8] = dir.x / mag;
				local[i + 9] = dir.y / mag;
				local[i + 10] = dir.z / mag;
				local[i + 11] = Math.min(local[i + 7] - 0.0001, Math.cos(light.outerAngle * Math.PI / 180));
			} else local[i + 11] = -2;
		}
		params[24] = sun.shadowBias;
		params[25] = Math.max(0, Math.min(1, sun.shadowStrength));
		params[26] = sun.softShadows ? 1 : 0;
		for (i in 0...3) params[28 + i] = m[12 + i];
		if (shadowEnabled) updateShadow(sun);
		if (env.skyEnabled) {
			_scratch.copyRawDataFrom(vp.rawData);
			if (!_scratch.invert()) throw "天空投影不可逆";
			for (i in 0...16) inverseVP[i] = _scratch.rawData[i];
		}
	}

	/** 固定世界覆盖区域，避免相机轻微移动造成阴影跳动。光源方向为相机局部正 Z。 */
	private function updateShadow(sun:DirectionalLight3D):Void {
		var x:Float = params[4], y:Float = params[5], z:Float = params[6];
		var ax:Float = z, ay:Float = 0, az:Float = -x;
		if (Math.abs(y) > 0.999) { ax = 0; ay = -z; az = y; }
		var inv:Float = 1 / Math.sqrt(ax * ax + ay * ay + az * az);
		ax *= inv; ay *= inv; az *= inv;
		var m:Array<Float> = lightVP.rawData;
		var scale:Float = 2 / Math.max(0.01, sun.shadowExtent);
		m[0] = ax * scale; m[4] = ay * scale; m[8] = az * scale;
		m[1] = (y * az - z * ay) * scale;
		m[5] = (z * ax - x * az) * scale;
		m[9] = (x * ay - y * ax) * scale;
		m[2] = -x * scale * 0.5; m[6] = -y * scale * 0.5; m[10] = -z * scale * 0.5;
		var c:Vector3D = sun.shadowCenter;
		for (i in 0...3) m[12 + i] = -m[i] * c.x - m[4 + i] * c.y - m[8 + i] * c.z;
		for (i in 0...16) lightValues[i] = m[i];
	}
}
