package hx.render3d.openfl;

import haxe.ds.ObjectMap;
#if hxmaker_3d_profile
import hx.render3d.RenderProfile3D;
#end
import hx.display3d.Camera3D;
import hx.display3d.Mesh3D;
import hx.display3d.Scene3D;
import hx.geom.Matrix3D;
import hx.geom.Vector3D;
import hx.light.Environment3D;
import hx.geometry3d.Geometry3D;
import hx.material3d.Material3D;
import hx.material3d.MaterialShader3D;
import hx.render3d.RenderQueue3D;
import hx.render3d.CameraView3D;
import hx.render3d.BatchMode3D;
import hx.render3d.SkinBatch3D;
import hx.render3d.DeviceCapabilities3D;
import hx.render3d.GpuTimerState3D;
import hx.render3d.QualityTier3D;
import hx.render3d.SceneQuality3D;
import hx.light.CloudQuality3D;
import hx.light.Sky3D;
import hx.light.EnvironmentIBL3D;
import hx.light.ReflectionProbe3D;
import hx.material3d.CubeTexture3D;
import hx.material3d.Texture3D;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLBuffer;
import hx.animation3d.SkinBinding3D;
import lime.utils.Float32Array;
import lime.utils.UInt16Array;
import lime.utils.UInt32Array;
import openfl.display.OpenGLRenderer;

/** 主帧缓冲前向绘制，两个队列共享着色器和矩阵暂存区。 */
class DirectRenderer3D {
	#if hxmaker_3d_profile
	private var _profile:RenderProfile3D;
	private var _gpuTimer:GpuTimer3D;
	private var _residentBytes:Float = 0;
	private var _indexBytes:Float = 0;
	private var _residentVertices:Int = 0;
	#end
	private var _gl:WebGLRenderContext;
	private var _bridge:OpenFLRenderBridge3D;
	private var _caps:DeviceCapabilities3D;
	private var _probeFailed:Bool = false;
	private var _effectiveTier:QualityTier3D = HIGH;
	private var _qualityAllowShadows:Bool = true;
	private var _qualityAllowBloom:Bool = true;
	private var _qualityMaxShadow:Int = 0;
	private var _effectiveLocalLights:Int = 0;
	private var _shadowResolution:Int = 0;
	private var _skyPlan:SkyFrame3D = new SkyFrame3D();
	private var _skyWarning:String;
	private var _skyErrorVariant:Int = -1;
	private var _skyErrorMode:Int = -1;
	private var _skyErrorSky:Sky3D;
	private var _skyErrorCube0:CubeTexture3D;
	private var _skyErrorCube1:CubeTexture3D;
	private var _skyErrorTex0:Texture3D;
	private var _skyErrorTex1:Texture3D;
	private var _textures:TextureCache3D;
	private var _programs:Map<Int, MeshProgram3D> = [];
	private var _lighting:FrameLighting3D;
	private var _environment:Environment3D;
	private var _shadow:SunShadow3D;
	private var _shadowCalls:Int;
	private var _screen:ScreenEffects3D;
	private var _views:ViewPipeline3D;
	private var _viewStamp:Int = 0;
	private var _drawWidth:Int;
	private var _drawHeight:Int;
	private var _clockwise:Bool;
	private var _particles:ParticlePass3D;
	private var _particleError:String;
	private var _particleCalls:Int;
	private var _skyCalls:Int;
	private var _bloomCalls:Int;
	private var _skyError:String;
	private var _bloomError:String;
	private var _volumeNoise:Texture3D;
	private var _volumeNoiseUploaded:Bool = false;
	private var _volumeNoiseFailed:Bool = false;
	/** 设备会话内缓存云影路径失败；器件重建后由新渲染器重新探测。 */
	private var _cloudShadowFailed:Bool = false;
	private var _cloudShadowFailure:String;
	private var _meshCloudShadowBit:Int = 0;
	private var _cloudShadowDraws:Int = 0;
	private var _qualityAllowNormal:Bool = true;
	private var _qualityMaxNormal:Int = 0;
	private var _qualityAllowIbl:Bool = true;
	private var _qualityMaxIbl:Int = 0;
	private var _normalFailed:Bool = false;
	private var _normalFailure:String;
	private var _iblFailed:Bool = false;
	private var _iblFailure:String;
	private var _frameNormalNote:String;
	private var _frameIblNote:String;
	private var _frameGlobalIbl:EnvironmentIBL3D;
	private var _frameIblCapable:Bool = false;
	private var _normalRequested:Int = 0;
	private var _normalDraws:Int = 0;
	private var _iblRequested:Bool = false;
	private var _iblExplicitRequested:Bool = false;
	private var _iblProbeDraws:Int = 0;
	private var _iblGlobalDraws:Int = 0;
	private var _iblStatsWidth:Int = 0;
	private var _iblStatsHeight:Int = 0;
	private var _iblStatsBytes:Float = 0;
	private var _iblStatsSamples:Int = 0;
	private var _iblFrameAtlases:Array<Texture3D> = [];
	private var _iblDiffReads:Int = 0;
	private var _iblSpecReads:Int = 0;
	private var _qualityAllowOutlines:Bool = true;
	private var _customPrograms:Map<Int, Map<Int, MeshProgram3D>> = [];
	private var _customFailures:Map<Int, Map<Int, String>> = [];
	private var _featureSkips:Map<Int, Int> = [];
	private var _featureWarnings:Map<Int, String> = [];
	private var _outlinePrograms:Map<Int, OutlineProgram3D> = [];
	private var _outlineFailed:Bool = false;
	private var _outlineFailure:String;
	private var _outlineFrontFaceSaved:Bool = false;
	private var _outlinePrevFrontFace:Int = 0;
	private var _outlinePrevCullMode:Int = 0;
	private var _frameCustomNote:String;
	private var _frameToonNote:String;
	private var _frameLightmapNote:String;
	private var _failedLightmap:Texture3D;
	private var _failedLightmapFrame:Int = -1;
	private var _lightmapFailure:String;
	private var _frameExtNote:String;
	private var _frameOutlineNote:String;
	private var _customRequested:Int = 0;
	private var _customDraws:Int = 0;
	private var _toonDraws:Int = 0;
	private var _rimDraws:Int = 0;
	private var _vertexColorDraws:Int = 0;
	private var _uv1Draws:Int = 0;
	private var _lightmapRequested:Int = 0;
	private var _lightmapDraws:Int = 0;
	private var _lightmapReads:Int = 0;
	private var _outlineRequested:Int = 0;
	private var _outlineDraws:Int = 0;
	private var _outlineTriangles:Int = 0;
	private var _probeChoices:Array<ProbeChoice3D> = [];
	private var _probeCursor:Int = 0;
	private var _probeCacheScene:Scene3D;
	private var _probeCacheVersion:Int = -1;
	private var _probeCacheCount:Int = -1;
	private var _probeCacheState:Int = 0;
	private var _activeScene:Scene3D;
	private var _lastAtlas:Texture3D;
	private var _layoutKeys:ObjectMap<{}, Array<LayoutBufferKey3D>> = new ObjectMap();
	private var _cached:Bool;
	private var _warning:String;
	private static inline var BASE:Int = 0;
	private static inline var LIT:Int = 1;
	private static inline var SHADOWED:Int = 2;
	private static inline var DEPTH:Int = 3;
	private static inline var CUSTOM_BIT:Int = 2048;
	private static inline var TOON_BIT:Int = 4096;
	private static inline var RIM_BIT:Int = 8192;
	private static inline var VERTEX_COLOR_BIT:Int = 16384;
	private static inline var UV1_BIT:Int = 32768;
	private static inline var LIGHTMAP_BIT:Int = 65536;
	private static inline var UV0_AUX_BIT:Int = 131072;
	private static inline var BILLBOARD_BIT:Int = 262144;
	private static inline var CARD_WIND_BIT:Int = 524288;
	private var _cardCamera:Camera3D;
	private var _billboards:Int = 0;
	private var _decals:Int = 0;
	private var _windInstances:Int = 0;
	private var _pass:Int = BASE;
	private var _withNormals:Bool = false;
	private var _vectors:Int;
	private var _slots:Int;
	private var _shadowError:String;
	private var _gpuDisabled:Bool = false;
	private var _lightDisabled:Bool = false;
	private var _multiAvailable:Bool;
	private var _multiBatches:Int;
	private var _current:MeshProgram3D;
	private var _jointLimit:Int;
	private var _gpuDraws:Int;
	private var _cpuDraws:Int;
	private var _queue:RenderQueue3D = new RenderQueue3D();
	private var _material:Material3D;
	private var _viewProjection:Matrix3D = new Matrix3D();
	private var _mvp:Matrix3D = new Matrix3D();
	private var _values:Float32Array = new Float32Array(16);
	private var _buffers:ObjectMap<{}, GeometryBuffer3D> = new ObjectMap();
	private var _residency:GpuResidency3D;
	private var _resident:Array<GeometryBuffer3D> = [];
	private var _bound:GeometryBuffer3D;
	private var _calls:Int;
	private var _indexedCalls:Int;
	private var _instancedCalls:Int;
	private var _hardwareCount:Int;
	private var _fallbackCount:Int;
	private var _bakedCount:Int;
	private var _instances:InstanceStreams3D;
	private var _hardware:Bool;
	private var _instanceWorld:Matrix3D = new Matrix3D();
	private var _uintIndices:Bool;
	private var _useIndices:Bool = true;
	private var _triangles:Int;
	private var _frame:Int = 0;

	public function new(renderer:OpenGLRenderer) {
		_gl = renderer.gl;
		_bridge = new OpenFLRenderBridge3D(renderer);
		var warning:String = null;
		if (!GlCompat3D.hasFunction(_gl, "getExtension")) warning = "WebGL 适配层缺少 getExtension，扩展能力按关闭处理";
		_probeFailed = false;
		var slots:Int = positiveParameter(_gl.MAX_TEXTURE_IMAGE_UNITS, 8);
		var vectors:Int = positiveParameter(_gl.MAX_VERTEX_UNIFORM_VECTORS, 128);
		var maxTexture:Int = positiveParameter(_gl.MAX_TEXTURE_SIZE, 1024);
		var maxCube:Int = positiveParameter(_gl.MAX_CUBE_MAP_TEXTURE_SIZE, 1024);
		var maxRenderbuffer:Int = positiveParameter(_gl.MAX_RENDERBUFFER_SIZE, 1024);
		var maxAttribs:Int = _bridge.attribLimit();
		var maxShadow:Int = Std.int(Math.min(4096, Math.min(maxTexture, maxRenderbuffer)));
		#if lime_webgl
		var uintIndices:Bool = GlCompat3D.hasFunction(_gl, "createVertexArray");
		if (!uintIndices) {
			uintIndices = GlCompat3D.extension(_gl, "OES_element_index_uint") != null;
			if (GlCompat3D.extensionFault) _probeFailed = true;
		}
		#else
		var version:String = "";
		try {
			version = Std.string(_gl.getParameter(_gl.VERSION));
		} catch (_:Dynamic) {}
		var uintIndices:Bool = version.indexOf("OpenGL ES 2") < 0 || GlCompat3D.extension(_gl, "GL_OES_element_index_uint") != null;
		#end
		var vao:Bool = _bridge.hasVao();
		var instancing:Bool = _bridge.canInstance();
		var multi:Bool = slots >= SkinBatch3D.MAX_SLOTS;
		#if hxmaker_3d_profile
		_gpuTimer = new GpuTimer3D(_gl);
		var timerCompiled:Bool = true;
		var timerSupported:Bool = _gpuTimer.supported;
		#else
		var timerCompiled:Bool = false;
		var timerSupported:Bool = false;
		#end
		if (_probeFailed || !_bridge.attribProbed() || _bridge.extensionFailed()) {
			var note:String = "部分 GL 能力查询异常，已按保守值回退";
			warning = warning == null ? note : warning + "；" + note;
		}
		_caps = new DeviceCapabilities3D(slots, vectors, maxTexture, maxCube, maxRenderbuffer, maxShadow, maxAttribs, vao, instancing,
			uintIndices, multi, timerCompiled, timerSupported, warning);
		_hardware = instancing;
		_textures = new TextureCache3D(_gl, maxTexture, maxCube);
		_vectors = vectors;
		_slots = slots;
		_uintIndices = uintIndices;
		_multiAvailable = multi;
	}

	/** 设备能力只在建立时探测一次，异常或非正值按保守值回退并记录探测失败。 */
	private function positiveParameter(parameter:Int, fallback:Int):Int {
		var value:Int = GlCompat3D.intParameter(_gl, parameter, 0);
		if (value <= 0) {
			_probeFailed = true;
			return fallback;
		}
		return value;
	}

