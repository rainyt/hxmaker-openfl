package hx.render3d.openfl;

import haxe.ds.ObjectMap;
import hx.display3d.Camera3D;
import hx.display3d.Mesh3D;
import hx.display3d.Node3D;
import hx.display3d.Scene3D;
import hx.geom.Matrix3D;
import hx.geometry3d.Geometry3D;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLBuffer;
import lime.graphics.opengl.GLProgram;
import lime.graphics.opengl.GLShader;
import lime.graphics.opengl.GLUniformLocation;
import lime.utils.Float32Array;
import openfl.display.OpenGLRenderer;

/** 主帧缓冲上的不透明前向绘制。所有网格共享着色器和矩阵暂存区。 */
class DirectRenderer3D {
	private static inline var VERTEX:String = "
		attribute vec4 aVertex;
		uniform mat4 uMVP;
		#ifdef GL_ES
		varying mediump float vLight;
		#else
		varying float vLight;
		#endif
		void main() {
			vLight = aVertex.w;
			gl_Position = uMVP * vec4(aVertex.xyz, 1.0);
		}";

	private static inline var FRAGMENT:String = "
		#ifdef GL_ES
		precision mediump float;
		#endif
		varying float vLight;
		uniform vec3 uColor;
		void main() {
			gl_FragColor = vec4(uColor * vLight, 1.0);
		}";

	private var _gl:WebGLRenderContext;
	private var _bridge:OpenFLRenderBridge3D;
	private var _program:GLProgram;
	private var _matrixLocation:GLUniformLocation;
	private var _colorLocation:GLUniformLocation;
	private var _viewProjection:Matrix3D = new Matrix3D();
	private var _mvp:Matrix3D = new Matrix3D();
	private var _values:Float32Array = new Float32Array(16);
	private var _buffers:ObjectMap<Geometry3D, GeometryBuffer3D> = new ObjectMap();
	private var _resident:Array<GeometryBuffer3D> = [];
	private var _bound:GeometryBuffer3D;
	private var _calls:Int;
	private var _triangles:Int;
	private var _frame:Int = 0;

	public function new(renderer:OpenGLRenderer) {
		_gl = renderer.gl;
		_bridge = new OpenFLRenderBridge3D(renderer);
	}

	public function render(scene:Scene3D, camera:Camera3D, clockwise:Bool):Void {
		var width:Int = _bridge.width;
		var height:Int = _bridge.height;
		if (width <= 0 || height <= 0 || !_bridge.isMainTarget()) return;
		camera.copyViewProjectionTo(_viewProjection, clockwise ? height / width : width / height, clockwise);
		if (_program == null) createProgram();
		_calls = _triangles = 0;
		_bound = null;
		_frame++;
		_bridge.capture();
		try {
			_bridge.begin();
			_gl.useProgram(_program);
			drawNode(scene.root);
		} catch (error:Dynamic) {
			_bridge.restore();
			throw error;
		}
		_bridge.restore();
		collectUnused();
		scene.stats.record(_calls, _triangles, _resident.length, _bridge.depthBits);
	}

	private function drawNode(node:Node3D):Void {
		if (!node.visible) return;
		var world:Matrix3D = node.updateWorld();
		if (node is Mesh3D) drawMesh(cast node, world);
		for (i in 0...node.numChildren) drawNode(node.getChildAt(i));
	}

	private function drawMesh(mesh:Mesh3D, world:Matrix3D):Void {
		var geometry:Geometry3D = mesh.geometry;
		var buffer:GeometryBuffer3D = _buffers.get(geometry);
		if (buffer == null) buffer = upload(geometry);
		else if (_bound != buffer) _gl.bindBuffer(_gl.ARRAY_BUFFER, buffer.handle);
		if (_bound != buffer) {
			_bound = buffer;
			buffer.lastFrame = _frame;
			_gl.vertexAttribPointer(0, 4, _gl.FLOAT, false, 16, 0);
		}
		_mvp.copyRawDataFrom(world.rawData);
		_mvp.append(_viewProjection);
		for (i in 0...16) _values[i] = _mvp.rawData[i];
		_gl.uniformMatrix4fv(_matrixLocation, false, _values);
		var color:Int = mesh.color;
		_gl.uniform3f(_colorLocation, ((color >> 16) & 255) / 255, ((color >> 8) & 255) / 255, (color & 255) / 255);
		_gl.drawArrays(_gl.TRIANGLES, 0, geometry.vertexCount);
		_calls++;
		_triangles += Std.int(geometry.vertexCount / 3);
	}

	private function upload(geometry:Geometry3D):GeometryBuffer3D {
		var values:Float32Array = new Float32Array(geometry.vertexCount * 4);
		for (i in 0...values.length) values[i] = geometry.getValue(i);
		var handle:GLBuffer = _gl.createBuffer();
		if (handle == null) throw "无法创建三维顶点缓冲";
		var buffer:GeometryBuffer3D = {geometry: geometry, handle: handle, lastFrame: _frame};
		_resident.push(buffer);
		_buffers.set(geometry, buffer);
		_gl.bindBuffer(_gl.ARRAY_BUFFER, handle);
		_gl.bufferData(_gl.ARRAY_BUFFER, values, _gl.STATIC_DRAW);
		return buffer;
	}

	/** 共享网格按最后可见帧回收。倒序交换删除，不在每帧创建迭代器。 */
	private function collectUnused():Void {
		var i:Int = _resident.length;
		while (i > 0) {
			var buffer:GeometryBuffer3D = _resident[--i];
			if (buffer.lastFrame == _frame) continue;
			_gl.deleteBuffer(buffer.handle);
			_buffers.remove(buffer.geometry);
			var last:GeometryBuffer3D = _resident.pop();
			if (i < _resident.length) _resident[i] = last;
		}
	}

	private function attach(type:Int, source:String):Void {
		var shader:GLShader = _gl.createShader(type);
		if (shader == null) throw "无法创建三维着色器";
		try {
			_gl.shaderSource(shader, source);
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

	private function createProgram():Void {
		_program = _gl.createProgram();
		if (_program == null) throw "无法创建三维着色程序";
		attach(_gl.VERTEX_SHADER, VERTEX);
		attach(_gl.FRAGMENT_SHADER, FRAGMENT);
		_gl.bindAttribLocation(_program, 0, "aVertex");
		_gl.linkProgram(_program);
		var linked:Dynamic = _gl.getProgramParameter(_program, _gl.LINK_STATUS);
		if (linked == false || linked == 0)
			throw "三维着色程序链接失败：" + _gl.getProgramInfoLog(_program);
		_matrixLocation = _gl.getUniformLocation(_program, "uMVP");
		_colorLocation = _gl.getUniformLocation(_program, "uColor");
		#if lime_webgl
		if (_matrixLocation == null || _colorLocation == null) throw "未找到三维着色器参数";
		#else
		if (_matrixLocation < 0 || _colorLocation < 0) throw "未找到三维着色器参数";
		#end
	}

	public function dispose():Void {
		if (!_gl.isContextLost()) {
			_bridge.dispose();
			for (buffer in _resident) _gl.deleteBuffer(buffer.handle);
			if (_program != null) _gl.deleteProgram(_program);
		}
		_program = null;
		_bound = null;
		_resident.resize(0);
		_buffers.clear();
	}
}

private typedef GeometryBuffer3D = {
	var geometry:Geometry3D;
	var handle:GLBuffer;
	var lastFrame:Int;
}
