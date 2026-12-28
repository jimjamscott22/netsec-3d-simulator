class_name L2Endpoint
extends RefCounted
## A non-switch port reached by L2 flooding, and the tag the frame arrived with.

var port: String
## 0 = untagged.
var tag: int
## The switches crossed to get here, in order.
var trail: Array[L2Hop]


func _init(p_port: String, p_tag: int, p_trail: Array[L2Hop] = []) -> void:
	port = p_port
	tag = p_tag
	trail = p_trail
