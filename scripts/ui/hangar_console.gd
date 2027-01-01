extends Control

# The workshop owns configuration, commands and the bench. This view only binds
# those controls to a landing screen and the workshop pages.
const ICE := Color("9addf2")
const WHITE := Color("e5f4fa")
const MUTED := Color("9ebdcb")
const GOLD := Color("ffdd8a")
const EDGE := Color("427892")
const DEEP := Color("091e2eed")
const TABS := ["GÖVDE", "EKİPMAN", "KABLO & ENERJİ", "DALIŞ BÖLGESİ", "AYARLAR", "YERLEŞİM", "SU ÜSTÜ"]
const ICONS := ["hull", "tool", "line", "pin", "settings", "pin", "boat"]
var editor := preload("res://scripts/ui/mount_editor.gd").new()
var summary_panel: Control
var foot_panel: Control
var shop
var home := Control.new()
var bench := Control.new()
var pages: Array[VBoxContainer] = []
var tabs: Array[Button] = []
var current_tab := 0
var cards: Array[Dictionary] = []
var site_title: Label
var site_info: Label
var mission := OptionButton.new()
var objective: Label
var site_detail: Label
var arm_info: Label
var cable_info: Label
var header_info: Label
var page_name: Label
var scroll: ScrollContainer
var preview := SubViewport.new()
var stand := Node3D.new()
var lens := Camera3D.new()
var hero := TextureRect.new()
var pointers := Control.new()
var display_font := SystemFont.new()
var anim_time := 0.0
var _refresh_queued := false

func _label(parent: Node, caption: String, px := 17, ink := WHITE, bold := false) -> Label:
	var t := Label.new()
	t.text = caption
	t.add_theme_font_size_override("font_size", px)
	t.add_theme_color_override("font_color", ink)
	if bold:
		t.add_theme_font_override("font", display_font)
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(t)
	return t

func hint(parent: Node, caption: String) -> Label:
	var t := _label(parent, caption, 17, MUTED)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return t

func caption(parent: Node, title: String):
	_label(parent, title, 16, ICE, true).custom_minimum_size.y = 28

func _place(parent: Node, item: Control, preset: int, l: float, t: float, r: float, b: float):
	parent.add_child(item)
	item.set_anchors_preset(preset)
	item.offset_left = l
	item.offset_top = t
	item.offset_right = r
	item.offset_bottom = b

