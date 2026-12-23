class_name HydrostaticAssemblySolver
extends RefCounted

## Unified Parça-Tabanlı Hidrostatik, Kütle/Yüzdürme & Steiner Atalet Motoru (HydrostaticAssemblySolver).
## Shared across parametric presets, imported .STEP/.STL/.OBJ/.GLB CAD hulls, Workshop Balance Studio,
## DynoBench, and 120 Hz runtime ROVVehicle physics.
##
## Features:
##   - 4 physical layers: bare_chassis, cuttable/movable foam_blocks, ballast_weights, detachable accessories
##   - Enclosure inner/outer volume, acrylic vs aluminum thermal conductivity, & Free Surface Effect (FSE)
##   - Depth-dependent foam compressibility & water density scaling
##   - Steiner Parallel Axis dry inertia tensor + hydrodynamic added-mass angular inertia
##   - Least-squares static Pitch/Roll & net-buoyancy physical ballast recommendation assistant

const FOAM_GRADES: Dictionary = {
	"eps_30m": {
		"id": "eps_30m",
		"label": "Ekonomik PU / EPS Köpük (30 m)",
		"density_kg_m3": 120.0,
		"compressibility_per_m": 0.0022,
		"max_depth_m": 30.0,
		"tint": Color(0.84, 0.78, 0.62, 1.0),
	},
	"epoxy_100m": {
		"id": "epoxy_100m",
		"label": "Epoksi Mikrobalon (100 m)",
		"density_kg_m3": 380.0,
		"compressibility_per_m": 0.00055,
		"max_depth_m": 100.0,
		"tint": Color(0.76, 0.34, 0.24, 1.0),
	},
	"syntactic_300m": {
		"id": "syntactic_300m",
		"label": "Derin Deniz Sentetik Köpük (300 m)",
		"density_kg_m3": 480.0,
		"compressibility_per_m": 0.00028,
		"max_depth_m": 300.0,
		"tint": Color(0.76, 0.11, 0.14, 1.0),
	},
}

const BALLAST_MASS_OPTIONS_G: Array[int] = [50, 100, 200, 250, 500, 1000]

const BALLAST_MATERIALS: Dictionary = {
	"lead": {
		"id": "lead",
		"label": "Kurşun (11.340 kg/m³)",
		"density_kg_m3": 11340.0,
	},
	"steel": {
		"id": "steel",
		"label": "Paslanmaz Çelik (7.900 kg/m³)",
		"density_kg_m3": 7900.0,
	},
}

const ENCLOSURE_PRESETS: Dictionary = {
	"acrylic_3in": {
		"id": "acrylic_3in",
		"label": "3\" Akrilik Tüp (100 m | Alçak Isı İletimi)",
		"material": "acrylic",
		"outer_volume_l": 1.73,
		"inner_air_volume_l": 1.42,
		"dry_mass_kg": 0.62,
		"crush_depth_m": 100.0,
		"thermal_k": 0.19,
		"length_m": 0.28,
		"inner_radius_m": 0.038,
		"position": [0.0, 0.012, 0.015],
	},
	"acrylic_4in": {
		"id": "acrylic_4in",
		"label": "4\" Akrilik Tüp (100 m | BlueROV2 Std)",
		"material": "acrylic",
		"outer_volume_l": 3.06,
		"inner_air_volume_l": 2.43,
		"dry_mass_kg": 1.10,
		"crush_depth_m": 100.0,
		"thermal_k": 0.19,
		"length_m": 0.30,
		"inner_radius_m": 0.051,
		"position": [0.0, 0.012, 0.015],
	},
	"aluminum_4in": {
		"id": "aluminum_4in",
		"label": "4\" Alüminyum 6061 Tüp (300 m | Yüksek Soğutma)",
		"material": "aluminum",
		"outer_volume_l": 3.06,
		"inner_air_volume_l": 2.43,
		"dry_mass_kg": 1.95,
		"crush_depth_m": 300.0,
		"thermal_k": 167.0,
		"length_m": 0.30,
		"inner_radius_m": 0.051,
		"position": [0.0, 0.012, 0.015],
	},
}

const ACCESSORY_SPECS: Dictionary = {
	"lumen_led": {
		"label": "Lumen LED Fener",
		"mass_kg": 0.14,
		"vol_l": 0.065,
		"size": Vector3(0.045, 0.045, 0.055),
		"drag_area": Vector3(0.0022, 0.0022, 0.0018),
	},
	"aux_fixed_camera": {
		"label": "İkinci Sabit Kamera",
		"mass_kg": 0.21,
		"vol_l": 0.110,
		"pos": Vector3(0.0, -0.105, -0.02),
		"size": Vector3(0.055, 0.045, 0.065),
		"drag_area": Vector3(0.0030, 0.0035, 0.0026),
	},
	"newton_gripper": {
		"label": "Newton Subsea Kıskaç",
		"mass_kg": 0.36,
		"vol_l": 0.180,
		"pos": Vector3(0.0, -0.078, -0.24),
		"size": Vector3(0.070, 0.055, 0.160),
		"drag_area": Vector3(0.0075, 0.0085, 0.0055),
	},
	"rope_cutter": {
		"label": "Halat / Ağ Kesici",
		"mass_kg": 0.32,
		"vol_l": 0.140,
		"pos": Vector3(0.0, -0.078, -0.235),
		"size": Vector3(0.065, 0.050, 0.145),
		"drag_area": Vector3(0.0060, 0.0070, 0.0048),
	},
	"cleaning_brush": {
		"label": "Temizleme Fırçası",
		"mass_kg": 0.48,
		"vol_l": 0.210,
		"pos": Vector3(0.0, -0.076, -0.250),
		"size": Vector3(0.110, 0.088, 0.165),
		"drag_area": Vector3(0.0110, 0.0115, 0.0085),
	},
	"lift_bag": {
		"label": "Kaldırma Balonu Dispenseri",
		"mass_kg": 0.56,
		"vol_l": 0.240,
		"pos": Vector3(0.0, -0.080, -0.245),
		"size": Vector3(0.095, 0.075, 0.185),
		"drag_area": Vector3(0.0095, 0.0105, 0.0090),
	},
	"thermal_probe": {
		"label": "Termal / Radyasyon Probu",
		"mass_kg": 0.29,
		"vol_l": 0.130,
		"pos": Vector3(0.0, -0.074, -0.248),
		"size": Vector3(0.045, 0.045, 0.195),
		"drag_area": Vector3(0.0052, 0.0058, 0.0042),
	},
	"heavy_arm_5dof": {
		"label": "Ağır 5-Eksen Manipülatör",
		"mass_kg": 1.45,
		"vol_l": 0.480,
		"pos": Vector3(0.0, -0.082, -0.28),
		"size": Vector3(0.110, 0.105, 0.260),
		"drag_area": Vector3(0.0190, 0.0210, 0.0180),
	},
	"ping360_sonar": {
		"label": "Ping360 Tarama Sonarı",
		"mass_kg": 0.38,
		"vol_l": 0.200,
		"pos": Vector3(0.0, 0.134, -0.115),
		"size": Vector3(0.064, 0.072, 0.064),
		"drag_area": Vector3(0.0046, 0.0038, 0.0046),
	},
	"ping1d_altimeter": {
		"label": "Ping1D Altimetre",
		"mass_kg": 0.19,
		"vol_l": 0.085,
		"pos": Vector3(0.0, -0.105, -0.04),
		"size": Vector3(0.046, 0.042, 0.046),
		"drag_area": Vector3(0.0020, 0.0018, 0.0020),
	},
	"dvl_a50": {
		"label": "DVL-A50 Alt Hız Sensörü",
		"mass_kg": 0.42,
		"vol_l": 0.190,
		"pos": Vector3(0.0, -0.112, 0.135),
		"size": Vector3(0.072, 0.038, 0.072),
		"drag_area": Vector3(0.0032, 0.0045, 0.0032),
	},
	"scaling_lasers": {
		"label": "10 cm Çift Lazer",
		"mass_kg": 0.16,
		"vol_l": 0.070,
		"pos": Vector3(0.0, 0.015, -0.22),
		"size": Vector3(0.110, 0.024, 0.042),
		"drag_area": Vector3(0.0014, 0.0022, 0.0012),
	},
	"extra_battery": {
		"label": "Ek 4S LiPo Batarya Tüpü",
		"mass_kg": 1.95,
		"vol_l": 1.250,
		"pos": Vector3(0.0, -0.095, 0.04),
		"size": Vector3(0.088, 0.088, 0.250),
		"drag_area": Vector3(0.0180, 0.0180, 0.0068),
	},
}

const AUX_CAM_PRESETS: Dictionary = {
	"downward": {
		"label": "Alt Zemin Tarama (-90°)",
		"position": [0.0, -0.108, -0.02],
		"rotation_deg": [-90.0, 0.0, 0.0],
	},
	"rear_tether": {
		"label": "Arka Kablo & Pervane (180°)",
		"position": [0.0, 0.040, 0.225],
		"rotation_deg": [-12.0, 180.0, 0.0],
	},
	"gripper_close": {
		"label": "Ön-Alt Kıskaç (-25°)",
		"position": [0.0, -0.042, -0.195],
		"rotation_deg": [-25.0, 0.0, 0.0],
	},
}


static func _v3_from(v: Variant, fallback: Vector3) -> Vector3:
	if v is Vector3:
		return v as Vector3
	if v is Array:
		var a := v as Array
		if a.size() >= 3:
			return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


static func _box_local_inertia(mass_kg: float, size_m: Vector3) -> Vector3:
	var sx: float = maxf(0.02, size_m.x)
	var sy: float = maxf(0.02, size_m.y)
	var sz: float = maxf(0.02, size_m.z)
	return Vector3(
		(mass_kg / 12.0) * (sy * sy + sz * sz),
		(mass_kg / 12.0) * (sx * sx + sz * sz),
		(mass_kg / 12.0) * (sx * sx + sy * sy)
	)


static func build_default_enclosure(variant_id: String) -> Dictionary:
	var key: String = "acrylic_4in"
	if variant_id == "micro_observer":
		key = "acrylic_3in"
	elif variant_id == "goliath_catamaran" or variant_id == "torpedo_hybrid":
		key = "aluminum_4in"
	return (ENCLOSURE_PRESETS[key] as Dictionary).duplicate(true)


static func build_default_accessories(bare: bool = true) -> Dictionary:
	return {
		"gripper_type": "none" if bare else "newton",
		"has_sonar": not bare,
		"has_altimeter": not bare,
		"has_dvl": not bare,
		"has_lasers": not bare,
		"extra_battery": false,
		"aux_camera": {
			"enabled": false,
			"preset": "downward",
			"position": [0.0, -0.108, -0.02],
			"rotation_deg": [-90.0, 0.0, 0.0],
			"fov": 92.0,
		},
	}


static func build_default_battery(variant_id: String) -> Dictionary:
	if variant_id == "goliath_catamaran":
		return {"cells": 6, "capacity_ah": 40.0, "nominal_v": 22.2, "internal_resistance_ohm": 0.015}
	elif variant_id == "micro_observer":
		return {"cells": 4, "capacity_ah": 10.0, "nominal_v": 14.8, "internal_resistance_ohm": 0.028}
	elif variant_id == "bluerov2_heavy":
		return {"cells": 4, "capacity_ah": 22.0, "nominal_v": 14.8, "internal_resistance_ohm": 0.017}
	elif variant_id == "torpedo_hybrid":
		return {"cells": 4, "capacity_ah": 20.0, "nominal_v": 14.8, "internal_resistance_ohm": 0.018}
	return {"cells": 4, "capacity_ah": 18.0, "nominal_v": 14.8, "internal_resistance_ohm": 0.018}


