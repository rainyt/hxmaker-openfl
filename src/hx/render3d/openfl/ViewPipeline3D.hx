package hx.render3d.openfl;

import haxe.ds.ObjectMap;
import hx.display3d.Camera3D;
import hx.display3d.Scene3D;
import hx.geom.Matrix3D;
import hx.geom.Rectangle;
import hx.render3d.CameraView3D;
import hx.render3d.PostProcess3D;
import hx.render3d.RenderQueue3D;
import hx.render3d.RenderStats3D;
import lime.graphics.WebGLRenderContext;

/** 仅当场景显式请求时创建。各副相机复用主渲染器的网格、纹理、程序和本帧阴影。 */
@:access(hx.render3d.openfl.DirectRenderer3D)
@:access(hx.render3d.openfl.ScreenEffects3D)
class ViewPipeline3D {
	private static inline var FILTER:String = "
		uniform vec3 uSkyTint;
		#ifdef FOCUS
		uniform vec4 uLens;
		#if defined(GL_ES) && defined(GL_FRAGMENT_PRECISION_HIGH)
		uniform highp sampler2D uDepth;
		#else
		uniform sampler2D uDepth;
		#endif
		#endif
		vec3 source(vec2 uv) { return texture2D(uImage, uv).rgb; }
		void main() {
			#ifdef OVERLAY
			vec2 uv = uSettings.w > 0.5 ? vec2(1.0-vUV.y,vUV.x) : vUV;
			gl_FragColor = vec4(source(uv),1.0);
			#else
			vec2 d = uSettings.xy;
			vec3 c = source(vUV);
			#ifdef FXAA
			vec3 luma = vec3(0.299,0.587,0.114);
			float nw = dot(source(vUV-d),luma);
			float ne = dot(source(vUV+vec2(d.x,-d.y)),luma);
			float sw = dot(source(vUV+vec2(-d.x,d.y)),luma);
			float se = dot(source(vUV+d),luma);
			float mid = dot(c,luma);
			float lo = min(mid,min(min(nw,ne),min(sw,se)));
			float hi = max(mid,max(max(nw,ne),max(sw,se)));
			if (hi-lo > max(0.035,hi*0.12)) {
				vec2 dir = vec2(sw+se-nw-ne,nw+sw-ne-se);
				float reduce = max((nw+ne+sw+se)*0.03125,0.0078125);
				dir = clamp(dir / (min(abs(dir.x),abs(dir.y))+reduce),-8.0,8.0)*d;
				vec3 a = (source(vUV-dir/6.0)+source(vUV+dir/6.0))*0.5;
				vec3 b = a*0.5 + (source(vUV-dir*0.5)+source(vUV+dir*0.5))*0.25;
				float y = dot(b,luma);
				c = (y<lo || y>hi) ? a : b;
			}
			#endif
			#ifdef FOCUS
			float z = texture2D(uDepth,vUV).r;
			float dist = uLens.x < 0.0 ? mix(-uLens.x,uLens.y,z) : uLens.x/max(1.0-z*(1.0-uLens.x/uLens.y),0.00001);
			float blur = smoothstep(0.0,uLens.w,abs(dist-uLens.z))*uSettings.z;
			if (blur > 0.25) {
				vec2 dx = vec2(blur*d.x,0.0);
				vec2 dy = vec2(0.0,blur*d.y);
				vec2 a = (dx+dy)*0.63, b = (dx-dy)*0.63;
				c = (c*2.0+source(vUV+dx)+source(vUV-dx)+source(vUV+dy)+source(vUV-dy)
					+source(vUV+a)+source(vUV-a)+source(vUV+b)+source(vUV-b))*0.1;
			}
			#endif
			c = mix(vec3(dot(c,vec3(0.299,0.587,0.114))),c,uSkyTint.z);
			gl_FragColor = vec4(clamp((c*uSkyTint.x-0.5)*uSkyTint.y+0.5,0.0,1.0),1.0);
			#endif
		}";
	private var _gl:WebGLRenderContext;
	private var _r:DirectRenderer3D;
	private var _views:Array<ViewSlot> = [];
	private var _owner:Scene3D;
	private var _version:Int = -1;
	public var hasOverlay(default, null):Bool = false;
	public inline function hasPost():Bool return _mainFilter != null;
	private var _queue:RenderQueue3D;
	private var _vp:Matrix3D;
	private var _lights:FrameLighting3D;
	private var _main:EffectTarget3D;
	private var _depthFormat:Int = -1;
	private var _mainDepth24:Bool = false;
	private var _depthError:String;
	private var _depthWidth:Int;
	private var _depthHeight:Int;
	private var _depthMode:Int;
	private var _filters:Array<ScreenProgram3D> = [null, null, null, null, null];
	private var _clear:Dynamic;
	private var _mainFilter:ScreenProgram3D;
	private var _overlayError:String;
	private var _failedWidth:Int;
	private var _failedHeight:Int;
	private var _failedMode:Int;
	private var _mainError:String;
	private var _clockwise:Bool;
	private var _color:Bool;
	private var _fxaa:Bool;
	private var _count:Int;
	private var _updates:Int;
	private var _post:Int;
	public var draws:Int = 0;
	public var triangles:Int = 0;
	public var bytes:Int = 0;
	public var warning:String;

