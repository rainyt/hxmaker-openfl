package hx.render3d.openfl;

import hx.animation3d.Skin3D;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLProgram;
import lime.graphics.opengl.GLShader;
import lime.graphics.opengl.GLUniformLocation;
import lime.utils.Float32Array;

/** 不透明网格的倒壳描边程序：沿裁剪空间法线按像素宽度外扩，支持 GPU 蒙皮，不采样颜色/纹理。 */
class OutlineProgram3D {
	private static inline var VERTEX:String = "
		attribute vec4 aVertex;
		attribute vec3 aNormal;
		uniform mat4 uMVP;
		uniform mat4 uViewProjection;
		uniform mat4 uWorld;
		uniform vec4 uOutline;
		#ifdef SKIN_COUNT
		attribute vec4 aJoints;
		attribute vec4 aWeights;
		uniform mat4 uSkin[SKIN_COUNT];
		#endif
		vec3 transformNormal(mat3 m, vec3 n) {
			vec3 a = cross(m[1], m[2]);
			vec3 r = a*n.x + cross(m[2], m[0])*n.y + cross(m[0], m[1])*n.z;
			return normalize(dot(a,m[0]) < 0.0 ? -r : r);
		}
		void main() {
			vec4 p = vec4(aVertex.xyz, 1.0);
			mat3 normalMatrix = mat3(uWorld);
			#ifdef SKIN_COUNT
			mat4 skin = uSkin[int(aJoints.x)] * aWeights.x + uSkin[int(aJoints.y)] * aWeights.y
			          + uSkin[int(aJoints.z)] * aWeights.z + uSkin[int(aJoints.w)] * aWeights.w;
			p = skin * p;
			normalMatrix = mat3(uWorld) * mat3(skin);
			#endif
			vec4 clip = uMVP * p;
			vec3 worldNormal = transformNormal(normalMatrix, aNormal);
			vec4 axis = uViewProjection * vec4(worldNormal, 0.0);
			vec2 dir = (axis.xy * clip.w - clip.xy * axis.w) / uOutline.yz;
			float len = length(dir);
			if (len > 0.00001) dir /= len;
			clip.xy += dir * uOutline.x * uOutline.yz * clip.w;
			clip.z += 0.00004 * clip.w;
			gl_Position = clip;
		}";
	private static inline var FRAGMENT:String = "
		#ifdef GL_ES
		precision mediump float;
		#endif
		uniform vec4 uOutlineColor;
		void main() {
			gl_FragColor = uOutlineColor;
		}";

	private var _gl:WebGLRenderContext;
	private var _program:GLProgram;
	private var _matrix:GLUniformLocation;
	private var _world:GLUniformLocation;
	private var _viewProjection:GLUniformLocation;
	private var _outline:GLUniformLocation;
	private var _color:GLUniformLocation;
	private var _palette:GLUniformLocation;
	private var _paletteBuffers:Map<Int, Float32Array> = [];
	private var _lastSkin:Skin3D;
	private var _lastVersion:Int = -1;
	private var _vpFrame:Int = -1;
	private var _joints:Int;
	private var _worldValues:Float32Array = new Float32Array(16);
	private var _vpValues:Float32Array = new Float32Array(16);

	public function new(gl:WebGLRenderContext, normalAttr:Int, joints:Int = 0, jointsAttr:Int = -1) {
		_gl = gl;
		_joints = joints;
		_program = gl.createProgram();
		if (_program == null) throw "无法创建描边程序";
		var prefix:String = joints > 0 ? "#define SKIN_COUNT " + joints + "\n" : "";
		try {
			attach(gl.VERTEX_SHADER, prefix + VERTEX);
			attach(gl.FRAGMENT_SHADER, FRAGMENT);
			gl.bindAttribLocation(_program, 0, "aVertex");
			gl.bindAttribLocation(_program, normalAttr, "aNormal");
			if (joints > 0) {
				if (jointsAttr < 0) throw "描边程序缺少骨骼属性位置";
				gl.bindAttribLocation(_program, jointsAttr, "aJoints");
				gl.bindAttribLocation(_program, jointsAttr + 1, "aWeights");
			}
			gl.linkProgram(_program);
			var linked:Dynamic = gl.getProgramParameter(_program, gl.LINK_STATUS);
			if (linked == false || linked == 0) throw "描边着色程序链接失败：" + gl.getProgramInfoLog(_program);
			_matrix = uniform("uMVP");
			_world = uniform("uWorld");
			_viewProjection = uniform("uViewProjection");
			_outline = uniform("uOutline");
			_color = uniform("uOutlineColor");
			if (joints > 0) _palette = uniform("uSkin[0]");
		} catch (error:Dynamic) {
			dispose();
			throw error;
		}
	}

	private function uniform(name:String):GLUniformLocation {
		var value:GLUniformLocation = _gl.getUniformLocation(_program, name);
		#if lime_webgl
		if (value == null) throw "描边着色器缺少参数 " + name;
		#else
		if (value < 0) throw "描边着色器缺少参数 " + name;
		#end
		return value;
	}

	private function attach(type:Int, source:String):Void {
		var shader:GLShader = _gl.createShader(type);
		if (shader == null) throw "无法创建描边着色器";
		try {
			_gl.shaderSource(shader, ShaderSource3D.stripComments(source));
			_gl.compileShader(shader);
			var compiled:Dynamic = _gl.getShaderParameter(shader, _gl.COMPILE_STATUS);
			if (compiled == false || compiled == 0) throw "描边着色器编译失败：" + _gl.getShaderInfoLog(shader);
			_gl.attachShader(_program, shader);
		} catch (error:Dynamic) {
			_gl.deleteShader(shader);
			throw error;
		}
		_gl.deleteShader(shader);
	}

	public function bind():Void {
		_gl.useProgram(_program);
	}

	public function matrices(mvp:Float32Array, world:Array<Float>, viewProjection:Array<Float>, frame:Int):Void {
		for (i in 0...16) _worldValues[i] = world[i];
		_gl.uniformMatrix4fv(_matrix, false, mvp);
		_gl.uniformMatrix4fv(_world, false, _worldValues);
		if (_vpFrame != frame) {
			for (i in 0...16) _vpValues[i] = viewProjection[i];
			_gl.uniformMatrix4fv(_viewProjection, false, _vpValues);
			_vpFrame = frame;
		}
	}

	/** 宽度为近似屏幕像素，y/z 为 2/视口宽高。 */
	public function style(width:Float, invWidth:Float, invHeight:Float, color:Int):Void {
		_gl.uniform4f(_outline, width, invWidth, invHeight, 0);
		_gl.uniform4f(_color, ((color >> 16) & 255) / 255, ((color >> 8) & 255) / 255, (color & 255) / 255, 1);
	}

	public function skin(value:Skin3D):Void {
		if (_joints <= 0 || (_lastSkin == value && _lastVersion == value.version)) return;
		var size:Int = value.matrices.length * 16;
		var values:Float32Array = _paletteBuffers.get(size);
		if (values == null) {
			values = new Float32Array(size);
			_paletteBuffers.set(size, values);
		}
		var offset:Int = 0;
		for (m in value.matrices) for (i in 0...16) values[offset++] = m.rawData[i];
		_gl.uniformMatrix4fv(_palette, false, values);
		_lastSkin = value;
		_lastVersion = value.version;
	}

	public function dispose():Void {
		if (_program != null) _gl.deleteProgram(_program);
		_program = null;
		_lastSkin = null;
	}
}
