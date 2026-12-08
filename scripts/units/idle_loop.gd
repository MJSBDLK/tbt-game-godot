## IdleLoop — plays a unit's idle strip on the map, looping, on the tag
## exporter's per-frame durations (the sidecar's frame_durations_ms, read the
## way ClipPlayer reads a clip's). A one-frame idle just stands.
##
## Shares the sprite with ClipPlayer by texture: a clip swaps in its own strip,
## and the loop leaves a sprite showing any texture but its idle strip alone.
## The clip's tail restores idle (Unit._load_character_sprite), which calls
## play() again.
##
## Holds instead of stepping while:
##   - `still`: the unit has acted (Unit._apply_acted_look). It stands on the
##     stance frame, a stillness that reads as "done" beside the grey.
##   - the End Turn warning's rings trace the sprite (a SilhouetteCallToAction
##     child): their outline is the frame they started on.
## Each sprite starts at its own point in the cycle, so a squad of Grunts
## doesn't bob in lockstep.
class_name IdleLoop
extends Node


## Frames per second for an idle strip whose sidecar has no timings.
const FALLBACK_FPS: int = 4
## Floor on a frame's duration, so a zero in a sidecar can't spin the loop.
const SHORTEST_FRAME_SECONDS: float = 0.016

var sprite: Sprite2D = null
## Stand on the stance frame and stop stepping.
var still: bool = false:
	set(value):
		still = value
		if still and _owns_sprite():
			_frame = 0
			_time_in_frame = 0.0
			_show_frame()

var _strip: Texture2D = null
var _durations_s: Array[float] = []
var _frame: int = 0
var _time_in_frame: float = 0.0


func _init(target_sprite: Sprite2D = null) -> void:
	sprite = target_sprite
	name = "IdleLoop"


## Stand `sprite` on the idle `strip` (loaded from `sheet_path`, whose sidecar
## holds the timings) and loop it. `start_seconds` is where in the cycle to
## begin; below 0, a point of the sprite's own.
func play(strip: Texture2D, sheet_path: String, start_seconds: float = -1.0) -> void:
	if sprite == null or strip == null:
		return
	var frames: int = frame_count(strip)
	sprite.texture = strip
	if frames <= 1:
		_strip = null
		sprite.region_enabled = false
		return
	_strip = strip
	_durations_s.clear()
	var playback: Dictionary = ClipPlayer.resolve_playback(sheet_path, {"fps": FALLBACK_FPS}, frames)
	for seconds: float in playback["durations_s"]:
		_durations_s.append(maxf(seconds, SHORTEST_FRAME_SECONDS))
	_frame = 0
	_time_in_frame = 0.0
	sprite.region_enabled = true
	if not still:
		_advance(start_seconds if start_seconds >= 0.0 else _own_start_seconds())
	_show_frame()


## How many frames the idle PNG holds: a strip of square frames left to
## right, or one frame (SpriteSidecar.idle_frame_rect's rule).
static func frame_count(strip: Texture2D) -> int:
	var size := Vector2i(strip.get_width(), strip.get_height())
	var stance: Rect2i = SpriteSidecar.idle_frame_rect(size)
	@warning_ignore("integer_division")
	return size.x / stance.size.x if stance.size != size else 1


func current_frame() -> int:
	return _frame


func _process(delta: float) -> void:
	if not _owns_sprite() or still or sprite.has_node(SilhouetteCallToAction.NODE_NAME):
		return
	if _advance(delta):
		_show_frame()


## Step the clock `seconds` forward; true when the frame changed.
func _advance(seconds: float) -> bool:
	var stepped := false
	_time_in_frame += seconds
	while _time_in_frame >= _durations_s[_frame]:
		_time_in_frame -= _durations_s[_frame]
		_frame = (_frame + 1) % _durations_s.size()
		stepped = true
	return stepped


## A point in the cycle fixed per sprite: different copies, same every replay.
func _own_start_seconds() -> float:
	var cycle := 0.0
	for seconds: float in _durations_s:
		cycle += seconds
	var share_of_cycle: float = float(hash(sprite.get_instance_id()) % 1000) / 1000.0
	return share_of_cycle * cycle


func _owns_sprite() -> bool:
	return _strip != null and sprite != null and sprite.texture == _strip


func _show_frame() -> void:
	var frame_width: float = float(_strip.get_width()) / _durations_s.size()
	sprite.region_rect = Rect2(_frame * frame_width, 0.0, frame_width, float(_strip.get_height()))