	public function new(renderer:DirectRenderer3D) {
		_r = renderer;
		_gl = renderer._gl;
		#if lime_webgl
		// 与主帧缓冲的精度保持一致，防止开启后处理后相邻表面发生深度冲突。
		_mainDepth24 = renderer._bridge.depthBits >= 24 && GlCompat3D.hasFunction(_gl, "blitFramebuffer");
		#end
	}

	private function release(slot:ViewSlot):Void {
		_r._textures.outputs.remove(slot.view.target);
		if (slot.buffer != null) slot.buffer.dispose();
		slot.buffer = null;
	}

	private function releaseMain():Void {
		if (_main != null) _main.dispose();
		_main = null;
		_mainFilter = null;
	}

	private function target(w:Int, h:Int, sampleDepth:Bool, main:Bool = false):EffectTarget3D {
		var limit:Int = _r._caps.maxRenderbufferSize;
		if (w > limit || h > limit || w > _r._caps.maxTextureSize || h > _r._caps.maxTextureSize)
			throw "请求的视图尺寸超过设备上限";
		var format:Int = sampleDepth ? _depthFormat : 0;
		if (main && _mainDepth24) {
			try {
				return new EffectTarget3D(_gl, _r._bridge, _r._textures, w, h, true, false, true, format, true);
			} catch (_:Dynamic) {
				_mainDepth24 = false;
			}
		}
		return new EffectTarget3D(_gl, _r._bridge, _r._textures, w, h, true, false, true, format);
	}

	private function filter(mode:Int):ScreenProgram3D {
		if (_filters[mode] == null) {
			var focus:Bool = (mode & 2) != 0;
			var prefix:String = mode == 4 ? "#define OVERLAY\n" :
				((mode & 1) != 0 ? "#define FXAA\n" : "") + (focus ? "#define FOCUS\n" : "");
			_filters[mode] = new ScreenProgram3D(_gl, ScreenEffects3D.VERTEX, prefix + ScreenEffects3D.HEADER + FILTER, focus);
		}
		return _filters[mode];
	}

	private function begin(buffer:EffectTarget3D, color:Int):Void {
		if (_clear == null) {
			_clear = _gl.getParameter(_gl.COLOR_CLEAR_VALUE);
			#if hxmaker_3d_profile
			_r._bridge.stateQueries++;
			#end
		}
		_r._bridge.target(buffer.framebuffer, buffer.width, buffer.height);
		_gl.clearColor(((color >> 16) & 255) / 255, ((color >> 8) & 255) / 255, (color & 255) / 255, 1);
		_gl.clear(_gl.COLOR_BUFFER_BIT | _gl.DEPTH_BUFFER_BIT);
	}

	/** 仅注册关系或开关变化时整理顺序，保留未变更视图的缓存与刷新时点。 */
	private function syncViews(scene:Scene3D):Void {
		if (_owner == scene && _version == scene.viewVersion) return;
		_owner = scene;
		_version = scene.viewVersion;
		if (_queue == null && scene.enabledViews == 0) return;
		if (_queue == null) {
			_queue = new RenderQueue3D();
			_vp = new Matrix3D();
			_lights = new FrameLighting3D();
			_r._textures.outputs = new ObjectMap();
		}
		var next:Array<ViewSlot> = [];
		for (view in scene.views) {
			if (!view.enabled) continue;
			var match:ViewSlot = null;
			for (slot in _views) if (slot.view == view) {
				match = slot;
				break;
			}
			next.push(match ?? new ViewSlot(view));
		}
		for (slot in _views) if (next.indexOf(slot) < 0) release(slot);
		_views = next;
	}

