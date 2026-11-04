## 战斗模式：位移仍八向。待机和持剑跑播八向；四套攻击都播四个斜向，只有从左至右出刀光。拔剑和收剑仍只播左下/右下。
class_name PlayerBattle
extends LimboState

## 本态收剑时派发的事件名，用来切回探索。
const EVENT_DRAW_SWORD: StringName = &"draw_sword"
## 顶层动画状态机回放（Normal / Battle）。
const _TOP_PLAYBACK := "parameters/StateMachine/playback"
## 战斗子图回放（MoveMachine / 四套攻击）。
const _BATTLE_PLAYBACK := "parameters/StateMachine/Battle/playback"
const _BLEND_DRAW := "parameters/StateMachine/DrawSword/blend_position"
const _BLEND_IDLE := "parameters/StateMachine/Battle/MoveMachine/idle/blend_position"
const _BLEND_RUN := "parameters/StateMachine/Battle/MoveMachine/run/blend_position"
const _BLEND_SHEATH := "parameters/StateMachine/SheathSword/blend_position"
## 四套攻击共用朝向锁定。slash 为 true 时才在有效段出手刀光，目前只有从左至右。
## 行动枚举来自 PlayerActionType，跨脚本取值不是常量表达式，所以在 _static_init 里填。
static var _attack_specs: Dictionary = {}


static func _static_init() -> void:
	_attack_specs = {
		&"AttackMachine": {
			"action": PlayerActionType.ActionType.ATTACK_L,
			"slash": false,
			"playback": "parameters/StateMachine/Battle/AttackMachine/playback",
			"windup": "parameters/StateMachine/Battle/AttackMachine/windup/blend_position",
			"active": "parameters/StateMachine/Battle/AttackMachine/active/blend_position",
			"recovery": "parameters/StateMachine/Battle/AttackMachine/recovery/blend_position",
		},
		&"AttackRMachine": {
			"action": PlayerActionType.ActionType.ATTACK_R,
			"slash": false,
			"playback": "parameters/StateMachine/Battle/AttackRMachine/playback",
			"windup": "parameters/StateMachine/Battle/AttackRMachine/windup/blend_position",
			"active": "parameters/StateMachine/Battle/AttackRMachine/active/blend_position",
			"recovery": "parameters/StateMachine/Battle/AttackRMachine/recovery/blend_position",
		},
		&"AttackDownMachine": {
			"action": PlayerActionType.ActionType.ATTACK_DOWN,
			"slash": false,
			"playback": "parameters/StateMachine/Battle/AttackDownMachine/playback",
			"windup": "parameters/StateMachine/Battle/AttackDownMachine/windup/blend_position",
			"active": "parameters/StateMachine/Battle/AttackDownMachine/active/blend_position",
			"recovery": "parameters/StateMachine/Battle/AttackDownMachine/recovery/blend_position",
		},
		&"AttackUpMachine": {
			"action": PlayerActionType.ActionType.ATTACK_UP,
			"slash": false,
			"playback": "parameters/StateMachine/Battle/AttackUpMachine/playback",
			"windup": "parameters/StateMachine/Battle/AttackUpMachine/windup/blend_position",
			"active": "parameters/StateMachine/Battle/AttackUpMachine/active/blend_position",
			"recovery": "parameters/StateMachine/Battle/AttackUpMachine/recovery/blend_position",
		},
	}

## 上一帧战斗子图节点，用来判断刚进入哪段动作。
var _last_anim_node: StringName = &""
## 进入攻击时锁定的朝向，整段动作内不再随 WASD 每帧改。
var _locked_action_dir: Vector2 = Vector2.DOWN
## 上次左右朝向。攻击折四斜向、拔剑和收剑折左下/右下时用这个符号。
var _last_facing_x: float = -1.0
## 上次上下朝向。攻击把纯左右折进上斜或下斜时用这个符号。默认朝下，和以前只播下斜一致。
var _last_facing_y: float = 1.0
## 当前画面朝向（世界坐标）。收剑时写回 last_direction，让探索态接着这个方向。
var _displayed_facing: Vector2 = Vector2.DOWN

## 这一刀刀光用的八向，进 AttackMachine 时写死。
var _slash_dir: Direction8.Dir = Direction8.Dir.DOWN
## 这一刀的刀光是否已经挥出。
var _slash_sent: bool = false


