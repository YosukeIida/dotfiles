# /// script
# requires-python = ">=3.11"
# dependencies = ["cryptography"]
# ///
import gzip
import hashlib
import json
import os
import sys
from pathlib import Path

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

MAGIC = b"RAYCFG3\n"


def decrypt(raw, password):
    if not raw.startswith(MAGIC):
        sys.exit("Error: Raycast 2系の .rayconfig ではない")
    header_end = 12 + int.from_bytes(raw[8:12], "little")
    encryption = json.loads(gzip.decompress(raw[12:header_end]))["encryption"]
    key = hashlib.scrypt(
        password.encode(), salt=bytes.fromhex(encryption["salt"]), n=2**14, r=8, p=1, dklen=32
    )
    try:
        body = AESGCM(key).decrypt(bytes.fromhex(encryption["iv"]), raw[header_end:], None)
    except InvalidTag:
        sys.exit("Error: 復号できない（パスワードが違うか，ファイルが壊れている）")
    return json.loads(gzip.decompress(body) if body.startswith(b"\x1f\x8b") else body)


def pick(item, *keys):
    return {key: item[key] for key in keys if key in item}


def extract(data):
    settings = data["settings"]
    commands = [
        pick(command, "id", "enabled", "alias", "macosHotkey")
        for command in settings["commands"]
        if command.get("alias") or command.get("macosHotkey") or not command["enabled"]
    ]
    extensions = {
        extension["id"]: pick(extension, "enabled", "meta") for extension in settings["internalExtensions"]
    }
    for key in ("location", "locationPlace"):
        extensions["e:r:raycast-core"]["meta"].pop(key, None)
    return {
        "general": settings["general"],
        "commands": sorted(commands, key=lambda command: command["id"]),
        "internalExtensions": extensions,
        "nodeExtensions": [pick(e, "uuid", "name", "author") for e in data["nodeExtensions"]["extensions"]],
        "quicklinks": [pick(q, "name", "link") for q in data["quicklinks"]["quicklinks"]],
    }


source, target = map(Path, sys.argv[1:])
result = extract(decrypt(source.read_bytes(), os.environ["RAYCAST_EXPORT_PW"]))
target.write_text(json.dumps(result, indent=2, ensure_ascii=False, sort_keys=True) + "\n")
