class_name VtyLine
extends RefCounted
## One virtual terminal line (`line vty N`). A router or switch has 16, numbered
## 0 to 15. Mutation goes through NetworkSim.

## What `transport input ssh`, `login local` (task 4.2) and `login` switch on.
enum Option { TRANSPORT_SSH, LOGIN_LOCAL, LOGIN }

const COUNT: int = 16

var transport_ssh: bool = false
## `login` and `login local` replace each other, as on IOS. Plain `login` checks
## the line password, which SSH can't use: it needs `login local`.
var login_local: bool = false
var login: bool = false
var password: String = ""


func get_option(option: Option) -> bool:
	match option:
		Option.TRANSPORT_SSH:
			return transport_ssh
		Option.LOGIN_LOCAL:
			return login_local
		_:
			return login


func set_option(option: Option, on: bool) -> void:
	match option:
		Option.TRANSPORT_SSH:
			transport_ssh = on
		Option.LOGIN_LOCAL:
			login_local = on
			login = login and not on
		Option.LOGIN:
			login = on
			login_local = login_local and not on


func same_as(other: VtyLine) -> bool:
	return (
		transport_ssh == other.transport_ssh and login_local == other.login_local
		and login == other.login and password == other.password
	)
