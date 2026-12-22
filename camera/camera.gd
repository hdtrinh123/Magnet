extends Camera2D

@export var player: Node2D
@export var zone_detector: Area2D
@export var default_zoom: Vector2 = Vector2(1.0, 1.0)
@export var follow_speed: float = 8.0
@export var mouse_strength: float = 0.5
@export var clamp_transition_speed: float = 6.0

var active_clamp_zones: Array[Area2D] = []
var active_cinema_zones: Array[CinemaZone] = []

var clamp_blend: float = 0.0
var last_clamp_zone: Area2D = null

## Physics frames the camera stays instant after snap(); zone overlaps need
## a couple of physics steps to update after a teleport.
const SETTLE_FRAMES := 3
var _settle_frames := 0


func _ready() -> void:
	zone_detector.area_entered.connect(_on_zone_entered)
	zone_detector.area_exited.connect(_on_zone_exited)
	
	limit_left = -10000000
	limit_right = 10000000
	limit_top = -10000000
	limit_bottom = 10000000
	
	if player:
		global_position = player.global_position


func _physics_process(_delta: float) -> void:
	if _settle_frames > 0:
		_settle_frames -= 1
		_rescan_zones()


func _process(delta: float) -> void:
	_prune_zones()
	if not player:
		return
	# Right after a respawn/level change, keep placing the camera exactly where
	# it should be instead of easing there.
	_update_camera(delta, _settle_frames > 0)


## Moves/zooms the camera toward where it should be. With `instant`, it goes
## straight there (zoom, clamp and all) with no easing.
func _update_camera(delta: float, instant: bool) -> void:

	var desired_pos: Vector2 = player.camera_anchor() if player.has_method("camera_anchor") else player.global_position
	var desired_zoom: Vector2 = default_zoom

	# 1. Apply Cinema Zone blending if inside one
	if not active_cinema_zones.is_empty():
		var zone: CinemaZone = active_cinema_zones.back()
		var weight: float = zone.get_influence_weight(player.global_position)
		var focus_pos: Vector2 = zone.focus_point.global_position if zone.focus_point else zone.global_position

		desired_pos = player.global_position.lerp(focus_pos, weight)
		desired_zoom = default_zoom.lerp(zone.target_zoom, weight)

	# 2. Smoothly ease zoom first
	zoom = desired_zoom if instant else zoom.lerp(desired_zoom, follow_speed * delta)

	# 3. Apply speed-based lookahead
	if "velocity" in player:
		desired_pos += player.velocity * mouse_strength / zoom

	# 4. Update smooth clamp boundaries and apply them
	if not active_clamp_zones.is_empty():
		var target_zone: Area2D = active_clamp_zones.back()
		if target_zone != last_clamp_zone:
			clamp_blend = 0.0
			last_clamp_zone = target_zone

		var valid_polygons := _get_unioned_clamp_polygons(target_zone, zoom)
		clamp_blend = 1.0 if instant else move_toward(clamp_blend, 1.0, clamp_transition_speed * delta)

		# Clamp desired_pos to the valid camera area
		desired_pos = _clamp_to_polygons(desired_pos, valid_polygons)
		global_position = desired_pos if instant else global_position.lerp(desired_pos, follow_speed * delta)

		# Smoothly enforce strict clamping on the actual camera position
		var strictly_clamped := _clamp_to_polygons(global_position, valid_polygons)
		global_position = global_position.lerp(strictly_clamped, clamp_blend)
	else:
		last_clamp_zone = null
		clamp_blend = 0.0
		global_position = desired_pos if instant else global_position.lerp(desired_pos, follow_speed * delta)

	if instant:
		reset_smoothing()


# Merges all shapes in the Area2D first, then shrinks the unioned boundary by the viewport half-size
func _get_unioned_clamp_polygons(zone: Area2D, target_zoom: Vector2) -> Array[PackedVector2Array]:
	var view_half: Vector2 = (get_viewport_rect().size / target_zoom) / 2.0
	var unioned_polys: Array[PackedVector2Array] = []

	for child in zone.get_children():
		if not (child is CollisionShape2D) or child.disabled or child.shape == null:
			continue

		var poly := _shape_to_global_polygon(child)
		if poly.is_empty():
			continue

		if unioned_polys.is_empty():
			unioned_polys.append(poly)
		else:
			var next_union: Array[PackedVector2Array] = []
			var merged_current := poly
			for existing in unioned_polys:
				var merge_result := Geometry2D.merge_polygons(existing, merged_current)
				if merge_result.size() == 1:
					# Successfully merged into one continuous shape
					merged_current = merge_result[0]
				else:
					# Disjoint shapes; keep existing separate and continue checking
					next_union.append(existing)
			next_union.append(merged_current)
			unioned_polys = next_union

	# Inset the merged polygons inward so the viewport edges never leave the union
	var inset_polys: Array[PackedVector2Array] = []
	for poly in unioned_polys:
		# If the view is bigger than the zone along an axis (e.g. zoomed out), only
		# shrink by what fits there: the camera then stays centered on that axis
		# but can still move along the other, instead of locking to the centroid.
		var bounds := _get_polygon_bounds(poly)
		var half := Vector2(
			minf(view_half.x, maxf(bounds.size.x * 0.5 - 0.5, 0.01)),
			minf(view_half.y, maxf(bounds.size.y * 0.5 - 0.5, 0.01)))

		# Note: offset_polygon uses a uniform scalar. For non-16:9 or stretched zooms,
		# we scale the space into "viewport-normalized" coordinates, inset uniformly, then scale back.
		var scaled_poly := PackedVector2Array()
		for pt in poly:
			scaled_poly.append(Vector2(pt.x / half.x, pt.y / half.y))

		var shrunk := Geometry2D.offset_polygon(scaled_poly, -1.0, Geometry2D.JOIN_MITER)
		
		if shrunk.is_empty():
			# Fallback if the room is smaller than the screen: lock camera to the polygon's center
			inset_polys.append(PackedVector2Array([_get_polygon_centroid(poly)]))
		else:
			for s_poly in shrunk:
				var restored_poly := PackedVector2Array()
				for pt in s_poly:
					restored_poly.append(Vector2(pt.x * half.x, pt.y * half.y))
				inset_polys.append(restored_poly)

	return inset_polys


