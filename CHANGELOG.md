# Changelog

Semantic versioning: MAJOR for a change an existing deployment has to follow, MINOR for something new, PATCH
for a fix. The number is in `VERSION`.

## 0.2.4 (2026-12-17)

### Fixed
- Media and key commands failed over HTTPS with "login returned no session cookie": JetKVM app 0.5.12 names
  its session cookie `__Secure-authToken` there. go-device-clients v0.2.3 accepts it. Power reads were not
  affected.

## 0.2.3 (2026-12-08)

### Security
- go-device-clients v0.2.2: `github.com/pion/stun/v3` v3.1.7 replaces a version with a known advisory.

## 0.2.2 (2026-12-08)

### Security
- `jetkvmctl` is built with Go 1.27 and go-device-clients v0.2.1: `golang.org/x/crypto` v0.60.0,
  `golang.org/x/net` v0.63.0 and `github.com/pion/dtls/v3` v3.1.16 replace versions with known advisories.

## 0.2.1 (2026-12-08)

### Added
- `jetkvmctl` honours `TLS_PIN=auto` for a JetKVM reached over `https://` (go-device-clients v0.2.0).

### Fixed
- A raw key code such as `0x63` in a boot macro was sent as the key `0` pressed 63 times (go-device-clients v0.2.0).

## 0.2.0 (2026-12-08)

### Added
- `.github/workflows/test.yml`: the tests run on every pull request and on pushes to `main`.
- A test that compares the Go client's key table with the shell library's.
- `VERSION`, the image label `org.opencontainers.image.version`, `PLATFORM=` for other architectures.

### Changed
- A UniFi PDU outlet is only switched for a caller the device itself accepts; a rejected login is a 401 and
  switches nothing. `PDU_ALLOW_UNVERIFIED=true` restores the old behaviour for a device that does not answer.
- A boot macro that fails no longer makes the power action report a failure.
- `make run` / `make stop` (in `quadlet.mk`) replace the start and stop scripts; the containers are named
  `fakefish-run-<name>`. `.env` holds only `INSTANCES`; settings live in the per-machine env file.
- The SSH helper and the entrypoint come from the core (`ff_ssh`, `lib/entrypoint.sh`). `JETKVM_SSH_KEY` is
  still read; the key is now installed as `/opt/fakefish/.ssh/id_fakefish`.

### Removed
- `examples/`, `jetkvm_scripts/docker-entrypoint.sh`.

### Known
- With go-device-clients v0.1.0, `jetkvmctl keys 0x63` is read as the key `0` 63 times. Use `KpDelete`, or a
  raw code with a letter in it, until this repository requires the fixed release.

## 0.1.0

Everything before version numbers were kept. Images of that time were published as `latest` only.
