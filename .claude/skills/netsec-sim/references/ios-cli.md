# IOS-style CLI grammar

The CLI should feel like Cisco IOS to someone studying for CCNA or Network+.
It doesn't need to be a full clone, but it should be consistent. When in doubt,
match real IOS behavior for whatever the command set covers.

## Modes

```gdscript
enum CliMode { USER_EXEC, PRIV_EXEC, GLOBAL_CONFIG, INTERFACE_CONFIG, VLAN_CONFIG, LINE_CONFIG }
```

| Mode | Prompt | Entered by | Leaves to |
| --- | --- | --- | --- |
| USER_EXEC | `R1>` | session start, `disable` | — (`exit` closes session) |
| PRIV_EXEC | `R1#` | `enable` (asks for password if `enable_secret` set) | `disable` → USER_EXEC |
| GLOBAL_CONFIG | `R1(config)#` | `configure terminal` | `exit` / `end` → PRIV_EXEC |
| INTERFACE_CONFIG | `R1(config-if)#` (`R1(config-subif)#` for a subinterface) | `interface <name>` | `exit` → GLOBAL_CONFIG, `end` → PRIV_EXEC |
| VLAN_CONFIG | `S1(config-vlan)#` | `vlan <id>` (switches only) | same as above |
| LINE_CONFIG | `R1(config-line)#` | `line vty <first> <last>`, `line console 0` | same as above |

- The prompt uses the device's **current** hostname, so it updates immediately after `hostname`.
- `end` from any config mode goes to PRIV_EXEC. Ctrl+Z in the terminal UI maps to `end`.
- In a sub-mode, a GLOBAL_CONFIG command (e.g. `interface g0/2` while in
  `config-if`) switches context directly, as real IOS does. One that enters no
  sub-mode (`hostname X`, `ip route …`, `username …`) runs in GLOBAL_CONFIG and
  leaves the session there: the prompt reads `X(config)#`. This happens as soon
  as the line parses as a global command, so one that then fails also ends in
  `(config)#`. A command the sub-mode itself knows (`ip address`, `shutdown`),
  `do …`, and a line that doesn't parse keep the sub-mode. Each sub-mode has its
  own `exit` ("Exit from interface configuration mode") and `end`.
- `do <exec command>` runs a PRIV_EXEC command from any config mode.

`CliSession` (`cli/cli_session.gd`) owns this: `submit(line)`, `prompt()`,
`ctrl_z()`, `help(line)`, `complete(line)`, `history()` / `history_prev()` /
`history_next()`. It is the `ctx` passed to command handlers, which call
`enter_interface` / `enter_vlan` / `enter_line` to enter a sub-mode (from
another sub-mode this replaces it instead of nesting). `CliSession.register_core`
registers `enable`, `disable`, `configure terminal`, `exit`, `end` and the
sub-mode fallbacks.

- `enable` with an `enable_secret` set shows the `Password:` prompt
  (`is_password_prompt()` tells the UI to mask input). A wrong password
  re-prompts; the third wrong one prints `% Bad secrets` and stays in USER_EXEC.
  Passwords never enter the history. `enable` in PRIV_EXEC is a no-op.
- `exit` in USER/PRIV EXEC returns `ShellAction.CLOSE_SESSION`. `end` and
  Ctrl+Z (config modes only) go straight to PRIV_EXEC.
- History keeps the last 100 non-blank lines, skips consecutive duplicates,
  and includes lines that failed.
- The terminal keeps each device's history when its console is closed and
  hands it back with `restore_history(lines)` on reopen (the mode still starts
  over at USER_EXEC). Loading a scenario forgets every device's history.

## Token matching

- Input is split on whitespace. Matching is case-insensitive for keywords.
- **Unique-prefix abbreviation:** each keyword token matches if the user's
  token is a prefix of exactly one keyword valid at that position.
  `conf t`, `sh ip int br`, and `int g0/1` must all work.
- Argument tokens are typed: `<interface>`, `<ipv4>`, `<mask>`, `<vlan-id 1-4094>`,
  `<word>`, `<line-range>`. Validation happens at parse time.
  `<line-range>` takes two words (`line vty 0 4` → first 0, last 4, both 0-15,
  last >= first); the other types take one. Typed args live in `cli/cli_arg.gd`
  and the line splitter in `cli/cli_tokenizer.gd`.
- `no` as the first token negates the command that follows, if that command is
  registered as negatable.
- `?` lists valid next tokens with one-line help. `sh ?` and `show ip ?` both work.
- Tab completes a unique prefix; if it's ambiguous, Tab does nothing.

`CommandRegistry` (`cli/command_registry.gd`) implements this. Patterns are
strings (`"ip address <ipv4> <mask>"`); handlers are
`func(ctx, args: Array, negated: bool) -> CliResult`. Details worth knowing:

- A negatable command (`register(..., negatable = true)`) also accepts
  `no <pattern>`, and for that form its trailing arguments are optional
  (`no ip address` and `no ip address 10.0.0.1 255.255.255.0` both work).
- `set_fallback(sub_mode, global_mode)` makes the fallback mode's commands
  work in the sub-mode; `CliMatch.via_fallback` marks such a match, and
  `execute` calls the context's `leave_sub_mode()` before running it. Keywords from both modes are matched together, so `i`
  in `config-if` is ambiguous (`ip`, `interface`), as on IOS. A keyword defined
  in both (`ip address` / `ip route`) follows both branches.
