package hx.render3d.openfl;

import hx.geom.Vector3D;
import hx.light.CloudQuality3D;
import hx.light.Environment3D;
import hx.light.Sky3D;
import hx.material3d.CubeTexture3D;
import hx.material3d.Texture3D;
import hx.render3d.QualityTier3D;

/** 每帧复用的天空解析结果，统一处理模式、混合上限、日月方向、云档和画质约束。 */
class SkyFrame3D {
	public static inline var MODE_GRADIENT:Int = 0;
	public static inline var MODE_PANORAMA:Int = 1;
	public static inline var MODE_CUBE:Int = 2;
	public static inline var MODE_PROCEDURAL:Int = 3;
	public static inline var MODE_PANORAMA_BLEND:Int = 4;
	public static inline var MODE_CUBE_BLEND:Int = 5;

	public var active:Bool = false;
	public var mode:Int = MODE_GRADIENT;
	public var cube0:CubeTexture3D;
	public var cube1:CubeTexture3D;
	public var tex0:Texture3D;
	public var tex1:Texture3D;
	public var blend:Float = 0;
	public var clouds:CloudQuality3D = OFF;
	public var cloudScale:Float = 1.45;
	public var cloudCoverage:Float = 0.48;
	public var cloudSoftness:Float = 0.28;
	public var cloudOffsetX:Float = 0;
	public var cloudOffsetY:Float = 0;
	public var sunEnabled:Bool = false;
	public var sunFollow:Bool = false;
	public var sunX:Float = 0;
	public var sunY:Float = 1;
	public var sunZ:Float = 0;
	public var sunColor:Int = 0xfff1d0;
	public var sunRadius:Float = 2.2;
	public var sunGlow:Float = 1;
	public var moonEnabled:Bool = false;
	public var moonFollow:Bool = false;
	public var moonX:Float = 0;
	public var moonY:Float = 1;
	public var moonZ:Float = 0;
	public var moonColor:Int = 0xdfe9ff;
	public var moonRadius:Float = 1.6;
	public var moonGlow:Float = 0.35;
	public var extended:Bool = false;
	public var variant:Int = 0;
	public var statsMode:String = null;
	public var textureReads:Int = 0;
	public var warning:String = null;

	public function new() {}

	public function clear():Void {
		if (!active) return;
		active = false;
		mode = MODE_GRADIENT;
		cube0 = cube1 = null;
		tex0 = tex1 = null;
		blend = 0;
		clouds = OFF;
		sunEnabled = moonEnabled = sunFollow = moonFollow = false;
		extended = false;
		variant = 0;
		statsMode = null;
		textureReads = 0;
		warning = null;
	}

