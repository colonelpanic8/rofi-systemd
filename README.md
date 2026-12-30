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

## Logs

To display logs using journalctl when rofi-systemd is not started from a tty,
you will also need some type of terminal application. RXVT unicode is used as
the default terminal for this purpose, but you can change this default by
setting the `ROFI_SYSTEMD_TERM` environment variable.

Set `ROFI_SYSTEMD_LOG_VIEWER` to pipe the `tail` and `boot_logs` output into a
command of your choice, such as `lnav`. By default `tail` is printed directly
and `boot_logs` is shown in `less`.

## Unit list

By default, each unit appears once with its runtime state and its unit file
state, e.g. `(active/enabled)`. Units that aren't loaded show only the latter.
Set `ROFI_SYSTEMD_GET_UNITS_STRATEGY` to change what is listed:
 - all (default): loaded units and installed unit files, except devices,
   templates, and missing units
 - files: every installed unit file, including templates
 - units: every loaded unit

## Privileges

Changes to system units run through `sudo`. System logs do too, unless you can
already read the system journal. Set `ROFI_SYSTEMD_SUDO` to use another command
such as `doas`, or set it to an empty string to let `systemctl` ask for
authorization through polkit.

## Default action

The default behavior of rofi-systemd is to pop up a menu of actions once a unit
has been selected. This can be changed by setting `ROFI_SYSTEMD_DEFAULT_ACTION`
to a different action, listed below. The menu shows a summary of the unit's
current state, and only offers the actions which make sense in that state, for
example `start` but not `stop` or `restart` when the unit isn't running.

 - enable
 - disable
 - start
 - stop
 - status
 - restart
 - tail
 - boot_logs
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

## Notes

- Selection is index-based, so truncated display text no longer changes which
  unit the script acts on.
- System `status` is queried without `sudo`.
