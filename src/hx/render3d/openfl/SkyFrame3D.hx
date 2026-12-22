package hx.render3d.openfl;

import hx.geom.Vector3D;
import hx.light.CloudQuality3D;
import hx.light.Environment3D;
import hx.light.Sky3D;
import hx.light.VolumeClouds3D;
import hx.material3d.CubeTexture3D;
import hx.material3d.Texture3D;
import hx.render3d.QualityTier3D;

/** 每帧复用的天空解析结果，统一处理模式、混合上限、日月方向、云档、P2 星空/大气和画质约束。 */
class SkyFrame3D {
	/** 每条射线先读取一次细节场，余下的纹理预算用于沿射线积分。 */
	public static inline var VOLUME_LOW_STEPS:Int = 3;
	public static inline var VOLUME_HIGH_STEPS:Int = 7;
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
	/** 有效太阳方向（世界空间单位向量），即使 sunVisible=false 也供大气/星空使用。 */
	public var sunX:Float = 0;
	public var sunY:Float = 1;
	public var sunZ:Float = 0;
	public var sunColor:Int = 0xfff1d0;
	public var sunRadius:Float = 2.2;
	public var sunGlow:Float = 1;
	public var moonEnabled:Bool = false;
	public var moonX:Float = 0;
	public var moonY:Float = 1;
	public var moonZ:Float = 0;
	public var moonColor:Int = 0xdfe9ff;
	public var moonRadius:Float = 1.6;
	public var moonGlow:Float = 0.35;
	/** 实际生效的 P2 星空/大气档位：0 关闭、1 低档、2 高档。 */
	public var starsMode:Int = 0;
	public var atmosphereMode:Int = 0;
	public var starIntensity:Float = 1;
	public var starDensity:Float = 0.55;
	public var starPhase:Float = 0;
	public var starTwinkle:Float = 0;
	public var atmosphereIntensity:Float = 1;
	public var atmosphereHaze:Float = 0.35;
	public var atmosphereForward:Float = 0.65;
	public var starsStats:String = "off";
	public var atmosphereStats:String = "off";
	/** P3 体积云实际档位，0 关闭，1 低档，2 高档。 */
	public var volumeMode:Int = 0;
	public var volumeBaseHeight:Float = 16;
	public var volumeThickness:Float = 12;
	public var volumeWorldScale:Float = 160;
	public var volumePixelScale:Float = 0;
	public var volumeCoverage:Float = 0.55;
	public var volumeDensity:Float = 0.85;
	public var volumeOffsetX:Float = 0;
	public var volumeOffsetY:Float = 0;
	public var volumeCloudShadow:Bool = false;
	public var volumeCloudShadowStrength:Float = 0.72;
	public var volumeSteps:Int = 0;
	public var volumeReads:Int = 0;
	public var volumeStats:String = "off";
	/** P1 解析云回退请求；体积云激活时 clouds 实际为 OFF，失败时恢复此项。 */
	public var fallbackClouds:CloudQuality3D = OFF;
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
		sunEnabled = moonEnabled = false;
		starsMode = atmosphereMode = 0;
		starsStats = atmosphereStats = "off";
		volumeMode = 0;
		volumeSteps = 0;
		volumeReads = 0;
		volumeCloudShadow = false;
		volumeCloudShadowStrength = 0;
		volumeStats = "off";
		fallbackClouds = OFF;
		extended = false;
		variant = 0;
		statsMode = null;
		textureReads = 0;
		warning = null;
	}

	/** 解析当前环境。只写入本对象的标量，不修改调用方的 Sky3D 或 Environment3D。 */
	public function resolve(env:Environment3D, effectiveTier:QualityTier3D, maxTextureSize:Int = 4096, textureSlots:Int = 8):Void {
		active = true;
		var hadP3:Bool = volumeMode != 0 || volumeCloudShadow || volumeSteps != 0;
		var sky:Sky3D = env.sky;
		warning = null;
		extended = false;
		cube0 = cube1 = null;
		tex0 = tex1 = null;
		blend = 0;
		sunEnabled = moonEnabled = false;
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

		var p3Candidate:Bool = false;
		var p3Quality:CloudQuality3D = OFF;
		var p3ShadowRequested:Bool = false;
		if (sky != null && sky.volume != null) {
			if (!procedural) {
				if (warning == null) warning = "体积云仅支持程序化天空，已忽略";
			} else if (effectiveTier != LOW) {
				var v:VolumeClouds3D = sky.volume;
				p3Quality = cloudValue(v.quality);
				if (effectiveTier == MEDIUM && p3Quality == HIGH) p3Quality = LOW;
				if (p3Quality != OFF) {
					volumeBaseHeight = safeRange(v.baseHeight, 0, 500, 16);
					volumeThickness = safeRange(v.thickness, 0.5, 200, 12);
					volumeWorldScale = safeRange(v.worldScale, 1, 10000, 160);
					volumeCoverage = safeRange(v.coverage, 0, 1, 0.55);
					volumeDensity = safeRange(v.density, 0, 4, 0.85);
					volumeOffsetX = wrapUnit(v.offsetX);
					volumeOffsetY = wrapUnit(v.offsetY);
					volumeCloudShadowStrength = safeRange(v.cloudShadowStrength, 0, 1, 0.72);
					if (volumeCoverage > 0 && volumeDensity > 0) {
						if (maxTextureSize < VolumeNoise3D.MIN_SIZE) {
							if (warning == null) warning = "设备纹理尺寸不足，已关闭体积云";
						} else {
							p3Candidate = true;
							p3ShadowRequested = v.cloudShadow && volumeCloudShadowStrength > 0;
							if (p3ShadowRequested && textureSlots < 6) {
								if (warning == null) warning = "纹理槽不足，已关闭云影";
								p3ShadowRequested = false;
							}
						}
					}
				}
			}
		}
		var p2Stars:Bool = false;
		var p2Atmo:Bool = false;
		if (sky != null) {
			if (procedural) {
				p2Stars = sky.stars;
				p2Atmo = sky.atmosphere;
			} else if ((sky.stars || sky.atmosphere) && warning == null) {
				warning = "星空与大气仅支持程序化天空，已忽略";
			}
		}
		// 低档正常回退 P1，不解析 P2 方向/参数，也不写降级警告；旧 P1 无 P2 请求时保持原路径。
		var p2Active:Bool = (p2Stars || p2Atmo) && effectiveTier != LOW;
		var solarNeeded:Bool = sky != null && (sky.sunVisible || p2Active || p3Candidate);
		var solarOk:Bool = false;
		if (solarNeeded) {
			var ok:Bool = false;
			if (sky.sunFollowMainLight) {
				if (env.sun != null && env.sun.direction != null) {
					var d:Vector3D = env.sun.direction;
					ok = setDirection(-d.x, -d.y, -d.z, true);
				}
			} else if (sky.sunDirection != null) {
				var d:Vector3D = sky.sunDirection;
				ok = setDirection(d.x, d.y, d.z, true);
			}
			solarOk = ok;
			if (sky.sunVisible) {
				sunEnabled = ok;
				sunColor = sky.sunColor;
				sunRadius = safeRange(sky.sunRadius, 0.05, 25, 2.2);
				sunGlow = safeRange(sky.sunGlow, 0, 8, 1);
			}
			if (!ok && (p2Active || p3Candidate)) {
				// 无效太阳方向时提供有界的地平线下方向，确保 P2 变体不会读到上一帧残留。
				sunX = 0;
				sunY = -1;
				sunZ = 0;
			}
		}
		if (sky != null && sky.moonVisible) {
			var ok:Bool = false;
			if (sky.moonFollowMainLight) {
				if (env.sun != null && env.sun.direction != null) {
					var d:Vector3D = env.sun.direction;
					ok = setDirection(-d.x, -d.y, -d.z, false);
				}
			} else if (sky.moonDirection != null) {
				var d:Vector3D = sky.moonDirection;
				ok = setDirection(d.x, d.y, d.z, false);
			}
			moonEnabled = ok;
			moonColor = sky.moonColor;
			moonRadius = safeRange(sky.moonRadius, 0.05, 25, 1.6);
			moonGlow = safeRange(sky.moonGlow, 0, 8, 0.35);
		}

		if (p2Stars || p2Atmo) {
			if (effectiveTier == LOW) {
				starsMode = atmosphereMode = 0;
				starsStats = atmosphereStats = "off";
			} else {
				var starsRequested:Bool = p2Stars;
				var atmoActive:Bool = false;
				if (p2Atmo) {
					if (!solarOk) {
						if (warning == null) warning = "大气缺少有效太阳方向，已回退程序化天空";
					} else {
						atmosphereIntensity = safeRange(sky.atmosphereIntensity, 0, 1, 1);
						atmosphereHaze = safeRange(sky.atmosphereHaze, 0, 1, 0.35);
						atmosphereForward = safeRange(sky.atmosphereForward, 0, 1, 0.65);
						atmoActive = atmosphereIntensity > 0;
					}
				}
				if (starsRequested) {
					starIntensity = safeRange(sky.starIntensity, 0, 4, 1);
					starDensity = safeRange(sky.starDensity, 0, 1, 0.55);
					var phase:Float = sky.starPhase;
					starPhase = Math.isFinite(phase) ? phase - Math.floor(phase) : 0;
					starTwinkle = safeRange(sky.starTwinkle, 0, 1, 0);
					if (starIntensity <= 0 || starDensity <= 0) starsRequested = false;
				}
				var p2Low:Bool = effectiveTier == MEDIUM;
				starsMode = starsRequested ? (p2Low ? 1 : 2) : 0;
				atmosphereMode = atmoActive ? (p2Low ? 1 : 2) : 0;
				starsStats = starsMode == 1 ? "low" : starsMode == 2 ? "high" : "off";
				atmosphereStats = atmosphereMode == 1 ? "low" : atmosphereMode == 2 ? "high" : "off";
			}
		} else if ((starsMode | atmosphereMode) != 0) {
			starsMode = atmosphereMode = 0;
			starsStats = atmosphereStats = "off";
		}

		var p3Active:Bool = p3Candidate && solarOk;
		if (p3Active) {
			volumeMode = p3Quality == LOW ? 1 : 2;
			volumeSteps = volumeMode == 1 ? VOLUME_LOW_STEPS : VOLUME_HIGH_STEPS;
			volumeReads = volumeSteps + 1;
			volumeStats = volumeMode == 1 ? "low" : "high";
			clouds = OFF;
			if (p3ShadowRequested && sunY > 0.02) {
				volumeCloudShadow = true;
			} else {
				volumeCloudShadow = false;
				volumeCloudShadowStrength = 0;
			}
		} else {
			if (p3Candidate && !solarOk && warning == null) warning = "体积云缺少有效太阳方向，已关闭体积云";
			if (hadP3 || sky != null && sky.volume != null) {
				volumeMode = 0;
				volumeSteps = 0;
				volumeReads = 0;
				volumeCloudShadow = false;
				volumeCloudShadowStrength = 0;
				volumeStats = "off";
			}
			clouds = requestedClouds;
		}
		fallbackClouds = requestedClouds;

		extended = sky != null && (mode == MODE_PROCEDURAL || mode == MODE_CUBE_BLEND || mode == MODE_PANORAMA_BLEND
			|| clouds != OFF || sunEnabled || moonEnabled || starsMode != 0 || atmosphereMode != 0 || volumeMode != 0);
		var cloudBits:Int = clouds == LOW ? 1 : clouds == HIGH ? 2 : 0;
		variant = mode | (cloudBits << 3) | (sunEnabled ? 32 : 0) | (moonEnabled ? 64 : 0)
			| (starsMode << 7) | (atmosphereMode << 9) | (volumeMode << 11);
		statsMode = switch (mode) {
			case MODE_PROCEDURAL: "procedural";
			case MODE_CUBE: "cube";
			case MODE_PANORAMA: "panorama";
			case MODE_CUBE_BLEND: "cubeBlend";
			case MODE_PANORAMA_BLEND: "panoramaBlend";
			default: "gradient";
		};
		textureReads = mode == MODE_CUBE_BLEND || mode == MODE_PANORAMA_BLEND ? 2 : mode == MODE_CUBE || mode == MODE_PANORAMA ? 1 : 0;
	}

	/** P3 不可用或失败时回退到同配置的非体积路径，并恢复 P1 解析云请求。 */
	public function dropVolume(reason:String):Void {
		if (volumeMode == 0 && volumeStats == "off") return;
		volumeMode = 0;
		volumeSteps = 0;
		volumeReads = 0;
		volumeCloudShadow = false;
		volumeCloudShadowStrength = 0;
		volumeStats = "off";
		clouds = fallbackClouds;
		var cloudBits:Int = clouds == LOW ? 1 : clouds == HIGH ? 2 : 0;
		variant = (variant & ~((3 << 11) | (3 << 3))) | (cloudBits << 3);
		extended = mode == MODE_PROCEDURAL || mode == MODE_CUBE_BLEND || mode == MODE_PANORAMA_BLEND
			|| clouds != OFF || sunEnabled || moonEnabled || starsMode != 0 || atmosphereMode != 0;
		appendWarning(reason);
	}

	private function appendWarning(reason:String):Void {
		if (reason == null) return;
		if (warning == null) warning = reason;
		else if (warning.indexOf(reason) < 0) warning = warning + "；" + reason;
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

	private static inline function wrapUnit(value:Float):Float {
		if (!Math.isFinite(value)) return 0;
		var wrapped:Float = value - Math.floor(value);
		return wrapped < 0 ? wrapped + 1 : wrapped;
	}

	private static inline function safeRange(value:Float, min:Float, max:Float, fallback:Float):Float {
		if (!Math.isFinite(value)) return fallback;
		return value < min ? min : value > max ? max : value;
	}

	private static inline function cloudValue(value:CloudQuality3D):CloudQuality3D {
		return value == LOW ? LOW : value == HIGH ? HIGH : OFF;
	}
}