func _box(bg: Color, edge: Color, margin := 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.set_border_width_all(1)
	s.set_content_margin_all(margin)
	s.set_corner_radius_all(4)
	return s

func _plate(node: Control, fill: Color, edge: Color, cut: float, glow := false):
	var w := node.size.x
	var h := node.size.y
	var pts := PackedVector2Array([Vector2(0,cut), Vector2(cut,0), Vector2(w,0), Vector2(w,h-cut), Vector2(w-cut,h), Vector2(0,h), Vector2(0,cut)])
	if glow:
		node.draw_polyline(pts, Color(edge,0.09), 12, true)
		node.draw_polyline(pts, Color(edge,0.18), 6, true)
	var hi := fill.lightened(0.09 if glow else 0.045)
	node.draw_polygon(pts.slice(0,6), PackedColorArray([hi,hi,hi,fill,fill,fill]))
	node.draw_polyline(pts, edge, 1.7 if glow else 1.2, true)
	node.draw_line(Vector2(cut,1),Vector2(w*.31,1),Color(edge.lightened(.32),.85),2)
	if h > 95:
		for i in 3:
			var p := Vector2(w-12-i*7,8)
			node.draw_line(p,p+Vector2(-5,9),Color(edge,.9),2,true)

func _panel(parent: Node, preset: int, l: float, t: float, r: float, b: float, m := 22) -> VBoxContainer:
	var p := MarginContainer.new()
	_place(parent,p,preset,l,t,r,b)
	p.draw.connect(_plate.bind(p,DEEP,EDGE,13.0))
	for k in ["left","right","top","bottom"]:
		p.add_theme_constant_override("margin_"+k,m)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",12)
	p.add_child(col)
	return col

func _icon(c: Control, id: String, o: Vector2, ink: Color):
	var paths := []
	match id:
		"play":
			c.draw_colored_polygon(PackedVector2Array([o+Vector2(-7,-11),o+Vector2(10,0),o+Vector2(-7,11)]),ink)
		"hull":
			paths = [[-11,-6,-7,-9,7,-9,11,-6,11,6,7,9,-7,9,-11,6,-11,-6],[-6,-4,-6,4],[6,-4,6,4]]
			c.draw_arc(o,3,0,TAU,18,ink,2,true)
		"pin":
			paths = [[-7,1,0,10,7,1]]
			c.draw_arc(o+Vector2(0,-3),8,2.55,6.88,28,ink,2,true)
			c.draw_circle(o+Vector2(0,-3),2.8,ink)
		"tool":
			paths = [[-9,7,0,-2,0,-7,4,-10,4,-5,9,-5,9,-1,5,2,2,2,-6,10,-9,7],[-10,-9,-6,-8,-3,-4], [3,4,9,10]]
		"line":
			c.draw_arc(o,9,0,TAU,26,ink,2,true)
			c.draw_arc(o,4,0,TAU,24,ink,2,true)
			paths = [[0,9,11,9]]
		"settings":
			for i in 3:
				var y := (i-1)*7
				c.draw_line(o+Vector2(-10,y),o+Vector2(10,y),ink,2)
				c.draw_circle(o+Vector2(4 if i==1 else -4,y),3.2,ink)
		"exit": paths = [[-1,-9,-10,-9,-10,9,-1,9],[-4,0,10,0],[4,-6,10,0,4,6]]
		"back": paths = [[10,0,-10,0],[-3,-7,-10,0,-3,7]]
		"gauge":
			c.draw_arc(o+Vector2(0,3),10,PI*.8,PI*2.2,28,ink,2,true)
			paths = [[0,4,5,-4]]
		"boat":
			paths = [[-11,2,11,2,7,8,-7,8,-11,2],[-5,2,-3,-5,4,-5,6,2],[-10,11,-5,10,0,11,5,10,10,11]]
	for path in paths:
		var pts := PackedVector2Array()
		for i in range(0,path.size(),2):
			pts.append(o+Vector2(path[i],path[i+1]))
		c.draw_polyline(pts,ink,2.1,true)

func _draw_button(under: Control, b: Button, icon: String, primary: bool):
	var hot := b.is_hovered() or b.has_focus()
	var selected := primary or b.button_pressed
	var edge := (GOLD if selected else ICE) if (hot or selected) else EDGE
	var bg := Color("74491af5") if selected else Color("0b2538ec")
	_plate(under,bg.lightened(0.10) if hot else bg,edge,9,selected)
	if icon != "":
		_icon(under,icon,Vector2(30,b.size.y*.5),GOLD if selected else ICE)
	if selected:
		under.draw_line(Vector2(5,13),Vector2(5,b.size.y-5),GOLD,2.0)
	if b.size.x > 300 and icon != "":
		var pt := Vector2(b.size.x - 23,b.size.y * .5)
		under.draw_polyline(PackedVector2Array([pt-Vector2(4,6),pt+Vector2(2,0),pt-Vector2(4,-6)]),edge,2,true)

func action(parent: Node, title: String, fn: Callable, icon := "", primary := false, height := 48, px := 18) -> Button:
	var b := Button.new()
	b.text = title
	b.custom_minimum_size.y = height
	b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	b.add_theme_font_override("font",display_font)
	b.add_theme_font_size_override("font_size",px)
	for k in ["normal","hover","pressed","hover_pressed","focus","disabled"]:
		var s := StyleBoxEmpty.new()
		s.content_margin_left = 57 if icon != "" else 14
		s.content_margin_right = 18
		b.add_theme_stylebox_override(k,s)
	if icon != "":
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_color_override("font_color",GOLD if primary else WHITE)
	b.add_theme_color_override("font_pressed_color",GOLD)
	b.add_theme_color_override("font_hover_color",GOLD if primary else Color.WHITE)
	var under := Control.new()
	under.mouse_filter = MOUSE_FILTER_IGNORE
	under.show_behind_parent = true
	_place(b,under,PRESET_FULL_RECT,0,0,0,0)
	under.draw.connect(_draw_button.bind(under,b,icon,primary))
	b.draw.connect(under.queue_redraw)
	b.pressed.connect(fn)
	parent.add_child(b)
	return b

func _elastic(parent: Node, vertical := true):
	var s := Control.new()
	if vertical:
		s.size_flags_vertical = SIZE_EXPAND_FILL
	else:
		s.size_flags_horizontal = SIZE_EXPAND_FILL
	s.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(s)

func _rule(parent: Node):
	var line := ColorRect.new()
	line.custom_minimum_size.y = 1
	line.color = Color(EDGE,.54)
	parent.add_child(line)

func build(target):
	shop = target
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	display_font.font_names = ["Bahnschrift","Roboto","Arial"]
	display_font.font_weight = 700
	theme = Theme.new()
	theme.default_font_size = 17
	for ctrl in ["Button","OptionButton","CheckBox"]:
		for style in ["normal","pressed","hover","hover_pressed","disabled","focus"]:
			var lit: bool = style in ["hover","pressed","hover_pressed","focus"]
			theme.set_stylebox(style,ctrl,_box(Color("1d455b") if lit else Color("102d41"), ICE if lit else Color("375c70"),11))
		theme.set_color("font_color",ctrl,WHITE)
		theme.set_color("font_pressed_color",ctrl,GOLD)
		theme.set_color("font_disabled_color",ctrl,Color("7192a1"))
	theme.set_stylebox("panel","PopupMenu",_box(DEEP,EDGE))
	theme.set_stylebox("hover","PopupMenu",_box(Color("23516a"),ICE,2))
	theme.set_constant("v_separation","PopupMenu",14)
	for surface in [bench,home]:
		_place(self,surface,PRESET_FULL_RECT,0,0,0,0)
		surface.mouse_filter = MOUSE_FILTER_IGNORE
	_make_preview()
	_build_bench()
	_build_home()

func _make_preview():
	preview.size = Vector2i(1040,810)
	preview.transparent_bg = true
	preview.own_world_3d = true
	preview.msaa_3d = Viewport.MSAA_4X
	preview.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(preview)
	preview.add_child(stand)
	preview.add_child(lens)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("bfe5ff")
	env.ambient_light_energy = 0.90
	lens.environment = env
	lens.near = 0.01
	lens.fov = 34
	for params in [[Vector3(-55,20,0),Color("d9f1ff"),1.8],[Vector3(-28,168,0),Color("75e7ff"),3.2],[Vector3(14,-52,0),Color("75caff"),0.7]]:
		var light := DirectionalLight3D.new()
		preview.add_child(light)
		light.rotation_degrees = params[0]
		light.light_color = params[1]
		light.light_energy = params[2]

func _refresh_preview():
	_refresh_queued = false
	if not is_inside_tree():
		return
	if shop.rov == null or not shop.rov.visible:
		return
	for child in stand.get_children():
		child.free()
	# Share only visible mesh resources, never duplicate physics, scripts or cameras.
	var ref: Node3D = shop.rov._hull_container
	var bounds := AABB()
	var inverse := ref.global_transform.affine_inverse()
	for src in ref.find_children("*","MeshInstance3D",true,false):
		if not src.is_visible_in_tree() or src.mesh == null or src.is_queued_for_deletion():
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = src.mesh
		mi.material_override = src.material_override
		for i in src.get_surface_override_material_count():
			mi.set_surface_override_material(i,src.get_surface_override_material(i))
		mi.transform = inverse * src.global_transform
		stand.add_child(mi)
		var box := mi.transform * mi.get_aabb()
		bounds = bounds.merge(box) if bounds.has_volume() else box
	if editor.enabled:
		editor.refresh_view()
		return
	var radius := maxf(.10,bounds.size.length()*.5)
	stand.position = -bounds.get_center()
	lens.position = Vector3(.82,.45,-1).normalized() * radius * 3.28
	lens.look_at(Vector3.ZERO)
	preview.render_target_update_mode = SubViewport.UPDATE_ALWAYS if home.visible else SubViewport.UPDATE_ONCE

func _blueprint(parent: Node):
	var drawing := TextureRect.new()
	drawing.texture = preview.get_texture()
	drawing.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	drawing.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	drawing.custom_minimum_size.y = 154
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/ui/sonar_plate.gdshader")
	drawing.material = mat
	var grid := PanelContainer.new()
	grid.add_theme_stylebox_override("panel",_box(Color("082235"),Color("305069"),0))
	grid.draw.connect(func():
		for x in range(0,int(grid.size.x),16):
			grid.draw_line(Vector2(x,0), Vector2(x,grid.size.y), Color(ICE,.095))
		for y in range(0,int(grid.size.y),16):
			grid.draw_line(Vector2(0,y), Vector2(grid.size.x,y), Color(ICE,.095))
		for corner in [Vector2.ZERO,Vector2(0,grid.size.y),grid.size,Vector2(grid.size.x,0)]:
			var d: Vector2 = (grid.size*.5-corner).sign()
			grid.draw_line(corner,corner+Vector2(d.x*15,0),ICE,2)
			grid.draw_line(corner,corner+Vector2(0,d.y*15),ICE,2)
	)
	parent.add_child(grid)
	grid.add_child(drawing)

func _card(parent: VBoxContainer, landing: bool):
	var data := {}
	parent.add_theme_constant_override("separation",11)
	_label(parent,"AKTİF ARAÇ" if landing else "ARAÇ ÖZETİ",16,ICE,true)
	var title := _label(parent,"",27,WHITE,true)
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	data.title = title
	_blueprint(parent)
	for key in ["Ezilme derinliği","Kütle","Motor sayısı","Ön ekipman","Kablo","Makara"]:
		var row := HBoxContainer.new()
		parent.add_child(row)
		_label(row,key,17,MUTED)
		var val := _label(row,"",17,WHITE,true)
		val.size_flags_horizontal = SIZE_EXPAND_FILL
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val.clip_text = true
		val.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		data[key] = val
		_rule(parent)
	cards.append(data)
	if landing:
		action(parent,"ATÖLYEDE DÜZENLE",show_page.bind(0),"tool",true,46,17)
	else:
		_elastic(parent)
		site_title = _label(parent,"",17,ICE,true)
		site_title.clip_text = true
		site_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		site_title.mouse_filter = MOUSE_FILTER_PASS
		action(parent,"DALIŞA BAŞLA",shop._on_launch_dive,"play",true,58,21)

func _build_home():
	var bg := TextureRect.new()
	bg.texture = preload("res://assets/menu/reef.png")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_place(home,bg,PRESET_FULL_RECT,0,0,0,0)
	bg.draw.connect(func():
		var w := bg.size.x
		var h := bg.size.y
		for right in [false,true]:
			var x := w if right else 0.0
			var far := x + (-w*.38 if right else w*.38)
			var dark := Color("031323bc")
			bg.draw_polygon(PackedVector2Array([Vector2(x,0),Vector2(far,0),Vector2(far,h),Vector2(x,h)]),PackedColorArray([dark,Color(dark,0),Color(dark,0),dark]))
	)
	hero.texture = preview.get_texture()
	hero.modulate = Color(.90,.97,1.0)
	hero.draw.connect(_marine_snow)
	hero.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hero.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hero.mouse_filter = MOUSE_FILTER_IGNORE
	_place(home,hero,PRESET_CENTER,-447,-380,459,326)
	var brand := VBoxContainer.new()
	_place(home,brand,PRESET_CENTER_LEFT,68,-392,432,-177)
	brand.add_theme_constant_override("separation",-7)
	var wordmark := _label(brand,"ROV",156,WHITE,true)
	var metal := ShaderMaterial.new()
	metal.shader = preload("res://scripts/ui/sea_metal.gdshader")
	wordmark.material = metal
	wordmark.add_theme_constant_override("outline_size",4)
	wordmark.add_theme_color_override("font_outline_color",Color("275372"))
	wordmark.add_theme_color_override("font_shadow_color",Color("03182d"))
	wordmark.add_theme_constant_override("shadow_offset_y",7)
	_label(brand,"LAB    /    SU ALTI SİMÜLATÖRÜ",22,ICE,true)
	var nav := VBoxContainer.new()
	_place(home,nav,PRESET_CENTER_LEFT,68,-132,418,320)
	nav.add_theme_constant_override("separation",13)
	action(nav,"OYNA",shop._on_launch_dive,"play",true,76,30)
	action(nav,"BÖLGELER VE GÖREVLER",show_page.bind(3),"pin",false,56,20)
	action(nav,"ROV ATÖLYESİ",show_page.bind(0),"tool",false,56,20)
	action(nav,"KABLO VE ENERJİ",show_page.bind(2),"line",false,56,20)
	action(nav,"AYARLAR",show_page.bind(4),"settings",false,56,20)
	action(nav,"ÇIKIŞ",func(): get_tree().quit(),"exit",false,56,20)
	var strip := _panel(home,PRESET_TOP_RIGHT,-590,-2,2,68,18)
	header_info = _label(strip,"",19,ICE,true)
	header_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card(_panel(home,PRESET_CENTER_RIGHT,-400,-295,-45,295), true)
	var foot := _panel(home,PRESET_CENTER_BOTTOM,-350,-107,350,-24,14)
	foot.add_theme_constant_override("separation",5)
	var zone := _label(foot,"SEÇİLİ DALIŞ BÖLGESİ",15,GOLD,true)
	zone.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	site_info = _label(foot,"",22,WHITE,true)
	site_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _marine_snow():
	var bounds := hero.size
	for i in 72:
		var x := fposmod(i*117.22+anim_time*(3+i%6),bounds.x)
		var y := fposmod(i*57.91-anim_time*(4+i%5),bounds.y)
		var alpha := sin(PI*x/bounds.x)*sin(PI*y/bounds.y)*(.28+.17*sin(i+anim_time))
		hero.draw_circle(Vector2(x,y),.65+(i%4)*.36,Color(ICE,alpha))

func _build_bench():
	_place(bench,pointers,PRESET_FULL_RECT,0,0,0,0)
	pointers.mouse_filter = MOUSE_FILTER_IGNORE
	pointers.draw.connect(_draw_pointers)
	var top := _panel(bench,PRESET_TOP_WIDE,-2,-2,2,76,15)
	var row := HBoxContainer.new()
	top.add_child(row)
	row.add_theme_constant_override("separation",22)
	action(row,"ANA MENÜ",show_home,"back",false,46,17)
	_label(row,"ROV ATÖLYESİ",28,ICE,true)
	shop._status_lbl = _label(row,"",17,Color("85e6c0"))
	shop._status_lbl.size_flags_horizontal = SIZE_EXPAND_FILL
	shop._status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	shop._status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	shop._status_lbl.clip_text = true
	shop._status_lbl.mouse_filter = MOUSE_FILTER_PASS
	shop._repair_btn = action(row,"ONAR VE ŞARJ ET",shop._on_repair_pressed,"tool",true,46,16)
	var tabbar := HBoxContainer.new()
	_place(bench,tabbar,PRESET_CENTER_TOP,-755,96,755,147)
	tabbar.add_theme_constant_override("separation",10)
	tabbar.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in TABS.size():
		var b := action(tabbar,TABS[i],show_page.bind(i),ICONS[i],false,50,16)
		b.toggle_mode = true
		b.custom_minimum_size.x = 166
		tabs.append(b)
	tabbar.move_child(tabs[5],2)
	tabbar.move_child(tabs[6],5)
	var left := _panel(bench,PRESET_LEFT_WIDE,30,170,422,-88)
	page_name = _label(left,"",22,ICE,true)
	_rule(left)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	left.add_child(scroll)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(stack)
	for i in TABS.size():
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation",12)
		stack.add_child(col)
		pages.append(col)
	var right := _panel(bench,PRESET_RIGHT_WIDE,-400,170,-30,-88)
	summary_panel = right.get_parent()
	_card(right, false)
	var foot := _panel(bench,PRESET_BOTTOM_WIDE,-2,-65,2,2,12)
	foot_panel = foot.get_parent()
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation",10)
	foot.add_child(bottom)
	_label(bottom,"   Sağ tuş  /  Döndür       Tekerlek  /  Yakınlaştır",16,MUTED)
	_elastic(bottom,false)
	action(bottom,"Araç",focus_vehicle,"",false,42,16)
	for cp in shop.CAM_PRESET_ORDER:
		var ck := str(cp[0])
		var b := action(bottom,str(cp[1]),shop._apply_cam_anchor.bind(ck),"",false,42,16)
		b.toggle_mode = true
		shop._cam_btns[ck] = b
	_elastic(bottom,false)
	action(bottom,"Kontroller   F9",shop._controls_overlay_open,"",false,42,16)

func finish():
	bench.add_child(editor)
	editor.build(self,pages[5])
	arm_info = hint(pages[1],"5 eksenli kol  ·  F2\nYakın kamerada tabanı, omzu, dirseği ve bileği ayrı ayrı yönet. F ile kavra. Sürüşe dönünce kol konumunu korur.")
	site_detail = hint(pages[3],"")
	caption(pages[3],"GÖREV")
	pages[3].add_child(mission)
	for entry in MainMenuOverlay.MISSIONS_LIST:
		mission.add_item(str(entry[1]).get_slice(" // ",1),entry[0])
	objective = hint(pages[3],"")
	mission.item_selected.connect(func(_index): _sync_mission())
	cable_info = hint(pages[2],"")
	caption(pages[4],"KONTROLLER")
	action(pages[4],"Tuşlar ve kumanda   F9",shop._controls_overlay_open,"settings")
	hint(pages[4],"Dalış sırasında Esc tuşuyla görev, görüntü ve simülasyon ayarlarına ulaşabilirsin.")
	for col in pages:
		for child in col.find_children("*","OptionButton",true,false):
			child.fit_to_longest_item = false
			child.clip_text = true
			child.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			child.custom_minimum_size.y = 48
			child.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	var sm := get_node_or_null("/root/SceneManager")
	if sm != null and sm.has_meta("hangar_visited"):
		show_page(0)
	else:
		if sm != null:
			sm.set_meta("hangar_visited",true)
		show_home()

func show_home():
	editor.set_open(false)
	shop._set_usv_preview_active(false)
	shop._reset_orbit_cursor()
	if shop.in_test_tank:
		shop._place_rov_on_bench()
	bench.hide()
	home.show()
	preview.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sync()

func show_page(index: int):
	var entering := not bench.visible or home.visible
	var was_usv: bool = (current_tab == 6)
	shop._reset_orbit_cursor()
	home.hide()
	bench.show()
	preview.render_target_update_mode = SubViewport.UPDATE_ONCE
	current_tab = index
	if (index == 5 or index == 6) and shop.in_test_tank:
		shop._place_rov_on_bench()
	editor.set_open(index == 5)
	shop._set_usv_preview_active(index == 6)
	for i in tabs.size():
		tabs[i].set_pressed_no_signal(index==i)
		pages[i].visible = index == i
	page_name.text = ["ARAÇ SEÇİMİ","GÖREV DONANIMI","KABLO VE ENERJİ","DALIŞ PLANI","SİMÜLASYON","EKİPMAN YERLEŞİMİ","SU ÜSTÜ ARACI (USV)"][index]
	scroll.scroll_vertical = 0
	if (entering or was_usv != (index == 6)) and not shop.in_test_tank:
		focus_vehicle()
	sync()

func focus_vehicle():
	if shop.in_test_tank:
		shop._apply_cam_anchor("CamAnchor_TestTank")
		return
	if shop.is_usv_preview_active():
		shop._active_cam_key = "vehicle"
		shop._cam_look_target = shop._usv_preview_root.global_position + Vector3(-0.08, 0.16, 0.02)
		shop._cam_target_fov = 48.0
		shop._orbit_pitch = 0.32
		shop._orbit_yaw = 2.15
		shop._orbit_dist = clampf(maxf(2.65, shop._usv_preview_aabb_size.length() * 1.95), 2.65, 3.60)
		shop._manual_orbit = true
		for b in shop._cam_btns.values():
			b.set_pressed_no_signal(false)
		return
	shop._active_cam_key = "vehicle"
	shop._cam_look_target = shop.rov.global_position
	shop._cam_target_fov = 34.0
	shop._orbit_pitch = .35
	shop._orbit_yaw = 2.45
	shop._orbit_dist = maxf(0.95,shop.rov.hull_aabb.size.length()*1.94)
	shop._manual_orbit = true
	for b in shop._cam_btns.values():
		b.set_pressed_no_signal(false)

func _sync_mission():
	var sid_sel: String = str(shop._site_opt.get_selected_metadata())
	mission.disabled = sid_sel != "baslangic"
	mission.visible = not mission.disabled
	if mission.disabled:
		mission.select(0)
		if sid_sel == "acik_deniz_kemi":
			objective.text = "Su üstü aracıyla (Kemi / BlueBoat) açık deniz intikali, liman servisi, dubalı slalom pisti ve rastgele dalış görevleri. SU ÜSTÜ sekmesinden tekne ve hava durumunu seç."
		else:
			objective.text = "Bu bölge serbest keşfe açık. Özel görevler için Başlangıç bölgesini seç."
	else:
		objective.text = str(MainMenuOverlay.MISSIONS_LIST[mission.selected][2])
	mission.tooltip_text = mission.text
	site_info.text = shop._site_opt.text if mission.selected == 0 else "Başlangıç   /   " + mission.text

func sync():
	if not is_instance_valid(site_detail):
		return
	var cfg: ROVConfig = shop._active_cfg
	tabs[5].visible = shop._is_builtin_slot_checked()
	shop._kit_opt.set_item_disabled(3,not tabs[5].visible)
	var site: Dictionary = UnderwaterWorld.DIVE_SITES[maxi(0,shop._site_opt.selected)]
	var model: String = shop._variant_opt.text.get_slice(" (",0)
	var info: Array = TetherSim.CABLES.get(cfg.tether_type,TetherSim.CABLES.neutral)
	var mode: String = str(shop._tether_mode_opt.get_item_metadata(shop._tether_mode_opt.selected))
	var tool: String = shop._tool_opt.text.get_slice(" (",0)
	arm_info.visible = cfg.get_front_tool_id() == "heavy_arm_5dof"
	site_title.text = site.title
	site_title.tooltip_text = site.title
	_sync_mission()
	site_detail.text = site.subtitle
	header_info.text = "ROV LAB      /      %d ARAÇ      /      %d DALIŞ BÖLGESİ" % [shop.VARIANT_OPTIONS.size(),UnderwaterWorld.DIVE_SITES.size()]
	cable_info.text = {
		"off":"Kablosuz modda araç makaraya bağlı değildir.",
		"simplified":"Kablo uzunluğu ve akıntı etkilidir. Sarılma ve kopma devre dışıdır.",
		"realistic":"Kopma sınırı  ·  %d N\n\nSıkı bir dönüşte makara durur. Hızla gerilen kablo kopabilir. Aramid Pro daha yüksek yüke dayanır.\n\nF6 ile boşluğu topla. Dolanan kabloyu ters yönde çöz." % info[1],
	}.get(mode,"")
	var gs_sync := get_node_or_null("/root/GameSession")
	var eff_reel_m: float = float(gs_sync.call("get_effective_tether_length_m", str(site.id))) if (gs_sync != null and gs_sync.has_method("get_effective_tether_length_m")) else float(site.max_tether_m)
	for data in cards:
		data.title.text = model
		data["Ezilme derinliği"].text = "%.0f m" % cfg.crush_depth_m
		data["Kütle"].text = "%.2f kg" % cfg.dry_mass_kg
		data["Motor sayısı"].text = str(cfg.thrusters.size())
		data["Ön ekipman"].text = tool
		data["Kablo"].text = info[0] if mode != "off" else "Kablosuz"
		data["Makara"].text = "%d m" % roundi(eff_reel_m) if mode != "off" else "—"
		for label in data.values():
			label.tooltip_text = label.text
	for opt in [shop._variant_opt,shop._kit_opt,shop._enclosure_opt,shop._site_opt,shop._tool_opt]:
		opt.tooltip_text = opt.text
	if not _refresh_queued:
		_refresh_queued = true
		_refresh_preview.call_deferred()

func _draw_pointers():
	if shop.in_test_tank or shop._active_cam_key != "vehicle" or shop._orbit_active or shop.is_usv_preview_active():
		return
	var r: ROVVehicle = shop.rov
	var cfg: ROVConfig = shop._active_cfg
	if current_tab == 2:
		if shop._tether_type_opt.visible:
			_pointer(r.get_tether_lug_world(),"KABLO BAĞLANTISI",true,GOLD)
	elif current_tab == 1:
		if is_instance_valid(r._fpv_pivot):
			_pointer(r._fpv_pivot.global_position,"ÖN KAMERA",true,ICE)
		if cfg.get_front_tool_id() != "none" and is_instance_valid(r._grab_anchor):
			_pointer(r._grab_anchor.global_position,"ÖN EKİPMAN",false,GOLD)
	elif current_tab == 0 and not cfg.thrusters.is_empty():
		var nearest := Vector3.ZERO
		var dist := INF
		for motor in cfg.thrusters:
			var pos := r.global_transform * ROVConfig.get_thruster_pos_local(motor)
			var d: float = shop.cam.global_position.distance_squared_to(pos)
			if d < dist:
				nearest = pos
				dist = d
		_pointer(nearest,"İTİCİ MOTOR",true,ICE)
		if is_instance_valid(r._fpv_pivot):
			_pointer(r._fpv_pivot.global_position,"ÖN KAMERA",false,ICE)

func _pointer(world_pos: Vector3, title: String, high: bool, ink: Color):
	var cam: Camera3D = shop.cam
	if cam.is_position_behind(world_pos):
		return
	var tip := cam.unproject_position(world_pos)
	if tip.x < 442 or tip.x > size.x - 422 or tip.y < 160 or tip.y > size.y-100:
		return
	var left := tip.x < size.x*.5
	var w := display_font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x + 32
	var rect := Rect2(Vector2(458 if left else size.x-436-w,199 if high else size.y-169), Vector2(w,40))
	var edge := Vector2(rect.get_center().x,rect.end.y if high else rect.position.y)
	if tip.distance_to(edge)<60:
		return
	var knee := Vector2(edge.x,lerpf(edge.y,tip.y,.32))
	pointers.draw_polyline(PackedVector2Array([tip,knee,edge]),Color(ink,.83),1.6,true)
	pointers.draw_circle(tip,7,Color("081723"))
	pointers.draw_circle(tip,4,ink)
	pointers.draw_rect(rect,DEEP)
	pointers.draw_rect(rect,Color(ink,.84),false,1.2)
	pointers.draw_string(display_font,rect.position+Vector2(0,26),title,HORIZONTAL_ALIGNMENT_CENTER,w,16,ink)

func _process(delta: float):
	if home.visible:
		anim_time += delta
		hero.position.y = (size.y*.5-380) + 8.0*sin(anim_time*.8)
		stand.rotation.y = sin(anim_time*.35)*.12
		hero.queue_redraw()
	else:
		pointers.queue_redraw()

