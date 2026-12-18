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
	private var _bound:Array<Texture3D> = [];
	private var _maxSize:Int;
	public var count(get, never):Int;

	public function new(gl:WebGLRenderContext) {
		_gl = gl;
		_maxSize = gl.getParameter(gl.MAX_TEXTURE_SIZE);
	}

	private inline function get_count():Int {
		return _resident.length;
	}

	public function bind(texture:Texture3D, frame:Int, slot:Int = 0):Void {
		if (slot < _captured && _bound[slot] == texture) return;
		if (_captured == 0) _active = _gl.getParameter(_gl.ACTIVE_TEXTURE);
		// 所有批次从槽 0 连续绑定，只对本帧首次使用的槽位查询原生状态。
		if (slot >= _captured) {
			while (_captured <= slot) {
				_gl.activeTexture(_gl.TEXTURE0 + _captured);
				_previous[_captured] = _gl.getParameter(_gl.TEXTURE_BINDING_2D);
				_captured++;
			}
		} else _gl.activeTexture(_gl.TEXTURE0 + slot);
		var entry:TextureEntry3D = _entries.get(texture);
		if (entry == null) {
			if (texture.width > _maxSize || texture.height > _maxSize) throw "模型贴图超过设备尺寸上限";
			var handle:GLTexture = _gl.createTexture();
			if (handle == null) throw "无法创建三维贴图";
			entry = {source: texture, handle: handle, frame: frame};
			_entries.set(texture, entry);
			_resident.push(entry);
			_gl.bindTexture(_gl.TEXTURE_2D, handle);
			upload(texture);
		} else {
			_gl.bindTexture(_gl.TEXTURE_2D, entry.handle);
			entry.frame = frame;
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
			var slot:Int = --_captured;
			_gl.activeTexture(_gl.TEXTURE0 + slot);
			_gl.bindTexture(_gl.TEXTURE_2D, _previous[slot]);
			_bound[slot] = null;
			_previous[slot] = null;
		}
		_gl.activeTexture(_active);
	}

	public function retain(texture:Texture3D, frame:Int):Void {
		var entry:TextureEntry3D = _entries.get(texture);
		if (entry != null) entry.frame = frame;
	}

	public function collect(frame:Int):Void {
		var i:Int = _resident.length;
		while (i > 0) {
			var entry:TextureEntry3D = _resident[--i];
			if (entry.frame == frame) continue;
			_gl.deleteTexture(entry.handle);
			_entries.remove(entry.source);
			var last:TextureEntry3D = _resident.pop();
			if (i < _resident.length) _resident[i] = last;
		}
	}
}

private typedef TextureEntry3D = {
	var source:Texture3D;
	var handle:GLTexture;
	var frame:Int;
}