- `no` and `do` are pseudo-keywords of the first word. `do` exists in config
  modes only and runs the PRIV_EXEC table.
- `execute(mode, line, ctx, prompt_width)` takes the prompt width so the `^`
  sits under the typed character. A single unknown word in USER/PRIV EXEC gets
  the `Translating "<word>"...` message instead of the `^` marker.
- `help(mode, line)` takes the text before the `?` (trailing space lists next
  tokens plus `<cr>`, no space lists completions); `complete(mode, line)` is Tab.
  `describe(mode, "show ip", "text")` sets the help line for a keyword prefix;
  the help passed to `register` is shown on the pattern's last token.

## Error output

Print these exactly, so the CLI stays consistent:

| Case | Output |
| --- | --- |
| Unknown keyword or bad argument | `% Invalid input detected at '^' marker.`, preceded by a line with `^` under the first bad character |
| Prefix matches several keywords | `% Ambiguous command:  "<input>"` |
| Missing required tokens | `% Incomplete command.` |
| Valid command, wrong mode | `% Invalid input detected at '^' marker.` (as IOS does) |
| Unknown command in USER/PRIV EXEC with one word | `Translating "<word>"... % Unknown command or computer name, or unable to find computer address` |

## Command set by milestone

Only implement what the current milestone needs. Each row needs a handler,
parse tests, state tests, and (for `show`) golden output tests.

### M1 — VLAN ping (vertical slice)

| Mode | Command | Effect |
| --- | --- | --- |
| USER_EXEC | `enable` | → PRIV_EXEC |
| PRIV_EXEC | `disable` | → USER_EXEC |
| PRIV_EXEC | `configure terminal` | → GLOBAL_CONFIG |
| PRIV_EXEC | `show running-config` | config formatter |
| USER_EXEC, PRIV_EXEC | `show ip interface brief` | table: Interface, IP-Address, OK?, Method, Status, Protocol |
| USER_EXEC, PRIV_EXEC | `show vlan brief` | switches: VLAN, Name, Status, Ports |
| PRIV_EXEC | `ping <ipv4>` | runs resolver, prints `!!!!!` or `.....` + success rate line |
| GLOBAL_CONFIG | `hostname <word>` | sets hostname |
| GLOBAL_CONFIG | `interface <interface>` | → INTERFACE_CONFIG |
| GLOBAL_CONFIG | `vlan <vlan-id>` | creates VLAN, → VLAN_CONFIG |
| VLAN_CONFIG | `name <word>` | names VLAN |
| INTERFACE_CONFIG | `[no] shutdown` | admin up/down |
| INTERFACE_CONFIG | `ip address <ipv4> <mask>` / `no ip address` | routers only |
| INTERFACE_CONFIG | `switchport mode access` / `switchport mode trunk` | switches only |
| INTERFACE_CONFIG | `switchport access vlan <vlan-id>` | switches only |
| GLOBAL_CONFIG | `interface <interface>.<sub>` | routers only: creates the subinterface if needed, → INTERFACE_CONFIG |
| INTERFACE_CONFIG | `encapsulation dot1Q <vlan-id>` | subinterfaces only: sets `dot1q_vlan` (router-on-a-stick) |

`IosCommands` (`cli/ios_commands.gd`) registers these. `IosCommands.registry_for(device)`
returns the shared command table for a router or a switch (null for hosts and
servers). Router and switch tables are separate, so a command that only exists
on the other kind (`switchport` on a router, `ip address` or `encapsulation` on
a switch) is rejected by the parser with the `^` marker under its first word, as
on IOS, and is absent from `?` help. Handlers change state only through
`NetworkSim` config calls (`set_hostname`, `set_admin_up`, `set_ip_address`,
`clear_ip_address`, `create_subinterface`, `set_dot1q_vlan`, `create_vlan`,
`set_vlan_name`, `set_switchport_mode`, `set_access_vlan`), which return a
`ConfigResult` and emit `config_changed` once per real change. A repeated
command that changes nothing emits nothing.

