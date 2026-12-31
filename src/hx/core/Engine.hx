package hx.core;

import openfl.display.OpenGLRenderer;
import openfl.events.RenderEvent;
import haxe.CallStack;
import haxe.Exception;
import hx.events.UncaughtErrorEvent;
import hx.display.EventDispatcher;
import openfl.geom.Point;
import hx.filters.StageBitmapData;
import hx.text.TextFieldQueue;
import hx.utils.DisplayTools;
import hx.utils.KeyboardTools;
import hx.display.MakerDisplay;
import hx.geom.Matrix;
import hx.display.DisplayObjectContainer;
import hx.display.IRender;
import openfl.Lib;
import openfl.system.System;
import hx.utils.ContextStats;
import openfl.geom.Rectangle;
import openfl.events.TouchEvent;
import openfl.events.KeyboardEvent;
import openfl.events.MouseEvent;
import hx.utils.ScaleUtils;
import haxe.Timer;
import openfl.events.Event;
import hx.display.Stage;
import openfl.display.Sprite;
#if hxmaker_3d
import hx.display3d.Camera3D;
import hx.display3d.Scene3D;
import hx.render3d.openfl.MainRender3DDisplay;
#end

/**
 * OpenFL引擎上的引擎
 */
@:access(hx.display.DisplayObjectContainer)
@:access(hx.display.Stage)
class Engine extends EventDispatcher implements IEngine #if hxmaker_3d implements IEngine3D #end {
	@:noCompletion private var __stageWidth:Float = 0;

	@:noCompletion private var __stageHeight:Float = 0;

	#if (js && html5)
	private var __contextMenuElement:js.html.Element;
	private var __rightMenuHandled:Bool = false;
	private var __rightMenuTime:Float = 0;
	private var __rightMenuX:Float = 0;
	private var __rightMenuY:Float = 0;

	/** 原生事件仅查询接管状态，不重复派发 RIGHT_CLICK；坐标沿用 Lime 的 CSS 缩放及高清转换。 */
	private function __onNativeContextMenu(event:js.html.MouseEvent):Void {
		if (__contextMenuElement == null || !__contextMenuElement.contains(cast event.target))
			return;
		var surface = __contextMenuElement.querySelector("canvas");
		if (surface == null)
			surface = __contextMenuElement;
		var rect = surface.getBoundingClientRect();
		if (rect.width <= 0 || rect.height <= 0)
			return;
		var x = (event.clientX - rect.left) * stage.window.width / rect.width;
		var y = (event.clientY - rect.top) * stage.window.height / rect.height;
		var point = cast(renderer, Render).stage.globalToLocal(new Point(x * stage.window.scale, y * stage.window.scale));
		var handled = __rightMenuHandled && Timer.stamp() - __rightMenuTime < 1
			&& Math.abs(point.x - __rightMenuX) < 2 && Math.abs(point.y - __rightMenuY) < 2;
		var index = stages.length;
		while (!handled && index-- > 0) {
			var current = stages[index];
			var path:Array<hx.display.DisplayObject> = [];
			if (current.__hitTest(point.x, point.y, path)) {
				handled = current.hasContextMenuAt(point.x, point.y);
				break;
			}
			if (current.contextMenu != null && current.hasContextMenuAt(point.x, point.y)) {
				handled = true;
				break;
			}
		}
		if (handled && event.cancelable)
			event.preventDefault();
	}
	#end

	/**
	 * 是否锁定横屏
	 */
	@:noCompletion private var __lockLandscape:Bool = false;

	@:noCompletion private var __needRotate:Bool = false;

	public var touchX:Float = 0;

	public var touchY:Float = 0;

	public function new() {}

	/**
	 * 渲染
	 */
	public var renderer:IRender;

	public var stage:openfl.display.Stage;

	/**
	 * 舞台列表
	 */
	public var stages:Array<Stage> = [];

	/**
	 * 添加舞台
	 * @param stage 
	 */
	public function addToStage(stage:Stage):Void {
		if (stages.indexOf(stage) == -1) {
			stages.insert(stages.length - 1, stage);
		}
		stage.__stageWidth = this.stageWidth;
		stage.__stageHeight = this.stageHeight;
		stage.onStageInit();
	}

	/**
	 * 移除舞台
	 * @param stage 
	 */
	public function removeToStage(stage:Stage):Void {
		if (stage.openedContextMenu != null)
			stage.openedContextMenu.close();
		stages.remove(stage);
	}

	/**
	 * 初始化OpenFL的渲染，避免异常
	 * @param root 
	 */
	public function initOpenFLRoot(root:Sprite):Void {
		root.graphics.beginFill(0x404040, 1);
		root.graphics.drawRect(-1, 0, 1, 1);
		root.graphics.endFill();
	}

	private var __stageSprite:Sprite = new Sprite();

	#if hxmaker_3d
	private var _main3D:MainRender3DDisplay;
	#if debug
	/** 调试时区分主窗口重绘与二维批次重建。 */
	public var batchBuilds2D(default, null):Int = 0;
	#end

	/** 三维层与二维批次容器同级，二维重建时无需重新挂接。 */
	public function setScene3D(scene:Scene3D, camera:Camera3D):Void {
		if (scene == null) {
			if (_main3D != null) {
				_main3D.dispose();
				_main3D = null;
				ContextStats.renderStats3D = null;
			}
			return;
		}
		if (scene.isDisposed || camera == null) throw "主场景需要有效的三维场景和相机";
		if (_main3D == null) {
			_main3D = new MainRender3DDisplay(stage);
			__stageSprite.addChildAt(_main3D, 0);
		}
		_main3D.bind(scene, camera, __needRotate);
		ContextStats.renderStats3D = scene.stats;
	}
	#end

	/**
	 * 初始化引擎
	 * @param stageWidth 舞台宽度自适应，0表示不自适应
	 * @param stageHeight 舞台高度自适应，0表示不自适应
	 * @param lockLandscape 是否锁定横屏
	 */
	public function init(stageWidth:Int, stageHeight:Int, lockLandscape:Bool = false):Void {
		if (this.stage == null) {
			this.stage = Lib.current.stage;
			// 初始化渲染器
			this.renderer = new hx.core.Render();
			this.stage.addChild(__stageSprite);
			__stageSprite.addChild(cast(this.renderer, Render).stage);
		}
		// 舞台尺寸计算
		__stageWidth = stageWidth;
		__stageHeight = stageHeight;
		__lockLandscape = lockLandscape;
		__lastTime = Timer.stamp();
		__onStageSizeEvent(null);
		__initStageEvent();
		trace("[HXMAKER] init", stageWidth, stageHeight);
	}

	private function onAddedToStage(e:Event):Void {
		#if uncaught_error_event
		try {
			onAddedToStageImpl(e);
		} catch (e:Dynamic) {
			handleError(e);
		}
		#else
		onAddedToStageImpl(e);
		#end
	}

	/**
	 * 舞台添加事件实现
	 * @param e 事件对象
	 */
	private function onAddedToStageImpl(e:Event):Void {
		__onStageSizeEvent(null);
		__initStageEvent();
	}

	private function onRemovedFromStage(e:Event):Void {
		#if uncaught_error_event
		try {
			onRemovedFromStageImpl(e);
		} catch (e:Dynamic) {
			handleError(e);
		}
		#else
		onRemovedFromStageImpl(e);
		#end
	}

	/**
	 * 舞台移除事件实现
	 * @param e 事件对象
	 */
	private function onRemovedFromStageImpl(e:Event):Void {
		__removeStageEvent();
	}

	/**
	 * 缩放比例
	 */
	public var scaleFactor:Float = 1;

	/**
	 * 着色器缩放比例
	 */
	public var shaderScaleFactor:Float = 1;

	@:noCompletion private var ____stageWidth:Float = 0;
	@:noCompletion private var ____stageHeight:Float = 0;

	public var stageWidth(get, never):Float;

	private function get_stageWidth():Float {
		return ____stageWidth;
	}

	public var stageHeight(get, never):Float;

	private function get_stageHeight():Float {
		return ____stageHeight;
	}

	/**
	 * 时间间隔
	 */
	public var dt:Float = 0;

	private function __onStageSizeEvent(e:Event):Void {
		#if uncaught_error_event
		try {
			__onStageSizeEventImpl(e);
		} catch (e:Dynamic) {
			handleError(e);
		}
		#else
		__onStageSizeEventImpl(e);
		#end
	}

	/**
	 * 舞台尺寸变化事件实现
	 * @param e 事件对象
	 */
	private function __onStageSizeEventImpl(e:Event):Void {
		scaleFactor = ScaleUtils.mathScale(this.stage.stageWidth, this.stage.stageHeight, __stageWidth, __stageHeight, __lockLandscape);
		shaderScaleFactor = 1 / scaleFactor;
		var previousWidth = ____stageWidth;
		var previousHeight = ____stageHeight;
		____stageWidth = Std.int(this.stage.stageWidth / scaleFactor);
		____stageHeight = Std.int(this.stage.stageHeight / scaleFactor);

		__needRotate = false;

		if (__lockLandscape) {
			if (____stageWidth < ____stageHeight) {
				var temp:Float = ____stageWidth;
				____stageWidth = ____stageHeight;
				____stageHeight = temp;
				__needRotate = true;
			}
		}

		var render = cast(renderer, Render);
		render.stage.scaleX = render.stage.scaleY = scaleFactor;
		for (stage in stages) {
			stage.__stageWidth = this.stageWidth;
			stage.__stageHeight = this.stageHeight;
			stage.dispatchEvent(new hx.events.Event(hx.events.Event.RESIZE));
			DisplayTools.map(stage, (display) -> {
				if (display.filters != null)
					for (filter in display.filters) {
						filter.updateStageSize();
					}
				if (@:privateAccess display.__blendFilter != null)
					@:privateAccess display.__blendFilter.updateStageSize();
				return true;
			});
			// 旧帧可能仍引用尺寸变更时释放的滤镜目标，必须重建绘制命令。
			stage.setDirty();
		}
		if (__needRotate) {
			__stageSprite.rotation = 90;
			__stageSprite.x = stage.stageWidth;
		} else {
			__stageSprite.rotation = 0;
			__stageSprite.x = 0;
		}
		if (previousWidth != ____stageWidth || previousHeight != ____stageHeight)
			StageBitmapData.disposeAll(true);
		render.onStageSizeChange();
		#if hxmaker_3d
		if (_main3D != null) _main3D.resizeView(__needRotate);
		#end
		trace("[HXMAKER] size changed", ____stageWidth, ____stageHeight, "scaleFactor", scaleFactor);
	}

	private var __lastTime:Float = 0;

	private var __lastMouseX = 0.;

	private var __lastMouseY = 0.;

	private var __time = 1.;

	private function __onActivate(e:Event):Void {
		#if uncaught_error_event
		try {
			__onActivateImpl(e);
		} catch (e:Dynamic) {
			handleError(e);
		}
		#else
		__onActivateImpl(e);
		#end
	}

	/**
	 * 舞台激活事件实现
	 * @param e 事件对象
	 */
	private function __onActivateImpl(e:Event):Void {
		for (stage in stages) {
			stage.onActivate();
		}
	}

	private function __onDeactivate(e:Event):Void {
		#if uncaught_error_event
		try {
			__onDeactivateImpl(e);
		} catch (e:Dynamic) {
			handleError(e);
		}
		#else
		__onDeactivateImpl(e);
		#end
	}

	/**
	 * 舞台失活事件实现
	 * @param e 事件对象
	 */
	private function __onDeactivateImpl(e:Event):Void {
		for (stage in stages) {
			stage.onDeactivate();
		}
	}

	private function __onRenderEnterFrame(e:Event):Void {
		#if uncaught_error_event
		try {
			__onRenderEnterFrameImpl(e);
		} catch (e:Dynamic) {
			handleError(e);
		}
		#else
		__onRenderEnterFrameImpl(e);
		#end
	}

	/**
	 * 渲染事件帧更新实现
	 * @param e 事件对象
	 */
	private function __onRenderEnterFrameImpl(e:Event):Void {
		if (renderer == null)
			return;
		ContextStats.statsCpuStart();
		var now = Timer.stamp();
		dt = now - __lastTime;
		hx.utils.Timer.run(dt);
		hx.procedure.ProcedureManager.instance.update(dt);
		__lastTime = now;
		#if hxmaker_3d
		if (_main3D != null) {
			_main3D.updateScene(dt);
			if (_main3D != null && _main3D.scene.isDisposed) setScene3D(null, null);
		}
		#end
		// 即使没有对象置脏，目标倍率变化后也要刷新静态描边缓存。
		var __dirty = cast(renderer, Render).updateLabelFilterScale();
		for (stage in stages) {
			if (!stage.customRender) {
				stage.onUpdate(dt);
				if (stage.__dirty) {
					__dirty = true;
				}
			}
		}
		ContextStats.reset();
		ContextStats.statsFps();
		// 先把本帧变动的文本统一预写进图集，这样图集的写入（包括写满后的整张重排）
		// 不会发生在渲染遍历之中。该调用必须无条件执行：
		// 1. `customRender`的舞台（如`MakerDisplay`）不走下面的渲染块，但它的文本同样需要预写；
		// 2. 该帧的渲染发生在`ENTER_FRAME`广播之后（引擎的渲染事件监听早于`__enterFrame`），
		//    所以这里一定早于所有渲染器的清屏，没有已经入队的顶点。
		TextFieldQueue.prepare();
		if (__dirty) {
			#if (hxmaker_3d && debug)
			batchBuilds2D++;
			#end
			renderer.clear();
			// 渲染遍历期间禁止写文本图集，写入全部由上面的`prepare`在渲染前完成
			TextFieldQueue.beginRender();
			for (stage in stages) {
				if (!stage.customRender)
					this.render(stage);
			}
			TextFieldQueue.endRender();
			renderer.endFill();
		}
		ContextStats.statsCpu();
		__time += dt;
		if (__time > 1) {
			__time = 0;
			ContextStats.statsMemory(System.totalMemory);
		}
		StageBitmapData.update(dt);
	}

	private function __initStageEvent():Void {
		#if cpp
		this.stage.frameRate = 61;
		#else
		this.stage.frameRate = 60;
		#end
		// 帧渲染事件
		this.stage.addEventListener(Event.ACTIVATE, __onActivate);
		this.stage.addEventListener(Event.DEACTIVATE, __onDeactivate);
		this.stage.addEventListener(Event.ENTER_FRAME, __onRenderEnterFrame);
		this.stage.addEventListener(Event.RESIZE, __onStageSizeEvent);
		this.stage.addEventListener(MouseEvent.MOUSE_DOWN, __onMouseEvent);
		this.stage.addEventListener(MouseEvent.MOUSE_UP, __onMouseEvent);
		this.stage.addEventListener(MouseEvent.MOUSE_WHEEL, __onMouseEvent);
		this.stage.addEventListener(MouseEvent.MOUSE_MOVE, __onMouseEvent);
		this.stage.addEventListener(MouseEvent.RIGHT_MOUSE_DOWN, __onMouseEvent);
		this.stage.addEventListener(MouseEvent.RIGHT_MOUSE_UP, __onMouseEvent);
		this.stage.addEventListener(MouseEvent.MIDDLE_MOUSE_DOWN, __onMouseEvent);
		this.stage.addEventListener(MouseEvent.MIDDLE_MOUSE_UP, __onMouseEvent);
		#if (js && html5)
		__contextMenuElement = this.stage.window.element;
		if (__contextMenuElement != null)
			__contextMenuElement.addEventListener("contextmenu", __onNativeContextMenu, true);
		#end
		this.stage.addEventListener(TouchEvent.TOUCH_BEGIN, __onTouchEvent);
		this.stage.addEventListener(TouchEvent.TOUCH_END, __onTouchEvent);
		this.stage.addEventListener(TouchEvent.TOUCH_MOVE, __onTouchEvent);
		this.stage.addEventListener(KeyboardEvent.KEY_DOWN, __onKeyboardEvent);
		this.stage.addEventListener(KeyboardEvent.KEY_UP, __onKeyboardEvent);
	}

	private function __removeStageEvent():Void {
		this.stage.removeEventListener(Event.ENTER_FRAME, __onRenderEnterFrame);
		this.stage.removeEventListener(Event.RESIZE, __onStageSizeEvent);
		this.stage.removeEventListener(MouseEvent.MOUSE_DOWN, __onMouseEvent);
		this.stage.removeEventListener(MouseEvent.MOUSE_UP, __onMouseEvent);
		this.stage.removeEventListener(MouseEvent.MOUSE_WHEEL, __onMouseEvent);
		this.stage.removeEventListener(MouseEvent.MOUSE_MOVE, __onMouseEvent);
		this.stage.removeEventListener(MouseEvent.RIGHT_MOUSE_DOWN, __onMouseEvent);
		this.stage.removeEventListener(MouseEvent.RIGHT_MOUSE_UP, __onMouseEvent);
		this.stage.removeEventListener(MouseEvent.MIDDLE_MOUSE_DOWN, __onMouseEvent);
		this.stage.removeEventListener(MouseEvent.MIDDLE_MOUSE_UP, __onMouseEvent);
		#if (js && html5)
		if (__contextMenuElement != null)
			__contextMenuElement.removeEventListener("contextmenu", __onNativeContextMenu, true);
		__contextMenuElement = null;
		__rightMenuHandled = false;
		#end
		this.stage.removeEventListener(KeyboardEvent.KEY_DOWN, __onKeyboardEvent);
		this.stage.removeEventListener(KeyboardEvent.KEY_UP, __onKeyboardEvent);
	}

	private function __onKeyboardEvent(e:KeyboardEvent):Void {
		#if uncaught_error_event
		try {
			__onKeyboardEventImpl(e);
		} catch (e:Dynamic) {
			handleError(e);
		}
		#else
		__onKeyboardEventImpl(e);
		#end
	}

	/**
	 * 键盘事件实现
	 * @param e 事件对象
	 */
	private function __onKeyboardEventImpl(e:KeyboardEvent):Void {
		var engineEvent:hx.events.KeyboardEvent = new hx.events.KeyboardEvent(e.type, false, true);
		engineEvent.keyCode = e.keyCode;
		engineEvent.ctrlKey = e.ctrlKey;
		engineEvent.metaKey = e.commandKey;
		engineEvent.altKey = e.altKey;
		engineEvent.shiftKey = e.shiftKey;
		engineEvent.isComposing = Reflect.field(e, "isComposing") == true;
		for (stage in stages) {
			stage.handleKeyboardEvent(engineEvent);
		}
		if (engineEvent.type == KeyboardEvent.KEY_DOWN) {
			@:privateAccess KeyboardTools.onKeyDown(engineEvent.keyCode);
		} else {
			@:privateAccess KeyboardTools.onKeyUp(engineEvent.keyCode);
		}
	}

	private function __onMouseEvent(e:MouseEvent):Void {
		#if uncaught_error_event
		try {
			__onMouseEventImpl(e);
		} catch (e:Dynamic) {
			handleError(e);
		}
		#else
		__onMouseEventImpl(e);
		#end
	}

	/**
	 * 鼠标事件实现
	 * @param e 事件对象
	 */
	private function __onMouseEventImpl(e:MouseEvent):Void {
		#if (js && html5)
		if (e.type == MouseEvent.MOUSE_DOWN || e.type == MouseEvent.RIGHT_MOUSE_DOWN)
			__rightMenuHandled = false;
		#end
		if (e.target == stage || e.target is hx.display.MakerDisplay) {
			touchX = e.stageX / scaleFactor;
			touchY = e.stageY / scaleFactor;
			var openflRenderer:hx.core.Render = cast this.renderer;
			var engineEvent:hx.events.MouseEvent = new hx.events.MouseEvent(e.type);
			var mouseX = openflRenderer.stage.mouseX;
			var mouseY = openflRenderer.stage.mouseY;
			// 如果是MakerDisplay对象，则使用相对MakerDisplay对象的坐标
			if (e.target is hx.display.MakerDisplay) {
				var makerDisplay:hx.display.MakerDisplay = cast e.target;
				mouseX = makerDisplay.mouseX;
				mouseY = makerDisplay.mouseY;
			}
			engineEvent.stageX = mouseX;
			engineEvent.stageY = mouseY;
			var i = stages.length;

			if (e.type == MouseEvent.MOUSE_WHEEL) {
				engineEvent.delta = e.delta;
			}

			var needHitTest = true;
			while (i-- > 0) {
				var stage = stages[i];
				if (stage.handleMouseEvent(engineEvent, needHitTest)) {
					needHitTest = false;
				}
			}
			switch e.type {
				case MouseEvent.MOUSE_DOWN, MouseEvent.RIGHT_MOUSE_DOWN:
					__lastMouseX = openflRenderer.stage.mouseX;
					__lastMouseY = openflRenderer.stage.mouseY;
				case MouseEvent.RIGHT_MOUSE_UP:
					__onMouseClick(openflRenderer, hx.events.MouseEvent.RIGHT_CLICK, mouseX, mouseY);
				case MouseEvent.MOUSE_UP:
					__onMouseClick(openflRenderer, hx.events.MouseEvent.CLICK, mouseX, mouseY);
			}
		}
	}

	private function __onMouseClick(openflRenderer:Render, type:String, mouseX:Float, mouseY:Float):Void {
		if (Math.sqrt(Math.pow(__lastMouseX - openflRenderer.stage.mouseX, 2) + Math.pow(__lastMouseY - openflRenderer.stage.mouseY, 2)) < 80) {
			var engineEvent:hx.events.MouseEvent = new hx.events.MouseEvent(type);
			engineEvent.stageX = mouseX;
			engineEvent.stageY = mouseY;
			var i = stages.length;
			var needHitTest = true;
			while (i-- > 0) {
				var stage = stages[i];
				if (stage.handleMouseEvent(engineEvent, needHitTest)) {
					needHitTest = false;
				}
			}
			#if (js && html5)
			if (type == hx.events.MouseEvent.RIGHT_CLICK) {
				__rightMenuHandled = engineEvent.contextMenuHandled;
				__rightMenuTime = Timer.stamp();
				__rightMenuX = mouseX;
				__rightMenuY = mouseY;
			}
			#end
		}
	}

	private function __onTouchEvent(e:TouchEvent):Void {
		#if uncaught_error_event
		try {
			__onTouchEventImpl(e);
		} catch (e:Dynamic) {
			handleError(e);
		}
		#else
		__onTouchEventImpl(e);
		#end
	}

	/**
	 * 触摸事件实现
	 * @param e 事件对象
	 */
	private function __onTouchEventImpl(e:TouchEvent):Void {
		if (e.target == stage || e.target is hx.display.MakerDisplay) {
			if (__needRotate) {
				var pos = __stageSprite.globalToLocal(new Point(e.stageX, e.stageY));
				touchX = pos.x / scaleFactor;
				touchY = pos.y / scaleFactor;
				trace(pos, e.stageX, e.stageY);
			} else {
				touchX = e.stageX / scaleFactor;
				touchY = e.stageY / scaleFactor;
			}
			var openflRenderer:hx.core.Render = cast this.renderer;
			var engineEvent:hx.events.TouchEvent = new hx.events.TouchEvent(e.type);
			var mouseX = openflRenderer.stage.mouseX;
			var mouseY = openflRenderer.stage.mouseY;
			// 如果是MakerDisplay对象，则使用相对MakerDisplay对象的坐标
			if (e.target is hx.display.MakerDisplay) {
				var makerDisplay:hx.display.MakerDisplay = cast e.target;
				mouseX = makerDisplay.mouseX;
				mouseY = makerDisplay.mouseY;
			}
			engineEvent.touchPointID = e.touchPointID;
			engineEvent.touchX = touchX;
			engineEvent.touchY = touchY;
			engineEvent.stageX = touchX;
			engineEvent.stageY = touchY;
			var i = stages.length;

			var needHitTest = true;
			while (i-- > 0) {
				var stage = stages[i];
				if (stage.handleMouseEvent(engineEvent, needHitTest)) {
					needHitTest = false;
				}
			}
		}
	}

	/**
	 * 释放引擎
	 */
	public function dispose():Void {
		#if hxmaker_3d
		setScene3D(null, null);
		#end
		for (current in stages)
			if (current.openedContextMenu != null)
				current.openedContextMenu.close();
		// 删除所有跟stage有关的事件
		__removeStageEvent();
		// 清空文本渲染队列，避免静态队列继续持有已销毁的文本对象
		TextFieldQueue.reset();
		StageBitmapData.disposeAll(true);
	}

	/**
	 * 引擎渲染逻辑
	 * @param display 
	 * @param parentMatrix
	 */
	public function render(display:DisplayObjectContainer, ?parentMatrix:Matrix):Void {
		display.__updateTransform(display);
		renderer.renderDisplayObject(display);
		display.__dirty = false;
	}

	/**
	 * 引擎帧率，默认为机器动态帧率，一般不会低于60FPS，可自定义帧率
	 */
	public var frameRate(get, set):Int;

	private var __frameRate:Int = 60;

	private function get_frameRate():Int {
		return __frameRate;
	}

	private function set_frameRate(value:Int):Int {
		__frameRate = value;
		Lib.current.stage.frameRate = value;
		return value;
	}

	/**
	 * 引擎错误处理
	 * @param e 
	 */
	private function handleError(e:Dynamic):Void {
		var stack = haxe.CallStack.toString(haxe.CallStack.exceptionStack());
		if (e is Exception) {
			var error:Exception = cast e;
			var event:UncaughtErrorEvent = new UncaughtErrorEvent(UncaughtErrorEvent.UNCAUGHT_ERROR, error, error.message, stack, false, false);
			this.dispatchEvent(event);
			if (event.isDefaultPrevented) {
				return;
			}
			throw e;
		} else {
			var event:UncaughtErrorEvent = new UncaughtErrorEvent(UncaughtErrorEvent.UNCAUGHT_ERROR, e, Std.isOfType(e, String) ? e : null, stack, false,
				false);
			this.dispatchEvent(event);
			if (event.isDefaultPrevented) {
				return;
			}
			throw e;
		}
	}

	/**
	 * 设备像素比
	 */
	public var devicePixelRatio(get, never):Float;

	private function get_devicePixelRatio():Float {
		return Lib.application.window.scale;
	}
}
