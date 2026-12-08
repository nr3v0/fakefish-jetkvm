# fakefish-jetkvm

FakeFish (Redfish shim) in front of a JetKVM. Power comes from the JetKVM DC power module by default, or
from a UniFi PDU outlet. Builds on the shared core from `../fakefish-ipmi` (`make core`).

State: the image builds and the tests pass. Run on hardware (one mini PC behind a JetKVM with the DC module, JetKVM
system 0.2.8): power on / off / cycle, mounting from storage, the `default` key macro booting a live ISO, eject,
`MEDIA_MODE=http`, and the screen brightness reading. Not run on hardware: a macro with a screen check, and a boot
from an HTTP-mounted ISO.

**Do not change media on a running machine you care about.** Mounting the same URL twice in HTTP mode used to
detach and re-attach the CD; the one time that happened to a running Linux host here, it reset a few seconds later
(no clean shutdown in its journal; cause not proven). Re-mounting the same URL is now a no-op.

## Layout

| Path | What |
|---|---|
| `jetkvm_scripts/` | The eight contract scripts, `mediastatus.sh`, `common.sh`, the container entrypoint |
| `cmd/jetkvmctl` | Command line for the JetKVM on the `jetkvm` package of [go-device-clients](https://github.com/nr3v0/go-device-clients): one 11 MB static binary |
| `tests/` | Script tests with a stand-in for `jetkvmctl` (`make test`) |
| `examples/` | Start/stop scripts for throw-away containers |
| `quadlet/`, `quadlet.mk` | Quadlet template and the `render` / `install` targets |
| `.github/workflows/` | Build and push on a version tag |

## jetkvmctl

Replaces the Rust `jetkvm_client` (a 248 MB debug binary that needed GStreamer). It is a command line on the `jetkvm` package of
[go-device-clients](https://github.com/nr3v0/go-device-clients), which a companion dashboard uses as well.

```
jetkvmctl status | watts                 from /metrics: no session, signs nobody out (some units want the password for it)
jetkvmctl power on|off|cycle             setDCPowerState, then waits until /metrics confirms
jetkvmctl media state|list|mount-file <name>|mount-url <url>|unmount|delete <name>
jetkvmctl keys Delete wait:1500 F11 Downx3 Ctrl+Alt+Delete     whole sequence in one session
jetkvmctl rpc <method> ['{"json":"params"}']                   any other JSON-RPC call
```

Host from `-host`, `JETKVM_HOST` or `BMC_ENDPOINT`; password from `JETKVM_PASSWORD` or `BMC_PASSWORD`,
never the command line. Exit code 3 means the password was rejected.

Every command except `status` and `watts` takes over the JetKVM's single session and signs out a browser
that is logged in to it.

## Behaviour worth knowing

- `status.sh` reads the DC output state from `/metrics`. Polling it does not disturb the web console.
- `poweroff.sh` and `restart.sh` are hard cuts. `gracefulshutdown.sh` fails on purpose: nothing here can
  ask the OS to shut down.
- `mountcd.sh` no longer powers the machine off. It reuses an ISO already on the JetKVM only if the name
  and the size both match the URL, and waits for a lock instead of failing when another mount is running.
- `bootfromcdonce.sh` never switches power. With `BOOT_ONCE_STRATEGY=macro` it arms the macro, and the next
  `poweron.sh` or `restart.sh` plays it. Macro profiles live in the core's `lib/macros/` (or `jetkvm_scripts/macros/`).
- `Delete` in a macro is HID 0x4C. The old scripts sent keypad-Del (0x63, `KpDelete`) because 0x4C did not
  open setup on the multiaz mini PCs, so the `default` profile uses `KpDelete`.
- The old scripts mounted images with mode `ro`, which the device does not know and treated as a disk. The
  default is now `CDROM`; set `JETKVM_MEDIA_MODE=Disk` if a machine only boots the old way.

Settings are listed in the tables below.

## Provenance

`jetkvm_scripts` started from an earlier fork of openshift-metal3/fakefish and was rewritten here on 2026-12-03. The older FakeFish app that
came with it (`app/`), the UniFi PDU variant (`unifi_pdu_scripts/`) and `send-ctrl-alt-delete.sh` were
removed: the shared core, `POWER_BACKEND=pdu` and `jetkvmctl keys Ctrl+Alt+Delete` replace them.

## JetKVM settings

| Input | Meaning |
|---|---|
| `--remote-bmc` | JetKVM address |
| Basic Auth password | JetKVM password (user name ignored) |
| `MEDIA_MODE` | `storage` (default): the JetKVM downloads the ISO over SSH and mounts the file. `http`: the JetKVM mounts the URL directly and reads it while the machine uses the CD, so no SSH key and no copy, but the server must stay reachable from the JetKVM. Checked: mount in 3 s, the host read a 107 MB ISO at 8.4 MB/s. Mounting the URL that is already mounted changes nothing |
| podman secret `fakefish_ssh_key` or `FAKEFISH_SSH_KEY` | Private key for `root@<jetkvm>`; for `MEDIA_MODE=storage` and for screen checks |
| `JETKVM_MEDIA_MODE` | `CDROM` (default) or `Disk` |
| `BOOT_MACRO_TIMEOUT` | Seconds allowed for the key macro, default 120 |
| `JETKVM_POWER_WAIT_MS` | How long to wait for the DC output to report the new state after a switch request, default 15000 |
| `JETKVM_POWER_ATTEMPTS` | How many times an on or off request is sent before giving up, default 3. The DC module sometimes ignores a request made right after the machine has booted. A rejected password is not retried. The client's time limit grows to fit: attempts x (wait + 15 s) |
| `MEDIA_ALWAYS_DOWNLOAD` | `1`: download the ISO on every insert. Default `0`: reuse the copy on the JetKVM while the server reports the same size and the same `ETag` (or `Last-Modified`) as when it was downloaded |

## Settings shared by providers on the core

| Variable | Values | Meaning |
|---|---|---|
| `POWER_BACKEND` | `dc` (JetKVM default), `atx` (kvmd), `pdu`, `none` (PiKVM default) | How power is switched and read |
| `STATUS_PROBE` | `ping:<addr>`, `tcp:<addr>:<port>`, `fixed:On`, `fixed:Off` | With `POWER_BACKEND=none`: how `PowerState` is guessed. Unset means `GET Systems/1` returns 503. |
| `RESTART_OFF_SECONDS` | 5 (dc), 10 (pdu) | Off time during a restart |
| `BOOT_ONCE_STRATEGY` | `passive` (default), `macro` | See "Boot once from CD" |
| `BOOT_MACRO` | a name, default `default` | Which macro `macro` plays |
| `FAKEFISH_LOCK_DIR` | a directory | Where locks live. Mount one shared volume here in every container that uses the same PDU. |
| `IS_DEBUG` | `true` | Debug logging from the scripts |

### UniFi PDU outlet (`POWER_BACKEND=pdu`)

`unifi-pdu status|watts|on|off|cycle|list` (`/opt/fakefish/bin/unifi-pdu` in the images) is the single helper every
provider uses. It is a small Go program in the shared core.

| Variable | Meaning |
|---|---|
| `UNIFI_URL` | Controller, e.g. `https://unifi.example.lan` |
| `UNIFI_API_KEY` | A UniFi Network API key, supplied at run time (never built into the image). Or `UNIFI_API_KEY_FILE`, or a secret mounted at `/run/secrets/unifi_api_key` |
| `UNIFI_SITE` | Default `default` |
| `PDU` | The PDU's MAC, controller name or IP |
| `PDU_OUTLET` | Outlet index |
| `UNIFI_VERIFY_TLS` | `true` to verify the controller certificate |
| `UNIFI_DRY_RUN` | `1` prints what a switch would do and changes nothing |

A switch takes a lock per PDU, rewrites only its own outlet's entry, then waits until the PDU reports the
new relay state, re-applying up to three times if another writer undid it.

## Boot once from CD

Only IPMI can set a real one-time override. For KVMs, `bootfromcdonce.sh` follows `BOOT_ONCE_STRATEGY`:

- **`passive`**: does nothing. Put the USB CD ahead of the disk in the firmware boot order once, and
  mounting the ISO is what boots it. Also right for a blank disk.
- **`macro`**: *arms* a key macro. It is not played yet, because the caller sends its own `Reset` next.
  `poweron.sh` or `restart.sh` plays it right after the next real power-on, then disarms it.

A macro is chosen by name with `BOOT_MACRO` and looked up as `<name>.sh` or `<name>.env`, first in the
provider's `custom_scripts/macros/`, then in the shared `lib/macros/`:

- **`<name>.env`** sets variables for the built-in sequence. Any of them can also be set on the instance,
  which wins over the profile.

  | Variable | `default` profile | Step |
  |---|---|---|
  | `BOOT_MACRO_START_DELAY_MS` | 2000 | wait after power-on |
  | `BOOT_MACRO_ENTER_KEY`, `_ENTER_COUNT`, `_ENTER_INTERVAL_MS` | `KpDelete`, 6, 1500 | hammer the key that opens setup or the boot menu |
  | `BOOT_MACRO_MENU_DELAY_MS` | 5000 | wait for the menu to draw |
  | `BOOT_MACRO_NAV_KEYS`, `_NAV_INTERVAL_MS` | `Left Up Up`, 300 | move to the CD entry |
  | `BOOT_MACRO_CONFIRM_DELAY_MS`, `_CONFIRM_KEYS`, `_CONFIRM_INTERVAL_MS` | 1000, `Enter Enter`, 500 | confirm |

- **`<name>.sh`** is a script for anything else. It is sourced with `hid_sequence`, `sleep_ms`, `log_info`
  and `BOOT_MODE` available: `hid_sequence wait:1500 F12x8 wait:3000 Down Enter`.

Key tokens are the same on every provider: `Delete`, `KpDelete`, `Enter`, `Esc`, `Up`/`Down`/`Left`/`Right`,
`Tab`, `Space`, `F1`-`F12`, letters, digits, chords like `Ctrl+Alt+Delete`, repeats like `Downx3`, and
`wait:<ms>`. Shipped profiles: `default` (the sequence the multiaz mini PCs used), `f11-first-entry` and
`example-script` (templates, not tried on any machine).

### Screen checks

A macro on timing alone sends its navigation keys whether or not the menu appeared: into a login prompt, if the
machine booted its disk instead. With a check the macro looks at the screen between the two halves:

| Variable | Meaning |
|---|---|
| `BOOT_MACRO_MENU_CHECK` | Checked after the enter keys. The navigation keys are only sent once it passes; otherwise the macro fails and sends nothing more |
| `BOOT_MACRO_MENU_TIMEOUT_MS` | How long to wait for it, default 20000 |
| `BOOT_MACRO_RESULT_CHECK` | Checked after the confirm keys; the macro fails if it does not pass |
| `BOOT_MACRO_RESULT_TIMEOUT_MS` | How long to wait for it, default 60000 |

A check is `bright:<n>` (mean screen brightness, 0 to 255, at least n), `dark:<n>` (at most n) or `text:<regex>`
(the text on the screen matches, case ignored). A `.sh` macro can call `wait_for_screen <check> [timeout-ms]`
itself. Both are off unless set.

On a JetKVM only `bright:` and `dark:` are available (there is no OCR). The provider takes one raw frame from the
JetKVM's capture device over SSH (needs the SSH key) and averages it; that takes about a second. A text console
reads about 23; a firmware setup screen is far brighter, but the threshold for your firmware has to be measured
once: `podman exec <container> env BMC_ENDPOINT=<jetkvm> bash -c '. /opt/fakefish/custom_scripts/common.sh; screen_brightness'`
while the setup screen is showing. With no video signal the reading fails after 8 seconds.

## Login failures and media state

- A script exits **3** when the device rejects the caller's user name or password, and FakeFish
  answers **401**. Any other failure exits 1 (400, or 503 for a status read).
- `mediastatus.sh` prints what the device has attached as the virtual CD, or nothing. FakeFish runs
  it for `GET VirtualMedia/Cd`, so the answer is right after a container restart and after a change
  made on the device itself. `FAKEFISH_MEDIA_STATE=memory` turns that off.
- On a JetKVM, reading the media state opens a session, which signs a browser out of the device. Set
  `FAKEFISH_MEDIA_STATE=memory` if something polls `VirtualMedia/Cd` often.
- `power cycle` (used by `restart.sh`) switches the output off, waits until the device reports it off,
  pauses, and switches it on again; each step is resent like `power on|off`. If the output never goes
  off, the restart fails instead of reporting a restart that did not happen.

## Persistent service (Quadlet)

The same in every FakeFish provider repository (`quadlet.mk`, `quadlet/`):

```sh
cp .env.example .env      # INSTANCES="<name>=<JetKVM address>=<port> ..."
make render               # one unit per machine in out/, from quadlet/*.container.tpl (envsubst)
make diff                 # compare with the installed units
make install              # copy to ~/.config/containers/systemd/, restart the user services
make status
make uninstall
```

Each machine gets a rootless user unit `fakefish-<name>.service` that publishes its port, shares a lock folder
with the other instances on the host, and reads its settings from `~/.config/fakefish/fakefish-<name>.env`
(created from `quadlet/instance.env.example` on the first install; edit it, then restart the unit). An installed
unit that differs from the rendered one is not replaced unless you pass `FORCE=1`. `make install` refuses to run when the podman secret `fakefish_ssh_key` named in the template is missing: create it, or delete that line. With linger enabled
the units start at boot. For a registry image set `IMAGE=<registry>/<org>/fakefish-...` on the make command line
and uncomment `AutoUpdate=registry` in the template.

## Releases

`.github/workflows/release.yml` runs when a tag `vX.Y.Z` is pushed: tests, builds the image and pushes it with
that tag. By default it pushes to `ghcr.io/<owner>` with the workflow's own token and does not touch `latest`.
Repository variables change that: `REGISTRY`, `RUNNER` (a registry that is not reachable from the internet needs a
self-hosted runner), `PUSH_LATEST=true`, and the secrets `REGISTRY_USER` / `REGISTRY_PASSWORD`. The workflow has
not run yet.
