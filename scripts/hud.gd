class_name HUD
extends CanvasLayer

## Client-only, code-built HUD. It reads the latest server snapshot from
## Main; it never changes gameplay state.

var _status_label: Label
var _health_label: Label
var _progression_label: Label
var _mission_label: Label
var _message_label: Label
var _controls_label: Label
var _crosshair: Control
var _hitmarker: Label
var _damage_flash: ColorRect
var _message_timer := 0.0
var _hitmarker_timer := 0.0
var _damage_timer := 0.0


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.name = "HUDRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_status_label = _label(root, "Connecting...", Vector2(24, 18), Vector2(700, 24), 16, Color(0.75, 0.85, 1.0))
	_health_label = _label(root, "", Vector2(24, 48), Vector2(500, 30), 24, Color.WHITE)
	_progression_label = _label(root, "", Vector2(24, 84), Vector2(620, 72), 16, Color(0.8, 0.95, 1.0))
	_mission_label = _label(root, "", Vector2(24, 164), Vector2(640, 130), 18, Color(1.0, 0.88, 0.55))
	_message_label = _label(root, "", Vector2(0, 90), Vector2(0, 32), 22, Color(1.0, 0.95, 0.60))
	_message_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_controls_label = _label(root, "", Vector2(0, -48), Vector2(0, 36), 14, Color(0.8, 0.88, 1.0))
	_controls_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_controls_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_controls_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_controls_label.text = "WASD move  •  Mouse look  •  LMB fire  •  Shift sprint  •  Space jump  •  E interact  •  1 vitality  •  2 weapon"
	_build_crosshair(root)
	_build_feedback(root)
	set_status("Connecting...")


func _process(delta: float) -> void:
	if _message_timer >  0.0:
		_message_timer -= delta
		if _message_timer <=  0.0 and _message_label != null:
			_message_label.text = ""
	if _hitmarker_timer > 0.0:
		_hitmarker_timer -= delta
		if _hitmarker_timer <=  0.0 and _hitmarker != null:
			_hitmarker.visible = false
	if _damage_timer >  0.0:
		_damage_timer -= delta
		if _damage_flash != null:
			if _damage_timer <=  0.0:
				_damage_flash.visible = false
			else:
				var flash_color := _damage_flash.color
				flash_color.a = 0.28 * (_damage_timer / 0.28)
				_damage_flash.color = flash_color


func show_hitmarker(kill: bool) -> void:
	if _hitmarker == null:
		return
	_hitmarker.text = "KILL" if kill else "HIT"
	_hitmarker.add_theme_color_override("font_color", Color(1.0, 0.75, 0.25) if kill else Color.WHITE)
	_hitmarker.visible = true
	_hitmarker_timer = 0.22 if kill else 0.14


func show_damage(amount: int) -> void:
	if _damage_flash == null:
		return
	_damage_flash.visible = true
	_damage_flash.color = Color(0.8, 0.05, 0.05, clampf(0.12 + amount * 0.015, 0.12, 0.35))
	_damage_timer = 0.28


func _build_feedback(root: Control) -> void:
	_damage_flash = ColorRect.new()
	_damage_flash.name = "DamageFlash"
	_damage_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage_flash.visible = false
	root.add_child(_damage_flash)
	root.move_child(_damage_flash, 0)
	_hitmarker = _label(root, "", Vector2.ZERO, Vector2(120, 40), 24, Color.WHITE)
	_hitmarker.name = "Hitmarker"
	_hitmarker.set_anchors_preset(Control.PRESET_CENTER)
	_hitmarker.offset_left = -60
	_hitmarker.offset_right = 60
	_hitmarker.offset_top = -20
	_hitmarker.offset_bottom = 20
	_hitmarker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hitmarker.visible = false


func set_status(text: String) -> void:
	if _status_label != null:
		_status_label.text = text


func show_message(text: String, duration: float = 3.5) -> void:
	if _message_label != null:
		_message_label.text = text
	_message_timer = duration


func update_from_player(player: PlayerActor) -> void:
	if player == null:
		return
	if _health_label != null:
		_health_label.text = "HP  %d / %d%s" % [player.health, player.max_health, "  —  DOWN" if player.dead else ""]
		_health_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.40) if player.dead else Color.WHITE)
	if _progression_label != null:
		var data: Dictionary = player.progression_snapshot
		_progression_label.text = (
			"Money: %d    Vitality: %d    Weapon: %d    Damage: %d\n" % [
				int(data.get("money", 0)), int(data.get("vitality_level", 0)),
				int(data.get("weapon_level", 0)), int(data.get("weapon_damage", 25)),
			]
			+ "Missions complete: %d    Next vitality: %d    Next weapon: %d\n" % [
				int(data.get("completed_missions", 0)),
				100 * (int(data.get("vitality_level", 0)) + 1),
				100 * (int(data.get("weapon_level", 0)) + 1),
			]
			+ "Upgrades are bought at a mission terminal with [1] / [2]."
		)
	if _mission_label != null:
		var mission: Variant = player.progression_snapshot.get("active_mission", {})
		if mission is Dictionary and not (mission as Dictionary).is_empty():
			var definition := mission as Dictionary
			var progress := "  %d / %d" % [int(player.progression_snapshot.get("mission_progress", 0)), int(definition.get("target", 0))] \
				if str(definition.get("type", "")) == "kill" else ""
			_mission_label.text = "MISSION: %s%s\n%s\nReward: %d" % [
				str(definition.get("title", "Untitled")), progress,
				str(definition.get("description", "")), int(definition.get("reward", 0)),
			]
			if str(definition.get("type", "")) == "location":
				var objective: Variant = definition.get("position", null)
				if objective is Vector3:
					var distance: float = player.global_position.distance_to(objective)
					_mission_label.text += "\nDistance: %d m" % int(round(distance))
		elif int(player.progression_snapshot.get("completed_missions", 0)) >=  3:
			_mission_label.text = "All prototype missions complete. Thank you, human."
		else:
			_mission_label.text = "No active mission.\nUse a mission terminal [E] to accept one."
	if _crosshair != null:
		_crosshair.visible = not player.dead


func _build_crosshair(root: Control) -> void:
	_crosshair = Control.new()
	_crosshair.name = "Crosshair"
	_crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_crosshair)
	var vertical := ColorRect.new()
	vertical.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vertical.color = Color(1, 1, 1, 0.85)
	vertical.set_anchors_preset(Control.PRESET_CENTER)
	vertical.offset_left = -1
	vertical.offset_right = 1
	vertical.offset_top = -9
	vertical.offset_bottom = 9
	_crosshair.add_child(vertical)
	var horizontal := ColorRect.new()
	horizontal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	horizontal.color = Color(1, 1, 1, 0.85)
	horizontal.set_anchors_preset(Control.PRESET_CENTER)
	horizontal.offset_left = -9
	horizontal.offset_right = 9
	horizontal.offset_top = -1
	horizontal.offset_bottom = 1
	_crosshair.add_child(horizontal)


func _label(parent: Control, text: String, pos: Vector2, size: Vector2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.position = pos
	label.size = size
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label
