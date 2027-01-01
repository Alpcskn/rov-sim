extends Node

## Clean Scene Transition Autoload (workshop_scene.tscn <-> dive_scene.tscn):
##   - Prevents dual WorldEnvironment conflicts by cleanly replacing the active scene.
##   - Preserves Autoload singletons (GameSession, InputController, ROVAudio, MAVLinkBridge, SITLJSONBridge)
##     so QGC / Cockpit UDP MAVLink & SITL sockets stay live across every transition!

signal scene_changing(target_scene: String)

const MAIN_MENU_SCENE := "res://scenes/main_menu_scene.tscn"
const WORKSHOP_SCENE := "res://scenes/workshop_scene.tscn"
const DIVE_SCENE := "res://scenes/dive_scene.tscn"


func _silence_active_audio() -> void:
	var aud: Node = get_node_or_null("/root/ROVAudio")
	if aud != null and aud.has_method("silence_underwater_loops"):
		aud.call("silence_underwater_loops")
	var tree: SceneTree = get_tree()
	if tree != null:
		for n in tree.get_nodes_in_group("rov_audio"):
			if n != aud and n != null and n.has_method("silence_underwater_loops"):
				n.call("silence_underwater_loops")


func go_to_main_menu(from_rov: ROVVehicle = null) -> Error:
	if from_rov != null and GameSession != null:
		GameSession.save_from_rov(from_rov)
	_silence_active_audio()
	scene_changing.emit(MAIN_MENU_SCENE)
	return get_tree().change_scene_to_file(MAIN_MENU_SCENE)


func go_to_workshop(from_rov: ROVVehicle = null) -> Error:
	if from_rov != null and GameSession != null:
		GameSession.save_from_rov(from_rov)
	_silence_active_audio()
	scene_changing.emit(WORKSHOP_SCENE)
	return get_tree().change_scene_to_file(WORKSHOP_SCENE)


func go_to_dive(site_id: String = "", env_profile: int = -1, cfg: ROVConfig = null) -> Error:
	if GameSession != null:
		if cfg != null:
			GameSession.set_active_config(cfg)
		if not site_id.is_empty():
			GameSession.set_selected_site(site_id, env_profile)
		elif env_profile >= 0:
			GameSession.selected_env_profile = env_profile
	_silence_active_audio()
	scene_changing.emit(DIVE_SCENE)
	return get_tree().change_scene_to_file(DIVE_SCENE)


func get_current_scene_kind() -> String:
	var cs: Node = get_tree().current_scene
	if cs == null:
		return "none"
	var p: String = cs.scene_file_path
	if p == MAIN_MENU_SCENE:
		return "main_menu"
	if p == WORKSHOP_SCENE:
		return "workshop"
	if p == DIVE_SCENE or p == "res://scenes/main.tscn":
		return "dive"
	return "other"