- A handler that finds the input unusable in context (an `interface` name the
  device doesn't have, `encapsulation` on a physical port) returns
  `CliResult.invalid_input(word_index)`; `CommandRegistry.execute` turns it into
  the `^` marker under that typed word (`no` counts as word 0).
- `interface <name>` on a router creates a missing subinterface (admin up, no
  `dot1q_vlan` yet) if its physical parent exists. On a switch, or for a port
  that doesn't exist, it is invalid input under the name.
- `vlan <id>` creates the VLAN with IOS's default name (`VLAN0010`) and
  enters VLAN_CONFIG; re-entering keeps the name. `switchport access vlan <id>`
  does not create the VLAN: the port carries nothing until the VLAN exists,
  and `show vlan brief` lists it under no VLAN (`show running-config` still
  shows the `switchport access vlan` line).
- `ip address` / `no ip address` is router-only (also on subinterfaces).
  `no ip address` takes optional trailing arguments, as on IOS.
- Not yet implemented: any other `no` form (`no vlan`, `no hostname`).

### PC shell (M1)

Hosts don't use IOS; a PC's terminal is a Windows-style shell. `NetworkSim.open_session(device_id)`
returns the right session: a `CliSession` for a router or switch, a `HostSession`
for a PC, a `ServerSession` for a server (see Server shell), and null for an
unknown id. `HostSession` and `ServerSession` extend the abstract `ShellSession`
(a `CliSession`, so the UI binds to one type and gets history, `?` and Tab), which
owns `submit`; each shell supplies its prompt and its error text.
`HostCommands.registry_for(device)` is the PC command table.

- **Prompt** `C:\>`. Commands run by their **full name only**, case-insensitive
  (`ipc` is not `ipconfig`), as in Windows; `?` and Tab still complete prefixes.
  The tokenizer accepts a double-quoted argument.
- **Typing `?`** (`question_mark_is_literal`, used by the terminal): on the PC and
  server shells `?` is an ordinary character inside an open double quote and in a
  word that already holds a `/` after its first character (a URL query such as
  `http://10.0.10.5/login.php?user=x`, or a path). Anywhere else it is a help
  request, so `cu?`, `curl ?` and `ipconfig /?` still list choices. On IOS `?`
  is always help, as on a real router.
- **Errors are Windows-style, not the IOS `^` marker:** an unknown first word is
  `'foo' is not recognized as an internal or external command,` /
  `operable program or batch file.`; a known command with unusable arguments prints
  its `Usage:` lines (`CliFormatters.host_usage`).
- `ipconfig`: adapter name, then DNS suffix (blank), `IPv4 Address`, `Subnet Mask`,
  `Default Gateway`; blank values stay blank. A NIC that is not oper-up (no cable,
  or the switch port is shut) prints `Media State . . . : Media disconnected`
  and hides its addresses.
- `ipconfig /set <ip> <mask> <gw>` (game-specific, prints `Ok.`) calls
  `NetworkSim.set_host_network`. A host whose scenario sets `locked: true`
  refuses it with `Access is denied. Network settings are managed by IT.`
  (`ConfigResult.Reason.LOCKED`). The sim enforces this, and checks it before it
  looks at the values. The gateway may be off the host's subnet (that is the
  `WRONG_SUBNET` fault). No other config call can readdress a host.
- `ipconfig /all` (M6) adds the host name, `Physical Address` (the display-only
  `NetworkSim.host_mac`), `DHCP Enabled`, and `DHCP Server` while there is a
  lease; the address reads `<ip>(Preferred)`. A disconnected NIC shows its media
  state, MAC and DHCP setting only.
- `ipconfig /release` and `/renew` (M6) call `NetworkSim.dhcp_release` and
  `dhcp_renew`, then print the adapter as `ipconfig` does. They work on a
  `locked` PC. Failures (`CliFormatters.dhcp_error`) follow a `Windows IP
  Configuration` heading: a static adapter is `The operation failed as no adapter
  is in the state permissible for` / `this operation.`; a disconnected one `No
  operation can be performed on Ethernet0 while it has its media disconnected.`;
  a renew nobody answers `An error occurred while renewing interface Ethernet0 :
  unable to contact your DHCP server. Request has timed out.` (the old lease
  stays); a release with no lease `An error occurred while releasing interface
  Ethernet0 : An address has not yet been associated with the network endpoint.`
- `ping <ip>` is Windows-style: `Pinging ... with 32 bytes of data:`, four
  `Reply from <ip>: bytes=32 time<1ms TTL=128` lines or four `Request timed out.`,
  a blank line, then `Ping statistics for <ip>:` and the packet line (plus the
  round-trip lines when it succeeded). All or nothing, and the `FailReason` is
  never shown. Time and TTL come from the routers crossed (`hops` minus the two
  end hosts): `time<1ms` / TTL 128 with none, then `time=Nms` / TTL `128-N`. The
  reply lines are lines 2 to 5, so the terminal can reveal them one at a time. A
  target that is not a dotted quad prints `Ping request could not find host X.
  Please check the name and try again.`; `ping` alone prints its usage.
- `curl <url>` (M3) calls `NetworkSim.http_request` (SPEC §7.6) and prints
  what came back (`CliFormatters.curl`): the response body, or curl's error line
  (`curl: (7) Failed to connect to <ip> port <port>: Connection refused`, and so on;
  the list is in `HttpResult`) as a failure. A URL holding spaces or quotes must be
  double-quoted (`curl "http://10.0.10.5/login.php?user=' OR '1'='1"`); unquoted,
  it splits into several words and prints the usage, sending nothing. Any option
  (`-i`) and a missing URL also print the usage.
- `ssh -l <user> <ip>` (M4, task 4.4) opens an SSH session to a router or
  switch: the password prompt, then the far end's IOS CLI until `exit` (see
  the M4 section for the messages). A target that is not a dotted quad prints
  `ssh: Could not resolve hostname <x>: No such host is known.`; any other
  form (`ssh admin@10.0.0.1`) prints the usage.
- `arp -a` (M7) lists every other address on the PC's network that answers now,
  in address order (`CliFormatters.arp_table`): `Interface: <ip> --- 0x2`, then
  `Internet Address`, `Physical Address` (dashed, upper case) and `Type`
  (`dynamic`). There is no cache. With nothing to list, or no address, it prints
  `No ARP Entries Found.`
- `help` lists the commands; `help <command>` explains one (an unknown one gets
  `This command is not supported by the help utility.  Try "x /?".`). `exit`
  returns `ShellAction.CLOSE_SESSION`.

### Server shell (M2)

