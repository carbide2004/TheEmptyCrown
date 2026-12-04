extends RefCounted
class_name VillageLayout
## Static village obstructions and live barricades/objective; no scene dependencies.

class Barricade:
	var bounds: Rect2
	var hp: float

	var destroyed: bool:
		get: return hp <= 0.0

var name_zh: String
var objective_name_zh: String
var goal: Vector2
var radius: float
var hold_seconds: float
var decay_seconds: float
var attacker_team: int
var attack_reach: float
var damage_per_second: float
var mounted_speed_mult: float
var street_bounds: Rect2
var deployment: Dictionary
var houses: Array[Dictionary] = []
var fences: Array[Rect2] = []
var barricades: Array[Barricade] = []
var fields: Array[Rect2] = []
var trees: Array[Vector2] = []
var woods: Array[Vector2] = []
var wood_radius: float
var wood_density: float
var progress: float = 0.0
var contested: bool = false


static func for_params(params: BattleSceneParams) -> VillageLayout:
	var data: Dictionary = SiegeLayout.get_template(params.battle_template_id)
	if data.is_empty() or data["battle_mode"] != "village":
		data = SiegeLayout.get_template("village_farm")
	var layout: VillageLayout = VillageLayout.new()
	layout.name_zh = String(data["name_zh"])
	layout.attacker_team = params.village_attacker_team
	var objective: Dictionary = (data["objectives"] as Array)[0]
	layout.objective_name_zh = String(objective["name_zh"])
	layout.goal = _point(objective["pos"] as Array)
	layout.radius = float(objective["radius"])
	layout.hold_seconds = float(objective["hold_seconds"])
	layout.decay_seconds = float(objective["decay_seconds"])
	layout.deployment = data["deploy"] as Dictionary
	layout.street_bounds = _rect(data["street_bounds"] as Array)
	layout.attack_reach = float(data["barricade_attack_reach"])
	layout.damage_per_second = float(data["barricade_damage_per_second"])
	layout.mounted_speed_mult = float(data["mounted_speed_mult"])
	for house: Dictionary in data["houses"]:
		layout.houses.append({
			"kind": String(house["kind"]), "bounds": _rect(house["rect"] as Array),
			"height": float(house["height"]),
		})
	for fence: Array in data["fences"]:
		layout.fences.append(_rect(fence))
	for row: Dictionary in data["barricades"]:
		var barricade: Barricade = Barricade.new()
		barricade.bounds = _rect(row["rect"] as Array)
		barricade.hp = float(row["hp"])
		layout.barricades.append(barricade)
	for field: Array in data["fields"]:
		layout.fields.append(_rect(field))
	for tree: Array in data["trees"]:
		layout.trees.append(_point(tree))
	var woods_spec: Dictionary = data.get("woods", {}) as Dictionary
	for row: Array in woods_spec.get("centers", []) as Array:
		layout.woods.append(_point(row))
	layout.wood_radius = float(woods_spec.get("radius", 0.0))
	layout.wood_density = float(woods_spec.get("density", 0.0))
	return layout


static func _point(coords: Array) -> Vector2:
	return Vector2(float(coords[0]), float(coords[1]))


static func _rect(coords: Array) -> Rect2:
	var size: Vector2 = Vector2(float(coords[2]), float(coords[3]))
	return Rect2(_point(coords) - size * 0.5, size)


func deploy_pos(team: int, index: int) -> Vector2:
	var slots: Array = deployment["attacker" if team == attacker_team else "defender"] as Array
	return _point(slots[index % slots.size()] as Array) + Vector2(0.0, float(index / slots.size()) * (6.0 if team == attacker_team else -6.0))


func is_in_streets(pos: Vector2) -> bool:
	return street_bounds.has_point(pos)


func resolve_movement(previous: Vector2, desired: Vector2) -> Vector2:
	var pos: Vector2 = desired
	for house: Dictionary in houses:
		pos = _outside(house["bounds"] as Rect2, previous, pos)
	for fence: Rect2 in fences:
		pos = _outside(fence, previous, pos)
	for barricade: Barricade in barricades:
		if not barricade.destroyed:
			pos = _outside(barricade.bounds, previous, pos)
	return pos


