class_name ProjectileSim
extends RefCounted
## Pure 3D ballistic bolt/arrow simulation state.

var id: int = 0
var pos: Vector3 = Vector3.ZERO
var prev_pos: Vector3 = Vector3.ZERO
var vel: Vector3 = Vector3.ZERO

var team: int = 0
var source_squad_id: int = -1
var source_soldier_id: int = -1

var damage: float = 20.0
var armor_pierce: float = 0.4
var shield_pen: float = 0.0
var anti_cavalry_mult: float = 1.0
var launch_y: float = 0.0
var kind: String = "bolt" # "bolt" | "arrow" | "throwing_axe" | "javelin"
var spin_rate: float = 0.0

var alive: bool = true
var stuck: bool = false
var stuck_timer: float = 0.0
var age: float = 0.0
var max_flight_time: float = 5.0
