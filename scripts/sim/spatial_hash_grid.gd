class_name SpatialHashGrid
extends RefCounted
## Lightweight fixed-grid 2D spatial hash for soldier separation, melee targeting,
## and projectile collision queries inside BattleWorld.
## Uses flat pre-allocated 1D cell arrays (zero Dictionary hashing or Vector2i allocation per query)
## plus per-team cell lists so enemy searches skip friendly units completely.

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
	_cells_all.resize(GRID_TOTAL)
	_cells_t0.resize(GRID_TOTAL)
	_cells_t1.resize(GRID_TOTAL)
	for i in range(GRID_TOTAL):
		_cells_all[i] = []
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
		var gx: int = clampi(int(floor((s.pos.x - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
		var gz: int = clampi(int(floor((s.pos.y - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
		var idx: int = gz * GRID_DIM + gx
		var b_all: Array = _cells_all[idx]
		if b_all.is_empty():
			_used_all.append(idx)
		b_all.append(s)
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


func pos_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x * INV_CELL_SIZE)), int(floor(p.y * INV_CELL_SIZE)))


func compute_separation(s: SoldierSim) -> Vector2:
	var push_x: float = 0.0
	var push_z: float = 0.0
	var sx: float = s.pos.x
	var sz: float = s.pos.y
	var gx: int = clampi(int(floor((sx - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var gz: int = clampi(int(floor((sz - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var x0: int = maxi(0, gx - 1)
	var x1: int = mini(GRID_DIM - 1, gx + 1)
	var z0: int = maxi(0, gz - 1)
	var z1: int = mini(GRID_DIM - 1, gz + 1)
	var r_self: float = 0.72 if s.mounted else 0.44
	var self_id: int = s.id
	var self_team: int = s.team

	for cz in range(z0, z1 + 1):
		var row: int = cz * GRID_DIM
		for cx in range(x0, x1 + 1):
			var bucket: Array = _cells_all[row + cx]
			if bucket.is_empty():
				continue
			for o: SoldierSim in bucket:
				if o.id == self_id or not o.alive or o.exited_map:
					continue
				var dx: float = sx - o.pos.x
				var dz: float = sz - o.pos.y
				var min_d: float = r_self + (0.72 if o.mounted else 0.44)
				var dist2: float = dx * dx + dz * dz
				if dist2 < min_d * min_d:
					var dist: float = sqrt(maxf(0.0001, dist2))
					var scale: float = ((min_d - dist) / min_d) * (3.2 if o.team == self_team else 2.2) / dist
					push_x += dx * scale
					push_z += dz * scale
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
	var gx: int = clampi(int(floor((px - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var gz: int = clampi(int(floor((pz - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var cell_range: int = int(ceil(max_radius * INV_CELL_SIZE))
	var x0: int = maxi(0, gx - cell_range)
	var x1: int = mini(GRID_DIM - 1, gx + cell_range)
	var z0: int = maxi(0, gz - cell_range)
	var z1: int = mini(GRID_DIM - 1, gz + cell_range)
	var enemy_cells: Array[Array] = _cells_t1 if my_team == 0 else _cells_t0
	var my_h: float = terrain.get_height(px, pz) if check_siege_wall else 0.0

	for cz in range(z0, z1 + 1):
		var row: int = cz * GRID_DIM
		for cx in range(x0, x1 + 1):
			var bucket: Array = enemy_cells[row + cx]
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
				if check_siege_wall:
					# Prevent melee locking across a 5m vertical stone wall
					if absf(my_h - terrain.get_height(o.pos.x, o.pos.y)) > 2.6:
						continue
				best_d2 = d2
				best = o
	return best


func check_projectile_hit(p: ProjectileSim) -> SoldierSim:
	var px: float = p.pos.x
	var pz: float = p.pos.z
	var gx: int = clampi(int(floor((px - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var gz: int = clampi(int(floor((pz - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var x0: int = maxi(0, gx - 1)
	var x1: int = mini(GRID_DIM - 1, gx + 1)
	var z0: int = maxi(0, gz - 1)
	var z1: int = mini(GRID_DIM - 1, gz + 1)
	var enemy_cells: Array[Array] = _cells_t1 if p.team == 0 else _cells_t0

	for cz in range(z0, z1 + 1):
		var row: int = cz * GRID_DIM
		for cx in range(x0, x1 + 1):
			var bucket: Array = enemy_cells[row + cx]
			if bucket.is_empty():
				continue
			for s: SoldierSim in bucket:
				if not s.alive or s.exited_map:
					continue
				var dx: float = s.pos.x - px
				var dz: float = s.pos.y - pz
				var hit_r: float = 0.85 if s.mounted else 0.58
				if dx * dx + dz * dz <= hit_r * hit_r:
					return s
	return null


func find_nearby_enemies(
	pos: Vector2,
	my_team: int,
	max_radius: float,
	exclude_id: int,
	max_count: int
) -> Array[SoldierSim]:
	var out: Array[SoldierSim] = []
	if max_count <= 0:
		return out
	var max_r2: float = max_radius * max_radius
	var px: float = pos.x
	var pz: float = pos.y
	var gx: int = clampi(int(floor((px - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var gz: int = clampi(int(floor((pz - GRID_ORIGIN) * INV_CELL_SIZE)), 0, GRID_DIM - 1)
	var cell_range: int = int(ceil(max_radius * INV_CELL_SIZE))
	var x0: int = maxi(0, gx - cell_range)
	var x1: int = mini(GRID_DIM - 1, gx + cell_range)
	var z0: int = maxi(0, gz - cell_range)
	var z1: int = mini(GRID_DIM - 1, gz + cell_range)
	var enemy_cells: Array[Array] = _cells_t1 if my_team == 0 else _cells_t0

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
					out.append(o)
					if out.size() >= max_count:
						return out
	return out
