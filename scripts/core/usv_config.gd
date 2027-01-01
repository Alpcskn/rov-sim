class_name USVConfig
extends RefCounted

## Engineering configuration & preset factory for ROVLab Surface Vessels (USV / İDA).
## Coordinate convention (matches ROVConfig / Godot 3D):
##   -Z = Forward (Bow / Burun)    +Z = Aft (Stern / Kıç)
##   +Y = Up (Üst)                 -Y = Down (Alt)
##   +X = Starboard (Sancak/Sağ)   -X = Port (İskele/Sol)
##
## ROV-Carrier Balance Rationale:
##   - Kemi Utras (112 N), Kemi Carrier (148 N, outrigger), and BlueBoat (96 N, catamaran)
##     are engineered for ROV carrying and offshore station-keeping: wide metacentric stability,
##     balanced stern cradle geometry, lower loaded drag penalty (+16%), and low loiter power draw.
##   - Kemi Jet (280 N = EXACTLY 2.5 × Kemi Utras 112 N) is the high-speed interceptor & racing
##     platform (~16 kt solo on plane). Carrying a heavy ROV shifts its center of gravity aft,
##     reduces planing lift above 5 kg payload, and adds a +34% deck/transom drag penalty (~9–11 kt).

const GRAVITY: float = 9.80665

var variant_id: String = "kemi_utras"
var display_name: String = "Degz Kemi — Utras (Çift İtici)"
var short_name: String = "Kemi Utras"
var description_tr: String = ""

var hull_type: String = "monohull" # "monohull" | "outrigger" | "catamaran"
var propulsion_type: String = "dual_prop" # "dual_prop" | "waterjet"

var length_m: float = 1.48
var beam_m: float = 0.62
var height_m: float = 0.64
var dry_mass_kg: float = 26.0
var nominal_payload_kg: float = 8.0
var max_payload_kg: float = 14.0

var max_thrust_fwd_n: float = 112.0
var max_thrust_rev_n: float = 85.0
var max_speed_mps: float = 3.6
var planing_enabled: bool = false
var has_reverse_bucket: bool = false
var has_outriggers: bool = false

var livery_id: String = "degz_black" # "degz_black" | "degz_orange" | "tactical_red" | "marine_yellow" | "blue_robotics"
var has_bow_camera: bool = true
var has_led_bar: bool = true
var has_dvl: bool = true
var has_sonar: bool = true
var carry_rov_enabled: bool = true
var payload_role_tr: String = "ROV Taşıma İçin Önerilen (Dengeli Tork)"
var rov_carry_score: int = 5
var support_mode: String = "drift" # "drift" | "loiter" | "follow_rov"

var battery_wh: float = 666.0

var rov_carrier_bay: Dictionary = {
	"cradle_local": Vector3(0.0, 0.125, 0.40),
	"winch_local": Vector3(0.0, 0.34, 0.72),
	"recovery_radius_m": 2.2,
	"max_payload_kg": 14.0,
}


static func create_default() -> USVConfig:
	return create_by_variant("kemi_utras")


