local lib = assert(arg[1])
local make = dofile(lib .. "/../tests/widget_fixture.lua")
local new = dofile(lib .. "/game_messages.lua")
local generation, clock = 0, 0
local hooks, bp_supported = {}, false
local box_path = "/Game/Blueprints/UI/Popups/UI_MessageBox.UI_MessageBox_C:ShowMessageBox"
local tip_path = "/Game/Blueprints/UI/Popups/Tips/UI_Tips.UI_Tips_C:ShowTip"
local tools_path = "/Script/DSGame.DSTools:ShowTip"
local function register(path, pre, post)
    if path:match("^/Game/") and not bp_supported then error("unloaded") end
    hooks[path] = post or pre
    return 1, 2
end
local ui = make.widget({m_TipsWidget = make.tips()})
function FindFirstOf(name) assert(name == "DSGameInstanceSubsystem"); return ui end
local capture = new(register, function() clock = clock + 1; return clock end,
    function(id) return id == generation end, 4096)
local function begin() generation = generation + 1; capture.begin(generation) end
local function finish(ok, value)
    capture.drain()
    return capture.finish(generation, ok, value or {})
end
local function tip(raw)
    return make.widget({Text_Info = make.label(raw), Time = 2.5})
end
local items = ui.m_TipsWidget.CanvasPanel.items
local title, raw = "  \t", " 中😀\r\n\"\\\0 "
items[1] = tip("prior")
begin()
hooks[tools_path](nil, "not displayed", 1)
assert(#finish(true).result.game_messages == 0)
begin()
items[2], items[3] = tip(raw), tip(raw)
items[4] = tip("hidden")
items[4].Text_Info.parent = make.widget({visible = false})
capture.drain()
local result = finish(true).result
assert(#result.game_messages == 2 and result.game_messages[1].message == raw)
assert(result.game_messages[2].duration == 2.5 and result.game_messages[1].time < result.game_messages[2].time)

local builder = {IsValid = function() return true end, GetEditRoadId = function() return 7 end,
    GetEditGeoIndex = function() return 0 end, HasRoad = function(_, id) return id == 7 end}
local function modal()
    local w = ui.m_MessageBoxWidget
    if w and w.attached then return w end
end
local function remove(w, callback, id)
    builder.RemoveElement = function()
        ui.m_MessageBoxWidget = w
        w.attached = true
        if callback then callback({get = function() return w end}) end
    end
    capture.remove_element(builder, id or 7, modal)
end

-- Identical to the WP6 trace condition: no ShowMessageBox callback at all.
begin()
local w = make.box(title, raw, true)
remove(w)
local history = finish(true).result.game_messages
assert(w.answer == true and not modal() and #history == 1)
assert(history[1].message == raw and history[1].title == title and history[1].ok_cancel == true)
assert(history[1].dialog_action == "confirmed")

begin()
local unreadable = make.box(title, raw, true)
unreadable.Text_Message = nil
remove(unreadable)
local audited = finish(true).result
assert(unreadable.answer and #audited.game_messages == 0)
assert(audited.data.dialog_actions[1].text_readback == "unavailable")
begin()
local changed = make.box(title, raw, true)
remove(changed, nil, 8)
assert(changed.answer == false and finish(true).result.game_messages[1].dialog_action == "cancelled")

-- No failure classification follows just from a visible tip or a one-button layout.
begin()
ui.m_MessageBoxWidget = make.box(title, raw, false)
ui.m_MessageBoxWidget.attached = true
local error_receipt = finish(false, {code = "E_TIMEOUT", message = "timeout"}).error
assert(error_receipt.code == "E_TIMEOUT" and error_receipt.message == "timeout")
assert(error_receipt.data.messages[1].dialog_action == "acknowledged")
assert(not hooks["/Script/DSGame.DSTools:Warning"])

bp_supported = true
begin()
assert(hooks[tip_path] and hooks[box_path])
local override = make.box(title, raw, true)
remove(override, hooks[box_path])
local once = finish(true).result.game_messages
assert(override.answer and #once == 1 and once[1].dialog_action == "confirmed")

begin()
local reused = make.box(title, raw, true)
remove(reused, function(context)
    hooks[box_path](context)
    hooks[box_path](context)
end)
local twice = finish(true).result.game_messages
assert(reused.answer == false and #twice == 2 and twice[1].dialog_action == "superseded")

begin()
local transient = tip(string.rep("中", 2000))
items[5] = transient
hooks[tip_path]()
hooks[tools_path]()
items[5] = nil
local clipped = finish(true).result
assert(clipped.data.truncated and #clipped.game_messages == 1 and utf8.len(clipped.game_messages[1].message) == 1365)
begin()
for i = 1, 500 do items[5] = tip(tostring(i)); hooks[tip_path]() end
local flooded = finish(true).result
assert(flooded.data.truncated and #flooded.game_messages < 500 and flooded.game_messages[#flooded.game_messages].message == "500")
begin()
generation = generation + 1
local stale = make.box(title, raw, false)
ui.m_MessageBoxWidget = stale
stale.attached = true
capture.drain()
assert(stale.answer == nil)
begin()
assert(#finish(true).result.game_messages == 0 and stale.answer == nil)
print("visible widget capture, scoped dialog readback, presentation hooks and conservative errors passed")
