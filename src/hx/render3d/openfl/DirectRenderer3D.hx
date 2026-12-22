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
import hx.render3d.RenderQueue3D;
import hx.render3d.BatchMode3D;
import hx.render3d.SkinBatch3D;
import hx.render3d.DeviceCapabilities3D;
import hx.render3d.GpuTimerState3D;
import hx.render3d.QualityTier3D;
import hx.render3d.SceneQuality3D;
import hx.light.CloudQuality3D;
import hx.light.Sky3D;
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
	private var _cached:Bool;
	private var _warning:String;
	private static inline var BASE:Int = 0;
	private static inline var LIT:Int = 1;
	private static inline var SHADOWED:Int = 2;
	private static inline var DEPTH:Int = 3;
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

	private function cacheCloudShadowFailure(reason:String):Void {
		if (_cloudShadowFailed) return;
		_cloudShadowFailed = true;
		_cloudShadowFailure = reason;
		_meshCloudShadowBit = 0;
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
		camera.copyViewProjectionTo(_viewProjection, clockwise ? height / width : width / height, clockwise);
		_environment = scene.environment;
		_warning = null;
		// 每帧只在标量字段中解析一次画质上限，不修改环境、灯光或材质，也不创建临时对象。
		var quality:SceneQuality3D = scene.quality;
		var requested:String = quality == null ? "default" : quality.tier;
		var effectiveTier:QualityTier3D = quality == null ? HIGH : quality.tier == AUTO ? _caps.recommended : quality.tier;
		var allowShadows:Bool = quality == null ? true : quality.allowShadows;
		var allowBloom:Bool = quality == null ? true : quality.allowBloom;
		var maxShadow:Int = quality == null ? 0 : quality.maxShadowSize;
		var maxLocal:Int = quality == null ? -1 : quality.maxLocalLights;
		if (quality != null && quality.tier == AUTO) {
			// 自动档先按设备推荐档限制，再叠加调用方在配置对象上的自定义上限。
			switch (_caps.recommended) {
				case LOW:
					allowShadows = false;
					allowBloom = false;
					maxLocal = 0;
				case MEDIUM:
					allowBloom = false;
					if (maxLocal < 0 || maxLocal > 1) maxLocal = 1;
					if (maxShadow <= 0 || maxShadow > 512) maxShadow = 512;
				default:
			}
		}
		_effectiveTier = effectiveTier;
		_qualityAllowShadows = allowShadows;
		_qualityAllowBloom = allowBloom;
		_qualityMaxShadow = maxShadow;
		_skyWarning = null;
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
			#if hxmaker_3d_profile
			_profile.releasedResources += _resident.length;
			_residentBytes = _indexBytes = 0;
			_residentVertices = 0;
			#end
			_resident.resize(0);
			_useIndices = scene.useIndices;
			_withNormals = lit;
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
		_queue.collect(scene.root, _viewProjection, _shadow == null ? null : _lighting.lightVP, clockwise ? width : height, clockwise);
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
		if (lit && (_environment.skyEnabled || bloomEffect) && _screen == null)
			_screen = new ScreenEffects3D(_gl, _bridge, _textures, _caps.maxTextureSize);
		_instancedCalls = _hardwareCount = _fallbackCount = _bakedCount = 0;
		_indexedCalls = _calls = _triangles = _gpuDraws = _cpuDraws = _multiBatches = 0;
		_current = null;
		_bound = null;
		_material = null;
		_frame++;
		if (_queue.opaque.length + _queue.transparent.length > 0 || (lit && _environment.skyEnabled)
			|| (scene.particles != null && scene.particles.count > 0)) submit(scene, camera);
		#if hxmaker_3d_profile
		var cacheStart:Float = RenderProfile3D.now();
		#end
		var bytes:Int = _shadow == null || _shadow.map == null ? 0 : _shadow.map.width * _shadow.map.height * 6;
		if (_screen != null) bytes += _screen.bytes;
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
		scene.stats.recordEffects(_shadowCalls, _skyCalls, _bloomCalls, _cached, bytes, _warning ?? _skyError ?? _skyWarning ?? _bloomError ?? _particleError, _particleCalls);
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
			if (lit && mat.hasSurfaceMaps()) {
				if (mat.metallicRoughnessTexture != null) _textures.retain(mat.metallicRoughnessTexture, _frame);
				if (mat.occlusionTexture != null) _textures.retain(mat.occlusionTexture, _frame);
				if (mat.emissiveTexture != null) _textures.retain(mat.emissiveTexture, _frame);
			}
			var key:{} = mesh.drawGeometry;
			if (mesh.skinBinding != null && !canSkin(mesh.skinBinding)) key = mesh.skinBinding;
			var buffer:GeometryBuffer3D = _buffers.get(key);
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
		var buffer:GeometryBuffer3D = _buffers.get(key);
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
			if (_shadow != null && _queue.casters.length > 0 && _queue.opaque.length + _queue.transparent.length > 0) {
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
				for (mesh in _queue.transparent) drawMesh(mesh);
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
			if (_withNormals && _qualityAllowBloom && _environment.bloomStrength > 0 && _bloomError == null) {
				try {
					_screen.bloom(_environment);
					_bloomCalls = 3;
				} catch (error:Dynamic) {
					_bridge.mainTarget();
					_screen.releaseBloom();
					_bloomError = "泛光已停用：" + Std.string(error);
				}
			}
			#if hxmaker_3d_profile
			if (_particleCalls + _bloomCalls > 0) _profile.effectsMs += RenderProfile3D.now() - mark;
			#end
		} catch (error:Dynamic) {
			#if hxmaker_3d_profile
			_gpuTimer.end();
			#end
			_textures.restore();
			_bridge.restore();
			throw error;
		}
		#if hxmaker_3d_profile
		mark = RenderProfile3D.now();
		_gpuTimer.end();
		#end
		_textures.restore();
		_bridge.restore();
		#if hxmaker_3d_profile
		_profile.stateMs += RenderProfile3D.now() - mark;
		_profile.stateQueries = _bridge.queries() + _textures.stateQueries;
		#end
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

	private function drawMesh(mesh:Mesh3D, batch:SkinBatch3D = null, first:Int = 0, length:Int = 0):Void {
		var geometry:Geometry3D = mesh.drawGeometry;
		var binding:SkinBinding3D = mesh.skinBinding;
		var gpu:Bool = binding != null && canSkin(binding);
		var depth:Bool = _pass == DEPTH;
		var lit:Bool = _pass == LIT || _pass == SHADOWED;
		var maps:Bool = lit && mesh.material.hasSurfaceMaps() && geometry.uvs != null;
		var local:Bool = lit && _effectiveLocalLights > 0;
		var textured:Bool = (mesh.material.texture != null || maps) && geometry.uvs != null && (!depth || mesh.material.alphaCutoff >= 0);
		var multi:Bool = batch != null && batch.sections.length > 0;
		// 云影变体掩码按帧预计算：直接并入 variant；深度 pass 显式清零，主通道不再按物件重判。
		var variant:Int = multi && !depth ? (gpu ? 5 : 4) : (textured ? 1 : 0) + (gpu ? 2 : 0);
		var instanced:Bool = mesh.instances != null && _hardware;
		if (instanced) variant += 128;
		variant += _pass * 8 + (local ? 32 : 0) + (maps ? 64 : 0) + _meshCloudShadowBit;
		var program:MeshProgram3D = _programs[variant];
		if (program == null) {
			var creationError:Dynamic = null;
			try {
				program = new MeshProgram3D(_gl, textured, gpu ? _jointLimit : 0, multi && !depth, _pass, local, maps, instanced, _meshCloudShadowBit != 0);
				_programs[variant] = program;
			} catch (error:Dynamic) {
				if (_meshCloudShadowBit != 0) {
					var shadowReason:String = "云影着色器不可用，已关闭云影：" + Std.string(error);
					cacheCloudShadowFailure(shadowReason);
					addSkyWarning(shadowReason);
					variant -= 1024;
					program = _programs[variant];
					if (program == null) {
						try {
							program = new MeshProgram3D(_gl, textured, gpu ? _jointLimit : 0, multi && !depth, _pass, local, maps, instanced, false);
							_programs[variant] = program;
						} catch (error2:Dynamic) {
							creationError = error2;
						}
					}
				} else creationError = error;
			}
			if (program == null) {
				var error:Dynamic = creationError;
				if (instanced) {
					trace("[hxmaker] 硬件实例着色器不可用，改为逐实例提交：" + error);
					_hardware = false;
					drawMesh(mesh);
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
					drawMesh(mesh, batch, first, length);
					return;
				}
				if (!gpu) throw error;
				// 某些驱动虽报告足够的 uniform 数量，却不允许矩阵数组动态索引。
				trace("[hxmaker] 骨骼着色器不可用，回退 CPU 蒙皮：" + error);
				_gpuDisabled = true;
				_jointLimit = 0;
				if (length == 0) drawMesh(mesh, batch);
				else for (i in first...(first + length)) drawMesh(batch.parts[i]);
				return;
			}
		}
		var attributes:Int = 1 + (textured ? 1 : 0) + (gpu ? 2 : 0) + (lit ? 1 : 0);
		if (_current != program) {
			#if hxmaker_3d_profile
			_profile.programBinds++;
			#end
			program.bind(_lighting, _frame);
			_current = program;
			_bound = null;
			_material = null;
			_bridge.layout(attributes, instanced);
		}
		var cpu:Bool = binding != null && !gpu;
		var partCount:Int = length > 0 ? length : batch == null ? 1 : batch.parts.length;
		var key:{} = geometry;
		if (batch != null) key = batch.layout;
		if (gpu) {
			program.skin(binding.skin);
			if (!depth) _gpuDraws += partCount;
		} else if (binding != null) {
			key = binding;
			if (batch != null) key = batch;
			if (!depth) _cpuDraws += partCount;
		}
		var buffer:GeometryBuffer3D = _buffers.get(key);
		if (buffer == null) buffer = upload(key, mesh, batch, cpu, multi);
		else if (_bound != buffer) _gl.bindBuffer(_gl.ARRAY_BUFFER, buffer.handle);
		if (_bound != buffer) {
			_bound = buffer;
			buffer.lastFrame = _frame;
			if (buffer.elements != null) _gl.bindBuffer(_gl.ELEMENT_ARRAY_BUFFER, buffer.elements);
			var stride:Int = buffer.stride * 4;
			_gl.vertexAttribPointer(0, 4, _gl.FLOAT, false, stride, 0);
			if (textured) _gl.vertexAttribPointer(1, multi ? 3 : 2, _gl.FLOAT, false, stride, 16);
			var weightsEnd:Int = stride - (_withNormals ? 12 : 0);
			if (lit) _gl.vertexAttribPointer(1 + (textured ? 1 : 0) + (gpu ? 2 : 0), 3, _gl.FLOAT, false, stride, weightsEnd);
			if (gpu) {
				_gl.vertexAttribPointer(textured ? 2 : 1, 4, _gl.FLOAT, false, stride, weightsEnd - 32);
				_gl.vertexAttribPointer(textured ? 3 : 2, 4, _gl.FLOAT, false, stride, weightsEnd - 16);
			}
		}
		if (cpu && buffer.version != binding.skin.version) {
			var dst:Int = 0;
			for (part in 0...partCount) {
				var member:Mesh3D = batch == null ? mesh : batch.parts[part];
				var vertices:Array<Float> = member.skinBinding.vertices();
				var normals:Array<Float> = _withNormals ? member.skinBinding.normals() : null;
				var n:Int = buffer.expanded ? member.drawGeometry.elementCount : member.drawGeometry.vertexCount;
				for (i in 0...n) {
					var id:Int = buffer.expanded ? member.drawGeometry.indexAt(i) : i;
					var src:Int = id * 4;
					for (j in 0...3) buffer.dynamicData[dst + j] = vertices[src + j];
					dst += buffer.stride;
					if (_withNormals) for (j in 0...3) buffer.dynamicData[dst - 3 + j] = normals[id * 3 + j];
				}
			}
			#if hxmaker_3d_profile
			_profile.vertexUploadBytes += buffer.dynamicData.length * 4.0;
			#end
			_gl.bufferSubData(_gl.ARRAY_BUFFER, 0, buffer.dynamicData);
			buffer.version = binding.skin.version;
		}
		var world:Matrix3D = mesh.updateWorld();
		var projection:Matrix3D = depth ? _lighting.lightVP : _viewProjection;
		if (multi && !depth) {
			program.materials(batch.materials);
			for (slot in 0...batch.materials.length) _textures.bind(batch.materials[slot].texture, _frame, slot);
			_multiBatches++;
		} else if (_material != mesh.material) {
			_material = mesh.material;
			program.material(_material, _textures, _frame);
			if (textured && _material.texture != null) _textures.bind(_material.texture, _frame);
		}
		var start:Int = length > 0 ? batch.layout.offsets[first] : 0;
		var count:Int = length > 0 ? batch.layout.offsets[first + length] - start : buffer.count;
		var copies:Int = mesh.instances == null ? 1 : mesh.instances.count;
		var calls:Int = 1;
		if (instanced) {
			if (_instances == null) _instances = new InstanceStreams3D(_gl);
			_instances.bind(mesh.instances, attributes, _frame);
			setMatrices(program, world, projection);
			try {
				_bridge.drawInstances(count, buffer.indexSize, copies);
			} catch (error:Dynamic) {
				trace("[hxmaker] 硬件实例绘制不可用，改为逐实例提交：" + error);
				_hardware = false;
				drawMesh(mesh, batch, first, length);
				return;
			}
			if (!depth) {
				_instancedCalls++;
				_hardwareCount += copies;
			}
		} else if (mesh.instances != null) {
			// 兼容路径只复用一个临时矩阵，保持每个实例的颜色与变换。
			for (id in 0...copies) {
				mesh.instances.getTransformAt(id, _instanceWorld);
				_instanceWorld.append(world);
				setMatrices(program, _instanceWorld, projection);
				program.instanceColor(mesh.material, mesh.instances.values, id * 16 + 12);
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
		// 三种主通道路径均已成功提交；云影只记录是否提交过一次，深度与回退路径掩码为 0。
		if (_meshCloudShadowBit != 0) _cloudShadowDraws = 1;
		if (buffer.elements != null) _indexedCalls += calls;
		_calls += calls;
		_triangles += Std.int(count / 3) * copies;
	}

	private inline function drawRange(buffer:GeometryBuffer3D, start:Int, count:Int):Void {
		if (buffer.elements != null)
			_gl.drawElements(_gl.TRIANGLES, count, buffer.indexSize == 2 ? _gl.UNSIGNED_SHORT : _gl.UNSIGNED_INT, start * buffer.indexSize);
		else _gl.drawArrays(_gl.TRIANGLES, start, count);
	}

	private inline function setMatrices(program:MeshProgram3D, world:Matrix3D, projection:Matrix3D):Void {
		_mvp.copyRawDataFrom(world.rawData);
		_mvp.append(projection);
		for (i in 0...16) _values[i] = _mvp.rawData[i];
		program.matrix(_values, world.rawData);
	}

	/** 首次上传时按布局直接写入最终交错缓冲，不创建合并后的场景对象或网格副本。 */
	private function upload(key:{}, mesh:Mesh3D, batch:SkinBatch3D, cpu:Bool, multi:Bool):GeometryBuffer3D {
		var geometry:Geometry3D = mesh.drawGeometry;
		var stride:Int = 4 + (geometry.uvs == null ? 0 : 2) + (multi ? 1 : 0) + (cpu || geometry.influences == null ? 0 : 8) + (_withNormals ? 3 : 0);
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
			var weights:Array<Float> = cpu ? null : source.influences;
			var vertices:Array<Float> = cpu ? member.skinBinding.vertices() : source.getVertexData();
			var normals:Array<Float> = _withNormals ? (cpu ? member.skinBinding.normals() : source.normals()) : null;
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
				if (_withNormals) for (j in 0...3) values[offset++] = normals[i * 3 + j];
			}
		}
		var handle:GLBuffer = _gl.createBuffer();
		if (handle == null) throw "无法创建三维顶点缓冲";
		var buffer:GeometryBuffer3D = {
			key: key, handle: handle, lastFrame: _frame, stride: stride, count: count,
			createdFrame: _frame, keepFrame: -1, byteSize: values.length * 4.0 + count * 1.0 * indexSize,
			elements: null, indexSize: indexSize, vertexCount: vertexCount, expanded: expanded,
			dynamicData: cpu ? values : null, version: cpu ? mesh.skinBinding.skin.version : -1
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
		if (!GlCompat3D.isContextLost(_gl)) {
			#if hxmaker_3d_profile
			if (_gpuTimer != null) _gpuTimer.dispose();
			#end
			if (_instances != null) _instances.collect(-1);
			_bridge.dispose();
			if (_particles != null) _particles.dispose();
			if (_screen != null) _screen.dispose();
			if (_shadow != null) _shadow.dispose();
			for (buffer in _resident) releaseGeometry(buffer);
			_textures.collect(-1);
			for (program in _programs) if (program != null) program.dispose();
		}
		_current = null;
		_programs.clear();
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
}
