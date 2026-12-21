package hx.render3d.openfl;

import lime.graphics.WebGL2RenderContext;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLBuffer;
import lime.graphics.opengl.GLVertexArrayObject;
import lime.graphics.opengl.ext.OES_vertex_array_object;
import lime.graphics.opengl.ext.ANGLE_instanced_arrays;

/** 优先隔离顶点数组。老设备按本帧用到的属性数量保存状态。 */
class VertexInput3D {
	private var _gl:WebGLRenderContext;
	private var _api:WebGL2RenderContext;
	private var _angle:ANGLE_instanced_arrays;
	private var _first:Int = -1;
	private var _savedDivisors:Array<Int> = [];
	public var instancing(default, null):Bool = false;
	private var _ext:OES_vertex_array_object;
	private var _vao:GLVertexArrayObject;
	private var _previous:GLVertexArrayObject;
	private var _attributes:Array<AttributeState3D> = [];
	private var _previousElements:GLBuffer;
	private var _captured:Int = 0;
	private var _enabledCount:Int = 0;

	#if hxmaker_3d_profile
	public var queries:Int = 0;
	public inline function hasVao():Bool return _vao != null;
	#end
	public function new(gl:WebGLRenderContext) {
		_gl = gl;
		_api = cast gl;
		#if lime_webgl
		if (Reflect.isFunction(Reflect.field(gl, "createVertexArray"))) {
			_vao = _api.createVertexArray();
			instancing = Reflect.isFunction(Reflect.field(gl, "drawElementsInstanced")) && Reflect.isFunction(Reflect.field(gl, "vertexAttribDivisor"));
		} else {
			_angle = gl.getExtension("ANGLE_instanced_arrays");
			instancing = _angle != null;
			_ext = gl.getExtension("OES_vertex_array_object");
			if (_ext != null) _vao = _ext.createVertexArrayOES();
		}
		#elseif (lime_opengl || lime_opengles)
		var version:String = Std.string(gl.getParameter(gl.VERSION));
		if (~/^(OpenGL ES )?[3-9]\./.match(version)) _vao = _api.createVertexArray();
		instancing = ~/^(OpenGL ES 3[.]|3[.][3-9]|[4-9][.])/.match(version);
		#end
		if (instancing && gl.getParameter(gl.MAX_VERTEX_ATTRIBS) < 7) instancing = false;
	}

	private inline function divisor(slot:Int, value:Int):Void {
		if (_angle == null) _api.vertexAttribDivisor(slot, value);
		else _angle.vertexAttribDivisorANGLE(slot, value);
	}

	public inline function drawInstances(count:Int, indexSize:Int, instances:Int):Void {
		if (indexSize == 0) {
			if (_angle == null) _api.drawArraysInstanced(_gl.TRIANGLES, 0, count, instances);
			else _angle.drawArraysInstancedANGLE(_gl.TRIANGLES, 0, count, instances);
		} else {
			var type:Int = indexSize == 2 ? _gl.UNSIGNED_SHORT : _gl.UNSIGNED_INT;
			if (_angle == null) _api.drawElementsInstanced(_gl.TRIANGLES, count, type, 0, instances);
			else _angle.drawElementsInstancedANGLE(_gl.TRIANGLES, count, type, 0, instances);
		}
	}

	public function capture():Void {
		#if hxmaker_3d_profile
		queries = 1;
		#end
		if (_vao != null) {
			// WebGL 2 与 OES 扩展使用相同的绑定枚举。
			#if (lime_opengl || lime_opengles)
			var id:Int = _gl.getParameter(0x85B5);
			_previous = id;
			#else
			_previous = _gl.getParameter(0x85B5);
			#end
			return;
		}
		// 索引缓冲属于 VAO。未隔离顶点输入时必须恢复 OpenFL 的原绑定。
		_previousElements = _gl.getParameter(_gl.ELEMENT_ARRAY_BUFFER_BINDING);
		_captured = 0;
	}

