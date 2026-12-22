#!/usr/bin/env python3
"""Remove pip's vendored pkg_resources and its setuptools SBOM entry.

pip vendors pkg_resources from setuptools 70.3.0 and lists that release in
pip/_vendor/bom.cdx.json, so image scanners report CVE-2025-47273,
CVE-2026-59890 and GHSA-xmj3-9gf7-h52w on every image. pip cannot move to a
fixed setuptools (pkg_resources was removed in setuptools 82) and upstream
declined to change the SBOM: https://github.com/pypa/pip/issues/14318

On Python 3.11 and later pip reads installed packages with importlib.metadata
and imports pkg_resources only for its deprecated backend, selected with
_PIP_USE_IMPORTLIB_METADATA=0. With pkg_resources gone that setting fails with
ImportError. Upstream plans to drop the backend in
https://github.com/pypa/pip/issues/13317; this script becomes a no-op once a
pip release no longer vendors setuptools.

Only a pip whose SBOM lists the exact pin below is changed, so a new pin is
still reported by scanners until someone checks it. The RPM-owned pip on EL
images has no SBOM and is left alone.
"""
import glob
import json
import os
import shutil

SETUPTOOLS_PIN = "setuptools==70.3.0"
SETUPTOOLS_REF = "pkg:pypi/setuptools@70.3.0"
PATTERNS = (
    "/usr/lib*/python3*/*-packages/pip/_vendor",
    "/usr/local/lib*/python3*/*-packages/pip/_vendor",
)


def load_bom(path):
    """Return the parsed SBOM, or None if it does not list SETUPTOOLS_REF."""
    if not os.path.isfile(path):
        return None
    with open(path, encoding="utf-8") as fd:
        bom = json.load(fd)
    if not any(comp.get("bom-ref") == SETUPTOOLS_REF for comp in bom.get("components", [])):
        return None
    return bom


def write_bom(path, bom):
    """Write bom to path without the SETUPTOOLS_REF component and references."""
    bom["components"] = [comp for comp in bom["components"] if comp.get("bom-ref") != SETUPTOOLS_REF]
    dependencies = []
    for dep in bom.get("dependencies", []):
        if dep.get("ref") == SETUPTOOLS_REF:
            continue
        if "dependsOn" in dep:
            dep["dependsOn"] = [ref for ref in dep["dependsOn"] if ref != SETUPTOOLS_REF]
        dependencies.append(dep)
    bom["dependencies"] = dependencies
    with open(path, "w", encoding="utf-8") as fd:
        json.dump(bom, fd, indent=2)
        fd.write("\n")


def drop_pin(path):
    """Remove the SETUPTOOLS_PIN line from pip's vendor.txt."""
    if not os.path.isfile(path):
        return
    with open(path, encoding="utf-8") as fd:
        lines = fd.readlines()
    with open(path, "w", encoding="utf-8") as fd:
        fd.writelines(line for line in lines if line.strip() != SETUPTOOLS_PIN)


def main():
    """Strip pkg_resources from every pip under /usr that vendors SETUPTOOLS_PIN."""
    for pattern in PATTERNS:
        for vendor in sorted(glob.glob(pattern)):
            bom_path = os.path.join(vendor, "bom.cdx.json")
            bom = load_bom(bom_path)
            if bom is None:
                continue
            shutil.rmtree(os.path.join(vendor, "pkg_resources"), ignore_errors=True)
            drop_pin(os.path.join(vendor, "vendor.txt"))
            write_bom(bom_path, bom)
            print(f"Removed pkg_resources ({SETUPTOOLS_PIN}) from {vendor}")


if __name__ == "__main__":
    main()
