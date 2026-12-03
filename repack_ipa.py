#!/usr/bin/env python3
"""
Inject CainiaoLite.dylib into a decrypted Cainiao iOS IPA, enable native iOS 26
Liquid Glass (UIDesignRequiresCompatibility = false), and repack the IPA.
"""

import argparse
import os
import plistlib
import re
import shutil
import struct
import subprocess
import tempfile

DYLIB_INSTALL_NAME = "@rpath/CainiaoLite.dylib"
LC_LOAD_DYLIB = 0xC
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_SEGMENT_64 = 0x19


def ios_minimum(binary: str) -> str:
    build_info = subprocess.check_output(
        ["xcrun", "vtool", "-arch", "arm64", "-show-build", binary], text=True
    )
    match = re.search(r"\bplatform IOS\s+minos ([\d.]+)", build_info)
    if not match:
        match = re.search(r"\bcmd LC_VERSION_MIN_IPHONEOS\s+cmdsize \d+\s+version ([\d.]+)", build_info)
    if not match:
        raise ValueError(f"No arm64 iOS deployment target found in {binary}")
    return match.group(1)


def inject_load_dylib(macho_path: str, dylib_name: str) -> None:
    with open(macho_path, "rb") as f:
        data = bytearray(f.read())

    magic, _cputype, _cpusubtype, _filetype, ncmds, sizeofcmds, _flags, _reserved = struct.unpack_from("<IIIIIIII", data, 0)
    if magic != 0xFEEDFACF:
        raise RuntimeError(f"Expected 64-bit little-endian Mach-O, got {hex(magic)}")

    off = 32
    first_sect_off = None
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd in (LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB):
            name_off = struct.unpack_from("<I", data, off + 8)[0]
            existing = data[off + name_off : data.find(b"\x00", off + name_off)].decode("utf-8", "ignore")
            if existing == dylib_name:
                print(f"[inject] Already contains {dylib_name}, skipping injection")
                return
        elif cmd == LC_SEGMENT_64:
            _, _, _, _, _, _, _, nsects, _ = struct.unpack_from("<16sQQQQIIII", data, off + 8)
            soff = off + 72
            for _ in range(nsects):
                _, _, _, _, sect_foff, _, _, _, _, _, _, _ = struct.unpack_from("<16s16sQQIIIIIIII", data, soff)
                if sect_foff > 0 and (first_sect_off is None or sect_foff < first_sect_off):
                    first_sect_off = sect_foff
                soff += 80
        off += cmdsize

    name_bytes = dylib_name.encode("utf-8") + b"\x00"
    raw_size = 24 + len(name_bytes)
    cmdsize = (raw_size + 7) & ~7
    pad_len = cmdsize - raw_size
    lc_bytes = (
        struct.pack("<IIIIII", LC_LOAD_DYLIB, cmdsize, 24, 2, 0x00010000, 0x00010000)
        + name_bytes
        + (b"\x00" * pad_len)
    )

    insert_off = 32 + sizeofcmds
    if first_sect_off is None or insert_off + cmdsize > first_sect_off:
        raise RuntimeError(
            f"Not enough Mach-O header padding: insert_off={insert_off}, cmdsize={cmdsize}, first_sect_off={first_sect_off}"
        )

    if any(b != 0 for b in data[insert_off : insert_off + cmdsize]):
        raise RuntimeError("Target Mach-O header padding is non-zero")

    data[insert_off : insert_off + cmdsize] = lc_bytes
    struct.pack_into("<II", data, 16, ncmds + 1, sizeofcmds + cmdsize)

    with open(macho_path, "wb") as f:
        f.write(data)
    print(
        f"[inject] Injected LC_LOAD_DYLIB '{dylib_name}' ({cmdsize} bytes) at offset {insert_off} "
        f"(padding left: {first_sect_off - insert_off - cmdsize} bytes)"
    )


def run(cmd: list[str], cwd: str | None = None) -> None:
    print("+", " ".join(cmd))
    subprocess.run(cmd, check=True, cwd=cwd)


