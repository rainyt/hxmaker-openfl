package hx.render3d.openfl;

import hx.light.Environment3D;
import hx.material3d.Texture3D;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLProgram;
import lime.graphics.opengl.GLShader;
import lime.graphics.opengl.GLUniformLocation;

/** 扩展天空的单次全屏绘制程序。按有限功能位缓存，不创建离屏目标。 */
class SkyProgram3D {
	private static inline var VERTEX:String = "
		attribute vec2 aPos;
		#ifdef GL_ES
		varying mediump vec2 vUV;
		#ifdef VOLUME
		varying mediump vec3 vRay;
		varying mediump vec3 vOriginOffset;
		#endif
		#else
		varying vec2 vUV;
		#ifdef VOLUME
		varying vec3 vRay;
		varying vec3 vOriginOffset;
		#endif
		#endif
		#ifdef VOLUME
		uniform mat4 uInverse;
		#ifdef GL_ES
		#ifdef GL_FRAGMENT_PRECISION_HIGH
		uniform highp vec3 uCameraPos;
		#else
		uniform mediump vec3 uCameraPos;
		#endif
		#else
		uniform vec3 uCameraPos;
		#endif
		uniform float uVolumeOrtho;
		#endif
		void main() {
			vUV = aPos * 0.5 + 0.5;
			#ifdef VOLUME
			vec4 nearP = uInverse * vec4(aPos, -1.0, 1.0);
			vec4 farP = uInverse * vec4(aPos, 0.0, 1.0);
			vec3 nearPos = nearP.xyz / nearP.w;
			vOriginOffset = nearPos - uCameraPos;
			vec3 rayDir = farP.xyz / farP.w - nearPos;
			if (uVolumeOrtho > 0.5) rayDir = normalize(rayDir);
			vRay = rayDir;
			#endif
			gl_Position = vec4(aPos,1.0,1.0);
		}";
	private static inline var FRAGMENT:String = "
		#ifdef GL_ES
		#ifdef GL_FRAGMENT_PRECISION_HIGH
		precision highp float;
		#else
		precision mediump float;
		#endif
		varying mediump vec2 vUV;
		#else
		varying vec2 vUV;
		#endif
		#ifndef VOLUME
		uniform mat4 uInverse;
		#endif
		#ifdef VOLUME
		#ifdef GL_ES
		varying mediump vec3 vRay;
		varying mediump vec3 vOriginOffset;
		#ifdef GL_FRAGMENT_PRECISION_HIGH
		uniform highp vec3 uCameraPos;
		#else
		uniform mediump vec3 uCameraPos;
		#endif
		#else
		varying vec3 vRay;
		varying vec3 vOriginOffset;
		uniform vec3 uCameraPos;
		#endif
		uniform vec4 uVolumeA;
		uniform vec4 uVolumeB;
		uniform sampler2D uVolumeNoise;
		#endif
		uniform vec4 uSkySettings;
		#ifdef BASE_GRADIENT
		uniform vec3 uZenith;
		uniform vec3 uHorizon;
		#endif
		#ifdef BASE_PROCEDURAL
		uniform vec4 uZenith;
		uniform vec4 uHorizon;
		uniform vec4 uGround;
		#endif
		#ifdef SOLAR
		uniform vec3 uSolarDir;
		#endif
		#ifdef CELESTIAL
		uniform vec4 uDisc;
		#endif
		#ifdef SUN
		uniform vec4 uSolarColorGlow;
		#endif
		#ifdef MOON
		uniform vec3 uMoonDir;
		uniform vec4 uMoonColorGlow;
		#endif
		#ifdef BASE_CUBE
		uniform samplerCube uCube0;
		#ifdef BLEND
		uniform samplerCube uCube1;
		uniform float uBlend;
		#endif
		#endif
		#ifdef BASE_PANORAMA
		uniform sampler2D uImage0;
		#ifdef BLEND
		uniform sampler2D uImage1;
		uniform float uBlend;
		#endif
		#endif
		#ifdef ROTATE_RAY
		uniform vec4 uRotationOffset;
		#endif
		#ifdef CLOUDS
		uniform vec3 uCloud;
		float skyHash(vec2 p) {
			vec2 q = fract(p * vec2(0.1031, 0.1030));
			q = fract(q * vec2(7.31, 5.17) + vec2(0.19, 0.73));
			q = fract(q + q.yx * vec2(3.13, 5.71) + vec2(0.31, 0.17));
			return fract(q.x * q.y * 3.17 + q.x * 1.73 + q.y * 2.39);
		}
		float skyNoise(vec2 p) {
			vec2 i = floor(p);
			vec2 f = fract(p);
			f = f * f * (3.0 - 2.0 * f);
			float a = skyHash(i);
			float b = skyHash(i + vec2(1.0, 0.0));
			float c = skyHash(i + vec2(0.0, 1.0));
			float d = skyHash(i + vec2(1.0, 1.0));
			return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
		}
		#ifdef CLOUDS_HIGH
		float skyFbm(vec2 p, out float shade) {
			float n1 = skyNoise(p);
			float n2 = skyNoise(p * 2.07 + vec2(17.1, 3.7));
			float n3 = skyNoise(p * 4.13 + vec2(9.2, 23.4));
			shade = clamp((n1 - n2) * 1.7 + 0.5, 0.0, 1.0);
			return n1 * 0.50 + n2 * 0.30 + n3 * 0.20;
		}
		#else
		float skyFbm(vec2 p, out float shade) {
			float n1 = skyNoise(p);
			float n2 = skyNoise(p * 2.07 + vec2(17.1, 3.7));
			shade = clamp(n1 * 0.75 + (n2 - 0.5) * 0.45 + 0.10, 0.0, 1.0);
			return n1 * 0.65 + n2 * 0.35;
		}
		#endif
		#endif
		#ifdef STARS
		uniform vec4 uStars;
		vec2 starHash(vec2 p) {
			vec2 q = fract(p * vec2(0.1371, 0.1173));
			q = fract(q * vec2(6.31, 4.71) + vec2(0.23, 0.67));
			q = fract(q + q.yx * vec2(2.93, 5.17) + vec2(0.41, 0.19));
			float h1 = fract(q.x * q.y * 2.71 + q.x * 1.51 + q.y * 2.17);
			float h2 = fract(q.y * q.x * 4.93 + q.y * 1.87 + q.x * 3.11);
			return vec2(h1, h2);
		}
		vec3 starLayer(vec2 uv, float density, float phase, float twinkle) {
			vec2 cell = floor(uv);
			vec2 f = fract(uv);
			vec2 a = starHash(cell + vec2(0.37, 1.13));
			vec2 b = starHash(cell + vec2(2.71, 0.41));
			float exists = 1.0 - step(clamp(density, 0.0, 1.0) * 0.52, a.x);
			// 星位混合现有散列，避免与存在阈值 a.x 相关形成横向条带，且不随密度或相位改变。
			vec2 center = vec2(0.18, 0.18) + fract(vec2(5.71, 7.31) * a.y + vec2(3.13, 11.17) * b.yx) * 0.64;
			vec2 d = f - center;
			float radius = mix(0.020, 0.052, b.x * b.x);
			float r2 = radius * radius;
			float dist2 = dot(d, d);
			float core = clamp(1.0 - dist2 / r2, 0.0, 1.0);
			float halo = clamp(1.0 - dist2 / (r2 * 5.0), 0.0, 1.0);
			float light = core * core * 0.9 + halo * halo * 0.18;
			float brightness = mix(0.35, 1.0, b.y * b.y);
			float w = fract(phase + b.x + a.y * 0.43);
			float tri = 1.0 - abs(w * 2.0 - 1.0);
			float tw = mix(1.0, 0.55 + 0.45 * tri, clamp(twinkle, 0.0, 1.0));
			vec3 tint = mix(vec3(0.72, 0.83, 1.0), vec3(1.0, 0.86, 0.68), b.y);
			return tint * (exists * light * brightness * tw);
		}
		vec3 starField(vec2 p, float density, float phase, float twinkle) {
			vec3 result = starLayer(p * 17.0 + vec2(3.7, 9.1), density, phase, twinkle);
			result += starLayer(p.yx * 29.0 + vec2(12.4, 5.3), density, phase + 0.31, twinkle) * 0.72;
			#ifndef STARS_LOW
			result += starLayer(p * 47.0 + vec2(23.9, 17.7), density, phase + 0.63, twinkle) * 0.52;
			#endif
			return result;
		}
		#endif
		#ifdef ATMOS
		vec3 skyAtmosphere(vec3 ray, vec3 groundColor) {
			vec3 sun = uSolarDir;
			float sunY = clamp(sun.y, -1.0, 1.0);
			float day = smoothstep(-0.12, 0.26, sunY);
			float twilight = smoothstep(-0.22, 0.04, sunY) * (1.0 - smoothstep(0.08, 0.36, sunY));
			float haze = clamp(uGround.b, 0.0, 1.0);
			float forward = clamp(uGround.a, 0.0, 1.0);
			float glowFade = smoothstep(-0.22, 0.05, sunY);
			float up = clamp(ray.y, 0.0, 1.0);
			vec3 zenithDay = vec3(0.075, 0.23, 0.67);
			vec3 horizonDay = vec3(0.60, 0.78, 0.96);
			vec3 zenithNight = vec3(0.008, 0.014, 0.040);
			vec3 horizonNight = vec3(0.028, 0.050, 0.105);
			vec3 zenithDusk = vec3(0.15, 0.14, 0.40);
			vec3 horizonDusk = vec3(0.95, 0.37, 0.12);
			vec3 zenith = mix(zenithNight, zenithDay, day);
			zenith = mix(zenith, zenithDusk, twilight * 0.45);
			vec3 horizon = mix(horizonNight, horizonDay, day);
			horizon = mix(horizon, horizonDusk, twilight * (0.55 + 0.35 * haze));
			vec2 sunH = sun.xz;
			vec2 rayH = ray.xz;
			float sl = max(length(sunH), 0.0001);
			float rl = max(length(rayH), 0.0001);
			float az = max(dot(rayH / rl, sunH / sl), 0.0);
			float lowSky = 1.0 - up;
			lowSky = lowSky * lowSky;
			lowSky = lowSky * lowSky;
			horizon = mix(horizon, vec3(1.0, 0.56, 0.26), twilight * lowSky * az * az * 0.65);
			#ifdef ATMOS_LOW
			float vGrad = sqrt(up);
			#else
			float vGrad = pow(up + 0.0001, 0.42);
			#endif
			vec3 color = mix(horizon, zenith, vGrad);
			color = mix(color, horizonDay * mix(0.35, 1.0, day), lowSky * haze * 0.42 * (0.4 + 0.6 * day));
			float cosTheta = max(dot(ray, sun), 0.0);
			float c2 = cosTheta * cosTheta;
			#ifdef ATMOS_LOW
			float mie = c2 * c2;
			#else
			float mie = c2 * c2 * c2;
			mie += pow(cosTheta + 0.0001, 24.0) * forward * 0.8;
			#endif
			float lowBoost = mix(1.0, 1.6, twilight);
			color += vec3(1.0, 0.72, 0.42) * (mie * (0.25 + 0.75 * forward) * lowBoost * (0.35 + 0.65 * day) * glowFade * 0.85);
			float below = smoothstep(0.0, 1.0, clamp(-ray.y * 2.3, 0.0, 1.0));
			vec3 groundTint = groundColor * mix(0.35, 1.0, day);
			color = mix(color, groundTint, below);
			return color;
		}
		#endif
		#ifdef VOLUME
		// 层下观察时，近似用抛物面求远处云底的交点。用正根的有理式避免近水平射线除零。
		void skyVolume(vec3 ray, vec3 rayOrigin, vec3 skyBase, out vec3 scattered, out float transmittance) {
			scattered = vec3(0.0);
			transmittance = 1.0;
			float baseY = uVolumeA.x;
			float thick = max(uVolumeA.y, 0.001);
			float topY = baseY + thick;
			float invScale = uVolumeA.z;
			float cover = clamp(uVolumeA.w, 0.0, 1.0);
			float density = clamp(uVolumeB.x, 0.0, 4.0);
			if (cover <= 0.0 || density <= 0.0) return;
			float t0 = 0.0;
			float t1 = 0.0;
			float oy = rayOrigin.y;
			float dyBase = baseY - oy;
			float dyTop = topY - oy;
			float rise = ray.y;
			float footprintSlope = abs(ray.y);
			float horizon = 1.0;
			if (ray.y > 0.0005) {
				if (dyTop <= 0.0) return;
				if (dyBase > 0.0) {
					float curvature = min(invScale * 0.125, 0.003) * max(0.0, 1.0 - ray.y * ray.y);
					footprintSlope = sqrt(ray.y * ray.y + 2.0 * dyBase * curvature);
					rise = 0.5 * (ray.y + footprintSlope);
					float band = smoothstep(0.0, thick, dyBase);
					horizon = smoothstep(0.005 * band, max(0.001, 0.158 * band), ray.y);
					if (dyBase > 900.0 * rise || horizon < 0.001) return;
					t0 = dyBase / rise;
				}
				t1 = min(dyTop, 900.0 * rise) / rise;
			} else if (ray.y < -0.0005) {
				float down = -ray.y;
				if (dyBase >= 0.0) return;
				if (dyTop > 0.0) t0 = 0.0;
				else {
					float fromTop = -dyTop;
					if (fromTop > 900.0 * down) return;
					t0 = fromTop / down;
				}
				float toBase = -dyBase;
				if (toBase > 900.0 * down) t1 = 900.0;
				else t1 = toBase / down;
			} else {
				if (oy > baseY && oy < topY) {
					t0 = 0.0;
					t1 = 900.0;
				} else return;
			}
			if (t0 >= 900.0 || t1 <= t0) return;
			if (t1 > 900.0) t1 = 900.0;
			float outside = smoothstep(0.0, thick, t0);
			float path = mix(min(t1 - t0, thick * 3.0), t1 - t0, outside);
			float centerFraction = ray.y < 0.0 ? 0.55 : 0.45;
			float centerT = t0 + path * centerFraction;
			// 透视按距离放大像素足迹。负值表示正交的固定世界像素高度。
			float pixel = uVolumeB.w < 0.0 ? -uVolumeB.w : centerT * uVolumeB.w;
			float footprint = pixel * invScale / max(footprintSlope, 0.015);
			float distFade = horizon * (1.0 - smoothstep(65.0, 560.0, t0))
				* (1.0 - outside * smoothstep(0.022, 0.11, footprint));
			if (distFade <= 0.001) return;
			float fine = 1.0 - smoothstep(0.005, 0.029, footprint);
			// 保留厚度方向的积分，在掠射角下把水平采样间隔平滑收窄到约一个纹素，避免出现等距切片。
			float ratio = min(100.0, min(3.0, path * invScale) * (256.0 / float(VOLUME_STEPS)));
			float widthWeight = inversesqrt(1.0 + ratio * ratio * max(0.0, 1.0 - ray.y * ray.y));
			float horizontalSpan = path * mix(1.0, widthWeight, outside);
			float stepLen = min(path, thick * 2.25) / float(VOLUME_STEPS);
			vec2 wind = uVolumeB.yz;
			vec2 anchor = fract((rayOrigin.xz + ray.xz * centerT) * invScale + wind);
			vec2 spanUV = ray.xz * (horizontalSpan * invScale);
			vec2 startUV = anchor - centerFraction * spanUV;
			float startH = (rise * t0 - dyBase) / thick;
			float spanH = rise * path / thick;
			float sunY = clamp(uSolarDir.y, -1.0, 1.0);
			float day = smoothstep(-0.18, 0.20, sunY);
			#ifdef SUN
			vec3 sunTint = uSolarColorGlow.rgb;
			#else
			vec3 sunTint = vec3(1.0, 0.93, 0.82);
			#endif
			vec3 warm = mix(vec3(1.0, 0.47, 0.25), sunTint, smoothstep(0.0, 0.35, sunY));
			vec3 shadow = mix(vec3(0.04, 0.055, 0.105), vec3(0.34, 0.47, 0.65), day);
			vec3 bright = mix(vec3(0.20, 0.25, 0.36), warm * 0.84 + vec3(0.19, 0.21, 0.28), day);
			float mu = max(dot(ray, uSolarDir), 0.0);
			float fwd = mu * mu * mu * mu * 0.22 * day;
			float detailWeight = mix(0.10, 1.0, fine);
			// 整数矩阵将细节旋转并放大五倍，风偏移绕回时仍能无缝平铺。整条射线共享这次采样。
			float crisp = 1.0 - smoothstep(0.0015, 0.010, footprint);
			float breakup = 0.0;
			float relief = 0.0;
			if (crisp > 0.0) {
				vec4 micro = texture2D(uVolumeNoise, mat2(3.0, 4.0, -4.0, 3.0) * anchor + vec2(0.36, 0.27));
				breakup = (mix(micro.g, micro.r, fine) - 0.50) * (0.24 * crisp);
				startUV += (micro.rg - 0.5) * (0.008 * crisp);
				relief = dot(micro.ba - 0.5, mat2(0.6, 0.8, -0.8, 0.6) * uSolarDir.xz) * 0.24 * crisp;
			}
			float threshold = 1.0 - cover - breakup;
			float sideBase = 0.49 + breakup * 1.4 + relief;
			vec2 sideDir = uSolarDir.xz * (fine * 0.96);
			float absorption = density * 0.245 * stepLen;
			for (int i = 0; i < VOLUME_STEPS; i++) {
				float f = (float(i) + 0.5) / float(VOLUME_STEPS);
				float h = clamp(startH + f * spanH, 0.0, 1.0);
				vec4 n = texture2D(uVolumeNoise, startUV + f * spanUV);
				float field = mix(n.g, n.r, detailWeight);
				float crown = max(h - 0.32, 0.0);
				float edge = field - threshold - crown * crown * 0.86 - 0.085 * (1.0 - smoothstep(0.0, 0.19, h));
				if (edge <= 0.0) continue;
				float shape = smoothstep(0.0, 0.16, edge);
				float profile = smoothstep(0.0, 0.13, h) * (1.0 - smoothstep(0.80, 1.0, h));
				float alpha = 1.0 - exp(-absorption * shape * profile);
				float side = clamp(sideBase + 0.77 * h + dot(n.ba - 0.5, sideDir) - 0.92 * edge, 0.0, 1.0);
				vec3 lit = mix(shadow, bright, side) + warm * (fwd * (1.0 - shape * 0.8));
				scattered += transmittance * alpha * lit;
				transmittance *= (1.0 - alpha);
				if (transmittance < 0.03) {
					transmittance = 0.0;
					break;
				}
			}
			float haze = 0.42 * smoothstep(48.0, 215.0, t0);
			scattered = mix(scattered, skyBase * (1.0 - transmittance), haze) * distFade;
			transmittance = mix(1.0, transmittance, distFade);
		}
		#endif
		float skyDisc(float d, float cosInner, float cosOuter) {
			float edge = max(cosInner - cosOuter, 0.0001);
			float t = clamp((d - cosOuter) / edge, 0.0, 1.0);
			return t * t * (3.0 - 2.0 * t);
		}
		void main() {
			#ifdef VOLUME
			float rayScale = max(abs(vRay.x), max(abs(vRay.y), abs(vRay.z)));
			vec3 ray = normalize(vRay / max(rayScale, 0.000001));
			vec3 rayOrigin = uCameraPos + vOriginOffset;
			#else
			vec2 xy = vUV * 2.0 - 1.0;
			vec4 a = uInverse * vec4(xy, -1.0, 1.0);
			vec4 b = uInverse * vec4(xy, 0.0, 1.0);
			vec3 ray = normalize(b.xyz / b.w - a.xyz / a.w);
			#endif
			vec3 rayRot = ray;
			#ifdef ROTATE_RAY
			rayRot.xz = mat2(uRotationOffset.x, uRotationOffset.y, -uRotationOffset.y, uRotationOffset.x) * rayRot.xz;
			#endif
			#ifdef BASE_GRADIENT
			vec3 color = mix(uHorizon, uZenith, smoothstep(-0.06, 0.45, rayRot.y));
			#endif
			#ifdef BASE_PROCEDURAL
			vec3 zenithColor = uZenith.rgb;
			vec3 horizonColor = uHorizon.rgb;
			vec3 groundColor = vec3(uZenith.w, uHorizon.w, uGround.r);
			vec3 upColor = mix(horizonColor, zenithColor, smoothstep(0.0, 1.0, max(rayRot.y, 0.0)));
			float down = smoothstep(0.0, 1.0, clamp(-rayRot.y * 2.3, 0.0, 1.0));
			vec3 color = mix(upColor, groundColor, down);
			#ifdef ATMOS
			vec3 atmoColor = skyAtmosphere(ray, groundColor);
			color = mix(color, atmoColor, clamp(uGround.g, 0.0, 1.0));
			#endif
			#endif
			#ifdef BASE_CUBE
			vec3 color = textureCube(uCube0, rayRot).rgb;
			#ifdef BLEND
			color = mix(color, textureCube(uCube1, rayRot).rgb, uBlend);
			#endif
			#endif
			#ifdef BASE_PANORAMA
			vec2 skyUV = vec2(0.5 + atan(rayRot.x, -rayRot.z) * 0.15915494, 0.5 - asin(clamp(rayRot.y, -1.0, 1.0)) * 0.31830989);
			vec3 color = texture2D(uImage0, skyUV).rgb;
			#ifdef BLEND
			color = mix(color, texture2D(uImage1, skyUV).rgb, uBlend);
			#endif
			#endif
			#ifdef VOLUME
			vec3 volumeSky = color;
			#endif
			float sunDot = 0.0;
			float sunDisc = 0.0;
			#ifdef P2_SKY
			float baseLum = dot(color, vec3(0.2126, 0.7152, 0.0722));
		#endif
		#ifdef SUN
			sunDot = max(dot(ray, uSolarDir), 0.0);
			sunDisc = skyDisc(sunDot, uDisc.x, uDisc.y);
			#endif
			float moonDot = 0.0;
			float moonDisc = 0.0;
			#ifdef MOON
			moonDot = max(dot(ray, uMoonDir), 0.0);
			moonDisc = skyDisc(moonDot, uDisc.z, uDisc.w);
			#endif
			#ifdef STARS
			if (ray.y > 0.0) {
				float horizonFade = smoothstep(0.0, 0.20, ray.y);
				float dark = 1.0 - smoothstep(0.12, 0.42, baseLum);
				float vis = horizonFade * dark;
				#ifdef SOLAR
				float solarY = clamp(uSolarDir.y, -1.0, 1.0);
				vis *= 1.0 - smoothstep(-0.12, 0.10, solarY);
				#endif
				vis *= 1.0 - clamp(max(sunDisc, moonDisc), 0.0, 1.0);
				if (vis > 0.001) {
					vec2 sp = rayRot.xz / (1.0 + rayRot.y);
					vec3 starCol = starField(sp, uStars.y, uStars.z, uStars.w);
					color += starCol * (uStars.x * vis);
				}
			}
			#endif
			#ifdef SUN
			float sglow = (pow(sunDot + 0.00001, 48.0) * 0.8 + pow(sunDot + 0.00001, 8.0) * 0.22) * uSolarColorGlow.w;
			#ifdef P2_SKY
			// P2 日轮与光晕只保留在地平线上方，太阳落到地平线下后连同光晕平滑隐藏；P1 保持旧外观。
			float sunHorizon = smoothstep(-0.02, 0.05, ray.y) * smoothstep(-0.03, 0.04, uSolarDir.y);
			sunDisc *= sunHorizon;
			sglow *= sunHorizon;
			#endif
			color += uSolarColorGlow.rgb * (sunDisc * 1.6 + sglow * (1.0 - sunDisc * 0.4));
			#endif
			#ifdef MOON
			float mglow = (pow(moonDot + 0.00001, 64.0) * 0.55 + pow(moonDot + 0.00001, 10.0) * 0.12) * uMoonColorGlow.w;
			color += uMoonColorGlow.rgb * (moonDisc * 1.15 + mglow * (1.0 - moonDisc * 0.5));
			#endif
			#ifdef CLOUDS
			if (ray.y > 0.005) {
				float fade = smoothstep(0.005, 0.18, ray.y);
				float cover = clamp(uCloud.y, 0.0, 1.0);
				float soft = max(uCloud.z, 0.01);
				float denom = max(ray.y, 0.0) + 0.22;
				vec2 cloudUV = rayRot.xz / denom * uCloud.x + uRotationOffset.zw;
				float shade = 0.0;
				float n = skyFbm(cloudUV, shade);
				float threshold = 1.0 - cover;
				float upper = min(1.001, threshold + soft);
				float mask = smoothstep(threshold, upper, n) * step(0.0001, cover);
				vec3 cloudDark = vec3(0.48, 0.54, 0.65);
				vec3 cloudLight = vec3(0.88, 0.90, 0.95);
				#ifdef P2_SKY
				float cloudNight = 1.0 - smoothstep(0.10, 0.42, baseLum);
				cloudDark = mix(cloudDark, vec3(0.045, 0.060, 0.100), cloudNight);
				cloudLight = mix(cloudLight, vec3(0.14, 0.18, 0.27), cloudNight);
				#ifdef SUN
				cloudLight = mix(cloudLight, uSolarColorGlow.rgb, 0.20 * (1.0 - cloudNight));
				#endif
				#else
				#ifdef SUN
				cloudLight = mix(cloudLight, uSolarColorGlow.rgb, 0.18);
				#endif
				#endif
				vec3 cloudColor = mix(cloudDark, cloudLight, shade);
				#ifdef P2_SKY
				color = mix(color, cloudColor, mask * fade);
				#else
				color = mix(color, cloudColor, mask * fade * 0.88);
				#endif
			}
			#endif
			#ifdef VOLUME
			vec3 volumeScatter;
			float volumeTransmittance;
			skyVolume(ray, rayOrigin, volumeSky, volumeScatter, volumeTransmittance);
			color = color * volumeTransmittance + volumeScatter;
			#endif
			gl_FragColor = vec4(color * uSkySettings.rgb * uSkySettings.w, 1.0);
		}";

