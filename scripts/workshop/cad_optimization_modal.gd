class_name CADOptimizationModal
extends Control

## Interactive Post-Import CAD Optimization Confirmation Modal.
## Shows detected micro-fasteners, motor internal cores, and enclosed electronics,
## displays live triangle / draw-call savings, emits 3D hover highlight indices,
## and returns the user's confirmed visibility & collider policy.

signal optimization_confirmed(policy: Dictionary)
signal parts_highlighted(part_indices: Array[int])
signal modal_closed()

var _parts: Array[Dictionary] = []
var _parts_backup: Array[Dictionary] = []
var _policy_backup: Dictionary = {}
var _highlighted_parts: Dictionary = {} # part_idx -> true
var _policy: Dictionary = {
	"hide_fasteners": true,
	"hide_motor_internals": true,
	"hide_enclosed_internals": true,
	"transparent_acrylic_tube": false,
	"simplified_collider": true,
	"replace_thrusters_with_glb": true,
	"replace_enclosure_with_glb": true,
	"enable_pbr_materials": true,
	"paint_hull_override": false,
	"hull_pbr_finish": "auto",
	"part_pbr_overrides": {},
	"part_overrides": {},
}

var _title_lbl: Label
var _summary_lbl: Label
var _chk_fasteners: CheckBox
var _chk_cores: CheckBox
var _chk_enclosed: CheckBox
var _chk_transparent: CheckBox
var _chk_collider: CheckBox
var _chk_swap_thrusters: CheckBox
var _chk_swap_enclosure: CheckBox
var _chk_pbr: CheckBox
var _groups_box: VBoxContainer
var _suppress: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	theme = CockpitTheme.get_theme()
	_build_ui()