	public function prepare(scene:Scene3D, clockwise:Bool):Void {
		_clockwise = clockwise;
		draws = triangles = _count = _updates = _post = bytes = 0;
		warning = null;
		hasOverlay = false;
		syncViews(scene);
		for (slot in _views) {
			var view:CameraView3D = slot.view;
			var dirty:Bool = view.target.revision != slot.revision;
			if (!dirty && slot.error != null) {
				warning = slot.error;
				continue;
			}
			if (dirty || slot.buffer == null || (view.interval > 0 && _r._frame - slot.lastFrame >= view.interval)) {
				slot.revision = view.target.revision;
				try {
					if (slot.buffer == null || slot.buffer.width != view.target.width || slot.buffer.height != view.target.height) {
						release(slot);
						slot.buffer = target(view.target.width, view.target.height, false);
						_r._textures.outputs.set(view.target, slot.buffer.texture);
					}
					begin(slot.buffer, view.clearColor);
					_r.drawView(scene, view, slot.buffer, _queue, _vp, _lights);
					slot.lastFrame = _r._frame;
					slot.error = null;
					_updates++;
				} catch (error:Dynamic) {
					_r._bridge.mainTarget();
					_r._bridge.resumeOpaque();
					release(slot);
					slot.error = warning = "副视图已停用。" + Std.string(error);
					continue;
				}
			}
			if (view.viewport != null) hasOverlay = true;
			_count++;
			bytes += slot.buffer.byteSize;
		}
		if (_queue != null) {
			// 手动刷新可能长时间不再收集，不能由上次队列持有离场网格。
			_queue.opaque.resize(0);
			_queue.transparent.resize(0);
		}
		prepareMain(scene.postProcess);
	}

	private function probeDepth():Int {
		if (_r._caps.textureSlots < 2) return 0;
		#if lime_webgl
		if (GlCompat3D.hasFunction(_gl, "blitFramebuffer")) return _gl.DEPTH_COMPONENT16;
		if (GlCompat3D.extension(_gl, "WEBGL_depth_texture") != null) return _gl.DEPTH_COMPONENT;
		#elseif (lime_opengl || lime_opengles)
		var version:String = Std.string(_gl.getParameter(_gl.VERSION));
		if (version.indexOf("OpenGL ES 2") < 0) return _gl.DEPTH_COMPONENT16;
		if (GlCompat3D.extension(_gl, "GL_OES_depth_texture") != null) return _gl.DEPTH_COMPONENT;
		#end
		return 0;
	}

	private function prepareMain(settings:PostProcess3D):Void {
		if (settings == null || !settings.active()) {
			releaseMain();
			_mainError = null;
			return;
		}
		var bridge:OpenFLRenderBridge3D = _r._bridge;
		var scale:Float = finite(settings.scale, 0.25, 2, 1);
		var w:Int = Std.int(Math.max(1, Math.round(bridge.width * scale)));
		var h:Int = Std.int(Math.max(1, Math.round(bridge.height * scale)));
		var focus:Bool = finite(settings.blurRadius, 0, 12, 0) > 0;
		_color = finite(settings.exposure, 0, 8, 1) != 1 || finite(settings.contrast, 0, 3, 1) != 1
			|| finite(settings.saturation, 0, 3, 1) != 1;
		_fxaa = settings.fxaa;
		var mode:Int = (_fxaa ? 1 : 0) | (focus ? 2 : 0);
		if (_mainError != null && _failedWidth == w && _failedHeight == h && _failedMode == mode) {
			warning = _mainError;
			return;
		}
		try {
			if (focus && _depthFormat < 0) {
				try {
					_depthFormat = probeDepth();
				} catch (_:Dynamic) {
					_depthFormat = 0;
				}
			}
			if (focus && _depthFormat == 0) {
				warning = "设备不支持深度纹理，已关闭景深";
				focus = false;
			} else if (focus && _depthError != null && _depthWidth == w && _depthHeight == h && _depthMode == mode) {
				warning = _depthError;
				focus = false;
			}
			if (_main != null && (_main.width != w || _main.height != h || (_main.depthTexture != null) != focus)) releaseMain();
			if (focus) {
				try {
					_mainFilter = filter(mode);
					if (_main == null) _main = target(w, h, true, true);
				} catch (error:Dynamic) {
					// 深度附件或景深程序不可用时保留缩放、抗锯齿和调色。
					releaseMain();
					_depthWidth = w;
					_depthHeight = h;
					_depthMode = mode;
					focus = false;
					_depthError = warning = "景深已停用。" + Std.string(error);
				}
			}
			if (!focus) {
				if (!_fxaa && !_color && w == bridge.width && h == bridge.height) {
					releaseMain();
					return;
				}
				_mainFilter = filter(_fxaa ? 1 : 0);
				if (_main == null) _main = target(w, h, false, true);
			}
			// 在切换主目标前创建全屏顶点流，失败时仍能直绘。
			if (_r._screen.bufferBytes() == 0) _r._screen.bindQuad();
			begin(_main, settings.clearColor);
			bytes += _main.byteSize;
			_mainError = null;
		} catch (error:Dynamic) {
			bridge.mainTarget();
			releaseMain();
			_failedWidth = w;
			_failedHeight = h;
			_failedMode = mode;
			_mainError = warning = "后处理回退直绘。" + Std.string(error);
		}
	}

