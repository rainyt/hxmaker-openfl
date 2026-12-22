package hx.render3d.openfl;

import hx.material3d.Material3D;
import hx.material3d.Texture3D;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLUniformLocation;
import lime.utils.Float32Array;

/** 每程序每帧只上传一次灯光，材质参数与几何数据分离。 */
class SurfaceUniforms3D {
	private var _gl:WebGLRenderContext;
	private var _frame:Int = -1;
	private var _world:GLUniformLocation;
	private var _env:GLUniformLocation;
	private var _local:GLUniformLocation;
	private var _lightVP:GLUniformLocation;
	private var _shadow:GLUniformLocation;
	private var _surface:GLUniformLocation;
	private var _emission:GLUniformLocation;
	private var _mask:GLUniformLocation;
	private var _mr:GLUniformLocation;
	private var _ao:GLUniformLocation;
	private var _glow:GLUniformLocation;
	private var _cloudShadowA:GLUniformLocation;
	private var _cloudShadowB:GLUniformLocation;
	private var _cloudNoise:GLUniformLocation;
	private var _cloudShadow:Bool;
	private var _hasShadow:Bool;
	private var _hasLocal:Bool;
	private var _maps:Bool;
	private var _values:Float32Array = new Float32Array(16);
	private var _surfaces:Float32Array;
	private var _colors:Float32Array;

	public function new(gl:WebGLRenderContext, uniform:String->GLUniformLocation, multi:Bool, shadow:Bool, local:Bool, maps:Bool, cloudShadow:Bool = false) {
		_gl = gl;
		_hasShadow = shadow;
		_cloudShadow = cloudShadow;
		_hasLocal = local;
		_maps = maps;
		_world = uniform("uWorld");
		_env = uniform("uEnv[0]");
		_surface = uniform(multi ? "uSurface[0]" : "uSurface");
		_emission = uniform(multi ? "uEmission[0]" : "uEmission");
		_surfaces = new Float32Array(multi ? 16 : 4);
		_colors = new Float32Array(multi ? 16 : 4);
		if (shadow) {
			_lightVP = uniform("uLightVP");
			_shadow = uniform("uDepth");
		}
		if (local) _local = uniform("uLocal[0]");
		if (maps) {
			_mask = uniform("uMap");
			_mr = uniform("uMR");
			_ao = uniform("uAO");
			_glow = uniform("uGlow");
		}
		if (cloudShadow) {
			_cloudShadowA = uniform("uCloudShadowA");
			_cloudShadowB = uniform("uCloudShadowB");
			_cloudNoise = uniform("uCloudNoise");
		}
	}

	public function bind(light:FrameLighting3D, frame:Int):Void {
		if (_frame == frame) return;
		_frame = frame;
		_gl.uniform4fv(_env, light.params);
		if (_hasLocal) _gl.uniform4fv(_local, light.local);
		if (_hasShadow) {
			_gl.uniform1i(_shadow, 4);
			_gl.uniformMatrix4fv(_lightVP, false, light.lightValues);
		}
		if (_cloudShadow) {
			_gl.uniform1i(_cloudNoise, 5);
			_gl.uniform4fv(_cloudShadowA, light.cloudShadowA);
			_gl.uniform4fv(_cloudShadowB, light.cloudShadowB);
		}
	}

	public function setWorld(world:Array<Float>):Void {
		for (i in 0...16) _values[i] = world[i];
		_gl.uniformMatrix4fv(_world, false, _values);
	}

	private inline function pack(m:Material3D, index:Int):Void {
		_surfaces[index] = m.metallic;
		_surfaces[index + 1] = m.roughness;
		_surfaces[index + 2] = m.receiveShadow ? 1 : 0;
		_surfaces[index + 3] = m.lit ? 1 : 0;
		FrameLighting3D.color(_colors, index, m.emissive, m.emissiveIntensity);
	}

	private inline function send():Void {
		_gl.uniform4fv(_surface, _surfaces);
		_gl.uniform4fv(_emission, _colors);
	}

	public function materials(values:Array<Material3D>):Void {
		for (i in 0...values.length) pack(values[i], i * 4);
		send();
	}

	public function material(m:Material3D, textures:TextureCache3D, frame:Int):Void {
		pack(m, 0);
		send();
		if (!_maps) return;
		var mr:Texture3D = m.metallicRoughnessTexture;
		var ao:Texture3D = m.occlusionTexture;
		var glow:Texture3D = m.emissiveTexture;
		var base:Texture3D = m.texture;
		if (base == null) {
			base = mr != null ? mr : ao != null ? ao : glow;
			textures.bind(base, frame);
		}
		var slot:Int = 0;
		var mrSlot:Int = 0;
		if (mr != null && mr != base) {
			mrSlot = ++slot;
			textures.bind(mr, frame, mrSlot);
		}
		_gl.uniform1i(_mr, mrSlot);
		if (ao != null && ao != base && ao != mr) textures.bind(ao, frame, ++slot);
		_gl.uniform1i(_ao, ao == null || ao == base ? 0 : ao == mr ? mrSlot : slot);
		if (glow != null && glow != base) textures.bind(glow, frame, ++slot);
		_gl.uniform1i(_glow, glow == null || glow == base ? 0 : slot);
		_gl.uniform4f(_mask, m.texture == null ? 0 : 1, mr == null ? 0 : 1, ao == null ? 0 : m.occlusionStrength, glow == null ? 0 : 1);
	}
}