func _build_ui() -> void:
	# Dimmed translucent backdrop (semi-transparent so 3D hover highlights remain visible behind!)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.10, 0.12, 0.14, 0.42)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	# Anchored center card with crisp opaque light surface so UI behind never bleeds through
	var card := PanelContainer.new()
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card.offset_left = -365.0
	card.offset_right = 365.0
	card.offset_top = -335.0
	card.offset_bottom = 335.0
	card.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_GLASS, CockpitTheme.OCEAN_CYAN, 2, 10))
	CockpitTheme.attach_corner_frame(card, CockpitTheme.OCEAN_GOLD_BRIGHT, 12.0, 1.8)
	add_child(card)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	card.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	# Header
	var hdr := HBoxContainer.new()
	vbox.add_child(hdr)
	_title_lbl = Label.new()
	_title_lbl.text = "⚡ CAD PERFORMANS OPTİMİZASYONU — GİZLENECEK PARÇA ONAYI"
	_title_lbl.add_theme_font_size_override("font_size", 14)
	_title_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_GOLD_BRIGHT)
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(_title_lbl)

	var btn_x := Button.new()
	btn_x.text = "✕"
	btn_x.custom_minimum_size = Vector2(30, 26)
	btn_x.pressed.connect(_cancel_and_close)
	hdr.add_child(btn_x)

	# Savings KPI Banner
	var kpi_panel := PanelContainer.new()
	kpi_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_OBSIDIAN, CockpitTheme.GREEN_BRIGHT, 1, 6))
	vbox.add_child(kpi_panel)
	var km := MarginContainer.new()
	km.add_theme_constant_override("margin_left", 10); km.add_theme_constant_override("margin_right", 10)
	km.add_theme_constant_override("margin_top", 7); km.add_theme_constant_override("margin_bottom", 7)
	kpi_panel.add_child(km)
	_summary_lbl = Label.new()
	_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary_lbl.add_theme_font_size_override("font_size", 12)
	_summary_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	km.add_child(_summary_lbl)

	# Category Master Toggles
	var cat_panel := PanelContainer.new()
	cat_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_ELEVATED, CockpitTheme.BORDER_SUBTLE, 1, 6))
	vbox.add_child(cat_panel)
	var cm := MarginContainer.new()
	cm.add_theme_constant_override("margin_left", 10); cm.add_theme_constant_override("margin_right", 10)
	cm.add_theme_constant_override("margin_top", 6); cm.add_theme_constant_override("margin_bottom", 6)
	cat_panel.add_child(cm)
	var cat_vb := VBoxContainer.new()
	cat_vb.add_theme_constant_override("separation", 4)
	cm.add_child(cat_vb)

	_chk_fasteners = CheckBox.new()
	_chk_fasteners.text = "🔩 Bağlantı Elemanlarını Gizle (M2-M6 Vida, Somun, Pul, O-Ring)"
	_chk_fasteners.toggled.connect(func(v: bool):
		if _suppress: return
		_policy["hide_fasteners"] = v
		_refresh_live()
	)
	cat_vb.add_child(_chk_fasteners)

	_chk_cores = CheckBox.new()
	_chk_cores.text = "⚙ Motor İç Çekirdeğini Gizle (Stator, Rulman, Mil — Nozul & Pervane Kalır)"
	_chk_cores.toggled.connect(func(v: bool):
		if _suppress: return
		_policy["hide_motor_internals"] = v
		_refresh_live()
	)
	cat_vb.add_child(_chk_cores)

	_chk_enclosed = CheckBox.new()
	_chk_enclosed.text = "📦 Hazne İçi / Gizli Elektroniği Gizle (Pixhawk, PCB, LiPo, ESC — Kütlesi CoG'da Kalır)"
	_chk_enclosed.toggled.connect(func(v: bool):
		if _suppress: return
		_policy["hide_enclosed_internals"] = v
		_refresh_live()
	)
	cat_vb.add_child(_chk_enclosed)

	# Scrollable itemized list (hovering any row highlights those 3D parts on the ROV!)
	var list_hdr := Label.new()
	list_hdr.text = "OTOMATİK SINIFLANDIRILAN PARÇALAR (Üzerine gelince 3B modelde parlar, tek tek aç/kapat):"
	list_hdr.add_theme_font_size_override("font_size", 11)
	list_hdr.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	vbox.add_child(list_hdr)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 195)
	vbox.add_child(scroll)

	_groups_box = VBoxContainer.new()
	_groups_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_groups_box.add_theme_constant_override("separation", 4)
	scroll.add_child(_groups_box)

	# Extra Render / Physics Options
	var opt_row := HBoxContainer.new()
	opt_row.add_theme_constant_override("separation", 12)
	vbox.add_child(opt_row)

	_chk_transparent = CheckBox.new()
	_chk_transparent.text = "🪟 Şeffaf Akrilik Tüp (İç elektronikleri göster)"
	_chk_transparent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chk_transparent.toggled.connect(func(v: bool):
		if _suppress: return
		_policy["transparent_acrylic_tube"] = v
		_refresh_live()
	)
	opt_row.add_child(_chk_transparent)

	_chk_collider = CheckBox.new()
	_chk_collider.text = "🛡 Hızlı Compound Çarpışma Ağı"
	_chk_collider.toggled.connect(func(v: bool):
		if _suppress: return
		_policy["simplified_collider"] = v
	)
	opt_row.add_child(_chk_collider)

	# Smart Blender GLB Hardware Swap & PBR Upgrade Row
	var swap_panel := PanelContainer.new()
	swap_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(Color(0.06, 0.14, 0.20, 0.92), CockpitTheme.OCEAN_CYAN, 1, 6))
	vbox.add_child(swap_panel)
	var sm := MarginContainer.new()
	sm.add_theme_constant_override("margin_left", 10); sm.add_theme_constant_override("margin_right", 10)
	sm.add_theme_constant_override("margin_top", 5); sm.add_theme_constant_override("margin_bottom", 5)
	swap_panel.add_child(sm)
	var swap_vb := VBoxContainer.new()
	swap_vb.add_theme_constant_override("separation", 3)
	sm.add_child(swap_vb)

	_chk_swap_thrusters = CheckBox.new()
	_chk_swap_thrusters.text = "⚡ Algılanan Motorları Oyun 3B Blender Modeliyle Değiştir (Mitras / UTRAS / M100)"
	_chk_swap_thrusters.toggled.connect(func(v: bool):
		if _suppress: return
		_policy["replace_thrusters_with_glb"] = v
	)
	swap_vb.add_child(_chk_swap_thrusters)

	_chk_swap_enclosure = CheckBox.new()
	_chk_swap_enclosure.text = "🧪 Algılanan Basınç Haznesini Oyun 3B Akrilik/Alüminyum Tüpüyle Değiştir"
	_chk_swap_enclosure.toggled.connect(func(v: bool):
		if _suppress: return
		_policy["replace_enclosure_with_glb"] = v
	)
	swap_vb.add_child(_chk_swap_enclosure)

	_chk_pbr = CheckBox.new()
	_chk_pbr.text = "🎨 Gerçekçi PBR Materyal Kaplama (Alüminyum, Paslanmaz, Karbon, Akrilik Cam)"
	_chk_pbr.toggled.connect(func(v: bool):
		if _suppress: return
		_policy["enable_pbr_materials"] = v
	)
	swap_vb.add_child(_chk_pbr)

	# Physics reassurance note
	var note := Label.new()
	note.text = "Bilgi: Hazne içi parçalar yalnızca GPU çiziminden gizlenir; kuru ağırlıkları CoG hesabına eklenir, suyla temas etmedikleri için CoB hacmi iki kez sayılmaz."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 10)
	note.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	vbox.add_child(note)

	# Action buttons
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_row)

	var btn_keep_all := Button.new()
	btn_keep_all.text = "Tüm Parçaları Açık Bırak"
	btn_keep_all.custom_minimum_size = Vector2(190, 34)
	btn_keep_all.pressed.connect(func():
		_policy["hide_fasteners"] = false
		_policy["hide_motor_internals"] = false
		_policy["hide_enclosed_internals"] = false
		_policy["part_overrides"] = {}
		_confirm_and_close()
	)
	btn_row.add_child(btn_keep_all)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(spacer)

	var btn_apply := Button.new()
	btn_apply.text = "✔ Seçimi Onayla & Optimize Yükle"
	btn_apply.custom_minimum_size = Vector2(250, 34)
	CockpitTheme.style_action_button(btn_apply, "green")
	btn_apply.pressed.connect(_confirm_and_close)
	btn_row.add_child(btn_apply)


