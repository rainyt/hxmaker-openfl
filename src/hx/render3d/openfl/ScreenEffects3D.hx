package hx.render3d.openfl;

import hx.light.CloudQuality3D;
import hx.light.Environment3D;
import hx.material3d.CubeTexture3D;
import hx.material3d.Texture3D;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLBuffer;
import lime.graphics.opengl.GLProgram;
import lime.graphics.opengl.GLShader;
import lime.graphics.opengl.GLUniformLocation;
import lime.utils.Float32Array;

/** 天空只填充不透明场景未覆盖的像素。仅显式启用泛光时才复制主颜色。 */
class ScreenEffects3D {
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
	private static inline var HEADER:String = "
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
		uniform sampler2D uImage;
		uniform vec4 uSettings;
	";
	private static inline var SKY:String = "
		uniform mat4 uInverse;
		uniform vec3 uSky;
		uniform vec3 uHorizon;
		uniform vec3 uSkyTint;
		#ifdef CUBEMAP
		uniform samplerCube uCube;
		#endif
		void main() {
			vec2 xy = vUV*2.0-1.0;
			vec4 a = uInverse * vec4(xy,-1.0,1.0);
			vec4 b = uInverse * vec4(xy,0.0,1.0);
			vec3 ray = normalize(b.xyz/b.w - a.xyz/a.w);
			ray.xz = mat2(uSettings.x,uSettings.y,-uSettings.y,uSettings.x) * ray.xz;
			#ifdef CUBEMAP
			vec3 color = textureCube(uCube,ray).rgb;
			#elif defined(PANORAMA)
			vec2 uv = vec2(0.5+atan(ray.x,-ray.z)*0.15915494, 0.5-asin(clamp(ray.y,-1.0,1.0))*0.31830989);
			vec3 color = texture2D(uImage,uv).rgb;
			#else
			vec3 color = mix(uHorizon,uSky,smoothstep(-0.06,0.45,ray.y));
			#endif
			gl_FragColor = vec4(color * uSkyTint * uSettings.z,1.0);
		}";
	private static inline var EXTRACT:String = "
		void main() {
			vec2 o = uSettings.xy;
			vec3 c = (texture2D(uImage,vUV+o).rgb + texture2D(uImage,vUV-o).rgb +
				texture2D(uImage,vUV+vec2(o.x,-o.y)).rgb + texture2D(uImage,vUV+vec2(-o.x,o.y)).rgb)*0.25;
			float l = max(c.r,max(c.g,c.b));
			gl_FragColor = vec4(c*max(0.0,l-uSettings.z)/max(l,0.001),0.0);
		}";
	private static inline var BLUR:String = "
		void main() {
			vec2 o = uSettings.xy;
			vec3 c = texture2D(uImage,vUV).rgb * 0.227027;
			c += (texture2D(uImage,vUV+o*1.384615).rgb + texture2D(uImage,vUV-o*1.384615).rgb)*0.316216;
			c += (texture2D(uImage,vUV+o*3.230769).rgb + texture2D(uImage,vUV-o*3.230769).rgb)*0.070270;
			gl_FragColor = vec4(c*uSettings.w,0.0);
		}";

	private var _gl:WebGLRenderContext;
	private var _bridge:OpenFLRenderBridge3D;
	private var _textures:TextureCache3D;
	private var _quad:GLBuffer;
	private var _programs:Array<ScreenProgram3D> = [null,null,null,null,null];
	private var _skyPrograms:Map<Int, SkyProgram3D> = new Map();
	private var _skyFailures:Map<Int, String> = new Map();
	private var _skyFallbacks:Map<Int, String> = new Map();
	private var _skyDrawFailure:Bool = false;
	private var _skyDrawVariant:Int = -1;
	private var _skyDrawCube0:CubeTexture3D;
	private var _skyDrawCube1:CubeTexture3D;
	private var _skyDrawTex0:Texture3D;
	private var _skyDrawTex1:Texture3D;
	private var _skyDrawReason:String;
	private var _copy:EffectTarget3D;
	private var _a:EffectTarget3D;
	private var _b:EffectTarget3D;
	private var _limit:Int;
	public var bytes(default, null):Int = 0;

