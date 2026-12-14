class_name Los
extends RefCounted
## Line-of-sight checks against the map (walls, racks, crates) and smoke clouds.
## Soldiers don't block sight. Only call from physics code (_physics_process).

static func clear(_from_soldier: Node, from: Vector3, to: Vector3, _target: Node) -> bool:
	if Effects.smoke_blocks(from, to):
		return false
	var tree := Engine.get_main_loop() as SceneTree
	var space := tree.root.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	return space.intersect_ray(query).is_empty()


## Same as clear() but ignores smoke (for grenade blasts, which go through smoke).
static func solid_clear(from: Vector3, to: Vector3) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var space := tree.root.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	return space.intersect_ray(query).is_empty()
