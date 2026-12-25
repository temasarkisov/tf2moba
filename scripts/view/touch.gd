class_name Touch
extends RefCounted
## Is this the phone version? It is the same game with the same rules: only the controls and the screens are different.
## Test it on a computer with:  godot --path . -- --touch

const SCREEN := Vector2i(1280, 720)   # smaller than on a computer, so everything on it is bigger
const ZOOM := 0.85                    # with this screen a phone shows about the same part of the map as a computer


static func on() -> bool:
	return OS.has_feature("mobile") or OS.get_cmdline_user_args().has("--touch")


static func prepare(tree: SceneTree) -> void:
	tree.root.content_scale_size = SCREEN
	tree.quit_on_go_back = false              # main.gd decides what the back button does
	Engine.max_fps = 60                       # more would only warm the phone and empty the battery
	Input.emulate_touch_from_mouse = true     # a mouse on a tablet, or a test on a computer


## Parts of the screen that a camera hole or a round corner covers: x = left, y = right.
static func edges(c: CanvasItem) -> Vector2:
	if not OS.has_feature("mobile"):
		return Vector2.ZERO
	var whole := Vector2(DisplayServer.window_get_size())
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if whole.x <= 0.0 or safe.size.x <= 0.0:
		return Vector2.ZERO
	var k := c.get_viewport_rect().size.x / whole.x
	return Vector2(clampf(safe.position.x * k, 0.0, 120.0), clampf((whole.x - safe.end.x) * k, 0.0, 120.0))