	/** 纹理尺寸上限由设备能力快照传入。 */
	public function new(gl:WebGLRenderContext, bridge:OpenFLRenderBridge3D, textures:TextureCache3D, maxTextureSize:Int) {
		_gl = gl;
		_bridge = bridge;
		_textures = textures;
		_limit = maxTextureSize;
	}

	private function bindQuad():Void {
		var gl:WebGLRenderContext = _gl;
		if (_quad == null) {
			var data:Float32Array = new Float32Array(6);
			data[0] = -1; data[1] = -1; data[2] = 3; data[3] = -1; data[4] = -1; data[5] = 3;
			_quad = gl.createBuffer();
			if (_quad == null) throw "全屏三角形缓冲创建失败";
			gl.bindBuffer(gl.ARRAY_BUFFER, _quad);
			gl.bufferData(gl.ARRAY_BUFFER, data, gl.STATIC_DRAW);
		} else gl.bindBuffer(gl.ARRAY_BUFFER, _quad);
		_bridge.layout(1);
		gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 8, 0);
	}

	private function use(index:Int, fragment:String):ScreenProgram3D {
		var gl:WebGLRenderContext = _gl;
		var pass:ScreenProgram3D = _programs[index];
		if (pass == null) {
			pass = new ScreenProgram3D(gl, VERTEX, (index == 4 ? "#define CUBEMAP\n" : index == 1 ? "#define PANORAMA\n" : "") + HEADER + fragment);
			_programs[index] = pass;
		}
		bindQuad();
		gl.useProgram(pass.program);
		return pass;
	}

	/** 释放扩展绘制失败缓存中的强引用，用于关闭天空、切换资源或成功恢复后。 */
	public function clearSkyFailure():Void {
		if (!_skyDrawFailure && _skyDrawCube0 == null && _skyDrawCube1 == null && _skyDrawTex0 == null && _skyDrawTex1 == null && _skyDrawReason == null) return;
		_skyDrawFailure = false;
		_skyDrawVariant = -1;
		_skyDrawCube0 = null;
		_skyDrawCube1 = null;
		_skyDrawTex0 = null;
		_skyDrawTex1 = null;
		_skyDrawReason = null;
	}

	/** 原轻量天空路径，按解析结果选择采样对象，覆盖权重端点、相同纹理和全景/六面两类。 */
	private function drawBasicSky(env:Environment3D, light:FrameLighting3D, frame:Int, plan:SkyFrame3D):Void {
		var cubeMode:Bool = plan.mode == SkyFrame3D.MODE_CUBE || plan.mode == SkyFrame3D.MODE_CUBE_BLEND;
		var panoramaMode:Bool = plan.mode == SkyFrame3D.MODE_PANORAMA || plan.mode == SkyFrame3D.MODE_PANORAMA_BLEND;
		var pass:ScreenProgram3D = use(cubeMode ? 4 : panoramaMode ? 1 : 0, SKY);
		var angle:Float = env.skyRotationY * Math.PI / 180;
		_gl.uniform4f(pass.settings, Math.cos(angle), Math.sin(angle), Math.max(0, env.skyExposure), 0);
		pass.color(pass.tint, env.skyTint);
		_gl.uniformMatrix4fv(pass.inverse, false, light.inverseVP);
		if (cubeMode) {
			if (plan.cube0 == null) throw "天空缺少六面纹理";
			_textures.bindCube(plan.cube0, frame, 0);
		} else if (panoramaMode) {
			if (plan.tex0 == null) throw "天空缺少全景纹理";
			_textures.bind(plan.tex0, frame, 0);
		} else {
			pass.color(pass.sky, env.skyColor);
			pass.color(pass.horizon, env.horizonColor);
		}
		_bridge.sky(true);
		_gl.drawArrays(_gl.TRIANGLES, 0, 3);
		_bridge.sky(false);
	}

	/** 仅在扩展路径真正失败时回退到解析后的单层基础天空。 */
	private function fallbackBasicSky(env:Environment3D, light:FrameLighting3D, frame:Int, plan:SkyFrame3D):Void {
		var cubeMode:Bool = plan.mode == SkyFrame3D.MODE_CUBE || plan.mode == SkyFrame3D.MODE_CUBE_BLEND;
		var panoramaMode:Bool = plan.mode == SkyFrame3D.MODE_PANORAMA || plan.mode == SkyFrame3D.MODE_PANORAMA_BLEND;
		plan.extended = false;
		plan.blend = 0;
		plan.cube1 = null;
		plan.tex1 = null;
		plan.clouds = OFF;
		plan.sunEnabled = plan.moonEnabled = false;
		plan.starsMode = plan.atmosphereMode = 0;
		plan.starsStats = plan.atmosphereStats = "off";
		plan.volumeMode = 0;
		plan.volumeSteps = 0;
		plan.volumeReads = 0;
		plan.volumeCloudShadow = false;
		plan.volumeCloudShadowStrength = 0;
		plan.volumeStats = "off";
		if (cubeMode && plan.cube0 != null) {
			plan.mode = SkyFrame3D.MODE_CUBE;
			plan.tex0 = null;
			plan.statsMode = "cube";
			plan.textureReads = 1;
		} else if (panoramaMode && plan.tex0 != null) {
			plan.mode = SkyFrame3D.MODE_PANORAMA;
			plan.cube0 = null;
			plan.statsMode = "panorama";
			plan.textureReads = 1;
		} else {
			plan.mode = SkyFrame3D.MODE_GRADIENT;
			plan.cube0 = null;
			plan.tex0 = null;
			plan.statsMode = "gradient";
			plan.textureReads = 0;
		}
		drawBasicSky(env, light, frame, plan);
	}

	/** 体积云程序预检：在主场景提交前确认 P3 变体可用，失败时缓存并按回退路径绘制。 */
	public function prepareSky(plan:SkyFrame3D):String {
		if (plan.volumeMode == 0) return null;
		var variant:Int = plan.variant;
		var reason:String = _skyFailures.get(variant);
		if (reason == null) {
			var program:SkyProgram3D = _skyPrograms.get(variant);
			if (program == null) {
				try {
					program = new SkyProgram3D(_gl, variant);
					_skyPrograms.set(variant, program);
				} catch (error:Dynamic) {
					reason = "体积云着色器不可用，已回退解析天空：" + Std.string(error);
					_skyFailures.set(variant, reason);
				}
			}
		}
		if (reason == null) return null;
		plan.dropVolume(reason);
		clearSkyFailure();
		return plan.warning;
	}

	/** 体积云资源预检失败：缓存原始变体原因并回退解析天空/P2/P1。 */
	public function failVolume(plan:SkyFrame3D, reason:String):String {
		if (plan.volumeMode == 0) return null;
		if (reason == null) reason = "体积云不可用，已回退解析天空";
		_skyFailures.set(plan.variant, reason);
		plan.dropVolume(reason);
		clearSkyFailure();
		return plan.warning;
	}

	/** P3 失败先缓存原始变体原因，再恢复解析云/P2/P1 路径绘制当前帧。 */
	private function drawAfterVolumeFailure(env:Environment3D, light:FrameLighting3D, frame:Int, plan:SkyFrame3D,
			originalVariant:Int, reason:String, noise:Texture3D):String {
		_skyFailures.set(originalVariant, reason);
		plan.dropVolume(reason);
		clearSkyFailure();
		var next:String = sky(env, light, frame, plan, noise);
		if (next == null) return plan.warning;
		if (next.indexOf(reason) < 0) {
			var combined:String = reason + "；" + next;
			plan.warning = combined;
			return combined;
		}
		plan.warning = next;
		return next;
	}

	/** 两层失败时按 P2 变体缓存合并原因，避免逐帧拼接字符串。 */
	private function cacheP1Failure(env:Environment3D, light:FrameLighting3D, frame:Int, plan:SkyFrame3D, p2Reason:String, p1Reason:String):String {
		var combined:String = _skyFallbacks.get(plan.variant);
		if (combined == null) {
			combined = p2Reason + "；" + p1Reason;
			_skyFallbacks.set(plan.variant, combined);
		}
		fallbackBasicSky(env, light, frame, plan);
		plan.warning = combined;
		return combined;
	}

	/** P2 变体失败时优先尝试同一基础天空的 P1 变体，仅在其也不可用时回退基础路径。 */
	private function drawP1Sky(env:Environment3D, light:FrameLighting3D, frame:Int, plan:SkyFrame3D, p2Reason:String, noise:Texture3D = null):String {
		var variant:Int = plan.variant & ~((3 << 7) | (3 << 9));
		plan.starsMode = plan.atmosphereMode = 0;
		plan.starsStats = plan.atmosphereStats = "off";
		var p1Reason:String = _skyFailures.get(variant);
		if (p1Reason != null) return cacheP1Failure(env, light, frame, plan, p2Reason, p1Reason);
		var program:SkyProgram3D = _skyPrograms.get(variant);
		if (program == null) {
			try {
				program = new SkyProgram3D(_gl, variant);
				_skyPrograms.set(variant, program);
			} catch (error:Dynamic) {
				p1Reason = "P1 天空着色器不可用，已回退基础天空：" + Std.string(error);
				_skyFailures.set(variant, p1Reason);
				return cacheP1Failure(env, light, frame, plan, p2Reason, p1Reason);
			}
		}
		try {
			bindQuad();
			_gl.useProgram(program.program);
			program.apply(env, light, plan, _textures, frame, noise);
			_bridge.sky(true);
			_gl.drawArrays(_gl.TRIANGLES, 0, 3);
			_bridge.sky(false);
			clearSkyFailure();
			plan.warning = p2Reason;
			return p2Reason;
		} catch (error:Dynamic) {
			_bridge.sky(false);
			p1Reason = "P1 天空绘制失败，已回退基础天空：" + Std.string(error);
			_skyFailures.set(variant, p1Reason);
			return cacheP1Failure(env, light, frame, plan, p2Reason, p1Reason);
		}
	}

	/** 扩展天空只增加一次全屏三角形提交；编译/绘制失败缓存原因，P2 优先回退 P1 变体再回退基础天空。 */
	public function sky(env:Environment3D, light:FrameLighting3D, frame:Int, plan:SkyFrame3D, noise:Texture3D = null):String {
		if (!plan.extended) {
			clearSkyFailure();
			drawBasicSky(env, light, frame, plan);
			return null;
		}
		if (plan.volumeMode != 0) {
			var cachedVolume:String = _skyFailures.get(plan.variant);
			if (cachedVolume != null) return drawAfterVolumeFailure(env, light, frame, plan, plan.variant, cachedVolume, noise);
		}
		var p2Active:Bool = plan.starsMode != 0 || plan.atmosphereMode != 0;
		if (p2Active) {
			var cachedFallback:String = _skyFallbacks.get(plan.variant);
			if (cachedFallback != null) {
				clearSkyFailure();
				fallbackBasicSky(env, light, frame, plan);
				plan.warning = cachedFallback;
				return cachedFallback;
			}
		}
		var reason:String = _skyFailures.get(plan.variant);
		if (reason != null) {
			clearSkyFailure();
			if (p2Active) return drawP1Sky(env, light, frame, plan, reason, noise);
			fallbackBasicSky(env, light, frame, plan);
			return reason;
		}
		if (_skyDrawFailure) {
			if (_skyDrawVariant == plan.variant && _skyDrawCube0 == plan.cube0 && _skyDrawCube1 == plan.cube1
				&& _skyDrawTex0 == plan.tex0 && _skyDrawTex1 == plan.tex1) {
				fallbackBasicSky(env, light, frame, plan);
				return _skyDrawReason;
			}
			clearSkyFailure();
		}
		var program:SkyProgram3D = _skyPrograms.get(plan.variant);
		if (program == null) {
			try {
				program = new SkyProgram3D(_gl, plan.variant);
				_skyPrograms.set(plan.variant, program);
			} catch (error:Dynamic) {
				if (plan.volumeMode != 0) {
					reason = "体积云着色器不可用，已回退解析天空：" + Std.string(error);
					return drawAfterVolumeFailure(env, light, frame, plan, plan.variant, reason, noise);
				}
				if (p2Active) {
					reason = "星空/大气着色器不可用，已回退 P1 天空：" + Std.string(error);
					_skyFailures.set(plan.variant, reason);
					return drawP1Sky(env, light, frame, plan, reason, noise);
				}
				reason = "扩展天空着色器不可用，已回退基础天空：" + Std.string(error);
				_skyFailures.set(plan.variant, reason);
				fallbackBasicSky(env, light, frame, plan);
				return reason;
			}
		}
		try {
			bindQuad();
			_gl.useProgram(program.program);
			program.apply(env, light, plan, _textures, frame, noise);
			_bridge.sky(true);
			_gl.drawArrays(_gl.TRIANGLES, 0, 3);
			_bridge.sky(false);
			clearSkyFailure();
			return null;
		} catch (error:Dynamic) {
			_bridge.sky(false);
			if (plan.volumeMode != 0) {
				reason = "体积云绘制失败，已回退解析天空：" + Std.string(error);
				return drawAfterVolumeFailure(env, light, frame, plan, plan.variant, reason, noise);
			}
			if (p2Active) {
				reason = "星空/大气绘制失败，已回退 P1 天空：" + Std.string(error);
				_skyFailures.set(plan.variant, reason);
				clearSkyFailure();
				return drawP1Sky(env, light, frame, plan, reason, noise);
			}
			reason = "扩展天空绘制失败，已回退基础天空：" + Std.string(error);
			_skyDrawFailure = true;
			_skyDrawVariant = plan.variant;
			_skyDrawCube0 = plan.cube0;
			_skyDrawCube1 = plan.cube1;
			_skyDrawTex0 = plan.tex0;
			_skyDrawTex1 = plan.tex1;
			_skyDrawReason = reason;
			fallbackBasicSky(env, light, frame, plan);
			return reason;
		}
	}

	public function bloom(env:Environment3D):Void {
		var w:Int = _bridge.width, h:Int = _bridge.height;
		if (w > _limit || h > _limit) throw "泛光目标超出设备纹理尺寸上限";
		var sw:Int = Std.int(Math.max(1, Math.ceil(w / 4)));
		var sh:Int = Std.int(Math.max(1, Math.ceil(h / 4)));
		if (_copy == null || _copy.width != w || _copy.height != h) {
			releaseBloom();
			_copy = new EffectTarget3D(_gl, _bridge, _textures, w, h, false, true);
			_a = new EffectTarget3D(_gl, _bridge, _textures, sw, sh);
			_b = new EffectTarget3D(_gl, _bridge, _textures, sw, sh);
			bytes = w * h * 4 + sw * sh * 8;
		}
		_textures.bindRaw(_copy.texture);
		_gl.copyTexSubImage2D(_gl.TEXTURE_2D, 0, 0, 0, _bridge.viewportX, _bridge.viewportY, w, h);
		_bridge.post(false);
		_bridge.target(_a.framebuffer, sw, sh);
		var extract:ScreenProgram3D = use(2, EXTRACT);
		_gl.uniform4f(extract.settings, 1 / w, 1 / h, env.bloomThreshold, 1);
		_gl.drawArrays(_gl.TRIANGLES, 0, 3);
		_bridge.target(_b.framebuffer, sw, sh);
		_textures.bindRaw(_a.texture);
		var blur:ScreenProgram3D = use(3, BLUR);
		_gl.uniform4f(blur.settings, 1 / sw, 0, 0, 1);
		_gl.drawArrays(_gl.TRIANGLES, 0, 3);
		_bridge.mainTarget();
		_bridge.post(true);
		_textures.bindRaw(_b.texture);
		_gl.uniform4f(blur.settings, 0, 1 / sh, 0, env.bloomStrength);
		_gl.drawArrays(_gl.TRIANGLES, 0, 3);
	}

	public inline function bufferBytes():Int return _quad == null ? 0 : 24;
	public function releaseBloom():Void {
		if (_copy != null) _copy.dispose();
		if (_a != null) _a.dispose();
		if (_b != null) _b.dispose();
		_copy = _a = _b = null;
		bytes = 0;
	}

	public function dispose():Void {
		releaseBloom();
		if (_quad != null) _gl.deleteBuffer(_quad);
		for (pass in _programs) if (pass != null) _gl.deleteProgram(pass.program);
		for (program in _skyPrograms) if (program != null) program.dispose();
		_skyPrograms.clear();
		_skyFailures.clear();
		_skyFallbacks.clear();
		clearSkyFailure();
	}
}
