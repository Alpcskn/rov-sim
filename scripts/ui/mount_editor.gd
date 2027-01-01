extends Control
## Face-on assembly view. Only validated changes reach the workshop and the dive.
const Layout = preload("res://scripts/workshop/equipment_layout.gd")
const LABELS := {"camera":"Sabit kamera", "lasers":"Çift lazer", "sonar":"Ping360 sonar",
	"altimeter":"Altimetre", "led_0":"LED 1", "led_1":"LED 2", "led_2":"LED 3", "led_3":"LED 4"}
const FACES := {"bottom":"Alt", "top":"Üst", "front":"Ön", "rear":"Arka", "left":"Sol", "right":"Sağ"}
const DEFAULT_FACE := {"camera":"bottom", "lasers":"front", "sonar":"top", "altimeter":"bottom"}
const GREEN := Color("72e6c4")
const RED := Color("ff9686")
var ui
var shop
var enabled := false
var layout := Layout.new()
var selected := "camera"
var face := "bottom"
var devices := {}
var faces := {}
var canvas := Control.new()
var caption: Label
var info: Label
var notice: Label
var install: Button
var remove: Button
var ring_button: Button
var angles: Array[HSlider] = []
var readings: Array[Label] = []
var factory := {}
var preset := {}
var dragging := false
var start := Vector2.ZERO
var ghost := {}
var zoom := 1.0
var ready_view := false

func build(console, left: VBoxContainer):
	ui = console
	shop = ui.shop
	hide()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	left.add_theme_constant_override("separation",6)
	ui.caption(left,"KAMERA VE SENSÖRLER")
	for id in ["camera","lasers","sonar","altimeter"]:
		devices[id] = _toggle(left,LABELS[id],select_part.bind(id))
	ui.caption(left,"EK AYDINLATMA")
	var grid := GridContainer.new()
	grid.columns = 2
	left.add_child(grid)
	for i in 4:
		var id := "led_%d" % i
		devices[id] = _toggle(grid,LABELS[id],select_part.bind(id))
	ring_button = ui.action(left,"Kamera + 4 ışık",fit_ring,"",true,49,19)
	ui.hint(left,"İki ön far sabit. Ek ışıkları birlikte veya tek tek taşıyabilirsin.")
	ui._rule(left)
	info = ui.hint(left,"")

	var right: VBoxContainer = ui._panel(self,PRESET_RIGHT_WIDE,-400,170,-30,-88)
	right.add_theme_constant_override("separation",9)
	caption = ui._label(right,"",22,ui.ICE,true)
	ui._rule(right)
	ui.caption(right,"MONTAJ YÜZÜ")
	var surfaces := GridContainer.new()
	surfaces.columns = 3
	right.add_child(surfaces)
	for f in FACES:
		faces[f] = _toggle(surfaces,FACES[f],select_face.bind(f))
	install = ui.action(right,"Önerilen noktaya tak",use_preset,"",false,45,17)
	ui.caption(right,"YÜZEYE GÖRE AÇI")
	for i in 3:
		var row := HBoxContainer.new()
		right.add_child(row)
		var label: Label = ui._label(row,["Eğim","Yön","Dönüş"][i],16,ui.MUTED)
		label.custom_minimum_size = Vector2(60,34)
		var s := HSlider.new()
		s.max_value = 180 if i == 2 else 60
		s.min_value = -s.max_value
		s.step = 1
		s.scrollable = false
		s.size_flags_horizontal = SIZE_EXPAND_FILL
		s.size_flags_vertical = SIZE_SHRINK_CENTER
		row.add_child(s)
		angles.append(s)
		var reading: Label = ui._label(row,"0°",16,ui.WHITE,true)
		reading.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		reading.custom_minimum_size.x = 56
		readings.append(reading)
		s.value_changed.connect(_on_angle.bind(i))
		s.drag_ended.connect(_finish_angle)
		s.gui_input.connect(_angle_key)
	remove = ui.action(right,"Parçayı sök",detach,"",false,41,16)
	ui._elastic(right)
	notice = ui.hint(right,"")
	notice.custom_minimum_size.y = 55
	ui.action(right,"DALIŞA BAŞLA",shop._on_launch_dive,"play",true,52,19)

	var frame := Control.new()
	ui._place(self,frame,PRESET_FULL_RECT,442,170,-420,-88)
	frame.mouse_filter = MOUSE_FILTER_IGNORE
	frame.draw.connect(_draw_grid.bind(frame))
	var image := TextureRect.new()
	ui._place(frame,image,PRESET_FULL_RECT,0,0,0,0)
	image.texture = ui.preview.get_texture()
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.mouse_filter = MOUSE_FILTER_IGNORE
	ui._place(frame,canvas,PRESET_FULL_RECT,0,0,0,0)
	canvas.clip_contents = true
	canvas.mouse_default_cursor_shape = CURSOR_CROSS
	canvas.draw.connect(_markers)
	canvas.gui_input.connect(_mouse)
	canvas.resized.connect(_frame_camera)
	var help: VBoxContainer = ui._panel(self,PRESET_BOTTOM_WIDE,-2,-65,2,2,15)
	var text: Label = ui._label(help,"+   Önerilen nokta       /       Sol tık   Yerleştir       /       Sürükle   Taşı       /       Tekerlek   Yakınlaştır       /       Altın   Seçili parça",17,ui.WHITE)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _toggle(parent: Control, title: String, cb: Callable) -> Button:
	var b: Button = ui.action(parent,title,cb,"",false,43,17)
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.toggle_mode = true
	return b

