package hx.render3d.openfl;

import haxe.ds.ObjectMap;
import hx.material3d.Texture3D;
import hx.material3d.Texture3D.TextureRegion3D;
import hx.material3d.CubeTexture3D;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLTexture;
import lime.utils.UInt8Array;

/** 三维独占纹理对象，首次使用时才保存槽位，避免影响无贴图场景。 */
class TextureCache3D {
	private var _gl:WebGLRenderContext;
	public var outputs:ObjectMap<Texture3D, GLTexture>;
	public var writing:Texture3D;
	private var _empty:Texture3D;
	private var _entries:ObjectMap<{}, TextureEntry3D> = new ObjectMap();
	private var _resident:Array<TextureEntry3D> = [];
	private var _previous:Array<GLTexture> = [];
	private var _bound:Array<Texture3D> = [];
	private var _previousCube:Array<GLTexture> = [];
	private var _boundCube:Array<CubeTexture3D> = [];
	private var _active:Int;
	private var _captured:Int = 0;
	private var _slots:Array<Int> = [];
	private var _mask:Int = 0;
	private var _cubeMask:Int = 0;
	private var _maxSize:Int;
	private var _maxCube:Int;
	private var _canStore:Bool = false;
	private var _canSubImage:Bool = false;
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

	/** 纹理尺寸上限由设备能力快照传入，不再单独查询。 */
	public function new(gl:WebGLRenderContext, maxSize:Int, maxCube:Int) {
		_gl = gl;
		_maxSize = maxSize;
		_maxCube = maxCube;
		_canStore = GlCompat3D.hasFunction(gl, "pixelStorei");
		_canSubImage = GlCompat3D.hasFunction(gl, "texSubImage2D");
		// 预置 0..8 槽位（材质 0..3、主光阴影 4、P3 云影/噪声 5、法线 6、IBL/探针 7、Lightmap 8），缺失槽位按 null 恢复保护。
		for (_ in 0...9) {
			_previous.push(null);
			_bound.push(null);
			_previousCube.push(null);
			_boundCube.push(null);
		}
	}

	private inline function get_count():Int {
		return _resident.length;
	}