def main() -> None:
    script_dir = os.path.dirname(os.path.abspath(__file__))
    parser = argparse.ArgumentParser(description="Inject CainiaoLite.dylib into a decrypted Cainiao IPA.")
    parser.add_argument("--ipa", required=True, help="Path to the decrypted source Cainiao .ipa")
    parser.add_argument(
        "--dylib",
        default=os.path.join(script_dir, "Build", "CainiaoLite.dylib"),
        help="Path to compiled CainiaoLite.dylib (default: ./Build/CainiaoLite.dylib)",
    )
    parser.add_argument(
        "--out",
        default=os.path.join(script_dir, "Build", "CainiaoLite_patched.ipa"),
        help="Output .ipa path (default: ./Build/CainiaoLite_patched.ipa)",
    )
    parser.add_argument("--keep-plugins", action="store_true", help="Keep PlugIns app extensions instead of removing them")
    args = parser.parse_args()

    src_ipa = os.path.abspath(args.ipa)
    dylib_path = os.path.abspath(args.dylib)
    out_ipa = os.path.abspath(args.out)

    if not os.path.isfile(src_ipa):
        raise SystemExit(f"Source IPA not found: {src_ipa}")
    if not os.path.isfile(dylib_path):
        raise SystemExit(f"Dylib not found: {dylib_path} (run ./build.sh first)")

    os.makedirs(os.path.dirname(out_ipa), exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="cainiaolite_") as work_dir:
        print(f"[1/6] Extracting {src_ipa} ...")
        run(["unzip", "-q", src_ipa, "-d", work_dir])

        payload_dir = os.path.join(work_dir, "Payload")
        apps = [d for d in os.listdir(payload_dir) if d.endswith(".app")] if os.path.isdir(payload_dir) else []
        if not apps:
            raise RuntimeError(f"No .app bundle found under {payload_dir}")
        app_dir = os.path.join(payload_dir, apps[0])

        print("[2/6] Cleaning stale signatures & App Store metadata ...")
        remove_list = ["SC_Info", "_CodeSignature"]
        if not args.keep_plugins:
            remove_list.insert(0, "PlugIns")
        for rel in remove_list:
            p = os.path.join(app_dir, rel)
            if os.path.exists(p):
                shutil.rmtree(p)
                print(f"  removed {rel}")
        for top in ["META-INF", "iTunesMetadata.plist", "iTunesArtwork"]:
            p = os.path.join(work_dir, top)
            if os.path.isdir(p):
                shutil.rmtree(p)
            elif os.path.isfile(p):
                os.remove(p)

        fw_dir = os.path.join(app_dir, "Frameworks")
        os.makedirs(fw_dir, exist_ok=True)
        for entry in os.listdir(fw_dir):
            ep = os.path.join(fw_dir, entry)
            if os.path.isdir(ep):
                for sub in ["_CodeSignature", "SC_Info"]:
                    sp = os.path.join(ep, sub)
                    if os.path.exists(sp):
                        shutil.rmtree(sp)

        print("[3/6] Enabling native iOS 26 Liquid Glass in Info.plist ...")
        plist_path = os.path.join(app_dir, "Info.plist")
        with open(plist_path, "rb") as f:
            pl = plistlib.load(f)
        old_val = pl.get("UIDesignRequiresCompatibility")
        pl["UIDesignRequiresCompatibility"] = False
        exec_name = pl.get("CFBundleExecutable")
        main_bin = os.path.join(app_dir, exec_name)
        minimums = [ios_minimum(main_bin), ios_minimum(dylib_path)]
        if pl.get("MinimumOSVersion"):
            minimums.append(pl["MinimumOSVersion"])
        pl["MinimumOSVersion"] = max(minimums, key=lambda version: tuple(map(int, version.split("."))))
        print(f"  MinimumOSVersion: {pl['MinimumOSVersion']}")
        print(f"  UIDesignRequiresCompatibility: {old_val} -> False")
        print(f"  CFBundleIdentifier preserved: {pl.get('CFBundleIdentifier')}")
        with open(plist_path, "wb") as f:
            plistlib.dump(pl, f, fmt=plistlib.FMT_BINARY)

        print("[4/6] Copying CainiaoLite.dylib and injecting LC_LOAD_DYLIB ...")
        shutil.copy2(dylib_path, os.path.join(fw_dir, "CainiaoLite.dylib"))
        inject_load_dylib(main_bin, DYLIB_INSTALL_NAME)

        print("[5/6] Ad-hoc signing Frameworks and app bundle ...")
        for entry in sorted(os.listdir(fw_dir)):
            ep = os.path.join(fw_dir, entry)
            if entry.endswith(".framework") or entry.endswith(".dylib"):
                run(["codesign", "--force", "--sign", "-", "--timestamp=none", ep])
        run(["codesign", "--force", "--sign", "-", "--timestamp=none", app_dir])

        print(f"[6/6] Packing IPA to {out_ipa} ...")
        if os.path.exists(out_ipa):
            os.remove(out_ipa)
        run(["zip", "-qry", out_ipa, "Payload"], cwd=work_dir)
        print(f"[DONE] Created {out_ipa} ({os.path.getsize(out_ipa) / (1024 * 1024):.2f} MB)")


if __name__ == "__main__":
    main()