func set_open(value: bool):
	enabled = value
	visible = value
	dragging = false
	ready_view = false
	ghost.clear()
	ui.summary_panel.visible = not value
	ui.foot_panel.visible = not value
	ui.stand.rotation = Vector3.ZERO
	if value:
		zoom = 1.0
		_message("Bir yüz seç, ardından + işaretine veya gövdeye tıkla.")
	else:
		ui.preview.size = Vector2i(1040,810)
		ui.lens.projection = Camera3D.PROJECTION_PERSPECTIVE

func _records() -> Dictionary:
	return shop._active_cfg.accessories.get("mount_layout",{}).duplicate(true)

func refresh_view():
	layout.setup(shop.rov)
	# A kit can have sensors before the first manual edit. Give the real
	# factory pods the same handles without turning them into custom mounts.
	factory.clear()
	var records := _records()
	for id in shop.rov._equipment_mounts:
		if records.has(id) or not LABELS.has(id):
			continue
		var pod: Node3D = shop.rov._equipment_mounts[id]
		var xf := ROVAssetLoader.local_transform_in(pod,shop.rov)
		var axis := Vector3.UP if id == "sonar" else (Vector3.DOWN if id == "altimeter" else Vector3.FORWARD)
		var aim := (xf.basis * axis).normalized()
		var surface := "bottom"
		for f in FACES:
			if aim.dot(Layout.normal(f)) > aim.dot(Layout.normal(surface)):
				surface = f
		factory[id] = {"face":surface, "position":Layout._array(xf.origin)}
	ui.stand.position = Vector3.ZERO
	ready_view = true
	_sync()
	_frame_camera()

func _frame_camera():
	if not ready_view or canvas.size.x < 1 or canvas.size.y < 1:
		return
	var lens: Camera3D = ui.lens
	var n := Layout.normal(face)
	var up := Vector3.FORWARD if absf(n.y) > .95 else Vector3.UP
	var view := Basis.looking_at(-n,up)
	var size: Vector3 = view.inverse() * layout.bounds.size
	ui.preview.size = Vector2i(canvas.size * 1.4)
	lens.projection = Camera3D.PROJECTION_ORTHOGONAL
	lens.size = maxf(absf(size.y)+.21,(absf(size.x)+.21)*canvas.size.y/canvas.size.x) * 1.10 / zoom
	lens.transform = Transform3D(view, layout.bounds.get_center()+n*2.5)
	ui.preview.render_target_update_mode = SubViewport.UPDATE_ONCE
	canvas.queue_redraw()

func select_part(id: String):
	selected = id
	var rec: Dictionary = _records().get(id,factory.get(id,{}))
	select_face(rec.get("face", DEFAULT_FACE.get(id, _records().get("camera",{}).get("face","bottom"))))

func select_face(f: String):
	face = f
	dragging = false
	ghost = {}
	zoom = 1.0
	_sync()
	_frame_camera()
	_message("Parçayı + noktasına takabilir veya konumu kendin seçebilirsin.")