A server's terminal is a Linux-style shell. `ServerCommands.registry_for(device)`
is its command table (null for any non-server), `ServerSession` the session.
It is read-only: no command changes sim state. `edit <file>` (M3) only asks the
UI to open the code editor, which saves through `NetworkSim.write_patch`.

- **Prompt** `analyst@<hostname>:/$`, following the live hostname. There is no
  working directory and no `cd`: the shell always stands at `/`, so a relative
  path means the same as an absolute one.
- Commands run by their **full name only** and may carry a double-quoted
  argument (`grep "Failed password" /var/log/auth.log`). `?` and Tab still
  complete prefixes.
- **Errors are bash-style:** an unknown first word is `bash: foo: command not
  found`; a known command with unusable arguments prints its `Usage:` lines
  (`ServerFormatters.usage`).
- **Files** (`ServerFiles`): one tree rooted at `/`, built from the device's file
  paths: its log files, then its source files (M3). A source file's lines print
  exactly as written (no timestamp), and follow saved patches. A directory exists only
  because a file is under it. Paths are normalised, so `var/log/`, `/var//log` and
  `/var/log` are the same. The validator keeps a path from being both a file and a
  directory (`scenario-schema.md`).
- `ls [path]`: lists a directory sorted, one name per line, a subdirectory
  ending in `/` (`ls` alone is `ls /`); a file prints its path as typed; a missing
  path is `ls: cannot access '<path>': No such file or directory`. Any option
  (`-l`) or a second path prints the usage.
- `cat <file>`: the file's lines, each as the player sees it (timestamp, a
  space, text). `cat: <path>: No such file or directory` and `cat: <path>: Is a
  directory` for the failures.
- `grep [-i] <pattern> <file>`: the matching lines in file order. The pattern is
  a regular expression tested against the line as shown (so it can match the
  timestamp); `-i` ignores case. No match prints nothing and is not an error. A
  bad pattern is `grep: invalid regular expression '<pattern>'`; missing files and
  directories fail as for `cat`. Any other option (`-v`) or a missing pattern or
  file prints the usage.
  `-c` prints only the number of matching lines (`0` when none, not an error);
  it combines with `-i` as `-i -c`, `-c -i`, `-ic` or `-ci`. The shell has no
  pipes, so `-c` and `wc -l` are how a player counts (found in the M2 playtest).
- `tail [-n N] <file>`: the last N lines (10 by default; `-n 0` prints nothing, a
  big N prints the file). N is digits only, else `tail: invalid number of lines:
  '<N>'`. Failures as for `cat`.
- `wc -l <file>`: `<N> <path as typed>`, as GNU wc prints it. For a source
  file `<N>` is its newline count (an empty file is 0; an unterminated last
  line does not count); for a log it is its number of lines. Failures as for
  `cat`; `wc` without `-l`, another option, or a missing or second file prints
  the usage.
- `edit <file>` (M3): a source file returns `ShellAction.OPEN_EDITOR` with
  `action_arg` `<device_id>:<normalised path>` (split it with
  `CliResult.editor_device`/`editor_path`) and no output; the terminal emits
  `editor_requested(device_id, path)`. A log is `edit: <path>: Read-only file
  (logs can't be edited)`; a directory and a missing path fail as for `cat`; an
  option or a second path prints the usage. None of these act.
- `service <name> status`: for a service in the server's `services` (M3 fills
  them; each has `id` and `port`), prints `● <id>.service`, then `Loaded`,
  `Active: active (running)` and `Listen: <port>/tcp` lines. Anything else is
  `<name>: unrecognized service`, and any other verb prints the usage.
- `help` lists the commands; `help <command>` gives the summary and usage (an
  unknown one is `bash: help: no help topics match '<x>'.`). `exit` returns
  `ShellAction.CLOSE_SESSION`.

### M4 — Remote access and routing (post-v1)

`enable secret <word>`, `username <word> secret <word>`, `ip domain-name <word>`,
`crypto key generate rsa`, `line vty 0 4`, `transport input ssh`,
`login local`, `ip route <net> <mask> <next-hop>`, `show ip route`,
`ssh -l <user> <ipv4>` (PRIV_EXEC). SSH succeeds only if the target has all
of: a hostname other than the default, a domain name, an RSA key, a local user,
vty lines with `transport input ssh` + `login local`, and L3 reachability.

Done so far (task 4.1), on routers and switches, in GLOBAL_CONFIG:

- `enable secret <word>` sets the secret `enable` asks for
  (`NetworkSim.set_enable_secret`). `no enable secret [<word>]` clears it.
  In config mode `en` is ambiguous (`end`, `enable`), as on IOS; `ena sec` works.
- `username <word> secret <word>` adds a local user, or changes an existing
  user's secret (`NetworkSim.set_user_secret`). `no username <word>` removes one
  (`NetworkSim.remove_user`); removing a missing user changes nothing.
  `username`, `username <word>`, `username <word> secret` and `no username`
  print `% Incomplete command.`
- Secrets are one word. They are stored as typed, for the sim to check, and only
  ever shown hashed (`CliFormatters.secret_hash`).

Task 4.2 adds the rest of the SSH setup, on routers and switches:

- `ip domain-name <word>` (GLOBAL_CONFIG, `NetworkSim.set_domain_name`);
  `no ip domain-name` clears it. Because switches now have an `ip` keyword, a
  switch port's `ip address` is rejected at `address`, as on a Catalyst.