	/** 解析当前环境。只写入本对象的标量，不修改调用方的 Sky3D 或 Environment3D。 */
	public function resolve(env:Environment3D, effectiveTier:QualityTier3D):Void {
		active = true;
		var sky:Sky3D = env.sky;
		warning = null;
		extended = false;
		cube0 = cube1 = null;
		tex0 = tex1 = null;
		blend = 0;
		sunEnabled = moonEnabled = false;
		sunFollow = moonFollow = false;
		var procedural:Bool = sky != null && sky.procedural;
		var primaryCube:CubeTexture3D = env.skyCube;
		var primaryTex:Texture3D = env.skyTexture;
		var blendRequest:Float = sky == null ? 0 : safeRange(sky.blend, 0, 1, 0);
		var secondCube:CubeTexture3D = sky == null ? null : sky.secondCube;
		var secondTex:Texture3D = sky == null ? null : sky.secondTexture;
		if (procedural) {
			mode = MODE_PROCEDURAL;
		} else if (primaryCube != null) {
			if (blendRequest > 0 && secondCube != null && secondCube != primaryCube) {
				if (blendRequest >= 1) {
					mode = MODE_CUBE;
					cube0 = secondCube;
				} else {
					mode = MODE_CUBE_BLEND;
					cube0 = primaryCube;
					cube1 = secondCube;
					blend = blendRequest;
				}
			} else {
				mode = MODE_CUBE;
				cube0 = primaryCube;
				if (blendRequest > 0 && secondCube == null && secondTex != null)
					warning = "异类天空混合不受支持，已忽略第二全景，仅使用主六面天空";
			}
		} else if (primaryTex != null) {
			if (blendRequest > 0 && secondTex != null && secondTex != primaryTex) {
				if (blendRequest >= 1) {
					mode = MODE_PANORAMA;
					tex0 = secondTex;
				} else {
					mode = MODE_PANORAMA_BLEND;
					tex0 = primaryTex;
					tex1 = secondTex;
					blend = blendRequest;
				}
			} else {
				mode = MODE_PANORAMA;
				tex0 = primaryTex;
				if (blendRequest > 0 && secondTex == null && secondCube != null)
					warning = "异类天空混合不受支持，已忽略第二六面贴图，仅使用主全景天空";
			}
		} else {
			mode = MODE_GRADIENT;
		}

		var requestedClouds:CloudQuality3D = sky == null ? OFF : cloudValue(sky.clouds);
		if (effectiveTier == LOW) requestedClouds = OFF;
		else if (effectiveTier == MEDIUM && requestedClouds == HIGH) requestedClouds = LOW;
		clouds = requestedClouds;
		if (sky != null) {
			cloudScale = safeRange(sky.cloudScale, 0.1, 16, 1.45);
			cloudCoverage = safeRange(sky.cloudCoverage, 0, 1, 0.48);
			cloudSoftness = safeRange(sky.cloudSoftness, 0.01, 1, 0.28);
			cloudOffsetX = Math.isFinite(sky.cloudOffsetX) ? sky.cloudOffsetX : 0;
			cloudOffsetY = Math.isFinite(sky.cloudOffsetY) ? sky.cloudOffsetY : 0;
		}

		if (sky != null && sky.sunVisible) {
			var ok:Bool = false;
			if (sky.sunFollowMainLight) {
				if (env.sun != null && env.sun.direction != null) {
					var d:Vector3D = env.sun.direction;
					ok = setDirection(-d.x, -d.y, -d.z, true);
				}
				sunFollow = true;
			} else if (sky.sunDirection != null) {
				var d:Vector3D = sky.sunDirection;
				ok = setDirection(d.x, d.y, d.z, true);
			}
			sunEnabled = ok;
			sunColor = sky.sunColor;
			sunRadius = safeRange(sky.sunRadius, 0.05, 25, 2.2);
			sunGlow = safeRange(sky.sunGlow, 0, 8, 1);
		}
		if (sky != null && sky.moonVisible) {
			var ok:Bool = false;
			if (sky.moonFollowMainLight) {
				if (env.sun != null && env.sun.direction != null) {
					var d:Vector3D = env.sun.direction;
					ok = setDirection(-d.x, -d.y, -d.z, false);
				}
				moonFollow = true;
			} else if (sky.moonDirection != null) {
				var d:Vector3D = sky.moonDirection;
				ok = setDirection(d.x, d.y, d.z, false);
			}
			moonEnabled = ok;
			moonColor = sky.moonColor;
			moonRadius = safeRange(sky.moonRadius, 0.05, 25, 1.6);
			moonGlow = safeRange(sky.moonGlow, 0, 8, 0.35);
		}

		extended = sky != null && (mode == MODE_PROCEDURAL || mode == MODE_CUBE_BLEND || mode == MODE_PANORAMA_BLEND
			|| clouds != OFF || sunEnabled || moonEnabled);
		var cloudBits:Int = clouds == LOW ? 1 : clouds == HIGH ? 2 : 0;
		variant = mode | (cloudBits << 3) | (sunEnabled ? 32 : 0) | (moonEnabled ? 64 : 0);
		statsMode = switch (mode) {
			case MODE_PROCEDURAL: "procedural";
			case MODE_CUBE: "cube";
			case MODE_PANORAMA: "panorama";
			case MODE_CUBE_BLEND: "cubeBlend";
			case MODE_PANORAMA_BLEND: "panoramaBlend";
			default: "gradient";
		}
		textureReads = mode == MODE_CUBE_BLEND || mode == MODE_PANORAMA_BLEND ? 2 : mode == MODE_CUBE || mode == MODE_PANORAMA ? 1 : 0;
	}

	private function setDirection(x:Float, y:Float, z:Float, sun:Bool):Bool {
		if (!(Math.isFinite(x) && Math.isFinite(y) && Math.isFinite(z))) return false;
		var length:Float = Math.sqrt(x * x + y * y + z * z);
		if (!(length > 0.000001 && Math.isFinite(length))) return false;
		x /= length;
		y /= length;
		z /= length;
		if (sun) {
			sunX = x;
			sunY = y;
			sunZ = z;
		} else {
			moonX = x;
			moonY = y;
			moonZ = z;
		}
		return true;
	}

	private static inline function safeRange(value:Float, min:Float, max:Float, fallback:Float):Float {
		if (!Math.isFinite(value)) return fallback;
		return value < min ? min : value > max ? max : value;
	}

	private static inline function cloudValue(value:CloudQuality3D):CloudQuality3D {
		return value == LOW ? LOW : value == HIGH ? HIGH : OFF;
	}
}