# Converts RectangleShape2D, ConvexPolygonShape2D, or Capsule/Circle into a global PackedVector2Array
func _shape_to_global_polygon(col_shape: CollisionShape2D) -> PackedVector2Array:
	var local_pts := PackedVector2Array()
	var shape := col_shape.shape

	if shape is RectangleShape2D:
		var ext: Vector2 = shape.size * 0.5
		local_pts = PackedVector2Array([
			Vector2(-ext.x, -ext.y),
			Vector2(ext.x, -ext.y),
			Vector2(ext.x, ext.y),
			Vector2(-ext.x, ext.y)
		])
	elif shape is ConvexPolygonShape2D:
		local_pts = shape.points
	elif shape is CircleShape2D:
		var segments := 24
		for i in segments:
			var angle := (TAU / segments) * i
			local_pts.append(Vector2(cos(angle), sin(angle)) * shape.radius)

	var global_pts := PackedVector2Array()
	for pt in local_pts:
		global_pts.append(col_shape.to_global(pt))
	return global_pts


# Clamps a point inside the closest valid polygon
func _clamp_to_polygons(pos: Vector2, polygons: Array[PackedVector2Array]) -> Vector2:
	if polygons.is_empty():
		return pos

	var best_point := pos
	var shortest_dist_sq := INF

	for poly in polygons:
		if poly.size() == 1:
			# Single-point fallback for rooms smaller than viewport
			var d := pos.distance_squared_to(poly[0])
			if d < shortest_dist_sq:
				shortest_dist_sq = d
				best_point = poly[0]
			continue

		# If already inside the polygon, no clamping needed
		if Geometry2D.is_point_in_polygon(pos, poly):
			return pos

		# Otherwise, find the closest point along any edge of the polygon
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			var closest := Geometry2D.get_closest_point_to_segment(pos, a, b)
			var dist_sq := pos.distance_squared_to(closest)
			if dist_sq < shortest_dist_sq:
				shortest_dist_sq = dist_sq
				best_point = closest

	return best_point


func _get_polygon_bounds(poly: PackedVector2Array) -> Rect2:
	var r := Rect2(poly[0], Vector2.ZERO)
	for pt in poly:
		r = r.expand(pt)
	return r


func _get_polygon_centroid(poly: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for pt in poly:
		sum += pt
	return sum / max(1, poly.size())


func _on_zone_entered(area: Area2D) -> void:
	if area.is_in_group("cinema_zones"):
		if area not in active_cinema_zones:
			active_cinema_zones.append(area)
	elif area.is_in_group("clamp_zones"):
		if area not in active_clamp_zones:
			active_clamp_zones.append(area)


func _on_zone_exited(area: Area2D) -> void:
	if area.is_in_group("cinema_zones"):
		active_cinema_zones.erase(area)
	elif area.is_in_group("clamp_zones"):
		active_clamp_zones.erase(area)


## Jumps straight to where the camera belongs (used after respawning or
## changing level). Stays "instant" for a few physics frames so the new
## level's clamp/cinema zones are picked up before easing resumes.
func snap() -> void:
	_settle_frames = SETTLE_FRAMES
	_rescan_zones()
	# Place it fully now (clamped and zoomed), so the very next frame drawn
	# already shows the final view.
	_update_camera(0.0, true)


## Drops zones that were freed or removed (e.g. their level was unloaded).
func _prune_zones() -> void:
	active_clamp_zones = active_clamp_zones.filter(_zone_alive)
	active_cinema_zones = active_cinema_zones.filter(_zone_alive)
	if last_clamp_zone != null and not _zone_alive(last_clamp_zone):
		last_clamp_zone = null


func _zone_alive(zone: Area2D) -> bool:
	return is_instance_valid(zone) and zone.is_inside_tree()


## Works out which zones the player is in right now by testing shapes directly.
## The physics engine only reports overlaps a few frames after a teleport or
## a new level appearing, which made the camera slide after respawning.
func _rescan_zones() -> void:
	active_clamp_zones.clear()
	active_cinema_zones.clear()
	for detector_col in zone_detector.get_children():
		if not (detector_col is CollisionShape2D) or detector_col.disabled or detector_col.shape == null:
			continue
		for group in ["clamp_zones", "cinema_zones"]:
			for zone in get_tree().get_nodes_in_group(group):
				if zone is Area2D and _zone_alive(zone) and _overlaps(detector_col, zone):
					_on_zone_entered(zone)


func _overlaps(detector_col: CollisionShape2D, zone: Area2D) -> bool:
	for child in zone.get_children():
		if child is CollisionShape2D and not child.disabled and child.shape != null:
			if detector_col.shape.collide(detector_col.global_transform, child.shape, child.global_transform):
				return true
	return false
