package hx.render3d.openfl;

import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLFramebuffer;
import lime.graphics.opengl.GLTexture;
import lime.graphics.opengl.GLRenderbuffer;

/** 按需分配的独立目标，主场景始终直绘。 */
class EffectTarget3D {
	public var texture(default, null):GLTexture;
	public var framebuffer(default, null):GLFramebuffer;
	public var width(default, null):Int;
	public var height(default, null):Int;
	private var _gl:WebGLRenderContext;
	private var _depth:GLRenderbuffer;

	public function new(gl:WebGLRenderContext, bridge:OpenFLRenderBridge3D, textures:TextureCache3D,
			width:Int, height:Int, depth:Bool = false, copyOnly:Bool = false) {
		_gl = gl;
		this.width = width;
		this.height = height;
		#if hxmaker_3d_profile
		if (depth) bridge.stateQueries++;
		#end
		var previous:GLRenderbuffer = depth ? gl.getParameter(gl.RENDERBUFFER_BINDING) : null;
		try {
			texture = gl.createTexture();
			if (texture == null) throw "创建效果纹理失败";
			textures.bindRaw(texture);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, depth ? gl.NEAREST : gl.LINEAR);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, depth ? gl.NEAREST : gl.LINEAR);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
			gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, width, height, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
			if (!copyOnly) {
				framebuffer = gl.createFramebuffer();
				if (framebuffer == null) throw "创建效果帧缓冲失败";
				bridge.target(framebuffer, width, height);
				gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
				if (depth) {
					_depth = gl.createRenderbuffer();
					if (_depth == null) throw "创建阴影深度缓冲失败";
					gl.bindRenderbuffer(gl.RENDERBUFFER, _depth);
					gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT16, width, height);
					gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, _depth);
					gl.bindRenderbuffer(gl.RENDERBUFFER, previous);
				}
				if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) != gl.FRAMEBUFFER_COMPLETE) throw "当前设备的效果帧缓冲不完整";
				bridge.mainTarget();
			}
		} catch (error:Dynamic) {
			if (depth) gl.bindRenderbuffer(gl.RENDERBUFFER, previous);
			bridge.mainTarget();
			dispose();
			throw error;
		}
	}

	public function dispose():Void {
		if (framebuffer != null) _gl.deleteFramebuffer(framebuffer);
		if (_depth != null) _gl.deleteRenderbuffer(_depth);
		if (texture != null) _gl.deleteTexture(texture);
		framebuffer = null;
		_depth = null;
		texture = null;
	}
}
