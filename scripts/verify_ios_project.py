import json
import os
import plistlib
import re
import struct

IOS_ROOT = r"c:\hoanganhduc\app_dalam\chess\ios"

EXPECTED_SWIFT_FILES = [
    "DuckChessLive/Sources/App/AppDelegate.swift",
    "DuckChessLive/Sources/App/SceneDelegate.swift",
    "DuckChessLive/Sources/Model/LiveContracts.swift",
    "DuckChessLive/Sources/Model/SettingsStore.swift",
    "DuckChessLive/Sources/Chess/ChessPosition.swift",
    "DuckChessLive/Sources/Chess/OpeningBook.swift",
    "DuckChessLive/Sources/Chess/GameStateTracker.swift",
    "DuckChessLive/Sources/Engine/MoveQualityClassifier.swift",
    "DuckChessLive/Sources/Engine/FallbackTacticalEngine.swift",
    "DuckChessLive/Sources/Engine/StockfishEngineService.swift",
    "DuckChessLive/Sources/Vision/CieLabConverter.swift",
    "DuckChessLive/Sources/Vision/ImagePixelBuffer.swift",
    "DuckChessLive/Sources/Vision/GeometricArrowMask.swift",
    "DuckChessLive/Sources/Vision/UniversalPiecePriors.swift",
    "DuckChessLive/Sources/Vision/BoardDetector.swift",
    "DuckChessLive/Sources/Vision/DuckVisionEngine.swift",
    "DuckChessLive/Sources/Overlay/PieceVectorRenderer.swift",
    "DuckChessLive/Sources/Overlay/BoardOverlayUIView.swift",
    "DuckChessLive/Sources/Overlay/FloatingHudUIView.swift",
    "DuckChessLive/Sources/PiP/LoopbackFrameReceiver.swift",
    "DuckChessLive/Sources/PiP/PiPController.swift",
    "DuckChessLive/Sources/UI/SettingsSheetViewController.swift",
    "DuckChessLive/Sources/UI/LiveMainViewController.swift",
    "DuckChessBroadcastExtension/SampleHandler.swift",
]

FORBIDDEN_STALE_SYMBOLS = [
    "hudDidToggleEditRegion",
    "hudDidTapFlipOrientation",
    "shouldForceResync",
    "setEditMode",
]


def check_balanced_delimiters(source: str, rel_path: str):
    i = 0
    n = len(source)
    stack = []
    pairs = {"(": ")", "[": "]", "{": "}"}
    closing = {")": "(", "]": "[", "}": "{"}
    line = 1
    while i < n:
        ch = source[i]
        if ch == "\n":
            line += 1
            i += 1
        elif ch == "/" and i + 1 < n and source[i + 1] == "/":
            while i < n and source[i] != "\n":
                i += 1
        elif ch == "/" and i + 1 < n and source[i + 1] == "*":
            i += 2
            while i + 1 < n and not (source[i] == "*" and source[i + 1] == "/"):
                if source[i] == "\n":
                    line += 1
                i += 1
            i += 2
        elif ch == '"':
            i += 1
            while i < n and source[i] != '"':
                if source[i] == "\\" and i + 1 < n:
                    i += 2
                else:
                    if source[i] == "\n":
                        line += 1
                    i += 1
            i += 1
        elif ch in pairs:
            stack.append((ch, line))
            i += 1
        elif ch in closing:
            if not stack or stack[-1][0] != closing[ch]:
                raise AssertionError(f"{rel_path}:{line}: Unmatched '{ch}'")
            stack.pop()
            i += 1
        else:
            i += 1
    if stack:
        ch, ln = stack[-1]
        raise AssertionError(f"{rel_path}:{ln}: Unclosed '{ch}'")


def read_png_size(path: str):
    with open(path, "rb") as f:
        data = f.read(24)
    assert data[:8] == b"\x89PNG\r\n\x1a\n", f"Invalid PNG header: {path}"
    w, h = struct.unpack(">II", data[16:24])
    return w, h