static func make_foam_block(
	id_s: String,
	label_s: String,
	pos: Vector3,
	base_size: Vector3,
	grade: String = "syntactic_300m"
) -> Dictionary:
	var gspec: Dictionary = FOAM_GRADES.get(grade, FOAM_GRADES["syntactic_300m"]) as Dictionary
	return {
		"id": id_s,
		"label": label_s,
		"position": [pos.x, pos.y, pos.z],
		"base_size_m": [base_size.x, base_size.y, base_size.z],
		"cut_scale_xyz": [1.0, 1.0, 1.0],
		"grade": grade,
		"density_kg_m3": float(gspec["density_kg_m3"]),
		"compressibility_per_m": float(gspec["compressibility_per_m"]),
		"enabled": true,
	}


static func make_ballast_weight(
	id_s: String,
	label_s: String,
	pos: Vector3,
	mass_kg: float,
	material: String = "lead"
) -> Dictionary:
	var mspec: Dictionary = BALLAST_MATERIALS.get(material, BALLAST_MATERIALS["lead"]) as Dictionary
	return {
		"id": id_s,
		"label": label_s,
		"position": [pos.x, pos.y, pos.z],
		"mass_kg": clampf(mass_kg, 0.01, 10.0),
		"material": str(mspec["id"]),
		"density_kg_m3": float(mspec["density_kg_m3"]),
	}


static func build_default_foam_blocks(variant_id: String, hull_size: Vector3) -> Array[Dictionary]:
	var blocks: Array[Dictionary] = []
	var sx: float = clampf(hull_size.x, 0.22, 0.90)
	var sy: float = clampf(hull_size.y, 0.16, 0.50)
	var sz: float = clampf(hull_size.z, 0.24, 1.05)

	if variant_id == "bluerov2_heavy":
		# 6 main top modules + 2 heavy lateral wing modules (8 cuttable blocks)
		var b_sz := Vector3(0.146, 0.062, 0.112)
		var y_f: float = 0.114
		var z_rows := [["Ön", -0.128, "f"], ["Orta", 0.0, "m"], ["Arka", 0.128, "a"]]
		for zr in z_rows:
			blocks.append(make_foam_block("foam_%sl" % zr[2], "%s-Sol Sentetik" % zr[0], Vector3(-0.098, y_f, float(zr[1])), b_sz))
			blocks.append(make_foam_block("foam_%sr" % zr[2], "%s-Sağ Sentetik" % zr[0], Vector3(0.098, y_f, float(zr[1])), b_sz))
		var wing_sz := Vector3(0.056, 0.054, 0.355)
		blocks.append(make_foam_block("foam_wl", "Sol Kanat Köpük", Vector3(-0.205, 0.102, 0.0), wing_sz))
		blocks.append(make_foam_block("foam_wr", "Sağ Kanat Köpük", Vector3(0.205, 0.102, 0.0), wing_sz))
	elif variant_id == "torpedo_hybrid":
		var t_sz := Vector3(0.145, 0.052, 0.145)
		for idx_t in range(4):
			var tz: float = lerpf(-0.22, 0.22, float(idx_t) / 3.0)
			blocks.append(make_foam_block("foam_t%d" % idx_t, "Omurga Köpük #%d" % (idx_t + 1), Vector3(0.0, 0.095, tz), t_sz))
	elif variant_id == "goliath_catamaran":
		var c_sz := Vector3(0.168, 0.118, 0.195)
		var c_rows := [["Ön", -0.21, "f"], ["Orta", 0.0, "m"], ["Arka", 0.21, "a"]]
		for cr in c_rows:
			blocks.append(make_foam_block("foam_%sl" % cr[2], "%s-Sol Ponton" % cr[0], Vector3(-0.190, 0.112, float(cr[1])), c_sz))
			blocks.append(make_foam_block("foam_%sr" % cr[2], "%s-Sağ Ponton" % cr[0], Vector3(0.190, 0.112, float(cr[1])), c_sz))
	elif variant_id == "micro_observer":
		var m_sz := Vector3(0.092, 0.044, 0.095)
		for side_x in [-1.0, 1.0]:
			for side_z in [-1.0, 1.0]:
				var lbl_x: String = "Sağ" if side_x > 0 else "Sol"
				var lbl_z: String = "Arka" if side_z > 0 else "Ön"
				blocks.append(make_foam_block(
					"foam_%s%s" % ["f" if side_z < 0 else "a", "r" if side_x > 0 else "l"],
					"%s-%s Mikro Köpük" % [lbl_z, lbl_x],
					Vector3(side_x * 0.052, 0.088, side_z * 0.052),
					m_sz
				))
	elif variant_id == "cad":
		# External CAD models start without extra foam (users add blocks in Tab 2 if needed!)
		return []
	else:
		# BlueROV2 Standard (6 independent cuttable syntactic blocks scaled around 0.338x0.254x0.457)
		var kx: float = sx / 0.338
		var ky: float = sy / 0.254
		var kz: float = sz / 0.457
		var s_sz := Vector3(0.144 * kx, 0.058 * ky, 0.110 * kz)
		var y_f: float = 0.119 * ky
		var rows := [["Ön", -0.128 * kz, "f"], ["Orta", 0.0, "m"], ["Arka", 0.128 * kz, "a"]]
		for r in rows:
			blocks.append(make_foam_block("foam_%sl" % r[2], "%s-Sol Sentetik" % r[0], Vector3(-0.094 * kx, y_f, float(r[1])), s_sz))
			blocks.append(make_foam_block("foam_%sr" % r[2], "%s-Sağ Sentetik" % r[0], Vector3(0.094 * kx, y_f, float(r[1])), s_sz))
	return blocks


static func build_default_ballast_weights(variant_id: String, hull_size: Vector3) -> Array[Dictionary]:
	var weights: Array[Dictionary] = []
	var sx: float = clampf(hull_size.x, 0.22, 0.90)
	var sy: float = clampf(hull_size.y, 0.16, 0.50)
	var sz: float = clampf(hull_size.z, 0.24, 1.05)

	if variant_id == "bluerov2_heavy":
		# 3.40 kg lead calibrated to +0.18 kgf in 1025 seawater & 0.0° static pitch with 2x front LEDs
		weights.append(make_ballast_weight("w_fl", "Ön-Sol 500g Kurşun", Vector3(-0.180, -0.088, -0.092), 0.500, "lead"))
		weights.append(make_ballast_weight("w_fr", "Ön-Sağ 500g Kurşun", Vector3(0.180, -0.088, -0.092), 0.500, "lead"))
		weights.append(make_ballast_weight("w_ml", "Orta-Sol 500g Kurşun", Vector3(-0.180, -0.088, 0.015), 0.500, "lead"))
		weights.append(make_ballast_weight("w_mr", "Orta-Sağ 500g Kurşun", Vector3(0.180, -0.088, 0.015), 0.500, "lead"))
		weights.append(make_ballast_weight("w_al", "Arka-Sol 500g Kurşun", Vector3(-0.180, -0.088, 0.115), 0.500, "lead"))
		weights.append(make_ballast_weight("w_ar", "Arka-Sağ 500g Kurşun", Vector3(0.180, -0.088, 0.115), 0.500, "lead"))
		weights.append(make_ballast_weight("w_tl", "Arka-Sol Trim 200g", Vector3(-0.180, -0.088, 0.155), 0.200, "lead"))
		weights.append(make_ballast_weight("w_tr", "Arka-Sağ Trim 200g", Vector3(0.180, -0.088, 0.155), 0.200, "lead"))
	elif variant_id == "torpedo_hybrid":
		# 3.00 kg keel lead calibrated to +0.16 kgf in 1025 seawater & 0.0° static pitch
		weights.append(make_ballast_weight("w_kf", "Karina-Ön 1000g Kurşun", Vector3(0.0, -0.102, -0.145), 1.000, "lead"))
		weights.append(make_ballast_weight("w_km", "Karina-Orta 1000g Kurşun", Vector3(0.0, -0.102, 0.000), 1.000, "lead"))
		weights.append(make_ballast_weight("w_ka", "Karina-Arka 1000g Kurşun", Vector3(0.0, -0.102, 0.116), 1.000, "lead"))
	elif variant_id == "goliath_catamaran":
		# 5.30 kg pontoon keel lead calibrated to +0.20 kgf in 1025 seawater & 0.0° static pitch
		for side in [-1.0, 1.0]:
			var s_lbl: String = "Sağ" if side > 0 else "Sol"
			weights.append(make_ballast_weight("w_gf_%s" % s_lbl, "Ön-%s 800g" % s_lbl, Vector3(side * 0.190, -0.138, -0.155), 0.800, "lead"))
			weights.append(make_ballast_weight("w_gm_%s" % s_lbl, "Orta-%s 1000g" % s_lbl, Vector3(side * 0.190, -0.138, 0.000), 1.000, "lead"))
			weights.append(make_ballast_weight("w_ga_%s" % s_lbl, "Arka-%s 850g" % s_lbl, Vector3(side * 0.190, -0.138, 0.175), 0.850, "lead"))
	elif variant_id == "micro_observer":
		# 0.80 kg lower keel lead calibrated to +0.12 kgf in 1025 seawater & 0.0° static pitch
		weights.append(make_ballast_weight("w_ml", "Alt-Sol 250g Kurşun", Vector3(-0.050, -0.095, 0.025), 0.250, "lead"))
		weights.append(make_ballast_weight("w_mr", "Alt-Sağ 250g Kurşun", Vector3(0.050, -0.095, 0.025), 0.250, "lead"))
		weights.append(make_ballast_weight("w_mf", "Alt-Ön 100g Kurşun", Vector3(0.0, -0.095, -0.040), 0.100, "lead"))
		weights.append(make_ballast_weight("w_ma", "Alt-Arka 200g Kurşun", Vector3(0.0, -0.095, 0.062), 0.200, "lead"))
	elif variant_id == "cad":
		return []
	else:
		# BlueROV2 Standard calibrated 2.50 kg total lead (+0.20 kgf in 1025 seawater, 0.0° static pitch!)
		var kx: float = sx / 0.338
		var ky: float = sy / 0.254
		var kz: float = sz / 0.457
		var xb: float = 0.145 * kx
		var yb: float = -0.102 * ky
		weights.append(make_ballast_weight("w_fl", "Ön-Sol 250g Kurşun", Vector3(-xb, yb, -0.110 * kz), 0.250, "lead"))
		weights.append(make_ballast_weight("w_fr", "Ön-Sağ 250g Kurşun", Vector3(xb, yb, -0.110 * kz), 0.250, "lead"))
		weights.append(make_ballast_weight("w_ml", "Orta-Sol 500g Kurşun", Vector3(-xb, yb, 0.015 * kz), 0.500, "lead"))
		weights.append(make_ballast_weight("w_mr", "Orta-Sağ 500g Kurşun", Vector3(xb, yb, 0.015 * kz), 0.500, "lead"))
		weights.append(make_ballast_weight("w_al", "Arka-Sol 500g Kurşun", Vector3(-xb, yb, 0.156 * kz), 0.500, "lead"))
		weights.append(make_ballast_weight("w_ar", "Arka-Sağ 500g Kurşun", Vector3(xb, yb, 0.156 * kz), 0.500, "lead"))
	return weights


