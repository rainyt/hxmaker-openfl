package hx.render3d.openfl;

import lime.graphics.WebGL2RenderContext;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLBuffer;
import lime.graphics.opengl.GLVertexArrayObject;
import lime.graphics.opengl.ext.OES_vertex_array_object;

/** 优先隔离顶点数组。老设备只保存本阶段唯一使用的属性 0。 */
class VertexInput3D {
	private var _gl:WebGLRenderContext;
	private var _api:WebGL2RenderContext;
	private var _ext:OES_vertex_array_object;
	private var _vao:GLVertexArrayObject;
	private var _previous:GLVertexArrayObject;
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

	public function new(gl:WebGLRenderContext) {
		_gl = gl;
		_api = cast gl;
		#if lime_webgl
		if (Reflect.isFunction(Reflect.field(gl, "createVertexArray"))) {
			_vao = _api.createVertexArray();
		} else {
			_ext = gl.getExtension("OES_vertex_array_object");
			if (_ext != null) _vao = _ext.createVertexArrayOES();
		}
		#elseif (lime_opengl || lime_opengles)
		var version:String = Std.string(gl.getParameter(gl.VERSION));
		if (~/^(OpenGL ES )?[3-9]\./.match(version)) _vao = _api.createVertexArray();
		#end
	}

	public function capture():Void {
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
		#if (lime_opengl || lime_opengles)
		var bufferId:Int = _gl.getVertexAttrib(0, _gl.VERTEX_ATTRIB_ARRAY_BUFFER_BINDING);
		_buffer = bufferId;
		_enabled = _gl.getVertexAttrib(0, _gl.VERTEX_ATTRIB_ARRAY_ENABLED) != 0;
		#else
		_buffer = _gl.getVertexAttrib(0, _gl.VERTEX_ATTRIB_ARRAY_BUFFER_BINDING);
		_enabled = _gl.getVertexAttrib(0, _gl.VERTEX_ATTRIB_ARRAY_ENABLED);
		#end
		if (_buffer == null) return;
		_size = _gl.getVertexAttrib(0, _gl.VERTEX_ATTRIB_ARRAY_SIZE);
		_type = _gl.getVertexAttrib(0, _gl.VERTEX_ATTRIB_ARRAY_TYPE);
		#if (lime_opengl || lime_opengles)
		_normalized = _gl.getVertexAttrib(0, _gl.VERTEX_ATTRIB_ARRAY_NORMALIZED) != 0;
		#else
		_normalized = _gl.getVertexAttrib(0, _gl.VERTEX_ATTRIB_ARRAY_NORMALIZED);
		#end
		_stride = _gl.getVertexAttrib(0, _gl.VERTEX_ATTRIB_ARRAY_STRIDE);
		_offset = _gl.getVertexAttribOffset(0, _gl.VERTEX_ATTRIB_ARRAY_POINTER);
	}

	private inline function bindArray(value:GLVertexArrayObject):Void {
		if (_ext != null) _ext.bindVertexArrayOES(value);
		else _api.bindVertexArray(value);
	}

	public function bind():Void {
		if (_vao != null) bindArray(_vao);
		_gl.enableVertexAttribArray(0);
	}

	public function restore():Void {
		if (_vao != null) {
			bindArray(_previous);
			return;
		}
		if (_buffer != null) {
			_gl.bindBuffer(_gl.ARRAY_BUFFER, _buffer);
			_gl.vertexAttribPointer(0, _size, _type, _normalized, _stride, _offset);
		}
		if (!_enabled) _gl.disableVertexAttribArray(0);
	}

	public function dispose():Void {
		if (_vao == null) return;
		if (_ext != null) _ext.deleteVertexArrayOES(_vao);
		else _api.deleteVertexArray(_vao);
		_vao = null;
	}
}