func open_for_parts(parts: Array[Dictionary], initial_policy: Dictionary = {}) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_parts = parts
	_parts_backup.clear()
	for p in _parts:
		_parts_backup.append({
			"render_visible": bool(p.get("render_visible", true)),
			"vis_class": int(p.get("vis_class", 0)),
			"role_physics": int(p.get("role_physics", 0)),
			"enclosing_shell_idx": int(p.get("enclosing_shell_idx", -1)),
		})
	_policy = {
		"hide_fasteners": bool(initial_policy.get("hide_fasteners", true)),
		"hide_motor_internals": bool(initial_policy.get("hide_motor_internals", true)),
		"hide_enclosed_internals": bool(initial_policy.get("hide_enclosed_internals", true)),
		"transparent_acrylic_tube": bool(initial_policy.get("transparent_acrylic_tube", false)),
		"simplified_collider": bool(initial_policy.get("simplified_collider", true)),
		"replace_thrusters_with_glb": bool(initial_policy.get("replace_thrusters_with_glb", true)),
		"replace_enclosure_with_glb": bool(initial_policy.get("replace_enclosure_with_glb", true)),
		"enable_pbr_materials": bool(initial_policy.get("enable_pbr_materials", true)),
		"paint_hull_override": bool(initial_policy.get("paint_hull_override", false)),
		"hull_pbr_finish": str(initial_policy.get("hull_pbr_finish", "auto")),
		"part_pbr_overrides": (initial_policy.get("part_pbr_overrides", {}) as Dictionary).duplicate(true),
		"part_overrides": (initial_policy.get("part_overrides", {}) as Dictionary).duplicate(true),
	}
	_policy_backup = _policy.duplicate(true)
	_clear_highlights()
	_suppress = true
	_chk_fasteners.button_pressed = bool(_policy["hide_fasteners"])
	_chk_cores.button_pressed = bool(_policy["hide_motor_internals"])
	_chk_enclosed.button_pressed = bool(_policy["hide_enclosed_internals"])
	_chk_transparent.button_pressed = bool(_policy["transparent_acrylic_tube"])
	_chk_collider.button_pressed = bool(_policy["simplified_collider"])
	if _chk_swap_thrusters != null:
		_chk_swap_thrusters.button_pressed = bool(_policy["replace_thrusters_with_glb"])
	if _chk_swap_enclosure != null:
		_chk_swap_enclosure.button_pressed = bool(_policy["replace_enclosure_with_glb"])
	if _chk_pbr != null:
		_chk_pbr.button_pressed = bool(_policy["enable_pbr_materials"])
	_suppress = false
	_refresh_live()
	visible = true


func _cancel_and_close() -> void:
	# Restore backed-up per-part optimization fields & policy when user cancels with ✕
	for i in range(mini(_parts.size(), _parts_backup.size())):
		var b: Dictionary = _parts_backup[i]
		_parts[i]["render_visible"] = bool(b["render_visible"])
		_parts[i]["vis_class"] = int(b["vis_class"])
		_parts[i]["role_physics"] = int(b["role_physics"])
		_parts[i]["enclosing_shell_idx"] = int(b["enclosing_shell_idx"])
	if not _policy_backup.is_empty():
		_policy = _policy_backup.duplicate(true)
	visible = false
	_clear_highlights()
	modal_closed.emit()


