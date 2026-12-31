package hx.core;

import haxe.io.Bytes;
import hx.assets.Future;
import hx.assets.ModelAsset;
import hx.events.FutureErrorEvent;
import hx.formats.gltf.GlbParser;
import hx.formats.gltf.GltfData;
import hx.material3d.Texture3D;
import hx.net.RequestQueue;
import lime.graphics.Image;
import lime.math.Rectangle;

/** 复用请求队列，基础色图片解码完成后再交付模型。 */
class ModelFuture extends Future<ModelAsset, String> {
	public var surfaceMaps:Bool = false;

	override public function post():Void {
		RequestQueue.loadBytes(path, function(bytes:Bytes, failure:FutureErrorEvent):Void {
			if (failure != null) {
				errorValue(failure);
				return;
			}
			var data:GltfData;
			try {
				data = GlbParser.parse(bytes);
			} catch (error:Dynamic) {
				fail(error);
				return;
			}
			decode(data);
		});
	}

	private function fail(reason:Dynamic):Void {
		if (!isError && !isComplete) errorValue(FutureErrorEvent.create(FutureErrorEvent.LOAD_ERROR, -1, Std.string(reason), path));
	}

	private function decode(data:GltfData):Void {
		var images:Map<Int, Array<Int>> = [];
		var textures:Array<Texture3D> = [];
		var remaining:Int = 0;
		function requireTexture(index:Int):Void {
			if (index < 0) return;
			var id:Int = data.textures[index].source;
			if (!images.exists(id)) {
				images.set(id, []);
				remaining++;
			}
			if (images[id].indexOf(index) < 0) images[id].push(index);
		}
		for (mat in data.materials) {
			requireTexture(mat.baseColorTexture);
			if (surfaceMaps) {
				requireTexture(mat.metallicRoughnessTexture);
				requireTexture(mat.normalTexture);
				requireTexture(mat.occlusionTexture);
				requireTexture(mat.emissiveTexture);
			}
		}
		if (remaining == 0) {
			finish(data, textures);
			return;
		}
		for (id in images.keys()) {
			var slots:Array<Int> = images[id];
			Image.loadFromBytes(data.images[id].bytes).onError(fail).onComplete(function(image:Image):Void {
				if (isError) return;
				try {
					if (image == null) throw "GLB 内嵌图片解码失败";
					var pixels:Bytes = image.getPixels(new Rectangle(0, 0, image.width, image.height), RGBA32);
					#if (js && html5 && zygameui)
					// 宿主可禁用 Lime 的画布转换。仅在解码后的图片没有像素副本时读取原图。
					if (pixels == null && image.buffer != null && image.buffer.src != null) {
						var canvas:js.html.CanvasElement = js.Browser.document.createCanvasElement();
						canvas.width = image.width;
						canvas.height = image.height;
						var context:js.html.CanvasRenderingContext2D = canvas.getContext2d();
						context.drawImage(image.buffer.src, 0, 0);
						pixels = Bytes.ofData(context.getImageData(0, 0, image.width, image.height).data.buffer);
						canvas.width = canvas.height = 0;
					}
					#end
					for (index in slots) {
						var sampler:hx.formats.gltf.GltfData.GltfTextureData = data.textures[index];
						textures[index] = new Texture3D(image.width, image.height, pixels, sampler.wrapU, sampler.wrapV, sampler.smoothing, sampler.minFilter);
					}
				} catch (error:Dynamic) {
					fail(error);
					return;
				}
				if (--remaining == 0) finish(data, textures);
			});
		}
	}

	private function finish(data:GltfData, textures:Array<Texture3D>):Void {
		var model:ModelAsset;
		try {
			model = new ModelAsset(data, textures, surfaceMaps);
		} catch (error:Dynamic) {
			fail(error);
			return;
		}
		completeValue(model, path);
	}
}
