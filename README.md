# ventoy-suite

[![CI](https://github.com/R0GUEEE/ventoy-suite/actions/workflows/ci.yml/badge.svg)](https://github.com/R0GUEEE/ventoy-suite/actions/workflows/ci.yml) [![Release](https://github.com/R0GUEEE/ventoy-suite/actions/workflows/release.yml/badge.svg)](https://github.com/R0GUEEE/ventoy-suite/actions/workflows/release.yml)

Host-side command-line toolkit for managing [Ventoy](https://www.ventoy.net/) drives, ISO libraries, and `ventoy.json` plugins. POSIX sh core + Python 3 helpers; no runtime dependencies beyond `python3`, `curl`, `tar`, `sha256sum`, `bash` (Ventoy's own scripts require bash and root for disk writes).

Version: 1.0.0 · Verified against Ventoy 1.1.19 (`ventoy-1.1.19-linux.tar.gz`).

Three integrated layers:

1. **Host toolkit** — install/update drives, manage ISO libraries and `ventoy.json` plugins (`bin/ventoy-suite`).
2. **Boot plugin pack** — GRUB theme, F6 custom menu, icons, auto-install templates (`pack/`).
3. **QEMU boot-test harness** — build Ventoy disk images, boot under BIOS/UEFI, assert serial output (`qemu/`).

## Install

```sh
cp -a ventoy-suite /usr/local/share/ventoy-suite
ln -s /usr/local/share/ventoy-suite/bin/ventoy-suite /usr/local/bin/ventoy-suite
ventoy-suite help
```

Or run directly from the checkout: `./bin/ventoy-suite`.

State lives outside the checkout:

- config: `~/.config/ventoy-suite/config` (`--config FILE`)
- release cache: `~/.cache/ventoy-suite/releases/` (`--cache DIR`)

`--root DIR` points at a mounted Ventoy data partition (or any synthetic directory for offline work). Without it, the suite scans `/proc/mounts`, `/media`, `/mnt`, `/run/media` for a `ventoy/ventoy.json` signature.

## Global options

| Option | Meaning |
| --- | --- |
| `--root DIR` | Ventoy volume root |
| `--config FILE` | Config file |
| `--cache DIR` | Release download/extract cache |
| `--release VER` | Pin Ventoy version (`auto` = latest GitHub release) |
| `--json` | JSON output for `status`, `diag`, `iso scan`, `inventory` |
| `--dry-run` | Print external/destructive commands without executing |
| `--yes, -y` | Skip confirmation prompts |
| `--force` | Allow mounted/non-removable disks and backend recreation |
| `--mock`, `--keep`, `--out DIR` | QEMU harness options (synthetic images / keep images / results dir) |
| `--quiet, -q` / `--verbose, -v` / `--debug` | Output level |

## Disk operations

```sh
ventoy-suite list                               # block devices, sizes, mounts
ventoy-suite release list                       # recent GitHub releases
ventoy-suite release latest                     # latest version
ventoy-suite release fetch 1.1.19               # download, verify sha256.txt, extract
ventoy-suite release cached                     # versions in local cache
ventoy-suite install /dev/sdb --gpt --label NOCTIS
ventoy-suite install /dev/sdb --mbr --no-secure --reserve 1024 --force-install
ventoy-suite update /dev/sdb
ventoy-suite check /dev/sdb                     # Ventoy2Disk.sh -l
ventoy-suite mount /dev/sdb                     # mount data partition, print path
ventoy-suite plugson /dev/sdb                   # VentoyPlugson at 127.0.0.1:24681
```

`install`/`update` download the official `ventoy-<ver>-linux.tar.gz`, verify its SHA-256 against the release's `sha256.txt`, unpack into the cache, and invoke `Ventoy2Disk.sh` from that directory. Device guards refuse system disks and mounted partitions unless `--force` is given. Select the USB device carefully before confirming; installation repartitions and formats it.

## ISO library

```sh
ventoy-suite iso table                          # family, arch, size, sidecar state
ventoy-suite iso scan --hash                    # JSON with computed sha256
ventoy-suite iso info ISO/Linux/ubuntu.iso      # ISO 9660 PVD + El Torito probe
ventoy-suite iso hash                           # write <image>.sha256 sidecars
ventoy-suite iso verify                         # verify all sidecars (exit 1 on mismatch)
ventoy-suite iso verify --expect <sha256> FILE
ventoy-suite iso dedupe --delete                # keep shortest path, remove copies
ventoy-suite iso download URL [SHA256] [DEST]
ventoy-suite iso catalog --apply                # generate menu_alias/menu_class/menu_tip
ventoy-suite inventory --format csv|json|md
```

`isoprobe.py` reads the ISO 9660 Primary Volume Descriptor at sector 16 and the El Torito Boot Record at sector 17 without external tools, then classifies family, architecture, and variant from filename + volume ID. Sidecars use standard `sha256sum` format (`<hash>  <basename>`).

`iso catalog` generates Ventoy menu plugins from the library: readable aliases, `menu_class` icon keys per distro family, and `menu_tip` descriptions. `--apply` backs up `ventoy.json` and merges by image identity, preserving manual overrides.

## ventoy.json plugins

```sh
ventoy-suite config list|get|set|validate|diff FILE|normalize|init
ventoy-suite control keys|list|get KEY|set KEY VALUE
ventoy-suite plugin list|enable NAME|disable NAME|template
ventoy-suite theme list|install DIR [--set]|set NAME [--gfxmode X] [--display-mode M]
ventoy-suite persistence list|add ISO SIZE_MB [LABEL]|remove ISO [--delete-file]|extend ISO EXTRA_MB
```

`vjson.py` enforces Ventoy's simple JSON shape: UTF-8, top-level object, no BOM, no comments, typed plugin arrays/objects. `merge` matches array entries by natural identity (`image`, `dir`, `key`, `parent`, or single `VTOY_*` key) so partial patches do not wipe unrelated entries. Backups are written as `ventoy.json.bak.<UTC timestamp>` and pruned to `backup_count` (default 10).

Persistence backends go to `/ventoy/persistence/<name>.dat` and are registered in the `persistence` array of `ventoy.json`. When a cached Ventoy release is present, `CreatePersistentImg.sh` / `ExtendPersistentImg.sh` are used; otherwise `dd` + `mkfs.ext4` (or in-place file growth) are used. Default filesystem labels follow the distro: `casper-rw` (Ubuntu/Debian/Mint), `vtoycow` (Arch/Fedora/RHEL), `MX-Persist` (MX), `persistence` (Kali/CloneZilla).

`plugin template` installs `/ventoy/ventoy_grub.cfg` (F6 custom GRUB menu, with `vtoyret` return item).

## Config keys

```
root=                       default --root
cache=                      default --cache
release=auto                default Ventoy version
sha_alg=sha256              sidecar algorithm
iso_dirs=                   reserved for library scoping
backup_count=10             ventoy.json backups to keep
github_api=https://api.github.com
github_download=https://github.com
plugin_dir=/ventoy/plugins  volume-relative
theme_dir=/ventoy/theme     volume-relative
persistence_dir=/ventoy/persistence  volume-relative
auto_backup=1
color=auto
```

## Boot plugin pack (`pack/`)

Ventoy-side payload for the data partition's `/ventoy` directory:

- `theme/noctis/` — GRUB 2 theme (1024x768 background, 9-slice selection pixmaps, 20 class icons; generated with pure-Python PNG writer, no `.pf2` dependency)
- `ventoy_grub.cfg` — F6 custom menu (diagnostics, chainload helper, power, `vtoyret`)
- `script/` — preseed, kickstart, autounattend.xml, cloud-init templates (inert until mapped in `auto_install`)
- `plugin/extra.cfg` — optional extension loaded by `ventoy_grub.cfg`
- `optional/ventoy.json.examples` — identity-aware merge examples

```sh
ventoy-suite pack validate
ventoy-suite pack build /tmp/ventoy-boot-pack-1.0.0.tar.gz
ventoy-suite pack install --root /mnt/ventoy [--with-examples] [--force]
ventoy-suite pack test
```

`pack install` merges `ventoy.json` by identity (pack supplies defaults, existing user values win), activates the NOCTIS theme, preserves existing `ventoy_grub.cfg` unless `--force`, and writes timestamped backups.

## QEMU boot-test harness (`qemu/`)

Builds a real Ventoy disk image with `Ventoy2Disk.sh` on a loop device, boots it under SeaBIOS or OVMF UEFI, and asserts serial output. Six profiles: `bios-mbr`, `uefi-gpt`, `custom-menu`, `theme-noctis`, `persistence`, `iso-library`.

```sh
ventoy-suite qemu env                    # prerequisites: QEMU, OVMF, loop, root
ventoy-suite qemu list
ventoy-suite qemu run bios-mbr           # build + boot + assert
ventoy-suite qemu all                    # all profiles + summary
ventoy-suite qemu report junit           # CI report (text|json|junit)
ventoy-suite --mock qemu all             # synthetic images + stub QEMU (no root/loop)
```

`qemu/lib/probe_image.py` inspects MBR/GPT headers, partition filesystem signatures and Ventoy's boot-code marker (`XXXXXXXXXXXXXXXXVT`) directly from a raw image with no loop mount. Mock mode uses `qemu/lib/mkimage.py` to build real MBR/GPT images so layout probing and assertions run anywhere.

## CI and releases

`ci.yml` runs on push, PR and manual dispatch, covering all three test suites, shellcheck, Python compile, pack/tarball builds and `--mock qemu all` + JUnit. To use a self-hosted runner, set repository variable `VENTOY_CI_RUNNER` (e.g. `self-hosted`) or dispatch with a `runner` input:

```sh
scripts/ci-dispatch.sh --runner self-hosted --wait 600
```

Tagging `v<version>` (or `scripts/release.sh`) triggers `release.yml`, which re-runs verification, builds `ventoy-suite-<ver>.tar.gz` and `ventoy-boot-pack-<ver>.tar.gz` (+ `.zip`), writes `SHA256SUMS`, and publishes a GitHub Release.

## Testing

```sh
tests/run.sh          # 97 checks: host toolkit + pack + qemu CLI integration
pack/tests/run.sh     # 20 checks: pack assets, JSON, GRUB, XML, install/merge
qemu/tests/run.sh     # 24 checks: image probe, profiles, mock boot, reports
```

## Layout

```
bin/ventoy-suite    CLI dispatcher
lib/*.sh            host toolkit libraries
lib/vjson.py        ventoy.json validator and identity-aware merge
lib/isoprobe.py     ISO 9660 PVD/El Torito probe and classifier
pack/               boot plugin pack (theme, GRUB menu, templates, build/install/tests)
qemu/               QEMU boot-test harness (profiles, image builder, probe, report, tests)
templates/          ventoy.json, ventoy_grub.cfg
scripts/package.sh  build distributable tarball
tests/              host toolkit functional test suite
```
