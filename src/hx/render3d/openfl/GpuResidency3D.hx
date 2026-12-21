package hx.render3d.openfl;

import hx.render3d.GpuCachePolicy3D;
import hx.render3d.RenderStats3D;
import haxe.ds.ArraySort;

/**
 * 按实际提交时间统一处理几何、纹理和实例流。每个逻辑资源只登记一次。
 * 先确定本帧不可淘汰的工作集，预算不足时才排序，最后由各自的缓存释放句柄。
 */
class GpuResidency3D {
	private var _policy:GpuCachePolicy3D;
	private var _frame:Int;
	private var _used:Int;
	private var _idle:Int;
	private var _activeBytes:Float;
	private var _idleBytes:Float;
	private var _expired:Int;
	private var _candidates:Array<Resident3D> = [];
	#if hxmaker_3d_profile
	private var _stats:RenderStats3D;
	#if (js && html5)
	private var _seen:js.lib.WeakSet;
	#end
	#end

	public function new() {
		#if (hxmaker_3d_profile && js && html5)
		if (js.Syntax.code("typeof WeakSet !== 'undefined'")) _seen = new js.lib.WeakSet();
		#end
	}

	public function begin(frame:Int, policy:GpuCachePolicy3D, stats:RenderStats3D):Void {
		_frame = frame;
		_policy = policy;
		_used = _idle = _expired = 0;
		_activeBytes = _idleBytes = 0;
		#if hxmaker_3d_profile
		_stats = stats;
		#if (js && html5)
		stats.profile.reuploadTracking = _seen != null;
		#end
		#end
	}

	public function track(entry:Resident3D, key:{}):Void {
		#if hxmaker_3d_profile
		if (entry.createdFrame == _frame) {
			_stats.profile.createdResources++;
			#if (js && html5)
			if (_seen != null) {
				if (_seen.has(key)) _stats.profile.reuploads++;
				else _seen.add(key);
			}
			#end
		}
		#end
		if (entry.lastFrame == _frame) {
			_used++;
			_activeBytes += entry.byteSize;
			return;
		}
		if (_policy == null) {
			if (entry.keepFrame != _frame) { _expired++; return; }
		} else {
			if (_frame - entry.lastFrame > _policy.idleFrames) { _expired++; return; }
			entry.keepFrame = _frame;
			_candidates.push(entry);
		}
		_idle++;
		_idleBytes += entry.byteSize;
	}

	private static function oldest(a:Resident3D, b:Resident3D):Int {
		if (a.lastFrame != b.lastFrame) return a.lastFrame < b.lastFrame ? -1 : 1;
		// 同帧先释放较大的条目，减少驱动删除次数。
		return a.byteSize > b.byteSize ? -1 : a.byteSize < b.byteSize ? 1 : 0;
	}

	public function finish(stats:RenderStats3D, reserved:Float):Void {
		_activeBytes += reserved;
		var evicted:Int = 0;
		var excess:Float = 0;
		if (_policy != null) {
			var remaining:Float = _policy.budgetBytes - _activeBytes;
			excess = Math.max(0, -remaining);
			if (_idleBytes > remaining && _idle > 0) {
				if (remaining > 0 && _idle > 1) ArraySort.sort(_candidates, oldest);
				for (entry in _candidates) {
					if (_idleBytes <= remaining) break;
					entry.keepFrame = -1;
					_idleBytes -= entry.byteSize;
					evicted++;
				}
			}
			_candidates.resize(0);
		}
		stats.recordResidency(_used, _idle - evicted, _activeBytes, _idleBytes, excess, evicted);
		#if hxmaker_3d_profile
		stats.profile.releasedResources += _expired + evicted;
		#end
	}
}

/** lastFrame 只记录实际使用，keepFrame 只用于本次回收决策。 */
typedef Resident3D = {
	var lastFrame:Int;
	var keepFrame:Int;
	var createdFrame:Int;
	var byteSize:Float;
}