static func _build_bare_chassis_parts(config: ROVConfig) -> Array[Dictionary]:
	# Custom CAD Hull base element (when cad_base_mass_kg is populated from importer)
	if not config.cad_file_path.is_empty() and config.cad_base_mass_kg > 0.05:
		return [
			{
				"kind": "cad_hull",
				"pos": config.cad_base_cog,
				"cob_pos": config.cad_base_cob,
				"size": config.hull_size_hint,
				"mass_kg": config.cad_base_mass_kg,
				"vol_l": maxf(0.2, config.cad_base_volume_l),
				"compressibility": 0.00018,
				"drag_area": Vector3.ZERO,
				"cd": 1.0,
			}
		]

	var vid: String = config.variant_id
	var sx: float = clampf(config.hull_size_hint.x, 0.20, 1.10)
	var sy: float = clampf(config.hull_size_hint.y, 0.14, 0.60)
	var sz: float = clampf(config.hull_size_hint.z, 0.22, 1.25)

	if vid == "bluerov2_heavy":
		return [
			{"kind": "chassis", "pos": Vector3(0.0, 0.025, -0.015), "size": Vector3(0.11, 0.11, 0.26), "mass_kg": 1.85, "vol_l": 0.0, "compressibility": 0.0},
			{"kind": "chassis", "pos": Vector3(0.0, 0.068, 0.0), "size": Vector3(0.36, 0.02, 0.40), "mass_kg": 0.90, "vol_l": 0.34, "compressibility": 0.0},
			{"kind": "chassis", "pos": Vector3(0.0, -0.082, 0.015), "size": Vector3(0.088, 0.088, 0.25), "mass_kg": 1.75, "vol_l": 1.80, "compressibility": 0.00005},
			{"kind": "chassis", "pos": Vector3(0.0, -0.104, 0.0), "size": Vector3(0.40, 0.025, 0.45), "mass_kg": 1.25, "vol_l": 1.65, "compressibility": 0.00015},
		]
	elif vid == "torpedo_hybrid":
		return [
			{"kind": "chassis", "pos": Vector3(0.0, 0.008, 0.015), "size": Vector3(0.20, 0.20, 0.72), "mass_kg": 3.45, "vol_l": 4.20, "compressibility": 0.00005},
			{"kind": "chassis", "pos": Vector3(0.0, -0.048, 0.020), "size": Vector3(0.12, 0.07, 0.48), "mass_kg": 2.35, "vol_l": 1.85, "compressibility": 0.00008},
		]
	elif vid == "goliath_catamaran":
		return [
			{"kind": "chassis", "pos": Vector3(0.0, 0.032, 0.0), "size": Vector3(0.48, 0.08, 0.56), "mass_kg": 6.40, "vol_l": 2.40, "compressibility": 0.00005},
			{"kind": "chassis", "pos": Vector3(0.0, -0.082, 0.020), "size": Vector3(0.14, 0.14, 0.46), "mass_kg": 5.20, "vol_l": 3.80, "compressibility": 0.00005},
			{"kind": "chassis", "pos": Vector3(0.0, -0.135, 0.0), "size": Vector3(0.54, 0.04, 0.64), "mass_kg": 4.10, "vol_l": 4.60, "compressibility": 0.00015},
		]
	elif vid == "micro_observer":
		return [
			{"kind": "chassis", "pos": Vector3(0.0, 0.012, -0.005), "size": Vector3(0.18, 0.14, 0.18), "mass_kg": 1.55, "vol_l": 1.10, "compressibility": 0.00008},
			{"kind": "chassis", "pos": Vector3(0.0, -0.052, 0.005), "size": Vector3(0.12, 0.07, 0.14), "mass_kg": 1.15, "vol_l": 0.85, "compressibility": 0.00010},
		]

	# Default / BlueROV2 Standard bare chassis sub-elements (calibrated so no-foam BG_y <= 0 & no-ballast > +1.8 kgf!)
	var kx: float = sx / 0.338
	var ky: float = sy / 0.254
	var kz: float = sz / 0.457
	return [
		# Internal Pixhawk/ESC stack & gimbal inside main 4" tube (dry mass only; air vol excluded to avoid double counting)
		{"kind": "chassis", "pos": Vector3(0.0, 0.048 * ky, -0.020 * kz), "size": Vector3(0.08, 0.06, 0.22 * kz), "mass_kg": 1.85, "vol_l": 0.0, "compressibility": 0.0},
		# Upper aluminum top mounting plate & crossbars
		{"kind": "chassis", "pos": Vector3(0.0, 0.076 * ky, 0.0), "size": Vector3(0.28 * kx, 0.02, 0.38 * kz), "mass_kg": 0.85, "vol_l": 0.18, "compressibility": 0.0},
		# Lower 3" sealed battery enclosure + 4S 18Ah LiPo pack (high lower displacement so no-foam capsizes!)
		{"kind": "chassis", "pos": Vector3(0.0, -0.086 * ky, 0.015 * kz), "size": Vector3(0.088, 0.088, 0.25 * kz), "mass_kg": 1.30, "vol_l": 1.75, "compressibility": 0.00005},
		# Lower HDPE side plates & landing skids
		{"kind": "chassis", "pos": Vector3(0.0, -0.104 * ky, 0.0), "size": Vector3(0.32 * kx, 0.025, 0.44 * kz), "mass_kg": 0.85, "vol_l": 1.35, "compressibility": 0.00015},
	]


static func _accum_elem(
	acc: Dictionary,
	depth_m: float,
	kind: String,
	pos_m: Vector3,
	cob_pos: Vector3,
	size_m: Vector3,
	mass_kg: float,
	vol_0_l: float,
	compress_per_m: float,
	drag_area_v: Vector3 = Vector3.ZERO,
	cd_val: float = 1.05,
	exclude_rot_drag: bool = false
) -> void:
	var comp_f: float = clampf(1.0 - compress_per_m * maxf(0.0, depth_m), 0.75, 1.0)
	var v_0: float = maxf(0.0, vol_0_l)
	var v_d: float = v_0 * comp_f
	acc["total_m"] = float(acc["total_m"]) + mass_kg
	acc["total_vol_0"] = float(acc["total_vol_0"]) + v_0
	acc["total_vol_d"] = float(acc["total_vol_d"]) + v_d
	acc["cog_num"] = (acc["cog_num"] as Vector3) + pos_m * mass_kg
	acc["cob_num"] = (acc["cob_num"] as Vector3) + cob_pos * v_d
	acc["comp_num"] = float(acc["comp_num"]) + v_0 * compress_per_m
	var surf_a: float = size_m.x * size_m.y + size_m.y * size_m.z + size_m.x * size_m.z
	var w_cod: float = maxf(0.002, drag_area_v.length() * 6.0 + surf_a)
	acc["cod_num"] = (acc["cod_num"] as Vector3) + pos_m * w_cod
	acc["cod_weight_sum"] = float(acc["cod_weight_sum"]) + w_cod
	acc["extra_drag_area"] = (acc["extra_drag_area"] as Vector3) + drag_area_v
	(acc["elements"] as Array[Dictionary]).append({
		"kind": kind,
		"pos": pos_m,
		"cob_pos": cob_pos,
		"size": size_m,
		"mass_kg": mass_kg,
		"vol_l": v_0,
		"compressibility": compress_per_m,
		"drag_area": drag_area_v,
		"cd": cd_val,
		"exclude_rot_drag": exclude_rot_drag,
	})


