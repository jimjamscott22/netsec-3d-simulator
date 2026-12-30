class_name Sfx
extends Node
## Short sound cues for cabling, link state, objectives, the mission's end and
## ping replies. The sounds are a few synthesized notes built in code, so there
## are no audio files to license or download. The Volume setting drives the
## Master bus they play on.
##
## It listens to `Sim` itself; `game/main.gd` passes on what only the cabling
## and terminal nodes know.

## A cue started, for tests.
signal played(cue: Cue)

enum Cue {
	PICK_UP, PLUG, UNPLUG, LINK_UP, REJECTED, OBJECTIVE, COMPLETE, FAILED, REPLY, TIMEOUT,
}

const MIX_RATE: int = 22050
const AMPLITUDE: float = 0.28
const ATTACK_SECONDS: float = 0.004
## Each cue as a list of [frequency in Hz (0 is silence), seconds] notes.
const NOTES: Dictionary[Cue, Array] = {
	Cue.PICK_UP: [[620.0, 0.045]],
	Cue.PLUG: [[1800.0, 0.02], [900.0, 0.05]],
	Cue.UNPLUG: [[900.0, 0.035], [480.0, 0.06]],
	# Silence first, so it follows the plug click instead of covering it.
	Cue.LINK_UP: [[0.0, 0.12], [880.0, 0.08], [1320.0, 0.13]],
	Cue.REJECTED: [[220.0, 0.09], [175.0, 0.15]],
	Cue.OBJECTIVE: [[660.0, 0.09], [990.0, 0.18]],
	Cue.COMPLETE: [[523.0, 0.11], [659.0, 0.11], [784.0, 0.11], [1047.0, 0.32]],
	Cue.FAILED: [[392.0, 0.18], [330.0, 0.18], [262.0, 0.36]],
	Cue.REPLY: [[1180.0, 0.055]],
	Cue.TIMEOUT: [[300.0, 0.1]],
}

var _players: Dictionary[Cue, AudioStreamPlayer] = {}


func _ready() -> void:
	for cue: Cue in NOTES:
		var player := AudioStreamPlayer.new()
		player.stream = stream_for(cue)
		add_child(player)
		_players[cue] = player
	Sim.link_changed.connect(_on_link_changed)
	Sim.interface_state_changed.connect(_on_interface_state_changed)
	Sim.objective_updated.connect(_on_objective_updated)
	Sim.mission_completed.connect(_on_mission_completed)
	Sim.mission_failed.connect(_on_mission_failed)


func play(cue: Cue) -> void:
	_players[cue].play()
	played.emit(cue)


## The cue as 16-bit mono PCM: each note fades in briefly and then dies away.
static func stream_for(cue: Cue) -> AudioStreamWAV:
	var data := PackedByteArray()
	for note: Array in NOTES[cue]:
		var frequency: float = note[0]
		var count: int = roundi(float(note[1]) * MIX_RATE)
		var start: int = data.size()
		data.resize(start + count * 2)
		for i: int in count:
			var seconds: float = float(i) / MIX_RATE
			var envelope: float = minf(seconds / ATTACK_SECONDS, 1.0) * pow(1.0 - float(i) / count, 2.0)
			var wave: float = sin(TAU * frequency * seconds) + 0.25 * sin(TAU * frequency * 2.0 * seconds)
			data.encode_s16(start + i * 2, roundi(wave * envelope * AMPLITUDE * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.data = data
	return stream


func _on_link_changed(_a: String, _b: String, connected: bool) -> void:
	play(Cue.PLUG if connected else Cue.UNPLUG)


func _on_interface_state_changed(_port: String, oper_up: bool) -> void:
	if oper_up:
		play(Cue.LINK_UP)


func _on_objective_updated(_objective_id: String, passed: bool) -> void:
	if passed:
		play(Cue.OBJECTIVE)


func _on_mission_completed(_scenario_id: String) -> void:
	_players[Cue.OBJECTIVE].stop()
	play(Cue.COMPLETE)


func _on_mission_failed(_scenario_id: String, _objective_id: String) -> void:
	play(Cue.FAILED)
