package hx.render3d.openfl;

import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLProgram;
import lime.graphics.opengl.GLShader;
import lime.graphics.opengl.GLUniformLocation;

/** 屏幕和粒子效果的简单着色器。 */
class ScreenProgram3D {
	public var program:GLProgram;
	public var inverse:GLUniformLocation;
	public var sky:GLUniformLocation;
	public var horizon:GLUniformLocation;
	public var settings:GLUniformLocation;
	public var tint:GLUniformLocation;
	public var lens:GLUniformLocation;
	public var depth:GLUniformLocation;
	private var _gl:WebGLRenderContext;

	public function new(gl:WebGLRenderContext, vertex:String, fragment:String, focus:Bool = false) {
		_gl = gl;
		program = gl.createProgram();
		if (program == null) throw "效果程序创建失败";
		try {
			attach(gl.VERTEX_SHADER, vertex);
			attach(gl.FRAGMENT_SHADER, fragment);
			gl.bindAttribLocation(program, 0, "aPos");
			gl.bindAttribLocation(program, 1, "aColor");
			gl.linkProgram(program);
			var linked:Dynamic = gl.getProgramParameter(program, gl.LINK_STATUS);
			if (linked == false || linked == 0) throw gl.getProgramInfoLog(program);
			inverse = gl.getUniformLocation(program, "uInverse");
			sky = gl.getUniformLocation(program, "uSky");
			horizon = gl.getUniformLocation(program, "uHorizon");
			tint = gl.getUniformLocation(program, "uSkyTint");
			settings = gl.getUniformLocation(program, "uSettings");
			if (focus) {
				lens = gl.getUniformLocation(program, "uLens");
				depth = gl.getUniformLocation(program, "uDepth");
			}
		} catch (error:Dynamic) {
			gl.deleteProgram(program);
			throw error;
		}
	}

	private function attach(type:Int, source:String):Void {
		var shader:GLShader = _gl.createShader(type);
		if (shader == null) throw "效果着色器创建失败";
		_gl.shaderSource(shader, ShaderSource3D.stripComments(source));
		_gl.compileShader(shader);
		var compiled:Dynamic = _gl.getShaderParameter(shader, _gl.COMPILE_STATUS);
		if (compiled == false || compiled == 0) {
			var message:String = _gl.getShaderInfoLog(shader);
			_gl.deleteShader(shader);
			throw message;
		}
		_gl.attachShader(program, shader);
		_gl.deleteShader(shader);
	}

	public inline function color(location:GLUniformLocation, rgb:Int):Void {
		_gl.uniform3f(location, ((rgb >> 16) & 255) / 255, ((rgb >> 8) & 255) / 255, (rgb & 255) / 255);
	}
}