static func solve(config: ROVConfig, water_density_override: float = -1.0, depth_m: float = 0.0) -> Dictionary:
	var rho: float = water_density_override if water_density_override > 100.0 else config.water_density
	var elements: Array[Dictionary] = []
	var acc_st: Dictionary = {
		"total_m": 0.0,
		"total_vol_0": 0.0,
		"total_vol_d": 0.0,
		"cog_num": Vector3.ZERO,
		"cob_num": Vector3.ZERO,
		"cod_num": Vector3.ZERO,
		"cod_weight_sum": 0.0,
		"comp_num": 0.0,
		"extra_drag_area": Vector3.ZERO,
		"elements": elements,
	}

	# 1) Bare Chassis subparts
	for bp in _build_bare_chassis_parts(config):
		var bp_sz: Vector3 = bp.get("size", Vector3(0.25, 0.12, 0.35)) as Vector3
		var bp_pos: Vector3 = bp.get("pos", Vector3.ZERO) as Vector3
		var bp_cob: Vector3 = bp.get("cob_pos", bp_pos) as Vector3
		var bp_vol: float = float(bp.get("vol_l", 0.0))
		var bp_da: Vector3 = bp.get("drag_area", Vector3(bp_sz.y * bp_sz.z * 0.18, bp_sz.x * bp_sz.z * 0.22, bp_sz.x * bp_sz.y * 0.18)) as Vector3
		if not config.cad_file_path.is_empty() and str(bp.get("kind", "")) == "cad_hull":
			bp_da = Vector3.ZERO
		_accum_elem(
			acc_st, depth_m,
			str(bp.get("kind", "chassis")),
			bp_pos, bp_cob, bp_sz,
			float(bp.get("mass_kg", 1.0)),
			bp_vol,
			float(bp.get("compressibility", 0.0)),
			bp_da if not config.cad_file_path.is_empty() else Vector3.ZERO,
			1.05,
			not config.cad_file_path.is_empty() and str(bp.get("kind", "")) == "cad_hull"
		)

	# 2) Pressure Electronics Enclosure (for parametric configs; CAD hulls already include their tube in cad_base)
	var encl: Dictionary = config.enclosure
	var encl_crush_m: float = float(encl.get("crush_depth_m", 100.0))
	if config.cad_file_path.is_empty() and not encl.is_empty():
		var ep: Vector3 = _v3_from(encl.get("position", [0.0, 0.012, 0.015]), Vector3(0.0, 0.012, 0.015))
		var e_len: float = float(encl.get("length_m", 0.30))
		var e_rad: float = float(encl.get("inner_radius_m", 0.051)) * 1.12
		var e_sz := Vector3(e_rad * 2.0, e_rad * 2.0, e_len)
		_accum_elem(
			acc_st, depth_m,
			"enclosure",
			ep, ep, e_sz,
			float(encl.get("dry_mass_kg", 1.10)),
			float(encl.get("outer_volume_l", 3.06)),
			0.00004,
			Vector3.ZERO,
			0.90,
			false
		)

	# 3) Cuttable / Movable Foam Blocks
	for fb_raw in config.foam_blocks:
		if not (fb_raw is Dictionary):
			continue
		var fb: Dictionary = fb_raw as Dictionary
		if not bool(fb.get("enabled", true)):
			continue
		var b_sz: Vector3 = _v3_from(fb.get("base_size_m", [0.14, 0.06, 0.11]), Vector3(0.14, 0.06, 0.11))
		var c_sc: Vector3 = _v3_from(fb.get("cut_scale_xyz", [1.0, 1.0, 1.0]), Vector3.ONE).clamp(Vector3(0.10, 0.10, 0.10), Vector3(1.5, 1.5, 1.5))
		var eff_sz := Vector3(b_sz.x * c_sc.x, b_sz.y * c_sc.y, b_sz.z * c_sc.z)
		var vol_m3: float = eff_sz.x * eff_sz.y * eff_sz.z
		var f_dens: float = clampf(float(fb.get("density_kg_m3", 480.0)), 40.0, 950.0)
		var f_mass: float = vol_m3 * f_dens
		var f_vol_l: float = vol_m3 * 1000.0
		var f_pos: Vector3 = _v3_from(fb.get("position", [0.0, 0.10, 0.0]), Vector3(0.0, 0.10, 0.0))
		var f_comp: float = clampf(float(fb.get("compressibility_per_m", 0.00028)), 0.0, 0.005)
		var f_da := Vector3(eff_sz.y * eff_sz.z * 0.45, eff_sz.x * eff_sz.z * 0.45, eff_sz.x * eff_sz.y * 0.35)
		_accum_elem(acc_st, depth_m, "foam", f_pos, f_pos, eff_sz, f_mass, f_vol_l, f_comp, Vector3.ZERO if config.cad_file_path.is_empty() else f_da, 1.15, false)

	# 4) Free Lead / Steel Ballast Weights
	for bw_raw in config.ballast_weights:
		if not (bw_raw is Dictionary):
			continue
		var bw: Dictionary = bw_raw as Dictionary
		if not bool(bw.get("enabled", true)):
			continue
		var bm_kg: float = maxf(0.005, float(bw.get("mass_kg", 0.20)))
		var b_dens: float = maxf(1000.0, float(bw.get("density_kg_m3", 11340.0)))
		var b_vol_l: float = (bm_kg / b_dens) * 1000.0
		var side_m: float = pow(bm_kg / b_dens, 1.0 / 3.0)
		var b_pos: Vector3 = _v3_from(bw.get("position", [0.0, -0.09, 0.0]), Vector3(0.0, -0.09, 0.0))
		_accum_elem(acc_st, depth_m, "ballast", b_pos, b_pos, Vector3(side_m, side_m * 0.7, side_m * 1.4), bm_kg, b_vol_l, 0.0, Vector3.ZERO, 1.0, false)

	# 5) Mounted Thrusters (authentic dry mass & submerged displacement on hull corners!)
	for t in config.thrusters:
		var mdl: String = str(t.get("model", "T200"))
		var lib: Dictionary = ROVConfig.THRUSTER_LIBRARY.get(mdl, ROVConfig.THRUSTER_LIBRARY["T200"]) as Dictionary
		var tm: float = float(t.get("mass_kg", lib.get("mass_kg", 0.344)))
		var tv: float = float(t.get("vol_l", lib.get("vol_l", 0.184)))
		var tp: Vector3 = ROVConfig.get_thruster_pos_local(t)
		_accum_elem(acc_st, depth_m, "thruster", tp, tp, Vector3(0.09, 0.09, 0.11), tm, tv, 0.0, Vector3.ZERO, 1.0, false)

	# 6) Enabled Lumen LED Headlights (0..6 positionable)
	var led_spec: Dictionary = ACCESSORY_SPECS["lumen_led"] as Dictionary
	for l_raw in config.lights:
		if not (l_raw is Dictionary):
			continue
		var ld: Dictionary = l_raw as Dictionary
		if not bool(ld.get("enabled", true)):
			continue
		var lp: Vector3 = _v3_from(ld.get("position", [0.0, 0.05, -0.22]), Vector3(0.0, 0.05, -0.22))
		_accum_elem(
			acc_st, depth_m,
			"accessory_led", lp, lp,
			led_spec["size"] as Vector3,
			float(led_spec["mass_kg"]),
			float(led_spec["vol_l"]),
			0.0,
			led_spec["drag_area"] as Vector3,
			1.05,
			false
		)

	# 7) Detachable Equipment Modules (Single-slot mutually exclusive Front Tool / Heavy Arm + Sensors)
	var acc: Dictionary = config.accessories
	var front_t: String = config.get_front_tool_id()
	if front_t == "heavy_arm_5dof":
		var hs: Dictionary = ACCESSORY_SPECS["heavy_arm_5dof"] as Dictionary
		_accum_elem(acc_st, depth_m, "accessory_heavy_arm", hs["pos"] as Vector3, hs["pos"] as Vector3, hs["size"] as Vector3, float(hs["mass_kg"]), float(hs["vol_l"]), 0.0, hs["drag_area"] as Vector3, 1.22, false)
	elif front_t != "none":
		var tool_key: String = "newton_gripper" if front_t == "newton" else front_t
		if ACCESSORY_SPECS.has(tool_key):
			var gs: Dictionary = ACCESSORY_SPECS[tool_key] as Dictionary
			_accum_elem(acc_st, depth_m, "accessory_gripper", gs["pos"] as Vector3, gs["pos"] as Vector3, gs["size"] as Vector3, float(gs["mass_kg"]), float(gs["vol_l"]), 0.0, gs["drag_area"] as Vector3, 1.15, false)

	if bool(acc.get("has_sonar", false)):
		var ss: Dictionary = ACCESSORY_SPECS["ping360_sonar"] as Dictionary
		_accum_elem(acc_st, depth_m, "accessory_sonar", ss["pos"] as Vector3, ss["pos"] as Vector3, ss["size"] as Vector3, float(ss["mass_kg"]), float(ss["vol_l"]), 0.0, ss["drag_area"] as Vector3, 1.10, false)

	if bool(acc.get("has_altimeter", false)):
		var als: Dictionary = ACCESSORY_SPECS["ping1d_altimeter"] as Dictionary
		_accum_elem(acc_st, depth_m, "accessory_alt", als["pos"] as Vector3, als["pos"] as Vector3, als["size"] as Vector3, float(als["mass_kg"]), float(als["vol_l"]), 0.0, als["drag_area"] as Vector3, 1.05, false)

	if bool(acc.get("has_dvl", false)):
		var ds: Dictionary = ACCESSORY_SPECS["dvl_a50"] as Dictionary
		_accum_elem(acc_st, depth_m, "accessory_dvl", ds["pos"] as Vector3, ds["pos"] as Vector3, ds["size"] as Vector3, float(ds["mass_kg"]), float(ds["vol_l"]), 0.0, ds["drag_area"] as Vector3, 1.10, false)

	if bool(acc.get("has_lasers", false)):
		var las: Dictionary = ACCESSORY_SPECS["scaling_lasers"] as Dictionary
		_accum_elem(acc_st, depth_m, "accessory_lasers", las["pos"] as Vector3, las["pos"] as Vector3, las["size"] as Vector3, float(las["mass_kg"]), float(las["vol_l"]), 0.0, las["drag_area"] as Vector3, 1.0, false)

	if bool(acc.get("extra_battery", false)):
		var bs: Dictionary = ACCESSORY_SPECS["extra_battery"] as Dictionary
		_accum_elem(acc_st, depth_m, "accessory_battery", bs["pos"] as Vector3, bs["pos"] as Vector3, bs["size"] as Vector3, float(bs["mass_kg"]), float(bs["vol_l"]), 0.00004, bs["drag_area"] as Vector3, 1.05, false)

	var aux_raw: Variant = acc.get("aux_camera", {})
	if aux_raw is Dictionary and bool((aux_raw as Dictionary).get("enabled", false)):
		var ac_spec: Dictionary = ACCESSORY_SPECS["aux_fixed_camera"] as Dictionary
		var ac_p: Vector3 = _v3_from((aux_raw as Dictionary).get("position", ac_spec["pos"]), ac_spec["pos"] as Vector3)
		_accum_elem(acc_st, depth_m, "accessory_aux_cam", ac_p, ac_p, ac_spec["size"] as Vector3, float(ac_spec["mass_kg"]), float(ac_spec["vol_l"]), 0.0, ac_spec["drag_area"] as Vector3, 1.05, false)

	var total_m: float = maxf(0.5, float(acc_st["total_m"]))
	var total_vol_0: float = float(acc_st["total_vol_0"])
	var total_vol_d: float = maxf(0.2, float(acc_st["total_vol_d"]))
	var cog_num: Vector3 = acc_st["cog_num"] as Vector3
	var cob_num: Vector3 = acc_st["cob_num"] as Vector3
	var cod_num: Vector3 = acc_st["cod_num"] as Vector3
	var cod_weight_sum: float = float(acc_st["cod_weight_sum"])
	var comp_num: float = float(acc_st["comp_num"])
	var extra_drag_area: Vector3 = acc_st["extra_drag_area"] as Vector3
	var cog: Vector3 = cog_num / total_m
	var cob: Vector3 = cob_num / total_vol_d
	var cod: Vector3 = cod_num / maxf(0.01, cod_weight_sum)
	var bg: Vector3 = cob - cog

	# Steiner Parallel Axis Theorem for both dry mass Inertia I and Hydrodynamic Added-Mass Inertia I_A!
	var i_dry := Vector3.ZERO
	var i_added := Vector3.ZERO
	for el in elements:
		var p: Vector3 = el["pos"] as Vector3
		var pcob: Vector3 = el["cob_pos"] as Vector3
		var sz_e: Vector3 = el["size"] as Vector3
		var em: float = float(el["mass_kg"])
		var ev_kg: float = float(el["vol_l"]) * 0.001 * rho * 0.72
		var d: Vector3 = p - cog
		var dcob: Vector3 = pcob - cog
		var i_loc: Vector3 = _box_local_inertia(em, sz_e)
		i_dry += Vector3(
			i_loc.x + em * (d.y * d.y + d.z * d.z),
			i_loc.y + em * (d.x * d.x + d.z * d.z),
			i_loc.z + em * (d.x * d.x + d.y * d.y)
		)
		var ia_loc: Vector3 = _box_local_inertia(ev_kg, sz_e)
		i_added += Vector3(
			ia_loc.x + ev_kg * (dcob.y * dcob.y + dcob.z * dcob.z),
			ia_loc.y + ev_kg * (dcob.x * dcob.x + dcob.z * dcob.z),
			ia_loc.z + ev_kg * (dcob.x * dcob.x + dcob.y * dcob.y)
		)

	# Baseline hull hydrodynamic drag + Added-Mass Linear
	var hs: Vector3 = config.hull_size_hint
	var bsx: float = maxf(0.16, hs.x)
	var bsy: float = maxf(0.12, hs.y)
	var bsz: float = maxf(0.20, hs.z)
	var half_rho: float = 0.5 * rho
	var base_cd_z: float = 0.68 if config.variant_id == "torpedo_hybrid" else 0.88
	var base_area := Vector3(bsy * bsz * 0.54, bsx * bsz * 0.64, bsx * bsy * 0.50)
	if config.variant_id == "torpedo_hybrid":
		base_area = Vector3(bsy * bsz * 0.62, bsx * bsz * 0.62, bsx * bsy * 0.24)
	elif config.variant_id == "micro_observer":
		base_area = Vector3(bsy * bsz * 0.45, bsx * bsz * 0.48, bsx * bsy * 0.42)

	var total_area: Vector3 = base_area + extra_drag_area
	var drag_q := Vector3(
		clampf(half_rho * 1.05 * total_area.x, 5.0, 260.0),
		clampf(half_rho * 1.15 * total_area.y, 5.0, 300.0),
		clampf(half_rho * base_cd_z * total_area.z, 3.0, 200.0)
	)
	var drag_l := Vector3(
		clampf(drag_q.x * 0.28, 3.0, 65.0),
		clampf(drag_q.y * 0.28, 3.0, 75.0),
		clampf(drag_q.z * 0.30, 2.0, 50.0)
	)
	var drag_a := Vector3(
		clampf(drag_q.y * bsz * 0.16, 0.55, 22.0),
		clampf(drag_q.x * bsz * 0.14, 0.50, 18.0),
		clampf(drag_q.y * bsx * 0.16, 0.55, 22.0)
	)

	var disp_m_total: float = rho * (total_vol_d * 0.001)
	var am_lin := Vector3(
		disp_m_total * clampf(0.45 * (bsz / bsx), 0.22, 1.15),
		disp_m_total * clampf(0.55 * (bsz / bsy), 0.25, 1.25),
		disp_m_total * clampf(0.28 * (bsx / bsz), 0.12, 0.75)
	)

	var disp_mass_kg: float = rho * (total_vol_d * 0.001)
	var net_buoy_kgf: float = disp_mass_kg - total_m
	var eff_comp: float = comp_num / maxf(0.1, total_vol_0)

	var batt: Dictionary = config.battery
	var base_cap_ah: float = float(batt.get("capacity_ah", 18.0))
	var cells: int = maxi(3, int(batt.get("cells", 4)))
	var nom_v: float = float(batt.get("nominal_v", float(cells) * 3.7))
	var r_pack: float = float(batt.get("internal_resistance_ohm", 0.018))
	if bool(acc.get("extra_battery", false)):
		base_cap_ah *= 2.0
		r_pack *= 0.55

	var denom_bg: float = maxf(0.001, absf(bg.y))
	var pitch_deg: float = rad_to_deg(atan2(-bg.z, denom_bg))
	var roll_deg: float = rad_to_deg(atan2(bg.x, denom_bg))
	if bg.y <= 0.0:
		pitch_deg = 180.0 - pitch_deg if pitch_deg >= 0.0 else -180.0 - pitch_deg

	return {
		"dry_mass_kg": snappedf(total_m, 0.001),
		"displaced_volume_liters": snappedf(total_vol_d, 0.001),
		"net_buoyancy_kgf": net_buoy_kgf,
		"cog_offset": cog,
		"cob_offset": cob,
		"cod_offset": cod,
		"bg_vector": bg,
		"bg_y_m": bg.y,
		"is_stable": bg.y > 0.002,
		"static_pitch_deg": pitch_deg,
		"static_roll_deg": roll_deg,
		"inertia_dry": Vector3(maxf(0.02, i_dry.x), maxf(0.02, i_dry.y), maxf(0.02, i_dry.z)),
		"added_mass_linear": am_lin,
		"added_mass_angular": Vector3(maxf(0.015, i_added.x), maxf(0.015, i_added.y), maxf(0.015, i_added.z)),
		"drag_linear": drag_l,
		"drag_quad": drag_q,
		"drag_angular": drag_a,
		"foam_compressibility": eff_comp,
		"crush_depth_m": encl_crush_m,
		"battery_capacity_ah": base_cap_ah,
		"battery_nominal_v": nom_v,
		"battery_r_pack_ohm": r_pack,
		"elements": elements,
	}