static func create_by_variant(vid: String) -> USVConfig:
	var cfg: USVConfig = new()
	match vid:
		"kemi_jet":
			cfg.variant_id = "kemi_jet"
			cfg.display_name = "Degz Kemi — Jet (16 kt Su Jeti)"
			cfg.short_name = "Kemi Jet"
			cfg.description_tr = "Utras'ın tam 2.5× itkisine (280 N) sahip vektörel su jeti (±30° nozul) ve geri itki kepçeli yüksek hızlı planing İDA. ROVsuz ~16 kt intikal/pist performansı; ağır ROV yükünde planing düşer (~9–11 kt)."
			cfg.hull_type = "monohull"
			cfg.propulsion_type = "waterjet"
			cfg.length_m = 1.48
			cfg.beam_m = 0.62
			cfg.height_m = 0.64
			cfg.dry_mass_kg = 27.0
			cfg.nominal_payload_kg = 8.0
			cfg.max_payload_kg = 14.0
			cfg.max_thrust_fwd_n = 280.0 # EXACTLY 2.5 × kemi_utras (112.0 N)
			cfg.max_thrust_rev_n = 145.0
			cfg.max_speed_mps = 8.4
			cfg.planing_enabled = true
			cfg.has_reverse_bucket = true
			cfg.has_outriggers = false
			cfg.livery_id = "degz_black"
			cfg.has_bow_camera = true
			cfg.has_led_bar = true
			cfg.has_dvl = true
			cfg.has_sonar = true
			cfg.carry_rov_enabled = true
			cfg.payload_role_tr = "Hızlı İntikal & Pist (ROV Yükü Performansı Düşürür)"
			cfg.rov_carry_score = 2
			cfg.support_mode = "drift"
			cfg.battery_wh = 666.0
			cfg.rov_carrier_bay = {
				"cradle_local": Vector3(0.0, 0.125, 0.40),
				"winch_local": Vector3(0.0, 0.34, 0.72),
				"recovery_radius_m": 2.2,
				"max_payload_kg": 14.0,
			}
		"kemi_carrier":
			cfg.variant_id = "kemi_carrier"
			cfg.display_name = "Degz Kemi — Carrier (Outrigger Taşıyıcı)"
			cfg.short_name = "Kemi Carrier"
			cfg.description_tr = "Yan denge şamandıralı (outrigger) ve güçlendirilmiş kıç vinçli ana gemi Kemi. Geniş denge momenti ve düşük yük cezası ile KOBRA-6 ve ANAKONDA-8 dahil 24 kg'a kadar ROV taşır."
			cfg.hull_type = "outrigger"
			cfg.propulsion_type = "dual_prop"
			cfg.length_m = 1.68
			cfg.beam_m = 1.18
			cfg.height_m = 0.68
			cfg.dry_mass_kg = 32.0
			cfg.nominal_payload_kg = 15.0
			cfg.max_payload_kg = 24.0
			cfg.max_thrust_fwd_n = 148.0
			cfg.max_thrust_rev_n = 112.0
			cfg.max_speed_mps = 3.5
			cfg.planing_enabled = false
			cfg.has_reverse_bucket = false
			cfg.has_outriggers = true
			cfg.livery_id = "degz_black"
			cfg.has_bow_camera = true
			cfg.has_led_bar = true
			cfg.has_dvl = true
			cfg.has_sonar = true
			cfg.carry_rov_enabled = true
			cfg.payload_role_tr = "Ağır ROV Ana Gemisi (Outrigger)"
			cfg.rov_carry_score = 5
			cfg.support_mode = "drift"
			cfg.battery_wh = 888.0
			cfg.rov_carrier_bay = {
				"cradle_local": Vector3(0.0, 0.135, 0.48),
				"winch_local": Vector3(0.0, 0.38, 0.80),
				"recovery_radius_m": 2.6,
				"max_payload_kg": 24.0,
			}
		"blueboat":
			cfg.variant_id = "blueboat"
			cfg.display_name = "BlueBoat Katamaran (2× M200)"
			cfg.short_name = "BlueBoat"
			cfg.description_tr = "Blue Robotics referans ikiz ponton katamaran. 2× M200 yosun-tutmaz açık pervane (yalnızca pervaneli), yüksek dalga stabilitesi, düşük loiter tüketimi ve uzun menzil."
			cfg.hull_type = "catamaran"
			cfg.propulsion_type = "dual_prop" # Strict rule: BlueBoat is NEVER waterjet!
			cfg.length_m = 1.56
			cfg.beam_m = 1.12
			cfg.height_m = 0.54
			cfg.dry_mass_kg = 24.0
			cfg.nominal_payload_kg = 15.0
			cfg.max_payload_kg = 22.0
			cfg.max_thrust_fwd_n = 96.0
			cfg.max_thrust_rev_n = 74.0
			cfg.max_speed_mps = 2.9
			cfg.planing_enabled = false
			cfg.has_reverse_bucket = false
			cfg.has_outriggers = false
			cfg.livery_id = "blue_robotics"
			cfg.has_bow_camera = true
			cfg.has_led_bar = true
			cfg.has_dvl = true
			cfg.has_sonar = true
			cfg.carry_rov_enabled = true
			cfg.payload_role_tr = "Ultra-Stabil Katamaran Taşıyıcı"
			cfg.rov_carry_score = 5
			cfg.support_mode = "drift"
			cfg.battery_wh = 1064.0
			cfg.rov_carrier_bay = {
				"cradle_local": Vector3(0.0, 0.115, 0.32),
				"winch_local": Vector3(0.0, 0.30, 0.74),
				"recovery_radius_m": 2.6,
				"max_payload_kg": 22.0,
			}
		_:
			cfg.variant_id = "kemi_utras"
			cfg.display_name = "Degz Kemi — Utras (Çift İtici)"
			cfg.short_name = "Kemi Utras"
			cfg.description_tr = "Çift kanallı Degz Utras iticili, yerinde 360° pivot yapabilen dengeli torklu monohull İDA. Düşük loiter tüketimi, hassas DVL konum tutma ve ROV taşıma için önerilen standart platform."
			cfg.hull_type = "monohull"
			cfg.propulsion_type = "dual_prop"
			cfg.length_m = 1.48
			cfg.beam_m = 0.62
			cfg.height_m = 0.64
			cfg.dry_mass_kg = 26.0
			cfg.nominal_payload_kg = 8.0
			cfg.max_payload_kg = 14.0
			cfg.max_thrust_fwd_n = 112.0
			cfg.max_thrust_rev_n = 85.0
			cfg.max_speed_mps = 3.6
			cfg.planing_enabled = false
			cfg.has_reverse_bucket = false
			cfg.has_outriggers = false
			cfg.livery_id = "degz_black"
			cfg.has_bow_camera = true
			cfg.has_led_bar = true
			cfg.has_dvl = true
			cfg.has_sonar = true
			cfg.carry_rov_enabled = true
			cfg.payload_role_tr = "ROV Taşıma İçin Önerilen (Dengeli Tork)"
			cfg.rov_carry_score = 5
			cfg.support_mode = "drift"
			cfg.battery_wh = 666.0
			cfg.rov_carrier_bay = {
				"cradle_local": Vector3(0.0, 0.125, 0.40),
				"winch_local": Vector3(0.0, 0.34, 0.72),
				"recovery_radius_m": 2.2,
				"max_payload_kg": 14.0,
			}
	return cfg


