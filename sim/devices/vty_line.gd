class_name VtyLine
extends RefCounted
## One virtual terminal line (`line vty N`). A router or switch has 16, numbered
## 0 to 15. Mutation goes through NetworkSim.

## What `transport input ssh` and `login local` switch on (task 4.2).
enum Option { TRANSPORT_SSH, LOGIN_LOCAL }

const COUNT: int = 16

var transport_ssh: bool = false
var login_local: bool = false


func get_option(option: Option) -> bool:
	return transport_ssh if option == Option.TRANSPORT_SSH else login_local


func set_option(option: Option, on: bool) -> void:
	if option == Option.TRANSPORT_SSH:
		transport_ssh = on
	else:
		login_local = on


func same_as(other: VtyLine) -> bool:
	return transport_ssh == other.transport_ssh and login_local == other.login_local
