package hx.render3d.openfl;

import hx.material3d.Material3D;
import hx.material3d.MaterialShader3D;
import hx.material3d.Texture3D;
import hx.light.EnvironmentIBL3D;
import hx.light.ReflectionProbe3D;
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
	private var _normal:Bool;
	private var _ibl:Bool;
	private var _iblFrame:Int = -1;
	private var _iblProbeId:Int = -1;
	private var _normalMap:GLUniformLocation;
	private var _normalScale:GLUniformLocation;
	private var _iblMap:GLUniformLocation;
	private var _iblA:GLUniformLocation;
	private var _iblB:GLUniformLocation;
	private var _probeA:GLUniformLocation;
	private var _probeB:GLUniformLocation;
	private var _custom:Bool;
	private var _toon:Bool;
	private var _rim:Bool;
	private var _lightmap:Bool;
	/** 每个参数槽单独定位并上传，避免驱动裁掉未用到的高位槽位后整段上传越界。 */
	private var _shaderParams:Array<GLUniformLocation>;
	private var _toonA:GLUniformLocation;
	private var _toonB:GLUniformLocation;
	private var _toonLight:GLUniformLocation;
	private var _toonShadow:GLUniformLocation;
	private var _rimA:GLUniformLocation;
	private var _rimColor:GLUniformLocation;
	private var _lightmapMap:GLUniformLocation;
	private var _lightmapA:GLUniformLocation;
	private var _lightmapB:GLUniformLocation;
	private var _colorScratch:Float32Array;
	private var _hasShadow:Bool;
	private var _hasLocal:Bool;
	private var _maps:Bool;
	private var _values:Float32Array = new Float32Array(16);
	private var _surfaces:Float32Array;
	private var _colors:Float32Array;

	public function new(gl:WebGLRenderContext, uniform:String->GLUniformLocation, multi:Bool, shadow:Bool, local:Bool, maps:Bool, cloudShadow:Bool = false, normal:Bool = false, ibl:Bool = false,
			custom:Bool = false, toon:Bool = false, rim:Bool = false, lightmap:Bool = false) {
		_gl = gl;
		_hasShadow = shadow;
		_cloudShadow = cloudShadow;
		_hasLocal = local;
		_maps = maps;
		_normal = normal;
		_ibl = ibl;
		_custom = custom;
		_toon = toon;
		_rim = rim;
		_lightmap = lightmap;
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
		if (normal) {
			_normalMap = uniform("uNormalMap");
			_normalScale = uniform("uNormalScale");
		}
		if (ibl) {
			_iblMap = uniform("uIblMap");
			_iblA = uniform("uIblA");
			_iblB = uniform("uIblB");
			_probeA = uniform("uProbeA");
			_probeB = uniform("uProbeB");
		}
		if (custom) {
			_custom = false;
			_shaderParams = [];
			for (i in 0...MaterialShader3D.MAX_PARAMS) {
				var location:GLUniformLocation = uniform("uShaderParams[" + i + "]");
				_shaderParams.push(location);
				#if lime_webgl
				if (location != null) _custom = true;
				#else
				if (location >= 0) _custom = true;
				#end
			}
		}
		if (toon || rim) _colorScratch = new Float32Array(4);
		if (toon) {
			_toonA = uniform("uToonA");
			_toonB = uniform("uToonB");
			_toonLight = uniform("uToonLight");
			_toonShadow = uniform("uToonShadow");
		}
		if (rim) {
			_rimA = uniform("uRimA");
			_rimColor = uniform("uRimColor");
		}
		if (lightmap) {
			_lightmapMap = uniform("uLightmap");
			_lightmapA = uniform("uLightmapA");
			_lightmapB = uniform("uLightmapB");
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
		if (_normal) _gl.uniform1i(_normalMap, 6);
		if (_ibl) _gl.uniform1i(_iblMap, 7);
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
		if (_toon || _rim) sendStyle(values[0]);
	}

	private function sendStyle(m:Material3D):Void {
		if (_toon) {
			var bands:Float = m.toonBands; if (!Math.isFinite(bands)) bands = 2; bands = Math.max(2, Math.min(4, Math.floor(bands + 0.5)));
			var threshold:Float = finiteOr(m.toonThreshold, 0.35, 0, 1);
			var softness:Float = finiteOr(m.toonSoftness, 0.08, 0.001, 0.5);
			var specular:Float = finiteOr(m.toonSpecular, 0.5, 0, 4);
			var specThreshold:Float = finiteOr(m.toonSpecularThreshold, 0.8, 0, 1);
			_gl.uniform4f(_toonA, bands, threshold, softness, specular);
			_gl.uniform4f(_toonB, specThreshold, 0, 0, 0);
			FrameLighting3D.color(_colorScratch, 0, m.toonLightColor, 1);
			_gl.uniform4fv(_toonLight, _colorScratch);
			FrameLighting3D.color(_colorScratch, 0, m.toonShadowColor, 1);
			_gl.uniform4fv(_toonShadow, _colorScratch);
		}
		if (_rim) {
			var strength:Float = finiteOr(m.rimStrength, 0.5, 0, 8);
			var power:Float = finiteOr(m.rimPower, 2.5, 0.5, 16);
			_gl.uniform4f(_rimA, strength, power, 0, 0);
			FrameLighting3D.color(_colorScratch, 0, m.rimColor, 1);
			_gl.uniform4fv(_rimColor, _colorScratch);
		}
	}

	public function material(m:Material3D, textures:TextureCache3D, frame:Int, lightmapSlot:Int = -1):Void {
		pack(m, 0);
		send();
		if (_custom) sendParams(m);
		if (_toon || _rim) sendStyle(m);
		if (_lightmap) {
			if (m.lightmapTexture != null && lightmapSlot >= 0) {
				_gl.uniform1i(_lightmapMap, lightmapSlot);
			} else _gl.uniform1i(_lightmapMap, 0);
			var su:Float = finiteOr(m.lightmapScaleU, 1, -64, 64);
			var sv:Float = finiteOr(m.lightmapScaleV, 1, -64, 64);
			var ou:Float = finiteOr(m.lightmapOffsetU, 0, -64, 64);
			var ov:Float = finiteOr(m.lightmapOffsetV, 0, -64, 64);
			var strength:Float = finiteOr(m.lightmapStrength, 1, 0, 8);
			_gl.uniform4f(_lightmapA, su, sv, ou, ov);
			_gl.uniform4f(_lightmapB, strength, 0, 0, 0);
		}
		if (!_maps) return;
		var mr:Texture3D = m.metallicRoughnessTexture;
		var ao:Texture3D = m.occlusionTexture;
		var glow:Texture3D = m.emissiveTexture;
		var base:Texture3D = m.texture;
		if (base == null) {
			base = mr != null ? mr : ao != null ? ao : glow != null ? glow : m.normalTexture;
			if (base != null) textures.bind(base, frame);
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
		if (_normal && m.normalTexture != null) {
			var scale:Float = m.normalScale;
			if (!Math.isFinite(scale)) scale = 1;
			_gl.uniform1f(_normalScale, Math.max(-4, Math.min(4, scale)));
		} else if (_normal) _gl.uniform1f(_normalScale, 0);
		_gl.uniform4f(_mask, m.texture == null ? 0 : 1, mr == null ? 0 : 1, ao == null ? 0 : m.occlusionStrength, glow == null ? 0 : 1);
	}

	/** 按槽位上传自定义参数；着色器未引用的槽位位置为空时跳过。 */
	private function sendParams(m:Material3D):Void {
		var values:Array<Float> = m.shaderParams;
		var count:Int = values == null ? 0 : values.length;
		for (i in 0..._shaderParams.length) {
			var location:GLUniformLocation = _shaderParams[i];
			#if lime_webgl
			if (location == null) continue;
			#else
			if (location < 0) continue;
			#end
			var base:Int = i * 4;
			var x:Float = base < count ? values[base] : 0.0;
			var y:Float = base + 1 < count ? values[base + 1] : 0.0;
			var z:Float = base + 2 < count ? values[base + 2] : 0.0;
			var w:Float = base + 3 < count ? values[base + 3] : 0.0;
			_gl.uniform4f(location, Math.isFinite(x) ? x : 0.0, Math.isFinite(y) ? y : 0.0, Math.isFinite(z) ? z : 0.0, Math.isFinite(w) ? w : 0.0);
		}
	}

	private static inline function finiteOr(value:Float, fallback:Float, min:Float, max:Float):Float {
		if (!Math.isFinite(value)) return fallback;
		return value < min ? min : value > max ? max : value;
	}

	/** 按当前绘制网格绑定的全局 IBL 或局部探针图集与参数，图集固定占用槽 7。 */
	public function ibl(res:EnvironmentIBL3D, frame:Int, diffuse:Float, specular:Float, rotationY:Float, probe:ReflectionProbe3D):Void {
		var probeId:Int = probe == null ? 0 : probe.id;
		if (_iblFrame == frame && _iblProbeId == probeId) return;
		_iblFrame = frame;
		_iblProbeId = probeId;
		if (!(diffuse > 0 && Math.isFinite(diffuse))) diffuse = 0;
		if (!(specular > 0 && Math.isFinite(specular))) specular = 0;
		if (!Math.isFinite(rotationY)) rotationY = 0;
		var radians:Float = rotationY * Math.PI / 180;
		var cosYaw:Float = Math.cos(radians), sinYaw:Float = Math.sin(radians);
		_gl.uniform4f(_iblA, diffuse, specular, cosYaw, sinYaw);
		_gl.uniform4f(_iblB, res.radianceScale, 0.5 / res.bandHeight, 0.5 / res.width, 0);
		if (probe != null) {
			_gl.uniform4f(_probeA, probe.center.x, probe.center.y, probe.center.z, Math.max(0.001, Math.min(0.95, probe.edgeBlend)));
			_gl.uniform4f(_probeB, probe.halfExtents.x, probe.halfExtents.y, probe.halfExtents.z, 1);
		} else {
			_gl.uniform4f(_probeA, 0, 0, 0, 0.18);
			_gl.uniform4f(_probeB, 1, 1, 1, 0);
		}
	}
}
