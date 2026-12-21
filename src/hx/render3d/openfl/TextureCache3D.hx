package hx.render3d.openfl;

import haxe.ds.ObjectMap;
import hx.material3d.Texture3D;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLTexture;
import lime.utils.UInt8Array;

/** 三维独占纹理对象，首次使用时才保存槽位，避免影响无贴图场景。 */
class TextureCache3D {
	private var _gl:WebGLRenderContext;
	private var _entries:ObjectMap<Texture3D, TextureEntry3D> = new ObjectMap();
	private var _resident:Array<TextureEntry3D> = [];
	private var _previous:Array<GLTexture> = [];
	private var _active:Int;
	private var _captured:Int = 0;
	private var _slots:Array<Int> = [];
	private var _mask:Int = 0;
	private var _bound:Array<Texture3D> = [];
	private var _maxSize:Int;
	#if hxmaker_3d_profile
	public var residentBytes(default, null):Float = 0;
	public var uploadBytes:Float = 0;
	public var binds:Int = 0;
	public var stateQueries:Int = 0;
	#end
	
	/** 只在创建时计算 RGBA8 纹理的完整 Mipmap 链。 */
	private function storage(texture:Texture3D):Float {
		var w:Int = texture.width, h:Int = texture.height;
		var bytes:Float = w * 4.0 * h;
		if (texture.minFilter >= 9984 && (w & (w - 1)) == 0 && (h & (h - 1)) == 0) {
			while (w > 1 || h > 1) {
				if (w > 1) w >>= 1;
				if (h > 1) h >>= 1;
				bytes += w * 4.0 * h;
			}
		}
		return bytes;
	}
	public var count(get, never):Int;

	public function new(gl:WebGLRenderContext) {
		_gl = gl;
		_maxSize = gl.getParameter(gl.MAX_TEXTURE_SIZE);
	}

	private inline function get_count():Int {
		return _resident.length;
	}

	public function bind(texture:Texture3D, frame:Int, slot:Int = 0):Void {
		if ((_mask & (1 << slot)) != 0 && _bound[slot] == texture) return;
		activate(slot);
		bindSource(texture, frame, slot);
	}

	/** 临时渲染目标也经过同一套纹理槽保护。 */
	public function bindRaw(handle:GLTexture, slot:Int = 0):Void {
		activate(slot);
		_gl.bindTexture(_gl.TEXTURE_2D, handle);
		_bound[slot] = null;
	}

	private function activate(slot:Int):Void {
		#if hxmaker_3d_profile
		binds++;
		if (_captured == 0) stateQueries++;
		if ((_mask & (1 << slot)) == 0) stateQueries++;
		#end
		if (_captured == 0) _active = _gl.getParameter(_gl.ACTIVE_TEXTURE);
		// 阴影使用高槽位，按实际访问记录，避免查询中间未使用的纹理槽。
		_gl.activeTexture(_gl.TEXTURE0 + slot);
		var bit:Int = 1 << slot;
		if ((_mask & bit) == 0) {
			_previous[slot] = _gl.getParameter(_gl.TEXTURE_BINDING_2D);
			_slots[_captured++] = slot;
			_mask |= bit;
		}
	}

	private function bindSource(texture:Texture3D, frame:Int, slot:Int):Void {
		var entry:TextureEntry3D = _entries.get(texture);
		if (entry == null) {
			if (texture.width > _maxSize || texture.height > _maxSize) throw "模型贴图超过设备尺寸上限";
			var handle:GLTexture = _gl.createTexture();
			if (handle == null) throw "无法创建三维贴图";
			entry = {source: texture, handle: handle, lastFrame: frame, keepFrame: -1, createdFrame: frame, byteSize: storage(texture)};
			_entries.set(texture, entry);
			_resident.push(entry);
			_gl.bindTexture(_gl.TEXTURE_2D, handle);
			upload(texture);
			#if hxmaker_3d_profile
			residentBytes += entry.byteSize;
			uploadBytes += texture.width * 4.0 * texture.height;
			#end
		} else {
			_gl.bindTexture(_gl.TEXTURE_2D, entry.handle);
			entry.lastFrame = frame;
		}
		_bound[slot] = texture;
	}