func _set_highlights(part_indices: Array[int]) -> void:
	_highlighted_parts.clear()
	var out: Array[int] = []
	for idx in part_indices:
		if idx >= 0 and idx < _parts.size() and not _highlighted_parts.has(idx):
			_highlighted_parts[idx] = true
			out.append(idx)
	parts_highlighted.emit(out)


func _clear_highlights() -> void:
	_highlighted_parts.clear()
	var empty_hi: Array[int] = []
	parts_highlighted.emit(empty_hi)


static func _base_display_name(raw_name: String) -> String:
	var clean: String = CADOptimizer.decode_iso10303_escapes(raw_name)
	var segs: PackedStringArray = clean.split("/", false)
	if segs.is_empty():
		return clean
	var lf: String = segs[segs.size() - 1].strip_edges()
	# If leaf is a generic Fusion solid body (Gövde1 / Body1 / Solid1), use nearest parent part name!
	if CADOptimizer.is_generic_body_name(CADOptimizer.normalize_cad_name(lf)) and segs.size() >= 2:
		lf = segs[segs.size() - 2].strip_edges()
	# Strip trailing instance suffix ":12"
	var col_i: int = lf.rfind(":")
	if col_i > 0:
		var tail: String = lf.substr(col_i + 1).strip_edges()
		if tail.is_valid_int():
			lf = lf.substr(0, col_i).strip_edges()
	# Strip trailing " (1)" / " (2)" copy tag when collapsing
	if lf.ends_with(")"):
		var lp: int = lf.rfind(" (")
		if lp > 0:
			var num_s: String = lf.substr(lp + 2, lf.length() - lp - 3).strip_edges()
			if num_s.is_valid_int():
				lf = lf.substr(0, lp).strip_edges()
	return lf


static func _compact_readable_label(label_text: String, max_len: int = 58) -> String:
	if label_text.length() <= max_len:
		return label_text
	var head: int = int(max_len * 0.58)
	var tail: int = max_len - head - 3
	return label_text.substr(0, head).strip_edges() + "…" + label_text.substr(label_text.length() - tail).strip_edges()


func _refresh_live() -> void:
	var summary: Dictionary = CADOptimizer.apply_visibility_policy(_parts, _policy)
	var tot_p: int = int(summary["total_parts"])
	var vis_p: int = int(summary["visible_parts"])
	var hid_p: int = int(summary["hidden_total"])
	var tot_t: int = int(summary["total_triangles"])
	var vis_t: int = int(summary["visible_triangles"])
	var pct: float = float(summary["savings_pct"])

	_summary_lbl.text = (
		"ÖNCE: %d parça / %d üçgen   →   OPTİMİZE: %d görünür parça / %d üçgen  (-%d parça, -%%%.1f geometri)\n"
		% [tot_p, tot_t, vis_p, vis_t, hid_p, pct]
		+ "Gizli Dağılım:  Vida/Somun: %d  |  Motor Çekirdeği: %d  |  Hazne İçi Elektronik: %d"
		% [int(summary["hidden_fasteners"]), int(summary["hidden_motor_cores"]), int(summary["hidden_enclosed"])]
	)

	_rebuild_item_rows()