	/** 仅在无独立顶点数组的设备上按需保护新增属性。 */
	public function layout(count:Int, instanced:Bool = false):Void {
		var first:Int = instanced ? count : -1;
		if (instanced) count += 4;
		if (_vao == null) {
			while (_captured < count) {
				if (_captured == _attributes.length) _attributes.push(new AttributeState3D());
				_attributes[_captured].capture(_gl, _captured);
				#if hxmaker_3d_profile
				queries += _attributes[_captured].queryCount() + (instancing ? 1 : 0);
				#end
				if (instancing) {
					var previous:Int = _gl.getVertexAttrib(_captured, 0x88FE);
					_savedDivisors[_captured] = previous;
					if (previous != 0) divisor(_captured, 0);
				}
				_captured++;
			}
		}
		// 步进频率是顶点输入状态的一部分。切换到常规网格、天空或粒子前清除。
		if (_first != first) {
			if (_first >= 0) for (i in 0...4) divisor(_first + i, 0);
			if (first >= 0) for (i in 0...4) divisor(first + i, 1);
			_first = first;
		}
		while (_enabledCount < count) _gl.enableVertexAttribArray(_enabledCount++);
		while (_enabledCount > count) _gl.disableVertexAttribArray(--_enabledCount);
	}

	private inline function bindArray(value:GLVertexArrayObject):Void {
		if (_ext != null) _ext.bindVertexArrayOES(value);
		else _api.bindVertexArray(value);
	}

	public function bind():Void {
		if (_vao != null) bindArray(_vao);
		if (_vao == null) _enabledCount = 0;
	}

	public function restore():Void {
		if (_vao != null) {
			bindArray(_previous);
			return;
		}
		_gl.bindBuffer(_gl.ELEMENT_ARRAY_BUFFER, _previousElements);
		for (i in 0..._captured) {
			_attributes[i].restore(_gl, i);
			if (instancing && (_savedDivisors[i] != 0 || (_first >= 0 && i >= _first && i < _first + 4)))
				divisor(i, _savedDivisors[i]);
		}
		_first = -1;
	}

	public function dispose():Void {
		if (_vao == null) return;
		if (_ext != null) _ext.deleteVertexArrayOES(_vao);
		else _api.deleteVertexArray(_vao);
		_vao = null;
	}
}

private class AttributeState3D {
	private var _buffer:GLBuffer;
	private var _enabled:Bool;
	private var _size:Int;
	private var _type:Int;
	private var _normalized:Bool;
	private var _stride:Int;
	#if lime_webgl
	private var _offset:Int;
	#else
	private var _offset:lime.utils.DataPointer;
	#end

	public function new() {}

	public function capture(_gl:WebGLRenderContext, index:Int):Void {
		#if (lime_opengl || lime_opengles)
		var bufferId:Int = _gl.getVertexAttrib(index, _gl.VERTEX_ATTRIB_ARRAY_BUFFER_BINDING);
		_buffer = bufferId;
		_enabled = _gl.getVertexAttrib(index, _gl.VERTEX_ATTRIB_ARRAY_ENABLED) != 0;
		#else
		_buffer = _gl.getVertexAttrib(index, _gl.VERTEX_ATTRIB_ARRAY_BUFFER_BINDING);
		_enabled = _gl.getVertexAttrib(index, _gl.VERTEX_ATTRIB_ARRAY_ENABLED);
		#end
		if (_buffer == null) return;
		_size = _gl.getVertexAttrib(index, _gl.VERTEX_ATTRIB_ARRAY_SIZE);
		_type = _gl.getVertexAttrib(index, _gl.VERTEX_ATTRIB_ARRAY_TYPE);
		#if (lime_opengl || lime_opengles)
		_normalized = _gl.getVertexAttrib(index, _gl.VERTEX_ATTRIB_ARRAY_NORMALIZED) != 0;
		#else
		_normalized = _gl.getVertexAttrib(index, _gl.VERTEX_ATTRIB_ARRAY_NORMALIZED);
		#end
		_stride = _gl.getVertexAttrib(index, _gl.VERTEX_ATTRIB_ARRAY_STRIDE);
		_offset = _gl.getVertexAttribOffset(index, _gl.VERTEX_ATTRIB_ARRAY_POINTER);
	}

	#if hxmaker_3d_profile
	public inline function queryCount():Int return _buffer == null ? 2 : 7;
	#end

	public function restore(_gl:WebGLRenderContext, index:Int):Void {
		if (_buffer != null) {
			_gl.bindBuffer(_gl.ARRAY_BUFFER, _buffer);
			_gl.vertexAttribPointer(index, _size, _type, _normalized, _stride, _offset);
		}
		if (_enabled) _gl.enableVertexAttribArray(index);
		else _gl.disableVertexAttribArray(index);
	}
}
