package hx.render3d.openfl;

/** 提交给 GL 驱动的 GLSL 预处理。 */
class ShaderSource3D {
	static inline var SLASH:Int = 47;
	static inline var STAR:Int = 42;
	static inline var NEWLINE:Int = 10;

	/**
	 * 剔除 `//` 行注释与 `/* ... *\/` 块注释后再提交编译。
	 * 部分移动端 GLES 驱动会把注释里的非 ASCII 字符误判为未知预处理指令，这里统一过滤并保留换行以维持行号。
	 */
	public static function stripComments(source:String):String {
		if (source == null || (source.indexOf("//") < 0 && source.indexOf("/*") < 0)) return source;
		var buffer:StringBuf = new StringBuf();
		var length:Int = source.length;
		var i:Int = 0;
		while (i < length) {
			var code:Int = source.charCodeAt(i);
			if (code == SLASH && i + 1 < length) {
				var next:Int = source.charCodeAt(i + 1);
				if (next == SLASH) {
					// 行注释：整段丢弃到换行前，换行本身留给下一轮原样输出。
					i += 2;
					while (i < length && source.charCodeAt(i) != NEWLINE) i++;
					continue;
				}
				if (next == STAR) {
					i += 2;
					while (i + 1 < length && !(source.charCodeAt(i) == STAR && source.charCodeAt(i + 1) == SLASH)) {
						if (source.charCodeAt(i) == NEWLINE) buffer.addChar(NEWLINE);
						i++;
					}
					if (i + 1 < length) i += 2;
					continue;
				}
			}
			buffer.addChar(code);
			i++;
		}
		return buffer.toString();
	}
}
