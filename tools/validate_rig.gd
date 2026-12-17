extends SceneTree
func _initialize() -> void:
	var model := load("res://art/rig/Guerreiro-Rig-Prototipo.glb") as PackedScene
	var node := model.instantiate()
	root.add_child.call_deferred(node)
	await process_frame
	var animator := node.find_child("AnimationPlayer",true,false) as AnimationPlayer
	var skeleton := node.find_child("Skeleton3D",true,false) as Skeleton3D
	if animator == null or skeleton == null:
		push_error("No actual animator or skeleton")
		quit(1)
		return
	var clip := animator.get_animation_list()[0]
	animator.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	animator.play(clip)
	animator.advance(0.0)
	await process_frame
	var foot := skeleton.find_bone("foot.L")
	if foot < 0:
		push_error("Foot bone missing")
		quit(1)
		return
	var max_error := 0.0
	var prev := Vector3.ZERO
	for i in range(10):
		animator.seek(float(i)/30.0,true)
		animator.advance(0.0)
		await process_frame
		skeleton.force_update_all_bone_transforms()
		var p := skeleton.get_bone_global_pose(foot).origin
		if i > 0:
			max_error = maxf(max_error,absf((p.z-prev.z)+2.7/30.0))
		prev = p
		print("STANCE ",i," ",p)
	print("GODOT_RIG_VALIDATED bones=",skeleton.get_bone_count()," clip=",clip," seconds=",animator.get_animation(clip).length," contact_error=",max_error)
	quit(0 if max_error < 0.005 else 1)
