local kb = ns.KB
local wallTime = 100000
time = function() return wallTime end
ns.db = { enabled = true }
local listener
for _, f in ipairs(frames) do if f.events.CHAT_MSG_WHISPER then listener = f end end
assert(listener, "incoming whisper listener registered")
assert(not kb:HasUnseenWhispers(), "empty history has no unread indicator")
for i = 1, 6 do listener.scripts.OnEvent(listener, "CHAT_MSG_WHISPER", "message", "Player" .. i .. "-Realm") end
assert(#kb.recentWhisperers == 5 and kb.recentWhisperers[1] == "Player6-Realm" and kb.recentWhisperers[5] == "Player2-Realm")
listener.scripts.OnEvent(listener, "CHAT_MSG_WHISPER", "again", "Player3-Realm")
assert(#kb.recentWhisperers == 5 and kb.recentWhisperers[1] == "Player3-Realm")
assert(kb:HasUnseenWhispers(), "incoming whisper lights the icon")
local box = CreateFrame("EditBox", "ChatFrame1EditBox", UIParent)
box:SetText("draft")
box:SetAttribute("chatType", "SAY")
kb.target, kb.page, kb.sel = box, "letters", { 1, 1 }
kb:RunAction("whispers")
assert(kb.page == "whispers" and #kb:WhisperRows() == 6)
assert(not kb:HasUnseenWhispers(), "opening the list marks displayed senders seen")
listener.scripts.OnEvent(listener, "CHAT_MSG_WHISPER", "new", "New-Realm")
assert(kb:WhisperRows()[1][2].recipient == "Player3-Realm", "open selection stays stable")
assert(kb:HasUnseenWhispers(), "a new arrival outside the displayed snapshot remains unseen")
local invited
C_PartyInfo = { InviteUnit = function(name) invited = name end }
kb:SelectKey(1, 3)
kb:RunAction("select")
assert(invited == "Player3-Realm" and kb.page == "whispers")
kb:SelectKey(1, 2)
kb:RunAction("select")
assert(kb.page == "letters" and box:GetAttribute("tellTarget") == "Player3-Realm" and box:GetText() == "draft")
kb:RunAction("whispers")
kb:RunAction("close")
assert(kb.page == "letters" and box:GetText() == "draft", "Back preserves draft")
local saved = ns.db.recentWhisperers
kb.recentWhisperers = {}
listener.scripts.OnEvent(listener, "PLAYER_LOGIN")
assert(kb.recentWhisperers[1] == "New-Realm", "login restores saved senders")
assert(not kb:HasUnseenWhispers(), "seen state survives restoring saved history")
wallTime = wallTime + 14399
listener.scripts.OnEvent(listener, "CHAT_MSG_WHISPER", "refresh", "Player3-Realm")
wallTime = wallTime + 1
assert(#kb:RecentWhisperers() == 5, "entries exactly four hours old are retained")
wallTime = wallTime + 1
listener.scripts.OnUpdate(listener, 60)
assert(#kb.recentWhisperers == 1 and kb.recentWhisperers[1] == "Player3-Realm", "new message refreshes expiry; older senders are pruned")
assert(#ns.db.recentWhisperers == 1, "expired senders also removed from saved variables")
assert(kb:HasUnseenWhispers(), "another whisper from a seen sender lights the icon again")
wallTime = wallTime + 14400
kb:RunAction("whispers")
assert(#kb.recentWhisperers == 0 and #kb:WhisperRows() == 2, "expired history shows the empty picker")
assert(not kb:HasUnseenWhispers(), "expired whispers cannot light the icon")
print("Recent whisper picker checks passed")
