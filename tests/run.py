"""Run with Python + lupa (Lua 5.1); no game or account access required."""
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

if len(sys.argv) > 1:
    sys.path.insert(0, sys.argv[1])
from lupa.lua51 import LuaRuntime

root = Path(__file__).resolve().parents[1]
ui = {"ui": "http://www.blizzard.com/wow/ui/"}
health_template = ET.parse(root / "Healer.xml").getroot().find("ui:StatusBar", ui)
mask = health_template.find(".//ui:MaskTexture", ui)
anchors = mask.findall("ui:Anchors/ui:Anchor", ui)
assert mask.find("ui:MaskedTextures/ui:MaskedTexture", ui).get("childKey") == "Fill"
assert "Healer.xml" in (root / "EnhancedBlizzardGamepad.toc").read_text().split("Healer.lua")[0]
assert ET.parse(root / "Bindings.xml").getroot().find("Binding[@name='CLICK EBGHealerToggle:Direct']") is not None

def load_host():
    lua = LuaRuntime(unpack_returned_tuples=True)
    for path in root.glob("*.lua"):
        lua.execute("assert(loadstring(...))", path.read_text(encoding="utf-8"))
    lua.execute((root / "tests/mock.lua").read_text(encoding="utf-8"))
    # Materialize the real XML's texture/mask wiring in the headless host.
    # This checks loading/geometry; it cannot reproduce the client's renderer.
    lua.execute("""
        local template, atlas, horizontal, vertical, x1, y1, x2, y2 = ...
        local create = CreateFrame
        function CreateFrame(kind, name, parent, inherited)
            local frame = create(kind, name, parent, inherited)
            if inherited == template then
                frame.Fill = frame:CreateTexture()
                frame.Fill:SetTexture("Interface\\\\Buttons\\\\WHITE8X8")
                frame.Mask = frame:CreateMaskTexture()
                frame.Mask:SetAtlas(atlas)
                frame.Mask.horizontalWrap, frame.Mask.verticalWrap = horizontal, vertical
                frame.Mask:SetPoint("TOPLEFT", frame, "TOPLEFT", x1, y1)
                frame.Mask:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", x2, y2)
                frame.Fill:AddMaskTexture(frame.Mask)
            end
            return frame
        end
    """, health_template.get("name"), mask.get("atlas"), mask.get("hWrapMode"), mask.get("vWrapMode"),
        *[int(anchor.get(axis)) for anchor in anchors for axis in ("x", "y")])
    ns = lua.table()
    for name in ["Core", "Layouts", "Skin", "Glyphs", "Healer", "HealerTest", "TextSafety", "SettingsSearch", "Inventory", "FocusTracker", "Keyboard", "AuctionFilters", "AuctionData", "AuctionatorScan", "AuctionStyle", "AuctionTransactions", "AuctionTradeUI", "AuctionHouse"]:
        lua.execute((root / (name + ".lua")).read_text(encoding="utf-8"), "EnhancedBlizzardGamepad", ns)
    lua.globals().ns = ns
    return lua

lua = load_host()
lua.execute((root / "tests/whispers.lua").read_text(encoding="utf-8"))
print(lua.globals().messages[len(lua.globals().messages)])
lua = load_host()
lua.execute((root / "tests/healer.lua").read_text(encoding="utf-8"))
print(lua.globals().messages[len(lua.globals().messages)])
lua = load_host()
lua.execute((root / "tests/auctionator.lua").read_text(encoding="utf-8"))
print(lua.globals().messages[len(lua.globals().messages)])
lua = load_host()
lua.execute((root / "tests/settings_search.lua").read_text(encoding="utf-8"))
print(lua.globals().messages[len(lua.globals().messages)])
lua = load_host()
lua.execute((root / "tests/regression.lua").read_text(encoding="utf-8"))
print(lua.globals().messages[len(lua.globals().messages)])
lua.execute((root / "tests/transactions.lua").read_text(encoding="utf-8"))
print(lua.globals().messages[len(lua.globals().messages)])
print("Lua 5.1: all addon files parsed; regression checks passed.")
