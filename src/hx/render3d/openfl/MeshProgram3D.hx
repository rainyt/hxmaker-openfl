package hx.render3d.openfl;

import hx.animation3d.Skin3D;
import hx.effect3d.Wind3D;
import hx.material3d.Material3D;
import hx.material3d.MaterialShader3D;
import StringTools;
import hx.light.EnvironmentIBL3D;
import hx.light.ReflectionProbe3D;
import hx.render3d.SkinBatch3D;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLProgram;
import lime.graphics.opengl.GLShader;
import lime.graphics.opengl.GLUniformLocation;
import lime.utils.Float32Array;

/** 按是否有贴图、是否需要骨骼矩阵生成程序。无贴图路径不会采样。 */
class MeshProgram3D {
	/** 顶点流中的三行仿射变换转换为 GLSL 列向量。 */
	private static inline var INSTANCE:String = "
		#define INSTANCED
		attribute vec4 aRow0;
		attribute vec4 aRow1;
		attribute vec4 aRow2;
		attribute vec3 aInstanceColor;
		mat4 instanceMatrix() {
			return mat4(vec4(aRow0.x,aRow1.x,aRow2.x,0.0),vec4(aRow0.y,aRow1.y,aRow2.y,0.0),
				vec4(aRow0.z,aRow1.z,aRow2.z,0.0),vec4(aRow0.w,aRow1.w,aRow2.w,1.0));
		}
	";
	/** 将实例的锚点移到世界空间后再展开，主镜头和反射镜头各自使用自己的相机基。 */
	private static inline var BILLBOARD:String = "
		#define BILLBOARD
		uniform mat4 uWorld;
		uniform vec3 uCardRight;
		uniform vec3 uCardUp;
		#ifdef CARD_WIND
		uniform vec4 uCardWind;
		#endif
		vec3 cardPosition(vec2 corner, mat4 model) {
			vec3 anchor = model[3].xyz;
			float height = length(model[1].xyz);
			vec3 offset = uCardRight * (corner.x * length(model[0].xyz)) + uCardUp * (corner.y * height);
			#ifdef CARD_WIND
			float phase = dot(anchor.xz,vec2(0.81,0.59)) * uCardWind.z - uCardWind.w;
			float gust = 0.38 + 0.44 * sin(phase) + 0.18 * sin(phase * 2.0 + anchor.z);
			offset.xz += uCardWind.xy * (gust * corner.y * corner.y * height);
			#endif
			return anchor + offset;
		}
	";

	private static inline var VERTEX:String = "
		attribute vec4 aVertex;
		uniform mat4 uMVP;
		#ifdef GL_ES
		#define VARYING varying mediump
		#else
		#define VARYING varying
		#endif
		#ifdef INSTANCED
		VARYING vec3 vInstanceColor;
		#endif
		#ifdef MULTI_TEXTURE
		attribute vec3 aUV;
		uniform vec4 uTint[4];
		VARYING vec3 vUV;
		VARYING vec3 vTint;
		#else
		uniform float uVertexLight;
		VARYING float vLight;
		#ifdef TEXTURED
		attribute vec2 aUV;
		VARYING vec2 vUV;
		#endif
		#endif
		#ifdef SKIN_COUNT
		attribute vec4 aJoints;
		attribute vec4 aWeights;
		uniform mat4 uSkin[SKIN_COUNT];
		#endif
		void main() {
			#ifdef MULTI_TEXTURE
			vec4 tint = uTint[int(aUV.z)];
			vTint = tint.rgb * mix(1.0, aVertex.w, tint.a);
			#else
			vLight = mix(1.0, aVertex.w, uVertexLight);
			#endif
			#ifdef TEXTURED
			vUV = aUV;
			#endif
			vec4 p = vec4(aVertex.xyz, 1.0);
			#ifdef SKIN_COUNT
			mat4 skin = uSkin[int(aJoints.x)] * aWeights.x + uSkin[int(aJoints.y)] * aWeights.y
			          + uSkin[int(aJoints.z)] * aWeights.z + uSkin[int(aJoints.w)] * aWeights.w;
			p = skin * p;
			#endif
			#ifdef INSTANCED
			vInstanceColor = aInstanceColor;
			#ifdef BILLBOARD
			p = vec4(cardPosition(aVertex.xy, uWorld * instanceMatrix()), 1.0);
			#else
			p = instanceMatrix() * p;
			#endif
			#elif defined(BILLBOARD)
			p = vec4(cardPosition(aVertex.xy, uWorld), 1.0);
			#endif
			gl_Position = uMVP * p;
		}";

