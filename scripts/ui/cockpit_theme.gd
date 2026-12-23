class_name CockpitTheme
extends RefCounted

## Matte Industrial Gray & Bright Red Accent Design System (Eye-Comfortable & High Legibility)
##   - Opaque true matte medium-dark gray panels (never glaring white, never muddy black!)
##   - Lighter matte gray inactive option cards for clear surface hierarchy
##   - Bright clean coral-red active selections & highlights that pop crisply off the gray base
##   - Crisp mint-emerald reserved for primary launch / auto-balance CTAs

const BG_OBSIDIAN := Color(0.245, 0.262, 0.285, 0.995)     # Matte Slate-Gray Top/Bottom Bar
const BG_GLASS := Color(0.288, 0.308, 0.336, 0.99)         # Solid Matte Medium-Dark Gray Main Panel
const BG_GLASS_DEEP := Color(0.220, 0.238, 0.262, 0.99)    # Recessed Matte Gray Instrument Backing
const BG_PLOT := Color(0.205, 0.222, 0.246, 1.0)           # Crisp Matte Blueprint Gray Plot / Gauge
const BG_ELEVATED := Color(0.355, 0.378, 0.412, 1.0)       # Lighter Matte Gray Option Card / Button
const BG_HOVER := Color(0.430, 0.455, 0.492, 1.0)          # Brighter Gray Hover Surface
const BG_PRESSED := Color(0.680, 0.220, 0.240, 1.0)        # Active Red Press Feedback
const BG_CHARCOAL := Color(0.620, 0.205, 0.225, 1.0)       # Rich Matte Red Active Branch / Tab

const GREEN_BRIGHT := Color(0.33, 0.85, 0.62, 1.0)         # Crisp Readable Mint-Emerald on Gray
const GREEN_MID := Color(0.22, 0.68, 0.49, 1.0)            # Emerald Border / Indicator
const GREEN_DIM := Color(0.28, 0.44, 0.39, 0.90)           # Subtle Sage Hairline
const GREEN_HUD := Color(0.26, 0.86, 0.58, 0.94)           # Clean HUD Vector Accent

const RED_BRIGHT := Color(0.95, 0.44, 0.46, 1.0)           # Bright Readable Coral-Red on Gray
const RED_MID := Color(0.82, 0.30, 0.32, 0.95)             # Crisp Warm Red Hairline
const RED_DIM := Color(0.55, 0.28, 0.30, 0.85)

const AMBER_WARN := Color(0.96, 0.74, 0.30, 1.0)           # Warm Gold-Amber Warning on Gray
const TEXT_PRIMARY := Color(0.94, 0.95, 0.97, 1.0)         # Crisp Off-White Primary Ink
const TEXT_SECONDARY := Color(0.77, 0.80, 0.84, 1.0)       # Calm Silver-Gray Secondary Ink
const TEXT_MUTED := Color(0.60, 0.64, 0.69, 1.0)
const TEXT_ON_DARK := Color(0.98, 0.98, 0.99, 1.0)
const BORDER_SUBTLE := Color(0.45, 0.48, 0.53, 1.0)        # Clean Architectural Gray Border
const ACCENT_SLATE := Color(0.88, 0.34, 0.36, 1.0)         # Bright Warm-Red Focus & Accent Bar

static var _cached_theme: Theme = null


