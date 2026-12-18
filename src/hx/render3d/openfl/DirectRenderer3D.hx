package hx.render3d.openfl;

import haxe.ds.ObjectMap;
import hx.display3d.Camera3D;
import hx.display3d.Mesh3D;
import hx.display3d.Scene3D;
import hx.geom.Matrix3D;
import hx.geometry3d.Geometry3D;
import hx.material3d.Material3D;
import hx.render3d.RenderQueue3D;
import hx.render3d.BatchMode3D;
import hx.render3d.SkinBatch3D;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLBuffer;
import hx.animation3d.SkinBinding3D;
import lime.utils.Float32Array;
import openfl.display.OpenGLRenderer;

/** 主帧缓冲前向绘制，两个队列共享着色器和矩阵暂存区。 */
class DirectRenderer3D {
	private var _gl:WebGLRenderContext;
	private var _bridge:OpenFLRenderBridge3D;
	private var _textures:TextureCache3D;
	private var _programs:Array<MeshProgram3D> = [null, null, null, null, null, null];
	private var _multiAvailable:Bool;
	private var _multiBatches:Int;
	private var _current:MeshProgram3D;
	private var _jointLimit:Int;
	private var _gpuDraws:Int;
	private var _cpuDraws:Int;
	private var _queue:RenderQueue3D = new RenderQueue3D();
	private var _material:Material3D;
	private var _viewProjection:Matrix3D = new Matrix3D();
	private var _mvp:Matrix3D = new Matrix3D();
	private var _values:Float32Array = new Float32Array(16);
	private var _buffers:ObjectMap<{}, GeometryBuffer3D> = new ObjectMap();
	private var _resident:Array<GeometryBuffer3D> = [];
	private var _bound:GeometryBuffer3D;
	private var _calls:Int;
	private var _triangles:Int;
	private var _frame:Int = 0;

	public function new(renderer:OpenGLRenderer) {
		_gl = renderer.gl;
		_bridge = new OpenFLRenderBridge3D(renderer);
		_textures = new TextureCache3D(_gl);
		var vectors:Int = _gl.getParameter(_gl.MAX_VERTEX_UNIFORM_VECTORS);
		_jointLimit = Std.int(Math.min(64, Math.max(0, (vectors - 8) / 4)));
		_multiAvailable = _gl.getParameter(_gl.MAX_TEXTURE_IMAGE_UNITS) >= SkinBatch3D.MAX_SLOTS;
	}

	public function render(scene:Scene3D, camera:Camera3D, clockwise:Bool):Void {
		var width:Int = _bridge.width;
		var height:Int = _bridge.height;
		if (width <= 0 || height <= 0 || !_bridge.isMainTarget()) return;
		camera.copyViewProjectionTo(_viewProjection, clockwise ? height / width : width / height, clockwise);
		_queue.collect(scene.root, _viewProjection);
		_calls = _triangles = _gpuDraws = _cpuDraws = _multiBatches = 0;
		_current = null;
		_bound = null;
		_material = null;
		_frame++;
		if (_queue.opaque.length + _queue.transparent.length > 0) submit(scene.batchMode);
		// 保留已上传且仅因离开视锥而被剔除的缓冲，避免来回移动相机时反复上传。
		for (mesh in _queue.culled) {
			if (mesh.material.texture != null) _textures.retain(mesh.material.texture, _frame);
			var key:{} = mesh.geometry;
			if (mesh.skinBinding != null && !canSkin(mesh.skinBinding)) key = mesh.skinBinding;
			var buffer:GeometryBuffer3D = _buffers.get(key);
			if (buffer != null) buffer.lastFrame = _frame;
			if (mesh.skinBatch != null && mesh.batchIndex == 0 && scene.batchMode != OFF) {
				var cpu:Bool = !canSkin(mesh.skinBinding);
				retainBatch(mesh.skinBatch, cpu);
				for (section in mesh.skinBatch.sections) retainBatch(section, cpu);
			}
		}
		collectUnused();
		_textures.collect(_frame);
		scene.stats.record(_calls, _triangles, _resident.length, _bridge.depthBits, _queue.culled.length, _queue.transparent.length, _textures.count, _gpuDraws,
			_cpuDraws, _queue.opaque.length + _queue.transparent.length, _multiBatches);
	}

	private function retainBatch(batch:SkinBatch3D, cpu:Bool):Void {
		var key:{} = batch.layout;
		if (cpu) key = batch;
		var buffer:GeometryBuffer3D = _buffers.get(key);
		if (buffer != null) buffer.lastFrame = _frame;
	}

	private function submit(mode:BatchMode3D):Void {
		_bridge.capture();
		try {
			_bridge.begin();
			drawOpaque(mode);
			if (_queue.transparent.length > 0) {
				_bridge.beginTransparent();
				for (mesh in _queue.transparent) drawMesh(mesh);
			}
		} catch (error:Dynamic) {
			_textures.restore();
			_bridge.restore();
			throw error;
		}
		_textures.restore();
		_bridge.restore();
	}