	public function bind(texture:Texture3D, frame:Int, slot:Int = 0):Void {
		if (texture.pixels == null) {
			var target:GLTexture = outputs == null ? null : outputs.get(texture);
			if (target != null && writing != texture) {
				bindRaw(target, slot);
				return;
			}
			// 未写入或正在写入的目标不能同时作为采样器，避免帧缓冲反馈。
			if (_empty == null) _empty = new Texture3D(1, 1, haxe.io.Bytes.ofHex("000000ff"));
			texture = _empty;
		}
		if ((_mask & (1 << slot)) != 0 && _bound[slot] == texture
			&& (texture.revision == 0 || _entries.get(texture).revision == texture.revision)) return;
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
			try {
				_gl.bindTexture(_gl.TEXTURE_2D, handle);
				upload(texture);
			} catch (error:Dynamic) {
				_gl.bindTexture(_gl.TEXTURE_2D, _previous[slot]);
				_bound[slot] = null;
				_gl.deleteTexture(handle);
				throw error;
			}
			entry = {source: texture, handle: handle, lastFrame: frame, keepFrame: -1, createdFrame: frame, byteSize: storage(texture), revision: texture.revision};
			_entries.set(texture, entry);
			_resident.push(entry);
			#if hxmaker_3d_profile
			residentBytes += entry.byteSize;
			uploadBytes += texture.width * 4.0 * texture.height;
			#end
		} else {
			_gl.bindTexture(_gl.TEXTURE_2D, entry.handle);
			if (entry.revision != texture.revision) {
				var region:TextureRegion3D = _canSubImage ? texture.regionSince(entry.revision) : null;
				upload(texture, null, region);
				entry.revision = texture.revision;
				#if hxmaker_3d_profile
				uploadBytes += region == null ? texture.width * 4.0 * texture.height : region.width * 4.0 * region.height;
				#end
			}
			entry.lastFrame = frame;
		}
		_bound[slot] = texture;
	}

	/** 天空槽位可独立混合；同一槽位的二维与立方体绑定独立保存并在回调结束时分别恢复。 */
	public function bindCube(cube:CubeTexture3D, frame:Int, slot:Int = 0):Void {
		if (cube == null) return;
		if (cube.size > _maxCube) throw "天空盒超过设备立方体纹理尺寸上限";
		var bit:Int = 1 << slot;
		if ((_cubeMask & bit) != 0 && _boundCube[slot] == cube) return;
		activate(slot);
		if ((_cubeMask & bit) == 0) {
			#if hxmaker_3d_profile
			stateQueries++;
			#end
			_previousCube[slot] = _gl.getParameter(_gl.TEXTURE_BINDING_CUBE_MAP);
			_cubeMask |= bit;
		}
		var entry:TextureEntry3D = _entries.get(cube);
		if (entry != null) {
			_gl.bindTexture(_gl.TEXTURE_CUBE_MAP, entry.handle);
			entry.lastFrame = frame;
			_boundCube[slot] = cube;
			return;
		}
		var handle:GLTexture = _gl.createTexture();
		if (handle == null) throw "创建天空盒纹理失败";
		try {
			_gl.bindTexture(_gl.TEXTURE_CUBE_MAP, handle);
			upload(cube.getFace(0), cube);
		} catch (error:Dynamic) {
			_gl.bindTexture(_gl.TEXTURE_CUBE_MAP, _previousCube[slot]);
			_boundCube[slot] = null;
			_gl.deleteTexture(handle);
			throw error;
		}
		entry = {source:cube, handle:handle, lastFrame:frame, keepFrame:-1, createdFrame:frame, byteSize:cube.byteSize, revision:0};
		_entries.set(cube, entry);
		_resident.push(entry);
		_boundCube[slot] = cube;
		#if hxmaker_3d_profile
		residentBytes += cube.byteSize;
		uploadBytes += cube.size * 24.0 * cube.size;
		#end
	}

	private function upload(texture:Texture3D, cube:CubeTexture3D = null, region:TextureRegion3D = null):Void {
		var w:Int = texture.width, h:Int = texture.height;
		var pot:Bool = (w & (w - 1)) == 0 && (h & (h - 1)) == 0;
		var target:Int = cube == null ? _gl.TEXTURE_2D : _gl.TEXTURE_CUBE_MAP;
		var min:Int = cube == null ? texture.minFilter : cube.mipmaps ? _gl.LINEAR_MIPMAP_LINEAR : _gl.LINEAR;
		if (!pot && min >= 9984) min = min == 9984 || min == 9986 ? _gl.NEAREST : _gl.LINEAR;
		if (region == null) {
			_gl.texParameteri(target, _gl.TEXTURE_MIN_FILTER, min);
			_gl.texParameteri(target, _gl.TEXTURE_MAG_FILTER, cube != null || texture.linear ? _gl.LINEAR : _gl.NEAREST);
			_gl.texParameteri(target, _gl.TEXTURE_WRAP_S, cube == null && pot ? texture.wrapU : _gl.CLAMP_TO_EDGE);
			_gl.texParameteri(target, _gl.TEXTURE_WRAP_T, cube == null && pot ? texture.wrapV : _gl.CLAMP_TO_EDGE);
		}
		#if hxmaker_3d_profile
		stateQueries += #if lime_webgl 3 #else 1 #end;
		#end
		var store:Bool = _canStore;
		// getParameter 是直绘必需接口，已在设备建立时校验；这里直接保留布尔状态，避免按数值解析 true。
		var alignment:Int = _gl.getParameter(_gl.UNPACK_ALIGNMENT);
		#if lime_webgl
		var flip:Bool = _gl.getParameter(_gl.UNPACK_FLIP_Y_WEBGL);
		var pre:Bool = _gl.getParameter(_gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL);
		if (store) {
			_gl.pixelStorei(_gl.UNPACK_FLIP_Y_WEBGL, 0);
			_gl.pixelStorei(_gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, 0);
		}
		#end
		if (store) _gl.pixelStorei(_gl.UNPACK_ALIGNMENT, 1);
		function restoreUpload():Void {
			if (!store) return;
			_gl.pixelStorei(_gl.UNPACK_ALIGNMENT, alignment);
			#if lime_webgl
			_gl.pixelStorei(_gl.UNPACK_FLIP_Y_WEBGL, flip ? 1 : 0);
			_gl.pixelStorei(_gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, pre ? 1 : 0);
			#end
		}
		try {
			if (region != null) {
				var stride:Int = region.width * 4;
				var bytes:haxe.io.Bytes = haxe.io.Bytes.alloc(stride * region.height);
				for (row in 0...region.height)
					bytes.blit(row * stride, texture.pixels, ((region.y + row) * w + region.x) * 4, stride);
				_gl.texSubImage2D(target, 0, region.x, region.y, region.width, region.height,
					_gl.RGBA, _gl.UNSIGNED_BYTE, UInt8Array.fromBytes(bytes));
			} else {
				for (i in 0...(cube == null ? 1 : 6)) {
					var face:Texture3D = cube == null ? texture : cube.getFace(i);
					var faceTarget:Int = cube == null ? target : _gl.TEXTURE_CUBE_MAP_POSITIVE_X + i;
					_gl.texImage2D(faceTarget, 0, _gl.RGBA, w, h, 0, _gl.RGBA, _gl.UNSIGNED_BYTE, UInt8Array.fromBytes(face.pixels));
				}
			}
			if (min >= 9984) _gl.generateMipmap(target);
		} catch (error:Dynamic) {
			restoreUpload();
			throw error;
		}
		restoreUpload();
	}

	public function restore():Void {
		if (_captured == 0 || GlCompat3D.isContextLost(_gl)) return;
		while (_captured > 0) {
			var slot:Int = _slots[--_captured];
			_gl.activeTexture(_gl.TEXTURE0 + slot);
			var bit:Int = 1 << slot;
			if ((_cubeMask & bit) != 0) {
				_gl.bindTexture(_gl.TEXTURE_CUBE_MAP, _previousCube[slot]);
				_previousCube[slot] = null;
				_cubeMask &= ~bit;
				_boundCube[slot] = null;
			}
			if ((_mask & bit) != 0) {
				_gl.bindTexture(_gl.TEXTURE_2D, _previous[slot]);
				_previous[slot] = null;
				_mask &= ~bit;
				_bound[slot] = null;
			}
		}
		_mask = 0;
		_cubeMask = 0;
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
	var source:{};
	var handle:GLTexture;
	var revision:Int;
}