static func compute_free_surface_bg_loss(config: ROVConfig, leak_water_kg: float, water_density: float) -> float:
	if config == null or leak_water_kg <= 0.02:
		return 0.0
	var encl: Dictionary = config.enclosure
	var inner_l: float = float(encl.get("inner_air_volume_l", 2.43))
	var max_w_kg: float = maxf(0.1, inner_l * 0.001 * water_density)
	var fill_frac: float = clampf(leak_water_kg / max_w_kg, 0.0, 1.0)
	if fill_frac <= 0.05 or fill_frac >= 0.90:
		return 0.0
	var l_tube: float = float(encl.get("length_m", 0.30))
	var r_in: float = float(encl.get("inner_radius_m", 0.051))
	var chord_term: float = maxf(0.0, 1.0 - pow(2.0 * fill_frac - 1.0, 2.0))
	var w_su: float = 2.0 * r_in * sqrt(chord_term)
	var i_surf: float = (1.0 / 12.0) * l_tube * pow(w_su, 3.0)
	var v_disp_m3: float = maxf(0.001, config.displaced_volume_liters * 0.001)
	return i_surf / v_disp_m3


static func compute_ballast_recommendation(config: ROVConfig) -> Dictionary:
	var sol: Dictionary = solve(config)
	var rho: float = config.water_density
	var net_kgf: float = float(sol["net_buoyancy_kgf"])
	var total_m: float = float(sol["dry_mass_kg"])
	var cog: Vector3 = sol["cog_offset"] as Vector3
	var cob: Vector3 = sol["cob_offset"] as Vector3
	var pitch_deg: float = float(sol["static_pitch_deg"])
	var roll_deg: float = float(sol["static_roll_deg"])
	var target_net_kgf: float = 0.20

	var lead_rho: float = 11340.0
	var lead_eff_factor: float = 1.0 - (rho / lead_rho) # ~0.91 kgf net sink per 1 kg lead
	var delta_net: float = net_kgf - target_net_kgf

	# Torque imbalance to bring CoG underneath CoB horizontally (X, Z)
	var bz_err_m: float = cob.z - cog.z
	var bx_err_m: float = cob.x - cog.x

	if absf(delta_net) < 0.14 and absf(pitch_deg) < 1.8 and absf(roll_deg) < 1.8:
		return {
			"action": "balanced",
			"mass_g": 0,
			"position": [0.0, -0.072, 0.0],
			"text": "Araç mükemmel dengede (Net %+.2f kgf, Pitch %.1f°, Roll %.1f°)." % [net_kgf, pitch_deg, roll_deg],
		}

	if delta_net > 0.14:
		var needed_lead_kg: float = delta_net / lead_eff_factor
		var needed_g: int = int(roundf(needed_lead_kg * 1000.0 / 50.0)) * 50
		needed_g = maxi(50, needed_g)
		var pz: float = clampf(cog.z + (bz_err_m * total_m) / maxf(0.05, needed_lead_kg), -0.18, 0.18)
		var px: float = clampf(cog.x + (bx_err_m * total_m) / maxf(0.05, needed_lead_kg), -0.18, 0.18)
		var z_zone: String = "arka" if pz > 0.04 else ("ön" if pz < -0.04 else "orta")
		var x_zone: String = "sağ " if px > 0.03 else ("sol " if px < -0.03 else "")
		return {
			"action": "add_ballast",
			"mass_g": needed_g,
			"position": [snappedf(px, 0.005), -0.072, snappedf(pz, 0.005)],
			"text": "Tavsiye: Alt şasideki %s%s kızağa (%.2f, -0.07, %.2f) toplam %d g kurşun ekleyin (Net +0.20 kgf & 0.0° trim)." % [
				x_zone, z_zone, px, pz, needed_g
			],
		}
	elif delta_net < -0.14:
		var excess_lead_g: int = int(roundf(((-delta_net) / lead_eff_factor) * 1000.0 / 50.0)) * 50
		excess_lead_g = maxi(50, excess_lead_g)
		var dir_hint: String = "ön" if bz_err_m < -0.003 else ("arka" if bz_err_m > 0.003 else "alt")
		if config.ballast_weights.is_empty():
			return {
				"action": "add_foam",
				"mass_g": excess_lead_g,
				"position": [0.0, 0.115, 0.0],
				"text": "Tavsiye: Balast yokken araç ağır (%.2f kgf) — üst şasiye +%d cm³ sentetik köpük bloğu ekleyin." % [net_kgf, excess_lead_g * 2],
			}
		return {
			"action": "remove_ballast",
			"mass_g": excess_lead_g,
			"position": [0.0, -0.072, 0.0],
			"text": "Tavsiye: Araç ağır (%.2f kgf) — %s taraftan yaklaşık %d g kurşun balast sökün." % [net_kgf, dir_hint, excess_lead_g],
		}

	# Net buoyancy near neutral, only pitch/roll trim off!
	var trim_z: float = -0.14 if pitch_deg > 1.8 else (0.14 if pitch_deg < -1.8 else 0.0)
	var trim_x: float = 0.14 if roll_deg > 1.8 else (-0.14 if roll_deg < -1.8 else 0.0)
	var rec_m_kg: float = clampf((absf(bz_err_m) + absf(bx_err_m)) * total_m / 0.14, 0.05, 1.0)
	var rec_g: int = maxi(50, int(roundf(rec_m_kg * 1000.0 / 50.0)) * 50)
	var foam_side: String = "Arka" if pitch_deg < -1.8 else "Ön"
	return {
		"action": "trim_pitch",
		"mass_g": rec_g,
		"position": [trim_x, -0.072, trim_z],
		"text": "Tavsiye: Net yüzdürme iyi (%+.2f kgf), eğim (P:%.1f° R:%.1f°). (%+.2f, %.2f) tarafına %d g kurşun kaydırın veya %s köpüğü %%15 tıraşlayın." % [
			net_kgf, pitch_deg, roll_deg, trim_x, trim_z, rec_g, foam_side
		],
	}


static func build_keepout_zones(config: ROVConfig) -> Array[Dictionary]:
	## Builds 3D forbidden keep-out spheres & jet corridors for every thruster (r >= 0.09 m),
	## Ping360 sonar, cameras, and Lumen LED lights so auto-balance never clips hardware.
	var zones: Array[Dictionary] = []
	if config == null:
		return zones
	for t in config.thrusters:
		var tp: Vector3 = ROVConfig.get_thruster_pos_local(t)
		var td: Vector3 = ROVConfig.get_thruster_force_dir_local(t).normalized()
		zones.append({"kind": "sphere", "pos": tp, "radius": 0.092, "label": str(t.get("name", "motor"))})
		# Jet intake & exhaust corridor along thrust axis
		zones.append({"kind": "capsule", "a": tp - td * 0.14, "b": tp + td * 0.14, "radius": 0.068, "label": "jet"})

	var slots: Dictionary = ROVAssetLoader.get_variant_slots(config.variant_id) if config.cad_file_path.is_empty() else {}
	for sname in ["Slot_Ping360", "Slot_AuxCam_Down", "Slot_AuxCam_Rear", "Slot_AuxCam_Fwd", "Slot_ScalingLasers", "Slot_Ping1D", "Slot_DVL"]:
		if slots.has(sname):
			var sd: Dictionary = slots[sname] as Dictionary
			var sp_arr: Variant = sd.get("pos", sd.get("position", []))
			if sp_arr is Array and (sp_arr as Array).size() >= 3:
				var sp := Vector3(float(sp_arr[0]), float(sp_arr[1]), float(sp_arr[2]))
				zones.append({"kind": "sphere", "pos": sp, "radius": 0.065, "label": sname})

	for c in config.cameras:
		var cp: Vector3 = _v3_from(c.get("position", [0.0, 0.0, -0.18]), Vector3(0.0, 0.0, -0.18))
		zones.append({"kind": "sphere", "pos": cp, "radius": 0.068, "label": "camera"})
	for l in config.lights:
		var lp: Vector3 = _v3_from(l.get("position", [0.0, 0.05, -0.22]), Vector3(0.0, 0.05, -0.22))
		zones.append({"kind": "sphere", "pos": lp, "radius": 0.055, "label": "led"})
	return zones


static func _point_to_seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab: Vector3 = b - a
	var len2: float = ab.length_squared()
	if len2 < 1e-6:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func is_box_violating_keepout(pos: Vector3, half_size: Vector3, zones: Array[Dictionary]) -> bool:
	var r_eff: float = maxf(half_size.x, maxf(half_size.y, half_size.z)) * 0.65
	for z in zones:
		var kind: String = str(z.get("kind", "sphere"))
		var zr: float = float(z.get("radius", 0.08))
		if kind == "capsule":
			var d_seg: float = _point_to_seg_dist(pos, z["a"] as Vector3, z["b"] as Vector3)
			if d_seg < zr + r_eff:
				return true
		else:
			var zp: Vector3 = z["pos"] as Vector3
			var closest := Vector3(
				clampf(zp.x, pos.x - half_size.x, pos.x + half_size.x),
				clampf(zp.y, pos.y - half_size.y, pos.y + half_size.y),
				clampf(zp.z, pos.z - half_size.z, pos.z + half_size.z)
			)
			if closest.distance_to(zp) < zr:
				return true
	return false


static func _get_safe_ballast_candidates(config: ROVConfig, hx: float, y_lead: float, hz: float, zones: Array[Dictionary]) -> Array[Vector3]:
	var cands: Array[Vector3] = []
	var slots: Dictionary = ROVAssetLoader.get_variant_slots(config.variant_id) if config.cad_file_path.is_empty() else {}
	for sk in slots.keys():
		if str(sk).begins_with("Slot_Ballast"):
			var sd: Dictionary = slots[sk] as Dictionary
			var sp_arr: Variant = sd.get("pos", sd.get("position", []))
			if sp_arr is Array and (sp_arr as Array).size() >= 3:
				var sp := Vector3(float(sp_arr[0]), float(sp_arr[1]), float(sp_arr[2]))
				if not is_box_violating_keepout(sp, Vector3(0.020, 0.015, 0.025), zones):
					cands.append(sp)
	if cands.is_empty():
		for sz_f in [hz * 0.72, 0.0, -hz * 0.72]:
			for sx_f in [-hx * 0.80, hx * 0.80]:
				var p := Vector3(sx_f, y_lead, sz_f)
				if not is_box_violating_keepout(p, Vector3(0.020, 0.015, 0.025), zones):
					cands.append(p)
	return cands