	private inline function canSkin(binding:SkinBinding3D):Bool {
		return binding.skin.gpuEnabled && binding.skin.matrices.length <= _jointLimit;
	}

	/** 先完成原始节点裁剪，再决定是否能使用整批顶点。透明队列不经过这里。 */
	private function drawOpaque(mode:BatchMode3D):Void {
		var queue:Array<Mesh3D> = _queue.opaque;
		var i:Int = 0;
		while (i < queue.length) {
			var mesh:Mesh3D = queue[i];
			var batch:SkinBatch3D = mesh.skinBatch;
			if (mode == OFF || batch == null) {
				drawMesh(mesh);
				i++;
				continue;
			}
			var first:Int = mesh.batchIndex;
			var count:Int = batch.runLength(queue, i, first);
			if (count == 0) {
				drawMesh(mesh);
				i++;
				continue;
			}
			var packed:Bool = batch.sections.length == 0 || (mode == MULTI_TEXTURE && _multiAvailable && batch.supportsMultiTexture());
			if (count == batch.parts.length) {
				if (packed) drawMesh(mesh, batch);
				else drawSections(batch);
			} else if (packed && canSkin(mesh.skinBinding) && _buffers.exists(batch.layout)) {
				// 已上传的静态蒙皮缓冲可直接跳过离屏部件，避免反复进出视锥时来回上传。
				drawMesh(mesh, batch, first, count);
			} else {
				for (part in 0...count) drawMesh(queue[i + part]);
			}
			i += count;
		}
	}

	private function drawSections(batch:SkinBatch3D):Void {
		for (section in batch.sections)
			drawMesh(section.parts[0], section.parts.length == 1 ? null : section);
	}

	private function drawMesh(mesh:Mesh3D, batch:SkinBatch3D = null, first:Int = 0, length:Int = 0):Void {
		var geometry:Geometry3D = mesh.geometry;
		var binding:SkinBinding3D = mesh.skinBinding;
		var gpu:Bool = binding != null && canSkin(binding);
		var textured:Bool = mesh.material.texture != null && geometry.uvs != null;
		var multi:Bool = batch != null && batch.sections.length > 0;
		var variant:Int = multi ? (gpu ? 5 : 4) : (textured ? 1 : 0) + (gpu ? 2 : 0);
		var program:MeshProgram3D = _programs[variant];
		if (program == null) {
			try {
				program = new MeshProgram3D(_gl, textured, gpu ? _jointLimit : 0, multi);
				_programs[variant] = program;
			} catch (error:Dynamic) {
				if (multi) {
					trace("[hxmaker] 多纹理程序不可用，改用同材质合批：" + error);
					_multiAvailable = false;
					drawSections(batch);
					return;
				}
				if (!gpu) throw error;
				// 某些驱动虽报告足够的 uniform 数量，却不允许矩阵数组动态索引。
				trace("[hxmaker] 骨骼着色器不可用，回退 CPU 蒙皮：" + error);
				_jointLimit = 0;
				drawMesh(mesh, batch);
				return;
			}
		}
		if (_current != program) {
			program.bind();
			_current = program;
			_bound = null;
			_material = null;
			_bridge.layout(1 + (textured ? 1 : 0) + (gpu ? 2 : 0));
		}
		var cpu:Bool = binding != null && !gpu;
		var partCount:Int = length > 0 ? length : batch == null ? 1 : batch.parts.length;
		var key:{} = geometry;
		if (batch != null) key = batch.layout;
		if (gpu) {
			program.skin(binding.skin);
			_gpuDraws += partCount;
		} else if (binding != null) {
			key = binding;
			if (batch != null) key = batch;
			_cpuDraws += partCount;
		}
		var buffer:GeometryBuffer3D = _buffers.get(key);
		if (buffer == null) buffer = upload(key, mesh, batch, cpu, multi);
		else if (_bound != buffer) _gl.bindBuffer(_gl.ARRAY_BUFFER, buffer.handle);
		if (_bound != buffer) {
			_bound = buffer;
			buffer.lastFrame = _frame;
			var stride:Int = buffer.stride * 4;
			_gl.vertexAttribPointer(0, 4, _gl.FLOAT, false, stride, 0);
			if (textured) _gl.vertexAttribPointer(1, multi ? 3 : 2, _gl.FLOAT, false, stride, 16);
			if (gpu) {
				_gl.vertexAttribPointer(textured ? 2 : 1, 4, _gl.FLOAT, false, stride, stride - 32);
				_gl.vertexAttribPointer(textured ? 3 : 2, 4, _gl.FLOAT, false, stride, stride - 16);
			}
		}
		if (cpu && buffer.version != binding.skin.version) {
			var dst:Int = 0;
			for (part in 0...partCount) {
				var member:Mesh3D = batch == null ? mesh : batch.parts[part];
				var vertices:Array<Float> = member.skinBinding.vertices();
				for (i in 0...member.geometry.vertexCount) {
					var src:Int = i * 4;
					for (j in 0...3) buffer.dynamicData[dst + j] = vertices[src + j];
					dst += buffer.stride;
				}
			}
			_gl.bufferSubData(_gl.ARRAY_BUFFER, 0, buffer.dynamicData);
			buffer.version = binding.skin.version;
		}
		_mvp.copyRawDataFrom(mesh.updateWorld().rawData);
		_mvp.append(_viewProjection);
		for (i in 0...16) _values[i] = _mvp.rawData[i];
		program.matrix(_values);
		if (multi) {
			program.materials(batch.materials);
			for (slot in 0...batch.materials.length) _textures.bind(batch.materials[slot].texture, _frame, slot);
			_multiBatches++;
		} else if (_material != mesh.material) {
			_material = mesh.material;
			program.material(_material);
			if (textured) _textures.bind(_material.texture, _frame);
		}
		var start:Int = length > 0 ? batch.layout.offsets[first] : 0;
		var count:Int = length > 0 ? batch.layout.offsets[first + length] - start : buffer.count;
		_gl.drawArrays(_gl.TRIANGLES, start, count);
		_calls++;
		_triangles += Std.int(count / 3);
	}

