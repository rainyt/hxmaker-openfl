package hx.render3d.openfl;

import hx.display3d.Camera3D;
import hx.display3d.Scene3D;
import lime.graphics.RenderContext;
import openfl.display.OpenGLRenderer;
import openfl.display.Sprite;
import openfl.display.Stage;
import openfl.events.RenderEvent;
#if hxmaker_3d
import haxe.Timer;
import hx.utils.ContextStats;
#end

/** 永久位于二维批次容器之前。仅在主舞台的实际绘制回调中访问显卡。 */
@:access(openfl.display.Stage)
class MainRender3DDisplay extends Sprite {
	public var scene(default, null):Scene3D;
	private var _camera:Camera3D;
	private var _owner:Stage;
	private var _clockwise:Bool;
	private var _version:Int;
	private var _lost:Bool = false;
	private var _failed:Bool = false;
	private var _renderer:DirectRenderer3D;

	public function new(owner:Stage) {
		super();
		_owner = owner;
		mouseEnabled = mouseChildren = false;
		addEventListener(RenderEvent.RENDER_OPENGL, onRender);
		addEventListener(RenderEvent.RENDER_CANVAS, onUnsupported);
		addEventListener(RenderEvent.RENDER_DOM, onUnsupported);
		addEventListener(RenderEvent.RENDER_CAIRO, onUnsupported);
		owner.window.onRenderContextLost.add(onContextLost);
		owner.window.onRenderContextRestored.add(onContextRestored);
	}

	public function bind(value:Scene3D, camera:Camera3D, clockwise:Bool):Void {
		if (scene != null && scene != value) scene.stats.reset();
		scene = value;
		_camera = camera;
		_version = value.renderVersion;
		_failed = false;
		scene.stats.reset();
		resizeView(clockwise);
	}

	public function resizeView(clockwise:Bool):Void {
		_clockwise = clockwise;
		invalidate();
	}

	public function updateScene(dt:Float):Void {
		var current:Scene3D = scene;
		if (current.isDisposed) return;
		#if hxmaker_3d_profile
		var updateStart:Float = hx.render3d.RenderProfile3D.now();
		#end
		if (current.onUpdate != null) current.onUpdate(dt);
		#if hxmaker_3d_profile
		current.stats.profile.addUpdate(hx.render3d.RenderProfile3D.now() - updateStart);
		#end
		// 更新回调允许切换或解绑主场景。
		if (current != scene || current.isDisposed || _lost || _failed) return;
		if (current.autoRender || current.renderVersion != _version) {
			_version = current.renderVersion;
			invalidate();
		}
	}

	private function onRender(event:RenderEvent):Void {
		// 跳过截图、位图缓存等临时渲染器，避免破坏它们的深度内容。
		if (_lost || _failed || scene.isDisposed || event.renderer != _owner.__renderer) return;
		var renderer:OpenGLRenderer = cast event.renderer;
		if (renderer == null || renderer.gl == null || GlCompat3D.isContextLost(renderer.gl)) return;
		#if (hxmaker_3d || hxmaker_3d_profile)
		var previous:Int = scene.stats.frames;
		#end
		#if hxmaker_3d
		var renderStart:Float = Timer.stamp();
		#end
		try {
			if (_renderer == null) _renderer = new DirectRenderer3D(renderer);
			_renderer.render(scene, _camera, _clockwise);
		} catch (error:Dynamic) {
			fail(Std.string(error));
			return;
		}
		#if (hxmaker_3d || hxmaker_3d_profile)
		if (previous == scene.stats.frames) return;
		#end
		#if hxmaker_3d
		ContextStats.statsCpuRender3D(Timer.stamp() - renderStart);
		#end
		#if hxmaker_3d_profile
		var profile:hx.render3d.RenderProfile3D = scene.stats.profile;
		if (profile.onFrame != null) profile.onFrame(profile);
		#end
	}

	private function onUnsupported(event:RenderEvent):Void {
		if (!_failed && event.renderer == _owner.__renderer) fail("主场景直绘需要 OpenGL 或 WebGL");
	}

	private function fail(message:String):Void {
		_failed = true;
		releaseDevice();
		scene.stats.reset(message);
		trace("[hxmaker] 三维绘制已暂停，二维继续绘制。原因：" + message);
	}

	private function onContextLost():Void {
		_lost = true;
		#if lime_webgl
		if (_renderer != null) _renderer.contextLost();
		#end
		// 丢失的设备句柄不能在新上下文中删除。
		_renderer = null;
		scene.stats.reset();
	}

	private function onContextRestored(context:RenderContext):Void {
		_renderer = null;
		#if lime_webgl
		if (_lost && hx.core.Hxmaker.engine != null) {
			var overlay:hx.core.Render = cast hx.core.Hxmaker.engine.renderer;
			overlay.restoreOverlay();
		}
		#end
		_lost = _failed = false;
		invalidate();
	}

	private function releaseDevice():Void {
		if (_renderer != null) {
			_renderer.dispose();
			_renderer = null;
		}
	}

	public function dispose():Void {
		_owner.window.onRenderContextLost.remove(onContextLost);
		_owner.window.onRenderContextRestored.remove(onContextRestored);
		removeEventListener(RenderEvent.RENDER_OPENGL, onRender);
		removeEventListener(RenderEvent.RENDER_CANVAS, onUnsupported);
		removeEventListener(RenderEvent.RENDER_DOM, onUnsupported);
		removeEventListener(RenderEvent.RENDER_CAIRO, onUnsupported);
		if (parent != null) parent.removeChild(this);
		releaseDevice();
		scene.stats.reset();
		scene = null;
		_camera = null;
		_owner = null;
	}
}