- `crypto key generate rsa` (`NetworkSim.generate_rsa_key`) needs a hostname
  other than the factory one (`Router`/`Switch`) and a domain name, checked in
  that order, printing `% Please define a hostname other than Router.` or
  `% Please define a domain-name first.` On success it prints, without asking
  for a modulus:

  ```
  The name for the keys will be: R1.lab.local
  % The key modulus size is 1024 bits
  % Generating 1024 bit RSA keys, keys will be non-exportable...
  [OK]
  ```

  Running it again prints the same and keeps the key. The key never appears in
  `show running-config`.
- `line vty <first> <last>` enters LINE_CONFIG for lines 0-15
  (`context_line()` is `vty <first> <last>`). There, `transport input ssh` and
  `login local`, and their `no` forms, set those lines
  (`NetworkSim.set_vty_option`, `VtyLine.Option`). Every router and switch has
  16 vty lines.

Task 4.3 adds static routes, on routers only (a switch rejects `ip route` at
`route`):

- `ip route <network> <mask> <next-hop>` (GLOBAL_CONFIG,
  `NetworkSim.add_static_route`). A network with host bits set for its mask
  prints `%Inconsistent address and mask`; a next hop that is one of the
  router's own addresses prints `%Invalid next hop address (it's this router)`.
  Adding an existing route changes nothing; a second next hop for the same
  prefix is a second route. `ip route <network> <mask>` alone is
  `% Incomplete command.`
- `no ip route <network> <mask> [<next-hop>]` (`remove_static_route`) removes
  that route, or every route to the prefix without a next hop. Nothing to
  remove prints `%No matching route to delete`.
- `show ip route` (USER_EXEC and PRIV_EXEC, `CliFormatters.ip_route`), IOS 15 style: the
  `Codes:` block, a blank line, `Gateway of last resort is not set` (or
  `is <next-hop> to network 0.0.0.0` with a default route), a blank line, then
  the routes sorted by address and prefix length. Routes inside a classful
  network sit under `      <major>/<p> is subnetted, N subnets` (one mask:
  entries without a prefix) or `      <major>/<p> is variably subnetted, N
  subnets, M masks`; a classful route on its own, a supernet and the default
  route (`S*`) stand alone. Entries:

  ```
  S*    0.0.0.0/0 [1/0] via 10.0.0.2
        10.0.0.0/8 is variably subnetted, 2 subnets, 2 masks
  C        10.0.0.0/30 is directly connected, GigabitEthernet0/1
  L        10.0.0.1/32 is directly connected, GigabitEthernet0/1
        172.16.0.0/24 is subnetted, 1 subnets
  S        172.16.0.0 [1/0] via 10.0.0.2
                      [1/0] via 192.168.10.254
  ```

  C and L routes come only from interfaces that have an address and are up/up.
  A static route shows only when its next hop is inside one of those connected
  subnets and no connected or local (L) route has the same prefix. Every
  static route is `[1/0]`. The resolver's longest-prefix match (connected wins ties) is what
  `ping` uses; `show ip route` only displays it.

Task 4.4 adds the SSH client, `ssh -l <user> <ipv4>`, in PRIV_EXEC on routers
and switches and on the PC shell (`ssh -l <user> <ip>`; see below). There is no
protocol: `NetworkSim.ssh_check(src, ip, user)` walks the preconditions in the
order a real login meets them and returns an `SshResult` with the first one
missing (`SshResult.FailReason`): `UNREACHABLE` (the ping fails; `ping` holds
why), `NOT_SSH_SERVER` (a PC or server owns the address), `DEFAULT_HOSTNAME`,
`NO_DOMAIN_NAME`, `NO_RSA_KEY`, `NO_SSH_TRANSPORT`, `NO_LOGIN_LOCAL` (vty line
0, which the first session takes) and `UNKNOWN_USER`. `ssh_login` adds the
password check (`BAD_PASSWORD`). Neither changes state.

The terminal, like `ping`, never names the reason; it prints what a real client
would (the `ssh` objective carries the reason, see scenario-schema.md):

| Situation | IOS client | PC client (OpenSSH for Windows) |
| --- | --- | --- |
| `UNREACHABLE` | `% Connection timed out; remote host not responding` | `ssh: connect to host <ip> port 22: Connection timed out` |
| `NOT_SSH_SERVER` … `NO_SSH_TRANSPORT` | `% Connection refused by remote host` | `ssh: connect to host <ip> port 22: Connection refused` |
| otherwise: password prompt | `Password:` | `<user>@<ip>'s password:` |
| wrong password (1st, 2nd) | prompt again | `Permission denied, please try again.`, prompt again |
| 3rd wrong password, `NO_LOGIN_LOCAL`, `UNKNOWN_USER` | `% Authentication failed.` | `<user>@<ip>: Permission denied (password).` |
| `exit` at the far end's exec level | `[Connection to <ip> closed by foreign host]` | `Connection to <ip> closed.` |

A user the target lacks, or lines without `login local`, still get the password
prompt, as on a real server; all three tries then fail. The password is masked
and kept out of the history, like `enable`'s.

After a good password the terminal runs the far end's IOS CLI, nested in the
session (`CliSession.in_ssh()`): its prompt (`R2>`, user EXEC), `?`, Tab,
Ctrl+Z and history recall all belong to the far end; the commands typed there
are kept in this terminal's history. `exit` from its exec level closes the
connection and returns to the local prompt instead of closing the terminal.
Over SSH, `enable` on a device without an `enable secret` prints
`% No password set` and stays in user EXEC, as on IOS.