	public var program(default, null):GLProgram;
	public var base(default, null):Int;
	public var blendMode(default, null):Bool;
	public var cloudMode(default, null):Int;
	public var hasSun(default, null):Bool;
	public var hasMoon(default, null):Bool;
	public var hasSolar(default, null):Bool;
	public var starsMode(default, null):Int;
	public var atmosphereMode(default, null):Int;
	public var volumeMode(default, null):Int;
	private var _gl:WebGLRenderContext;
	private var _rotateRay:Bool = false;
	private var _inverse:GLUniformLocation;
	private var _skySettings:GLUniformLocation;
	private var _zenith:GLUniformLocation;
	private var _horizon:GLUniformLocation;
	private var _ground:GLUniformLocation;
	private var _solarDir:GLUniformLocation;
	private var _disc:GLUniformLocation;
	private var _solarColorGlow:GLUniformLocation;
	private var _moonDir:GLUniformLocation;
	private var _moonColorGlow:GLUniformLocation;
	private var _cube0:GLUniformLocation;
	private var _cube1:GLUniformLocation;
	private var _image0:GLUniformLocation;
	private var _image1:GLUniformLocation;
	private var _blend:GLUniformLocation;
	private var _rotationOffset:GLUniformLocation;
	private var _cloud:GLUniformLocation;
	private var _stars:GLUniformLocation;
	private var _cameraPos:GLUniformLocation;
	private var _volumeOrtho:GLUniformLocation;
	private var _volumeA:GLUniformLocation;
	private var _volumeB:GLUniformLocation;
	private var _volumeNoise:GLUniformLocation;

