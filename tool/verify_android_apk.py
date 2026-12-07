"""Check the Android APK contains its native Flutter plugin registrar."""

import argparse
import json
import struct
import zipfile


def dex_classes(data):
    if not data.startswith(b"dex\n"):
        raise ValueError("Unsupported DEX format")
    count, offset = struct.unpack_from("<II", data, 56)
    strings = []
    for index in range(count):
        position = struct.unpack_from("<I", data, offset + index * 4)[0]
        while data[position] & 128:
            position += 1
        position += 1
        strings.append(data[position:data.index(0, position)].decode("utf-8", "replace"))
    count, offset = struct.unpack_from("<II", data, 64)
    types = [
        strings[struct.unpack_from("<I", data, offset + index * 4)[0]]
        for index in range(count)
    ]
    count, offset = struct.unpack_from("<II", data, 96)
    return {
        types[struct.unpack_from("<I", data, offset + index * 32)[0]]
        for index in range(count)
    }


def verify(apk_path):
    with zipfile.ZipFile(apk_path) as apk:
        corrupt = apk.testzip()
        if corrupt is not None:
            raise ValueError(f"Corrupt APK entry: {corrupt}")
        classes = set()
        for name in apk.namelist():
            if name.startswith("classes") and name.endswith(".dex"):
                classes.update(dex_classes(apk.read(name)))
        registrar = "Lio/flutter/plugins/GeneratedPluginRegistrant;"
        if registrar not in classes:
            raise ValueError("Missing native Flutter GeneratedPluginRegistrant class")
        required = {"lib/arm64-v8a/libapp.so", "lib/arm64-v8a/libmpv.so"}
        if not required.issubset(apk.namelist()):
            raise ValueError("Missing required arm64 runtime libraries")
        return {"zip_integrity_ok": True, "native_plugin_registrar": True,
                "dex_classes": len(classes)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk")
    args = parser.parse_args()
    try:
        print(json.dumps(verify(args.apk)))
    except (ValueError, OSError, zipfile.BadZipFile) as error:
        parser.exit(1, f"APK verification failed: {error}\n")