Console passwords (from the parking lot), on routers and switches:

- `line console 0` enters LINE_CONFIG (`context_line()` is `console 0`; there is
  no other console line). `password <word>` and `login`, and their `no` forms,
  set it (`NetworkSim.set_console_password`, `set_console_login`). `login`
  with no password set prints `% Login disabled on line 0, until 'password' is
  set`; until one is set the console asks for nothing.
- With both set, a terminal opened on the device shows `User Access
  Verification` (`CliSession.greeting()`) and `Password:` before USER_EXEC.
  The third wrong password prints `% Bad passwords` and the login starts over;
  Esc is the way out. An SSH session uses a vty line, so it isn't asked.
- On vty lines `password <word>` (`set_vty_password`) and `login`
  (`VtyLine.Option.LOGIN`) are kept and shown, but nothing logs in with them:
  there is no telnet, and SSH needs `login local`. `login` and `login local`
  replace each other; `no login` turns off either.
- `login local` and `transport input ssh` on the console line are invalid input
  here (IOS allows the first, with a `Username:` prompt).
- `show running-config` prints line passwords as typed, as IOS does without
  `service password-encryption`.

### M5 — NAT and ACLs (post-v1)

`ip nat inside` / `ip nat outside` (INTERFACE_CONFIG),
`ip nat inside source static <ipv4> <ipv4>`,
`access-list <1-99> {permit|deny} <ipv4> <wildcard>`,
`ip access-group <1-99> {in|out}`, `show ip nat translations`,
`show access-lists`.

**Standard ACLs (task 5.1, routers only; a switch rejects them at the first
word with the `^` marker).**

- `access-list <1-99> {permit|deny} any`, `... host <ipv4>`, `... <ipv4>` (a
  host) and `... <ipv4> <wildcard>` (GLOBAL_CONFIG,
  `NetworkSim.add_acl_entry`). Entries append to the list in the order typed;
  an entry the list already has changes nothing. The address is stored with
  its wildcard bits cleared (`permit 172.16.4.9 0.0.255.255` reads back as
  `172.16.0.0`). Any dotted quad is a wildcard, contiguous or not. A number
  outside 1-99 is rejected at the number, a bad address at the address;
  `access-list 10`, `access-list 10 permit` and `... host` are
  `% Incomplete command.`
- `no access-list <n>` deletes the whole list (`NetworkSim.remove_acl`). As on
  IOS, `no access-list <n> permit ...` deletes the whole list too, not one
  entry. Deleting a list that doesn't exist is silent. Interfaces keep their
  `ip access-group`.
- `ip access-group <1-99> {in|out}` (INTERFACE_CONFIG, physical interfaces and
  subinterfaces; `NetworkSim.set_access_group`): one list per direction, a new
  one replaces the old. The list need not exist; until it does it permits
  everything. `no ip access-group <n> {in|out}` clears that direction whatever
  the number.
- `show access-lists` (USER_EXEC and PRIV_EXEC, `CliFormatters.access_lists`): each list,
  lowest number first, with sequence numbers 10, 20, ...; nothing at all when
  there are no lists. Match counts are not shown.

  ```
  Standard IP access list 10
      10 deny   192.168.10.0, wildcard bits 0.0.0.255
      20 permit 192.168.20.10
      30 permit any
  ```

- In `show running-config`, ` ip access-group <n> in` then `... out` follow an
  interface's `ip address` line, and the lists follow the static routes, one
  `access-list <n> <entry>` line each (`deny` padded to `deny  `, as IOS
  prints it: `access-list 10 deny   192.168.10.0 0.0.0.255`,
  `access-list 10 permit any`, `access-list 2 permit 192.168.20.10`), then `!`.

Filtering (`Resolver`): a router checks the inbound list of the interface a
packet arrives on (also for packets to the router itself), then routes, then
checks the outbound list of the egress interface; its own packets skip its
outbound lists. Standard lists match the source address only; the first
matching entry decides and a list with entries ends in an implicit deny. A
list on a physical port doesn't filter its subinterfaces. The reply runs the
same checks, sourced from the address that was pinged. A drop fails the ping
with `ACL_DENIED` at that router; an L1 or VLAN fault on the way is reported
first.

**Static NAT (task 5.2, routers only; a switch rejects the commands with the
`^` marker).**

- `ip nat inside` / `ip nat outside` (INTERFACE_CONFIG, physical interfaces
  and subinterfaces; `NetworkSim.set_nat_role`): an interface has one role, so
  a new one replaces the old. `no ip nat inside` clears the role only if it is
  inside (likewise outside); otherwise it is silent.
- `ip nat inside source static <local> <global>` (GLOBAL_CONFIG,
  `NetworkSim.add_static_nat`): a one-to-one mapping. Repeating a mapping
  changes nothing. A local address that is already mapped prints
  `% 192.168.10.10 already mapped (192.168.10.10 -> 203.0.113.10)`; a global
  address another mapping uses prints
  `% similar static entry (192.168.10.10 -> 203.0.113.10) already exists`.
  Missing addresses are `% Incomplete command.`; `ip nat outside source` and
  other NAT forms are not supported (`^` at the word).
- `no ip nat inside source static <local> <global>` removes that exact
  mapping (`NetworkSim.remove_static_nat`), or prints `% Translation not found`.