	/** 首次上传时按布局直接写入最终交错缓冲，不创建合并后的场景对象或网格副本。 */
	private function upload(key:{}, mesh:Mesh3D, batch:SkinBatch3D, cpu:Bool, multi:Bool):GeometryBuffer3D {
		var geometry:Geometry3D = mesh.geometry;
		var stride:Int = 4 + (geometry.uvs == null ? 0 : 2) + (multi ? 1 : 0) + (cpu || geometry.influences == null ? 0 : 8);
		var count:Int = batch == null ? geometry.vertexCount : batch.layout.vertexCount;
		var values:Float32Array = new Float32Array(count * stride);
		var offset:Int = 0;
		var partCount:Int = batch == null ? 1 : batch.parts.length;
		for (part in 0...partCount) {
			var member:Mesh3D = batch == null ? mesh : batch.parts[part];
			var source:Geometry3D = member.geometry;
			var uv:Array<Float> = source.uvs;
			var weights:Array<Float> = cpu ? null : source.influences;
			var vertices:Array<Float> = cpu ? member.skinBinding.vertices() : source.getVertexData();
			var slot:Int = multi ? batch.layout.slots[part] : 0;
			for (i in 0...source.vertexCount) {
				for (j in 0...4) values[offset++] = vertices[i * 4 + j];
				if (uv != null) {
					values[offset++] = uv[i * 2];
					values[offset++] = uv[i * 2 + 1];
					if (multi) values[offset++] = slot;
				}
				if (weights != null) for (j in 0...8) values[offset++] = weights[i * 8 + j];
			}
		}
		var handle:GLBuffer = _gl.createBuffer();
		if (handle == null) throw "无法创建三维顶点缓冲";
		var buffer:GeometryBuffer3D = {
			key: key, handle: handle, lastFrame: _frame, stride: stride, count: count,
			dynamicData: cpu ? values : null, version: cpu ? mesh.skinBinding.skin.version : -1
		};
		_resident.push(buffer);
		_buffers.set(key, buffer);
		_gl.bindBuffer(_gl.ARRAY_BUFFER, handle);
		_gl.bufferData(_gl.ARRAY_BUFFER, values, cpu ? _gl.DYNAMIC_DRAW : _gl.STATIC_DRAW);
		return buffer;
	}

	/** 共享网格按最后可见帧回收。倒序交换删除，不在每帧创建迭代器。 */
	private function collectUnused():Void {
		var i:Int = _resident.length;
		while (i > 0) {
			var buffer:GeometryBuffer3D = _resident[--i];
			if (buffer.lastFrame == _frame) continue;
			_gl.deleteBuffer(buffer.handle);
			_buffers.remove(buffer.key);
			var last:GeometryBuffer3D = _resident.pop();
			if (i < _resident.length) _resident[i] = last;
		}
	}

	public function dispose():Void {
		if (!_gl.isContextLost()) {
			_bridge.dispose();
			for (buffer in _resident) _gl.deleteBuffer(buffer.handle);
			_textures.collect(-1);
			for (program in _programs) if (program != null) program.dispose();
		}
		_current = null;
		_programs.resize(0);
		_bound = null;
		_resident.resize(0);
		_buffers.clear();
	}
}

private typedef GeometryBuffer3D = {
	var key:{};
	var stride:Int;
	var count:Int;
	var dynamicData:Float32Array;
	var version:Int;
	var handle:GLBuffer;
	var lastFrame:Int;
}
