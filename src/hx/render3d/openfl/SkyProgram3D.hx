package hx.render3d.openfl;

import hx.light.Environment3D;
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
		#else
		varying vec2 vUV;
		#endif
		void main() {
			vUV = aPos * 0.5 + 0.5;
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
		uniform mat4 uInverse;
		uniform vec4 uSkySettings;
		#ifdef BASE_GRADIENT
		uniform vec3 uZenith;
		uniform vec3 uHorizon;
		#endif
		#ifdef BASE_PROCEDURAL
		uniform vec3 uZenith;
		uniform vec3 uHorizon;
		uniform vec3 uGround;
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
		#ifdef SUN
		uniform vec3 uSunDir;
		uniform vec3 uSunColor;
		uniform vec4 uSunParams;
		#endif
		#ifdef MOON
		uniform vec3 uMoonDir;
		uniform vec3 uMoonColor;
		uniform vec4 uMoonParams;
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
		float skyDisc(float d, vec4 params) {
			float edge = max(params.x - params.y, 0.0001);
			float t = clamp((d - params.y) / edge, 0.0, 1.0);
			return t * t * (3.0 - 2.0 * t) * params.w;
		}
		void main() {
			vec2 xy = vUV * 2.0 - 1.0;
			vec4 a = uInverse * vec4(xy, -1.0, 1.0);
			vec4 b = uInverse * vec4(xy, 0.0, 1.0);
			vec3 ray = normalize(b.xyz / b.w - a.xyz / a.w);
			vec3 rayRot = ray;
			#ifdef ROTATE_RAY
			rayRot.xz = mat2(uRotationOffset.x, uRotationOffset.y, -uRotationOffset.y, uRotationOffset.x) * rayRot.xz;
			#endif
			#ifdef BASE_GRADIENT
			vec3 color = mix(uHorizon, uZenith, smoothstep(-0.06, 0.45, rayRot.y));
			#endif
			#ifdef BASE_PROCEDURAL
			vec3 up = mix(uHorizon, uZenith, smoothstep(0.0, 1.0, max(rayRot.y, 0.0)));
			float down = smoothstep(0.0, 1.0, clamp(-rayRot.y * 2.3, 0.0, 1.0));
			vec3 color = mix(up, uGround, down);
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
			#ifdef SUN
			float sdot = max(dot(ray, uSunDir), 0.0);
			float sdisc = skyDisc(sdot, uSunParams);
			float sglow = (pow(sdot + 0.00001, 48.0) * 0.8 + pow(sdot + 0.00001, 8.0) * 0.22) * uSunParams.z;
			color += uSunColor * (sdisc * 1.6 + sglow * (1.0 - sdisc * 0.4));
			#endif
			#ifdef MOON
			float mdot = max(dot(ray, uMoonDir), 0.0);
			float mdisc = skyDisc(mdot, uMoonParams);
			float mglow = (pow(mdot + 0.00001, 64.0) * 0.55 + pow(mdot + 0.00001, 10.0) * 0.12) * uMoonParams.z;
			color += uMoonColor * (mdisc * 1.15 + mglow * (1.0 - mdisc * 0.5));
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
				#ifdef SUN
				cloudLight = mix(cloudLight, uSunColor, 0.18);
				#endif
				vec3 cloudColor = mix(cloudDark, cloudLight, shade);
				color = mix(color, cloudColor, mask * fade * 0.88);
			}
			#endif
			gl_FragColor = vec4(color * uSkySettings.rgb * uSkySettings.w, 1.0);
		}";

	public var program(default, null):GLProgram;
	public var base(default, null):Int;
	public var blendMode(default, null):Bool;
	public var cloudMode(default, null):Int;
	public var hasSun(default, null):Bool;
	public var hasMoon(default, null):Bool;
	private var _gl:WebGLRenderContext;
	private var _rotateRay:Bool = false;
	private var _inverse:GLUniformLocation;
	private var _skySettings:GLUniformLocation;
	private var _zenith:GLUniformLocation;
	private var _horizon:GLUniformLocation;
	private var _ground:GLUniformLocation;
	private var _cube0:GLUniformLocation;
	private var _cube1:GLUniformLocation;
	private var _image0:GLUniformLocation;
	private var _image1:GLUniformLocation;
	private var _blend:GLUniformLocation;
	private var _sunDir:GLUniformLocation;
	private var _sunColor:GLUniformLocation;
	private var _sunParams:GLUniformLocation;
	private var _moonDir:GLUniformLocation;
	private var _moonColor:GLUniformLocation;
	private var _moonParams:GLUniformLocation;
	private var _rotationOffset:GLUniformLocation;
	private var _cloud:GLUniformLocation;

	public function new(gl:WebGLRenderContext, variant:Int) {
		_gl = gl;
		base = variant & 7;
		cloudMode = (variant >> 3) & 3;
		hasSun = ((variant >> 5) & 1) != 0;
		hasMoon = ((variant >> 6) & 1) != 0;
		blendMode = base == SkyFrame3D.MODE_CUBE_BLEND || base == SkyFrame3D.MODE_PANORAMA_BLEND;
		_rotateRay = base == SkyFrame3D.MODE_CUBE || base == SkyFrame3D.MODE_CUBE_BLEND
			|| base == SkyFrame3D.MODE_PANORAMA || base == SkyFrame3D.MODE_PANORAMA_BLEND || cloudMode != 0;
		var defines:String = switch (base) {
			case SkyFrame3D.MODE_PROCEDURAL: "#define BASE_PROCEDURAL\n";
			case SkyFrame3D.MODE_PANORAMA, SkyFrame3D.MODE_PANORAMA_BLEND: "#define BASE_PANORAMA\n";
			case SkyFrame3D.MODE_CUBE, SkyFrame3D.MODE_CUBE_BLEND: "#define BASE_CUBE\n";
			default: "#define BASE_GRADIENT\n";
		};
		if (blendMode) defines += "#define BLEND\n";
		if (cloudMode == 1) defines += "#define CLOUDS\n#define CLOUDS_LOW\n";
		else if (cloudMode == 2) defines += "#define CLOUDS\n#define CLOUDS_HIGH\n";
		if (hasSun) defines += "#define SUN\n";
		if (hasMoon) defines += "#define MOON\n";
		if (_rotateRay) defines += "#define ROTATE_RAY\n";
		program = gl.createProgram();
		if (program == null) throw "扩展天空着色程序创建失败";
		try {
			attach(gl.VERTEX_SHADER, VERTEX);
			attach(gl.FRAGMENT_SHADER, defines + FRAGMENT);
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
			if (hasSun) {
				_sunDir = uniform("uSunDir");
				_sunColor = uniform("uSunColor");
				_sunParams = uniform("uSunParams");
			}
			if (hasMoon) {
				_moonDir = uniform("uMoonDir");
				_moonColor = uniform("uMoonColor");
				_moonParams = uniform("uMoonParams");
			}
			if (_rotateRay) _rotationOffset = uniform("uRotationOffset");
			if (cloudMode != 0) _cloud = uniform("uCloud");
			gl.useProgram(program);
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
			_gl.shaderSource(shader, source);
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

	private function color(location:GLUniformLocation, value:Int):Void {
		_gl.uniform3f(location, ((value >> 16) & 255) / 255, ((value >> 8) & 255) / 255, (value & 255) / 255);
	}

	private function params(location:GLUniformLocation, radiusDegrees:Float, glow:Float):Void {
		var radians:Float = radiusDegrees * Math.PI / 180;
		var feather:Float = Math.max(0.006, radians * 0.35);
		var cosInner:Float = Math.cos(radians);
		var cosOuter:Float = Math.cos(Math.min(Math.PI * 0.9, radians + feather));
		_gl.uniform4f(location, cosInner, cosOuter, glow, 1);
	}

	public function apply(env:Environment3D, light:FrameLighting3D, plan:SkyFrame3D, textures:TextureCache3D, frame:Int):Void {
		_gl.uniformMatrix4fv(_inverse, false, light.inverseVP);
		var exposure:Float = env.skyExposure;
		if (!Math.isFinite(exposure) || exposure < 0) exposure = 0;
		else if (exposure > 8) exposure = 8;
		_gl.uniform4f(_skySettings, ((env.skyTint >> 16) & 255) / 255, ((env.skyTint >> 8) & 255) / 255, (env.skyTint & 255) / 255, exposure);
		if (_rotateRay) {
			var degrees:Float = Math.isFinite(env.skyRotationY) ? env.skyRotationY : 0;
			var angle:Float = degrees * Math.PI / 180;
			_gl.uniform4f(_rotationOffset, Math.cos(angle), Math.sin(angle), plan.cloudOffsetX, plan.cloudOffsetY);
		}
		if (base == SkyFrame3D.MODE_GRADIENT || base == SkyFrame3D.MODE_PROCEDURAL) {
			color(_zenith, env.skyColor);
			color(_horizon, env.horizonColor);
		}
		if (base == SkyFrame3D.MODE_PROCEDURAL) color(_ground, env.sky != null ? env.sky.groundColor : env.horizonColor);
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
		if (hasSun) {
			_gl.uniform3f(_sunDir, plan.sunX, plan.sunY, plan.sunZ);
			color(_sunColor, plan.sunColor);
			params(_sunParams, plan.sunRadius, plan.sunGlow);
		}
		if (hasMoon) {
			_gl.uniform3f(_moonDir, plan.moonX, plan.moonY, plan.moonZ);
			color(_moonColor, plan.moonColor);
			params(_moonParams, plan.moonRadius, plan.moonGlow);
		}
		if (cloudMode != 0) _gl.uniform3f(_cloud, plan.cloudScale, plan.cloudCoverage, plan.cloudSoftness);
	}

	public function dispose():Void {
		if (program != null) _gl.deleteProgram(program);
	}
}