func waypoint(from: Vector2, target: Vector2, can_breach: bool) -> Vector2:
	var closest: float = INF
	var detour: Vector2 = target
	for house: Dictionary in houses:
		var rect: Rect2 = (house["bounds"] as Rect2).grow(0.65)
		var hit: float = _line_hit(rect, from, target)
		if hit < closest:
			closest = hit
			detour = _around(rect.grow(-0.65), rect, from, target)
	for fence: Rect2 in fences:
		var rect: Rect2 = fence.grow(0.65)
		var hit: float = _line_hit(rect, from, target)
		if hit < closest:
			closest = hit
			detour = _around(rect.grow(-0.65), rect, from, target)
	for barricade: Barricade in barricades:
		if barricade.destroyed:
			continue
		var rect: Rect2 = barricade.bounds.grow(0.65)
		var hit: float = _line_hit(rect, from, target)
		if hit < closest:
			closest = hit
			detour = from.lerp(target, hit) if can_breach else _around(barricade.bounds, rect, from, target)
	return detour


func step(dt: float, soldiers: Array[SoldierSim]) -> int:
	var attackers: int = 0
	var defenders: int = 0
	var goal_r2: float = radius * radius
	var newly_broken: int = 0
	for soldier: SoldierSim in soldiers:
		if not soldier.alive or soldier.exited_map or soldier.routing:
			continue
		var attacking: bool = soldier.team == attacker_team
		if soldier.pos.distance_squared_to(goal) <= goal_r2:
			attackers += int(attacking)
			defenders += int(not attacking)
		if not attacking or soldier.mounted or soldier.stun_timer > 0.0:
			continue
		for barricade: Barricade in barricades:
			if barricade.destroyed or not barricade.bounds.grow(attack_reach).has_point(soldier.pos):
				continue
			barricade.hp -= damage_per_second * dt
			newly_broken += int(barricade.destroyed)
			break
	contested = attackers > 0 and defenders > 0
	if attackers > defenders:
		progress = minf(1.0, progress + dt / hold_seconds)
	elif defenders >= attackers:
		progress = maxf(0.0, progress - dt / decay_seconds)
	return newly_broken


static func _outside(rect: Rect2, from: Vector2, pos: Vector2) -> Vector2:
	if not rect.has_point(pos):
		return pos
	if from.x < rect.position.x:
		return Vector2(rect.position.x - 0.02, pos.y)
	if from.x >= rect.end.x:
		return Vector2(rect.end.x + 0.02, pos.y)
	if from.y < rect.position.y:
		return Vector2(pos.x, rect.position.y - 0.02)
	if from.y >= rect.end.y:
		return Vector2(pos.x, rect.end.y + 0.02)
	var delta: Vector2 = pos - rect.get_center()
	if absf(delta.x / rect.size.x) >= absf(delta.y / rect.size.y):
		return Vector2(rect.end.x + 0.02 if delta.x >= 0.0 else rect.position.x - 0.02, pos.y)
	return Vector2(pos.x, rect.end.y + 0.02 if delta.y >= 0.0 else rect.position.y - 0.02)


static func _line_hit(rect: Rect2, from: Vector2, target: Vector2) -> float:
	var low: float = 0.0
	var high: float = 1.0
	var delta: Vector2 = target - from
	for axis in range(2):
		if absf(delta[axis]) < 0.001:
			if from[axis] <= rect.position[axis] or from[axis] >= rect.end[axis]:
				return INF
			continue
		var a: float = (rect.position[axis] - from[axis]) / delta[axis]
		var b: float = (rect.end[axis] - from[axis]) / delta[axis]
		low = maxf(low, minf(a, b))
		high = minf(high, maxf(a, b))
		if low >= high:
			return INF
	return low


static func _around(obstacle: Rect2, rect: Rect2, from: Vector2, target: Vector2) -> Vector2:
	var best: Vector2 = target
	var min_cost: float = INF
	var corners: Array[Vector2] = [rect.position, Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.end.y), rect.end]
	for corner: Vector2 in corners:
		if from.distance_squared_to(corner) < 0.20 or _line_hit(obstacle, from, corner) < INF:
			continue
		var cost: float = from.distance_to(corner) + target.distance_to(corner)
		if cost < min_cost:
			min_cost = cost
			best = corner
	return best
