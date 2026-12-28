#!/usr/bin/env python3
"""Create a minimal ISO 9660 image with PVD + El Torito boot record for tests."""
import sys

def make(path, volume_id, bootable=True, size=40960):
    vol = volume_id.encode("ascii", "replace").ljust(32, b" ")[:32]
    buf = bytearray(size)
    # Primary Volume Descriptor at sector 16 (offset 32768)
    pvd = bytearray(2048)
    pvd[0] = 1
    pvd[1:6] = b"CD001"
    pvd[6] = 1
    pvd[8:40] = b"LINUX".ljust(32, b" ")
    pvd[40:72] = vol
    buf[32768:34816] = pvd
    # Boot Record Volume Descriptor at sector 17 (offset 34952)
    if bootable:
        br = bytearray(2048)
        br[0] = 0
        br[1:6] = b"CD001"
        br[7:31] = b"EL TORITO SPECIFICATION"
        buf[34952:37000] = br
    with open(path, "wb") as fh:
        fh.write(buf)


if __name__ == "__main__":
    make(sys.argv[1], sys.argv[2], bootable=(len(sys.argv) < 4 or sys.argv[3] != "noboot"))
