package hx.render3d.openfl;

import hx.display3d.Mesh3D;
import hx.material3d.Texture3D;
import lime.graphics.WebGLRenderContext;

/** 固定光源视锥下缓存阴影，动画、顶点变换、遮罩贴图和投影变化使缓存失效。 */
class SunShadow3D {
	public var map(default, null):EffectTarget3D;
	private var _matrix:Array<Float> = [];
	private var _casters:Array<Mesh3D> = [];
	private var _versions:Array<Int> = [];
	private var _lod:Array<Int> = [];
	private var _poses:Array<Int> = [];
	private var _masks:Array<Texture3D> = [];
	private var _cutoffs:Array<Float> = [];
	private var _factors:Array<Float> = [];
	private var _valid:Bool = false;
	private var _gl:WebGLRenderContext;
	private var _limit:Int;
	private var _clear:Dynamic;

	public function new(gl:WebGLRenderContext) {
		_gl = gl;
		_limit = Std.int(Math.min(4096, Math.min(gl.getParameter(gl.MAX_TEXTURE_SIZE), gl.getParameter(gl.MAX_RENDERBUFFER_SIZE))));
	}

	public function prepare(items:Array<Mesh3D>, frame:FrameLighting3D, size:Int, bridge:OpenFLRenderBridge3D, textures:TextureCache3D):Bool {
		size = Std.int(Math.max(1, Math.min(_limit, size)));
		if (map == null || map.width != size) {
			if (map != null) map.dispose();
			map = new EffectTarget3D(_gl, bridge, textures, size, size, true);
			_valid = false;
		}
		frame.params[27] = 1 / size;
		var dirty:Bool = !_valid || _casters.length != items.length;
		for (i in 0...16) {
			var v:Float = frame.lightValues[i];
			if (_matrix[i] != v) dirty = true;
			_matrix[i] = v;
		}
		for (i in 0...items.length) {
			var mesh:Mesh3D = items[i];
			var pose:Int = mesh.instances != null ? mesh.instances.transformVersion : mesh.skinBinding == null ? 0 : mesh.skinBinding.skin.version;
			var cutoff:Float = mesh.material.alphaCutoff;
			var mask:Texture3D = cutoff >= 0 ? mesh.material.texture : null;
			if (_casters[i] != mesh || _versions[i] != mesh.worldVersion || _poses[i] != pose || _lod[i] != mesh.lodVersion || _masks[i] != mask
				|| _cutoffs[i] != cutoff || _factors[i] != mesh.material.maskFactor) dirty = true;
			_casters[i] = mesh;
			_versions[i] = mesh.worldVersion;
			_poses[i] = pose;
			_lod[i] = mesh.lodVersion;
			_masks[i] = mask;
			_cutoffs[i] = cutoff;
			_factors[i] = mesh.material.maskFactor;
		}
		_casters.resize(items.length);
		_masks.resize(items.length);
		_valid = false;
		if (dirty) {
			bridge.target(map.framebuffer, size, size);
			#if hxmaker_3d_profile
			bridge.stateQueries++;
			#end
			_clear = _gl.getParameter(_gl.COLOR_CLEAR_VALUE);
			_gl.clearColor(1, 1, 1, 1);
			_gl.clear(_gl.COLOR_BUFFER_BIT | _gl.DEPTH_BUFFER_BIT);
			_gl.clearColor(_clear[0], _clear[1], _clear[2], _clear[3]);
		}
		return dirty;
	}

	public function finish(bridge:OpenFLRenderBridge3D, textures:TextureCache3D):Void {
		bridge.mainTarget();
		textures.bindRaw(map.texture, 4);
		_valid = true;
	}

	public function dispose():Void {
		if (map != null) map.dispose();
		map = null;
		_casters.resize(0);
		_masks.resize(0);
		_valid = false;
	}
}