func _installed(id: String) -> bool:
	var cfg: ROVConfig = shop._active_cfg
	if id == "camera":
		return cfg.has_aux_camera()
	if id.begins_with("led_"):
		return shop.rov._equipment_mounts.has(id)
	return cfg.accessories.get("has_"+id,false)

func _sync():
	var records := _records()
	for id in devices:
		var b: Button = devices[id]
		b.set_pressed_no_signal(id == selected)
		var active := _installed(id)
		b.text = LABELS[id] + ("   •  Takılı" if active else "")
		b.add_theme_color_override("font_color",ui.GOLD if id == selected else (GREEN if active else ui.WHITE))
	for f in faces:
		faces[f].set_pressed_no_signal(f == face)
	caption.text = LABELS[selected]
	remove.visible = _installed(selected)
	install.text = "Önerilen noktaya taşı" if remove.visible else "Önerilen noktaya tak"
	var rec: Dictionary = records.get(selected,{})
	var linked: bool = records.get("camera",{}).get("ring",false)
	ring_button.visible = not linked
	remove.text = "Kamera ve ışıkları sök" if linked and selected == "camera" else "Parçayı sök"
	var offset: Array = rec.get("offset",[0,0,0]) if rec.get("face","") == face else [0,0,0]
	for i in 3:
		angles[i].set_value_no_signal(offset[i])
		readings[i].text = "%d°" % offset[i]
	preset = layout.preset(selected,face)
	var where: String = FACES.get(rec.get("face",""),"Fabrika yuvası" if remove.visible else "Takılı değil")
	if factory.has(selected):
		where = FACES[factory[selected].face] + " · Fabrika"
	info.text = "%s   /   %s\nBu tasarım ve dalış için geçerli." % [LABELS[selected],where]
	if linked:
		info.text = "Kamera + 4 ışık birlikte takılı\n" + info.text
	canvas.queue_redraw()

func _message(text: String, error := false):
	notice.text = text
	notice.add_theme_color_override("font_color",RED if error else ui.ICE)
func _offset() -> Vector3:
	return Vector3(angles[0].value, angles[1].value, angles[2].value)

func _on_angle(value: float, i: int):
	readings[i].text = "%d°" % value

func _angle_key(event: InputEvent):
	if event is InputEventKey and event.pressed:
		_finish_angle.call_deferred(true)

func _finish_angle(changed: bool):
	if not changed:
		return
	var rec: Dictionary = _records().get(selected,{})
	if rec.get("face","") != face:
		_message("Açı hazır. Uygulamak için bir konum seç.")
		return
	_commit(_trial(Layout._vec(rec.position)))

func _trial(point: Vector3) -> Dictionary:
	var records := _records()
	var rec := layout.place(selected,face,point,_offset())
	if selected == "camera" and records.get("camera",{}).get("ring",false):
		rec.ring = true
		records.merge(layout.ring(rec),true)
	elif selected.begins_with("led_") and records.has("camera"):
		records.camera.erase("ring")
	records[selected] = rec
	return records

func use_preset():
	_commit(_trial(Layout._vec(preset.position)))

func fit_ring():
	var records := _records()
	var cam: Dictionary = records.get("camera",{})
	if cam.is_empty():
		cam = layout.preset("camera",face if selected == "camera" else "bottom")
	cam.ring = true
	records.camera = cam
	records.merge(layout.ring(cam),true)
	selected = "camera"
	face = cam.face
	_frame_camera()
	_commit(records,"Kamera ve dört ışık birlikte hareket eder. Tek ışığı taşıyarak grubu ayırabilirsin.")

func detach():
	var records := _records()
	var cfg: ROVConfig = shop._active_cfg
	if selected == "camera" and records.get("camera",{}).get("ring",false):
		for i in 4:
			records.erase("led_%d" % i)
	if selected.begins_with("led_") and records.has("camera"):
		records.camera.erase("ring")
	# Factory kit components do not yet have a mount record.
	if not records.erase(selected):
		if selected == "camera":
			cfg.accessories.aux_camera.enabled = false
		elif selected.begins_with("led_"):
			for i in range(cfg.lights.size()-1,1,-1):
				var id := str(cfg.lights[i].get("mount_id","led_%d" % (i-2)))
				cfg.lights[i]["mount_id"] = id
				if id == selected:
					cfg.lights.remove_at(i)
		else:
			cfg.accessories["has_"+selected] = false
	_commit(records,"Parça söküldü.")

