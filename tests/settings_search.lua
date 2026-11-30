local checks = 0
local function check(v, msg) checks = checks + 1 assert(v, msg) end
local function forbidden() error("native Settings code executed") end
Emit("ADDON_LOADED", "EnhancedBlizzardGamepad")
Emit("PLAYER_LOGIN")
local panel = CreateFrame("Frame", "SettingsPanel", UIParent)
local box = CreateFrame("EditBox", nil, panel)
panel.SearchBox = box
box:SetText("sound")
box.Insert, box.SetCursorPosition, box.SetFocus, box.ClearFocus = forbidden, forbidden, forbidden, forbidden
local nativeChanges = 0
box:SetScript("OnTextChanged", function() nativeChanges = nativeChanges + 1 end)
box:SetScript("OnEnterPressed", forbidden)
local nativeSetText = box.SetText
box.SetText = forbidden
panel.OnSearchTextChanged, panel.DisplayLayout, panel.OpenToCategory = forbidden, forbidden, forbidden
local audio = { ID = 1, name = "Audio", GetName = forbidden }
local social = { ID = 2, name = "Social" }
local init = { data = { name = "Sound volume", setting = { GetName = forbidden } },
    searchTags = { "Music", "LOUDNESS" }, ShouldShow = forbidden, GetName = forbidden,
    shownPredicates = { forbidden } }
local layout = { initializers = { init } }
panel.categoryLayouts = { [audio] = layout, [social] = { initializers = {} } }
panel.modified = {}
local opened
C_SettingsUtil = { OpenSettingsPanel = function(id, name) opened = { id, name } end }
local input = ns.Input
check(input.IsSettingsSearch(box) and input.Allows(box), "only real Settings search is adapted")
local nested = CreateFrame("Frame", nil, panel)
local number = CreateFrame("EditBox", nil, nested)
nested.SearchBox = number
check(not input.IsSettingsSearch(number) and not input.Allows(number), "nested numeric settings cannot enter generic writer")
local addonBox = CreateFrame("EditBox", "UnrelatedSearch", UIParent)
check(input.Allows(addonBox), "unrelated addon fields still work")
ns.ShowKeyboard(true, box)
local kb, search = ns.KB, ns.SettingsSearch
check(kb.frame:IsShown() and kb.target == box, "Settings search opens on actual focus target")
kb:Insert("s")
kb:Backspace()
kb:MoveCaret(-1)
kb:MoveCaret(1)
check(search.Target(box):GetText() == "sound" and box:GetText() == "sound", "editing and cursor movement stay in owned buffer")
check(nativeChanges == 0, "addon editing never runs native text-change handlers")
kb:DeleteWord()
check(search.Target(box):GetText() == "", "delete word edits owned query")
kb:Insert("music")
kb:Submit()
check(kb.page == "settingsresults" and #kb.settingsResults == 1, "submit searches static tags locally")
check(kb.settingsResults[1].categoryID == 1 and not opened, "search never opens or renders native settings")
check(init.data.name == "Sound volume" and layout.initializers[1] == init and not init.ebgIgnore, "snapshot leaves native data untouched")
kb:PressKey(kb.rows[1][1])
check(opened[1] == 1 and opened[2] == "Sound volume" and not kb.frame:IsShown(), "selection uses only engine API and dismisses keyboard")
ns.ShowKeyboard(true, box)
kb:RunAction("clearsearch")
check(search.Target(box):GetText() == "" and box:GetText() == "sound", "clear never clears native field")
kb:Insert("audio volume")
kb:Submit()
check(#kb.settingsResults == 1, "multiple words match across category and setting name")
kb:RunAction("close")
check(kb.page == "letters" and kb.frame:IsShown() and search.Target(box):GetText() == "audio volume", "Back preserves query for editing")
nativeSetText(box, "social")
kb:RefreshPreview()
check(search.Target(box):GetText() == "social", "physical typing supersedes cached query")
kb:Submit()
check(#kb.settingsResults == 1 and kb.settingsResults[1].scrollName == nil, "category itself is searchable")
nativeSetText(box, "")
kb:RefreshPreview()
check(kb.page == "letters" and search.Target(box):GetText() == "", "native clear invalidates stale results")
for i = 1, 18 do layout.initializers[#layout.initializers + 1] = { data = { name = "Volume " .. i } } end
kb:Insert("volume")
kb:Submit()
check(kb.settingsPages == 3 and #kb.rows == 9, "results paginate eight per page")
kb:RunAction("settingsnext")
check(kb.settingsPage == 2, "next page")
kb:RunAction("settingsprev")
check(kb.settingsPage == 1, "previous page")
kb.frame:GetScript("OnGamePadButtonDown")(kb.frame, "PADRSHOULDER")
kb.frame:GetScript("OnGamePadButtonUp")(kb.frame, "PADRSHOULDER")
check(kb.settingsPage == 2, "right shoulder pages results instead of moving query cursor")
kb:Backspace()
check(kb.page == "letters", "editing from results invalidates old list")
search.Target(box):SetText("[no match%")
kb:Submit()
check(#kb.settingsResults == 0 and kb.rows[1][1].action == "letters", "literal punctuation and empty results")
box:GetScript("OnTextChanged")(box)
kb:RefreshPreview()
check(search.Target(box):GetText() == "" and kb.page == "letters", "native clearing an already empty field still resets addon query")
local oldOpen = C_SettingsUtil.OpenSettingsPanel
C_SettingsUtil.OpenSettingsPanel = forbidden
check(not search.Open({ categoryID = 1 }), "API errors retain the search UI")
check(kb.frame:IsShown(), "failed navigation keeps keyboard")
C_SettingsUtil.OpenSettingsPanel = oldOpen
opened = nil
combat = true
check(not search.Open({ categoryID = 1 }) and not opened, "combat blocks navigation")
combat = false
panel.modified.pending = true
check(not search.Open({ categoryID = 1 }) and not opened, "navigation preserves unapplied changes")
panel.modified.pending = nil
-- Duplicate mirrored labels are not extra results; result data is copied.
local mirror = { ID = 3, name = "Accessibility" }
local mirroredLayout = { initializers = { init } }
init.searchIgnoredLayouts = { mirroredLayout }
panel.categoryLayouts[mirror] = mirroredLayout
local results = search.Find("music")
check(#results == 1, "mirrored initializers ignored")
results[1].name = "Changed"
check(init.data.name == "Sound volume", "results do not alias native initializer")
panel:Hide()
kb.frame:GetScript("OnUpdate")(kb.frame, 0.1)
check(not kb.frame:IsShown(), "closing native Settings closes search")
panel:Show()
ns.ShowKeyboard(true, box)
ns.OnTargetFocused(number)
check(not kb.frame:IsShown(), "focus on a numeric setting hands control back")
C_SettingsUtil = nil
check(not input.Allows(box), "missing engine API cannot fall back to native writer")
ns.ShowKeyboard(true, box)
check(not kb.frame:IsShown(), "missing adapter prevents manual opening")
C_SettingsUtil = { OpenSettingsPanel = oldOpen }
panel.categoryLayouts = nil
check(not input.Allows(box), "missing registry cannot fall back to native writer")
print("Settings search checks: " .. checks)
