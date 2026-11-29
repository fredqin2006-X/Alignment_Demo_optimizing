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
local function begin(method, road) generation = generation + 1; capture.begin(generation, method, road) end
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
remove(changed, function() builder.GetEditRoadId = function() return 8 end end)
builder.GetEditRoadId = function() return 7 end
assert(changed.answer == false and finish(true).result.game_messages[1].dialog_action == "cancelled")

-- No failure classification follows just from a visible tip or a one-button layout.
begin()
ui.m_MessageBoxWidget = make.box(title, raw, false)
ui.m_MessageBoxWidget.attached = true
local error_receipt = finish(false, {code = "E_TIMEOUT", message = "timeout"}).error
assert(error_receipt.code == "E_TIMEOUT" and error_receipt.message == "timeout")
assert(error_receipt.data.messages[1].dialog_action == "acknowledged")
local warning = assert(hooks["/Script/DSGame.DSTools:Warning"])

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

-- Positive native evidence requires both exact user-visible text and a measured
-- no-op (or an explicit failing native return). Hook and UI may arrive in either order.
local function warn(raw_message, tag)
    local function argument(s)
        return {get = function() return {ToString = function() return s end} end}
    end
    warning(nil, argument(raw_message), argument(tag))
end
local function show(text)
    items[5] = tip(text)
    hooks[tip_path]()
end
local function unchanged(id, before_key, after_key)
    return {code = "E_NOT_APPLIED", data = {before = {road_id = id, template_key = before_key or "A"},
        after = {road_id = id, template_key = after_key or "A"}}}
