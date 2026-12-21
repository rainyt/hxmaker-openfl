package hx.render3d.openfl;

import hx.display3d.Camera3D;
import hx.effect3d.ParticleSystem3D;
import hx.effect3d.ParticleSystem3D.Particle3D;
import hx.geom.Matrix3D;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLBuffer;
import lime.graphics.opengl.GLUniformLocation;
import lime.utils.Float32Array;

/** 粒子和轨迹共享顶点流。加色混合保留深度测试，避免逐粒子排序和提交。 */
class ParticlePass3D {
	private static inline var VERTEX:String = "
		attribute vec3 aPos;
		attribute vec4 aColor;
		uniform mat4 uVP;
		#ifdef GL_ES
		varying mediump vec3 vColor;
		varying mediump vec2 vUV;
		#else
		varying vec3 vColor;
		varying vec2 vUV;
		#endif
		void main() {
			gl_Position = uVP * vec4(aPos,1.0);
			vColor = aColor.rgb;
			float u = aColor.w >= 4.0 ? 0.0 : mod(aColor.w,2.0)*2.0-1.0;
			vUV = vec2(u,step(2.0,mod(aColor.w,4.0))*2.0-1.0);
		}";
	private static inline var FRAGMENT:String = "
		#ifdef GL_ES
		precision mediump float;
		#endif
		varying vec3 vColor;
		varying vec2 vUV;
		void main() {
			float f = max(0.0,1.0-dot(vUV,vUV));
			gl_FragColor = vec4(vColor*f*f,0.0);
		}";
	private var _gl:WebGLRenderContext;
	private var _program:ScreenProgram3D;
	private var _vp:GLUniformLocation;
	private var _buffer:GLBuffer;
	private var _vertices:Float32Array;
	private var _matrix:Float32Array = new Float32Array(16);
	private var _camera:Matrix3D = new Matrix3D();
	private var _corners:Array<Int> = [0,1,3,0,3,2];

	#if hxmaker_3d_profile
	public inline function bufferBytes():Int return _vertices == null ? 0 : _vertices.length * 4;
	#end
	public function new(gl:WebGLRenderContext) {
		_gl = gl;
		_program = new ScreenProgram3D(gl, VERTEX, FRAGMENT);
		_vp = gl.getUniformLocation(_program.program, "uVP");
		_buffer = gl.createBuffer();
		if (_buffer == null) {
			gl.deleteProgram(_program.program);
			throw "无法分配粒子缓冲";
		}
	}

	public function draw(system:ParticleSystem3D, camera:Camera3D, vp:Matrix3D, bridge:OpenFLRenderBridge3D):Void {
		camera.copyWorldTo(_camera);
		var m:Array<Float> = _camera.rawData;
		var size:Int = 42;
		while (size < system.count * 42) size *= 2;
		if (_vertices == null || _vertices.length < size || _vertices.length > size * 4) _vertices = new Float32Array(size);
		var offset:Int = 0;
		for (i in 0...system.count) {
			var p:Particle3D = system.getParticle(i);
			var life:Float = p.remaining * p.inverseLife;
			var half:Float = p.size * 0.5;
			var ax:Float = m[0] * half, ay:Float = m[1] * half, az:Float = m[2] * half;
			var bx:Float = m[4] * half, by:Float = m[5] * half, bz:Float = m[6] * half;
			var x:Float = p.x, y:Float = p.y, z:Float = p.z;
			if (p.ribbon) {
				ax = p.dx * 0.5; ay = p.dy * 0.5; az = p.dz * 0.5;
				x += ax; y += ay; z += az;
				bx = m[9] * az - m[10] * ay;
				by = m[10] * ax - m[8] * az;
				bz = m[8] * ay - m[9] * ax;
				var scale:Float = half / Math.max(1e-7, Math.sqrt(bx * bx + by * by + bz * bz));
				bx *= scale; by *= scale; bz *= scale;
			}
			var r:Float = ((p.color >> 16) & 255) * life / 255;
			var g:Float = ((p.color >> 8) & 255) * life / 255;
			var b:Float = (p.color & 255) * life / 255;
			for (corner in _corners) {
				var u:Float = (corner & 1) == 0 ? -1 : 1;
				var v:Float = corner < 2 ? -1 : 1;
				_vertices[offset++] = x + u * ax + v * bx;
				_vertices[offset++] = y + u * ay + v * by;
				_vertices[offset++] = z + u * az + v * bz;
				_vertices[offset++] = r;
				_vertices[offset++] = g;
				_vertices[offset++] = b;
				_vertices[offset++] = p.ribbon ? corner + 4 : corner;
			}
		}
		bridge.additive();
		bridge.layout(2);
		_gl.useProgram(_program.program);
		for (i in 0...16) _matrix[i] = vp.rawData[i];
		_gl.uniformMatrix4fv(_vp, false, _matrix);
		_gl.bindBuffer(_gl.ARRAY_BUFFER, _buffer);
		_gl.bufferData(_gl.ARRAY_BUFFER, _vertices, _gl.STREAM_DRAW);
		_gl.vertexAttribPointer(0, 3, _gl.FLOAT, false, 28, 0);
		_gl.vertexAttribPointer(1, 4, _gl.FLOAT, false, 28, 12);
		_gl.drawArrays(_gl.TRIANGLES, 0, system.count * 6);
	}

	public function dispose():Void {
		_gl.deleteBuffer(_buffer);
		_gl.deleteProgram(_program.program);
	}
}
