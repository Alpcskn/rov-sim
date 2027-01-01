class_name CockpitTheme
extends RefCounted

## Unified Deep-Ocean Glassmorphic + Ice-Blue + Amber-Gold + Sea-Emerald Design System
##   - Translucent deep-ocean navy panels (#0D1B2A) with crisp 1px ice-blue hairlines (#3A6C8E)
##   - Architectural corner brackets & subtle cyan header bars for high-tech marine clarity
##   - Warm amber-gold for primary launch CTAs and active tab/item selections
##   - Luminous sea-emerald for ready/equipped states and refined crimson strictly for warnings/danger

const BG_OBSIDIAN := Color(0.028, 0.062, 0.104, 0.94)      # Deep Ocean Navy Top/Bottom Bar
const BG_GLASS := Color(0.048, 0.098, 0.156, 0.90)         # Translucent Ocean Glass Main Panel
const BG_GLASS_DEEP := Color(0.026, 0.056, 0.096, 0.94)    # Recessed Ocean Instrument Backing
const BG_PLOT := Color(0.024, 0.054, 0.092, 0.98)          # Deep Blueprint Plot / Gauge Surface
const BG_ELEVATED := Color(0.074, 0.142, 0.214, 0.88)      # Ocean Glass Option Card / Button
const BG_HOVER := Color(0.118, 0.216, 0.312, 0.94)         # Luminous Ice-Navy Hover Surface
const BG_PRESSED := Color(0.320, 0.230, 0.100, 0.96)       # Warm Amber-Gold Press Feedback
const BG_CHARCOAL := Color(0.088, 0.215, 0.310, 0.94)      # Luminous Deep-Cyan Active Branch / Tab

const GREEN_BRIGHT := Color(0.24, 0.88, 0.63, 1.0)         # Sea-Emerald Active / Ready
const GREEN_MID := Color(0.16, 0.70, 0.50, 1.0)            # Sea-Emerald Border / Indicator
const GREEN_DIM := Color(0.14, 0.36, 0.34, 0.90)           # Subtle Teal Hairline
const GREEN_HUD := Color(0.24, 0.90, 0.64, 0.95)           # Clean HUD Vector Accent

const RED_BRIGHT := Color(0.96, 0.42, 0.44, 1.0)           # Refined Crimson Warning / Fault / CoG
const RED_MID := Color(0.78, 0.26, 0.29, 0.95)             # Crimson Hairline
const RED_DIM := Color(0.45, 0.18, 0.22, 0.85)

const AMBER_WARN := Color(0.98, 0.78, 0.38, 1.0)           # Warm Amber-Gold Warning / Accent
const TEXT_PRIMARY := Color(0.94, 0.97, 1.0, 1.0)          # Crisp Ice-White Primary Ink
const TEXT_SECONDARY := Color(0.68, 0.79, 0.88, 1.0)       # Calm Ice-Blue Secondary Ink
const TEXT_MUTED := Color(0.46, 0.58, 0.68, 1.0)
const TEXT_ON_DARK := Color(0.99, 1.0, 1.0, 1.0)
const BORDER_SUBTLE := Color(0.242, 0.455, 0.608, 0.82)    # 1px Ice-Blue Architectural Border
const ACCENT_SLATE := Color(0.34, 0.84, 0.97, 1.0)         # Crisp Holographic Cyan Focus & Accent Bar

# Deep-Ocean Glassmorphic + Ice-Blue + Amber-Gold Design Tokens (Main Menu & Workshop)
const OCEAN_BG_PANEL := Color(0.050, 0.104, 0.164, 0.88)
const OCEAN_BG_DEEP := Color(0.028, 0.062, 0.106, 0.93)
const OCEAN_BG_CARD := Color(0.076, 0.146, 0.218, 0.86)
const OCEAN_BG_CARD_HOVER := Color(0.118, 0.216, 0.310, 0.94)
const OCEAN_BORDER := Color(0.245, 0.458, 0.610, 0.84)
const OCEAN_CYAN := Color(0.34, 0.84, 0.97, 1.0)
const OCEAN_EMERALD := Color(0.24, 0.88, 0.63, 1.0)
const OCEAN_GOLD := Color(0.84, 0.60, 0.22, 1.0)
const OCEAN_GOLD_BRIGHT := Color(0.98, 0.78, 0.38, 1.0)
const OCEAN_TEXT := Color(0.94, 0.97, 1.0, 1.0)
const OCEAN_TEXT_DIM := Color(0.68, 0.78, 0.86, 1.0)

static var _cached_theme: Theme = null
static var _cached_font: Font = null
static var _icon_cache: Dictionary = {}