static func get_variant_list() -> Array[Dictionary]:
	var ids: Array[String] = ["kemi_utras", "kemi_jet", "kemi_carrier", "blueboat"]
	var out: Array[Dictionary] = []
	for vid in ids:
		var c := create_by_variant(vid)
		out.append({
			"id": c.variant_id,
			"display_name": c.display_name,
			"short_name": c.short_name,
			"description_tr": c.description_tr,
			"hull_type": c.hull_type,
			"propulsion_type": c.propulsion_type,
			"length_m": c.length_m,
			"beam_m": c.beam_m,
			"height_m": c.height_m,
			"dry_mass_kg": c.dry_mass_kg,
			"nominal_payload_kg": c.nominal_payload_kg,
			"max_payload_kg": c.max_payload_kg,
			"max_thrust_fwd_n": c.max_thrust_fwd_n,
			"max_speed_mps": c.max_speed_mps,
			"max_speed_knots": snappedf(c.max_speed_mps * 1.943844, 0.1),
			"planing_enabled": c.planing_enabled,
			"has_outriggers": c.has_outriggers,
			"has_dvl": c.has_dvl,
			"has_sonar": c.has_sonar,
			"carry_rov_enabled": c.carry_rov_enabled,
			"payload_role_tr": c.payload_role_tr,
			"rov_carry_score": c.rov_carry_score,
			"default_livery": c.livery_id,
		})
	return out


static func get_livery_list() -> Array[Dictionary]:
	var ids: Array[String] = ["degz_black", "degz_orange", "tactical_red", "marine_yellow", "blue_robotics"]
	var out: Array[Dictionary] = []
	for lid in ids:
		var cols: Dictionary = get_livery_colors(lid)
		out.append({
			"id": lid,
			"name": str(cols.get("name", lid)),
			"hull": cols["hull"],
			"accent": cols["accent"],
			"deck": cols["deck"],
			"trim": cols["trim"],
		})
	return out


static func get_livery_colors(p_livery_id: String) -> Dictionary:
	match p_livery_id:
		"degz_black":
			return {
				"name": "Degz Siyah / Karbon (Orijinal)",
				"hull": Color(0.045, 0.050, 0.058, 1.0),
				"deck": Color(0.08, 0.09, 0.10, 1.0),
				"accent": Color(0.84, 0.18, 0.16, 1.0),
				"trim": Color(0.82, 0.85, 0.88, 1.0),
				"bottom": Color(0.03, 0.035, 0.04, 1.0),
			}
		"tactical_red":
			return {
				"name": "Taktik Kırmızı / Karbon",
				"hull": Color(0.80, 0.11, 0.14, 1.0),
				"deck": Color(0.10, 0.11, 0.12, 1.0),
				"accent": Color(0.96, 0.24, 0.20, 1.0),
				"trim": Color(0.14, 0.92, 0.48, 1.0),
				"bottom": Color(0.08, 0.09, 0.10, 1.0),
			}
		"marine_yellow":
			return {
				"name": "Deniz Sarısı / SAR",
				"hull": Color(0.95, 0.74, 0.08, 1.0),
				"deck": Color(0.13, 0.15, 0.17, 1.0),
				"accent": Color(0.96, 0.34, 0.06, 1.0),
				"trim": Color(0.98, 0.90, 0.32, 1.0),
				"bottom": Color(0.10, 0.11, 0.12, 1.0),
			}
		"blue_robotics":
			return {
				"name": "Blue Robotics Mavi / Beyaz",
				"hull": Color(0.06, 0.38, 0.76, 1.0),
				"deck": Color(0.84, 0.88, 0.92, 1.0),
				"accent": Color(0.10, 0.78, 0.96, 1.0),
				"trim": Color(0.04, 0.22, 0.46, 1.0),
				"bottom": Color(0.06, 0.16, 0.32, 1.0),
			}
		_:
			return {
				"name": "Degz Turuncu / Antrasit",
				"hull": Color(0.95, 0.36, 0.06, 1.0),
				"deck": Color(0.12, 0.13, 0.15, 1.0),
				"accent": Color(1.00, 0.58, 0.12, 1.0),
				"trim": Color(0.92, 0.94, 0.96, 1.0),
				"bottom": Color(0.09, 0.10, 0.11, 1.0),
			}


