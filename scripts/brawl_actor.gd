extends Node3D
## A pose acompanha o mesmo estado replicado usado na colisão dos pilotos.
const MODELS := [
	preload("res://assets/fighters/buzz.glb"),
	preload("res://assets/fighters/woody.glb"),
	preload("res://assets/fighters/shrek.glb"),
	preload("res://assets/fighters/wick.glb"),
]
const BONES := ["Hip", "Head", "Arm", "Elbow", "ArmL", "ElbowL", "Thigh", "Knee", "ThighL", "KneeL", "Grip"]

var hand: Node3D
var _model: Node3D
var _rig: Skeleton3D
var _bones: Array[int] = []
var _id := 0
var _time := 0.0
var _stride := 0.0
var _age := 0.0
var _last := ""
var _alpha := 1.0
var _root: Vector3


func setup(id: int) -> void:
	if _model:
		remove_child(_model)
		_model.queue_free()
	_bones.clear()
	_last = ""
	_id = clampi(id, 0, MODELS.size()-1)
	_time = .6 * _id
	_model = MODELS[_id].instantiate()
	add_child(_model)
	_rig = _model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for bone in BONES:
		var index := _rig.find_bone(bone)
		assert(index >= 0, "Falta a junta " + bone)
		_bones.append(index)
	_root = _rig.get_bone_rest(_bones[0]).origin
	var mount := BoneAttachment3D.new()
	mount.bone_name = "Grip"
	_rig.add_child(mount)
	hand = Node3D.new()
	hand.name = "Item"
	mount.add_child(hand)
	preview(0.0)


func _joint(i: int, pitch: float, yaw := 0.0, roll := 0.0) -> void:
	var idx := _bones[i]
	var q := Quaternion.from_euler(Vector3(pitch, yaw, roll))
	_rig.set_bone_pose_rotation(idx, _rig.get_bone_pose_rotation(idx).slerp(q, _alpha))


func _height(drop: float) -> void:
	var idx := _bones[0]
	_rig.set_bone_pose_position(idx, _rig.get_bone_pose_position(idx).lerp(_root + Vector3.UP * drop, _alpha))


## O menu usa uma pose frontal, com uma saudação diferente para cada piloto.
func preview(delta := 0.0) -> void:
	_time += delta
	_alpha = 1.0
	var breathe := sin(3.3*_time)
	_model.rotation.y = PI + .27 + .12*sin(_time*1.4)
	_height(.008*breathe)
	_joint(0, .012*breathe, -.05, 0.)
	_joint(1, .037*sin(2.9*_time), -.22+.16*sin(1.5*_time), .037*breathe)
	for i in 2:
		var sign_x := 1.0 if i == 0 else -1.0
		_joint(6+2*i, .09*sign_x, -.15*sign_x, .055*sign_x)
		_joint(7+2*i, -.026)
		_joint(2+2*i, .035*breathe, 0., .09*sign_x)
		_joint(3+2*i, .17)
	match _id:
		0:
			_joint(2, .42, .67, .36)
			_joint(3, 1.25)
		1:
			_joint(2, .77, -.95, .6)
			_joint(3, 1.55 + .29*sin(7.*_time))
		2:
			for i in 2:
				_joint(2+2*i, -.27, .57 if i == 0 else -.57, .46 if i == 0 else -.46)
				_joint(3+2*i, 1.12+.034*breathe)
		3:
			_joint(6, .08, -.34, .067)
			_joint(8, -.09, .28, -.029)
			_joint(2, .14, .61, .03)
			_joint(3, 1.82+.028*breathe)
			_joint(4, .16, -.58, -.02)
			_joint(5, 1.34)