static func get_ui_font() -> Font:
	if _cached_font != null:
		return _cached_font
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Segoe UI", "Bahnschrift", "DejaVu Sans", "Arial"])
	sf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	sf.hinting = TextServer.HINTING_LIGHT
	_cached_font = sf
	return _cached_font


static func get_theme() -> Theme:
	if _cached_theme != null:
		return _cached_theme

	var t := Theme.new()
	t.default_font = get_ui_font()
	t.default_font_size = 12

	# Panels (Deep Ocean Glass, 1px Ice-Blue border)
	var sb_panel := make_panel_style(BG_OBSIDIAN, BORDER_SUBTLE, 1, 6, 8)
	t.set_stylebox("panel", "PanelContainer", sb_panel)
	t.set_stylebox("panel", "Panel", sb_panel)

	# Buttons (Ocean Glass Card + Cyan Hover Edge + Amber Press)
	var btn_norm := make_panel_style(BG_ELEVATED, BORDER_SUBTLE, 1, 5, 7)
	btn_norm.content_margin_top = 4
	btn_norm.content_margin_bottom = 4
	var btn_hov := make_panel_style(BG_HOVER, OCEAN_CYAN, 1, 5, 7)
	btn_hov.content_margin_top = 4
	btn_hov.content_margin_bottom = 4
	var btn_prs := make_panel_style(BG_PRESSED, OCEAN_GOLD_BRIGHT, 1, 5, 7)
	btn_prs.content_margin_top = 4
	btn_prs.content_margin_bottom = 4
	var btn_dis := make_panel_style(Color(0.036, 0.074, 0.118, 0.72), Color(0.16, 0.29, 0.40, 0.55), 1, 5, 7)
	btn_dis.content_margin_top = 4
	btn_dis.content_margin_bottom = 4
	var btn_foc := StyleBoxEmpty.new()

	for cls in ["Button", "OptionButton", "MenuButton", "ColorPickerButton"]:
		t.set_stylebox("normal", cls, btn_norm)
		t.set_stylebox("hover", cls, btn_hov)
		t.set_stylebox("pressed", cls, btn_prs)
		t.set_stylebox("disabled", cls, btn_dis)
		t.set_stylebox("focus", cls, btn_foc)
		t.set_color("font_color", cls, TEXT_PRIMARY)
		t.set_color("font_hover_color", cls, TEXT_ON_DARK)
		t.set_color("font_pressed_color", cls, Color(1.0, 0.96, 0.86, 1.0))
		t.set_color("font_disabled_color", cls, TEXT_MUTED)
		t.set_color("icon_normal_color", cls, TEXT_PRIMARY)

	# Labels
	t.set_color("font_color", "Label", TEXT_PRIMARY)
	t.set_color("default_color", "RichTextLabel", TEXT_PRIMARY)

	# CheckBox
	var cb_empty := StyleBoxEmpty.new()
	var cb_hov := make_panel_style(Color(0.09, 0.18, 0.27, 0.82), OCEAN_CYAN, 1, 4, 3)
	t.set_stylebox("normal", "CheckBox", cb_empty)
	t.set_stylebox("pressed", "CheckBox", cb_empty)
	t.set_stylebox("hover", "CheckBox", cb_hov)
	t.set_stylebox("hover_pressed", "CheckBox", cb_hov)
	t.set_stylebox("focus", "CheckBox", btn_foc)
	t.set_color("font_color", "CheckBox", TEXT_PRIMARY)
	t.set_color("font_hover_color", "CheckBox", OCEAN_CYAN)
	t.set_color("font_pressed_color", "CheckBox", TEXT_ON_DARK)
	t.set_color("font_hover_pressed_color", "CheckBox", OCEAN_CYAN)

	# LineEdit / SpinBox input
	var edit_n := make_panel_style(Color(0.025, 0.058, 0.098, 0.96), BORDER_SUBTLE, 1, 4, 6)
	var edit_f := make_panel_style(Color(0.032, 0.076, 0.130, 0.98), OCEAN_CYAN, 1, 4, 6)
	t.set_stylebox("normal", "LineEdit", edit_n)
	t.set_stylebox("focus", "LineEdit", edit_f)
	t.set_color("font_color", "LineEdit", TEXT_PRIMARY)
	t.set_color("caret_color", "LineEdit", OCEAN_CYAN)
	t.set_color("selection_color", "LineEdit", Color(0.24, 0.68, 0.88, 0.36))

	# ItemList
	var list_bg := make_panel_style(Color(0.024, 0.054, 0.092, 0.94), BORDER_SUBTLE, 1, 5, 4)
	var list_sel := make_panel_style(Color(0.11, 0.28, 0.40, 0.96), OCEAN_CYAN, 1, 4, 4)
	list_sel.border_width_left = 3
	t.set_stylebox("panel", "ItemList", list_bg)
	t.set_stylebox("selected", "ItemList", list_sel)
	t.set_stylebox("selected_focus", "ItemList", list_sel)
	t.set_color("font_color", "ItemList", TEXT_PRIMARY)
	t.set_color("font_selected_color", "ItemList", TEXT_ON_DARK)

	# PopupMenu (OptionButton dropdowns)
	var pop_bg := make_panel_style(Color(0.038, 0.082, 0.136, 0.98), OCEAN_BORDER, 1, 6, 6)
	var pop_hov := make_panel_style(Color(0.11, 0.26, 0.38, 0.98), OCEAN_CYAN, 1, 4, 4)
	t.set_stylebox("panel", "PopupMenu", pop_bg)
	t.set_stylebox("hover", "PopupMenu", pop_hov)
	t.set_color("font_color", "PopupMenu", TEXT_PRIMARY)
	t.set_color("font_hover_color", "PopupMenu", TEXT_ON_DARK)

	# ProgressBar
	var pb_bg := make_panel_style(Color(0.024, 0.056, 0.098, 0.94), Color(0.18, 0.36, 0.48, 0.72), 1, 3, 0)
	var pb_fill := make_panel_style(OCEAN_CYAN, Color(0.56, 0.92, 1.0, 1.0), 1, 3, 0)
	t.set_stylebox("background", "ProgressBar", pb_bg)
	t.set_stylebox("fill", "ProgressBar", pb_fill)

	# HSlider
	var sl_bg := StyleBoxFlat.new()
	sl_bg.bg_color = Color(0.024, 0.056, 0.098, 0.94)
	sl_bg.border_color = BORDER_SUBTLE
	sl_bg.set_border_width_all(1)
	sl_bg.set_corner_radius_all(3)
	sl_bg.content_margin_top = 3
	sl_bg.content_margin_bottom = 3
	var sl_fill := StyleBoxFlat.new()
	sl_fill.bg_color = Color(0.22, 0.68, 0.86, 1.0)
	sl_fill.set_corner_radius_all(3)
	var sl_fill_hi := StyleBoxFlat.new()
	sl_fill_hi.bg_color = OCEAN_CYAN
	sl_fill_hi.set_corner_radius_all(3)
	t.set_stylebox("slider", "HSlider", sl_bg)
	t.set_stylebox("grabber_area", "HSlider", sl_fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", sl_fill_hi)
	t.set_stylebox("focus", "HSlider", btn_foc)

	# TabContainer
	var tab_panel := make_panel_style(BG_OBSIDIAN, BORDER_SUBTLE, 1, 6, 8)
	var tab_sel := make_panel_style(Color(0.30, 0.22, 0.10, 0.96), OCEAN_GOLD_BRIGHT, 1, 4, 8)
	tab_sel.border_width_top = 2
	var tab_unsel := make_panel_style(Color(0.048, 0.098, 0.156, 0.86), BORDER_SUBTLE, 1, 4, 8)
	t.set_stylebox("panel", "TabContainer", tab_panel)
	t.set_stylebox("tab_selected", "TabContainer", tab_sel)
	t.set_stylebox("tab_unselected", "TabContainer", tab_unsel)
	t.set_stylebox("tab_hovered", "TabContainer", btn_hov)
	t.set_stylebox("tab_focus", "TabContainer", btn_foc)
	t.set_color("font_selected_color", "TabContainer", Color(1.0, 0.95, 0.80, 1.0))
	t.set_color("font_unselected_color", "TabContainer", TEXT_SECONDARY)

	# ScrollBar
	var sc_grab := make_panel_style(Color(0.18, 0.36, 0.50, 0.92), Color(0.28, 0.54, 0.72, 0.92), 1, 4, 0)
	var sc_grab_h := make_panel_style(Color(0.24, 0.62, 0.82, 0.96), OCEAN_CYAN, 1, 4, 0)
	var sc_bg := make_panel_style(Color(0.022, 0.048, 0.082, 0.85), Color(0.14, 0.28, 0.40, 0.50), 0, 3, 0)
	for scls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", scls, sc_bg)
		t.set_stylebox("grabber", scls, sc_grab)
		t.set_stylebox("grabber_highlight", scls, sc_grab_h)
		t.set_stylebox("grabber_pressed", scls, sc_grab_h)

	# Separator
	var sep := StyleBoxFlat.new()
	sep.bg_color = Color(0.24, 0.48, 0.64, 0.52)
	sep.content_margin_top = 1
	sep.content_margin_bottom = 1
	t.set_stylebox("separator", "HSeparator", sep)

	_cached_theme = t
	return _cached_theme


static func make_panel_style(
	bg: Color = BG_GLASS,
	border: Color = BORDER_SUBTLE,
	border_w: int = 1,
	radius: int = 6,
	margin: int = 6
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	return sb


static func style_action_button(btn: Button, variant: String = "green") -> void:
	## Unified Deep-Ocean Glass Button System:
	##   - "gold"     : Warm Amber-Gold Primary Launch CTA
	##   - "green"    : Luminous Sea-Emerald (Start / Auto-Balance / Ready CTA)
	##   - "red"      : Refined Architectural Crimson Glass (Quit / Close / Danger)
	##   - "charcoal" : Luminous Deep-Cyan Glass (Expanded Branch Header / Studio Tab)
	##   - "slate"    : Warm Amber-Gold Active Highlight (Selected Option / Active Leaf!)
	##   - "dark"     : Translucent Ocean-Navy Card (Default Inactive Option)
	var bg_n: Color
	var brd_n: Color
	var bg_h: Color
	var brd_h: Color
	var f_col: Color
	var f_hov: Color = Color(1.0, 1.0, 1.0, 1.0)
	var left_accent: Color = Color(0, 0, 0, 0)
	var bw: int = 1

	if variant == "gold":
		bg_n = Color(0.32, 0.23, 0.10, 0.94)
		brd_n = OCEAN_GOLD_BRIGHT
		bg_h = Color(0.46, 0.33, 0.13, 0.98)
		brd_h = Color(1.0, 0.86, 0.50, 1.0)
		f_col = Color(1.0, 0.96, 0.86, 1.0)
		bw = 2
	elif variant == "red":
		bg_n = Color(0.30, 0.10, 0.13, 0.92)
		brd_n = Color(0.86, 0.34, 0.38, 0.90)
		bg_h = Color(0.44, 0.14, 0.17, 0.96)
		brd_h = Color(0.98, 0.48, 0.50, 1.0)
		f_col = Color(0.99, 0.95, 0.96, 1.0)
	elif variant == "green":
		bg_n = Color(0.08, 0.32, 0.24, 0.94)
		brd_n = OCEAN_EMERALD
		bg_h = Color(0.12, 0.42, 0.31, 0.98)
		brd_h = Color(0.42, 0.96, 0.74, 1.0)
		f_col = Color(0.94, 1.0, 0.97, 1.0)
	elif variant == "slate":
		bg_n = Color(0.28, 0.21, 0.09, 0.95)
		brd_n = OCEAN_GOLD_BRIGHT
		bg_h = Color(0.38, 0.28, 0.12, 0.98)
		brd_h = Color(1.0, 0.86, 0.50, 1.0)
		f_col = Color(1.0, 0.96, 0.84, 1.0)
		left_accent = OCEAN_GOLD_BRIGHT
	elif variant == "charcoal":
		bg_n = Color(0.08, 0.22, 0.32, 0.94)
		brd_n = OCEAN_CYAN
		bg_h = Color(0.12, 0.30, 0.42, 0.98)
		brd_h = Color(0.54, 0.92, 1.0, 1.0)
		f_col = Color(0.96, 0.99, 1.0, 1.0)
		left_accent = OCEAN_CYAN
	else:
		bg_n = BG_ELEVATED
		brd_n = BORDER_SUBTLE
		bg_h = BG_HOVER
		brd_h = OCEAN_CYAN
		f_col = TEXT_PRIMARY
		f_hov = TEXT_ON_DARK

	var sn := make_panel_style(bg_n, brd_n, bw, 5, 8)
	sn.content_margin_top = 5
	sn.content_margin_bottom = 5
	if left_accent.a > 0.1:
		sn.border_width_left = 3
		sn.border_color = left_accent
	var sh := make_panel_style(bg_h, brd_h, bw, 5, 8)
	sh.content_margin_top = 5
	sh.content_margin_bottom = 5
	if left_accent.a > 0.1:
		sh.border_width_left = 3
		sh.border_color = left_accent
	var sp := make_panel_style(bg_h.darkened(0.10), brd_h, bw, 5, 8)
	sp.content_margin_top = 5
	sp.content_margin_bottom = 5
	var sd := make_panel_style(Color(0.036, 0.074, 0.118, 0.68), Color(0.16, 0.29, 0.40, 0.50), 1, 5, 8)
	sd.content_margin_top = 5
	sd.content_margin_bottom = 5

	btn.add_theme_stylebox_override("normal", sn)
	btn.add_theme_stylebox_override("hover", sh)
	btn.add_theme_stylebox_override("pressed", sp)
	btn.add_theme_stylebox_override("disabled", sd)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", f_col)
	btn.add_theme_color_override("font_hover_color", f_hov)
	btn.add_theme_color_override("font_pressed_color", f_hov)
	btn.add_theme_color_override("font_disabled_color", TEXT_MUTED)


static func style_cockpit_glass(panel: PanelContainer, accent: String = "neutral", margin: int = 10) -> void:
	# Translucent Deep-Ocean Glassmorphic panel with 1px ice-blue hairline & crisp drop shadow
	var sb := make_panel_style(BG_GLASS, OCEAN_BORDER, 1, 7, margin)
	if accent == "red" or accent == "cyan":
		sb.border_width_top = 2
		sb.border_color = OCEAN_CYAN
	elif accent == "gold":
		sb.border_width_top = 2
		sb.border_color = OCEAN_GOLD_BRIGHT
	elif accent == "green":
		sb.border_width_top = 2
		sb.border_color = OCEAN_EMERALD
	elif accent == "danger":
		sb.border_width_top = 2
		sb.border_color = RED_BRIGHT
	sb.shadow_color = Color(0.01, 0.025, 0.055, 0.52)
	sb.shadow_size = 14
	panel.add_theme_stylebox_override("panel", sb)


static func make_section_header(parent: Control, text: String, accent_red: bool = false) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)

	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(3, 14)
	bar.color = OCEAN_GOLD_BRIGHT if accent_red else OCEAN_CYAN
	row.add_child(bar)

	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", OCEAN_GOLD_BRIGHT if accent_red else OCEAN_TEXT)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	return row


static func attach_corner_frame(panel: Control, col: Color = Color(0.36, 0.85, 0.98, 0.78), leg: float = 11.0, width: float = 1.7) -> void:
	if panel == null or bool(panel.get_meta("_has_corner_frame", false)):
		return
	panel.set_meta("_has_corner_frame", true)
	panel.draw.connect(func():
		var r := Rect2(Vector2(1.0, 1.0), panel.size - Vector2(2.0, 2.0))
		if r.size.x > leg * 2.5 and r.size.y > leg * 2.5:
			draw_corner_brackets(panel, r, col, leg, width)
	)
	panel.queue_redraw()


static func draw_corner_brackets(canvas: CanvasItem, rect: Rect2, col: Color, leg: float = 9.0, width: float = 1.5) -> void:
	var x0: float = rect.position.x
	var y0: float = rect.position.y
	var x1: float = rect.position.x + rect.size.x
	var y1: float = rect.position.y + rect.size.y
	canvas.draw_line(Vector2(x0, y0), Vector2(x0 + leg, y0), col, width)
	canvas.draw_line(Vector2(x0, y0), Vector2(x0, y0 + leg), col, width)
	canvas.draw_line(Vector2(x1, y0), Vector2(x1 - leg, y0), col, width)
	canvas.draw_line(Vector2(x1, y0), Vector2(x1, y0 + leg), col, width)
	canvas.draw_line(Vector2(x0, y1), Vector2(x0 + leg, y1), col, width)
	canvas.draw_line(Vector2(x0, y1), Vector2(x0, y1 - leg), col, width)
	canvas.draw_line(Vector2(x1, y1), Vector2(x1 - leg, y1), col, width)
	canvas.draw_line(Vector2(x1, y1), Vector2(x1, y1 - leg), col, width)


static func disable_focus_tree(node: Node) -> void:
	if node == null:
		return
	if node is Control and not (node is LineEdit) and not (node is TextEdit):
		(node as Control).focus_mode = Control.FOCUS_NONE
	for ch in node.get_children():
		disable_focus_tree(ch)


static func style_ocean_glass(panel: PanelContainer, accent: String = "ice", margin: int = 10) -> void:
	var bg: Color = OCEAN_BG_PANEL
	var brd: Color = OCEAN_BORDER
	if accent == "gold":
		brd = Color(0.86, 0.64, 0.28, 0.90)
	elif accent == "emerald":
		brd = Color(0.24, 0.84, 0.60, 0.82)
	elif accent == "deep":
		bg = OCEAN_BG_DEEP
		brd = Color(0.22, 0.42, 0.56, 0.78)
	var sb := make_panel_style(bg, brd, 1, 6, margin)
	sb.shadow_color = Color(0.01, 0.03, 0.06, 0.48)
	sb.shadow_size = 12
	if accent == "gold":
		sb.border_width_top = 2
	panel.add_theme_stylebox_override("panel", sb)


static func style_ocean_button(btn: Button, variant: String = "ghost") -> void:
	var bg_n: Color = OCEAN_BG_CARD
	var brd_n: Color = OCEAN_BORDER
	var bg_h: Color = OCEAN_BG_CARD_HOVER
	var brd_h: Color = OCEAN_CYAN
	var f_col: Color = OCEAN_TEXT
	var f_hov: Color = Color(1.0, 1.0, 1.0, 1.0)
	var bw: int = 1
	var bl_extra: int = 1

	match variant:
		"gold":
			bg_n = Color(0.32, 0.23, 0.10, 0.94)
			brd_n = OCEAN_GOLD_BRIGHT
			bg_h = Color(0.46, 0.33, 0.13, 0.98)
			brd_h = Color(1.0, 0.86, 0.50, 1.0)
			f_col = Color(1.0, 0.96, 0.86, 1.0)
			bw = 2
			bl_extra = 2
		"gold_solid":
			bg_n = Color(0.68, 0.48, 0.16, 0.96)
			brd_n = OCEAN_GOLD_BRIGHT
			bg_h = Color(0.80, 0.57, 0.20, 1.0)
			brd_h = Color(1.0, 0.89, 0.56, 1.0)
			f_col = Color(0.08, 0.06, 0.03, 1.0)
			f_hov = Color(0.04, 0.03, 0.01, 1.0)
			bw = 1
			bl_extra = 1
		"tab_active":
			bg_n = Color(0.30, 0.22, 0.10, 0.94)
			brd_n = OCEAN_GOLD_BRIGHT
			bg_h = Color(0.38, 0.28, 0.12, 0.98)
			brd_h = Color(1.0, 0.86, 0.50, 1.0)
			f_col = Color(1.0, 0.95, 0.80, 1.0)
			bw = 1
			bl_extra = 1
		"tab_idle":
			bg_n = Color(0.055, 0.112, 0.172, 0.82)
			brd_n = Color(0.22, 0.41, 0.55, 0.72)
			bg_h = OCEAN_BG_CARD_HOVER
			brd_h = OCEAN_CYAN
			f_col = OCEAN_TEXT_DIM
		"emerald":
			bg_n = Color(0.08, 0.26, 0.20, 0.92)
			brd_n = OCEAN_EMERALD
			bg_h = Color(0.11, 0.34, 0.26, 0.96)
			brd_h = Color(0.42, 0.96, 0.74, 1.0)
			f_col = Color(0.92, 1.0, 0.96, 1.0)
		"card_selected":
			bg_n = Color(0.09, 0.22, 0.30, 0.94)
			brd_n = OCEAN_EMERALD
			bg_h = Color(0.12, 0.27, 0.36, 0.98)
			brd_h = Color(0.45, 0.96, 0.76, 1.0)
			f_col = OCEAN_TEXT
			bl_extra = 3
		"card_idle":
			bg_n = Color(0.058, 0.116, 0.176, 0.84)
			brd_n = Color(0.22, 0.41, 0.55, 0.65)
			bg_h = OCEAN_BG_CARD_HOVER
			brd_h = OCEAN_CYAN
			f_col = OCEAN_TEXT
		"danger":
			bg_n = Color(0.28, 0.10, 0.12, 0.90)
			brd_n = Color(0.86, 0.34, 0.36, 0.90)
			bg_h = Color(0.40, 0.13, 0.15, 0.96)
			brd_h = Color(0.98, 0.48, 0.48, 1.0)

	var sn := make_panel_style(bg_n, brd_n, bw, 5, 9)
	sn.content_margin_top = 6
	sn.content_margin_bottom = 6
	sn.border_width_left = bl_extra
	var sh := make_panel_style(bg_h, brd_h, bw, 5, 9)
	sh.content_margin_top = 6
	sh.content_margin_bottom = 6
	sh.border_width_left = bl_extra
	var sp := make_panel_style(bg_h.darkened(0.08), brd_h, bw, 5, 9)
	sp.content_margin_top = 6
	sp.content_margin_bottom = 6
	sp.border_width_left = bl_extra
	var sd := make_panel_style(Color(0.04, 0.08, 0.12, 0.62), Color(0.18, 0.30, 0.40, 0.45), 1, 5, 9)
	sd.content_margin_top = 6
	sd.content_margin_bottom = 6

	btn.add_theme_stylebox_override("normal", sn)
	btn.add_theme_stylebox_override("hover", sh)
	btn.add_theme_stylebox_override("pressed", sp)
	btn.add_theme_stylebox_override("disabled", sd)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", f_col)
	btn.add_theme_color_override("font_hover_color", f_hov)
	btn.add_theme_color_override("font_pressed_color", f_hov)
	btn.add_theme_color_override("font_disabled_color", Color(0.45, 0.54, 0.62, 0.85))
	btn.focus_mode = Control.FOCUS_NONE


static func make_ocean_stat_bar(
	parent: Control,
	title_txt: String,
	value_txt: String,
	ratio_01: float,
	fill_col: Color = OCEAN_CYAN
) -> Dictionary:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 3)
	parent.add_child(wrap)

	var top := HBoxContainer.new()
	wrap.add_child(top)
	var lbl_t := Label.new()
	lbl_t.text = title_txt
	lbl_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_t.add_theme_font_size_override("font_size", 11)
	lbl_t.add_theme_color_override("font_color", OCEAN_TEXT_DIM)
	top.add_child(lbl_t)

	var lbl_v := Label.new()
	lbl_v.text = value_txt
	lbl_v.add_theme_font_size_override("font_size", 11)
	lbl_v.add_theme_color_override("font_color", OCEAN_TEXT)
	top.add_child(lbl_v)

	var pb := ProgressBar.new()
	pb.min_value = 0.0
	pb.max_value = 100.0
	pb.value = clampf(ratio_01, 0.0, 1.0) * 100.0
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(0, 6)
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.03, 0.07, 0.12, 0.90)
	bg_sb.border_color = Color(0.18, 0.36, 0.48, 0.65)
	bg_sb.set_border_width_all(1)
	bg_sb.set_corner_radius_all(3)
	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = fill_col
	fill_sb.set_corner_radius_all(3)
	pb.add_theme_stylebox_override("background", bg_sb)
	pb.add_theme_stylebox_override("fill", fill_sb)
	wrap.add_child(pb)

	return {"wrap": wrap, "title_lbl": lbl_t, "val_lbl": lbl_v, "bar": pb, "fill_sb": fill_sb}


