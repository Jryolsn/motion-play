extends RefCounted
## A small stand-in for the downloaded avatar: a Skeleton3D with Godot humanoid bone names and
## identity rest rotations, standing in a T-pose facing +z. Lets the stage tests run without
## tools/fetch_assets.sh.

const FINGERS := [
	# Name, bone names, knuckle offset from the hand (x outwards, z forwards).
	["Thumb", ["Metacarpal", "Proximal", "Distal"], Vector3(0.025, -0.01, 0.03)],
	["Index", ["Proximal", "Intermediate", "Distal"], Vector3(0.09, 0.0, 0.025)],
	["Middle", ["Proximal", "Intermediate", "Distal"], Vector3(0.095, 0.0, 0.0)],
	["Ring", ["Proximal", "Intermediate", "Distal"], Vector3(0.09, 0.0, -0.02)],
	["Little", ["Proximal", "Intermediate", "Distal"], Vector3(0.08, 0.0, -0.04)],
]


static func scene() -> PackedScene:
	var root := Node3D.new()
	root.name = "TestAvatar"
	var skeleton := build_skeleton()
	root.add_child(skeleton)
	skeleton.owner = root
	var packed := PackedScene.new()
	packed.pack(root)
	root.free()
	return packed


static func build_skeleton() -> Skeleton3D:
	var s := Skeleton3D.new()
	s.name = "Skeleton3D"
	var hips := _bone(s, "Hips", -1, Vector3(0, 1.0, 0))
	var spine := _bone(s, "Spine", hips, Vector3(0, 0.1, 0))
	var chest := _bone(s, "Chest", spine, Vector3(0, 0.15, 0))
	var upper := _bone(s, "UpperChest", chest, Vector3(0, 0.15, 0))
	var neck := _bone(s, "Neck", upper, Vector3(0, 0.1, 0))
	_bone(s, "Head", neck, Vector3(0, 0.1, 0))
	for side in ["Left", "Right"]:
		# The avatar's own left is +x when it faces +z.
		var x := 1.0 if side == "Left" else -1.0
		var arm := _bone(s, side + "UpperArm", upper, Vector3(0.18 * x, 0.05, 0))
		var fore := _bone(s, side + "LowerArm", arm, Vector3(0.28 * x, 0, 0))
		var hand := _bone(s, side + "Hand", fore, Vector3(0.25 * x, 0, 0))
		for finger in FINGERS:
			var parent := hand
			var offset: Vector3 = finger[2]
			for k in 3:
				var step := Vector3(offset.x * x, offset.y, offset.z) if k == 0 \
					else Vector3(0.03 * x, 0, 0)
				parent = _bone(s, side + finger[0] + finger[1][k], parent, step)
		var leg := _bone(s, side + "UpperLeg", hips, Vector3(0.1 * x, -0.05, 0))
		var shin := _bone(s, side + "LowerLeg", leg, Vector3(0, -0.42, 0))
		var foot := _bone(s, side + "Foot", shin, Vector3(0, -0.42, 0))
		_bone(s, side + "Toes", foot, Vector3(0, -0.08, 0.12))
	s.reset_bone_poses()
	return s


static func _bone(s: Skeleton3D, bone_name: String, parent: int, offset: Vector3) -> int:
	var idx := s.add_bone(bone_name)
	s.set_bone_parent(idx, parent)
	s.set_bone_rest(idx, Transform3D(Basis.IDENTITY, offset))
	return idx