func duplicate_config() -> USVConfig:
	var c: USVConfig = get_script().new()
	c.variant_id = variant_id
	c.display_name = display_name
	c.short_name = short_name
	c.description_tr = description_tr
	c.hull_type = hull_type
	c.propulsion_type = "dual_prop" if variant_id == "blueboat" else propulsion_type
	c.length_m = length_m
	c.beam_m = beam_m
	c.height_m = height_m
	c.dry_mass_kg = dry_mass_kg
	c.nominal_payload_kg = nominal_payload_kg
	c.max_payload_kg = max_payload_kg
	c.max_thrust_fwd_n = max_thrust_fwd_n
	c.max_thrust_rev_n = max_thrust_rev_n
	c.max_speed_mps = max_speed_mps
	c.planing_enabled = false if variant_id == "blueboat" else planing_enabled
	c.has_reverse_bucket = false if variant_id == "blueboat" else has_reverse_bucket
	c.has_outriggers = has_outriggers
	c.livery_id = livery_id
	c.has_bow_camera = has_bow_camera
	c.has_led_bar = has_led_bar
	c.has_dvl = has_dvl
	c.has_sonar = has_sonar
	c.carry_rov_enabled = carry_rov_enabled
	c.payload_role_tr = payload_role_tr
	c.rov_carry_score = rov_carry_score
	c.support_mode = support_mode
	c.battery_wh = battery_wh
	c.rov_carrier_bay = rov_carrier_bay.duplicate(true)
	return c


func get_rov_compatibility_note_tr(rov_mass_kg: float) -> String:
	var m: float = maxf(0.0, rov_mass_kg)
	if not carry_rov_enabled:
		return "ROV taşıma devre dışı (yalnızca solo İDA seyri)."
	if m <= 0.1:
		if variant_id == "kemi_jet":
			return "Solo (ROVsuz): 280 N su jetiyle tam planing hızı (~15–16 kt) ve pist çevikliği."
		return "Solo (ROVsuz): Hafif draft, maksimum menzil ve dengeli seyir."
	if m > max_payload_kg:
		return "Aşırı yük! %.1f kg ROV, %s azami kapasitesini (%.0f kg) aşıyor." % [m, short_name, max_payload_kg]
	if variant_id == "kemi_jet":
		if m > 5.0:
			return "Uyarı: %.1f kg ROV güvertede planing kaldırmasını azaltır ve +34%% direnç ekler (~9–11 kt). ROV taşıma için Utras/Carrier/BlueBoat önerilir." % m
		return "Hafif ROV (%.1f kg): Kıç ağırlığı ve +34%% güverte sürtünmesi nedeniyle solo hızdan yavaştır." % m
	if variant_id == "kemi_carrier":
		return "Mükemmel uyum: Outrigger denge şamandıraları ve güçlendirilmiş vinç ile %.1f kg ROV güvenli taşınır." % m
	if variant_id == "blueboat":
		return "Mükemmel uyum: İkiz ponton katamaran stabilitesi ve düşük loiter tüketimi ile %.1f kg ROV dengeli taşınır." % m
	if m <= nominal_payload_kg:
		return "Önerilen eşleşme: Dengeli tork ve 360° pivot ile %.1f kg ROV verimli taşınır." % m
	return "Kabul edilebilir yük (%.1f / %.0f kg): Draft artar ve seyir hızı ~15–22%% düşer; ağır ROV için Carrier önerilir." % [m, max_payload_kg]