- `show ip nat translations` (USER_EXEC and PRIV_EXEC, `CliFormatters.nat_translations`):
  one line per static mapping, in the order entered, with `---` for the
  protocol and outside columns (static entries are always listed; there is no
  per-flow state). Nothing at all when there are no mappings.

  ```
  Pro Inside global      Inside local       Outside local      Outside global
  --- 203.0.113.10       192.168.10.10      ---                ---
  ```

- In `show running-config`, ` ip nat inside` or ` ip nat outside` follows an
  interface's `ip access-group` lines, and the mappings follow the static
  routes (before the ACLs), one `ip nat inside source static <local> <global>`
  line each, then `!`.

Translation (`Resolver`, the router pipeline of SPEC §6.2): a packet arriving
on an `ip nat outside` interface for a mapping's global address has its
destination changed to the local address *before* the route lookup; a packet
that came in on an `ip nat inside` interface and leaves on an `ip nat outside`
one has its local source changed to the global address *after* the route
lookup, so the outbound ACL sees the global address and the inbound ACL on the
inside sees the local one. As on IOS, the router answers (ARP) for a global
address that lies in an outside interface's subnet. The router's own pings are
not translated, and an inside host pinging its own global address is not
hairpinned. The reply goes back to the source the far end saw and runs the
same steps, so an inside host can ping the outside and the outside can reach
the inside host at its global address. A reply from another address than the one pinged
(say, the outside port marked but not the inside one, so the reply leaves
untranslated) is dropped by the sender: `HOST_UNREACHABLE` at the sender.

### M6 — DHCP and DHCP snooping (post-v1)

`show ip dhcp binding` (USER_EXEC and PRIV_EXEC, routers only,
`CliFormatters.dhcp_bindings`): one line per lease, in address order. The client
id is `01` and the MAC; leases never expire. With no leases, or no pool, only
the four heading lines print.

```
Bindings from all pools not associated with VRF:
IP address          Client-ID/              Lease expiration        Type
                    Hardware address/
                    User name
192.168.10.21       0102.0000.0000.01       Infinite                Automatic
```

No command builds a pool. A scenario's pool shows in `show running-config`
after the users: an `ip dhcp excluded-address <first> [<last>]` line per range,
`!`, then `ip dhcp pool <name>` with ` network`, ` default-router` and
` lease infinite`, then `!`.

DHCP snooping, on switches only. Every command takes `no`:

| Mode | Command | Notes |
| --- | --- | --- |
| GLOBAL_CONFIG | `ip dhcp snooping` | On or off for the switch; does nothing without a VLAN |
| GLOBAL_CONFIG | `ip dhcp snooping vlan <1-4094>` | One VLAN per command (no lists or ranges); the VLAN need not exist |
| INTERFACE_CONFIG | `ip dhcp snooping trust` | Ports start untrusted |

With both global commands set, a server's offer that enters the switch on an
untrusted port in that VLAN is dropped, so trusting nothing blocks the real
server too. Nothing else is filtered: pings, releases and existing leases are
untouched. A lease given through a snooping switch is recorded against the
client's port, unless that port is trusted; a release removes it, and so does
turning snooping off for the switch or VLAN.

`show ip dhcp snooping` and `show ip dhcp snooping binding` (USER_EXEC and
PRIV_EXEC). A VLAN is operational once snooping is on and the VLAN exists. IOS's
option 82 and L3 interface lines are left out (not modelled).

```
Switch DHCP snooping is enabled
DHCP snooping is configured on following VLANs:
10
DHCP snooping is operational on following VLANs:
10

DHCP snooping trust/rate is configured on the following Interfaces:

Interface                  Trusted    Rate limit (pps)
-----------------------    -------    ----------------
GigabitEthernet0/1         yes        unlimited
```

```
MacAddress          IpAddress        Lease(sec)  Type           VLAN  Interface
------------------  ---------------  ----------  -------------  ----  --------------------
02:00:00:00:00:01   192.168.10.21    infinite    dhcp-snooping  10    FastEthernet0/1
Total number of bindings: 1
```

In `show running-config`, before the VLANs: `ip dhcp snooping vlan <n>`, a line
per VLAN (IOS joins them; ours can each be typed back in), then
`ip dhcp snooping`, then `!`. A trusted port shows ` ip dhcp snooping trust`.

### M7 — ARP and Dynamic ARP Inspection (post-v1)

Switches only. Every config command takes `no`. MACs are typed as IOS writes
them, `H.H.H` (`0200.0000.0005`); the dashed Windows form is refused.

| Mode | Command | Notes |
| --- | --- | --- |
| GLOBAL_CONFIG | `ip arp inspection vlan <1-4094>` | One VLAN per command |
| GLOBAL_CONFIG | `ip arp inspection filter <name> vlan <id>` | The list need not exist; `no` acts only if the name matches |
| INTERFACE_CONFIG | `ip arp inspection trust` | Ports start untrusted; separate from snooping's trust |
| GLOBAL_CONFIG | `arp access-list <name>` | Enters ARP_ACL_CONFIG (`(config-arp-nacl)#`); `no` deletes the list |
| ARP_ACL_CONFIG | `permit\|deny ip host <ip> mac host <mac>` | A repeated entry is kept once |

On an untrusted port of an inspected VLAN, the filter's list decides when an
entry matches the sender's address and MAC; otherwise the DHCP snooping binding
table does. A list naming nothing matches nothing. Both the request and the
reply have to get through, or a ping fails with `ARP_BLOCKED`.

