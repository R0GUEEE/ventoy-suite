#!/usr/bin/env python3
"""Aggregate QEMU harness results into JSON, JUnit XML and a text summary."""
import glob
import json
import os
import sys
import xml.etree.ElementTree as ET


def main():
    out = sys.argv[1]
    fmt = sys.argv[2] if len(sys.argv) > 2 else "text"
    results = []
    for path in sorted(glob.glob(os.path.join(out, "*", "result.json"))):
        results.append(json.load(open(path, encoding="utf-8")))
    passed = sum(1 for r in results if r["status"] == "PASS")
    failed = len(results) - passed
    summary = {"total": len(results), "passed": passed, "failed": failed, "results": results}
    if fmt == "json":
        print(json.dumps(summary, indent=2))
    elif fmt == "junit":
        suite = ET.Element("testsuite", {"name": "ventoy-qemu", "tests": str(len(results)),
                                         "failures": str(failed), "errors": "0"})
        for r in results:
            tc = ET.SubElement(suite, "testcase", {"name": r["profile"],
                                                   "time": str(r.get("seconds", 0))})
            if r["status"] != "PASS":
                fail = ET.SubElement(tc, "failure", {"message": "assertions failed"})
                fail.text = "failures=%s qemu_rc=%s log=%s" % (
                    r.get("failures"), r.get("qemu_rc"), r.get("serial_log"))
        ET.indent(suite, space="  ")
        print('<?xml version="1.0" encoding="utf-8"?>')
        print(ET.tostring(suite, encoding="unicode"))
    else:
        print("%-20s %-6s %-6s %s" % ("PROFILE", "STATUS", "MATCH", "LOG"))
        for r in results:
            print("%-20s %-6s %-6s %s" % (r["profile"], r["status"],
                                          r.get("expect_matched", 0), r.get("serial_log", "-")))
        print("\n%d passed, %d failed" % (passed, failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