	private static inline function finite(v:Float, min:Float, max:Float, fallback:Float):Float {
		return !Math.isFinite(v) ? fallback : v < min ? min : v > max ? max : v;
	}

	public function resolve(scene:Scene3D, camera:Camera3D):Void {
		var settings:PostProcess3D = scene.postProcess;
		_r._bridge.mainTarget();
		_r._bridge.post(false);
		_r._screen.bindQuad();
		_gl.useProgram(_mainFilter.program);
		_r._textures.bindRaw(_main.texture);
		_gl.uniform3f(_mainFilter.tint, finite(settings.exposure, 0, 8, 1), finite(settings.contrast, 0, 3, 1), finite(settings.saturation, 0, 3, 1));
		if (_fxaa || _main.depthTexture != null)
			_gl.uniform4f(_mainFilter.settings, 1 / _main.width, 1 / _main.height, finite(settings.blurRadius, 0, 12, 0), 0);
		if (_main.depthTexture != null) {
			_r._textures.bindRaw(_main.depthTexture, 1);
			_gl.uniform1i(_mainFilter.depth, 1);
			_gl.uniform4f(_mainFilter.lens, camera.orthographicHeight > 0 ? -camera.near : camera.near,
				camera.far, finite(settings.focusDistance, camera.near, camera.far, 5), finite(settings.focusRange, 0.001, 10000, 2));
		}
		_gl.drawArrays(_gl.TRIANGLES, 0, 3);
		_post++;
	}

	/** 按舞台逻辑方向放置视口。旋转仅发生在上屏时，材质中的渲染纹理方向不变。 */
	public function overlay():Void {
		var bridge:OpenFLRenderBridge3D = _r._bridge;
		var bound:Bool = false;
		for (slot in _views) {
			var rect:Rectangle = slot.view.viewport;
			if (rect == null || slot.buffer == null) continue;
			if (!(rect.x >= 0 && rect.y >= 0 && rect.width > 0 && rect.height > 0 && rect.x + rect.width <= 1 && rect.y + rect.height <= 1)) {
				warning = "副视口超出归一化范围，已跳过合成";
				continue;
			}
			if (_overlayError != null) {
				warning = _overlayError;
				break;
			}
			var x:Float = _clockwise ? 1 - rect.y - rect.height : rect.x;
			var y:Float = _clockwise ? 1 - rect.x - rect.width : 1 - rect.y - rect.height;
			var left:Int = Math.round(x * bridge.width);
			var bottom:Int = Math.round(y * bridge.height);
			var width:Int = Math.round((x + (_clockwise ? rect.height : rect.width)) * bridge.width) - left;
			var height:Int = Math.round((y + (_clockwise ? rect.width : rect.height)) * bridge.height) - bottom;
			if (width < 1 || height < 1) continue;
			try {
				if (!bound) {
					var overlayFilter:ScreenProgram3D = filter(4);
					bridge.post(false);
					_r._screen.bindQuad();
					_gl.useProgram(overlayFilter.program);
					_gl.uniform4f(overlayFilter.settings, 0, 0, 0, _clockwise ? 1 : 0);
					bound = true;
				}
				_gl.viewport(bridge.viewportX + left, bridge.viewportY + bottom, width, height);
				_r._textures.bindRaw(slot.buffer.texture);
				_gl.drawArrays(_gl.TRIANGLES, 0, 3);
				_post++;
			} catch (error:Dynamic) {
				_overlayError = warning = "视口合成失败。" + Std.string(error);
				break;
			}
		}
		if (bound) _gl.viewport(bridge.viewportX, bridge.viewportY, bridge.width, bridge.height);
	}

	public function record(stats:RenderStats3D):Void {
		stats.recordViews(_count, _updates, draws, triangles, _post, bytes, warning,
			_main == null ? 0 : _main.width, _main == null ? 0 : _main.height,
			_main != null && _fxaa, _main != null && _color, _main != null && _main.depthTexture != null);
	}

	public function restore():Void {
		if (_clear == null) return;
		_gl.clearColor(_clear[0], _clear[1], _clear[2], _clear[3]);
		_clear = null;
	}

	public function dispose():Void {
		for (slot in _views) release(slot);
		_views.resize(0);
		_r._textures.outputs = null;
		releaseMain();
		for (pass in _filters) if (pass != null) _gl.deleteProgram(pass.program);
	}
}

private class ViewSlot {
	public var view:CameraView3D;
	public var buffer:EffectTarget3D;
	public var revision:Int = -1;
	public var lastFrame:Int = -1;
	public var error:String;
	public function new(view:CameraView3D) this.view = view;
}