def verify_builtin_theme_bin(bin_path: str):
    assert os.path.isfile(bin_path), f"Missing built-in theme bank: {bin_path}"
    with open(bin_path, "rb") as f:
        raw = f.read()
    assert raw[:4] == b"DCBT", "Invalid DCBT header"
    ver, theme_count = struct.unpack(">HH", raw[4:8])
    assert ver == 1 and theme_count == 3, f"Unexpected version/count: {ver}, {theme_count}"
    pos = 8
    vec_len = 2 * 36 * 36
    for t in range(theme_count):
        _ori, class_count = struct.unpack(">BB", raw[pos : pos + 2])
        pos += 2
        assert class_count == 13, f"Theme {t} expected 13 classes, got {class_count}"
        for _c in range(class_count):
            _ch, vec_count = struct.unpack(">BB", raw[pos : pos + 2])
            pos += 2
            assert 1 <= vec_count <= 4
            pos += vec_count * vec_len * 2
    assert pos == len(raw), f"Trailing/truncated bytes in DCBT: pos={pos}, len={len(raw)}"


def main():
    print("=== 1. Verifying Swift Sources & v1.8 Cross-File Contracts ===")
    sources = {}
    for rel in EXPECTED_SWIFT_FILES:
        p = os.path.join(IOS_ROOT, rel)
        assert os.path.isfile(p), f"Missing Swift file: {rel}"
        with open(p, "r", encoding="utf-8") as f:
            txt = f.read()
        assert len(txt.strip()) > 100, f"Empty/too-short Swift file: {rel}"
        assert "package com." not in txt, f"Kotlin leakage in {rel}"
        assert not re.search(r"^\s*fun\s+", txt, re.M), f"Kotlin 'fun' leakage in {rel}"
        for sym in FORBIDDEN_STALE_SYMBOLS:
            assert sym not in txt, f"Stale v1.2 symbol '{sym}' found in {rel}"
        check_balanced_delimiters(txt, rel)
        sources[rel] = txt
    print(f"OK: {len(EXPECTED_SWIFT_FILES)}/{len(EXPECTED_SWIFT_FILES)} Swift files balanced, clean, and free of stale v1.2 symbols.")

    # Verify v1.8 parity features exist in corresponding Swift modules
    assert "inferHomeCastlingMask" in sources["DuckChessLive/Sources/Chess/ChessPosition.swift"]
    assert "matchesMoveGeometry" in sources["DuckChessLive/Sources/Chess/ChessPosition.swift"]
    assert "case premoveQueued" in sources["DuckChessLive/Sources/Chess/GameStateTracker.swift"]
    assert "correctTurnFromHighlight" in sources["DuckChessLive/Sources/Chess/GameStateTracker.swift"]
    assert "shouldAutoResync" in sources["DuckChessLive/Sources/Chess/GameStateTracker.swift"]
    assert "singleHighlightSquare" in sources["DuckChessLive/Sources/Vision/DuckVisionEngine.swift"]
    assert "repairToLegalChessBoard" in sources["DuckChessLive/Sources/Vision/DuckVisionEngine.swift"]
    assert "maskedShiftSearchMse" in sources["DuckChessLive/Sources/Vision/DuckVisionEngine.swift"]
    assert "loadBuiltInThemeProfiles" in sources["DuckChessLive/Sources/Vision/DuckVisionEngine.swift"]
    assert "awaitingReadyOk" in sources["DuckChessLive/Sources/Engine/StockfishEngineService.swift"]
    assert "toggleOpeningDropdown" in sources["DuckChessLive/Sources/Overlay/FloatingHudUIView.swift"]
    assert "♔ Trắng:" in sources["DuckChessLive/Sources/Overlay/FloatingHudUIView.swift"]
    assert "♚ Đen:" in sources["DuckChessLive/Sources/Overlay/FloatingHudUIView.swift"]
    assert "maxSquareDiff48" in sources["DuckChessLive/Sources/UI/LiveMainViewController.swift"]
    assert "resolveSyncTurn" in sources["DuckChessLive/Sources/UI/LiveMainViewController.swift"]
    print("OK: All Android v1.8 architectural features verified in iOS Swift sources.")

    print("=== 2. Verifying OpeningBook Parity ===")
    ob = sources["DuckChessLive/Sources/Chess/OpeningBook.swift"]
    for key in ["italian", "colle_system", "alien_gambit", "bongcloud", "dog_gambit", "accelerated_dragon", "stafford", "budapest"]:
        assert f'"{key}"' in ob, f"Missing opening key {key} in OpeningBook.swift"
    print("OK: OpeningBook.swift contains all White & Black openings + 3 red warning openings.")

    print("=== 3. Verifying Stockfish WASM/JS & Built-In Multi-Theme Bank Assets ===")
    eng_dir = os.path.join(IOS_ROOT, "DuckChessLive/Resources/Engine")
    for fn in ["engine-worker.html", "stockfish.wasm.js", "stockfish.js", "stockfish.wasm"]:
        fp = os.path.join(eng_dir, fn)
        assert os.path.isfile(fp) and os.path.getsize(fp) > 200, f"Missing engine asset: {fn}"
    with open(os.path.join(eng_dir, "stockfish.wasm"), "rb") as f:
        assert f.read(4) == b"\x00asm", "stockfish.wasm invalid WASM header"
    verify_builtin_theme_bin(os.path.join(IOS_ROOT, "DuckChessLive/Resources/Vision/duckchess_builtin_themes.bin"))
    print("OK: Stockfish WASM + WASM loader + ASM.js fallback + 3-Theme DCBT Vision bank verified.")

    print("=== 4. Verifying AppIcons & Assets.xcassets ===")
    icon_dir = os.path.join(IOS_ROOT, "DuckChessLive/Assets.xcassets/AppIcon.appiconset")
    with open(os.path.join(icon_dir, "Contents.json"), "r", encoding="utf-8") as f:
        contents = json.load(f)
    for img in contents["images"]:
        fn = img["filename"]
        scale = int(img["scale"].replace("x", ""))
        base_sz = float(img["size"].split("x")[0])
        expected_px = round(base_sz * scale)
        w, h = read_png_size(os.path.join(icon_dir, fn))
        assert w == expected_px and h == expected_px, f"{fn} is {w}x{h}, expected {expected_px}x{expected_px}"
    print(f"OK: All {len(contents['images'])} AppIcon PNGs match Contents.json dimensions.")

    print("=== 5. Verifying Info.plist (Portrait + v2.3 + Strict ATS) & XcodeGen Specs ===")
    with open(os.path.join(IOS_ROOT, "DuckChessLive/Info.plist"), "rb") as f:
        main_plist = plistlib.load(f)
    assert main_plist["CFBundleShortVersionString"] == "2.3"
    assert main_plist["CFBundleVersion"] == "23"
    assert main_plist["UISupportedInterfaceOrientations"] == ["UIInterfaceOrientationPortrait"]
    ats = main_plist.get("NSAppTransportSecurity", {})
    assert ats.get("NSAllowsArbitraryLoads") is False, "ATS must enforce strict HTTPS (NSAllowsArbitraryLoads = False)"
    assert "NSAllowsArbitraryLoadsInWebContent" not in ats, "Must not allow arbitrary cleartext WebContent"

    with open(os.path.join(IOS_ROOT, "DuckChessBroadcastExtension/Info.plist"), "rb") as f:
        ext_plist = plistlib.load(f)
    assert ext_plist["CFBundleShortVersionString"] == "2.3"
    assert ext_plist["CFBundleVersion"] == "23"

    for yml_name in ["project.yml", "project-free.yml"]:
        with open(os.path.join(IOS_ROOT, yml_name), "r", encoding="utf-8") as f:
            yml = f.read()
        assert 'MARKETING_VERSION: "2.3"' in yml, f"{yml_name} missing MARKETING_VERSION 2.3"
        assert "DuckChessLive/Resources/Vision" in yml, f"{yml_name} missing Vision resource folder"
        assert "DuckChessLive/Resources/Engine" in yml, f"{yml_name} missing Engine resource folder"

    assert "verifyCachedRegion" in sources["DuckChessLive/Sources/Vision/BoardDetector.swift"]
    assert "recognizeBestOrientation" in sources["DuckChessLive/Sources/Vision/DuckVisionEngine.swift"]
    assert "Skill Level" in sources["DuckChessLive/Sources/Engine/StockfishEngineService.swift"]
    assert "promotionBadgeLabel" in sources["DuckChessLive/Sources/Model/LiveContracts.swift"]
    assert "isSensitiveAuthUrl" in sources["DuckChessLive/Sources/UI/LiveMainViewController.swift"]

    assert os.path.isfile(os.path.join(IOS_ROOT, ".github/workflows/build-ios-ipa.yml"))
    print("OK: All plists (Portrait + v2.3 + Strict ATS), XcodeGen specs, and GitHub Actions workflow verified.")
    print("ALL IOS v2.3 CHECKS PASSED 100%!")


if __name__ == "__main__":
    main()