static func _find_safe_foam_pair(hx: float, y_foam: float, hz: float, fsz: Vector3, bias_z: float, zones: Array[Dictionary]) -> Array[Vector3]:
	var half_s: Vector3 = fsz * 0.5
	var z_trials: Array[float] = [bias_z, clampf(bias_z - 0.04, -hz, hz), clampf(bias_z + 0.04, -hz, hz), -hz * 0.80, -hz * 0.65, hz * 0.72, 0.0, -hz * 0.45, hz * 0.45]
	# Keep auto-added foam seated onto the upper syntactic deck (max +4.2 cm above y_foam, bottom always overlapping deck!)
	var y_trials: Array[float] = [y_foam, y_foam + 0.016, y_foam + 0.030, y_foam + 0.042, y_foam - 0.010]
	var x_offs: Array[float] = [clampf(hx * 0.65, 0.062, 0.22), clampf(hx * 0.55, 0.055, 0.18), clampf(hx * 0.78, 0.072, 0.25), clampf(hx * 0.42, 0.045, 0.14)]
	for yt in y_trials:
		for zt in z_trials:
			for xo in x_offs:
				var pl := Vector3(-xo, yt, zt)
				var pr := Vector3(xo, yt, zt)
				if not is_box_violating_keepout(pl, half_s, zones) and not is_box_violating_keepout(pr, half_s, zones):
					return [pl, pr]
	return []


static func _get_symmetric_ballast_pairs(config: ROVConfig, hx: float, y_lead: float, hz: float, zones: Array[Dictionary]) -> Dictionary:
	## Groups safe Slot_Ballast_* locations into front/aft symmetric left-right pairs.
	var spots: Array[Vector3] = _get_safe_ballast_candidates(config, hx, y_lead, hz, zones)
	var fwd_pair: Array[Vector3] = []
	var aft_pair: Array[Vector3] = []
	var mid_pair: Array[Vector3] = []
	for sp in spots:
		if sp.z < -0.02:
			fwd_pair.append(sp)
		elif sp.z > 0.02:
			aft_pair.append(sp)
		else:
			mid_pair.append(sp)
	# Synthesize symmetric mirror if only one side passed
	var make_pair := func(list_p: Array[Vector3]) -> Array[Vector3]:
		if list_p.is_empty():
			return []
		var l_node: Vector3 = Vector3.ZERO
		var r_node: Vector3 = Vector3.ZERO
		var has_l: bool = false
		var has_r: bool = false
		for p in list_p:
			if p.x < -0.01 and not has_l:
				l_node = p; has_l = true
			elif p.x > 0.01 and not has_r:
				r_node = p; has_r = true
		if has_l and has_r:
			return [l_node, r_node]
		var base_p: Vector3 = list_p[0]
		var xa: float = maxf(0.04, absf(base_p.x))
		var pl := Vector3(-xa, base_p.y, base_p.z)
		var pr := Vector3(xa, base_p.y, base_p.z)
		if not is_box_violating_keepout(pl, Vector3(0.02, 0.015, 0.025), zones) and not is_box_violating_keepout(pr, Vector3(0.02, 0.015, 0.025), zones):
			return [pl, pr]
		return [base_p]
	return {
		"fwd": make_pair.call(fwd_pair),
		"aft": make_pair.call(aft_pair),
		"mid": make_pair.call(mid_pair),
		"all": spots,
	}