static func make_ocean_section_header(parent: Control, text: String) -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	parent.add_child(vb)
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", OCEAN_TEXT)
	vb.add_child(lbl)
	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 1)
	rule.color = Color(0.28, 0.62, 0.80, 0.60)
	vb.add_child(rule)
	return vb


static func make_icon_texture(icon_key: String, tint: Color = OCEAN_CYAN) -> Texture2D:
	var hex_c: String = "#" + tint.to_html(false)
	var cache_k: String = "%s_%s" % [icon_key, hex_c]
	if _icon_cache.has(cache_k):
		return _icon_cache[cache_k] as Texture2D

	var inner: String = ""
	match icon_key:
		"newton":
			inner = "<path d='M4 18h5v-4H4zM9 15h4l4-4 3 1M13 17l4 3 3-1' stroke='%s' stroke-width='1.8' fill='none' stroke-linecap='round' stroke-linejoin='round'/>" % hex_c
		"heavy_arm_5dof":
			inner = "<path d='M4 20h10M6 20l2-7 7-5 3 2M15 8l3-3M18 10l2 3' stroke='%s' stroke-width='1.8' fill='none' stroke-linecap='round' stroke-linejoin='round'/><circle cx='8' cy='13' r='1.6' fill='%s'/>" % [hex_c, hex_c]
		"cleaning_brush":
			inner = "<path d='M5 19l8-8M11 9l4 4M13 7l4 4 3-3-4-4zM6 16l2 2' stroke='%s' stroke-width='1.7' fill='none' stroke-linecap='round' stroke-linejoin='round'/>" % hex_c
		"rope_cutter":
			inner = "<circle cx='7' cy='7' r='2.5' stroke='%s' stroke-width='1.7' fill='none'/><circle cx='7' cy='17' r='2.5' stroke='%s' stroke-width='1.7' fill='none'/><path d='M9 8.5L19 15M9 15.5L19 9' stroke='%s' stroke-width='1.8' stroke-linecap='round'/>" % [hex_c, hex_c, hex_c]
		"lift_bag":
			inner = "<path d='M12 4c-4.5 0-6.5 3.5-6.5 7 0 2.5 2 5 4 6h5c2-1 4-3.5 4-6 0-3.5-2-7-6.5-7zM10 17v3h4v-3' stroke='%s' stroke-width='1.7' fill='none' stroke-linejoin='round'/>" % hex_c
		"thermal_probe":
			inner = "<path d='M10 14V6a2 2 0 1 1 4 0v8a4 4 0 1 1-4 0z' stroke='%s' stroke-width='1.7' fill='none'/><circle cx='12' cy='16.5' r='1.6' fill='%s'/>" % [hex_c, hex_c]
		"none":
			inner = "<circle cx='12' cy='12' r='7' stroke='%s' stroke-width='1.6' fill='none' stroke-dasharray='3 3'/>" % hex_c
		"hull":
			inner = "<rect x='4' y='7' width='16' height='10' rx='3' stroke='%s' stroke-width='1.7' fill='none'/><path d='M8 7v10M16 7v10M4 12h16' stroke='%s' stroke-width='1.2' opacity='0.7'/>" % [hex_c, hex_c]
		"thruster":
			inner = "<circle cx='12' cy='12' r='7.5' stroke='%s' stroke-width='1.7' fill='none'/><path d='M12 6c2 2 2 4 0 6-2-2-2-4 0-6zM18 12c-2 2-4 2-6 0 2-2 4-2 6 0zM12 18c-2-2-2-4 0-6 2 2 2 4 0 6zM6 12c2-2 4-2 6 0-2 2-4 2-6 0z' stroke='%s' stroke-width='1.2' fill='none'/>" % [hex_c, hex_c]
		"sensor":
			inner = "<circle cx='12' cy='12' r='2.2' fill='%s'/><path d='M8 8a5.6 5.6 0 0 0 0 8M16 8a5.6 5.6 0 0 1 0 8M5 5a10 10 0 0 0 0 14M19 5a10 10 0 0 1 0 14' stroke='%s' stroke-width='1.5' fill='none' stroke-linecap='round'/>" % [hex_c, hex_c]
		"battery":
			inner = "<rect x='4' y='7' width='14' height='10' rx='2' stroke='%s' stroke-width='1.7' fill='none'/><path d='M20 10v4M11 9l-2 3h3l-1 3' stroke='%s' stroke-width='1.7' fill='none' stroke-linecap='round' stroke-linejoin='round'/>" % [hex_c, hex_c]
		"tether":
			inner = "<path d='M5 18c0-6 14-6 14-12' stroke='%s' stroke-width='1.8' fill='none' stroke-linecap='round'/><circle cx='5' cy='18' r='2' fill='%s'/><circle cx='19' cy='6' r='2' fill='%s'/>" % [hex_c, hex_c, hex_c]
		"play":
			inner = "<path d='M7 5l12 7-12 7z' fill='%s'/>" % hex_c
		"mission":
			inner = "<circle cx='12' cy='6' r='2.2' stroke='%s' stroke-width='1.7' fill='none'/><path d='M12 8.2V19M8 11h8M6 15a6 6 0 0 0 12 0' stroke='%s' stroke-width='1.7' fill='none' stroke-linecap='round'/>" % [hex_c, hex_c]
		"workshop":
			inner = "<path d='M14.7 6.3a4 4 0 0 0-5.4 5.4l-4.8 4.8 2 2 4.8-4.8a4 4 0 0 0 5.4-5.4l-2.3 2.3-2-2z' stroke='%s' stroke-width='1.6' fill='none' stroke-linejoin='round'/>" % hex_c
		"globe":
			inner = "<circle cx='12' cy='12' r='8' stroke='%s' stroke-width='1.6' fill='none'/><ellipse cx='12' cy='12' rx='3.5' ry='8' stroke='%s' stroke-width='1.2' fill='none'/><path d='M4 12h16' stroke='%s' stroke-width='1.2'/>" % [hex_c, hex_c, hex_c]
		"cad":
			inner = "<path d='M12 3l8 4.5v9L12 21l-8-4.5v-9zM12 12l8-4.5M12 12L4 7.5M12 12v9' stroke='%s' stroke-width='1.5' fill='none' stroke-linejoin='round'/>" % hex_c
		"settings":
			inner = "<path d='M4 7h10M18 7h2M4 12h4M12 12h8M4 17h12M20 17h0' stroke='%s' stroke-width='1.8' stroke-linecap='round'/><circle cx='16' cy='7' r='2' stroke='%s' stroke-width='1.5' fill='none'/><circle cx='10' cy='12' r='2' stroke='%s' stroke-width='1.5' fill='none'/><circle cx='18' cy='17' r='2' stroke='%s' stroke-width='1.5' fill='none'/>" % [hex_c, hex_c, hex_c, hex_c]
		"quit":
			inner = "<path d='M9 5H5v14h4M13 8l4 4-4 4M9 12h8' stroke='%s' stroke-width='1.7' fill='none' stroke-linecap='round' stroke-linejoin='round'/>" % hex_c
		"check":
			inner = "<path d='M5 12.5l4.5 4.5L19 7.5' stroke='%s' stroke-width='2.2' fill='none' stroke-linecap='round' stroke-linejoin='round'/>" % hex_c
		"warn":
			inner = "<path d='M12 4l9 16H3zM12 10v4M12 17h.01' stroke='%s' stroke-width='1.8' fill='none' stroke-linecap='round' stroke-linejoin='round'/>" % hex_c
		_:
			inner = "<circle cx='12' cy='12' r='5' stroke='%s' stroke-width='1.7' fill='none'/>" % hex_c

	var svg: String = "<svg xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24'>%s</svg>" % inner
	var img := Image.new()
	if img.load_svg_from_string(svg, 1.0) == OK:
		var tex := ImageTexture.create_from_image(img)
		_icon_cache[cache_k] = tex
		return tex
	return null
