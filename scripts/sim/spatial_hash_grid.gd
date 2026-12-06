class_name SpatialHashGrid
extends RefCounted
## High-throughput dual-resolution flat-array 2D spatial hash for thousand-soldier battles.
## - Fine 2.0m grid (_cells_all) for tight O(1) separation queries (2x2 bbox + neighbor cap).
## - Tactical 3.5m per-team grids (_cells_t0, _cells_t1) for fast enemy search & projectile hits.
## Zero per-tick Array allocations, zero Dictionary/Vector2i hashing, skips dead/exited soldiers.

const SEP_CELL_SIZE: float = 2.0
const INV_SEP_CELL_SIZE: float = 1.0 / SEP_CELL_SIZE
const SEP_GRID_ORIGIN: float = -84.0
const SEP_GRID_DIM: int = 84 # 84 * 2.0m = 168m covering [-84, +84]
const SEP_GRID_TOTAL: int = SEP_GRID_DIM * SEP_GRID_DIM
const MAX_SEP_CHECKS: int = 16
const MAX_SEP_PUSHES: int = 10

const CELL_SIZE: float = 3.5
const INV_CELL_SIZE: float = 1.0 / CELL_SIZE
const GRID_ORIGIN: float = -84.0
const GRID_DIM: int = 48 # 48 * 3.5m = 168m covering [-84, +84]
const GRID_TOTAL: int = GRID_DIM * GRID_DIM

var _cells_all: Array[Array] = []
var _cells_t0: Array[Array] = []
var _cells_t1: Array[Array] = []
var _used_all: Array[int] = []
var _used_t0: Array[int] = []
var _used_t1: Array[int] = []


func _init() -> void:
	_cells_all.resize(SEP_GRID_TOTAL)
	for i in range(SEP_GRID_TOTAL):
		_cells_all[i] = []
	_cells_t0.resize(GRID_TOTAL)
	_cells_t1.resize(GRID_TOTAL)
	for i in range(GRID_TOTAL):
		_cells_t0[i] = []
		_cells_t1[i] = []


func clear() -> void:
	for idx in _used_all:
		_cells_all[idx].clear()
	_used_all.clear()
	for idx in _used_t0:
		_cells_t0[idx].clear()
	_used_t0.clear()
	for idx in _used_t1:
		_cells_t1[idx].clear()
	_used_t1.clear()