	public function new(gl:WebGLRenderContext, variant:Int) {
		_gl = gl;
		base = variant & 7;
		cloudMode = (variant >> 3) & 3;
		hasSun = ((variant >> 5) & 1) != 0;
		hasMoon = ((variant >> 6) & 1) != 0;
		starsMode = (variant >> 7) & 3;
		atmosphereMode = (variant >> 9) & 3;
		volumeMode = (variant >> 11) & 3;
		// P2/P3 变体位只对程序化天空生效，非程序化组合防御性归零，避免编译无效着色器。
		if (base != SkyFrame3D.MODE_PROCEDURAL) {
			starsMode = 0;
			atmosphereMode = 0;
			volumeMode = 0;
		}
		hasSolar = hasSun || atmosphereMode != 0 || starsMode != 0 || volumeMode != 0;
		blendMode = base == SkyFrame3D.MODE_CUBE_BLEND || base == SkyFrame3D.MODE_PANORAMA_BLEND;
		_rotateRay = base == SkyFrame3D.MODE_CUBE || base == SkyFrame3D.MODE_CUBE_BLEND
			|| base == SkyFrame3D.MODE_PANORAMA || base == SkyFrame3D.MODE_PANORAMA_BLEND
			|| cloudMode != 0 || starsMode != 0;
		var defines:String = switch (base) {
			case SkyFrame3D.MODE_PROCEDURAL: "#define BASE_PROCEDURAL\n";
			case SkyFrame3D.MODE_PANORAMA, SkyFrame3D.MODE_PANORAMA_BLEND: "#define BASE_PANORAMA\n";
			case SkyFrame3D.MODE_CUBE, SkyFrame3D.MODE_CUBE_BLEND: "#define BASE_CUBE\n";
			default: "#define BASE_GRADIENT\n";
		};
		if (blendMode) defines += "#define BLEND\n";
		if (cloudMode == 1) defines += "#define CLOUDS\n#define CLOUDS_LOW\n";
		else if (cloudMode == 2) defines += "#define CLOUDS\n#define CLOUDS_HIGH\n";
		if (hasSolar) defines += "#define SOLAR\n";
		if (hasSun || hasMoon) defines += "#define CELESTIAL\n";
		if (hasSun) defines += "#define SUN\n";
		if (hasMoon) defines += "#define MOON\n";
		if (starsMode == 1) defines += "#define STARS\n#define STARS_LOW\n";
		else if (starsMode == 2) defines += "#define STARS\n";
		if (atmosphereMode == 1) defines += "#define ATMOS\n#define ATMOS_LOW\n";
		else if (atmosphereMode == 2) defines += "#define ATMOS\n";
		if (starsMode != 0 || atmosphereMode != 0 || volumeMode != 0) defines += "#define P2_SKY\n";
		if (_rotateRay) defines += "#define ROTATE_RAY\n";
		var volumeDefines:String = volumeMode == 0 ? "" : "#define VOLUME\n#define VOLUME_STEPS "
			+ (volumeMode == 1 ? SkyFrame3D.VOLUME_LOW_STEPS : SkyFrame3D.VOLUME_HIGH_STEPS) + "\n";
		program = gl.createProgram();
		if (program == null) throw "扩展天空着色程序创建失败";
		try {
			attach(gl.VERTEX_SHADER, volumeDefines + VERTEX);
			attach(gl.FRAGMENT_SHADER, volumeDefines + defines + FRAGMENT);
			gl.bindAttribLocation(program, 0, "aPos");
			gl.linkProgram(program);
			var linked:Dynamic = gl.getProgramParameter(program, gl.LINK_STATUS);
			if (linked == false || linked == 0) throw "扩展天空着色程序链接失败：" + gl.getProgramInfoLog(program);
			_inverse = uniform("uInverse");
			_skySettings = uniform("uSkySettings");
			if (base == SkyFrame3D.MODE_GRADIENT || base == SkyFrame3D.MODE_PROCEDURAL) {
				_zenith = uniform("uZenith");
				_horizon = uniform("uHorizon");
			}
			if (base == SkyFrame3D.MODE_PROCEDURAL) _ground = uniform("uGround");
			if (hasSolar) _solarDir = uniform("uSolarDir");
			if (hasSun || hasMoon) _disc = uniform("uDisc");
			if (hasSun) _solarColorGlow = uniform("uSolarColorGlow");
			if (hasMoon) {
				_moonDir = uniform("uMoonDir");
				_moonColorGlow = uniform("uMoonColorGlow");
			}
			if (base == SkyFrame3D.MODE_CUBE || base == SkyFrame3D.MODE_CUBE_BLEND) {
				_cube0 = uniform("uCube0");
				if (blendMode) {
					_cube1 = uniform("uCube1");
					_blend = uniform("uBlend");
				}
			}
			if (base == SkyFrame3D.MODE_PANORAMA || base == SkyFrame3D.MODE_PANORAMA_BLEND) {
				_image0 = uniform("uImage0");
				if (blendMode) {
					_image1 = uniform("uImage1");
					_blend = uniform("uBlend");
				}
			}
			if (_rotateRay) _rotationOffset = uniform("uRotationOffset");
			if (cloudMode != 0) _cloud = uniform("uCloud");
			if (starsMode != 0) _stars = uniform("uStars");
			if (volumeMode != 0) {
				_cameraPos = uniform("uCameraPos");
				_volumeOrtho = uniform("uVolumeOrtho");
				_volumeA = uniform("uVolumeA");
				_volumeB = uniform("uVolumeB");
				_volumeNoise = uniform("uVolumeNoise");
			}
			gl.useProgram(program);
			if (volumeMode != 0) gl.uniform1i(_volumeNoise, 0);
			if (base == SkyFrame3D.MODE_CUBE || base == SkyFrame3D.MODE_CUBE_BLEND) {
				gl.uniform1i(_cube0, 0);
				if (blendMode) gl.uniform1i(_cube1, 1);
			}
			if (base == SkyFrame3D.MODE_PANORAMA || base == SkyFrame3D.MODE_PANORAMA_BLEND) {
				gl.uniform1i(_image0, 0);
				if (blendMode) gl.uniform1i(_image1, 1);
			}
		} catch (error:Dynamic) {
			dispose();
			throw error;
		}
	}