func _commit(records: Dictionary, success := "Konum ve açı uygulandı."):
	ghost = {}
	dragging = false
	var error := layout.validate(records)
	if not error.is_empty():
		_sync()
		_message(error,true)
		return
	shop._active_cfg.apply_mount_layout(records)
	shop._refresh_equipment_balance()
	_message(success)
	canvas.queue_redraw()

func _project(rec: Dictionary) -> Vector2:
	return ui.lens.unproject_position(Layout._vec(rec.position))*canvas.size/Vector2(ui.preview.size)

func _point(pos: Vector2) -> Vector3:
	var ray: Vector3 = ui.lens.project_ray_origin(pos*Vector2(ui.preview.size)/canvas.size)
	if pos.distance_to(_project(preset)) < 13:
		ray = Layout._vec(preset.position)
	var n := Layout.normal(face)
	return ray - n*ray.dot(n)

func _mouse(event: InputEvent):
	if not ready_view or preset.is_empty():
		return
	if event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and e.pressed:
			zoom = clampf(zoom * (1.12 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1/1.12),.68,2.2)
			_frame_camera()
		if e.button_index != MOUSE_BUTTON_LEFT:
			return
		if e.pressed:
			dragging = true
			start = e.position
			var records := _records()
			records.merge(factory)
			for id in records:
				if records[id].face == face and e.position.distance_to(_project(records[id])) < 15:
					selected = id
					_sync()
					return
			start = Vector2.INF
		elif dragging:
			dragging = false
			ghost = {}
			canvas.queue_redraw()
			if e.position.distance_to(start) < 3 or not Rect2(Vector2.ZERO,canvas.size).has_point(e.position):
				return
			var point := _point(e.position)
			if not layout.bounds.grow(.015).has_point(point):
				_message("Gövde üzerinde bir konum seç.",true)
				return
			_commit(_trial(point))
	elif event is InputEventMouseMotion and dragging:
		var cursor: Vector2 = event.position
		ghost = _trial(_point(cursor))
		var warning := layout.validate(ghost)
		_message(warning if warning != "" else "Uygulamak için bırak.",warning != "")
		canvas.queue_redraw()

func _draw_grid(frame: Control):
	ui._plate(frame,Color("081c2bf5"),ui.EDGE,13.0)
	var c := frame.size*.5
	for axis in [Vector2.RIGHT,Vector2.DOWN]:
		var span := absf(c.dot(axis))-8
		var line := Vector2(axis.y,axis.x)
		var side := line * (c.dot(line)-8)
		for i in range(-int(span/36),int(span/36)+1):
			var pt: Vector2 = c + axis*i*36
			frame.draw_line(pt-side,pt+side,Color("4689a752" if i == 0 else "4689a721"))

func _mark(pos: Vector2, tint: Color, token: String):
	canvas.draw_circle(pos,15,Color("061829e8"))
	canvas.draw_arc(pos,15,0,TAU,40,tint,2,true)
	var width: float = ui.display_font.get_string_size(token,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x
	canvas.draw_string(ui.display_font,pos+Vector2(-width*.5,6),token,HORIZONTAL_ALIGNMENT_LEFT,-1,17,tint)

func _markers():
	if not ready_view or preset.is_empty():
		return
	var records := _records() if ghost.is_empty() else ghost.duplicate()
	records.merge(factory)
	var invalid := not ghost.is_empty() and not layout.validate(ghost).is_empty()
	var target := _project(preset)
	var active: Dictionary = records.get(selected,{})
	if active.get("face","") != face or _project(active).distance_to(target)>24:
		_mark(target,ui.ICE,"+")
	for id in records:
		if records[id].face != face:
			continue
		var pos := _project(records[id])
		var ink: Color = (RED if invalid else ui.GOLD) if id == selected else GREEN
		var token: String = LABELS[id].left(1) if not id.begins_with("led_") else LABELS[id].right(1)
		if id == "camera": token = "K"
		if id == "lasers": token = "L"
		if id == "sonar": token = "S"
		_mark(pos,ink,token)
	canvas.draw_string(ui.display_font,Vector2(20,32),"%s    /    %s yüzü" % [shop._variant_opt.text.get_slice(" (",0),FACES[face]],HORIZONTAL_ALIGNMENT_LEFT,-1,18,ui.ICE)
