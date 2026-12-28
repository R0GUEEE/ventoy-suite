# NOCTIS Ventoy boot plugin pack

Ventoy-side payload that copies into the data partition's `/ventoy` directory. Complements the host toolkit (`bin/ventoy-suite`) with boot-time features.

## Contents

| Path | Purpose |
| --- | --- |
| `ventoy/ventoy.json` | Safe baseline: `control`, `theme`, `menu_tip` |
| `ventoy/ventoy_grub.cfg` | F6 custom GRUB menu: diagnostics, chainload helper, power, `vtoyret` |
| `ventoy/theme/noctis/` | GRUB 2 theme: `theme.txt`, 1024x768 background, 9-slice selection pixmaps, 20 class icons |
| `ventoy/icons/` | Class icons for non-themed menu lookups |
| `ventoy/script/` | Auto-install templates: preseed, kickstart, autounattend.xml, cloud-init |
| `ventoy/plugin/extra.cfg` | Optional extension loaded by `ventoy_grub.cfg` |
| `optional/ventoy.json.examples` | Identity-aware merge examples for `menu_alias`, `menu_class`, `menu_tip`, `persistence`, `auto_install`, `exclusion` |

No auto-install or persistence rule is active by default — templates are inert until an ISO is mapped in `ventoy.json`.

## Build and install

```sh
pack/build.sh                       # generates PNGs, validates, writes tar.gz (+ zip)
pack/install.sh --root /mnt/ventoy  # merges ventoy.json, backs up prior config
pack/install.sh --root /mnt/ventoy --with-examples --force
```

Or extract the archive directly onto a mounted Ventoy data partition:

```sh
sudo mount /dev/sdX2 /mnt/ventoy
sudo tar -xzf ventoy-boot-pack-1.0.0.tar.gz -C /mnt/ventoy
sudo umount /mnt/ventoy
```

`install.sh` merges `ventoy.json` by identity (`lib/vjson.py`), preserving existing `menu_alias`/`persistence`/custom keys, and backs up `ventoy.json` and `ventoy_grub.cfg` with a UTC timestamp.

## Theme details

`theme.txt` uses GRUB's built-in font (no `.pf2` dependency). `menu_class` icon names map to `<theme>/icons/<class>.png`; classes shipped: ubuntu, mint, kali, debian, arch, fedora, rhel, suse, alpine, windows, vmware, proxmox, truenas, rescue, clonezilla, tails, linux, utility, power, back.

Ventoy menu key bindings: F1 help, F2 local disk browse, F5 tools, F6 custom menu (`ventoy_grub.cfg`), `e` edit boot entry.

## Validation

```sh
pack/tests/run.sh
```

Checks manifest, `ventoy.json` schema, optional examples JSON, theme file references, PNG headers/dimensions, GRUB brace/quote balance and `vtoyret`, XML well-formedness of `windows-unattended.xml`, and install/merge behavior on a synthetic volume.