end
stale.attached = false
begin()
warn(raw, " \t类型 ")
show(raw)
show("other")
local one = make.box("  标题 ", "end\0 ", false)
ui.m_MessageBoxWidget = one
one.attached = true
capture.drain()
warn("end\0 ", "type2")
warn("unseen", "hidden")
local err = finish(false, unchanged("7")).error
assert(err.code == "E_GAME_REJECTED" and err.message == "end\0 ")
assert(err.data.source == "message_box" and err.data.title == "  标题 " and err.data.ok_cancel == false)
assert(err.data.type == "type2" and err.data.dialog_action == "acknowledged" and err.data.before.template_key == "A")
local history = err.data.messages
assert(#history == 5 and history[1].source == "tips_warning" and history[1].type == " \t类型 ")
assert(history[1].message == raw and history[2].message == raw and history[3].message == "other")
assert(history[4].source == "message_box" and history[5].source == "tips_warning")
for i = 2, #history do assert(history[i].time >= history[i-1].time) end
begin()
warn(raw, "first")
warn(raw, "second")
show(raw)
show(raw)
show("unrelated last tip")
local repeated = finish(false, unchanged("7")).error
assert(repeated.message == raw and repeated.data.type == "second" and #repeated.data.messages == 5)
assert(repeated.data.messages[1].type == "first" and repeated.data.messages[2].type == "second")

for _, failure in ipairs({{code = "E_TIMEOUT"}, {code = "E_INTERNAL"}, {code = "E_GAME_STATE"},
    {code = "E_NOT_APPLIED"}, {code = "E_GAME_STATE", data = {native_return = {method="SaveGameArchive", value=true}}}}) do
    begin()
    warn(raw, "type")
    show(raw)
    local e = finish(false, failure).error
    assert(e.code ~= "E_GAME_REJECTED" and #e.data.messages == 1)
end
begin()
warn(raw, "type")
show(raw)
local correlated = finish(true).result.game_messages
assert(#correlated == 2 and correlated[1].type == "type" and correlated[1].matched_ui_time == correlated[2].time)
begin()
warn("independent warning", "Kind W")
hooks["/Script/DSGame.DSTools:Error"](nil, "native error", "Kind E")
local all = finish(true).result.game_messages
assert(#all == 2 and all[1].type == "Kind W" and all[2].source == "tools_error" and all[2].type == "Kind E")
begin()
warn(raw, "type")
local baseline_only = finish(false, unchanged("7")).error
assert(baseline_only.code == "E_NOT_APPLIED" and #baseline_only.data.messages == 0)
begin()
show(raw)
assert(finish(false, unchanged("7")).error.code ~= "E_GAME_REJECTED")
begin()
warn(raw, "")
show(raw .. " ")
assert(finish(false, unchanged("7")).error.code ~= "E_GAME_REJECTED")
begin()
warn(raw, "stale")
show(raw)
local ended = generation
generation = generation + 1
assert(capture.finish(ended, false, unchanged("7")).error.code ~= "E_GAME_REJECTED")
begin()
local prompt = make.box(title, raw, true)
warn(raw, "type")
remove(prompt)
assert(finish(false, unchanged("7")).error.code ~= "E_GAME_REJECTED")
begin()
local prefix = string.rep("x", 4096)
warn(prefix, "type")
show(prefix .. "y")
assert(finish(false, unchanged("7")).error.code ~= "E_GAME_REJECTED")

local known = {"该道路无法切换横断面", "匝道不能单向切换双向", "主线左侧存在匝道"}
local function scoped(invoke, id, target_matches)
    capture.scoped_operation(id or 7, target_matches or function() return true end, modal, invoke)
end
begin("cross_section.apply", "7")
local apply_box = make.box(title, raw, true)
local checks = 0
scoped(function() ui.m_MessageBoxWidget = apply_box; apply_box.attached = true end, 7, function()
    checks = checks + 1
    return checks == 1 or modal() == apply_box
end)
assert(checks == 2 and apply_box.answer and finish(true).result.game_messages[1].dialog_action == "confirmed")
begin("cross_section.apply", "7")
local lost_target = make.box(title, raw, true)
scoped(function() ui.m_MessageBoxWidget = lost_target; lost_target.attached = true end, 7, function()
    return modal() == nil
end)
assert(lost_target.answer == false and finish(true).result.game_messages[1].dialog_action == "cancelled")
for _, text in ipairs(known) do
    begin("cross_section.apply", "7")
    scoped(function() show(text) end)
    local e = finish(false, unchanged(7)).error
    assert(e.code == "E_GAME_REJECTED" and e.message == text and e.data.source == "show_tip")
    assert(#e.data.messages == 1 and e.message == e.data.messages[1].message)
end
begin("cross_section.apply", "7")
scoped(function() hooks[tools_path](nil, known[1]) end)
show(known[1]) -- actual widget appears next tick, following the scoped native ShowTip
assert(finish(false, unchanged("7")).error.code == "E_GAME_REJECTED")
begin("cross_section.apply", "7")
scoped(function() hooks[tools_path](nil, known[1]) end)
assert(finish(false, unchanged("7")).error.code == "E_NOT_APPLIED")
begin("cross_section.apply", "7")
scoped(function() end)
show(known[1]) -- no scoped call or presentation for this text
assert(finish(false, unchanged("7")).error.code ~= "E_GAME_REJECTED")
begin("cross_section.select")
scoped(function() show(known[1]) end)
assert(finish(false, unchanged("7")).error.code ~= "E_GAME_REJECTED")
for _, failure in ipairs({unchanged("8"), unchanged("7", "A", "B"), {code = "E_TIMEOUT"}}) do
    begin("cross_section.apply", "7")
    scoped(function() show(known[1]) end)
    assert(finish(false, failure).error.code ~= "E_GAME_REJECTED")
end
begin("road.profile_set", "7")
local profile_refusal = "  该变坡点无法移动\n请调整位置  "
warn(profile_refusal, "原生提示")
show(profile_refusal)
local profile_error = finish(false, {code = "E_NOT_APPLIED", data = {
    before = {points = {{s_cm = 12000, z_cm = 2000}}},
    after = {points = {{s_cm = 12000, z_cm = 2000}}},
}}).error
assert(profile_error.code == "E_GAME_REJECTED" and profile_error.message == profile_refusal)
local tunnel_refusal = "仅能在挖方超过10米的段落布设隧道"
begin("road.structure_set", "7")
capture.track({world = {GetAddress = function() return 10 end}, builder = {GetAddress = function() return 11 end}, has_started = true})
show(tunnel_refusal)
local tunnel_error = finish(false, {code = "E_NOT_APPLIED", data = {before = {}, after = {}}}).error
assert(tunnel_error.code == "E_GAME_REJECTED" and tunnel_error.message == tunnel_refusal and tunnel_error.data.type == nil)
begin("cross_section.apply", "7")
local invoked = false
assert(not pcall(scoped, function() invoked = true end, 8))
assert(not pcall(scoped, function() invoked = true end, 7, function() return false end))
assert(not invoked)
finish(true)
print("exact warning corroboration, chronological receipts and scoped key-change refusals passed")
