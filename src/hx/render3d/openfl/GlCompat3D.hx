package hx.render3d.openfl;

import lime.graphics.WebGLRenderContext;

/** 小游戏适配层或旧设备缺少部分 WebGL 方法时安全探测并按保守值回退。原生目标直接使用类型化调用。 */
class GlCompat3D {
	#if lime_webgl
	/** 最近一次扩展查询是否因缺少方法或抛出异常而回退。 */
	public static var extensionFault(default, null):Bool = false;

	public static inline function hasFunction(target:Dynamic, name:String):Bool {
		if (target == null) return false;
		try {
			return Reflect.isFunction(Reflect.field(target, name));
		} catch (_:Dynamic) {
			return false;
		}
	}

	public static function extension(gl:Dynamic, name:String):Dynamic {
		extensionFault = false;
		if (!hasFunction(gl, "getExtension")) {
			extensionFault = true;
			return null;
		}
		try {
			return gl.getExtension(name);
		} catch (_:Dynamic) {
			extensionFault = true;
			return null;
		}
	}

	public static function intParameter(gl:Dynamic, parameter:Int, fallback:Int):Int {
		if (!hasFunction(gl, "getParameter")) return fallback;
		try {
			var value:Dynamic = gl.getParameter(parameter);
			if (value == null) return fallback;
			var number:Float = Std.parseFloat(Std.string(value));
			return Math.isFinite(number) ? Std.int(number) : fallback;
		} catch (_:Dynamic) {
			return fallback;
		}
	}

	/** 真实 WebGL 直接绑定 gl 调用，不经过反射或临时数组，也不缓存会跨设备复用的缺失状态。 */
	public static function isContextLost(gl:Dynamic):Bool {
		if (gl == null) return false;
		try {
			if (js.Syntax.code("typeof {0}.isContextLost !== 'function'", gl)) return false;
			return js.Syntax.code("{0}.isContextLost() === true", gl);
		} catch (_:Dynamic) {
			return false;
		}
	}
	#elseif (lime_opengl || lime_opengles)
	/** 原生目标直接使用类型化调用，避免动态反射无法命中 Lime 内联方法。 */
	public static inline function hasFunction(target:Dynamic, name:String):Bool return true;

	public static inline function extension(gl:WebGLRenderContext, name:String):Dynamic {
		try {
			return gl.getExtension(name);
		} catch (_:Dynamic) {
			return null;
		}
	}

	public static function intParameter(gl:WebGLRenderContext, parameter:Int, fallback:Int):Int {
		try {
			var value:Dynamic = gl.getParameter(parameter);
			if (value == null) return fallback;
			var number:Float = Std.parseFloat(Std.string(value));
			return Math.isFinite(number) ? Std.int(number) : fallback;
		} catch (_:Dynamic) {
			return fallback;
		}
	}

	public static inline function isContextLost(gl:WebGLRenderContext):Bool {
		return gl == null ? false : gl.isContextLost();
	}
	#else
	public static inline function hasFunction(target:Dynamic, name:String):Bool return false;
	public static inline function extension(gl:Dynamic, name:String):Dynamic return null;
	public static inline function intParameter(gl:Dynamic, parameter:Int, fallback:Int):Int return fallback;
	public static inline function isContextLost(gl:Dynamic):Bool return false;
	#end
}