	private function upload(texture:Texture3D):Void {
		var w:Int = texture.width, h:Int = texture.height;
		var pot:Bool = (w & (w - 1)) == 0 && (h & (h - 1)) == 0;
		var min:Int = texture.minFilter;
		if (!pot && min >= 9984) min = min == 9984 || min == 9986 ? _gl.NEAREST : _gl.LINEAR;
		_gl.texParameteri(_gl.TEXTURE_2D, _gl.TEXTURE_MIN_FILTER, min);
		_gl.texParameteri(_gl.TEXTURE_2D, _gl.TEXTURE_MAG_FILTER, texture.linear ? _gl.LINEAR : _gl.NEAREST);
		_gl.texParameteri(_gl.TEXTURE_2D, _gl.TEXTURE_WRAP_S, pot ? texture.wrapU : _gl.CLAMP_TO_EDGE);
		_gl.texParameteri(_gl.TEXTURE_2D, _gl.TEXTURE_WRAP_T, pot ? texture.wrapV : _gl.CLAMP_TO_EDGE);
		#if hxmaker_3d_profile
		stateQueries += #if lime_webgl 3 #else 1 #end;
		#end
		var alignment:Int = _gl.getParameter(_gl.UNPACK_ALIGNMENT);
		#if lime_webgl
		var flip:Bool = _gl.getParameter(_gl.UNPACK_FLIP_Y_WEBGL);
		var pre:Bool = _gl.getParameter(_gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL);
		_gl.pixelStorei(_gl.UNPACK_FLIP_Y_WEBGL, 0);
		_gl.pixelStorei(_gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, 0);
		#end
		_gl.pixelStorei(_gl.UNPACK_ALIGNMENT, 1);
		function restoreUpload():Void {
			_gl.pixelStorei(_gl.UNPACK_ALIGNMENT, alignment);
			#if lime_webgl
			_gl.pixelStorei(_gl.UNPACK_FLIP_Y_WEBGL, flip ? 1 : 0);
			_gl.pixelStorei(_gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, pre ? 1 : 0);
			#end
		}
		try {
			_gl.texImage2D(_gl.TEXTURE_2D, 0, _gl.RGBA, w, h, 0, _gl.RGBA, _gl.UNSIGNED_BYTE, UInt8Array.fromBytes(texture.pixels));
			if (min >= 9984) _gl.generateMipmap(_gl.TEXTURE_2D);
		} catch (error:Dynamic) {
			restoreUpload();
			throw error;
		}
		restoreUpload();
	}

	public function restore():Void {
		if (_captured == 0 || _gl.isContextLost()) return;
		while (_captured > 0) {
			var slot:Int = _slots[--_captured];
			_gl.activeTexture(_gl.TEXTURE0 + slot);
			_gl.bindTexture(_gl.TEXTURE_2D, _previous[slot]);
			_bound[slot] = null;
			_previous[slot] = null;
		}
		_mask = 0;
		_gl.activeTexture(_active);
	}

	public function retain(texture:Texture3D, frame:Int):Void {
		var entry:TextureEntry3D = _entries.get(texture);
		if (entry != null) entry.keepFrame = frame;
	}

	public function track(residency:GpuResidency3D):Void {
		for (entry in _resident) residency.track(entry, entry.source);
	}

	public function collect(frame:Int):Void {
		var i:Int = _resident.length;
		while (i > 0) {
			var entry:TextureEntry3D = _resident[--i];
			if (frame >= 0 && (entry.lastFrame == frame || entry.keepFrame == frame)) continue;
			#if hxmaker_3d_profile
			residentBytes -= entry.byteSize;
			#end
			_gl.deleteTexture(entry.handle);
			_entries.remove(entry.source);
			var last:TextureEntry3D = _resident.pop();
			if (i < _resident.length) _resident[i] = last;
		}
	}
}

private typedef TextureEntry3D = {
	> GpuResidency3D.Resident3D,
	var source:Texture3D;
	var handle:GLTexture;
}
