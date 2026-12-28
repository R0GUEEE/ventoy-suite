# QEMU boot-test harness

Functional test harness for Ventoy disk images, `ventoy.json` plugins, themes, persistence and ISO libraries. Builds a disk image with real `Ventoy2Disk.sh` on a loop device, boots it under SeaBIOS or OVMF UEFI, captures serial output, and asserts expected/forbidden strings.

## Prerequisites (real mode)

Linux host with root, `/dev/loop-control`, `losetup`, `sfdisk`, `mkfs.vfat`/`mkfs.exfat`, `qemu-system-x86_64`, OVMF (`/usr/share/OVMF/OVMF_CODE.fd`), and kernel/filesystem support for mounting the Ventoy data partition (`exfat` or `mount.exfat-fuse`). Ventoy's own Linux tool prerequisites (bash, parted, dosfstools/exfatprogs) apply.

Alpine: `apk add qemu-system-x86_64 qemu-ovmf losetup sfdisk exfatprogs dosfstools`
Ubuntu/Debian: `apt install qemu-system-x86 ovmf util-linux exfatprogs dosfstools`

## Profiles

| Profile | Style | Firmware | Features |
| --- | --- | --- | --- |
| `bios-mbr` | MBR | SeaBIOS | baseline Ventoy + 1 ISO |
| `uefi-gpt` | GPT | OVMF | Secure Boot enabled |
| `custom-menu` | MBR | SeaBIOS | F6 `ventoy_grub.cfg` + boot pack |
| `theme-noctis` | GPT | OVMF | NOCTIS GRUB theme + icon library |
| `persistence` | MBR | SeaBIOS | `persistence` backend + ventoy.json entry |
| `iso-library` | GPT | OVMF | `menu_alias`/`menu_class`/`menu_tip` catalog |

Profile keys: `name`, `description`, `partition_style`, `firmware`, `secure_boot`, `memory_mb`, `timeout_s`, `timeout_success`, `iso_fixture` (`minimal|library|none`), `pack` (`none|boot-pack`), `catalog`, `persistence_image`, `persistence_mb`, `config_patch`, `expect` (repeatable, `re:` prefix for regex), `reject` (repeatable), `mock_serial`.

## Usage

```sh
qemu/run.sh env                     # check prerequisites
qemu/run.sh list                    # list profiles
qemu/run.sh run bios-mbr            # build + boot + assert one profile
qemu/run.sh all                     # run all profiles, print summary
qemu/run.sh report json             # JSON summary
qemu/run.sh report junit            # JUnit XML for CI
qemu/run.sh --out /tmp/vt --keep all
```

Serial output, probe JSON and per-profile `result.json` land under `<out>/<profile>/`. `timeout_success=yes` treats QEMU's interactive boot-menu timeout as normal if all `expect` patterns matched.

## Mock mode

`--mock` builds a synthetic MBR/GPT Ventoy-like raw image via `lib/mkimage.py` and replaces QEMU boot with the profile's `mock_serial` fixture. No root, loop device, or QEMU binary is required. It exercises profile parsing, disk layout probing (`lib/probe_image.py`), assertion logic, and report generation in CI or on constrained hosts.

```sh
qemu/run.sh --mock --out /tmp/vt-mock all
qemu/run.sh --mock --out /tmp/vt-mock report junit
```

## Disk layout probe

`lib/probe_image.py` reads MBR/GPT headers and partition filesystem signatures directly from a raw image with no loop mount, and locates Ventoy's boot-code marker `XXXXXXXXXXXXXXXXVT`. It also validates mock-built images.
