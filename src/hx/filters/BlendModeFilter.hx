package hx.filters;

import hx.shader.MultiTextureShader;
import openfl.display.ShaderInput;
import openfl.display.BitmapData;
import hx.core.Hxmaker;
import hx.display.Image;
import hx.display.DisplayObject;

/**
 * 混合模式滤镜
 */
class BlendModeFilter extends StageBitmapRenderFilter {
	public var displayImage:Image = new Image();

	override function init() {
		super.init();
		displayImage.data = new StageBitmapData();
	}

	/** 共享 Shader 可能已绑定另一个滤镜的纹理，只断开属于当前目标的绑定。 */
	private static function clearSampler(sampler:ShaderInput<BitmapData>, image:Image):Void {
		if (sampler != null && image != null && image.data != null && image.data.data != null && sampler.input == image.data.data.getTexture())
			sampler.input = null;
	}

	override function dispose():Void {
		if (displayImage.data != null && displayImage.data.data != null && render != null && (render.shader is MultiTextureShader))
			clearSampler(cast(render.shader, MultiTextureShader).uSampler1, displayImage);
		if (displayImage.data != null) {
			displayImage.data.dispose();
			displayImage.data = null;
		}
		super.dispose();
	}

	override function update(display:DisplayObject, dt:Float) {
		super.update(display, dt);
		// 渲染舞台的画面位图
		this.bitmapData.clear();
		Hxmaker.engine.renderer.renderToBitmapData(bitmapData);
		displayImage.data.clear();
		displayImage.data.draw(display);
		cast(this.render.shader, MultiTextureShader).uSampler1.input = displayImage.data.data.getTexture();
	}
}