## 初始化时登记「战斗 → 探索」，输入监听仍等进态再绑。
func _setup() -> void:
	var hsm := get_parent() as LimboHSM
	var normal_state := hsm.get_node("Normal") as LimboState
	hsm.add_transition(self, normal_state, EVENT_DRAW_SWORD)


## 切进来时不 travel，让顶层走 Normal → DrawSword → Battle。
func _enter() -> void:
	var player := agent as Player
	if player == null:
		return
	_last_anim_node = &""
	_remember_facing(player.last_direction)
	player.animation_tree.set(_BLEND_DRAW, _down_side_blend())
	_set_move_blend(player, player.last_direction)
	_bind_draw_sword()


## 离态时把当前动画朝向交给探索态，丢掉战斗里没放掉的预输入，再解开收剑监听。
func _exit() -> void:
	var player := agent as Player
	if player:
		player.last_direction = _displayed_facing
		if player.input_buffer:
			player.input_buffer.clear_all()
	_unbind_draw_sword()


func _update(_delta: float) -> void:
	var player := agent as Player
	var top: AnimationNodeStateMachinePlayback = player.animation_tree.get(_TOP_PLAYBACK)
	var top_node := top.get_current_node() if top else &"Battle"
	# 顶层还在播拔剑时原地等待，播完才进 Battle 子图。
	if top_node != &"Battle":
		_process_draw_sword(player)
		return

	var move_direction := player.animation_tree.get_move_direction()
	var battle_playback: AnimationNodeStateMachinePlayback = player.animation_tree.get(_BATTLE_PLAYBACK)
	var anim_node := battle_playback.get_current_node() if battle_playback else &"MoveMachine"

	# 只看 Battle 子图当前节点，不读探索侧。
	var machine := StringName(anim_node)
	if _attack_specs.has(machine):
		_process_attack_machine(player, move_direction, machine)
	elif machine == &"MoveMachine":
		_process_move_machine(player, move_direction)


## 顶层拔剑 oneshot：锁在开拔朝向，原地播完再进 Battle idle。
func _process_draw_sword(player: Player) -> void:
	if _last_anim_node != &"DrawSword":
		_last_anim_node = &"DrawSword"
	var direc := Direction8.to_down_diagonal(_last_facing_x)
	_displayed_facing = Direction8.to_vector(direc)
	player.animation_tree.set(_BLEND_DRAW, Direction8.to_blend_position(direc))
	player.velocity = Vector2.ZERO
	player.move_and_slide()


## 攻击朝向：有锁就朝目标，没锁用 fallback（开招时的 WASD 或上次朝向）。移动和待机不走这里。
func _battle_visual_facing(player: Player, fallback: Vector2) -> Vector2:
	var lock := player.target_lock
	if lock != null and lock.has_target():
		var aim := lock.get_aim_direction(player.global_position)
		if aim != Vector2.ZERO:
			return aim
	return fallback


## 八方向位移。待机和持剑跑都按真实朝向播。
func _process_move_machine(player: Player, move_direction: Vector2) -> void:
	if _last_anim_node != &"MoveMachine":
		_last_anim_node = &"MoveMachine"

	if move_direction != Vector2.ZERO:
		player.last_direction = move_direction

	# 锁定只影响攻击。有移动就跟移动；站住时用上次朝向。攻击结束时上次朝向已是这一刀的斜向。
	_set_move_blend(player, player.last_direction)
	player.velocity = move_direction * player.stats.move_speed * player.stats.battle_move_speed_scale
	player.move_and_slide()


## 四套攻击共用：锁朝向、速度归零。只有规格里 slash 为真的那套才出刀光。
func _process_attack_machine(player: Player, move_direction: Vector2, machine: StringName) -> void:
	var spec: Dictionary = _attack_specs[machine]
	if _last_anim_node != machine:
		player.input_buffer.consume_buffered(spec["action"])
		if spec["slash"]:
			var fallback := move_direction if move_direction != Vector2.ZERO else player.last_direction
			var aim := _battle_visual_facing(player, fallback)
			_slash_dir = Direction8.from_vector(aim)
			_slash_sent = false
		_locked_action_dir = _resolve_action_direction(player, move_direction)
		_last_anim_node = machine

	if spec["slash"]:
		var attack_playback: AnimationNodeStateMachinePlayback = player.animation_tree.get(spec["playback"])
		var phase := attack_playback.get_current_node() if attack_playback else &""
		if phase == &"active" and not _slash_sent:
			_slash_sent = true
			if player.attack_caster != null:
				player.attack_caster.slash(_slash_dir)

	_set_attack_blend(player, _locked_action_dir, spec)
	player.velocity = Vector2.ZERO
	player.move_and_slide()


