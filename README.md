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
| `quadlet.mk`, `quadlet/` | `make run` (throw-away containers) and the Quadlet units; the same file in every provider |
| `VERSION`, `CHANGELOG.md` | The release number and what changed |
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

## Shared with the other providers

Everything the providers have in common is described once, in [the shared core's page](https://github.com/nr3v0/fakefish-ipmi/blob/main/docs/core.md):
[settings](https://github.com/nr3v0/fakefish-ipmi/blob/main/docs/core.md#settings), [who may do what](https://github.com/nr3v0/fakefish-ipmi/blob/main/docs/core.md#who-may-do-what), the [UniFi PDU outlet](https://github.com/nr3v0/fakefish-ipmi/blob/main/docs/core.md#unifi-pdu-outlet-power_backendpdu),
[boot once from CD](https://github.com/nr3v0/fakefish-ipmi/blob/main/docs/core.md#boot-once-from-cd) with key tokens and screen checks, [media state](https://github.com/nr3v0/fakefish-ipmi/blob/main/docs/core.md#media-state),
[running it](https://github.com/nr3v0/fakefish-ipmi/blob/main/docs/core.md#running-it) (`make run`, Quadlet units) and [versions and releases](https://github.com/nr3v0/fakefish-ipmi/blob/main/docs/core.md#versions-and-releases).

What is particular to this provider:

- **Power:** `POWER_BACKEND` is `dc` (default: the DC power module), `pdu` or `none`. `RESTART_OFF_SECONDS` defaults to 5 (dc) and 10 (pdu).
- **Caller check** (before a PDU switch): a JetKVM session with the caller's password. Like every session, it signs a browser out of the device.
- **Screen checks:** only `bright:` and `dark:` (there is no OCR). The provider takes one raw frame from the JetKVM's
  capture device over SSH (needs the SSH key) and averages it; that takes about a second. A text console reads about
  23; a firmware setup screen is far brighter, but the threshold for your firmware has to be measured once:
  `podman exec <container> env BMC_ENDPOINT=<jetkvm> bash -c '. /opt/fakefish/custom_scripts/common.sh; screen_brightness'`
  while the setup screen is showing. With no video signal the reading fails after 8 seconds.
- **Media state:** reading it opens a session, which signs a browser out of the device. Set
  `FAKEFISH_MEDIA_STATE=memory` if something polls `VirtualMedia/Cd` often.
- **Restart:** `power cycle` switches the output off, waits until the device reports it off, pauses, and switches it
  on again; each step is resent like `power on|off`. If the output never goes off, the restart fails instead of
  reporting a restart that did not happen.
- **SSH key:** needed for `MEDIA_MODE=storage` and for screen checks. The Quadlet template names the podman secret
  `fakefish_ssh_key`; delete that line to run without one (`MEDIA_MODE=http`).
