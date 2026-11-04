class_name PlayerAnimationTree extends AnimationTree

## 玩家身上的预输入组件，recovery 期间按下的键从这里查询。
var _input_buffer: InputBuffer
## 本帧开始时的顶层节点（Normal / DrawSword / Battle / SheathSword）。
var _root_node_at_frame_start: StringName = &"Normal"
## 本帧开始时 Battle 子图节点；不在战斗子图时为空。
var _battle_node_at_frame_start: StringName = &""


func _ready() -> void:
	var player := get_parent() as Player
	if player:
		# 子节点 _ready 早于父节点 @onready，不能直接读 player.input_buffer。
		_input_buffer = player.get_node_or_null("InputBuffer") as InputBuffer


func _physics_process(_delta: float) -> void:
	var top: AnimationNodeStateMachinePlayback = get("parameters/StateMachine/playback")
	if top:
		_root_node_at_frame_start = top.get_current_node()
	_battle_node_at_frame_start = &""
	if _root_node_at_frame_start == &"Battle":
		var battle_playback: AnimationNodeStateMachinePlayback = get("parameters/StateMachine/Battle/playback")
		if battle_playback:
			_battle_node_at_frame_start = battle_playback.get_current_node()


## 供 AnimationTree transition 表达式调用的输入查询方法。
func get_move_direction() -> Vector2:
	var move_action = PlayerActionType.get_action(PlayerActionType.ActionType.MOVE)
	return move_action.value_axis_2d


## 顶层：Limbo 在战斗态时，动画树从 Normal 切到 DrawSword，播完再进 Battle。
func is_battle() -> bool:
	var player := get_parent() as Player
	return player != null and player.is_battle_mode()


## 顶层：Limbo 在探索态时，动画树从 Battle 切到收剑，播完再回 Normal。
func is_normal() -> bool:
	return not is_battle()


## 本帧已经停在任意攻击子状态机时，四套攻击查询都返回 false，避免同帧回环。
func _attack_query_blocked() -> bool:
	if _root_node_at_frame_start != &"Battle":
		return true
	return _battle_node_at_frame_start in [
		&"AttackMachine",
		&"AttackRMachine",
		&"AttackDownMachine",
		&"AttackUpMachine",
	]


## 只查询不消费。action 本帧按下，或缓冲里还留着，都算要进攻击。
func _query_attack(action_type: PlayerActionType.ActionType) -> bool:
	if _attack_query_blocked():
		return false
	var action := PlayerActionType.get_action(action_type)
	if action != null and action.is_triggered():
		return true
	return _input_buffer != null and _input_buffer.has_buffered(action_type)


## 从左至右。只给 Battle 子图的过渡表达式用。
func is_attacking() -> bool:
	return _query_attack(PlayerActionType.ActionType.ATTACK_L)


## 从右至左。
func is_attack_r() -> bool:
	return _query_attack(PlayerActionType.ActionType.ATTACK_R)


## 从上至下。
func is_attack_down() -> bool:
	return _query_attack(PlayerActionType.ActionType.ATTACK_DOWN)


## 从下至上。
func is_attack_up() -> bool:
	return _query_attack(PlayerActionType.ActionType.ATTACK_UP)