	private static inline var FRAGMENT:String = "
		#ifdef GL_ES
		precision mediump float;
		#endif
		#ifdef MULTI_TEXTURE
		varying vec3 vUV;
		varying vec3 vTint;
		uniform sampler2D uTex0;
		uniform sampler2D uTex1;
		uniform sampler2D uTex2;
		uniform sampler2D uTex3;
		void main() {
			vec3 rgb;
			if (vUV.z < 0.5) rgb = texture2D(uTex0, vUV.xy).rgb;
			else if (vUV.z < 1.5) rgb = texture2D(uTex1, vUV.xy).rgb;
			else if (vUV.z < 2.5) rgb = texture2D(uTex2, vUV.xy).rgb;
			else rgb = texture2D(uTex3, vUV.xy).rgb;
			gl_FragColor = vec4(rgb * vTint, 1.0);
		}
		#else
		#ifdef INSTANCED
		varying vec3 vInstanceColor;
		#endif
		varying float vLight;
		uniform vec4 uColor;
		#ifdef TEXTURED
		varying vec2 vUV;
		uniform sampler2D uTexture;
		uniform vec3 uAlpha;
		#endif
		void main() {
			vec4 color = uColor;
			#ifdef INSTANCED
			color.rgb *= vInstanceColor;
			#endif
			#ifdef TEXTURED
			vec4 texel = texture2D(uTexture, vUV);
			if (texel.a * uAlpha.z < uAlpha.y) discard;
			color *= vec4(texel.rgb, 1.0) * mix(1.0, texel.a, uAlpha.x);
			#endif
			gl_FragColor = vec4(color.rgb * vLight, color.a);
		}
		#endif
	";

	private var _gl:WebGLRenderContext;
	private var _program:GLProgram;
	private var _matrix:GLUniformLocation;
	private var _color:GLUniformLocation;
	private var _light:GLUniformLocation;
	private var _sampler:GLUniformLocation;
	private var _alpha:GLUniformLocation;
	private var _palette:GLUniformLocation;
	private var _paletteBuffers:Map<Int, Float32Array> = [];
	private var _lastSkin:Skin3D;
	private var _textured:Bool;
	private var _samplers:Array<GLUniformLocation>;
	private var _tints:Float32Array;
	private var _slotCount:Int = 0;
	private var _lighting:SurfaceUniforms3D;
	private var _depth:Bool;
	private var _lit:Bool;
	private var _custom:Bool;
	public var billboard(default, null):Bool;
	private var _cardRight:GLUniformLocation;
	private var _cardUp:GLUniformLocation;
	private var _cardWind:GLUniformLocation;
	private var _cardWorld:GLUniformLocation;
	private var _worldValues:Float32Array;