	private function uniform(name:String):GLUniformLocation {
		var value:GLUniformLocation = _gl.getUniformLocation(program, name);
		#if lime_webgl
		if (value == null) throw "扩展天空着色器缺少参数 " + name;
		#else
		if (value < 0) throw "扩展天空着色器缺少参数 " + name;
		#end
		return value;
	}

	private function attach(type:Int, source:String):Void {
		var shader:GLShader = _gl.createShader(type);
		if (shader == null) throw "扩展天空着色器创建失败";
		try {
			_gl.shaderSource(shader, ShaderSource3D.stripComments(source));
			_gl.compileShader(shader);
			var compiled:Dynamic = _gl.getShaderParameter(shader, _gl.COMPILE_STATUS);
			if (compiled == false || compiled == 0) throw "扩展天空着色器编译失败：" + _gl.getShaderInfoLog(shader);
			_gl.attachShader(program, shader);
		} catch (error:Dynamic) {
			_gl.deleteShader(shader);
			throw error;
		}
		_gl.deleteShader(shader);
	}

	private static inline function red(color:Int):Float return ((color >> 16) & 255) / 255;
	private static inline function green(color:Int):Float return ((color >> 8) & 255) / 255;
	private static inline function blue(color:Int):Float return (color & 255) / 255;