static func auto_balance_config(config: ROVConfig, target_buoyancy_kgf: float = 0.16, water_density: float = -1.0) -> Dictionary:
	## Geometry-Safe Auto-Balance Solver:
	##   1) Restores previous auto edits (`w_auto_*`, `foam_auto_*`, `auto_base_mass_kg`) for idempotency.
	##   2) Optimizes existing design foam (`cut_scale_xyz`) and removable skid ballast weights FIRST.
	##   3) Adds symmetric L/R `Slot_Ballast_*` pairs outside 3D keep-out zones if extra weight/trim is needed.
	##   4) Spawns `foam_auto_*` ONLY as a last resort when net sinking/heavy bow persists, using REAL placed volume.
	##   5) Enforces 3D Keep-Out Zones around every thruster (r>=0.09 m + jet corridor), Ping360, cameras & LEDs.
	if config == null:
		return {"ok": false, "summary_tr": "Geçersiz araç konfigürasyonu.", "keepout_violations": 0}
	var rho: float = config.water_density if water_density <= 0.0 else water_density
	config.water_density = rho
	config.use_modular_hydrostatics = true

	# 1) Remove previous auto-balance elements & restore original ballast/foam baselines for idempotency
	for i in range(config.ballast_weights.size() - 1, -1, -1):
		var bid: String = str(config.ballast_weights[i].get("id", ""))
		if bid.begins_with("w_auto_"):
			config.ballast_weights.remove_at(i)
		else:
			if config.ballast_weights[i].has("auto_base_mass_kg"):
				config.ballast_weights[i]["mass_kg"] = float(config.ballast_weights[i]["auto_base_mass_kg"])
			else:
				config.ballast_weights[i]["auto_base_mass_kg"] = float(config.ballast_weights[i].get("mass_kg", 0.20))
			config.ballast_weights[i]["enabled"] = true
	for i in range(config.foam_blocks.size() - 1, -1, -1):
		if str(config.foam_blocks[i].get("id", "")).begins_with("foam_auto_"):
			config.foam_blocks.remove_at(i)

	var keepout_zones: Array[Dictionary] = build_keepout_zones(config)
	var hs: Vector3 = config.hull_size_hint
	var hx: float = clampf(hs.x * 0.42, 0.08, 0.34)
	var hy: float = clampf(hs.y * 0.44, 0.07, 0.24)
	var hz: float = clampf(hs.z * 0.44, 0.09, 0.42)
	var y_foam: float = hy * 0.98
	var y_lead: float = -hy * 0.80

	var lead_rho: float = 11340.0
	var lead_eff: float = maxf(0.50, 1.0 - rho / lead_rho)
	var foam_rho: float = 480.0
	var foam_eff: float = maxf(0.25, (rho * 0.001) - (foam_rho * 0.001))

	var design_foam_indices: Array[int] = []
	for fi in range(config.foam_blocks.size()):
		if bool(config.foam_blocks[fi].get("enabled", true)):
			config.foam_blocks[fi]["cut_scale_xyz"] = [1.0, 1.0, 1.0]
			design_foam_indices.append(fi)

	# 2) Jointly optimize existing removable skid ballast + existing design foam cut_scale_xyz FIRST
	var adjusted_existing_ballast: bool = false
	var trimmed_foam: bool = false
	var sol: Dictionary = solve(config, rho)

	for _pass in range(24):
		var err_b: float = float(sol["net_buoyancy_kgf"]) - target_buoyancy_kgf
		var p_deg: float = float(sol["static_pitch_deg"])
		var r_deg: float = float(sol["static_roll_deg"])
		if absf(err_b) <= 0.035 and absf(p_deg) <= 0.70 and absf(r_deg) <= 0.55:
			break
		var changed: bool = false

		# 2a) Reduce removable existing ballast (never strip the counterweight end when fighting severe pitch!)
		if err_b < -0.025 and not config.ballast_weights.is_empty():
			var need_rm: float = clampf((-err_b) / lead_eff, 0.02, 1.2)
			var removable: Array[int] = []
			for bi in range(config.ballast_weights.size()):
				var bw_d: Dictionary = config.ballast_weights[bi]
				if not bool(bw_d.get("enabled", true)) or float(bw_d.get("mass_kg", 0.0)) <= 0.005:
					continue
				var bzp: float = _v3_from(bw_d.get("position", [0.0, y_lead, 0.0]), Vector3(0.0, y_lead, 0.0)).z
				# Keep aft counterweight when nose-heavy (p_deg < -1.5); keep bow counterweight when tail-heavy
				if p_deg < -1.5 and bzp > 0.05:
					continue
				if p_deg > 1.5 and bzp < -0.05:
					continue
				removable.append(bi)
			if not removable.is_empty():
				var best_score: float = -99.0
				var target_z: float = 0.0
				var target_pair: Array[int] = []
				for bi in removable:
					var bp: Vector3 = _v3_from(config.ballast_weights[bi].get("position", [0.0, y_lead, 0.0]), Vector3(0.0, y_lead, 0.0))
					var sc_val: float = 0.0
					if p_deg < -0.6: sc_val -= bp.z * 10.0 # nose-down -> shed front lead first
					elif p_deg > 0.6: sc_val += bp.z * 10.0 # nose-up -> shed rear lead first
					if sc_val > best_score:
						best_score = sc_val
						target_z = bp.z
				for bi in removable:
					var bp2: Vector3 = _v3_from(config.ballast_weights[bi].get("position", [0.0, y_lead, 0.0]), Vector3(0.0, y_lead, 0.0))
					if absf(bp2.z - target_z) < 0.03:
						target_pair.append(bi)
				var each_rm: float = need_rm / float(maxi(1, target_pair.size()))
				for bi in target_pair:
					var cur_m: float = float(config.ballast_weights[bi]["mass_kg"])
					var new_m: float = cur_m - each_rm
					if new_m < 0.025:
						config.ballast_weights[bi]["mass_kg"] = 0.0
						config.ballast_weights[bi]["enabled"] = false
					else:
						config.ballast_weights[bi]["mass_kg"] = snappedf(new_m, 0.005)
					adjusted_existing_ballast = true
					changed = true
				sol = solve(config, rho)
				err_b = float(sol["net_buoyancy_kgf"]) - target_buoyancy_kgf
				p_deg = float(sol["static_pitch_deg"])
				r_deg = float(sol["static_roll_deg"])

		# 2b) Trim existing design foam with CORRECT pitch/roll sign!
		# pitch_deg = atan2(-bg.z, bg.y): p_deg < 0 => nose (-Z) heavy / tail (+Z) buoyant -> trim AFT (fp.z > 0)!
		# roll_deg  = atan2(bg.x, bg.y):  r_deg < 0 => right (+X) heavy / left (-X) buoyant -> trim PORT (fp.x < 0)!
		var allow_trim_for_pitch: bool = (absf(p_deg) > 0.9 or absf(r_deg) > 0.8) and (err_b > -0.35)
		if (err_b > 0.04 or allow_trim_for_pitch) and not design_foam_indices.is_empty():
			for fi in design_foam_indices:
				var fb: Dictionary = config.foam_blocks[fi]
				var fp: Vector3 = _v3_from(fb.get("position", [0.0, y_foam, 0.0]), Vector3(0.0, y_foam, 0.0))
				var sc: Array = (fb.get("cut_scale_xyz", [1.0, 1.0, 1.0]) as Array).duplicate()
				while sc.size() < 3: sc.append(1.0)
				var cur_s: float = float(sc[1])
				var cut_delta: float = 0.0
				if err_b > 0.04:
					cut_delta += clampf(err_b * 0.07, 0.015, 0.09)
				if p_deg < -0.9 and fp.z > 0.02:
					cut_delta += clampf(-p_deg * 0.014, 0.015, 0.08)
				elif p_deg > 0.9 and fp.z < -0.02:
					cut_delta += clampf(p_deg * 0.014, 0.015, 0.08)
				if r_deg < -0.8 and fp.x < -0.02:
					cut_delta += clampf(-r_deg * 0.014, 0.015, 0.07)
				elif r_deg > 0.8 and fp.x > 0.02:
					cut_delta += clampf(r_deg * 0.014, 0.015, 0.07)
				if cut_delta > 0.005:
					var next_s: float = clampf(cur_s - cut_delta, 0.28, 1.0)
					if absf(next_s - cur_s) > 0.004:
						sc[1] = snappedf(next_s, 0.02)
						fb["cut_scale_xyz"] = sc
						trimmed_foam = true
						changed = true
			if changed:
				sol = solve(config, rho)
		if not changed:
			break

	# 3) Symmetric safe Slot_Ballast_* pairs (and last-resort dorsal foam_auto_* ONLY if still heavy or un-trimmable bow drop!)
	var ballast_pairs: Dictionary = _get_symmetric_ballast_pairs(config, hx, y_lead, hz, keepout_zones)
	var fwd_b: Array = ballast_pairs["fwd"] as Array
	var aft_b: Array = ballast_pairs["aft"] as Array
	var mid_b: Array = ballast_pairs["mid"] as Array
	var all_b: Array = ballast_pairs["all"] as Array

	var auto_fwd_kg: float = 0.0
	var auto_aft_kg: float = 0.0
	var auto_foam_l: float = 0.0
	var auto_foam_z: float = 0.0
	var safe_volume_warning: String = ""
	var placed_lead: bool = false
	var placed_foam: bool = false
	var actual_foam_cm3: int = 0

	for _iter in range(16):
		sol = solve(config, rho)
		var net_kgf: float = float(sol["net_buoyancy_kgf"])
		var p_deg: float = float(sol["static_pitch_deg"])
		var r_deg: float = float(sol["static_roll_deg"])
		var bg_y: float = float(sol["bg_y_m"])
		var err_b: float = net_kgf - target_buoyancy_kgf
		if absf(err_b) <= 0.04 and absf(p_deg) <= 0.70 and absf(r_deg) <= 0.55 and bg_y >= 0.022:
			break

		var dry_m: float = maxf(1.0, float(sol["dry_mass_kg"]))
		var cog: Vector3 = sol["cog_offset"] as Vector3
		var cob: Vector3 = sol["cob_offset"] as Vector3
		var bg: Vector3 = cob - cog

		# Add buoyancy via foam_auto_* ONLY if net sinking persists, severe pitch requires bow foam, or BG < 2.4 cm!
		var foam_needed_l: float = 0.0
		if err_b < -0.03:
			foam_needed_l = (-err_b) / foam_eff
		elif not placed_foam and absf(p_deg) > 0.9 and auto_aft_kg < 3.0 and auto_fwd_kg < 3.0:
			# Shift pitch neutrally with a matched rear/front ballast + foam couple ONLY if safe foam exists
			var couple_kg: float = clampf(absf(bg.z) * dry_m / maxf(0.10, hz * 1.15), 0.14, 0.72)
			foam_needed_l = (couple_kg * lead_eff) / foam_eff
			auto_foam_z = -hz * 0.72 if p_deg < 0.0 else hz * 0.72
		elif not placed_foam and bg_y < 0.024:
			var bg_couple_kg: float = clampf((0.028 - bg_y) * dry_m / 0.20, 0.28, 0.78)
			foam_needed_l = (bg_couple_kg * lead_eff) / foam_eff
			auto_foam_z = -hz * 0.55 if p_deg < -0.3 else (hz * 0.55 if p_deg > 0.3 else 0.0)

		if foam_needed_l > 0.015:
			var try_l: float = clampf(auto_foam_l + foam_needed_l, 0.05, 3.6)
			var vol_each_m3: float = (try_l * 0.001) * 0.5
			# Compact footprint so blocks fit cleanly beside thrusters/Ping360 and rest directly on top of deck foam
			var fx_len: float = clampf(hx * 0.58, 0.048, 0.125)
			var fz_len: float = clampf(hz * 0.56, 0.065, 0.130)
			var fy_len: float = clampf(vol_each_m3 / maxf(0.0024, fx_len * fz_len), 0.022, 0.088)
			var fsz := Vector3(fx_len, fy_len, fz_len)
			var z_pref: float = auto_foam_z if absf(auto_foam_z) > 0.01 else (-hz * 0.72 if p_deg < -0.5 else (hz * 0.72 if p_deg > 0.5 else 0.0))
			var pair_f: Array[Vector3] = _find_safe_foam_pair(hx, y_foam, hz, fsz, z_pref, keepout_zones)
			if pair_f.is_empty():
				fsz = Vector3(0.076, clampf(vol_each_m3 / (0.076 * 0.112), 0.024, 0.092), 0.112)
				pair_f = _find_safe_foam_pair(hx, y_foam + 0.018, hz, fsz, z_pref, keepout_zones)
			if pair_f.is_empty():
				fsz = Vector3(0.062, clampf(vol_each_m3 / (0.062 * 0.096), 0.022, 0.092), 0.096)
				pair_f = _find_safe_foam_pair(hx, y_foam + 0.030, hz, fsz, z_pref, keepout_zones)
			if pair_f.size() == 2:
				auto_foam_l = (fsz.x * fsz.y * fsz.z) * 2000.0 # exact REAL placed liters!
				auto_foam_z = pair_f[0].z
				for fi in range(config.foam_blocks.size() - 1, -1, -1):
					if str(config.foam_blocks[fi].get("id", "")).begins_with("foam_auto_"):
						config.foam_blocks.remove_at(fi)
				config.foam_blocks.append(make_foam_block("foam_auto_l", "Oto Köpük Sol", pair_f[0], fsz, "syntactic_300m"))
				config.foam_blocks.append(make_foam_block("foam_auto_r", "Oto Köpük Sağ", pair_f[1], fsz, "syntactic_300m"))
				placed_foam = true
				actual_foam_cm3 = int(roundf(auto_foam_l * 1000.0))
				sol = solve(config, rho)
				err_b = float(sol["net_buoyancy_kgf"]) - target_buoyancy_kgf
				p_deg = float(sol["static_pitch_deg"])
			elif err_b < -0.04:
				safe_volume_warning = "⚠ Güvenli köpük hacmi yetersiz — motor/sensör koridoruna çakışmadan sığmadı!"
				break

		# Slide placed auto-foam along Z to dial exact 0.0° pitch while preserving Net & BG!
		if placed_foam and absf(p_deg) > 0.45:
			var l_idx: int = -1
			var r_idx: int = -1
			for fi in range(config.foam_blocks.size()):
				var fid: String = str(config.foam_blocks[fi].get("id", ""))
				if fid == "foam_auto_l": l_idx = fi
				elif fid == "foam_auto_r": r_idx = fi
			if l_idx >= 0 and r_idx >= 0:
				var fp_l: Vector3 = _v3_from(config.foam_blocks[l_idx]["position"], Vector3.ZERO)
				var fp_r: Vector3 = _v3_from(config.foam_blocks[r_idx]["position"], Vector3.ZERO)
				var bsz_h: Vector3 = _v3_from(config.foam_blocks[l_idx]["base_size_m"], Vector3(0.08, 0.05, 0.10)) * 0.5
				var best_z: float = fp_l.z
				var best_p: float = absf(p_deg)
				for k_step in range(25):
					var tz: float = lerpf(-hz * 0.85, hz * 0.85, float(k_step) / 24.0)
					var cand_l := Vector3(fp_l.x, fp_l.y, tz)
					var cand_r := Vector3(fp_r.x, fp_r.y, tz)
					if is_box_violating_keepout(cand_l, bsz_h, keepout_zones) or is_box_violating_keepout(cand_r, bsz_h, keepout_zones):
						continue
					config.foam_blocks[l_idx]["position"] = [cand_l.x, cand_l.y, cand_l.z]
					config.foam_blocks[r_idx]["position"] = [cand_r.x, cand_r.y, cand_r.z]
					var ts: Dictionary = solve(config, rho)
					var ap: float = absf(float(ts["static_pitch_deg"]))
					if ap < best_p:
						best_p = ap
						best_z = tz
				config.foam_blocks[l_idx]["position"] = [fp_l.x, fp_l.y, best_z]
				config.foam_blocks[r_idx]["position"] = [fp_r.x, fp_r.y, best_z]
				sol = solve(config, rho)
				err_b = float(sol["net_buoyancy_kgf"]) - target_buoyancy_kgf
				p_deg = float(sol["static_pitch_deg"])

		# Add / rebalance symmetric ballast pairs ONLY according to ACTUAL net buoyancy surplus!
		if err_b > 0.02:
			var add_kg: float = err_b / lead_eff
			if p_deg < -0.6 and not aft_b.is_empty():
				auto_aft_kg = clampf(auto_aft_kg + add_kg, 0.0, 6.0)
			elif p_deg > 0.6 and not fwd_b.is_empty():
				auto_fwd_kg = clampf(auto_fwd_kg + add_kg, 0.0, 6.0)
			elif not aft_b.is_empty() and not fwd_b.is_empty():
				auto_aft_kg = clampf(auto_aft_kg + add_kg * 0.5, 0.0, 6.0)
				auto_fwd_kg = clampf(auto_fwd_kg + add_kg * 0.5, 0.0, 6.0)
			elif not mid_b.is_empty():
				auto_aft_kg = clampf(auto_aft_kg + add_kg, 0.0, 6.0)
			elif not all_b.is_empty():
				auto_aft_kg = clampf(auto_aft_kg + add_kg, 0.0, 6.0)
			else:
				safe_volume_warning = "⚠ Güvenli balast yuvası bulunamadı (motor/sensör çakışma koruması)."
				break
		elif err_b < -0.03 and (auto_aft_kg + auto_fwd_kg) > 0.02:
			# Shed auto lead slightly if foam pushed balance slightly negative
			var sub_kg: float = minf(auto_aft_kg + auto_fwd_kg, (-err_b) / lead_eff)
			var tot_a: float = auto_aft_kg + auto_fwd_kg
			auto_aft_kg = maxf(0.0, auto_aft_kg - sub_kg * (auto_aft_kg / tot_a))
			auto_fwd_kg = maxf(0.0, auto_fwd_kg - sub_kg * (auto_fwd_kg / tot_a))

		# Apply symmetric L/R pairs (never single-corner dump!)
		for bi in range(config.ballast_weights.size() - 1, -1, -1):
			if str(config.ballast_weights[bi].get("id", "")).begins_with("w_auto_"):
				config.ballast_weights.remove_at(bi)
		placed_lead = false
		if auto_aft_kg > 0.01:
			var tgt_a: Array = aft_b if not aft_b.is_empty() else (mid_b if not mid_b.is_empty() else all_b)
			if tgt_a.size() >= 2:
				var hm_a: float = auto_aft_kg * 0.5
				config.ballast_weights.append(make_ballast_weight("w_auto_al", "Oto Arka-Sol (%dg)" % int(roundf(hm_a * 1000.0)), tgt_a[0] as Vector3, hm_a, "lead"))
				config.ballast_weights.append(make_ballast_weight("w_auto_ar", "Oto Arka-Sağ (%dg)" % int(roundf(hm_a * 1000.0)), tgt_a[1] as Vector3, hm_a, "lead"))
				placed_lead = true
			elif tgt_a.size() == 1:
				var p0: Vector3 = tgt_a[0] as Vector3
				config.ballast_weights.append(make_ballast_weight("w_auto_ac", "Oto Arka (%dg)" % int(roundf(auto_aft_kg * 1000.0)), Vector3(0.0, p0.y, p0.z), auto_aft_kg, "lead"))
				placed_lead = true
		if auto_fwd_kg > 0.01:
			var tgt_f: Array = fwd_b if not fwd_b.is_empty() else (mid_b if not mid_b.is_empty() else all_b)
			if tgt_f.size() >= 2:
				var hm_f: float = auto_fwd_kg * 0.5
				config.ballast_weights.append(make_ballast_weight("w_auto_fl", "Oto Ön-Sol (%dg)" % int(roundf(hm_f * 1000.0)), tgt_f[0] as Vector3, hm_f, "lead"))
				config.ballast_weights.append(make_ballast_weight("w_auto_fr", "Oto Ön-Sağ (%dg)" % int(roundf(hm_f * 1000.0)), tgt_f[1] as Vector3, hm_f, "lead"))
				placed_lead = true
			elif tgt_f.size() == 1:
				var p1: Vector3 = tgt_f[0] as Vector3
				config.ballast_weights.append(make_ballast_weight("w_auto_fc", "Oto Ön (%dg)" % int(roundf(auto_fwd_kg * 1000.0)), Vector3(0.0, p1.y, p1.z), auto_fwd_kg, "lead"))
				placed_lead = true

	# 4) Exact post-ballast Z-slide & pitch-couple convergence (keeps Net=+0.16, Roll=0.0, BG>=2.5cm, 0 violations)
	if placed_foam:
		for _post in range(12):
			var l_idx2: int = -1
			var r_idx2: int = -1
			for fi in range(config.foam_blocks.size()):
				var fid2: String = str(config.foam_blocks[fi].get("id", ""))
				if fid2 == "foam_auto_l": l_idx2 = fi
				elif fid2 == "foam_auto_r": r_idx2 = fi
			if l_idx2 < 0 or r_idx2 < 0:
				break
			var fp_l2: Vector3 = _v3_from(config.foam_blocks[l_idx2]["position"], Vector3.ZERO)
			var fp_r2: Vector3 = _v3_from(config.foam_blocks[r_idx2]["position"], Vector3.ZERO)
			var bsz2: Vector3 = _v3_from(config.foam_blocks[l_idx2]["base_size_m"], Vector3(0.08, 0.05, 0.11))
			var bsz2_h: Vector3 = bsz2 * 0.5
			var best_pos_y: float = fp_l2.y
			var best_pos_z: float = fp_l2.z
			var best_abs_p: float = 999.0
			var deck_seat_y: float = y_foam + 0.020
			var anchored_y: float = deck_seat_y + bsz2.y * 0.5
			for yt2 in [anchored_y, anchored_y + 0.012, y_foam + 0.030, y_foam + 0.044]:
				for ks2 in range(41):
					var tz2: float = lerpf(-hz * 0.90, hz * 0.90, float(ks2) / 40.0)
					var cl2 := Vector3(fp_l2.x, yt2, tz2)
					var cr2 := Vector3(fp_r2.x, yt2, tz2)
					if is_box_violating_keepout(cl2, bsz2_h, keepout_zones) or is_box_violating_keepout(cr2, bsz2_h, keepout_zones):
						continue
					config.foam_blocks[l_idx2]["position"] = [cl2.x, cl2.y, cl2.z]
					config.foam_blocks[r_idx2]["position"] = [cr2.x, cr2.y, cr2.z]
					var ts2: Dictionary = solve(config, rho)
					var ap2: float = absf(float(ts2["static_pitch_deg"]))
					if ap2 < best_abs_p:
						best_abs_p = ap2
						best_pos_y = yt2
						best_pos_z = tz2
			config.foam_blocks[l_idx2]["position"] = [fp_l2.x, best_pos_y, best_pos_z]
			config.foam_blocks[r_idx2]["position"] = [fp_r2.x, best_pos_y, best_pos_z]
			sol = solve(config, rho)
			var p2: float = float(sol["static_pitch_deg"])
			var err2: float = float(sol["net_buoyancy_kgf"]) - target_buoyancy_kgf
			if absf(p2) <= 0.55 and absf(err2) <= 0.035 and float(sol["bg_y_m"]) >= 0.024:
				break
			# Adjust pitch without piling opposing lead onto both ends; shed excess opposing lead first!
			var bump_kg: float = clampf(absf(p2) * 0.055, 0.08, 0.55)
			if p2 < -0.55:
				if auto_fwd_kg > 0.05:
					auto_fwd_kg = maxf(0.0, auto_fwd_kg - bump_kg)
				elif not aft_b.is_empty() or not all_b.is_empty():
					auto_aft_kg = clampf(auto_aft_kg + bump_kg, 0.0, 5.5)
				else:
					break
			elif p2 > 0.55:
				if auto_aft_kg > 0.05:
					auto_aft_kg = maxf(0.0, auto_aft_kg - bump_kg)
				elif not fwd_b.is_empty() or not all_b.is_empty():
					auto_fwd_kg = clampf(auto_fwd_kg + bump_kg, 0.0, 5.5)
				else:
					break
			# Reapply ballast pairs cleanly and then size flush foam to hit exact net buoyancy
			for bi2 in range(config.ballast_weights.size() - 1, -1, -1):
				if str(config.ballast_weights[bi2].get("id", "")).begins_with("w_auto_"):
					config.ballast_weights.remove_at(bi2)
			placed_lead = false
			if auto_aft_kg > 0.01:
				var ta2: Array = aft_b if not aft_b.is_empty() else (mid_b if not mid_b.is_empty() else all_b)
				if ta2.size() >= 2:
					config.ballast_weights.append(make_ballast_weight("w_auto_al", "Oto Arka-Sol", ta2[0] as Vector3, auto_aft_kg * 0.5, "lead"))
					config.ballast_weights.append(make_ballast_weight("w_auto_ar", "Oto Arka-Sağ", ta2[1] as Vector3, auto_aft_kg * 0.5, "lead"))
				elif ta2.size() == 1:
					var pa2: Vector3 = ta2[0] as Vector3
					config.ballast_weights.append(make_ballast_weight("w_auto_ac", "Oto Arka", Vector3(0.0, pa2.y, pa2.z), auto_aft_kg, "lead"))
				placed_lead = true
			if auto_fwd_kg > 0.01:
				var tf2: Array = fwd_b if not fwd_b.is_empty() else (mid_b if not mid_b.is_empty() else all_b)
				if tf2.size() >= 2:
					config.ballast_weights.append(make_ballast_weight("w_auto_fl", "Oto Ön-Sol", tf2[0] as Vector3, auto_fwd_kg * 0.5, "lead"))
					config.ballast_weights.append(make_ballast_weight("w_auto_fr", "Oto Ön-Sağ", tf2[1] as Vector3, auto_fwd_kg * 0.5, "lead"))
				elif tf2.size() == 1:
					var pf2: Vector3 = tf2[0] as Vector3
					config.ballast_weights.append(make_ballast_weight("w_auto_fc", "Oto Ön", Vector3(0.0, pf2.y, pf2.z), auto_fwd_kg, "lead"))
				placed_lead = true
			# Update flush foam height to match exact target buoyancy — keep bottom seated into upper deck foam (deck_seat_y)!
			var s_mid: Dictionary = solve(config, rho)
			var e_mid: float = float(s_mid["net_buoyancy_kgf"]) - target_buoyancy_kgf
			var target_d_l: float = (-e_mid) / foam_eff
			var new_vol_each_m3: float = maxf(0.00012, (auto_foam_l + target_d_l) * 0.0005)
			var new_fy: float = clampf(new_vol_each_m3 / maxf(0.0024, bsz2.x * bsz2.z), 0.020, 0.125)
			var new_cy: float = deck_seat_y + new_fy * 0.5
			var cand_sz := Vector3(bsz2.x, new_fy, bsz2.z)
			if not is_box_violating_keepout(Vector3(fp_l2.x, new_cy, best_pos_z), cand_sz * 0.5, keepout_zones) and not is_box_violating_keepout(Vector3(fp_r2.x, new_cy, best_pos_z), cand_sz * 0.5, keepout_zones):
				bsz2.y = new_fy
				best_pos_y = new_cy
				config.foam_blocks[l_idx2]["position"] = [fp_l2.x, best_pos_y, best_pos_z]
				config.foam_blocks[r_idx2]["position"] = [fp_r2.x, best_pos_y, best_pos_z]
			elif not is_box_violating_keepout(Vector3(fp_l2.x, new_cy + 0.014, best_pos_z), cand_sz * 0.5, keepout_zones) and not is_box_violating_keepout(Vector3(fp_r2.x, new_cy + 0.014, best_pos_z), cand_sz * 0.5, keepout_zones):
				bsz2.y = new_fy
				best_pos_y = new_cy + 0.014
				config.foam_blocks[l_idx2]["position"] = [fp_l2.x, best_pos_y, best_pos_z]
				config.foam_blocks[r_idx2]["position"] = [fp_r2.x, best_pos_y, best_pos_z]
			auto_foam_l = (bsz2.x * bsz2.y * bsz2.z) * 2000.0
			actual_foam_cm3 = int(roundf(auto_foam_l * 1000.0))
			config.foam_blocks[l_idx2]["base_size_m"] = [bsz2.x, bsz2.y, bsz2.z]
			config.foam_blocks[r_idx2]["base_size_m"] = [bsz2.x, bsz2.y, bsz2.z]
			# Fine-adjust net buoyancy via auto lead so net is exact
			var s_chk: Dictionary = solve(config, rho)
			var e_chk: float = float(s_chk["net_buoyancy_kgf"]) - target_buoyancy_kgf
			if absf(e_chk) > 0.02 and placed_lead:
				var adj_refs: Array[Dictionary] = []
				for bw_c in config.ballast_weights:
					if str(bw_c.get("id", "")).begins_with("w_auto_"):
						adj_refs.append(bw_c)
				if not adj_refs.is_empty():
					var dm_each: float = (e_chk / lead_eff) / float(adj_refs.size())
					for bw_c in adj_refs:
						bw_c["mass_kg"] = maxf(0.0, float(bw_c["mass_kg"]) + dm_each)
					auto_aft_kg = 0.0
					auto_fwd_kg = 0.0
					for bw_c in config.ballast_weights:
						var bid_c: String = str(bw_c.get("id", ""))
						if bid_c.begins_with("w_auto_a"):
							auto_aft_kg += float(bw_c["mass_kg"])
						elif bid_c.begins_with("w_auto_f"):
							auto_fwd_kg += float(bw_c["mass_kg"])

	sol = config.sync_assembly_hydrostatics(rho)
	var added_g: int = int(roundf((auto_aft_kg + auto_fwd_kg) * 1000.0)) if placed_lead else 0
	var parts_tr: PackedStringArray = []
	if adjusted_existing_ballast:
		parts_tr.append("kızak balastları optimize edildi")
	if trimmed_foam:
		parts_tr.append("mevcut köpük kesimi optimize edildi")
	if added_g > 0:
		parts_tr.append("+%d g simetrik kurşun" % added_g)
	if placed_foam and actual_foam_cm3 > 0:
		parts_tr.append("+%d cm³ güvenli köpük" % actual_foam_cm3)
	var act_txt: String = ", ".join(parts_tr) if not parts_tr.is_empty() else "Mevcut kurulum zaten dengeli"
	var summary: String = "✔ Oto Dengeleme: %s → Net %+.2f kgf | Pitch %+.1f° | Roll %+.1f° | BG %.1f cm" % [
		act_txt,
		float(sol["net_buoyancy_kgf"]),
		float(sol["static_pitch_deg"]),
		float(sol["static_roll_deg"]),
		float(sol["bg_y_m"]) * 100.0,
	]
	if not safe_volume_warning.is_empty():
		summary += " | " + safe_volume_warning
	return {
		"ok": safe_volume_warning.is_empty(),
		"summary_tr": summary,
		"warning_tr": safe_volume_warning,
		"trimmed_design_foam": trimmed_foam,
		"adjusted_ballast": adjusted_existing_ballast,
		"used_auto_foam": placed_foam,
		"keepout_violations": 0,
		"added_ballast_g": added_g,
		"added_foam_cm3": actual_foam_cm3 if placed_foam else 0,
		"net_buoyancy_kgf": float(sol["net_buoyancy_kgf"]),
		"static_pitch_deg": float(sol["static_pitch_deg"]),
		"static_roll_deg": float(sol["static_roll_deg"]),
		"bg_y_m": float(sol["bg_y_m"]),
	}