`show ip arp inspection`, `show ip arp inspection log` and
`show arp access-list` (USER_EXEC and PRIV_EXEC). The first lists the inspected
VLANs; the log lists what is being dropped now (not a history), with `DHCP Deny`
or `ACL Deny`.

```
Interface   Vlan  Sender MAC      Sender IP        Reason
---------   ----  --------------  ---------------  ---------
Fa0/5       10    0200.0000.0005  192.168.10.20    DHCP Deny
```

In `show running-config`, before the VLANs: each `arp access-list` with its
entries and `!`, then the `ip arp inspection vlan` and `filter` lines and `!`.
A trusted port shows ` ip arp inspection trust`.

## Show commands (M1)

`show running-config`, `show ip interface brief` (routers and switches) and
`show vlan brief` (switches only) live in PRIV_EXEC (every `show` but
`running-config` in USER_EXEC too, as on IOS), so they also run from any
config mode as `do show ...`. Registered in `IosCommands`; every line of output
comes from `CliFormatters` (`cli/cli_formatters.gd`). They read state and never
emit `config_changed`.

- **Interface order** is socket order, with each physical interface's
  subinterfaces right after it, lowest tag first.
- **`show ip interface brief`:** columns `Interface` (27 wide, wider if a name
  needs it), `IP-Address` (16), `OK?` (always `YES`), `Method` (`manual` with an
  address, else `unset`), `Status` (22), `Protocol`. Status/Protocol is
  `administratively down`/`down` when the interface or, for a subinterface, its
  parent is shut; `up`/`up` when oper-up; otherwise `down`/`down` (no cable, or
  the peer is shut).
- **`show vlan brief`:** `VLAN`, `Name` (cut at 32 characters), `Status`,
  `Ports`. Only access ports are listed, under their VLAN; trunk ports and ports
  in a VLAN the switch lacks appear nowhere; shut ports still appear. Ports wrap
  at 31 columns without trailing commas. The four legacy rows
  (1002 to 1005, `act/unsup`) are always shown unless the switch defines that id.
- **`show running-config`:** `Building configuration...`, a blank line,
  `Current configuration : N bytes` (the size of the text from the first `!`
  through `end`), then hostname, `enable secret 5 <hash>` (a stable stand-in for
  the type 5 hash, never the secret), VLANs (`vlan N`, with ` name` only when it
  isn't the default `VLANnnnn`; VLAN 1 is omitted), interfaces, static routes,
  `end`. A router interface prints `encapsulation dot1Q` (subinterfaces with a
  tag), then `ip address` or `no ip address`, then `shutdown`. A switch port
  prints nothing at defaults; `switchport access vlan` plus `switchport mode
  access` only for a port with a non-default VLAN (so a bare `switchport mode
  access` on a default port doesn't show); `switchport trunk allowed vlan` (when
  limited) and `switchport mode trunk` for a trunk; `shutdown` when shut. Local
  users follow the enable secret, one `username <name> secret 5 <hash>` line
  each in the order they were added, then `!` (task 4.1), then
  `ip domain-name <name>` and `!` when set. Before `end`, every router and
  switch prints `line con 0` and its vty lines in runs of identical settings
  (`line vty 0 4`, or `line vty 3` for one line), each followed by ` login local`
  and ` transport input ssh` when set, then `!`. A run never crosses from line 4
  to 5, so the default is `line vty 0 4` and `line vty 5 15` (task 4.2). ACLs,
  `ip access-group`, NAT and `ip nat inside|outside` are described under M5
  below (tasks 5.1 and 5.2).

## Ping (M1)

`ping <ipv4>` is a PRIV_EXEC command on routers and switches (so `do ping ...`
works in config modes). It calls `NetworkSim.ping(device_id, ip)` and prints
`CliFormatters.ping_output`. Hostnames and the extended dialog aren't supported.

```
Type escape sequence to abort.
Sending 5, 100-byte ICMP Echos to 192.168.10.10, timeout is 2 seconds:
!!!!!
Success rate is 100 percent (5/5), round-trip min/avg/max = 1/2/4 ms
```

- The outcome is all or nothing: five `!` with `Success rate is 100 percent`, or
  five `.` with `Success rate is 0 percent (0/5)`. The ARP-style dropped first
  reply (`.!!!!`) is cosmetic and belongs to the UI. The reply characters are the
  third line, so the terminal can reveal them one at a time.
- Round-trip min/avg/max is `n`/`2n`/`4n` ms for `n` links, where `n` is the
  number of entries in `PingResult.hops` minus one (at least 1, so pinging the
  device's own address reads 1/2/4).
- The `FailReason` is never printed. Every failure looks the same, so the player
  reasons from `show` output; mission hints read the `PingResult` instead.
- A failed ping is still a successful command (`CliResult.ok` is true).
- A switch has no address to ping from (no SVI in M1), so its pings always fail.

## Show output style

- Column-aligned plain text with fixed widths, written in `cli/formatters.gd`.
- `show running-config` lists sections in a stable order: hostname, enable
  secret (shown hashed as `5 $1$...`), users, VLANs, interfaces in
  canonical order, routes, NAT, ACLs, lines, `end`.
- Golden tests compare the full output strings. When you change a formatter,
  update the goldens deliberately and say so in your summary.