	/** 清除天空错误状态及其对场景、天空对象与纹理的强引用。 */
	private function clearSkyError():Void {
		if (_skyError == null && _skyErrorVariant == -1 && _skyErrorMode == -1 && _skyErrorSky == null
			&& _skyErrorCube0 == null && _skyErrorCube1 == null && _skyErrorTex0 == null && _skyErrorTex1 == null) return;
		_skyError = null;
		_skyErrorVariant = -1;
		_skyErrorMode = -1;
		_skyErrorSky = null;
		_skyErrorCube0 = null;
		_skyErrorCube1 = null;
		_skyErrorTex0 = null;
		_skyErrorTex1 = null;
	}

	private function addSkyWarning(reason:String):Void {
		if (reason == null) return;
		if (_skyWarning == null) _skyWarning = reason;
		else if (_skyWarning.indexOf(reason) < 0) _skyWarning = _skyWarning + "；" + reason;
	}

	/** 主方向光是否可能产生云影：强度/颜色有效且太阳方向高于地平线，避免只检查天空太阳。 */
	private function mainSunReady():Bool {
		var env:Environment3D = _environment;
		if (env == null || env.sun == null) return false;
		var sun:hx.light.DirectionalLight3D = env.sun;
		if (!(sun.intensity > 0 && Math.isFinite(sun.intensity)) || sun.color == 0) return false;
		var d:Vector3D = sun.direction;
		if (d == null) return false;
		if (!(Math.isFinite(d.x) && Math.isFinite(d.y) && Math.isFinite(d.z))) return false;
		var len:Float = Math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z);
		if (!(len > 0.000001 && Math.isFinite(len))) return false;
		return (-d.y / len) > 0.02;
	}

	/** 队列中是否存在受光材质接收物（只按帧检查一次，不参与逐物件变体选择）。 */
	private function hasLitReceivers():Bool {
		for (mesh in _queue.opaque) if (mesh.material != null && mesh.material.lit) return true;
		for (mesh in _queue.transparent) if (mesh.material != null && mesh.material.lit) return true;
		return false;
	}


	private function noteNormal(reason:String):Void {
		if (reason == null) return;
		if (_frameNormalNote == null) _frameNormalNote = reason;
		else if (_frameNormalNote.indexOf(reason) < 0) _frameNormalNote += "；" + reason;
	}

	private function noteIbl(reason:String):Void {
		if (reason == null) return;
		if (_frameIblNote == null) _frameIblNote = reason;
		else if (_frameIblNote.indexOf(reason) < 0) _frameIblNote += "；" + reason;
	}

	private function noteExtension(kind:Int, reason:String):Void {
		if (reason == null) return;
		var current:String = switch (kind) {
			case 1: _frameCustomNote;
			case 2: _frameToonNote;
			case 3: _frameLightmapNote;
			case 4: _frameOutlineNote;
			default: _frameExtNote;
		};
		if (current == null) current = reason;
		else if (current.indexOf(reason) < 0) current += "；" + reason;
		switch (kind) {
			case 1: _frameCustomNote = current;
			case 2: _frameToonNote = current;
			case 3: _frameLightmapNote = current;
			case 4: _frameOutlineNote = current;
			default: _frameExtNote = current;
		}
	}

	private function cacheNormalFailure(reason:String):Void {
		if (_normalFailed) return;
		_normalFailed = true;
		_normalFailure = reason;
	}

	private function cacheIblFailure(reason:String):Void {
		if (_iblFailed) return;
		_iblFailed = true;
		_iblFailure = reason;
	}

	private function hasEnabledProbe(scene:Scene3D):Bool {
		if (scene == null) return false;
		for (probe in scene.reflectionProbes) if (probe != null && probe.enabled) return true;
		return false;
	}

	private function isProbeUsable(probe:ReflectionProbe3D):Bool {
		if (probe == null || !probe.enabled) return false;
		var ibl:EnvironmentIBL3D = probe.environment;
		if (ibl == null || ibl.atlas == null) return false;
		if (ibl.atlas.width > _caps.maxTextureSize || ibl.atlas.height > _caps.maxTextureSize || ibl.width > _caps.maxTextureSize) return false;
		if (_qualityMaxIbl > 0 && ibl.width > _qualityMaxIbl) return false;
		return true;
	}

	/** 显式材质绑定优先；其余按网格世界位置只命中所处探针，并缓存选择结果避免逐次遍历。 */
	private function selectProbe(scene:Scene3D, mesh:Mesh3D, material:Material3D, world:Matrix3D):ReflectionProbe3D {
		var explicit:ReflectionProbe3D = material.reflectionProbe;
		if (explicit != null) {
			if (isProbeUsable(explicit)) {
				var bounds:hx.geom.Bounds3D = mesh.updateBounds(world);
				if (explicit.contains(bounds.x, bounds.y, bounds.z)) return explicit;
				return null;
			}
			if (explicit.enabled) noteIbl("材质绑定的反射探针未烘焙或超过画质/纹理上限，已回退");
		}
		if (scene == null || scene.reflectionProbes.length == 0) return null;
		// 以提交顺序复用位置缓存，避免长期持有已从场景删除的网格。
		var wx:Float = world.rawData[12], wy:Float = world.rawData[13], wz:Float = world.rawData[14];
		if (mesh.instances != null || mesh.sourceCount > 1) {
			var box:hx.geom.Bounds3D = mesh.updateBounds(world);
			wx = box.x;
			wy = box.y;
			wz = box.z;
		}
		var entry:ProbeChoice3D = _probeCursor < _probeChoices.length ? _probeChoices[_probeCursor] : null;
		if (entry == null) {
			entry = new ProbeChoice3D();
			_probeChoices.push(entry);
		}
		_probeCursor++;
		if (entry.x == wx && entry.y == wy && entry.z == wz) return entry.probe;
		var selected:ReflectionProbe3D = null;
		var best:Float = 1.0001;
		for (probe in scene.reflectionProbes) {
			if (!isProbeUsable(probe)) continue;
			var qx:Float = Math.abs(wx - probe.center.x) / Math.max(0.001, probe.halfExtents.x);
			var qy:Float = Math.abs(wy - probe.center.y) / Math.max(0.001, probe.halfExtents.y);
			var qz:Float = Math.abs(wz - probe.center.z) / Math.max(0.001, probe.halfExtents.z);
			var q:Float = Math.max(qx, Math.max(qy, qz));
			if (q <= 1.0 && q < best) {
				best = q;
				selected = probe;
			}
		}
		entry.x = wx;
		entry.y = wy;
		entry.z = wz;
		entry.probe = selected;
		return selected;
	}

	private function recordIblAtlas(res:EnvironmentIBL3D, diffuse:Float, specular:Float):Void {
		if (res == null || res.atlas == null) return;
		if (res.width > _iblStatsWidth) _iblStatsWidth = res.width;
		if (res.atlas.height > _iblStatsHeight) _iblStatsHeight = res.atlas.height;
		// 同一帧全局与局部探针可能同时使用不同图集，按纹理对象去重累计预处理字节。
		if (_lastAtlas != res.atlas && _iblFrameAtlases.indexOf(res.atlas) < 0) {
			_iblFrameAtlases.push(res.atlas);
			_iblStatsBytes += res.atlasBytes;
		}
		_lastAtlas = res.atlas;
		if (res.samples > _iblStatsSamples) _iblStatsSamples = res.samples;
		if (diffuse > 0.0001) _iblDiffReads = 1;
		if (specular > 0.0001) _iblSpecReads = 2;
	}

	private function bufferKeyFor(target:{}, flags:Int):{} {
		var keys:Array<LayoutBufferKey3D> = _layoutKeys.get(target);
		if (keys == null) {
			keys = [];
			_layoutKeys.set(target, keys);
		}
		while (keys.length <= flags) keys.push(null);
		var key:LayoutBufferKey3D = keys[flags];
		if (key == null) {
			key = new LayoutBufferKey3D(target, flags);
			keys[flags] = key;
		}
		return key;
	}

	private function retainedBuffer(target:{}):GeometryBuffer3D {
		var buffer:GeometryBuffer3D = _buffers.get(target);
		if (buffer != null) return buffer;
		var keys:Array<LayoutBufferKey3D> = _layoutKeys.get(target);
		if (keys != null) for (i in 1...keys.length) {
			var key:LayoutBufferKey3D = keys[i];
			if (key != null && _buffers.exists(key)) return _buffers.get(key);
		}
		return null;
	}

	private function restoreOutlineState():Void {
		if (!_outlineFrontFaceSaved) return;
		_outlineFrontFaceSaved = false;
		try {
			_gl.disable(_gl.CULL_FACE);
			_gl.frontFace(_outlinePrevFrontFace);
			_gl.cullFace(_outlinePrevCullMode);
		} catch (_:Dynamic) {}
	}

	private function cacheCloudShadowFailure(reason:String):Void {
		if (_cloudShadowFailed) return;
		_cloudShadowFailed = true;
		_cloudShadowFailure = reason;
		_meshCloudShadowBit = 0;
	}

	/** 新视图复用同一套提交计数器，主画面的各项统计不包含副视图。 */
	private function resetMeshCounts():Void {
		_billboards = _decals = _windInstances = 0;
		_normalRequested = _normalDraws = 0;
		_iblExplicitRequested = false;
		_iblProbeDraws = _iblGlobalDraws = 0;
		_iblStatsWidth = _iblStatsHeight = _iblStatsSamples = 0;
		_iblStatsBytes = 0;
		_lastAtlas = null;
		_iblFrameAtlases.resize(0);
		_iblDiffReads = _iblSpecReads = 0;
		_customRequested = _customDraws = _toonDraws = _rimDraws = _vertexColorDraws = _uv1Draws = 0;
		_lightmapRequested = _lightmapDraws = _lightmapReads = 0;
		_outlineRequested = _outlineDraws = _outlineTriangles = 0;
		_instancedCalls = _hardwareCount = _fallbackCount = _bakedCount = 0;
		_indexedCalls = _calls = _triangles = _gpuDraws = _cpuDraws = _multiBatches = 0;
	}

	public function render(scene:Scene3D, camera:Camera3D, clockwise:Bool):Void {
		var width:Int = _bridge.width;
		var height:Int = _bridge.height;
		if (width <= 0 || height <= 0 || !_bridge.isMainTarget()) return;
		if (scene.stats.device != _caps) scene.stats.recordDevice(_caps);
		#if hxmaker_3d_profile
		if (_profile != scene.stats.profile) {
			if (_gpuTimer == null) _gpuTimer = new GpuTimer3D(_gl);
			else _gpuTimer.reset();
			_profile = scene.stats.profile;
		}
		_profile.begin(scene.stats.frames + 1, width, height);
		_profile.vao = _caps.vao;
		if (_instances != null) _instances.uploaded = 0;
		_textures.stateQueries = 0;
		_textures.uploadBytes = 0;
		_textures.binds = 0;
		var oldQuadBytes:Int = _screen == null ? 0 : _screen.bufferBytes();
		#end
		_drawWidth = width;
		_drawHeight = height;
		_clockwise = clockwise;
		camera.copyViewProjectionTo(_viewProjection, clockwise ? height / width : width / height, clockwise);
		_environment = scene.environment;
		_activeScene = scene;
		_cardCamera = camera;
		_warning = null;
		_probeCursor = 0;
		var probeState:Int = scene.probeVersion;
		for (probe in scene.reflectionProbes) {
			if (probe != null) probeState = (probeState * 31 + probe.version * 17 + probe.id * 3 + (probe.enabled ? 1 : 0) + (probe.environment == null ? 0 : probe.environment.version * 7)) | 0;
		}
		if (_probeCacheScene != scene || _probeCacheVersion != scene.probeVersion || _probeCacheCount != scene.reflectionProbes.length
			|| _probeCacheState != probeState) {
			_probeChoices.resize(0);
			_probeCacheScene = scene;
			_probeCacheVersion = scene.probeVersion;
			_probeCacheCount = scene.reflectionProbes.length;
			_probeCacheState = probeState;
		}
		// 每帧只在标量字段中解析一次画质上限，不修改环境、灯光或材质，也不创建临时对象。
		var quality:SceneQuality3D = scene.quality;
		var requested:String = quality == null ? "default" : quality.tier;
		var effectiveTier:QualityTier3D = quality == null ? HIGH : quality.tier == AUTO ? _caps.recommended : quality.tier;
		var allowShadows:Bool = quality == null ? true : quality.allowShadows;
		var allowBloom:Bool = quality == null ? true : quality.allowBloom;
		var maxShadow:Int = quality == null ? 0 : quality.maxShadowSize;
		var maxLocal:Int = quality == null ? -1 : quality.maxLocalLights;
		var allowNormal:Bool = quality == null ? true : quality.allowNormalMaps;
		var maxNormalSize:Int = quality == null ? 0 : quality.maxNormalTextureSize;
		var allowIbl:Bool = quality == null ? true : quality.allowIBL;
		var maxIblSize:Int = quality == null ? 0 : quality.maxIBLSize;
		var allowOutlines:Bool = quality == null ? true : quality.allowOutlines;
		if (quality != null && quality.tier == AUTO) {
			// 自动档先按设备推荐档限制，再叠加调用方在配置对象上的自定义上限。
			switch (_caps.recommended) {
				case LOW:
					allowShadows = false;
					allowBloom = false;
					maxLocal = 0;
					allowIbl = false;
					allowOutlines = false;
					if (maxNormalSize <= 0 || maxNormalSize > 256) maxNormalSize = 256;
				case MEDIUM:
					allowBloom = false;
					if (maxLocal < 0 || maxLocal > 1) maxLocal = 1;
					if (maxShadow <= 0 || maxShadow > 512) maxShadow = 512;
					if (maxNormalSize <= 0 || maxNormalSize > 1024) maxNormalSize = 1024;
					if (maxIblSize <= 0 || maxIblSize > 128) maxIblSize = 128;
				default:
			}
		}
		_effectiveTier = effectiveTier;
		_qualityAllowShadows = allowShadows;
		_qualityAllowBloom = allowBloom;
		_qualityMaxShadow = maxShadow;
		_qualityAllowNormal = allowNormal;
		_qualityMaxNormal = maxNormalSize;
		_qualityAllowIbl = allowIbl;
		_qualityAllowOutlines = allowOutlines;
		if (_qualityMaxIbl != maxIblSize) _probeChoices.resize(0);
		_qualityMaxIbl = maxIblSize;
		_skyWarning = null;
		_frameNormalNote = null;
		_frameIblNote = null;
		_frameGlobalIbl = null;
		_frameIblCapable = false;
		_frameCustomNote = _frameToonNote = _frameLightmapNote = _frameExtNote = _frameOutlineNote = null;
		resetMeshCounts();
		_meshCloudShadowBit = 0;
		_cloudShadowDraws = 0;
		if (_environment != null && _environment.skyEnabled) _skyPlan.resolve(_environment, _effectiveTier, _caps.maxTextureSize, _slots);
		else _skyPlan.clear();
		if (_skyError != null) {
			if (_environment == null || !_environment.skyEnabled || _skyErrorVariant != _skyPlan.variant || _skyErrorMode != _skyPlan.mode
				|| _skyErrorSky != _environment.sky || _skyErrorCube0 != _skyPlan.cube0 || _skyErrorCube1 != _skyPlan.cube1
				|| _skyErrorTex0 != _skyPlan.tex0 || _skyErrorTex1 != _skyPlan.tex1) clearSkyError();
		}
		if (_environment == null || !_environment.skyEnabled) {
			clearSkyError();
			if (_screen != null) _screen.clearSkyFailure();
		}
		if (_skyPlan.volumeMode == 0 || _skyError != null) {
			// GPU 贴图由 TextureCache 按驻留预算回收；CPU 像素在同一渲染器内只生成一次并复用。
			_volumeNoiseUploaded = false;
			if (_skyPlan.volumeMode == 0) _volumeNoiseFailed = false;
		} else if (_volumeNoise == null && !_volumeNoiseFailed) {
			try {
				_volumeNoise = VolumeNoise3D.create(_caps.maxTextureSize);
			} catch (_:Dynamic) {
				_volumeNoiseFailed = true;
			}
		}
		_shadowCalls = _skyCalls = _bloomCalls = _particleCalls = 0;
		if (scene.particles == null) {
			_particleError = null;
			if (_particles != null) _particles.dispose();
			_particles = null;
		}
		_cached = false;
		var lit:Bool = _environment != null && !_lightDisabled;
		if (lit != _withNormals || _useIndices != scene.useIndices) {
			// 切换布局时只保留一种交错格式，未开启光照的场景不增加法线带宽。
			for (entry in _resident) releaseGeometry(entry);
			_buffers.clear();
			_layoutKeys.clear();
			#if hxmaker_3d_profile
			_profile.releasedResources += _resident.length;
			_residentBytes = _indexBytes = 0;
			_residentVertices = 0;
			#end
			_resident.resize(0);
			_useIndices = scene.useIndices;
			_withNormals = lit;
		}
		_frameIblCapable = lit && _qualityAllowIbl && _slots >= 8 && !_iblFailed && !_lightDisabled;
		_iblRequested = _environment != null && ((_environment.ibl != null && _environment.iblEnabled) || hasEnabledProbe(scene));
		if (_environment != null && _environment.ibl != null && _environment.iblEnabled) {
			var iblRes:EnvironmentIBL3D = _environment.ibl;
			if (!_qualityAllowIbl) noteIbl("画质限制已关闭 IBL");
			else if (_slots < 8) noteIbl("纹理槽不足 8 个，已关闭 IBL");
			else if (_iblFailed) noteIbl(_iblFailure);
			else if (iblRes.atlas == null) noteIbl("环境 IBL 尚未烘焙，已回退原半球环境");
			else if (iblRes.atlas.width > _caps.maxTextureSize || iblRes.atlas.height > _caps.maxTextureSize || iblRes.width > _caps.maxTextureSize)
				noteIbl("IBL 图集超过设备纹理尺寸上限，已回退原半球环境");
			else if (_qualityMaxIbl > 0 && iblRes.width > _qualityMaxIbl) noteIbl("IBL 图集超过画质上限，已回退原半球环境");
			else _frameGlobalIbl = iblRes;
		}
		if (scene.reflectionProbes.length > 0 && _environment != null) {
			if (!_qualityAllowIbl) noteIbl("画质限制已关闭反射探针");
			else if (_slots < 8) noteIbl("纹理槽不足 8 个，反射探针已关闭");
			else if (_iblFailed) noteIbl(_iblFailure);
			else {
				var anyUsable:Bool = false;
				for (probe in scene.reflectionProbes) if (isProbeUsable(probe)) { anyUsable = true; break; }
				if (!anyUsable && hasEnabledProbe(scene)) noteIbl("反射探针尚未烘焙或超过画质/纹理上限，已回退原半球环境");
			}
		}
		_jointLimit = _gpuDisabled ? 0 : Std.int(Math.min(64, Math.max(0, (_vectors - (lit ? 28 : 8)) / 4)));
		var localLights:Int = 0;
		var shadowEffect:Bool = false;
		if (lit) {
			localLights = _environment.lights.length;
			if (localLights > Environment3D.MAX_LOCAL_LIGHTS) localLights = Environment3D.MAX_LOCAL_LIGHTS;
			if (maxLocal >= 0 && localLights > maxLocal) localLights = maxLocal;
			shadowEffect = _qualityAllowShadows && _environment.sun.shadows && _environment.sun.intensity > 0 && _environment.sun.shadowStrength > 0;
			if (_lighting == null) _lighting = new FrameLighting3D();
			_lighting.update(_environment, camera, _viewProjection, localLights, shadowEffect);
			if (_skyPlan.volumeMode != 0) {
				// 正交镜头直接传每像素世界高度，透视镜头传单位距离处的像素高度。
				var span:Float = camera.orthographicHeight > 0 ? -camera.orthographicHeight : 2 * Math.tan(camera.fieldOfView * Math.PI / 360);
				_skyPlan.volumePixelScale = span / (clockwise ? width : height);
			}
		}
		_effectiveLocalLights = localLights;
		if (!shadowEffect) {
			if (_shadow != null) {
				_shadow.dispose();
				_shadow = null;
			}
			_shadowError = null;
		} else if (_slots < 5) {
			if (_shadow != null) {
				_shadow.dispose();
				_shadow = null;
			}
			_warning = "纹理槽不足，已关闭阴影";
		} else if (_shadowError != null) _warning = _shadowError;
		else if (_shadow == null) _shadow = new SunShadow3D(_gl, _caps.maxShadowSize);
		var shadowSize:Int = 0;
		if (shadowEffect && _shadow != null) {
			shadowSize = _environment.sun.shadowResolution < 1 ? 1 : _environment.sun.shadowResolution;
			if (_qualityMaxShadow > 0 && shadowSize > _qualityMaxShadow) shadowSize = _qualityMaxShadow;
			if (shadowSize > _caps.maxShadowSize) shadowSize = _caps.maxShadowSize;
		}
		_shadowResolution = shadowSize;
		#if hxmaker_3d_profile
		var queueStart:Float = RenderProfile3D.now();
		#end
		_queue.collect(scene.root, _viewProjection, _shadow == null ? null : _lighting.lightVP, clockwise ? width : height, clockwise, lit);
		scene.stats.recordLod(_queue.lodMeshes, _queue.lodSavedTriangles);
		#if hxmaker_3d_profile
		_profile.queueMs = RenderProfile3D.now() - queueStart;
		_profile.worldUpdates = _queue.worldUpdates;
		_profile.visitedNodes = _queue.visitedNodes;
		_profile.spatialTests = _queue.spatialTests;
		_profile.spatialSkipped = _queue.spatialSkipped;
		_profile.spatialBuilds = _queue.spatialBuilds;
		_profile.spatialRefits = _queue.spatialRefits;
		#end
		if (_shadow != null && _queue.casters.length == 0 && _shadow.map != null) _shadow.dispose();
		if (!lit || _environment == null || !_environment.skyEnabled) {
			clearSkyError();
			if (_screen != null) _screen.clearSkyFailure();
		}
		var bloomEffect:Bool = lit && _qualityAllowBloom && _environment.bloomStrength > 0;
		if (!bloomEffect) {
			_bloomError = null;
			if (_screen != null && _screen.bytes > 0) _screen.releaseBloom();
		}
		var extraViews:Bool = scene.enabledViews > 0 || (scene.postProcess != null && scene.postProcess.active());
		if (extraViews && _views == null) _views = new ViewPipeline3D(this);
		if (!extraViews && _views != null) {
			_views.dispose();
			_views = null;
		}
		if ((extraViews || (lit && (_environment.skyEnabled || bloomEffect))) && _screen == null)
			_screen = new ScreenEffects3D(_gl, _bridge, _textures, _caps.maxTextureSize);
		_current = null;
		_bound = null;
		_material = null;
		_frame++;
		_viewStamp++;
		if (extraViews || _queue.opaque.length + _queue.transparent.length > 0 || (lit && _environment.skyEnabled)
			|| (scene.particles != null && scene.particles.count > 0)) submit(scene, camera);
		#if hxmaker_3d_profile
		var cacheStart:Float = RenderProfile3D.now();
		#end
		var bytes:Int = _shadow == null || _shadow.map == null ? 0 : _shadow.map.width * _shadow.map.height * 6;
		if (_screen != null) bytes += _screen.bytes;
		if (_views != null) bytes += _views.bytes;
		if (scene.gpuCache == null) retainCulled(scene, lit);
		#if !hxmaker_3d_profile
		if (scene.gpuCache != null) {
		#end
			if (_residency == null) _residency = new GpuResidency3D();
			_residency.begin(_frame, scene.gpuCache, scene.stats);
			for (item in _resident) _residency.track(item, item.key);
			if (_instances != null) _instances.track(_residency);
			_textures.track(_residency);
			var reserved:Float = bytes;
			if (_screen != null) reserved += _screen.bufferBytes();
			if (_particles != null) reserved += _particles.bufferBytes();
			#if hxmaker_3d_profile
			_profile.beforeCollectionBytes = reserved + _residentBytes + _indexBytes + _textures.residentBytes + (_instances == null ? 0 : _instances.bytes);
			#end
			_residency.finish(scene.stats, reserved);
		#if !hxmaker_3d_profile
		} else if (_residency != null) {
			_residency = null;
			scene.stats.recordResidency(0, 0, 0, 0, 0, 0);
		}
		#end
		if (_instances != null) _instances.collect(_frame);
		collectUnused();
		_textures.collect(_frame);
		scene.stats.record(_calls, _triangles, _resident.length, _bridge.depthBits, _queue.culledCount, _queue.transparent.length, _textures.count, _gpuDraws,
			_cpuDraws, _queue.visibleCount, _multiBatches, _indexedCalls, _instancedCalls, _hardwareCount, _fallbackCount, _bakedCount);
		if (_lightDisabled && _environment != null) _warning = "设备未能编译光照程序，已切回基础绘制";
		scene.stats.recordScenery(_billboards, _decals, _windInstances);
		if (_views != null) _views.record(scene.stats);
		scene.stats.recordEffects(_shadowCalls, _skyCalls, _bloomCalls, _cached, bytes, _warning ?? _skyError ?? _skyWarning ?? _bloomError ?? _particleError, _particleCalls, _outlineDraws);
		var cloudShadowActual:Bool = _skyCalls > 0 && _skyPlan.volumeMode != 0 && _cloudShadowDraws > 0;
		if (_skyCalls > 0 && _skyPlan.statsMode != null)
			scene.stats.recordSky(_skyPlan.statsMode, _skyPlan.blend, _skyPlan.clouds, _skyPlan.textureReads,
				_skyPlan.sunEnabled, _skyPlan.moonEnabled, _skyPlan.starsStats, _skyPlan.atmosphereStats, _skyWarning,
				_skyPlan.volumeStats, _skyPlan.volumeSteps, _skyPlan.volumeReads, cloudShadowActual, cloudShadowActual ? 1 : 0);
		else
			scene.stats.recordSky(null, 0, OFF, 0, false, false, null, null, _skyError ?? _skyWarning, "off", 0, 0, false, 0);
		var effectiveShadowSize:Int = _shadow == null || _shadow.map == null ? 0 : _shadow.map.width;
		var effectiveLocal:Int = _withNormals && lit && !_lightDisabled ? _effectiveLocalLights : 0;
		#if hxmaker_3d_profile
		var timerState:GpuTimerState3D = _caps.gpuTimerStateWith(_profile.gpuEnabled, _gpuTimer != null && _gpuTimer.supported);
		#else
		var timerState:GpuTimerState3D = _caps.gpuTimerStateWith(false, false);
		#end
		scene.stats.recordQuality(requested, _effectiveTier, effectiveShadowSize > 0, effectiveShadowSize, effectiveLocal, _bloomCalls > 0, timerState);
		if (_probeChoices.length > _probeCursor) _probeChoices.resize(_probeCursor);
		var iblMode:String = _iblProbeDraws > 0 && _iblGlobalDraws > 0 ? "mixed" : _iblProbeDraws > 0 ? "probe" : _iblGlobalDraws > 0 ? "global" : "off";
		scene.stats.recordMaterials(_normalRequested, _normalDraws, _normalDraws > 0 ? 1 : 0, _frameNormalNote, _iblRequested || _iblExplicitRequested, iblMode,
			_iblProbeDraws, _iblGlobalDraws, _iblStatsWidth, _iblStatsHeight, _iblStatsBytes, _iblStatsSamples,
			_iblDiffReads, _iblSpecReads, _frameIblNote);
		if (_failedLightmap != null && _failedLightmapFrame != _frame) {
			_failedLightmap = null;
			_lightmapFailure = null;
		}
		var extWarning:String = _frameExtNote;
		if (_frameToonNote != null) extWarning = extWarning == null ? _frameToonNote
			: extWarning.indexOf(_frameToonNote) < 0 ? extWarning + "；" + _frameToonNote : extWarning;
		scene.stats.recordExtensions(_customRequested, _customDraws, _frameCustomNote, _toonDraws, _rimDraws, _vertexColorDraws, _uv1Draws,
			_lightmapRequested, _lightmapDraws, _lightmapReads, _frameLightmapNote, _outlineRequested, _outlineDraws, _outlineTriangles, _frameOutlineNote, extWarning);
		#if hxmaker_3d_profile
		var quadBytes:Int = _screen == null ? 0 : _screen.bufferBytes();
		var streamBytes:Int = _particles == null ? 0 : _particles.bufferBytes();
		_profile.residencyMs = RenderProfile3D.now() - cacheStart;
		_profile.instanceBytes = _instances == null ? 0 : _instances.bytes;
		_profile.instanceUploadBytes = _instances == null ? 0 : _instances.uploaded;
		_profile.indexBytes = _indexBytes;
		_profile.residentVertices = _residentVertices;
		_profile.vertexBytes = _residentBytes + streamBytes + quadBytes;
		_profile.vertexUploadBytes += quadBytes - oldQuadBytes + (_particleCalls == 0 ? 0 : streamBytes);
		_profile.textureBytes = _textures.residentBytes;
		_profile.textureUploadBytes = _textures.uploadBytes;
		_profile.textureBinds = _textures.binds;
		_profile.particles = _particleCalls == 0 ? 0 : scene.particles.count;
		_profile.shadowSize = _shadow == null || _shadow.map == null ? 0 : _shadow.map.width;
		_profile.localLights = effectiveLocal;
		_profile.finish();
		#end
	}

	private function retainCulled(scene:Scene3D, lit:Bool):Void {
		// 保留已上传且仅因离开视锥而被剔除的缓冲，避免来回移动相机时反复上传。
		for (mesh in _queue.culled) {
			if (_instances != null && mesh.instances != null) _instances.retain(mesh.instances, _frame);
			var mat:Material3D = mesh.material;
			if (mat.texture != null) _textures.retain(mat.texture, _frame);
			if (lit && mat.lit && mat.lightmapTexture != null && mat.lightmapStrength > 0)
				_textures.retain(mat.lightmapTexture, _frame);
			if (lit && mat.hasSurfaceMaps()) {
				if (mat.metallicRoughnessTexture != null) _textures.retain(mat.metallicRoughnessTexture, _frame);
				if (mat.occlusionTexture != null) _textures.retain(mat.occlusionTexture, _frame);
				if (mat.emissiveTexture != null) _textures.retain(mat.emissiveTexture, _frame);
				if (mat.normalTexture != null) _textures.retain(mat.normalTexture, _frame);
			}
			var key:{} = mesh.drawGeometry;
			if (mesh.skinBinding != null && !canSkin(mesh.skinBinding)) key = mesh.skinBinding;
			var buffer:GeometryBuffer3D = retainedBuffer(key);
			if (buffer != null) buffer.keepFrame = _frame;
			if (mesh.skinBatch != null && mesh.batchIndex == 0 && scene.batchMode != OFF) {
				var cpu:Bool = !canSkin(mesh.skinBinding);
				retainBatch(mesh.skinBatch, cpu);
				for (section in mesh.skinBatch.sections) retainBatch(section, cpu);
			}
		}
	}

	private function retainBatch(batch:SkinBatch3D, cpu:Bool):Void {
		var key:{} = batch.layout;
		if (cpu) key = batch;
		var buffer:GeometryBuffer3D = retainedBuffer(key);
		if (buffer != null) buffer.keepFrame = _frame;
	}

	private function submit(scene:Scene3D, camera:Camera3D):Void {
		var mode:BatchMode3D = scene.batchMode;
		#if hxmaker_3d_profile
		var mark:Float = RenderProfile3D.now();
		#end
		_bridge.capture();
		try {
			#if hxmaker_3d_profile
			_gpuTimer.begin(_profile);
			#end
			_bridge.begin();
			var cloudShadowEligible:Bool = false;
			if (_screen != null && _withNormals && _environment != null && _environment.skyEnabled && _skyError == null && _skyPlan.volumeMode != 0) {
				var preflight:String = null;
				if (_volumeNoise == null) {
					preflight = _screen.failVolume(_skyPlan, "体积云噪声纹理不可用，已回退解析天空");
					if (preflight != null) addSkyWarning(preflight);
				} else {
					preflight = _screen.prepareSky(_skyPlan);
					if (preflight != null) addSkyWarning(preflight);
					if (_skyPlan.volumeMode != 0) {
						if (_skyPlan.volumeCloudShadow) {
							var shadowCandidate:Bool = false;
							if (!_cloudShadowFailed && _skyPlan.sunY > 0.02) {
								var hasReceivers:Bool = _withNormals && hasLitReceivers();
								var mainReady:Bool = mainSunReady();
								shadowCandidate = hasReceivers && mainReady;
							}
							var shadowBound:Bool = false;
							if (shadowCandidate) {
								try {
									_textures.bind(_volumeNoise, _frame, 5);
									_volumeNoiseUploaded = true;
									shadowBound = true;
								} catch (error:Dynamic) {
									var shadowReason:String = "云影纹理绑定失败，已关闭云影：" + Std.string(error);
									cacheCloudShadowFailure(shadowReason);
									addSkyWarning(shadowReason);
									try {
										_textures.bind(_volumeNoise, _frame, 0);
										_volumeNoiseUploaded = true;
									} catch (error2:Dynamic) {
										preflight = _screen.failVolume(_skyPlan, "体积云纹理上传失败，已回退解析天空：" + Std.string(error2));
										if (preflight != null) addSkyWarning(preflight);
									}
								}
							} else if (!_volumeNoiseUploaded) {
								try {
									_textures.bind(_volumeNoise, _frame, 0);
									_volumeNoiseUploaded = true;
								} catch (error:Dynamic) {
									preflight = _screen.failVolume(_skyPlan, "体积云纹理上传失败，已回退解析天空：" + Std.string(error));
									if (preflight != null) addSkyWarning(preflight);
								}
							}
							if (_skyPlan.volumeMode != 0 && shadowCandidate && shadowBound && !_cloudShadowFailed) {
								cloudShadowEligible = true;
								var a:Float32Array = _lighting.cloudShadowA;
								var b:Float32Array = _lighting.cloudShadowB;
								a[0] = _skyPlan.volumeBaseHeight;
								a[1] = _skyPlan.volumeThickness;
								a[2] = 1.0 / Math.max(_skyPlan.volumeWorldScale, 0.001);
								a[3] = _skyPlan.volumeCoverage;
								b[0] = _skyPlan.volumeDensity;
								b[1] = _skyPlan.volumeOffsetX;
								b[2] = _skyPlan.volumeOffsetY;
								b[3] = _skyPlan.volumeCloudShadowStrength;
							}
							if (_cloudShadowFailed && _skyWarning == null) _skyWarning = _cloudShadowFailure;
							else if (_cloudShadowFailed) addSkyWarning(_cloudShadowFailure);
						} else if (!_volumeNoiseUploaded) {
							try {
								_textures.bind(_volumeNoise, _frame, 0);
								_volumeNoiseUploaded = true;
							} catch (error:Dynamic) {
								preflight = _screen.failVolume(_skyPlan, "体积云纹理上传失败，已回退解析天空：" + Std.string(error));
								if (preflight != null) addSkyWarning(preflight);
							}
						}
					}
				}
			}
			_meshCloudShadowBit = cloudShadowEligible ? 1024 : 0;
			#if hxmaker_3d_profile
			_profile.stateMs = RenderProfile3D.now() - mark;
			mark = RenderProfile3D.now();
			#end
			_pass = _withNormals ? LIT : BASE;
			var shadowMask:Int = _meshCloudShadowBit;
			if (_shadow != null && _queue.casters.length > 0 && (_queue.opaque.length + _queue.transparent.length > 0 || scene.enabledViews > 0)) {
				try {
					if (_shadow.prepare(_queue.casters, _lighting, _shadowResolution, _bridge, _textures)) {
						_pass = DEPTH;
						_meshCloudShadowBit = 0;
						drawOpaque(mode, _queue.casters);
						_meshCloudShadowBit = shadowMask;
					} else _cached = true;
					_shadow.finish(_bridge, _textures);
					_pass = SHADOWED;
				} catch (reason:Dynamic) {
					_meshCloudShadowBit = shadowMask;
					_bridge.mainTarget();
					_shadow.dispose();
					_shadow = null;
					_shadowError = _warning = "阴影已停用：" + Std.string(reason);
					_pass = LIT;
				}
				_current = null;
				_bound = null;
				_material = null;
			}
			#if hxmaker_3d_profile
			if (_shadow != null) _profile.shadowMs = RenderProfile3D.now() - mark;
			mark = RenderProfile3D.now();
			#end
			if (_views != null) {
				_views.prepare(scene, _clockwise);
				#if hxmaker_3d_profile
				_profile.viewMs = RenderProfile3D.now() - mark;
				mark = RenderProfile3D.now();
				#end
			}
			drawOpaque(mode, _queue.opaque);
			#if hxmaker_3d_profile
			_profile.mainMs = RenderProfile3D.now() - mark;
			mark = RenderProfile3D.now();
			#end
			if (_withNormals && _environment.skyEnabled && _skyError == null) {
				try {
					var fallback:String = _screen.sky(_environment, _lighting, _frame, _skyPlan, _volumeNoise);
					addSkyWarning(fallback != null ? fallback : _skyPlan.warning);
					_skyCalls = 1;
				} catch (error:Dynamic) {
					_bridge.sky(false);
					var failedVariant:Int = _skyPlan.variant;
					var failedMode:Int = _skyPlan.mode;
					var failedCube0:CubeTexture3D = _skyPlan.cube0;
					var failedCube1:CubeTexture3D = _skyPlan.cube1;
					var failedTex0:Texture3D = _skyPlan.tex0;
					var failedTex1:Texture3D = _skyPlan.tex1;
					var failedSky:Sky3D = _environment.sky;
					if (_screen != null) _screen.clearSkyFailure();
					clearSkyError();
					_skyError = "天空已停用：" + Std.string(error);
					_skyErrorVariant = failedVariant;
					_skyErrorMode = failedMode;
					_skyErrorSky = failedSky;
					_skyErrorCube0 = failedCube0;
					_skyErrorCube1 = failedCube1;
					_skyErrorTex0 = failedTex0;
					_skyErrorTex1 = failedTex1;
					_skyWarning = null;
				}
				_current = null;
				_bound = null;
			}
			if (_meshCloudShadowBit != 0 && (_skyPlan.volumeMode == 0 || _cloudShadowFailed)) _meshCloudShadowBit = 0;
			#if hxmaker_3d_profile
			if (_skyCalls != 0) _profile.effectsMs = RenderProfile3D.now() - mark;
			mark = RenderProfile3D.now();
			#end
			if (_queue.transparent.length > 0) {
				_bridge.beginTransparent();
				for (mesh in _queue.transparent) {
					if (mesh.material.outline && mesh.material.outlineWidth > 0) {
						_outlineRequested++;
						noteExtension(4, "透明/混合队列不支持描边");
					}
					drawMesh(mesh, null, 0, 0, false);
				}
			}
			#if hxmaker_3d_profile
			if (_queue.transparent.length > 0) _profile.mainMs += RenderProfile3D.now() - mark;
			mark = RenderProfile3D.now();
			#end
			if (scene.particles != null && scene.particles.count > 0 && _particleError == null) {
				try {
					if (_particles == null) _particles = new ParticlePass3D(_gl);
					_particles.draw(scene.particles, camera, _viewProjection, _bridge);
					_particleCalls = 1;
				} catch (error:Dynamic) {
					_particleError = "粒子已停用：" + Std.string(error);
				}
			}
			#if hxmaker_3d_profile
			if (_particleCalls > 0) _profile.effectsMs += RenderProfile3D.now() - mark;
			#end
			if (_views != null && _views.hasPost()) {
				#if hxmaker_3d_profile
				mark = RenderProfile3D.now();
				#end
				_views.resolve(scene, camera);
				#if hxmaker_3d_profile
				_profile.postMs = RenderProfile3D.now() - mark;
				#end
			}
			if (_withNormals && _qualityAllowBloom && _environment.bloomStrength > 0 && _bloomError == null) {
				#if hxmaker_3d_profile
				mark = RenderProfile3D.now();
				#end
				try {
					_screen.bloom(_environment);
					_bloomCalls = 3;
				} catch (error:Dynamic) {
					_bridge.mainTarget();
					_screen.releaseBloom();
					_bloomError = "泛光已停用：" + Std.string(error);
				}
				#if hxmaker_3d_profile
				_profile.effectsMs += RenderProfile3D.now() - mark;
				#end
			}
			if (_views != null && _views.hasOverlay) {
				#if hxmaker_3d_profile
				mark = RenderProfile3D.now();
				#end
				_views.overlay();
				#if hxmaker_3d_profile
				_profile.postMs += RenderProfile3D.now() - mark;
				#end
			}
		} catch (error:Dynamic) {
			#if hxmaker_3d_profile
			_gpuTimer.end();
			#end
			if (_views != null) _views.restore();
			restoreOutlineState();
			_textures.restore();
			_bridge.restore();
			throw error;
		}
		#if hxmaker_3d_profile
		mark = RenderProfile3D.now();
		_gpuTimer.end();
		#end
		if (_views != null) _views.restore();
		restoreOutlineState();
		_textures.restore();
		_bridge.restore();
		#if hxmaker_3d_profile
		_profile.stateMs += RenderProfile3D.now() - mark;
		_profile.stateQueries = _bridge.queries() + _textures.stateQueries;
		#end
	}

	/** 副相机沿用本帧的投影阴影与蒙皮数据，单独更新视锥、视线和透明顺序。 */
	private function drawView(scene:Scene3D, view:CameraView3D, target:EffectTarget3D, queue:RenderQueue3D,
			vp:Matrix3D, lights:FrameLighting3D):Void {
		var camera:Camera3D = view.camera;
		camera.copyViewProjectionTo(vp, target.width / target.height);
		var root:hx.display3d.Node3D = view.root ?? scene.root;
		if (root.parent != null) root.copyWorldTo(_mvp);
		queue.collect(root, vp, null, target.height, false, _withNormals, true);
		if (_withNormals) {
			lights.update(_environment, camera, vp, _effectiveLocalLights, false);
			if (_pass == SHADOWED) {
				lights.params[27] = _lighting.params[27];
				for (i in 0...16) lights.lightValues[i] = _lighting.lightValues[i];
			}
			if (_meshCloudShadowBit != 0) {
				for (i in 0...4) {
					lights.cloudShadowA[i] = _lighting.cloudShadowA[i];
					lights.cloudShadowB[i] = _lighting.cloudShadowB[i];
				}
			}
		}
		var mainCamera:Camera3D = _cardCamera;
		_cardCamera = camera;
		var mainVP:Matrix3D = _viewProjection;
		var mainLights:FrameLighting3D = _lighting;
		var pixelScale:Float = _skyPlan.volumePixelScale;
		_viewProjection = vp;
		_lighting = lights;
		_drawWidth = target.width;
		_drawHeight = target.height;
		_viewStamp++;
		_textures.writing = view.target;
		var failure:Dynamic = null;
		try {
			drawOpaque(scene.batchMode, queue.opaque);
			if (view.sky && _withNormals && _environment.skyEnabled && _skyError == null) {
				if (_skyPlan.volumeMode != 0) {
					var span:Float = camera.orthographicHeight > 0 ? -camera.orthographicHeight : 2 * Math.tan(camera.fieldOfView * Math.PI / 360);
					_skyPlan.volumePixelScale = span / target.height;
				}
				_screen.sky(_environment, lights, _frame, _skyPlan, _volumeNoise);
				_current = null;
				_bound = null;
				_views.draws++;
			}
			if (queue.transparent.length > 0) {
				_bridge.beginTransparent();
				for (mesh in queue.transparent) drawMesh(mesh, null, 0, 0, false);
			}
		} catch (error:Dynamic) {
			failure = error;
		}
		_cloudShadowDraws = 0;
		_views.draws += _calls + _outlineDraws;
		_views.triangles += _triangles + _outlineTriangles;
		resetMeshCounts();
		_viewStamp++;
		_textures.writing = null;
		_viewProjection = mainVP;
		_cardCamera = mainCamera;
		_lighting = mainLights;
		_skyPlan.volumePixelScale = pixelScale;
		_drawWidth = _bridge.width;
		_drawHeight = _bridge.height;
		_current = null;
		_bound = null;
		_material = null;
		_bridge.mainTarget();
		_bridge.resumeOpaque();
		if (failure != null) throw failure;
	}

	private static inline function extensionVariant(base:Int, custom:Bool, toon:Bool, rim:Bool, vertexColor:Bool, uv1:Bool, lightmap:Bool, uv0Aux:Bool):Int {
		var v:Int = base;
		if (custom) v |= CUSTOM_BIT;
		if (toon) v |= TOON_BIT;
		if (rim) v |= RIM_BIT;
		if (vertexColor) v |= VERTEX_COLOR_BIT;
		if (uv1) v |= UV1_BIT;
		if (lightmap) v |= LIGHTMAP_BIT;
		if (uv0Aux) v |= UV0_AUX_BIT;
		return v;
	}

	private inline function canSkin(binding:SkinBinding3D):Bool {
		return binding.skin.gpuEnabled && binding.skin.matrices.length <= _jointLimit;
	}

	/** 先完成原始节点裁剪，再决定是否能使用整批顶点。透明队列不经过这里。 */
	private function drawOpaque(mode:BatchMode3D, queue:Array<Mesh3D>):Void {
		var i:Int = 0;
		while (i < queue.length) {
			var mesh:Mesh3D = queue[i];
			var batch:SkinBatch3D = mesh.skinBatch;
			if (mode == OFF || batch == null) {
				drawMesh(mesh);
				i++;
				continue;
			}
			var first:Int = mesh.batchIndex;
			var count:Int = batch.runLength(queue, i, first);
			if (count == 0) {
				drawMesh(mesh);
				i++;
				continue;
			}
			var packed:Bool = batch.sections.length == 0 || (mode == MULTI_TEXTURE && _multiAvailable && batch.supportsMultiTexture(_withNormals));
			if (count == batch.parts.length) {
				if (packed) drawMesh(mesh, batch);
				else drawSections(batch);
			} else if (packed && canSkin(mesh.skinBinding) && _buffers.exists(batch.layout)) {
				// 已上传的静态蒙皮缓冲可直接跳过离屏部件，避免反复进出视锥时来回上传。
				drawMesh(mesh, batch, first, count);
			} else {
				for (part in 0...count) drawMesh(queue[i + part]);
			}
			i += count;
		}
	}

	private function drawSections(batch:SkinBatch3D):Void {
		for (section in batch.sections)
			drawMesh(section.parts[0], section.parts.length == 1 ? null : section);
	}

	private function drawMesh(mesh:Mesh3D, batch:SkinBatch3D = null, first:Int = 0, length:Int = 0, outlineAllowed:Bool = true):Void {
		var geometry:Geometry3D = mesh.drawGeometry;
		var binding:SkinBinding3D = mesh.skinBinding;
		var gpu:Bool = binding != null && canSkin(binding);
		var depth:Bool = _pass == DEPTH;
		var lit:Bool = _pass == LIT || _pass == SHADOWED;
		var material:Material3D = mesh.material;
		var world:Matrix3D = mesh.updateWorld();
		var partCount:Int = length > 0 ? length : batch == null ? 1 : batch.parts.length;
		if (lit && material.reflectionProbe != null) {
			_iblExplicitRequested = true;
			if (_iblFailed) noteIbl(_iblFailure);
			else if (!_qualityAllowIbl) noteIbl("画质限制已关闭材质探针");
			else if (_slots < 8) noteIbl("纹理槽不足，已关闭材质探针");
		}
		// 投影沿用主通道的顶点布局和 CPU 蒙皮缓冲，仅主通道上传、采样法线纹理。
		var tangentStream:Bool = false;
		if ((lit || depth) && material.lit && material.normalTexture != null && material.normalScale != 0) {
			var normalTexture:Texture3D = material.normalTexture;
			if (lit) _normalRequested += partCount;
			if (geometry.uvs == null) noteNormal("缺少 UV，已使用几何法线");
			else if (!_qualityAllowNormal) noteNormal("画质限制已关闭法线贴图");
			else if (_slots < 7) noteNormal("纹理槽不足 7 个，已回退几何法线");
			else if (mesh.instances != null && _hardware && _caps.maxVertexAttribs < 8) noteNormal("顶点属性不足，实例组使用几何法线");
			else if (_normalFailed) noteNormal(_normalFailure);
			else if (normalTexture.width > _caps.maxTextureSize || normalTexture.height > _caps.maxTextureSize)
				noteNormal("法线贴图超过设备纹理尺寸上限，已回退几何法线");
			else if (_qualityMaxNormal > 0 && (normalTexture.width > _qualityMaxNormal || normalTexture.height > _qualityMaxNormal))
				noteNormal("法线贴图超过画质尺寸上限，已回退几何法线");
			else tangentStream = true;
		}
		var normalMap:Bool = lit && tangentStream;
		if (normalMap) {
			try {
				_textures.bind(material.normalTexture, _frame, 6);
			} catch (error:Dynamic) {
				cacheNormalFailure("法线贴图上传失败，已使用几何法线。" + Std.string(error));
				noteNormal(_normalFailure);
				normalMap = tangentStream = false;
			}
		}
		var maps:Bool = lit && geometry.uvs != null && (material.metallicRoughnessTexture != null || material.occlusionTexture != null
			|| material.emissiveTexture != null || (normalMap && material.normalTexture != null));
		var local:Bool = lit && _effectiveLocalLights > 0;
		var textured:Bool = (material.texture != null || maps) && geometry.uvs != null && (!depth || material.alphaCutoff >= 0);
		var multi:Bool = batch != null && batch.sections.length > 0;
		var probe:ReflectionProbe3D = null;
		var globalIbl:EnvironmentIBL3D = _frameGlobalIbl;
		var useIbl:Bool = false;
		if (lit && material.lit && _frameIblCapable && !_iblFailed && (globalIbl != null || material.reflectionProbe != null
			|| (_activeScene != null && _activeScene.reflectionProbes.length > 0))) {
			if (material.reflectionProbe != null || _activeScene.reflectionProbes.length > 0)
				probe = selectProbe(_activeScene, mesh, material, world);
			if (probe != null && (probe.diffuseIntensity <= 0 && probe.specularIntensity <= 0)) probe = null;
			if (probe != null || globalIbl != null) {
				var diffuse:Float = probe != null ? probe.diffuseIntensity : (_environment.iblDiffuseIntensity);
				var specular:Float = probe != null ? probe.specularIntensity : (_environment.iblSpecularIntensity);
				if ((diffuse > 0.0001 && Math.isFinite(diffuse)) || (specular > 0.0001 && Math.isFinite(specular))) useIbl = true;
			}
		}
		var iblRes:EnvironmentIBL3D = useIbl ? (probe == null ? globalIbl : probe.environment) : null;
		if (useIbl) {
			try {
				_textures.bind(iblRes.atlas, _frame, 7);
			} catch (error:Dynamic) {
				cacheIblFailure("IBL 图集上传失败，已回退半球环境。" + Std.string(error));
				noteIbl(_iblFailure);
				useIbl = false;
			}
		}
		var instanced:Bool = mesh.instances != null && _hardware;
		var shader:MaterialShader3D = material.shader;
		var customRequestedHere:Bool = lit && material.lit && shader != null;
		var customOn:Bool = customRequestedHere;
		var toonOn:Bool = lit && material.lit && material.toon;
		var rimOn:Bool = lit && material.lit && material.rim && Math.isFinite(material.rimStrength) && material.rimStrength > 0;
		var colorStream:Bool = material.useVertexColor && material.lit && geometry.colors != null && (lit || depth);
		var vertexColorOn:Bool = lit && colorStream;
		if (lit && material.lit && material.useVertexColor && geometry.colors == null) noteExtension(5, "缺少顶点色，已跳过顶点色");
		var lightmapRequested:Bool = lit && material.lit && material.lightmapTexture != null && Math.isFinite(material.lightmapStrength) && material.lightmapStrength > 0;
		var lightmapOn:Bool = lightmapRequested;
		var lmUV1:Bool = material.lightmapUV == 1;
		var uv1Requested:Bool = (lightmapRequested || (depth && material.lit && material.lightmapTexture != null && material.lightmapStrength > 0)) && lmUV1 && geometry.uvs1 != null;
		var uv1On:Bool = false;
		var lightmapSlot:Int = -1;
		if (lightmapOn && (material.lightmapTexture.width > _caps.maxTextureSize || material.lightmapTexture.height > _caps.maxTextureSize)) {
			lightmapOn = false;
			noteExtension(3, "光照贴图超过设备尺寸上限");
		}
		if (lightmapOn && _failedLightmap == material.lightmapTexture) {
			_failedLightmapFrame = _frame;
			lightmapOn = false;
			noteExtension(3, _lightmapFailure);
		}
		if (lightmapOn) {
			if (lmUV1) {
				if (geometry.uvs1 == null) {
					if (geometry.uvs != null) {
						noteExtension(3, "缺少 TEXCOORD_1，Lightmap 已回退 UV0");
						lmUV1 = false;
					} else {
						noteExtension(3, "缺少 UV，已关闭 Lightmap");
						lightmapOn = false;
					}
				}
			} else if (geometry.uvs == null) {
				noteExtension(3, "缺少 UV，已关闭 Lightmap");
				lightmapOn = false;
			}
			if (lightmapOn) {
				if (_slots >= 9) lightmapSlot = 8;
				else if (_slots >= 5 && _shadow == null) lightmapSlot = 4;
				else if (_slots >= 6 && _meshCloudShadowBit == 0) lightmapSlot = 5;
				else if (_slots >= 7 && !normalMap) lightmapSlot = 6;
				else if (_slots >= 8 && !useIbl) lightmapSlot = 7;
				if (lightmapSlot < 0) {
					noteExtension(3, "纹理槽不足，已关闭 Lightmap");
					lightmapOn = false;
				} else {
					try {
						_textures.bind(material.lightmapTexture, _frame, lightmapSlot);
					} catch (error:Dynamic) {
						_failedLightmap = material.lightmapTexture;
						_failedLightmapFrame = _frame;
						_lightmapFailure = "光照贴图上传失败，已回退环境漫射。" + Std.string(error);
						noteExtension(3, _lightmapFailure);
						lightmapOn = false;
						lightmapSlot = -1;
					}
				}
			}
			uv1On = lightmapOn && lmUV1 && geometry.uvs1 != null;
		}
		var uv0Aux:Bool = lit && !textured && geometry.uvs != null && (customOn || (lightmapOn && !lmUV1));
		// 属性用尽时仅当前实例组逐个提交，不能永久关掉其他组的硬件实例化。
		if (instanced && lit && (uv1On || vertexColorOn || uv0Aux)) {
			var required:Int = 6 + ((textured || uv0Aux) ? 1 : 0) + (normalMap ? 1 : 0) + (uv1On ? 1 : 0) + (vertexColorOn ? 1 : 0);
			if (required > _caps.maxVertexAttribs) {
				instanced = false;
				noteExtension(5, "顶点属性不足，当前实例组按实例绘制");
			}
		}
		var baseVariant:Int = multi && !depth ? (gpu ? 5 : 4) : (textured ? 1 : 0) + (gpu ? 2 : 0);
		if (instanced) baseVariant += 128;
		baseVariant += _pass * 8 + (local ? 32 : 0) + (maps ? 64 : 0) + _meshCloudShadowBit + (normalMap ? 256 : 0) + (useIbl ? 512 : 0);
		var windStrength:Float = 0;
		if (mesh.billboard != null && !depth) {
			baseVariant |= BILLBOARD_BIT;
			var wind:hx.effect3d.Wind3D = _activeScene.wind;
			if (wind != null && wind.strength > 0 && mesh.billboard.windResponse > 0) {
				windStrength = Math.min(0.5, wind.strength * mesh.billboard.windResponse);
				baseVariant |= CARD_WIND_BIT;
			}
		}
		var variant:Int = 0;
		// 旧材质命中原程序缓存后直接提交，不访问扩展失败表。
		var program:MeshProgram3D = !(customOn || toonOn || rimOn || vertexColorOn || lightmapOn) ? _programs.get(baseVariant) : null;
		var customMap:Map<Int, MeshProgram3D> = null;
		var attempts:Int = 0;
		while (program == null) {
			if (++attempts > 24) throw "三维着色程序变体回退次数过多";
			variant = extensionVariant(baseVariant, customOn, toonOn, rimOn, vertexColorOn, uv1On, lightmapOn, uv0Aux);
			if (customOn && shader != null) {
				var failures:Map<Int, String> = _customFailures.get(shader.id);
				if (failures != null && failures.exists(variant)) {
					noteExtension(1, failures.get(variant));
					customOn = false;
					uv0Aux = lit && !textured && geometry.uvs != null && (lightmapOn && !lmUV1);
					continue;
				}
			}
			var skip:Null<Int> = variant < CUSTOM_BIT ? null : _featureSkips.get(variant);
			if (skip != null) {
				noteExtension(skip == LIGHTMAP_BIT ? 3 : skip == TOON_BIT ? 2 : 5, _featureWarnings.get(variant));
				if (skip == CARD_WIND_BIT || skip == BILLBOARD_BIT) {
					baseVariant &= ~skip;
					windStrength = 0;
				} else if (skip == TOON_BIT) toonOn = false;
				else if (skip == RIM_BIT) rimOn = false;
				else if (skip == LIGHTMAP_BIT) {
					lightmapOn = false;
					lightmapSlot = -1;
				} else if (skip == VERTEX_COLOR_BIT) vertexColorOn = false;
				uv1On = lightmapOn && lmUV1 && geometry.uvs1 != null;
				uv0Aux = lit && !textured && geometry.uvs != null && (customOn || (lightmapOn && !lmUV1));
				continue;
			}
			if (customOn && shader != null) {
				customMap = _customPrograms.get(shader.id);
				if (customMap != null) program = customMap.get(variant);
			} else program = _programs.get(variant);
			if (program != null) break;
			try {
				program = new MeshProgram3D(_gl, textured, gpu ? _jointLimit : 0, multi && !depth, _pass, local, maps, instanced,
					_meshCloudShadowBit != 0, normalMap, useIbl, uv0Aux, uv1On, vertexColorOn, customOn ? shader : null, toonOn, rimOn, lightmapOn,
					(baseVariant & BILLBOARD_BIT) != 0, windStrength > 0);
				if (customOn && shader != null) {
					if (customMap == null) {
						customMap = [];
						_customPrograms.set(shader.id, customMap);
					}
					customMap.set(variant, program);
				} else _programs.set(variant, program);
				break;
			} catch (error:Dynamic) {
				var skipBit:Int = 0;
				var kind:Int = 5;
				var reason:String = null;
				if (windStrength > 0) {
					skipBit = CARD_WIND_BIT;
					reason = "风动着色程序不可用，面片保持静止。" + Std.string(error);
				} else if ((baseVariant & BILLBOARD_BIT) != 0) {
					skipBit = BILLBOARD_BIT;
					reason = "朝向着色程序不可用，回退普通面片。" + Std.string(error);
				} else if (customOn) {
					skipBit = CUSTOM_BIT;
					kind = 1;
					reason = "自定义材质着色器不可用，已回退标准 PBR：" + Std.string(error);
					if (shader != null) {
						var failures:Map<Int, String> = _customFailures.get(shader.id);
						if (failures == null) {
							failures = [];
							_customFailures.set(shader.id, failures);
						}
						failures.set(variant, reason);
					}
				} else if (toonOn) {
					skipBit = TOON_BIT;
					kind = 2;
					reason = "Toon 着色器不可用，已回退标准 PBR：" + Std.string(error);
				} else if (rimOn) {
					skipBit = RIM_BIT;
					kind = 5;
					reason = "边缘光着色器不可用，已跳过边缘光：" + Std.string(error);
				} else if (lightmapOn) {
					skipBit = LIGHTMAP_BIT;
					kind = 3;
					reason = "Lightmap 着色器不可用，已回退环境漫射：" + Std.string(error);
				} else if (vertexColorOn) {
					skipBit = VERTEX_COLOR_BIT;
					kind = 5;
					reason = "顶点色着色器不可用，已跳过顶点色：" + Std.string(error);
				}
				if (skipBit != 0) {
					noteExtension(kind, reason);
					if (skipBit != CUSTOM_BIT) {
						_featureSkips.set(variant, skipBit);
						_featureWarnings.set(variant, reason);
					}
					if (skipBit == CARD_WIND_BIT || skipBit == BILLBOARD_BIT) {
						baseVariant &= ~skipBit;
						windStrength = 0;
					} else if (skipBit == CUSTOM_BIT) customOn = false;
					else if (skipBit == TOON_BIT) toonOn = false;
					else if (skipBit == RIM_BIT) rimOn = false;
					else if (skipBit == LIGHTMAP_BIT) {
						lightmapOn = false;
						lightmapSlot = -1;
					} else if (skipBit == VERTEX_COLOR_BIT) vertexColorOn = false;
					uv1On = lightmapOn && lmUV1 && geometry.uvs1 != null;
					uv0Aux = lit && !textured && geometry.uvs != null && (customOn || (lightmapOn && !lmUV1));
					continue;
				}
				// 6.3 新功能已全部回退；继续原有 6.2 法线/IBL/云影与 GPU 蒙皮回退链。
				if (normalMap || useIbl || _meshCloudShadowBit != 0) {
					if (useIbl) {
						cacheIblFailure("IBL 着色器不可用，已回退半球环境。" + Std.string(error));
						noteIbl(_iblFailure);
					} else if (normalMap) {
						cacheNormalFailure("法线着色器不可用，已回退几何法线。" + Std.string(error));
						noteNormal(_normalFailure);
					} else {
						cacheCloudShadowFailure("云影着色器不可用，已关闭云影。" + Std.string(error));
						addSkyWarning(_cloudShadowFailure);
					}
					if (normalMap) _normalRequested -= partCount;
					drawMesh(mesh, batch, first, length, outlineAllowed);
					return;
				}
				if (instanced) {
					trace("[hxmaker] 硬件实例着色器不可用，改为逐实例提交：" + error);
					_hardware = false;
					drawMesh(mesh, batch, first, length, outlineAllowed);
					return;
				}
				if (depth) throw error;
				if (multi && length == 0) {
					trace("[hxmaker] 多纹理程序不可用，改用同材质合批：" + error);
					_multiAvailable = false;
					drawSections(batch);
					return;
				}
				if (lit && !gpu) {
					_lightDisabled = true;
					_pass = BASE;
					_meshCloudShadowBit = 0;
					trace("[hxmaker] 光照程序不可用：" + error);
					drawMesh(mesh, batch, first, length, outlineAllowed);
					return;
				}
				if (!gpu) throw error;
				trace("[hxmaker] 骨骼着色器不可用，回退 CPU 蒙皮：" + error);
				_gpuDisabled = true;
				_jointLimit = 0;
				if (length == 0) drawMesh(mesh, batch, 0, 0, outlineAllowed);
				else for (i in first...(first + length)) drawMesh(batch.parts[i], null, 0, 0, outlineAllowed);
				return;
			}
		}
		var uv0Stream:Bool = textured || uv0Aux;
		var attrIndex:Int = 1;
		if (uv0Stream) attrIndex++;
		var jointsAttr:Int = -1;
		if (gpu) {
			jointsAttr = attrIndex;
			attrIndex += 2;
		}
		var normalAttr:Int = 0;
		if (lit) {
			normalAttr = attrIndex;
			attrIndex++;
			if (normalMap) attrIndex++;
		}
		if (lit && vertexColorOn) attrIndex++;
		if (lit && uv1On) attrIndex++;
		var attributes:Int = attrIndex;
		if (attributes > _caps.maxVertexAttribs) throw "三维顶点布局超过设备属性上限";
		if (_current != program) {
			#if hxmaker_3d_profile
			_profile.programBinds++;
			#end
			program.bind(_lighting, _viewStamp);
			_current = program;
			_bound = null;
			_material = null;
			_bridge.layout(attributes, instanced);
		}
		if (program.billboard) {
			_cardCamera.copyWorldTo(_mvp);
			program.faceCamera(_mvp.rawData, mesh.billboard.upright, _activeScene.wind, windStrength);
		}
		var cpu:Bool = binding != null && !gpu;
		var baseKey:{} = geometry;
		if (batch != null) baseKey = batch.layout;
		if (gpu) {
			program.skin(binding.skin);
			if (!depth) _gpuDraws += partCount;
		} else if (binding != null) {
			baseKey = binding;
			if (batch != null) baseKey = batch;
			if (!depth) _cpuDraws += partCount;
		}
		var layoutFlags:Int = (tangentStream ? 1 : 0) | (colorStream ? 2 : 0) | (uv1Requested ? 4 : 0);
		var key:{} = layoutFlags == 0 ? baseKey : bufferKeyFor(baseKey, layoutFlags);
		var buffer:GeometryBuffer3D = _buffers.get(key);
		if (buffer == null) buffer = upload(key, mesh, batch, cpu, multi, tangentStream, colorStream, uv1Requested);
		else if (_bound != buffer) _gl.bindBuffer(_gl.ARRAY_BUFFER, buffer.handle);
		if (_bound != buffer) {
			_bound = buffer;
			buffer.lastFrame = _frame;
			if (buffer.elements != null) _gl.bindBuffer(_gl.ELEMENT_ARRAY_BUFFER, buffer.elements);
			var stride:Int = buffer.stride * 4;
			var pointerIndex:Int = 1;
			_gl.vertexAttribPointer(0, 4, _gl.FLOAT, false, stride, 0);
			if (uv0Stream) {
				_gl.vertexAttribPointer(pointerIndex++, multi ? 3 : 2, _gl.FLOAT, false, stride, 16);
			}
			if (gpu) {
				_gl.vertexAttribPointer(pointerIndex++, 4, _gl.FLOAT, false, stride, buffer.weightsOffset * 4);
				_gl.vertexAttribPointer(pointerIndex++, 4, _gl.FLOAT, false, stride, (buffer.weightsOffset + 4) * 4);
			}
			if (lit) {
				_gl.vertexAttribPointer(pointerIndex++, 3, _gl.FLOAT, false, stride, buffer.normalOffset * 4);
				if (normalMap) _gl.vertexAttribPointer(pointerIndex++, 4, _gl.FLOAT, false, stride, buffer.tangentOffset * 4);
			}
			if (lit && vertexColorOn) _gl.vertexAttribPointer(pointerIndex++, 4, _gl.FLOAT, false, stride, buffer.colorOffset * 4);
			if (lit && uv1On) _gl.vertexAttribPointer(pointerIndex++, 2, _gl.FLOAT, false, stride, buffer.uv1Offset * 4);
		}
		if (cpu && buffer.version != binding.skin.version) {
			var dst:Int = 0;
			var normalOffset:Int = buffer.normalOffset;
			var tangentOffset:Int = buffer.tangentOffset;
			for (part in 0...partCount) {
				var member:Mesh3D = batch == null ? mesh : batch.parts[part];
				var vertices:Array<Float> = member.skinBinding.vertices();
				var normals:Array<Float> = _withNormals ? member.skinBinding.normals() : null;
				var tangents:Array<Float> = tangentStream ? member.skinBinding.tangents() : null;
				var n:Int = buffer.expanded ? member.drawGeometry.elementCount : member.drawGeometry.vertexCount;
				for (i in 0...n) {
					var id:Int = buffer.expanded ? member.drawGeometry.indexAt(i) : i;
					var src:Int = id * 4;
					for (j in 0...3) buffer.dynamicData[dst + j] = vertices[src + j];
					if (_withNormals) for (j in 0...3) buffer.dynamicData[dst + normalOffset + j] = normals[id * 3 + j];
					if (tangents != null) for (j in 0...4) buffer.dynamicData[dst + tangentOffset + j] = tangents[id * 4 + j];
					dst += buffer.stride;
				}
			}
			#if hxmaker_3d_profile
			_profile.vertexUploadBytes += buffer.dynamicData.length * 4.0;
			#end
			_gl.bufferSubData(_gl.ARRAY_BUFFER, 0, buffer.dynamicData);
			buffer.version = binding.skin.version;
		}
		var projection:Matrix3D = depth ? _lighting.lightVP : _viewProjection;
		var start:Int = length > 0 ? batch.layout.offsets[first] : 0;
		var count:Int = length > 0 ? batch.layout.offsets[first + length] - start : buffer.count;
		var copies:Int = mesh.instances == null ? 1 : mesh.instances.count;
		var calls:Int = 1;
		if (multi && !depth) {
			program.materials(batch.materials);
			for (slot in 0...batch.materials.length) _textures.bind(batch.materials[slot].texture, _frame, slot);
			_multiBatches++;
		} else if (_material != material) {
			_material = material;
			program.material(material, _textures, _frame, lightmapSlot);
			if (textured && material.texture != null) _textures.bind(material.texture, _frame);
		}
		if (useIbl) {
			program.ibl(iblRes, _frame, probe == null ? _environment.iblDiffuseIntensity : probe.diffuseIntensity,
				probe == null ? _environment.iblSpecularIntensity : probe.specularIntensity,
				probe == null ? _environment.iblRotationY : probe.rotationY, probe);
		}
		if (outlineAllowed && !depth && material.outline) {
			drawOutline(mesh, buffer, start, count, partCount, normalAttr, jointsAttr, gpu, world, projection, material, program, lit);
		}
		if (instanced) {
			if (_instances == null) _instances = new InstanceStreams3D(_gl);
			_instances.bind(mesh.instances, attributes, _frame);
			setMatrices(program, world, projection);
			try {
				_bridge.drawInstances(count, buffer.indexSize, copies);
			} catch (error:Dynamic) {
				trace("[hxmaker] 硬件实例绘制不可用，改为逐实例提交：" + error);
				_hardware = false;
				drawMesh(mesh, batch, first, length, outlineAllowed);
				return;
			}
			if (!depth) {
				_instancedCalls++;
				_hardwareCount += copies;
			}
		} else if (mesh.instances != null) {
			for (id in 0...copies) {
				mesh.instances.getTransformAt(id, _instanceWorld);
				_instanceWorld.append(world);
				setMatrices(program, _instanceWorld, projection);
				program.instanceColor(material, mesh.instances.values, id * 16 + 12);
				drawRange(buffer, start, count);
			}
			_material = null;
			calls = copies;
			if (!depth) _fallbackCount += copies;
		} else {
			setMatrices(program, world, projection);
			drawRange(buffer, start, count);
			if (!depth && mesh.sourceCount > 1) _bakedCount++;
		}
		if (depth) {
			#if hxmaker_3d_profile
			_profile.shadowTriangles += Std.int(count / 3) * copies;
			#end
			_shadowCalls += calls;
			return;
		}
		if (program.billboard) {
			_billboards += copies;
			if (windStrength > 0) _windInstances += copies;
		} else if (mesh.decal) _decals += copies;
		if (normalMap) _normalDraws += partCount;
		if (useIbl && iblRes != null) {
			if (probe != null) _iblProbeDraws += partCount;
			else _iblGlobalDraws += partCount;
			var diffuse:Float = probe != null ? probe.diffuseIntensity : _environment.iblDiffuseIntensity;
			var specular:Float = probe != null ? probe.specularIntensity : _environment.iblSpecularIntensity;
			recordIblAtlas(iblRes, diffuse, specular);
		}
		if (customRequestedHere) _customRequested += partCount;
		if (lightmapRequested) _lightmapRequested += partCount;
		if (customOn) _customDraws += partCount;
		if (toonOn) _toonDraws += partCount;
		if (rimOn) _rimDraws += partCount;
		if (vertexColorOn) _vertexColorDraws += partCount;
		if (uv1On) _uv1Draws += partCount;
		if (lightmapOn) {
			_lightmapDraws += partCount;
			_lightmapReads = 1;
		}
		if (_meshCloudShadowBit != 0) _cloudShadowDraws = 1;
		if (buffer.elements != null) _indexedCalls += calls;
		_calls += calls;
		_triangles += Std.int(count / 3) * copies;
	}

	/** 描边仅在主不透明通道按可见网格额外提交；失败或组合不支持时只跳过描边。 */
	private function drawOutline(mesh:Mesh3D, buffer:GeometryBuffer3D, start:Int, count:Int, partCount:Int, normalAttr:Int, jointsAttr:Int,
			gpu:Bool, world:Matrix3D, projection:Matrix3D, material:Material3D, mainProgram:MeshProgram3D, lit:Bool):Void {
		if (!(material.outlineWidth > 0) || !Math.isFinite(material.outlineWidth)) return;
		_outlineRequested += partCount;
		if (!_qualityAllowOutlines) {
			noteExtension(4, "画质限制已关闭描边");
			return;
		}
		if (!lit || !_withNormals || !material.lit) {
			noteExtension(4, "无光照布局不支持描边");
			return;
		}
		if (material.alpha != 1 || material.blendTextureAlpha || material.alphaCutoff >= 0) {
			noteExtension(4, "透明或裁剪材质不支持描边");
			return;
		}
		if (mesh.instances != null) {
			noteExtension(4, "实例组不支持描边");
			return;
		}
		if (_outlineFailed) {
			noteExtension(4, _outlineFailure);
			return;
		}
		var outlineKey:Int = normalAttr | ((gpu ? jointsAttr + 1 : 0) << 8) | ((gpu ? _jointLimit : 0) << 16);
		var program:OutlineProgram3D = _outlinePrograms.get(outlineKey);
		if (program == null) {
			try {
				program = new OutlineProgram3D(_gl, normalAttr, gpu ? _jointLimit : 0, gpu ? jointsAttr : -1);
				_outlinePrograms.set(outlineKey, program);
			} catch (error:Dynamic) {
				_outlineFailed = true;
				_outlineFailure = "描边着色器不可用，已跳过描边：" + Std.string(error);
				noteExtension(4, _outlineFailure);
				return;
			}
		}
		var m:Array<Float> = world.rawData;
		var det:Float = m[0] * (m[5] * m[10] - m[9] * m[6]) - m[4] * (m[1] * m[10] - m[9] * m[2]) + m[8] * (m[1] * m[6] - m[5] * m[2]);
		_mvp.copyRawDataFrom(world.rawData);
		_mvp.append(projection);
		for (i in 0...16) _values[i] = _mvp.rawData[i];
		try {
			if (!_outlineFrontFaceSaved) {
				_outlinePrevFrontFace = _gl.getParameter(_gl.FRONT_FACE);
				_outlinePrevCullMode = _gl.getParameter(_gl.CULL_FACE_MODE);
				#if hxmaker_3d_profile
				_bridge.stateQueries += 2;
				#end
				_outlineFrontFaceSaved = true;
			}
			program.bind();
			program.matrices(_values, world.rawData, projection.rawData, _viewStamp);
			if (gpu) program.skin(mesh.skinBinding.skin);
			program.style(Math.max(0.05, Math.min(8, material.outlineWidth)), 2.0 / _drawWidth, 2.0 / _drawHeight, material.outlineColor);
			_gl.enable(_gl.CULL_FACE);
			_gl.cullFace(_gl.FRONT);
			_gl.frontFace(det < 0 ? _gl.CW : _gl.CCW);
			drawRange(buffer, start, count);
			_gl.disable(_gl.CULL_FACE);
			mainProgram.activate();
			#if hxmaker_3d_profile
			_profile.programBinds += 2;
			#end
			_outlineDraws++;
			_outlineTriangles += Std.int(count / 3);
		} catch (error:Dynamic) {
			_gl.disable(_gl.CULL_FACE);
			mainProgram.activate();
			_outlineFailed = true;
			_outlineFailure = "描边绘制失败，已跳过描边：" + Std.string(error);
			noteExtension(4, _outlineFailure);
		}
	}

	private inline function drawRange(buffer:GeometryBuffer3D, start:Int, count:Int):Void {
		if (buffer.elements != null)
			_gl.drawElements(_gl.TRIANGLES, count, buffer.indexSize == 2 ? _gl.UNSIGNED_SHORT : _gl.UNSIGNED_INT, start * buffer.indexSize);
		else _gl.drawArrays(_gl.TRIANGLES, start, count);
	}

	private inline function setMatrices(program:MeshProgram3D, world:Matrix3D, projection:Matrix3D):Void {
		if (program.billboard) {
			for (i in 0...16) _values[i] = projection.rawData[i];
		} else {
			_mvp.copyRawDataFrom(world.rawData);
			_mvp.append(projection);
			for (i in 0...16) _values[i] = _mvp.rawData[i];
		}
		program.matrix(_values, world.rawData);
	}

	/** 首次上传时按布局直接写入最终交错缓冲，不创建合并后的场景对象或网格副本。 */
	private function upload(key:{}, mesh:Mesh3D, batch:SkinBatch3D, cpu:Bool, multi:Bool, tangent:Bool, colorStream:Bool, uv1Stream:Bool):GeometryBuffer3D {
		var geometry:Geometry3D = mesh.drawGeometry;
		var hasUv0:Bool = geometry.uvs != null;
		var uv0Floats:Int = hasUv0 ? (multi ? 3 : 2) : 0;
		var weightsFloats:Int = (cpu || geometry.influences == null) ? 0 : 8;
		var uv1Floats:Int = uv1Stream ? 2 : 0;
		var colorFloats:Int = colorStream ? 4 : 0;
		var weightsOffset:Int = 4 + uv0Floats;
		var uv1Offset:Int = weightsOffset + weightsFloats;
		var colorOffset:Int = uv1Offset + uv1Floats;
		var normalOffset:Int = colorOffset + colorFloats;
		var tangentOffset:Int = normalOffset + (_withNormals ? 3 : 0);
		var stride:Int = tangentOffset + (tangent ? 4 : 0);
		var count:Int = batch == null ? geometry.elementCount : batch.layout.elementCount;
		var unique:Int = batch == null ? geometry.vertexCount : batch.layout.vertexCount;
		var hasIndices:Bool = batch == null ? geometry.indexed : batch.layout.indexed;
		// 0xffff 保留给图元重启。缺少 32 位索引支持时在上传阶段按原顺序展开。
		var indexed:Bool = hasIndices && _useIndices && (unique <= 65535 || _uintIndices);
		var expanded:Bool = hasIndices && !indexed;
		var indexSize:Int = !indexed ? 0 : unique <= 65535 ? 2 : 4;
		var shortIndices:UInt16Array = indexSize == 2 ? new UInt16Array(count) : null;
		var longIndices:UInt32Array = indexSize == 4 ? new UInt32Array(count) : null;
		var base:Int = 0, cursor:Int = 0;
		var vertexCount:Int = expanded ? count : unique;
		var values:Float32Array = new Float32Array(vertexCount * stride);
		var offset:Int = 0;
		var partCount:Int = batch == null ? 1 : batch.parts.length;
		for (part in 0...partCount) {
			var member:Mesh3D = batch == null ? mesh : batch.parts[part];
			var source:Geometry3D = member.drawGeometry;
			var uv:Array<Float> = source.uvs;
			var uv1:Array<Float> = uv1Stream ? source.uvs1 : null;
			var colors:Array<Float> = colorStream ? source.colors : null;
			var weights:Array<Float> = cpu ? null : source.influences;
			var vertices:Array<Float> = cpu ? member.skinBinding.vertices() : source.getVertexData();
			var normals:Array<Float> = _withNormals ? (cpu ? member.skinBinding.normals() : source.normals()) : null;
			var tangents:Array<Float> = tangent ? (cpu ? member.skinBinding.tangents() : source.ensureTangents()) : null;
			var slot:Int = multi ? batch.layout.slots[part] : 0;
			if (indexed) {
				for (j in 0...source.elementCount) {
					var localId:Int = base + source.indexAt(j);
					if (indexSize == 2) shortIndices[cursor++] = localId;
					else longIndices[cursor++] = localId;
				}
				base += source.vertexCount;
			}
			var n:Int = expanded ? source.elementCount : source.vertexCount;
			for (v in 0...n) {
				var i:Int = expanded ? source.indexAt(v) : v;
				for (j in 0...4) values[offset++] = vertices[i * 4 + j];
				if (uv != null) {
					values[offset++] = uv[i * 2];
					values[offset++] = uv[i * 2 + 1];
					if (multi) values[offset++] = slot;
				}
				if (weights != null) for (j in 0...8) values[offset++] = weights[i * 8 + j];
				if (uv1Stream) {
					if (uv1 != null) for (j in 0...2) values[offset++] = uv1[i * 2 + j];
					else for (_ in 0...2) values[offset++] = 0.0;
				}
				if (colorStream) {
					if (colors != null) for (j in 0...4) values[offset++] = colors[i * 4 + j];
					else for (j in 0...4) values[offset++] = j == 3 ? 1.0 : 0.0;
				}
				if (_withNormals) for (j in 0...3) values[offset++] = normals[i * 3 + j];
				if (tangent) {
					if (tangents != null) for (j in 0...4) values[offset++] = tangents[i * 4 + j];
					else for (_ in 0...4) values[offset++] = 0;
				}
			}
		}
		var handle:GLBuffer = _gl.createBuffer();
		if (handle == null) throw "无法创建三维顶点缓冲";
		var buffer:GeometryBuffer3D = {
			key: key, handle: handle, lastFrame: _frame, stride: stride, count: count,
			createdFrame: _frame, keepFrame: -1, byteSize: values.length * 4.0 + count * 1.0 * indexSize,
			elements: null, indexSize: indexSize, vertexCount: vertexCount, expanded: expanded,
			dynamicData: cpu ? values : null, version: cpu ? mesh.skinBinding.skin.version : -1,
			uv1Offset: uv1Offset, weightsOffset: weightsOffset, colorOffset: colorOffset,
			normalOffset: normalOffset, tangentOffset: tangentOffset
		};
		_resident.push(buffer);
		_buffers.set(key, buffer);
		_gl.bindBuffer(_gl.ARRAY_BUFFER, handle);
		#if hxmaker_3d_profile
		_residentVertices += vertexCount;
		_indexBytes += count * indexSize;
		_profile.indexUploadBytes += count * indexSize;
		_profile.vertexUploadBytes += values.length * 4.0;
		_residentBytes += values.length * 4.0;
		#end
		_gl.bufferData(_gl.ARRAY_BUFFER, values, cpu ? _gl.DYNAMIC_DRAW : _gl.STATIC_DRAW);
		if (indexed) {
			buffer.elements = _gl.createBuffer();
			if (buffer.elements == null) throw "无法创建三维索引缓冲";
			_gl.bindBuffer(_gl.ELEMENT_ARRAY_BUFFER, buffer.elements);
			if (indexSize == 2) _gl.bufferData(_gl.ELEMENT_ARRAY_BUFFER, shortIndices, _gl.STATIC_DRAW);
			else _gl.bufferData(_gl.ELEMENT_ARRAY_BUFFER, longIndices, _gl.STATIC_DRAW);
		}
		return buffer;
	}

	private inline function releaseGeometry(buffer:GeometryBuffer3D):Void {
		if (buffer.key is LayoutBufferKey3D) {
			var layoutKey:LayoutBufferKey3D = cast buffer.key;
			var keys:Array<LayoutBufferKey3D> = _layoutKeys.get(layoutKey.target);
			if (keys != null) {
				if (layoutKey.flags < keys.length) keys[layoutKey.flags] = null;
				var any:Bool = false;
				for (i in 1...keys.length) if (keys[i] != null) { any = true; break; }
				if (!any) _layoutKeys.remove(layoutKey.target);
			}
		}
		if (buffer.elements != null) _gl.deleteBuffer(buffer.elements);
		_gl.deleteBuffer(buffer.handle);
	}

	/** 共享网格按最后可见帧回收。倒序交换删除，不在每帧创建迭代器。 */
	private function collectUnused():Void {
		var i:Int = _resident.length;
		while (i > 0) {
			var buffer:GeometryBuffer3D = _resident[--i];
			if (buffer.lastFrame == _frame || buffer.keepFrame == _frame) continue;
			#if hxmaker_3d_profile
			_residentBytes -= buffer.vertexCount * buffer.stride * 4.0;
			_residentVertices -= buffer.vertexCount;
			_indexBytes -= buffer.count * buffer.indexSize;
			#end
			releaseGeometry(buffer);
			_buffers.remove(buffer.key);
			var last:GeometryBuffer3D = _resident.pop();
			if (i < _resident.length) _resident[i] = last;
		}
	}

	#if lime_webgl
	public inline function contextLost():Void _bridge.contextLost();
	#end

	public function dispose():Void {
		clearSkyError();
		if (_screen != null) _screen.clearSkyFailure();
		_volumeNoise = null;
		_volumeNoiseUploaded = false;
		_volumeNoiseFailed = false;
		_cloudShadowFailed = false;
		_cloudShadowFailure = null;
		_meshCloudShadowBit = 0;
		_cloudShadowDraws = 0;
		_normalFailed = false;
		_normalFailure = null;
		_iblFailed = false;
		_iblFailure = null;
		_outlineFailed = false;
		_outlineFailure = null;
		_failedLightmap = null;
		_lightmapFailure = null;
		restoreOutlineState();
		_customFailures.clear();
		_featureSkips.clear();
		_featureWarnings.clear();
		_probeChoices.resize(0);
		_layoutKeys.clear();
		_probeCacheScene = null;
		_probeCacheVersion = -1;
		_probeCacheCount = -1;
		_probeCacheState = 0;
		if (!GlCompat3D.isContextLost(_gl)) {
			#if hxmaker_3d_profile
			if (_gpuTimer != null) _gpuTimer.dispose();
			#end
			if (_instances != null) _instances.collect(-1);
			_bridge.dispose();
			if (_particles != null) _particles.dispose();
			if (_views != null) _views.dispose();
			if (_screen != null) _screen.dispose();
			if (_shadow != null) _shadow.dispose();
			for (buffer in _resident) releaseGeometry(buffer);
			_textures.collect(-1);
			for (program in _programs) if (program != null) program.dispose();
			for (group in _customPrograms) if (group != null) for (program in group) if (program != null) program.dispose();
			for (program in _outlinePrograms) if (program != null) program.dispose();
		}
		_current = null;
		_programs.clear();
		_customPrograms.clear();
		_outlinePrograms.clear();
		_bound = null;
		_resident.resize(0);
		_buffers.clear();
	}
}

private typedef GeometryBuffer3D = {
	> GpuResidency3D.Resident3D,
	var key:{};
	var stride:Int;
	var count:Int;
	var dynamicData:Float32Array;
	var version:Int;
	var handle:GLBuffer;
	var elements:GLBuffer;
	var indexSize:Int;
	var vertexCount:Int;
	var expanded:Bool;
	var uv1Offset:Int;
	var weightsOffset:Int;
	var colorOffset:Int;
	var normalOffset:Int;
	var tangentOffset:Int;
}

private class ProbeChoice3D {
	public var x:Float = Math.NaN;
	public var y:Float = 0;
	public var z:Float = 0;
	public var probe:ReflectionProbe3D;
	public function new() {}
}

private class LayoutBufferKey3D {
	public var target:{};
	public var flags:Int;
	public function new(target:{}, flags:Int) {
		this.target = target;
		this.flags = flags;
	}
}
