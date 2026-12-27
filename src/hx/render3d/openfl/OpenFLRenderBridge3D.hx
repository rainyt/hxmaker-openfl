package hx.render3d.openfl;

import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLBuffer;
import lime.graphics.opengl.GLFramebuffer;
import lime.graphics.opengl.GLProgram;
import openfl.display.OpenGLRenderer;
import openfl.display3D.Context3D;
import openfl.display3D.Context3DBlendFactor;
import openfl.display3D.Context3DCompareMode;
import openfl.display3D._internal.Context3DState;

/** 只在主舞台回调中使用。集中处理 OpenFL 的状态缓存和原生绑定。 */
@:access(openfl.display.OpenGLRenderer)
@:access(openfl.display.Shader)
@:access(openfl.display3D.Context3D)
@:access(openfl.display3D._internal.Context3DState)
class OpenFLRenderBridge3D {
	private var _renderer:OpenGLRenderer;
	private var _context:Context3D;
	private var _gl:WebGLRenderContext;
	private var _input:VertexInput3D;
	private var _program:GLProgram;
	private var _arrayBuffer:GLBuffer;
	private var _depthClear:Float;
	private var _depthWrite:Bool;
	private var _compare:Context3DCompareMode;
	private var _depth:Bool;
	private var _blend:Bool;
	private var _stencil:Bool;
	private var _cull:Bool;
	private var _transparent:Bool = false;
	private var _offscreen:Bool = false;
	private var _targetCaptured:Bool = false;
	private var _previousTarget:GLFramebuffer;
	private var _scissor:Bool;
	private var _drawTarget:Int;
	public var viewportX(get, never):Int;
	public var viewportY(get, never):Int;
	private inline function get_viewportX():Int return _renderer.__offsetX;
	private inline function get_viewportY():Int return _renderer.__offsetY;
	private var _srcRGB:Context3DBlendFactor;
	private var _dstRGB:Context3DBlendFactor;
	private var _srcAlpha:Context3DBlendFactor;
	private var _dstAlpha:Context3DBlendFactor;
	private var _equation:Int;

	public var width(get, never):Int;
	public var height(get, never):Int;
	public var depthBits(default, null):Int;

	public function new(renderer:OpenGLRenderer) {
		_renderer = renderer;
		_context = renderer.__context3D;
		_gl = renderer.gl;
		_drawTarget = _gl.FRAMEBUFFER;
		#if lime_webgl
		if (Reflect.isFunction(Reflect.field(_gl, "blitFramebuffer"))) _drawTarget = 0x8CA9;
		#end
		if (!isMainTarget()) throw "三维主场景仅支持主帧缓冲";
		#if lime_webgl
		if (!GlCompat3D.hasFunction(_gl, "getParameter"))
			throw "WebGL 适配层缺少 getParameter，无法确认主帧缓冲深度";
		#end
		depthBits = GlCompat3D.intParameter(_gl, _gl.DEPTH_BITS, 0);
		if (depthBits <= 0 || !_context.__state.backBufferEnableDepthAndStencil)
			throw "主帧缓冲没有可用深度，请检查窗口的 depth-buffer 配置";
		_input = new VertexInput3D(_gl);
	}

	private inline function get_width():Int {
		return _renderer.__displayWidth;
	}

	private inline function get_height():Int {
		return _renderer.__displayHeight;
	}

	public inline function isMainTarget():Bool {
		return _renderer.__defaultRenderTarget == null && _context.__state.renderToTexture == null;
	}

	/** 回调前 OpenFL 已同步 GL。仅查询直接操作的绑定，其余开关走原有状态缓存。 */
	public function capture():Void {
		var state:Context3DState = _context.__contextState;
		_depth = state.__enableGLDepthTest;
		_blend = state.__enableGLBlend;
		_stencil = state.__enableGLStencilTest;
		_cull = state.__enableGLCullFace;
		_depthWrite = _context.__state.depthMask;
		_compare = _context.__state.depthCompareMode;
		#if hxmaker_3d_profile
		stateQueries = 3;
		#end
		_program = _gl.getParameter(_gl.CURRENT_PROGRAM);
		_arrayBuffer = _gl.getParameter(_gl.ARRAY_BUFFER_BINDING);
		_depthClear = _gl.getParameter(_gl.DEPTH_CLEAR_VALUE);
		_input.capture();
	}

	public function begin():Void {
		_renderer.setViewport();
		_context.__setGLBlend(false);
		_context.__setGLCullFace(false);
		_context.__setGLStencilTest(false);
		_context.__setGLDepthTest(true);
		_context.setDepthTest(true, LESS);
		_context.__flushGLDepth();
		_gl.clearDepth(1);
		// 保留颜色、模板和 OpenFL 已设置的裁剪范围。
		_gl.clear(_gl.DEPTH_BUFFER_BIT);
		_input.bind();
	}