func pose(action: String, face: int, velocity: Vector2, delta: float, age := -1.0, aim := 0, item := -1) -> void:
	if not _rig:
		return
	_time += delta
	_alpha = 1.0 if _last.is_empty() or delta <= 0. else 1.0-exp(-delta*30.)
	_age = age if age >= 0. else (_age+delta if _last == action else 0.)
	_last = action
	# A pequena abertura para a câmera preserva a leitura dos dois punhos.
	_model.rotation.y = -face*1.94
	var breathe := sin(4.2*_time)
	var waist := -.04 + .022*breathe
	var twist := .25
	var neck := .0
	var drop := -.024 + .01*breathe
	var punch := .32
	var elbow := 1.72 + .04*breathe
	var back := .50
	var rear := 1.31 - .04*breathe
	var thigh := .41
	var knee := -.44
	var other := -.04
	var other_knee := -.32
	var spread := .07
	var tool := -.30
	var swinging := action == "attack" or action == "special" or action == "throw" or action == "grab"
	match action:
		"run":
			_stride = fmod(_stride+delta*clampf(4.+absf(velocity.x)*1.64,6.,20.), TAU)
			var step := cos(_stride)
			var kick := sin(_stride)
			drop = -.019+.04*absf(kick)
			waist = -.22+.025*cos(_stride*2.)
			twist = -.23*step
			thigh = .35+.77*step
			knee = -.16-.92*maxf(0.,kick)
			other = .35-.77*step
			other_knee = -.16-.92*maxf(0.,-kick)
			punch = .06-.72*step
			elbow = 1.12-.24*step
			back = .06+.72*step
			rear = 1.12+.24*step
		"jump", "fall":
			var lift := clampf(.5+.06*velocity.y, 0., 1.)
			waist = -.19+.27*lift
			twist = .41
			thigh = .70+.66*lift
			knee = -.98
			other = -.29+.17*lift
			other_knee = -.44-.56*lift
			punch = -.23+1.26*lift
			elbow = .49
			back = -.8-.28*lift
			rear = .24
			spread = .58-.48*lift
		"guard":
			drop = -.16
			waist = -.29
			thigh = .98
			knee = -1.26
			other = .44
			other_knee = -1.03
			twist = .07
			punch = .83
			back = .76
			elbow = 1.95
			rear = 2.1
		"dodge":
			var spin := smoothstep(.0,.27,_age)
			waist = -TAU*spin
			drop = -.25*sin(spin*PI)
			thigh = 1.48
			other = 1.32
			knee = -1.57
			other_knee = -1.71
			twist = 0.
			elbow = 1.
		"hit", "out":
			var stun := exp(-3.1*_age)
			waist = .32+.35*stun
			twist = -.43*stun
			neck = .33*stun
			punch = -.78
			elbow = .23
			back = -.72
			rear = .32
			spread = .54
			thigh = .46
			knee = -.91
			other_knee = -.23
	if swinging:
		var special := action == "special"
		var hammer := item == 1 and action == "attack"
		var duration := .52 if hammer else (.50 if special else .32)
		var u := clampf(_age/duration,0.,1.)
		var strike := smoothstep(.11,.31,u)*(1.-smoothstep(.53,.95,u))
		var wind := sin(PI*clampf(u/.26,0.,1.))
		twist = .16-.58*wind+.12*strike
		waist = .13*wind-.21*strike
		punch = .28-.59*wind+(1.39+.83*aim)*strike
		elbow = 1.75*(1.-strike)+.11
		back = .4+.6*wind-.84*strike
		rear = 1.37-.78*strike
		thigh += .28*strike
		knee -= .22*strike
		other -= .3*strike
		drop -= .043*strike
		if action == "grab":
			back = punch
			rear = elbow
		if action == "attack" and item in [0,1]:
			punch += 1.12*wind
			tool = .52*wind-1.27*strike+.56*aim*strike
		if special:
			match _id:
				0:
					back = 1.5*strike
					rear = .43+.12*strike
				1:
					punch += 1.84*wind
					spread += .53*wind
				2:
					waist = .25*wind-.75*strike
					punch += 2.13*wind-.83*strike
					back = punch
					rear = elbow
					drop -= .145*strike
					thigh += .72*strike
					other += .78*strike
					other_knee -= .94*strike
				3:
					waist = .39*strike
					thigh = .46+1.14*strike+.62*wind
					knee = -1.35*wind-.13
					back = -.98*strike
					punch = .54
					elbow = 1.77
			if aim==1:
				punch = .34 + 2.54*strike
				elbow = 1.55*(1.-strike)
				waist = .03
				thigh = 1.1
				knee = -1.47
	if item >= 0 and not swinging:
		punch = .45
		elbow = 1.09
		twist *= .58
	_height(drop)
	twist *= face
	_joint(0, waist, twist)
	_joint(1, neck-.58*waist if action!="dodge" else 0., -.6*twist, .03*breathe)
	_joint(2, punch, -.075, spread)
	_joint(3, elbow)
	_joint(4, back, .075, -spread)
	_joint(5, rear)
	_joint(6, thigh-waist if action!="dodge" else thigh, -.16, .086)
	_joint(7, knee)
	_joint(8, other-waist if action!="dodge" else other, .16, -.086)
	_joint(9, other_knee)
	# Compense o punho para a lâmina ficar na vertical em repouso.
	_joint(10, tool - waist - punch - elbow)