	public function new(gl:WebGLRenderContext, textured:Bool, joints:Int, multi:Bool = false, pass:Int = 0, local:Bool = false, maps:Bool = false, instanced:Bool = false, cloudShadow:Bool = false, normal:Bool = false, ibl:Bool = false,
			uv0Aux:Bool = false, uv1:Bool = false, vertexColor:Bool = false, customShader:MaterialShader3D = null, toon:Bool = false, rim:Bool = false, lightmap:Bool = false, billboard:Bool = false, wind:Bool = false) {
		this.billboard = billboard;
		_gl = gl;
		_textured = textured;
		_depth = pass == 3;
		_lit = pass == 1 || pass == 2;
		_custom = customShader != null && _lit;
		_program = gl.createProgram();
		if (_program == null) throw "无法创建三维着色程序";
		var prefix:String = textured ? "#define TEXTURED\n" : "";
		if (multi) prefix += "#define MULTI_TEXTURE\n";
		if (_depth) prefix += "#define DEPTH_PASS\n";
		if (pass == 2) prefix += "#define SHADOW\n";
		if (local) prefix += "#define LOCAL_LIGHTS\n";
		if (maps) prefix += "#define SURFACE_MAPS\n";
		if (cloudShadow && _lit) prefix += "#define CLOUD_SHADOW\n";
		if (normal && _lit) prefix += "#define NORMAL_MAP\n";
		if (ibl && _lit) prefix += "#define IBL\n";
		if (uv0Aux) prefix += "#define UV0_AUX\n";
		if (uv1 && _lit) prefix += "#define UV1\n";
		if (vertexColor && _lit) prefix += "#define VERTEX_COLOR\n";
		if (customShader != null && _lit) {
			prefix += "#define CUSTOM_SHADER\n";
			if (customShader.surfaceCode != null) prefix += "#define CUSTOM_SURFACE\n";
			if (customShader.shadeCode != null) prefix += "#define CUSTOM_SHADE\n";
			if (customShader.alphaCode != null) prefix += "#define CUSTOM_ALPHA\n";
		}
		if (toon && _lit) prefix += "#define TOON\n";
		if (rim && _lit) prefix += "#define RIM\n";
		if (lightmap && _lit) prefix += "#define LIGHTMAP\n";
		try {
			var fragmentSource:String = pass == 0 ? FRAGMENT : _depth ? SurfaceShader3D.DEPTH : SurfaceShader3D.FRAGMENT;
			var customCode:String = null;
			if (customShader != null && _lit) {
				customCode = "";
				if (customShader.surfaceCode != null) customCode += customShader.surfaceCode + "\n";
				if (customShader.shadeCode != null) customCode += customShader.shadeCode + "\n";
				if (customShader.alphaCode != null) customCode += customShader.alphaCode + "\n";
				fragmentSource = StringTools.replace(fragmentSource, "// CUSTOM_FUNCTIONS", customCode);
			}
			attach(gl.VERTEX_SHADER, prefix + (joints > 0 ? "#define SKIN_COUNT " + joints + "\n" : "") + (instanced ? INSTANCE : "")
				+ (billboard ? (wind ? "#define CARD_WIND\n" : "") + BILLBOARD : "") + (pass == 0 ? VERTEX : SurfaceShader3D.VERTEX));
			attach(gl.FRAGMENT_SHADER, prefix + (instanced ? "#define INSTANCED\n" : "") + fragmentSource);
			gl.bindAttribLocation(_program, 0, "aVertex");
			var nextAttribute:Int = 1;
			if (textured || uv0Aux) gl.bindAttribLocation(_program, nextAttribute++, "aUV");
			if (joints > 0) {
				gl.bindAttribLocation(_program, nextAttribute++, "aJoints");
				gl.bindAttribLocation(_program, nextAttribute++, "aWeights");
			}
			if (_lit) {
				gl.bindAttribLocation(_program, nextAttribute++, "aNormal");
				if (normal) gl.bindAttribLocation(_program, nextAttribute++, "aTangent");
				if (vertexColor) gl.bindAttribLocation(_program, nextAttribute++, "aVertexColor");
				if (uv1) gl.bindAttribLocation(_program, nextAttribute++, "aUV1");
			}
			if (instanced) {
				var first:Int = nextAttribute;
				for (i in 0...3) gl.bindAttribLocation(_program, first + i, "aRow" + i);
				gl.bindAttribLocation(_program, first + 3, "aInstanceColor");
			}
			gl.linkProgram(_program);
			var linked:Dynamic = gl.getProgramParameter(_program, gl.LINK_STATUS);
			if (linked == false || linked == 0) throw "三维着色程序链接失败：" + gl.getProgramInfoLog(_program);
			_matrix = uniform("uMVP");
			if (billboard) {
				_cardRight = uniform("uCardRight");
				_cardUp = uniform("uCardUp");
				if (wind) _cardWind = uniform("uCardWind");
				if (!_lit) {
					_cardWorld = uniform("uWorld");
					_worldValues = new Float32Array(16);
				}
			}
			if (_lit) _lighting = new SurfaceUniforms3D(gl, uniform, multi, pass == 2, local, maps, cloudShadow && _lit, normal && _lit, ibl && _lit,
				customShader != null, toon, rim, lightmap);
			if (multi) {
				_color = uniform("uTint[0]");
				_samplers = [for (i in 0...SkinBatch3D.MAX_SLOTS) uniform("uTex" + i)];
				_tints = new Float32Array(SkinBatch3D.MAX_SLOTS * 4);
			} else if (!_depth) {
				_color = uniform("uColor");
				if (!_lit) _light = uniform("uVertexLight");
			}
			if (textured && !multi) {
				_sampler = uniform("uTexture");
				_alpha = uniform("uAlpha");
			}
			if (joints > 0) _palette = uniform("uSkin[0]");
		} catch (error:Dynamic) {
			dispose();
			throw error;
		}
	}