	/** 透明队列使用预乘颜色，保留不透明深度测试并停止写深度。 */
	public function beginTransparent():Void {
		if (!_transparent) {
			var state:Context3DState = _context.__state;
			_srcRGB = state.blendSourceRGBFactor;
			_dstRGB = state.blendDestinationRGBFactor;
			_srcAlpha = state.blendSourceAlphaFactor;
			_dstAlpha = state.blendDestinationAlphaFactor;
			_equation = _context.__contextState.__glBlendEquation;
			_transparent = true;
		}
		_context.setDepthTest(false, LESS);
		_context.__flushGLDepth();
		_context.__setGLBlend(true);
		_context.setBlendFactors(ONE, ONE_MINUS_SOURCE_ALPHA);
		_context.__flushGLBlend();
	}

	public inline function canInstance():Bool return _input.instancing;

	public inline function drawInstances(count:Int, indexSize:Int, instances:Int):Void {
		_input.drawInstances(count, indexSize, instances);
	}

	public inline function layout(count:Int, instanced:Bool = false):Void {
		_input.layout(count, instanced);
	}

	/** 只替换绘制目标，WebGL 2 的读取目标保持不变。 */
	public function target(framebuffer:GLFramebuffer, width:Int, height:Int):Void {
		if (!_offscreen) {
			// 同一绘制回调的阴影和泛光共享主目标，跨回调不复用外部 GL 状态。
			if (!_targetCaptured) {
				#if hxmaker_3d_profile
				stateQueries++;
				#end
				_previousTarget = _gl.getParameter(_gl.FRAMEBUFFER_BINDING);
				_targetCaptured = true;
			}
			_scissor = _context.__contextState.__enableGLScissorTest;
			_offscreen = true;
			_context.__setGLScissorTest(false);
		}
		_gl.bindFramebuffer(_drawTarget, framebuffer);
		_gl.viewport(0, 0, width, height);
	}

	public function mainTarget():Void {
		if (!_offscreen) return;
		_gl.bindFramebuffer(_drawTarget, _previousTarget);
		_context.__setGLScissorTest(_scissor);
		_renderer.setViewport();
		_offscreen = false;
	}

	/** 结束副视图后恢复主画面不透明阶段，保持此前捕获的二维混合状态。 */
	public function resumeOpaque():Void {
		_context.__setGLBlend(false);
		_context.__setGLDepthTest(true);
		_context.setDepthTest(true, LESS);
		_context.__flushGLDepth();
	}

	public function sky(enabled:Bool):Void {
		_context.setDepthTest(!enabled, enabled ? LESS_EQUAL : LESS);
		_context.__flushGLDepth();
	}

	public function additive():Void {
		beginTransparent();
		_context.setBlendFactors(ONE, ONE);
		_context.__flushGLBlend();
	}

	public function post(additive:Bool):Void {
		if (additive) this.additive();
		else _context.__setGLBlend(false);
		_context.__setGLDepthTest(false);
	}

	public function restore():Void {
		if (GlCompat3D.isContextLost(_gl)) return;
		mainTarget();
		_targetCaptured = false;
		_previousTarget = null;
		if (_transparent) {
			_context.setBlendFactorsSeparate(_srcRGB, _dstRGB, _srcAlpha, _dstAlpha);
			_context.__flushGLBlend();
			_context.__setGLBlendEquation(_equation);
			_transparent = false;
		}
		_input.restore();
		_gl.bindBuffer(_gl.ARRAY_BUFFER, _arrayBuffer);
		_gl.useProgram(_program);
		_gl.clearDepth(_depthClear);
		_context.setDepthTest(_depthWrite, _compare);
		_context.__flushGLDepth();
		_context.__setGLDepthTest(_depth);
		_context.__setGLStencilTest(_stencil);
		_context.__setGLCullFace(_cull);
		_context.__setGLBlend(_blend);
		// OpenFL 在回调返回后统一调用 setViewport。
	}

	#if lime_webgl
	/** OpenFL 9.2 的默认二维着色器会跨渲染器复用。只让旧上下文的程序失效，保留参数和已有批次引用。 */
	public function contextLost():Void {
		invalidateShader(_renderer.__defaultDisplayShader);
		invalidateShader(_renderer.__defaultGraphicsShader);
		invalidateShader(_renderer.__maskShader);
		invalidateShader(hx.core.Render.defaultShader);
		invalidateShader(hx.core.Render.defaultFastShader);
		invalidateShader(hx.core.Render.defaultUnSmoothingShader);
		invalidateShader(hx.core.Render.defaultUnSmootingFastShader);
	}

	private function invalidateShader(shader:openfl.display.Shader):Void {
		if (shader == null || shader.__context != _context) return;
		// 上下文已丢失，不能对旧句柄发起 GL 调用。下一次绑定由新渲染器重新初始化。
		shader.__context = null;
		shader.program = null;
		shader.glProgram = null;
	}
	#end

	/** 只读取构造时已探测的结果，不查询设备。 */
	public inline function hasVao():Bool return _input.hasVao();
	public inline function attribLimit():Int return _input.maxAttribs;
	public inline function attribProbed():Bool return _input.maxAttribsValid;
	public inline function extensionFailed():Bool return _input.extensionFailed;
	#if hxmaker_3d_profile
	public var stateQueries:Int = 0;
	public inline function queries():Int return stateQueries + _input.queries;
	#end
	public function dispose():Void {
		_input.dispose();
	}
}