func _rebuild_item_rows() -> void:
	for child in _groups_box.get_children():
		child.queue_free()

	# Group classified hidden candidates into clean readable buckets (collapse repeated screws!)
	var groups_meta: Array[Dictionary] = [
		{"cls": CADOptimizer.PartVisClass.HIDE_FASTENER, "title": "🔩 BAĞLANTI ELEMANLARI (VİDA / SOMUN / PUL)", "color": CockpitTheme.AMBER_WARN},
		{"cls": CADOptimizer.PartVisClass.HIDE_MOTOR_INTERNAL, "title": "⚙ MOTOR İÇ ÇEKİRDEĞİ (STATOR / RULMAN)", "color": CockpitTheme.RED_BRIGHT},
		{"cls": CADOptimizer.PartVisClass.HIDE_ENCLOSED_INTERNAL, "title": "📦 HAZNE İÇİ / GİZLİ ELEKTRONİK (PCB / BATARYA)", "color": CockpitTheme.GREEN_BRIGHT},
	]

	var overrides: Dictionary = _policy["part_overrides"] as Dictionary
	var any_items: bool = false

	for gm in groups_meta:
		var cls_id: int = int(gm["cls"])
		var matched_indices: Array[int] = []
		for i in range(_parts.size()):
			if int(_parts[i].get("vis_class", 0)) == cls_id:
				matched_indices.append(i)
		if matched_indices.is_empty():
			continue
		any_items = true

		# Group header
		var gh := HBoxContainer.new()
		_groups_box.add_child(gh)
		var gl := Label.new()
		gl.text = "%s (%d parça)" % [str(gm["title"]), matched_indices.size()]
		gl.add_theme_font_size_override("font_size", 11)
		gl.add_theme_color_override("font_color", gm["color"] as Color)
		gl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gh.add_child(gl)

		var btn_show_grp := Button.new()
		btn_show_grp.text = "Grubu Göster"
		btn_show_grp.custom_minimum_size = Vector2(92, 22)
		btn_show_grp.add_theme_font_size_override("font_size", 10)
		var captured_idxs: Array[int] = matched_indices.duplicate()
		btn_show_grp.pressed.connect(func():
			for idx in captured_idxs:
				overrides[str(_parts[idx].get("name", ""))] = true
			_refresh_live()
		)
		gh.add_child(btn_show_grp)

		# Collapse repeated decoded base part names (e.g. "Broşlu Altıgen ... M3x25 (×48)")
		var by_base: Dictionary = {}
		for idx in matched_indices:
			var nm: String = str(_parts[idx].get("name", ""))
			var bkey: String = _base_display_name(nm)
			if not by_base.has(bkey):
				by_base[bkey] = []
			(by_base[bkey] as Array).append(idx)

		var keys_sorted: Array = by_base.keys()
		keys_sorted.sort_custom(func(a, b):
			return (by_base[a] as Array).size() > (by_base[b] as Array).size()
		)
		for b_key in keys_sorted:
			var raw_list: Array = by_base[b_key] as Array
			var grp_idxs: Array[int] = []
			var tri_sum: int = 0
			var all_hidden: bool = true
			for raw_i in raw_list:
				var ii: int = int(raw_i)
				grp_idxs.append(ii)
				tri_sum += int(_parts[ii].get("tri_count", 0))
				if bool(_parts[ii].get("render_visible", true)):
					all_hidden = false
			var full_lbl: String = str(b_key)
			var disp_lbl: String = _compact_readable_label(full_lbl, 56)
			if grp_idxs.size() > 1:
				disp_lbl = "%s × %d" % [disp_lbl, grp_idxs.size()]
			_add_toggle_row(disp_lbl, tri_sum, all_hidden, grp_idxs, full_lbl)

	if not any_items:
		var empty_lbl := Label.new()
		empty_lbl.text = "Bu modelde otomatik gizlenecek vida, motor çekirdeği veya kapalı iç elektronik bulunmadı — tüm dış parçalar temiz görünüyor."
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_font_size_override("font_size", 11)
		empty_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
		_groups_box.add_child(empty_lbl)


func _add_toggle_row(label_text: String, tri_count: int, is_hidden: bool, part_indices: Array[int], tooltip_full: String = "") -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_entered.connect(func(): _set_highlights(part_indices))
	row.mouse_exited.connect(func(): _clear_highlights())
	_groups_box.add_child(row)

	var chk := CheckBox.new()
	chk.text = "Gizle: %s" % label_text
	if not tooltip_full.is_empty():
		chk.tooltip_text = tooltip_full
	chk.button_pressed = is_hidden
	chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk.add_theme_font_size_override("font_size", 11)
	chk.toggled.connect(func(hide_now: bool):
		var ov: Dictionary = _policy["part_overrides"] as Dictionary
		for ii in part_indices:
			if ii >= 0 and ii < _parts.size():
				ov[str(_parts[ii].get("name", ""))] = not hide_now
		_refresh_live()
	)
	row.add_child(chk)

	var t_lbl := Label.new()
	t_lbl.text = "%d üçg." % tri_count
	t_lbl.add_theme_font_size_override("font_size", 10)
	t_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	row.add_child(t_lbl)


func _confirm_and_close() -> void:
	CADOptimizer.apply_visibility_policy(_parts, _policy)
	_parts_backup.clear()
	_policy_backup.clear()
	visible = false
	_clear_highlights()
	optimization_confirmed.emit(_policy.duplicate(true))
