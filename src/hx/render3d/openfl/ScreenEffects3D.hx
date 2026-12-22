package hx.render3d.openfl;

import hx.light.Environment3D;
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

	private function use(index:Int, fragment:String):ScreenProgram3D {
		var gl:WebGLRenderContext = _gl;
		var pass:ScreenProgram3D = _programs[index];
		if (pass == null) {
			pass = new ScreenProgram3D(gl, VERTEX, (index == 4 ? "#define CUBEMAP\n" : index == 1 ? "#define PANORAMA\n" : "") + HEADER + fragment);
			_programs[index] = pass;
		}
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
		gl.useProgram(pass.program);
		return pass;
	}

	public function sky(env:Environment3D, light:FrameLighting3D, frame:Int):Void {
		var pass:ScreenProgram3D = use(env.skyCube != null ? 4 : env.skyTexture == null ? 0 : 1, SKY);
		var angle:Float = env.skyRotationY * Math.PI / 180;
		_gl.uniform4f(pass.settings, Math.cos(angle), Math.sin(angle), Math.max(0, env.skyExposure), 0);
		pass.color(pass.tint, env.skyTint);
		_gl.uniformMatrix4fv(pass.inverse, false, light.inverseVP);
		if (env.skyCube != null) _textures.bindCube(env.skyCube, frame);
		else if (env.skyTexture != null) _textures.bind(env.skyTexture, frame);
		else {
			pass.color(pass.sky, env.skyColor);
			pass.color(pass.horizon, env.horizonColor);
		}
		_bridge.sky(true);
		_gl.drawArrays(_gl.TRIANGLES, 0, 3);
		_bridge.sky(false);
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
	}
}