	public function apply(env:Environment3D, light:FrameLighting3D, plan:SkyFrame3D, textures:TextureCache3D, frame:Int, noise:Texture3D = null):Void {
		_gl.uniformMatrix4fv(_inverse, false, light.inverseVP);
		var exposure:Float = env.skyExposure;
		if (!Math.isFinite(exposure) || exposure < 0) exposure = 0;
		else if (exposure > 8) exposure = 8;
		_gl.uniform4f(_skySettings, red(env.skyTint), green(env.skyTint), blue(env.skyTint), exposure);
		if (_rotateRay) {
			var degrees:Float = Math.isFinite(env.skyRotationY) ? env.skyRotationY : 0;
			var angle:Float = degrees * Math.PI / 180;
			_gl.uniform4f(_rotationOffset, Math.cos(angle), Math.sin(angle), plan.cloudOffsetX, plan.cloudOffsetY);
		}
		if (base == SkyFrame3D.MODE_GRADIENT) {
			_gl.uniform3f(_zenith, red(env.skyColor), green(env.skyColor), blue(env.skyColor));
			_gl.uniform3f(_horizon, red(env.horizonColor), green(env.horizonColor), blue(env.horizonColor));
		}
		if (base == SkyFrame3D.MODE_PROCEDURAL) {
			var groundColor:Int = env.sky != null ? env.sky.groundColor : env.horizonColor;
			_gl.uniform4f(_zenith, red(env.skyColor), green(env.skyColor), blue(env.skyColor), red(groundColor));
			_gl.uniform4f(_horizon, red(env.horizonColor), green(env.horizonColor), blue(env.horizonColor), green(groundColor));
			var atmoStrength:Float = plan.atmosphereMode != 0 ? plan.atmosphereIntensity : 0;
			var atmoHaze:Float = plan.atmosphereMode != 0 ? plan.atmosphereHaze : 0;
			var atmoForward:Float = plan.atmosphereMode != 0 ? plan.atmosphereForward : 0;
			_gl.uniform4f(_ground, blue(groundColor), atmoStrength, atmoHaze, atmoForward);
		}
		if (base == SkyFrame3D.MODE_CUBE || base == SkyFrame3D.MODE_CUBE_BLEND) {
			textures.bindCube(plan.cube0, frame, 0);
			if (blendMode) textures.bindCube(plan.cube1, frame, 1);
			if (blendMode) _gl.uniform1f(_blend, plan.blend);
		}
		if (base == SkyFrame3D.MODE_PANORAMA || base == SkyFrame3D.MODE_PANORAMA_BLEND) {
			textures.bind(plan.tex0, frame, 0);
			if (blendMode) textures.bind(plan.tex1, frame, 1);
			if (blendMode) _gl.uniform1f(_blend, plan.blend);
		}
		if (hasSolar) _gl.uniform3f(_solarDir, plan.sunX, plan.sunY, plan.sunZ);
		if (hasSun || hasMoon) {
			var sunInner:Float = 0, sunOuter:Float = 0, moonInner:Float = 0, moonOuter:Float = 0;
			if (hasSun) {
				var sunRadians:Float = plan.sunRadius * Math.PI / 180;
				sunInner = Math.cos(sunRadians);
				sunOuter = Math.cos(Math.min(Math.PI * 0.9, sunRadians + Math.max(0.006, sunRadians * 0.35)));
			}
			if (hasMoon) {
				var moonRadians:Float = plan.moonRadius * Math.PI / 180;
				moonInner = Math.cos(moonRadians);
				moonOuter = Math.cos(Math.min(Math.PI * 0.9, moonRadians + Math.max(0.006, moonRadians * 0.35)));
			}
			_gl.uniform4f(_disc, sunInner, sunOuter, moonInner, moonOuter);
		}
		if (hasSun) _gl.uniform4f(_solarColorGlow, red(plan.sunColor), green(plan.sunColor), blue(plan.sunColor), plan.sunGlow);
		if (hasMoon) {
			_gl.uniform3f(_moonDir, plan.moonX, plan.moonY, plan.moonZ);
			_gl.uniform4f(_moonColorGlow, red(plan.moonColor), green(plan.moonColor), blue(plan.moonColor), plan.moonGlow);
		}
		if (cloudMode != 0) _gl.uniform3f(_cloud, plan.cloudScale, plan.cloudCoverage, plan.cloudSoftness);
		if (starsMode != 0) _gl.uniform4f(_stars, plan.starIntensity, plan.starDensity, plan.starPhase, plan.starTwinkle);
		if (volumeMode != 0) {
			if (noise == null) throw "体积云缺少共享噪声纹理";
			textures.bind(noise, frame, 0);
			_gl.uniform3f(_cameraPos, light.params[28], light.params[29], light.params[30]);
			_gl.uniform1f(_volumeOrtho, light.params[3] > 0.5 ? 1.0 : 0.0);
			_gl.uniform4f(_volumeA, plan.volumeBaseHeight, plan.volumeThickness, 1.0 / Math.max(plan.volumeWorldScale, 0.001), plan.volumeCoverage);
			_gl.uniform4f(_volumeB, plan.volumeDensity, plan.volumeOffsetX, plan.volumeOffsetY, plan.volumePixelScale);
		}
	}

	public function dispose():Void {
		if (program != null) _gl.deleteProgram(program);
	}
}
