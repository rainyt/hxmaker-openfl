package hx.render3d.openfl;

import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLFramebuffer;
import lime.graphics.opengl.GLTexture;
import lime.graphics.opengl.GLRenderbuffer;

/** 按需分配颜色目标，可配深度缓冲或可采样深度纹理。 */
class EffectTarget3D {
	/** WebGL 2 核心格式。按 32 位对齐估算 24 位深度附件。 */
	private static inline var DEPTH_COMPONENT24:Int = 0x81A6;
	public var byteSize(default, null):Int;
	public var texture(default, null):GLTexture;
	public var framebuffer(default, null):GLFramebuffer;
	public var width(default, null):Int;
	public var height(default, null):Int;
	private var _gl:WebGLRenderContext;
	private var _depth:GLRenderbuffer;
	public var depthTexture(default, null):GLTexture;

	public function new(gl:WebGLRenderContext, bridge:OpenFLRenderBridge3D, textures:TextureCache3D,
			width:Int, height:Int, depth:Bool = false, copyOnly:Bool = false, colorTarget:Bool = false, depthFormat:Int = 0, depth24:Bool = false) {
		_gl = gl;
		this.width = width;
		this.height = height;
		byteSize = width * height * (depth24 ? 8 : depth ? 6 : 4);
		var useBuffer:Bool = depth && depthFormat == 0;
		#if hxmaker_3d_profile
		if (useBuffer) bridge.stateQueries++;
		#end
		var previous:GLRenderbuffer = useBuffer ? gl.getParameter(gl.RENDERBUFFER_BINDING) : null;
		try {
			texture = gl.createTexture();
			if (texture == null) throw "创建效果纹理失败";
			textures.bindRaw(texture);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, depth && !colorTarget ? gl.NEAREST : gl.LINEAR);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, depth && !colorTarget ? gl.NEAREST : gl.LINEAR);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
			gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, width, height, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
			if (!copyOnly) {
				framebuffer = gl.createFramebuffer();
				if (framebuffer == null) throw "创建效果帧缓冲失败";
				bridge.target(framebuffer, width, height);
				gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
				if (depthFormat != 0) {
					depthTexture = gl.createTexture();
					if (depthTexture == null) throw "无法创建可采样深度";
					textures.bindRaw(depthTexture);
					gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
					gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
					gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
					gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
					gl.texImage2D(gl.TEXTURE_2D, 0, depth24 ? DEPTH_COMPONENT24 : depthFormat, width, height, 0,
						gl.DEPTH_COMPONENT, depth24 ? gl.UNSIGNED_INT : gl.UNSIGNED_SHORT, null);
					gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, depthTexture, 0);
				} else if (depth) {
					_depth = gl.createRenderbuffer();
					if (_depth == null) throw "创建深度缓冲失败";
					gl.bindRenderbuffer(gl.RENDERBUFFER, _depth);
					gl.renderbufferStorage(gl.RENDERBUFFER, depth24 ? DEPTH_COMPONENT24 : gl.DEPTH_COMPONENT16, width, height);
					gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, _depth);
					gl.bindRenderbuffer(gl.RENDERBUFFER, previous);
				}
				if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) != gl.FRAMEBUFFER_COMPLETE) throw "当前设备的效果帧缓冲不完整";
				bridge.mainTarget();
			}
		} catch (error:Dynamic) {
			if (useBuffer) gl.bindRenderbuffer(gl.RENDERBUFFER, previous);
			bridge.mainTarget();
			dispose();
			throw error;
		}
	}

	public function dispose():Void {
		if (framebuffer != null) _gl.deleteFramebuffer(framebuffer);
		if (_depth != null) _gl.deleteRenderbuffer(_depth);
		if (texture != null) _gl.deleteTexture(texture);
		if (depthTexture != null) _gl.deleteTexture(depthTexture);
		depthTexture = null;
		framebuffer = null;
		_depth = null;
		texture = null;
	}
}
