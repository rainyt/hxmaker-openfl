package hx.render3d.openfl;

import haxe.ds.ObjectMap;
import hx.display3d.InstancedMesh3D.InstanceData3D;
import lime.graphics.WebGLRenderContext;
import lime.graphics.WebGL2RenderContext;
import lime.graphics.opengl.GLBuffer;
import lime.utils.Float32Array;

/** 每组一份动态缓冲，多个绘制阶段按版本共享。只上传变动的连续实例区间。 */
class InstanceStreams3D {
	private var _gl:WebGLRenderContext;
	private var _entries:ObjectMap<InstanceData3D, InstanceStream> = new ObjectMap();
	private var _resident:Array<InstanceStream> = [];
	#if lime_webgl
	private var _webgl2:Bool;
	#end
	#if hxmaker_3d_profile
	public var bytes(default, null):Float = 0;
	public var uploaded:Float = 0;
	#end

	public function new(gl:WebGLRenderContext) {
		_gl = gl;
		#if lime_webgl
		_webgl2 = Reflect.isFunction(Reflect.field(gl, "createVertexArray"));
		#end
	}

	public function bind(data:InstanceData3D, first:Int, frame:Int):Void {
		var entry:InstanceStream = _entries.get(data);
		if (entry == null) {
			var handle:GLBuffer = _gl.createBuffer();
			if (handle == null) throw "三维实例缓冲创建失败";
			#if lime_webgl
			var values:Float32Array = cast data.values.getData();
			#else
			var values:Float32Array = new Float32Array(data.values.length);
			for (i in 0...(data.count * 16)) values[i] = data.values[i];
			#end
			entry = {source:data, handle:handle, values:values, version:data.version, lastFrame:frame, keepFrame:-1, createdFrame:frame, byteSize:data.capacity * 64.0};
			_entries.set(data, entry);
			_resident.push(entry);
			_gl.bindBuffer(_gl.ARRAY_BUFFER, handle);
			_gl.bufferData(_gl.ARRAY_BUFFER, values, _gl.DYNAMIC_DRAW);
			data.synced();
			#if hxmaker_3d_profile
			bytes += data.capacity * 64.0;
			uploaded += data.capacity * 64.0;
			#end
		} else {
			_gl.bindBuffer(_gl.ARRAY_BUFFER, entry.handle);
			entry.lastFrame = frame;
			if (entry.version != data.version) {
				// 多设备共享数据时，其他设备可能已清空脏区，此时重新同步有效范围。
				var partial:Bool = entry.version == data.syncedVersion;
				var from:Int = partial ? data.dirtyFrom * 16 : 0;
				var to:Int = partial ? Std.int(Math.min(data.dirtyEnd, data.count)) * 16 : data.count * 16;
				if (from < to) {
					#if lime_webgl
					if (_webgl2) {
						var api:WebGL2RenderContext = cast _gl;
						api.bufferSubData(_gl.ARRAY_BUFFER, from * 4, entry.values, from, to - from);
					} else _gl.bufferSubData(_gl.ARRAY_BUFFER, from * 4, entry.values.subarray(from, to));
					#else
					for (i in from...to) entry.values[i] = data.values[i];
					_gl.bufferSubData(_gl.ARRAY_BUFFER, from * 4, entry.values.subarray(from, to));
					#end
					#if hxmaker_3d_profile
					uploaded += (to - from) * 4.0;
					#end
				}
				entry.version = data.version;
				data.synced();
			}
		}
		for (i in 0...4) _gl.vertexAttribPointer(first + i, 4, _gl.FLOAT, false, 64, i * 16);
	}

	public function retain(data:InstanceData3D, frame:Int):Void {
		var entry:InstanceStream = _entries.get(data);
		if (entry != null) entry.keepFrame = frame;
	}

	public function track(residency:GpuResidency3D):Void {
		for (entry in _resident) residency.track(entry, entry.source);
	}

	public function collect(frame:Int):Void {
		var i:Int = _resident.length;
		while (i > 0) {
			var entry:InstanceStream = _resident[--i];
			if (frame >= 0 && (entry.lastFrame == frame || entry.keepFrame == frame)) continue;
			_gl.deleteBuffer(entry.handle);
			#if hxmaker_3d_profile
			bytes -= entry.source.capacity * 64.0;
			#end
			_entries.remove(entry.source);
			var last:InstanceStream = _resident.pop();
			if (i < _resident.length) _resident[i] = last;
		}
	}
}

private typedef InstanceStream = {
	> GpuResidency3D.Resident3D,
	var source:InstanceData3D;
	var handle:GLBuffer;
	var values:Float32Array;
	var version:Int;
}
