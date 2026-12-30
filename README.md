# rofi-systemd

rofi-systemd provides a menu that allows you to control systemd units in both
the user and system sessions.

## Installation

rofi-systemd depends on rofi, systemd, jq, and less, plus core POSIX
utilities such as `cut`, `sed`, `sort`, `tr`, and `wc`.

## Development

This repository includes a Nix flake-based development shell. If you use
`direnv`, run `direnv allow` once in the repository to load it automatically.

You can also enter the environment manually with:

```sh
nix develop
```

## Usage

```
rofi-systemd [OPTION]... [ACTION] [ROFI-OPTION]... [-- SYSTEMCTL-ARG...]
```

Without arguments, every user and system unit is listed. For example:

```sh
rofi-systemd --user restart         # restart user units
rofi-systemd --state failed         # list failed units
rofi-systemd status -- --lines=100  # show a status with 100 log lines
```

`--user` and `--system` limit the list to one manager, and `--state`, which can
be repeated, to units in a state. `ACTION` replaces the default action, and has
short forms such as `r` for `restart`. See `rofi-systemd --help` for all of them.

The first unknown option, and everything after it, is passed to rofi. Those
options can't contain spaces.

## Logs

To display logs using journalctl when rofi-systemd is not started from a tty,
you will also need some type of terminal application. RXVT unicode is used as
the default terminal for this purpose, but you can change this default by
setting the `ROFI_SYSTEMD_TERM` environment variable.

Set `ROFI_SYSTEMD_LOG_VIEWER` to pipe the `tail` and `boot_logs` output into a
command of your choice, such as `lnav`. By default `tail` is printed directly
and `boot_logs` is shown in `less`.

The action menu shows the last lines a unit logged since boot. Set
`ROFI_SYSTEMD_PREVIEW_LOG_LINES` to change how many (5 by default, 0 for none).

## Unit list

Services come first, then timers, sockets, and everything else. Running units
use the active color of your rofi theme, and failed ones its urgent color.

Mark units with Shift+Enter to act on several at once. The action menu allows
the same, and runs the marked actions in order. The logs of several units are
merged.

By default, each unit appears once with its runtime state and its unit file
state, e.g. `(active/enabled)`. Units that aren't loaded show only the latter.
Set `ROFI_SYSTEMD_GET_UNITS_STRATEGY` to change what is listed:
 - all (default): loaded units and installed unit files, except devices and
   missing units
 - files: every installed unit file, including templates
 - units: every loaded unit

Choosing a template, such as `getty@.service`, asks for the instance to act on.

## Privileges

Changes to system units run through `sudo`, unless you are root. System logs do too, unless you can
already read the system journal. Set `ROFI_SYSTEMD_SUDO` to use another command
such as `doas`, or set it to an empty string to let `systemctl` ask for
authorization through polkit.

## Default action

The default behavior of rofi-systemd is to pop up a menu of actions once a unit
has been selected. This can be changed by setting `ROFI_SYSTEMD_DEFAULT_ACTION`
to a different action, listed below. The menu shows a summary of the unit's
current state, and only offers the actions which make sense in that state, for
example `start` but not `stop` or `restart` when the unit isn't running.

 - status
 - enable, enable_now
 - disable, disable_now
 - start
 - stop
 - restart
 - reload
 - tail
 - boot_logs
 - cat
 - show
 - edit
 - mask, unmask
 - list_actions

## Keybindings

You can trigger an action other than the default action by using the following keybindings,
which are also shown below the list of units:
 - enable="Alt+e"
 - disable="Alt+d"
 - stop="Alt+k"
 - restart="Alt+r"
 - tail="Alt+t"
 - boot_logs="Alt+l"
 - cat="Alt+c"

These act on the menu itself:
 - filter by state="Alt+s"
 - reload the systemd configuration="Alt+m"

## Notes

- Selection is index-based, so truncated display text no longer changes which
  unit the script acts on.
- System `status` is queried without `sudo`.
- Many of the features were inspired by [sysz](https://github.com/joehillen/sysz),
  a similar tool for the terminal.