func rebuild(soldiers: Array[SoldierSim]) -> void:
	clear()
	for s in soldiers:
		if not s.alive or s.exited_map:
			continue
		var px: float = s.pos.x
		var pz: float = s.pos.y
		# Fine 2.0m separation grid
		var sgx: int = clampi(int(maxf(0.0, (px - SEP_GRID_ORIGIN) * INV_SEP_CELL_SIZE)), 0, SEP_GRID_DIM - 1)
		var sgz: int = clampi(int(maxf(0.0, (pz - SEP_GRID_ORIGIN) * INV_SEP_CELL_SIZE)), 0, SEP_GRID_DIM - 1)
		var sidx: int = sgz * SEP_GRID_DIM + sgx
		var b_all: Array = _cells_all[sidx]
		if b_all.is_empty():
			_used_all.append(sidx)
		b_all.append(s)

		# Coarse 3.5m per-team tactical grid
		var gx: int = clampi(int(maxf(0.0, (px - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
		var gz: int = clampi(int(maxf(0.0, (pz - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
		var idx: int = gz * GRID_DIM + gx
		if s.team == 0:
			var b0: Array = _cells_t0[idx]
			if b0.is_empty():
				_used_t0.append(idx)
			b0.append(s)
		else:
			var b1: Array = _cells_t1[idx]
			if b1.is_empty():
				_used_t1.append(idx)
			b1.append(s)


func query_into(pos: Vector2, radius: float, out_buf: Array[SoldierSim], team_filter: int = -1) -> int:
	## Zero-allocation query into a caller-owned buffer. team_filter: -1 = all, 0 or 1 = specific team.
	out_buf.clear()
	var r2: float = radius * radius
	var px: float = pos.x
	var pz: float = pos.y
	if team_filter == 0 or team_filter == 1:
		var x0: int = clampi(int(floor((px - radius - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
		var x1: int = clampi(int(floor((px + radius - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
		var z0: int = clampi(int(floor((pz - radius - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
		var z1: int = clampi(int(floor((pz + radius - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
		var cells: Array[Array] = _cells_t0 if team_filter == 0 else _cells_t1
		for cz in range(z0, z1 + 1):
			var row: int = cz * GRID_DIM
			for cx in range(x0, x1 + 1):
				var bucket: Array = cells[row + cx]
				if bucket.is_empty():
					continue
				for o: SoldierSim in bucket:
					if not o.alive or o.exited_map:
						continue
					var dx: float = px - o.pos.x
					var dz: float = pz - o.pos.y
					if dx * dx + dz * dz <= r2:
						out_buf.append(o)
		return out_buf.size()

	var sx0: int = clampi(int(floor((px - radius - SEP_GRID_ORIGIN) * INV_SEP_CELL_SIZE)), 0, SEP_GRID_DIM - 1)
	var sx1: int = clampi(int(floor((px + radius - SEP_GRID_ORIGIN) * INV_SEP_CELL_SIZE)), 0, SEP_GRID_DIM - 1)
	var sz0: int = clampi(int(floor((pz - radius - SEP_GRID_ORIGIN) * INV_SEP_CELL_SIZE)), 0, SEP_GRID_DIM - 1)
	var sz1: int = clampi(int(floor((pz + radius - SEP_GRID_ORIGIN) * INV_SEP_CELL_SIZE)), 0, SEP_GRID_DIM - 1)
	for cz in range(sz0, sz1 + 1):
		var row: int = cz * SEP_GRID_DIM
		for cx in range(sx0, sx1 + 1):
			var bucket: Array = _cells_all[row + cx]
			if bucket.is_empty():
				continue
			for o: SoldierSim in bucket:
				if not o.alive or o.exited_map:
					continue
				var dx: float = px - o.pos.x
				var dz: float = pz - o.pos.y
				if dx * dx + dz * dz <= r2:
					out_buf.append(o)
	return out_buf.size()


func compute_separation(s: SoldierSim) -> Vector2:
	var push_x: float = 0.0
	var push_z: float = 0.0
	var sx: float = s.pos.x
	var sz: float = s.pos.y
	var r_self: float = s.cached_radius
	var max_reach: float = r_self + 0.72
	var x0: int = clampi(int(maxf(0.0, (sx - max_reach - SEP_GRID_ORIGIN) * INV_SEP_CELL_SIZE)), 0, SEP_GRID_DIM - 1)
	var x1: int = clampi(int(maxf(0.0, (sx + max_reach - SEP_GRID_ORIGIN) * INV_SEP_CELL_SIZE)), 0, SEP_GRID_DIM - 1)
	var z0: int = clampi(int(maxf(0.0, (sz - max_reach - SEP_GRID_ORIGIN) * INV_SEP_CELL_SIZE)), 0, SEP_GRID_DIM - 1)
	var z1: int = clampi(int(maxf(0.0, (sz + max_reach - SEP_GRID_ORIGIN) * INV_SEP_CELL_SIZE)), 0, SEP_GRID_DIM - 1)
	var self_id: int = s.id
	var self_team: int = s.team
	var checks: int = 0
	var pushes: int = 0

	# Visit own cell first so immediate overlapping neighbors are always resolved before cap
	var ogx: int = clampi(int(maxf(0.0, (sx - SEP_GRID_ORIGIN) * INV_SEP_CELL_SIZE)), 0, SEP_GRID_DIM - 1)
	var ogz: int = clampi(int(maxf(0.0, (sz - SEP_GRID_ORIGIN) * INV_SEP_CELL_SIZE)), 0, SEP_GRID_DIM - 1)
	var own_idx: int = ogz * SEP_GRID_DIM + ogx
	var own_bucket: Array = _cells_all[own_idx]
	var own_n: int = own_bucket.size()
	if own_n > 1:
		var start_i: int = posmod(self_id, own_n) if own_n > MAX_SEP_CHECKS else 0
		for step in range(own_n):
			var o: SoldierSim = own_bucket[(start_i + step) % own_n] as SoldierSim
			if o.id == self_id or not o.alive:
				continue
			checks += 1
			var dx: float = sx - o.pos.x
			var dz: float = sz - o.pos.y
			var min_d: float = r_self + o.cached_radius
			var dist2: float = dx * dx + dz * dz
			if dist2 < min_d * min_d:
				var push_mag: float = 3.2 if o.team == self_team else 2.2
				if dist2 < 0.0001:
					var h: int = (mini(self_id, o.id) * 37 + maxi(self_id, o.id) * 17) & 255
					var ang: float = float(h) * (TAU / 256.0)
					var dir_sign: float = 1.0 if self_id > o.id else -1.0
					push_x += cos(ang) * dir_sign * push_mag
					push_z += sin(ang) * dir_sign * push_mag
				else:
					var dist: float = sqrt(dist2)
					var scale: float = ((min_d - dist) / min_d) * push_mag / dist
					push_x += dx * scale
					push_z += dz * scale
				pushes += 1
				if pushes >= MAX_SEP_PUSHES:
					return Vector2(push_x, push_z)
			if checks >= MAX_SEP_CHECKS:
				return Vector2(push_x, push_z)
	if x0 == x1 and z0 == z1:
		return Vector2(push_x, push_z)

	for cz in range(z0, z1 + 1):
		var row: int = cz * SEP_GRID_DIM
		for cx in range(x0, x1 + 1):
			var cidx: int = row + cx
			if cidx == own_idx:
				continue
			var bucket: Array = _cells_all[cidx]
			var b_n: int = bucket.size()
			if b_n == 0:
				continue
			var start_b: int = posmod(self_id, b_n) if b_n > MAX_SEP_CHECKS else 0
			for b_step in range(b_n):
				var o: SoldierSim = bucket[(start_b + b_step) % b_n] as SoldierSim
				if o.id == self_id or not o.alive:
					continue
				checks += 1
				var dx: float = sx - o.pos.x
				var dz: float = sz - o.pos.y
				var min_d: float = r_self + o.cached_radius
				var dist2: float = dx * dx + dz * dz
				if dist2 < min_d * min_d:
					var push_mag: float = 3.2 if o.team == self_team else 2.2
					if dist2 < 0.0001:
						var h: int = (mini(self_id, o.id) * 37 + maxi(self_id, o.id) * 17) & 255
						var ang: float = float(h) * (TAU / 256.0)
						var dir_sign: float = 1.0 if self_id > o.id else -1.0
						push_x += cos(ang) * dir_sign * push_mag
						push_z += sin(ang) * dir_sign * push_mag
					else:
						var dist: float = sqrt(dist2)
						var scale: float = ((min_d - dist) / min_d) * push_mag / dist
						push_x += dx * scale
						push_z += dz * scale
					pushes += 1
					if pushes >= MAX_SEP_PUSHES:
						return Vector2(push_x, push_z)
				if checks >= MAX_SEP_CHECKS:
					return Vector2(push_x, push_z)
	return Vector2(push_x, push_z)


func find_nearest_enemy(
	pos: Vector2,
	my_team: int,
	max_radius: float,
	terrain: TerrainHeightField,
	check_siege_wall: bool,
	pursue_squad_id: int = -1
) -> SoldierSim:
	var best: SoldierSim = null
	var best_d2: float = max_radius * max_radius
	var px: float = pos.x
	var pz: float = pos.y
	var gx: int = clampi(int(maxf(0.0, (px - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var gz: int = clampi(int(maxf(0.0, (pz - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var enemy_cells: Array[Array] = _cells_t1 if my_team == 0 else _cells_t0
	var my_h: float = terrain.get_height(px, pz) if check_siege_wall else 0.0

	# Check own cell first to shrink the remaining search bbox immediately in melee clashes
	var own_idx: int = gz * GRID_DIM + gx
	var own_bucket: Array = enemy_cells[own_idx]
	if not own_bucket.is_empty():
		for o: SoldierSim in own_bucket:
			if not o.alive or o.exited_map:
				continue
			if o.routing and o.squad_id != pursue_squad_id:
				continue
			var dx: float = px - o.pos.x
			var dz: float = pz - o.pos.y
			var d2: float = dx * dx + dz * dz
			if d2 >= best_d2:
				continue
			if check_siege_wall and absf(my_h - terrain.get_height(o.pos.x, o.pos.y)) > 2.6:
				continue
			best_d2 = d2
			best = o

	var search_r: float = sqrt(best_d2) if best != null else max_radius
	var x0: int = clampi(int(maxf(0.0, (px - search_r - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var x1: int = clampi(int(maxf(0.0, (px + search_r - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var z0: int = clampi(int(maxf(0.0, (pz - search_r - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var z1: int = clampi(int(maxf(0.0, (pz + search_r - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	if x0 == x1 and z0 == z1:
		return best

	for cz in range(z0, z1 + 1):
		var row: int = cz * GRID_DIM
		for cx in range(x0, x1 + 1):
			var cidx: int = row + cx
			if cidx == own_idx:
				continue
			var bucket: Array = enemy_cells[cidx]
			if bucket.is_empty():
				continue
			for o: SoldierSim in bucket:
				if not o.alive or o.exited_map:
					continue
				if o.routing and o.squad_id != pursue_squad_id:
					continue
				var dx: float = px - o.pos.x
				var dz: float = pz - o.pos.y
				var d2: float = dx * dx + dz * dz
				if d2 >= best_d2:
					continue
				if check_siege_wall and absf(my_h - terrain.get_height(o.pos.x, o.pos.y)) > 2.6:
					continue
				best_d2 = d2
				best = o
	return best


func check_projectile_hit(p: ProjectileSim, terrain: TerrainHeightField = null) -> SoldierSim:
	var ax: float = p.prev_pos.x
	var az: float = p.prev_pos.z
	var bx: float = p.pos.x
	var bz: float = p.pos.z
	var abx: float = bx - ax
	var abz: float = bz - az
	var ab_len2: float = abx * abx + abz * abz

	var min_x: float = minf(ax, bx) - 1.0
	var max_x: float = maxf(ax, bx) + 1.0
	var min_z: float = minf(az, bz) - 1.0
	var max_z: float = maxf(az, bz) + 1.0
	var x0: int = clampi(int(floor((min_x - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var x1: int = clampi(int(floor((max_x - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var z0: int = clampi(int(floor((min_z - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var z1: int = clampi(int(floor((max_z - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var enemy_cells: Array[Array] = _cells_t1 if p.team == 0 else _cells_t0

	var best: SoldierSim = null
	var best_t: float = 2.0
	var best_d2: float = INF
	for cz in range(z0, z1 + 1):
		var row: int = cz * GRID_DIM
		for cx in range(x0, x1 + 1):
			var bucket: Array = enemy_cells[row + cx]
			if bucket.is_empty():
				continue
			for s: SoldierSim in bucket:
				if not s.alive or s.exited_map:
					continue
				var t: float = 1.0
				if ab_len2 > 0.000001:
					t = clampf(((s.pos.x - ax) * abx + (s.pos.y - az) * abz) / ab_len2, 0.0, 1.0)
				var cx_pt: float = ax + abx * t
				var cz_pt: float = az + abz * t
				var dx: float = s.pos.x - cx_pt
				var dz: float = s.pos.y - cz_pt
				var hit_r: float = 0.85 if s.mounted else 0.58
				var d2: float = dx * dx + dz * dz
				if d2 > hit_r * hit_r:
					continue
				if terrain != null:
					var hit_y: float = lerpf(p.prev_pos.y, p.pos.y, t)
					var s_ground_y: float = terrain.get_height(s.pos.x, s.pos.y)
					var h_rel: float = hit_y - s_ground_y
					if h_rel < -0.2 or h_rel > 2.45:
						continue
				if t < best_t or (is_equal_approx(t, best_t) and d2 < best_d2):
					best_t = t
					best_d2 = d2
					best = s
	return best


func find_nearby_enemies(
	pos: Vector2,
	my_team: int,
	max_radius: float,
	exclude_id: int,
	max_count: int,
	terrain: TerrainHeightField = null,
	check_siege_wall: bool = false
) -> Array[SoldierSim]:
	var out: Array[SoldierSim] = []
	if max_count <= 0:
		return out
	var max_r2: float = max_radius * max_radius
	var px: float = pos.x
	var pz: float = pos.y
	var x0: int = clampi(int(floor((px - max_radius - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var x1: int = clampi(int(floor((px + max_radius - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var z0: int = clampi(int(floor((pz - max_radius - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var z1: int = clampi(int(floor((pz + max_radius - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var enemy_cells: Array[Array] = _cells_t1 if my_team == 0 else _cells_t0
	var filter_wall: bool = check_siege_wall and terrain != null
	var my_h: float = terrain.get_height(px, pz) if filter_wall else 0.0

	for cz in range(z0, z1 + 1):
		var row: int = cz * GRID_DIM
		for cx in range(x0, x1 + 1):
			var bucket: Array = enemy_cells[row + cx]
			if bucket.is_empty():
				continue
			for o: SoldierSim in bucket:
				if o.id == exclude_id or not o.alive or o.exited_map:
					continue
				var dx: float = px - o.pos.x
				var dz: float = pz - o.pos.y
				if dx * dx + dz * dz <= max_r2:
					if filter_wall and absf(my_h - terrain.get_height(o.pos.x, o.pos.y)) > 2.6:
						continue
					out.append(o)
					if out.size() >= max_count:
						return out
	return out
