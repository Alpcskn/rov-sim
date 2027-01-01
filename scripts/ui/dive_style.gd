extends RefCounted
## Cockpit surfaces only. The hangar and pause menu use their own theme.
const PANEL := Color("102331e3")
const BAR := Color("10202eee")
const EDGE := Color("a1cadc36")
const READOUT := Color("234254fa")
const ACTION_COLORS := {
	"dark": Color("334856e8"), "red": Color("8a3642"), "green": Color("186958"),
	"slate": Color("b64950"), "charcoal": Color("923c47")
}

static func panel(fill: Color, radius: int, padding := 0, edge := Color.TRANSPARENT, shadow := false) -> StyleBoxFlat:
	var box := CockpitTheme.make_panel_style(fill,edge,1 if edge.a>0 else 0,radius,padding)
	box.corner_detail = 10
	box.anti_aliasing = true
	if shadow:
		box.shadow_color = Color("04111c4c")
		box.shadow_size = 5
		box.shadow_offset = Vector2(0,2)
	return box

static func _button_box(color: Color, state: String) -> StyleBoxFlat:
	match state:
		"hover": color = color.lightened(.13)
		"pressed","hover_pressed": color = color.darkened(.20)
		"disabled": color = Color("273946b0")
	var box := panel(color,9,8)
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	return box

static func controls() -> Theme:
	var theme := CockpitTheme.get_theme().duplicate() as Theme
	for state in ["normal","hover","pressed","hover_pressed","disabled"]:
		var box := _button_box(ACTION_COLORS.dark,state)
		for type in ["Button","OptionButton","MenuButton"]:
			theme.set_stylebox(state,type,box)
	theme.set_stylebox("panel","TabContainer",panel(Color("182f3e"),10,7))
	return theme

static func action(button: Button, variant: String) -> void:
	# Arm and power states are checked every frame, but rarely change.
	if button.get_meta("dive_variant","") == variant:
		return
	button.set_meta("dive_variant",variant)
	for state in ["normal","hover","pressed","hover_pressed"]:
		button.add_theme_stylebox_override(state,_button_box(ACTION_COLORS[variant],state))
	button.add_theme_color_override("font_color",CockpitTheme.TEXT_ON_DARK)