	private function uniform(name:String):GLUniformLocation {
		var value:GLUniformLocation = _gl.getUniformLocation(_program, name);
		// 调用方片元函数可以完全替代内置光照，允许链接器裁掉未使用的参数。
		if (_custom && name != "uMVP" && name != "uSkin[0]") return value;
		#if lime_webgl
		if (value == null) throw "三维着色器缺少参数 " + name;
		#else
		if (value < 0) throw "三维着色器缺少参数 " + name;
		#end
		return value;
	}

	public function bind(lighting:FrameLighting3D, frame:Int):Void {
		_gl.useProgram(_program);
		if (_lit) _lighting.bind(lighting, frame);
		if (_textured && _samplers == null) _gl.uniform1i(_sampler, 0);
		_lastSkin = null;
	}

	public function faceCamera(m:Array<Float>, upright:Bool, wind:Wind3D, strength:Float):Void {
		var x:Float = m[0], y:Float = upright ? 0 : m[1], z:Float = m[2];
		var len:Float = Math.sqrt(x*x + y*y + z*z);
		if (len < 0.00001) _gl.uniform3f(_cardRight, 1, 0, 0);
		else _gl.uniform3f(_cardRight, x / len, y / len, z / len);
		if (upright) _gl.uniform3f(_cardUp, 0, 1, 0);
		else {
			len = Math.max(0.00001, Math.sqrt(m[4]*m[4] + m[5]*m[5] + m[6]*m[6]));
			_gl.uniform3f(_cardUp, m[4] / len, m[5] / len, m[6] / len);
		}
		if (strength > 0) _gl.uniform4f(_cardWind, wind.x * strength, wind.z * strength, wind.frequency, wind.phase);
	}

	public inline function matrix(value:Float32Array, world:Array<Float>):Void {
		if (_lit) _lighting.setWorld(world);
		else if (billboard) {
			for (i in 0...16) _worldValues[i] = world[i];
			_gl.uniformMatrix4fv(_cardWorld, false, _worldValues);
		}
		_gl.uniformMatrix4fv(_matrix, false, value);
	}

	/** 无硬件实例化时只替换颜色和矩阵，复用其余材质与纹理状态。 */
	public function instanceColor(value:Material3D, data:haxe.io.Float32Array, offset:Int):Void {
		if (_depth) return;
		var scale:Float = (_lit ? 1 : value.alpha) / 255;
		var c:Int = value.color;
		_gl.uniform4f(_color, ((c >> 16) & 255) * scale * data[offset], ((c >> 8) & 255) * scale * data[offset + 1],
			(c & 255) * scale * data[offset + 2], value.alpha);
	}