static func get_theme() -> Theme:
	if _cached_theme != null:
		return _cached_theme

	var t := Theme.new()
	t.default_font_size = 12

	# Panels (Matte, clean 1px border)
	var sb_panel := make_panel_style(BG_OBSIDIAN, BORDER_SUBTLE, 1, 6, 8)
	t.set_stylebox("panel", "PanelContainer", sb_panel)
	t.set_stylebox("panel", "Panel", sb_panel)

	# Buttons (Lighter Matte Gray Card on Gray Base + Warm-Red Hover Edge)
	var btn_norm := make_panel_style(BG_ELEVATED, BORDER_SUBTLE, 1, 5, 7)
	btn_norm.content_margin_top = 4
	btn_norm.content_margin_bottom = 4
	var btn_hov := make_panel_style(BG_HOVER, ACCENT_SLATE, 1, 5, 7)
	btn_hov.content_margin_top = 4
	btn_hov.content_margin_bottom = 4
	var btn_prs := make_panel_style(BG_PRESSED, Color(0.92, 0.44, 0.44, 1.0), 1, 5, 7)
	btn_prs.content_margin_top = 4
	btn_prs.content_margin_bottom = 4
	var btn_dis := make_panel_style(Color(0.27, 0.29, 0.32, 0.85), Color(0.36, 0.39, 0.43, 0.70), 1, 5, 7)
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
		t.set_color("font_pressed_color", cls, TEXT_ON_DARK)
		t.set_color("font_disabled_color", cls, TEXT_MUTED)
		t.set_color("icon_normal_color", cls, TEXT_PRIMARY)

	# Labels
	t.set_color("font_color", "Label", TEXT_PRIMARY)
	t.set_color("default_color", "RichTextLabel", TEXT_PRIMARY)

	# CheckBox
	var cb_empty := StyleBoxEmpty.new()
	var cb_hov := make_panel_style(Color(0.38, 0.41, 0.45, 0.85), ACCENT_SLATE, 1, 4, 3)
	t.set_stylebox("normal", "CheckBox", cb_empty)
	t.set_stylebox("pressed", "CheckBox", cb_empty)
	t.set_stylebox("hover", "CheckBox", cb_hov)
	t.set_stylebox("hover_pressed", "CheckBox", cb_hov)
	t.set_stylebox("focus", "CheckBox", btn_foc)
	t.set_color("font_color", "CheckBox", TEXT_PRIMARY)
	t.set_color("font_hover_color", "CheckBox", RED_BRIGHT)
	t.set_color("font_pressed_color", "CheckBox", TEXT_ON_DARK)
	t.set_color("font_hover_pressed_color", "CheckBox", RED_BRIGHT)

	# LineEdit / SpinBox input
	var edit_n := make_panel_style(Color(0.21, 0.23, 0.26, 1.0), BORDER_SUBTLE, 1, 4, 6)
	var edit_f := make_panel_style(Color(0.18, 0.20, 0.23, 1.0), ACCENT_SLATE, 1, 4, 6)
	t.set_stylebox("normal", "LineEdit", edit_n)
	t.set_stylebox("focus", "LineEdit", edit_f)
	t.set_color("font_color", "LineEdit", TEXT_PRIMARY)
	t.set_color("caret_color", "LineEdit", RED_BRIGHT)
	t.set_color("selection_color", "LineEdit", Color(0.82, 0.28, 0.30, 0.38))

	# ItemList
	var list_bg := make_panel_style(Color(0.21, 0.23, 0.26, 1.0), BORDER_SUBTLE, 1, 4, 4)
	var list_sel := make_panel_style(Color(0.76, 0.24, 0.26, 1.0), Color(0.94, 0.46, 0.48, 1.0), 1, 3, 4)
	t.set_stylebox("panel", "ItemList", list_bg)
	t.set_stylebox("selected", "ItemList", list_sel)
	t.set_stylebox("selected_focus", "ItemList", list_sel)
	t.set_color("font_color", "ItemList", TEXT_PRIMARY)
	t.set_color("font_selected_color", "ItemList", TEXT_ON_DARK)

	# PopupMenu (OptionButton dropdowns)
	var pop_bg := make_panel_style(Color(0.24, 0.26, 0.29, 1.0), Color(0.54, 0.58, 0.63, 1.0), 1, 5, 6)
	var pop_hov := make_panel_style(Color(0.74, 0.24, 0.26, 1.0), Color(0.92, 0.44, 0.46, 1.0), 1, 3, 4)
	t.set_stylebox("panel", "PopupMenu", pop_bg)
	t.set_stylebox("hover", "PopupMenu", pop_hov)
	t.set_color("font_color", "PopupMenu", TEXT_PRIMARY)
	t.set_color("font_hover_color", "PopupMenu", TEXT_ON_DARK)

	# ProgressBar
	var pb_bg := make_panel_style(Color(0.19, 0.21, 0.24, 1.0), BORDER_SUBTLE, 1, 3, 0)
	var pb_fill := make_panel_style(GREEN_MID, GREEN_BRIGHT, 1, 3, 0)
	t.set_stylebox("background", "ProgressBar", pb_bg)
	t.set_stylebox("fill", "ProgressBar", pb_fill)

	# HSlider
	var sl_bg := StyleBoxFlat.new()
	sl_bg.bg_color = Color(0.19, 0.21, 0.24, 1.0)
	sl_bg.border_color = BORDER_SUBTLE
	sl_bg.set_border_width_all(1)
	sl_bg.set_corner_radius_all(3)
	sl_bg.content_margin_top = 3
	sl_bg.content_margin_bottom = 3
	var sl_fill := StyleBoxFlat.new()
	sl_fill.bg_color = Color(0.76, 0.25, 0.27, 1.0)
	sl_fill.set_corner_radius_all(3)
	var sl_fill_hi := StyleBoxFlat.new()
	sl_fill_hi.bg_color = Color(0.90, 0.34, 0.36, 1.0)
	sl_fill_hi.set_corner_radius_all(3)
	t.set_stylebox("slider", "HSlider", sl_bg)
	t.set_stylebox("grabber_area", "HSlider", sl_fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", sl_fill_hi)
	t.set_stylebox("focus", "HSlider", btn_foc)

	# TabContainer
	var tab_panel := make_panel_style(BG_OBSIDIAN, BORDER_SUBTLE, 1, 5, 8)
	var tab_sel := make_panel_style(Color(0.76, 0.24, 0.26, 1.0), Color(0.92, 0.44, 0.46, 1.0), 1, 4, 8)
	var tab_unsel := make_panel_style(Color(0.32, 0.34, 0.38, 1.0), BORDER_SUBTLE, 1, 4, 8)
	t.set_stylebox("panel", "TabContainer", tab_panel)
	t.set_stylebox("tab_selected", "TabContainer", tab_sel)
	t.set_stylebox("tab_unselected", "TabContainer", tab_unsel)
	t.set_stylebox("tab_hovered", "TabContainer", btn_hov)
	t.set_stylebox("tab_focus", "TabContainer", btn_foc)
	t.set_color("font_selected_color", "TabContainer", TEXT_ON_DARK)
	t.set_color("font_unselected_color", "TabContainer", TEXT_SECONDARY)

	# ScrollBar
	var sc_grab := make_panel_style(Color(0.46, 0.49, 0.54, 1.0), Color(0.56, 0.59, 0.64, 1.0), 1, 4, 0)
	var sc_grab_h := make_panel_style(Color(0.78, 0.27, 0.29, 1.0), Color(0.92, 0.44, 0.46, 1.0), 1, 4, 0)
	var sc_bg := make_panel_style(Color(0.20, 0.22, 0.25, 0.90), Color(0.32, 0.35, 0.39, 0.70), 0, 3, 0)
	for scls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", scls, sc_bg)
		t.set_stylebox("grabber", scls, sc_grab)
		t.set_stylebox("grabber_highlight", scls, sc_grab_h)
		t.set_stylebox("grabber_pressed", scls, sc_grab_h)

	# Separator
	var sep := StyleBoxFlat.new()
	sep.bg_color = Color(0.42, 0.45, 0.50, 0.95)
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
	## Matte Gray Base + Bright Red Selection Button System:
	##   - "green"    : Crisp Emerald-Teal (Primary CTAs: Start Dive, Auto-Balance)
	##   - "red"      : Deep Architectural Crimson (Quit / Close / Danger)
	##   - "charcoal" : Rich Matte Red (Active Branch Header / Primary Navigation Tab)
	##   - "slate"    : Bright Warm Coral-Red (Active Selected Option / Sub-Leaf!)
	##   - "dark"     : Lighter Matte Gray Card (Default Inactive Option on Gray Base)
	var bg_n: Color
	var brd_n: Color
	var bg_h: Color
	var brd_h: Color
	var f_col: Color
	var f_hov: Color = Color(1.0, 1.0, 1.0, 1.0)
	var left_accent: Color = Color(0, 0, 0, 0)

	if variant == "red":
		bg_n = Color(0.56, 0.18, 0.20, 1.0)
		brd_n = Color(0.84, 0.34, 0.36, 1.0)
		bg_h = Color(0.70, 0.22, 0.24, 1.0)
		brd_h = Color(0.96, 0.48, 0.48, 1.0)
		f_col = Color(0.98, 0.97, 0.97, 1.0)
	elif variant == "green":
		bg_n = Color(0.16, 0.52, 0.39, 1.0)
		brd_n = Color(0.30, 0.76, 0.58, 1.0)
		bg_h = Color(0.20, 0.62, 0.47, 1.0)
		brd_h = Color(0.42, 0.86, 0.68, 1.0)
		f_col = Color(0.98, 0.99, 0.99, 1.0)
	elif variant == "slate":
		bg_n = Color(0.78, 0.25, 0.27, 1.0)
		brd_n = Color(0.94, 0.46, 0.48, 1.0)
		bg_h = Color(0.86, 0.31, 0.33, 1.0)
		brd_h = Color(0.98, 0.62, 0.62, 1.0)
		f_col = Color(0.99, 0.99, 0.99, 1.0)
		left_accent = Color(1.0, 0.68, 0.66, 1.0)
	elif variant == "charcoal":
		bg_n = Color(0.60, 0.20, 0.22, 1.0)
		brd_n = Color(0.84, 0.36, 0.38, 1.0)
		bg_h = Color(0.70, 0.24, 0.26, 1.0)
		brd_h = Color(0.94, 0.48, 0.50, 1.0)
		f_col = Color(0.99, 0.98, 0.98, 1.0)
	else:
		bg_n = BG_ELEVATED
		brd_n = BORDER_SUBTLE
		bg_h = BG_HOVER
		brd_h = ACCENT_SLATE
		f_col = TEXT_PRIMARY
		f_hov = TEXT_ON_DARK

	var sn := make_panel_style(bg_n, brd_n, 1, 5, 8)
	sn.content_margin_top = 5
	sn.content_margin_bottom = 5
	if left_accent.a > 0.1:
		sn.border_width_left = 4
		sn.border_color = left_accent
	var sh := make_panel_style(bg_h, brd_h, 1, 5, 8)
	sh.content_margin_top = 5
	sh.content_margin_bottom = 5
	if left_accent.a > 0.1:
		sh.border_width_left = 4
		sh.border_color = left_accent
	var sp := make_panel_style(bg_h.darkened(0.10), brd_h, 1, 5, 8)
	sp.content_margin_top = 5
	sp.content_margin_bottom = 5

	btn.add_theme_stylebox_override("normal", sn)
	btn.add_theme_stylebox_override("hover", sh)
	btn.add_theme_stylebox_override("pressed", sp)
	btn.add_theme_color_override("font_color", f_col)
	btn.add_theme_color_override("font_hover_color", f_hov)


static func style_cockpit_glass(panel: PanelContainer, accent: String = "neutral", margin: int = 10) -> void:
	# Clean, solid matte medium-dark gray panel (zero white glare, zero underwater bleed-through!)
	var sb := make_panel_style(BG_GLASS, BORDER_SUBTLE, 1, 8, margin)
	if accent == "red":
		sb.border_width_top = 2
		sb.border_color = ACCENT_SLATE
	elif accent == "green":
		sb.border_width_top = 2
		sb.border_color = GREEN_MID
	sb.shadow_color = Color(0.04, 0.05, 0.07, 0.34)
	sb.shadow_size = 10
	panel.add_theme_stylebox_override("panel", sb)


static func make_section_header(parent: Control, text: String, accent_red: bool = false) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)

	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(3, 14)
	bar.color = ACCENT_SLATE if accent_red else Color(0.84, 0.36, 0.38, 0.90)
	row.add_child(bar)

	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(0.92, 0.94, 0.96, 1.0))
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	return row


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
