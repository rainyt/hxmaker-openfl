package hx.render3d.openfl;

#if hxmaker_3d_profile
import hx.render3d.RenderProfile3D;
import lime.graphics.WebGLRenderContext;

/** 每六帧最多提交一个异步查询。结果未就绪时绝不等待 GPU。 */
class GpuTimer3D {
	/** 设备与适配层是否提供可用的计时扩展。非 WebGL 目标保持 false。 */
	public var supported(default, null):Bool = false;
	#if lime_webgl
	private var _gl:Dynamic;
	private var _ext:Dynamic;
	private var _webgl2:Bool;
	private var _queries:Array<Dynamic> = [];
	private var _ids:Array<Int> = [];
	private var _head:Int = 0;
	private var _pending:Int = 0;
	private var _active:Bool = false;
	private static inline var CAPACITY:Int = 4;
	#end

	public function new(gl:WebGLRenderContext) {
		#if lime_webgl
		_gl = gl;
		try {
			_webgl2 = Reflect.isFunction(Reflect.field(gl, "createQuery"));
			_ext = GlCompat3D.extension(_gl, _webgl2 ? "EXT_disjoint_timer_query_webgl2" : "EXT_disjoint_timer_query");
			if (_ext != null) {
				var bits:Int = _webgl2 ? _gl.getQuery(_ext.TIME_ELAPSED_EXT, _ext.QUERY_COUNTER_BITS_EXT)
					: _ext.getQueryEXT(_ext.TIME_ELAPSED_EXT, _ext.QUERY_COUNTER_BITS_EXT);
				if (!(bits > 0)) _ext = null;
			}
		} catch (_:Dynamic) {
			_ext = null;
		}
		supported = _ext != null;
		#end
	}

	/** 切换统计对象时清掉未返回查询，保留设备探测结果。 */
	public function reset():Void {
		#if lime_webgl
		if (_ext == null) return;
		try {
			if (!GlCompat3D.isContextLost(_gl)) clear();
		} catch (_:Dynamic) {}
		#else
		supported = false;
		#end
	}

	public function begin(profile:RenderProfile3D):Void {
		#if lime_webgl
		profile.gpuSupported = supported;
		if (_ext == null) return;
		try {
			if (_pending > 0 || (profile.gpuEnabled && profile.frame % 6 == 0)) {
				if (_gl.getParameter(_ext.GPU_DISJOINT_EXT)) {
					profile.gpuDisjoint = true;
					clear();
					return;
				}
			}
			if (_pending > 0) {
				var q:Dynamic = _queries[_head];
				var available:Bool = _webgl2 ? _gl.getQueryParameter(q, _gl.QUERY_RESULT_AVAILABLE)
					: _ext.getQueryObjectEXT(q, _ext.QUERY_RESULT_AVAILABLE_EXT);
				if (available) {
					var nanos:Float = _webgl2 ? _gl.getQueryParameter(q, _gl.QUERY_RESULT)
						: _ext.getQueryObjectEXT(q, _ext.QUERY_RESULT_EXT);
					if (Math.isFinite(nanos) && nanos >= 0 && profile.gpuEnabled) {
						profile.gpuFrame = _ids[_head];
						profile.gpuMs = nanos / 1000000;
					}
					_head = (_head + 1) % CAPACITY;
					_pending--;
				}
			}
			if (!profile.gpuEnabled || _pending == CAPACITY || profile.frame % 6 != 0) return;
			var target:Int = _ext.TIME_ELAPSED_EXT;
			var current:Dynamic = _webgl2 ? _gl.getQuery(target, _gl.CURRENT_QUERY) : _ext.getQueryEXT(target, _ext.CURRENT_QUERY_EXT);
			if (current != null) return;
			var slot:Int = (_head + _pending) % CAPACITY;
			if (_queries[slot] == null) _queries[slot] = _webgl2 ? _gl.createQuery() : _ext.createQueryEXT();
			if (_queries[slot] == null) return;
			if (_webgl2) _gl.beginQuery(target, _queries[slot]);
			else _ext.beginQueryEXT(target, _queries[slot]);
			_ids[slot] = profile.frame;
			_active = true;
		} catch (_:Dynamic) {
			dispose();
			profile.gpuSupported = false;
		}
		#end
	}

	public function end():Void {
		#if lime_webgl
		if (!_active) return;
		_active = false;
		try {
			if (_webgl2) _gl.endQuery(_ext.TIME_ELAPSED_EXT);
			else _ext.endQueryEXT(_ext.TIME_ELAPSED_EXT);
			_pending++;
		} catch (_:Dynamic) {
			dispose();
		}
		#end
	}

	#if lime_webgl
	private function clear():Void {
		for (q in _queries) {
			if (q == null) continue;
			if (_webgl2) _gl.deleteQuery(q);
			else _ext.deleteQueryEXT(q);
		}
		_queries.resize(0);
		_head = _pending = 0;
	}
	#end

	public function dispose():Void {
		#if lime_webgl
		if (_ext == null) {
			supported = false;
			return;
		}
		try {
			if (!GlCompat3D.isContextLost(_gl)) clear();
		} catch (_:Dynamic) {}
		_ext = null;
		#end
		supported = false;
	}
}
#end