	public function material(value:Material3D, textures:TextureCache3D, frame:Int, lightmapSlot:Int = -1):Void {
		if (_depth) {
			if (_textured) _gl.uniform3f(_alpha, 0, value.alphaCutoff, value.maskFactor);
			return;
		}
		if (_lit) _lighting.material(value, textures, frame, lightmapSlot);
		var scale:Float = (_lit ? 1 : value.alpha) / 255;
		var color:Int = value.color;
		_gl.uniform4f(_color, ((color >> 16) & 255) * scale, ((color >> 8) & 255) * scale, (color & 255) * scale, value.alpha);
		if (!_lit) _gl.uniform1f(_light, value.vertexLighting ? 1 : 0);
		if (_textured) _gl.uniform3f(_alpha, value.blendTextureAlpha ? 1 : 0, value.alphaCutoff, value.maskFactor);
	}

	/** 颜色和亮度开关走常量，动态调整材质无需重传顶点。未使用的采样器指向有效的槽 0。 */
	public function materials(values:Array<Material3D>):Void {
		if (_lit) _lighting.materials(values);
		if (values.length != _slotCount) {
			_slotCount = values.length;
			for (i in 0..._samplers.length) _gl.uniform1i(_samplers[i], i < _slotCount ? i : 0);
		}
		var offset:Int = 0;
		for (value in values) {
			var color:Int = value.color;
			_tints[offset++] = ((color >> 16) & 255) / 255;
			_tints[offset++] = ((color >> 8) & 255) / 255;
			_tints[offset++] = (color & 255) / 255;
			_tints[offset++] = value.vertexLighting ? 1 : 0;
		}
		_gl.uniform4fv(_color, _tints);
	}


	/** 为当前绘制绑定 IBL 图集与漫射/镜面强度、朝向、以及可选局部探针。 */
	public inline function ibl(res:EnvironmentIBL3D, frame:Int, diffuse:Float, specular:Float, rotationY:Float,
			probe:ReflectionProbe3D):Void {
		_lighting.ibl(res, frame, diffuse, specular, rotationY, probe);
	}

	/** 切回当前程序；定向绘制描边后恢复主程序状态，不上传额外 uniform。 */
	public inline function activate():Void {
		_gl.useProgram(_program);
	}

	public function skin(value:Skin3D):Void {
		if (_lastSkin == value) return;
		var size:Int = value.matrices.length * 16;
		var values:Float32Array = _paletteBuffers.get(size);
		if (values == null) {
			values = new Float32Array(size);
			_paletteBuffers.set(size, values);
		}
		var offset:Int = 0;
		for (m in value.matrices) {
			for (i in 0...16) values[offset++] = m.rawData[i];
		}
		_gl.uniformMatrix4fv(_palette, false, values);
		_lastSkin = value;
	}

	private function attach(type:Int, source:String):Void {
		var shader:GLShader = _gl.createShader(type);
		if (shader == null) throw "无法创建三维着色器";
		try {
			_gl.shaderSource(shader, ShaderSource3D.stripComments(source));
			_gl.compileShader(shader);
			var compiled:Dynamic = _gl.getShaderParameter(shader, _gl.COMPILE_STATUS);
			if (compiled == false || compiled == 0)
				throw "三维着色器编译失败：" + _gl.getShaderInfoLog(shader);
			_gl.attachShader(_program, shader);
		} catch (error:Dynamic) {
			_gl.deleteShader(shader);
			throw error;
		}
		// 已挂接的着色器会随程序释放。
		_gl.deleteShader(shader);
	}

	public function dispose():Void {
		_gl.deleteProgram(_program);
		_lastSkin = null;
	}
}