## 开招朝向：有锁朝目标，没锁才用 WASD / 上次朝向，再折成四个斜向。
func _resolve_action_direction(player: Player, move_direction: Vector2) -> Vector2:
	var fallback := move_direction if move_direction != Vector2.ZERO else player.last_direction
	var facing := _battle_visual_facing(player, fallback)
	_remember_facing(facing)
	# 正上/正下没有左右时沿用上次左右；正左/正右同理沿用上次上下。
	var face_x := facing.x if facing.x != 0.0 else _last_facing_x
	var face_y := facing.y if facing.y != 0.0 else _last_facing_y
	var d8 := Direction8.to_diagonal(Direction8.from_vector(facing), face_x, face_y)
	_displayed_facing = Direction8.to_vector(d8)
	# 收招后待机沿用这一刀的斜向，直到下一次移动改写 last_direction。
	player.last_direction = _displayed_facing
	return _displayed_facing


## 记下最近一次有效的左右、上下朝向，给斜向折算用。
func _remember_facing(direction: Vector2) -> void:
	if direction.x != 0.0:
		_last_facing_x = signf(direction.x)
	if direction.y != 0.0:
		_last_facing_y = signf(direction.y)


## 待机和持剑跑都按真实八向写 blend。
func _set_move_blend(player: Player, direction: Vector2) -> void:
	_remember_facing(direction)
	var d8 := Direction8.from_vector(direction)
	var blend := Direction8.to_blend_position(d8)
	player.animation_tree.set(_BLEND_IDLE, blend)
	player.animation_tree.set(_BLEND_RUN, blend)
	_displayed_facing = Direction8.to_vector(d8)


## 拔剑和收剑共用的左右下斜向 blend。
func _down_side_blend() -> Vector2:
	return Direction8.to_blend_position(Direction8.to_down_diagonal(_last_facing_x))


## 当前这套攻击的三段写同一个四斜向。开招时已经折好，这里不再折。
func _set_attack_blend(player: Player, direction: Vector2, spec: Dictionary) -> void:
	var blend := Direction8.to_blend_position(Direction8.from_vector(direction))
	player.animation_tree.set(spec["windup"], blend)
	player.animation_tree.set(spec["active"], blend)
	player.animation_tree.set(spec["recovery"], blend)


## 战斗态按下收剑：仅 MoveMachine 可切，先写收剑朝向再回探索。
func _on_draw_sword() -> void:
	var player := agent as Player
	if player == null:
		return
	var top: AnimationNodeStateMachinePlayback = player.animation_tree.get(_TOP_PLAYBACK)
	if top == null or top.get_current_node() != &"Battle":
		return
	var battle_playback: AnimationNodeStateMachinePlayback = player.animation_tree.get(_BATTLE_PLAYBACK)
	if battle_playback == null or battle_playback.get_current_node() != &"MoveMachine":
		return
	player.animation_tree.set(_BLEND_SHEATH, _down_side_blend())
	dispatch(EVENT_DRAW_SWORD)


## 只在本态活跃时听收剑。
func _bind_draw_sword() -> void:
	var action := PlayerActionType.get_action(PlayerActionType.ActionType.DRAW_SWORD)
	if action == null:
		push_error("PlayerBattle: 未找到 DRAW_SWORD 的 GUIDE 行动资源。")
		return
	if not action.just_triggered.is_connected(_on_draw_sword):
		action.just_triggered.connect(_on_draw_sword)


## 离态后不再听收剑。
func _unbind_draw_sword() -> void:
	var action := PlayerActionType.get_action(PlayerActionType.ActionType.DRAW_SWORD)
	if action and action.just_triggered.is_connected(_on_draw_sword):
		action.just_triggered.disconnect(_on_draw_sword)
