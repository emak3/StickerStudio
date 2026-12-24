#!/usr/bin/env python3
"""AltStore Classic用のソース（apps.json）を、できたIPAの中身から作る。

使い方: scripts/make-source.py <IPA> <GitHubのowner/repo> <出力先>

AltStoreは、ここに書いた権限とIPAの権限が違うとインストールを断る。食い違わないように、すべてIPAから読む。
"""
import datetime, json, pathlib, plistlib, subprocess, sys, tempfile, zipfile

ipa, repo, output = pathlib.Path(sys.argv[1]), sys.argv[2], pathlib.Path(sys.argv[3])
entitlements, privacy = set(), {}
with tempfile.TemporaryDirectory() as work:
    with zipfile.ZipFile(ipa) as archive:
        archive.extractall(work)
    app = next(pathlib.Path(work, "Payload").glob("*.app"))
    info = plistlib.loads((app / "Info.plist").read_bytes())
    for bundle in [app, *sorted(app.glob("PlugIns/*.appex"))]:
        signed = subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", bundle], check=True, capture_output=True).stdout
        entitlements |= plistlib.loads(signed).keys()
        details = plistlib.loads((bundle / "Info.plist").read_bytes())
        privacy |= {key: value for key, value in details.items() if key.endswith("UsageDescription")}

version = info["CFBundleShortVersionString"]
source = {
    "name": "Sticker Studio",
    "website": f"https://github.com/{repo}",
    "tintColor": "#FFCC00",
    "apps": [{
        "name": info["CFBundleDisplayName"],
        "bundleIdentifier": info["CFBundleIdentifier"],
        "developerName": repo.split("/")[0],
        "subtitle": "自分だけのスタンプを作るシール帳",
        "localizedDescription": "写真や文字からスタンプを作り、LINEとSignalのスタンプと一緒にシール帳へまとめます。iMessageとWhatsAppで使えます。",
        "iconURL": f"https://raw.githubusercontent.com/{repo}/main/docs/altstore/icon.png",
        "tintColor": "#FFCC00",
        "category": "photo-video",
        "versions": [{
            "version": version,
            "buildVersion": info["CFBundleVersion"],
            "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "downloadURL": f"https://github.com/{repo}/releases/download/v{version}/{ipa.name}",
            "size": ipa.stat().st_size,
            "minOSVersion": info["MinimumOSVersion"],
        }],
        "appPermissions": {"entitlements": sorted(entitlements), "privacy": privacy},
    }],
    "news": [],
}
output.write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
