local new = dofile(assert(arg[1]) .. "/game_messages.lua")
local hooks, generation, time = {}, 1, 10
local function register(path, fn) hooks[path] = fn end
local function clock() time = time + 1; return time end
local function current(id) return id == generation end
local capture = new(register, clock, current, 4096)
local function param(value) return {get = function() return value end} end
local function wrapped(value) return param({ToString = function() return value end}) end
local warning = assert(hooks["/Script/DSGame.DSTools:Warning"])
local box = assert(hooks["/Script/DSGame.DSMessageWidget:ShowMessageBox"])
local answered = assert(hooks["/Script/DSGame.DSMessageWidget:OnUserConfirmed"])
local function widget(id)
    return {GetAddress = function() return id end, IsValid = function() return true end, visible = true,
        IsInViewport = function(w) return w.visible end,
        OnUserConfirmed = function(w, answer)
            assert(w.answer == nil, "duplicate answer")
            w.answer = answer
            answered(param(w))
        end,
        OnAnimationCloseFinished = function(w) w.visible = false end}
end
local title, raw, kind = " \t ", "  中😀\r\n\"\\\0 ", " t "
local function show(w, choice)
    box(param(w), wrapped(title), wrapped(raw), param(choice))
end
local function warn(value) warning(nil, wrapped(value), param(kind)) end
local function begin()
    generation = generation + 1
    capture.begin(generation)
end
local function finish(ok, value)
    capture.drain()
    return capture.finish(generation, ok, value)
end

warn("outside")
local outside = widget(0)
show(outside, false)
begin()
local empty = finish(true, {ok = true}).result
assert(#empty.game_messages == 0 and outside.answer == nil)

begin()
warn("")
local one, unrelated = widget(1), widget(2)
show(one, false)
capture.drain()
show(unrelated, true)
local err = finish(false, {code = "E_NOT_APPLIED", message = "", data = {before = 7, after = 7}}).error
assert(err.code == "E_GAME_REJECTED" and err.message == raw)
assert(err.data.title == title and err.data.ok_cancel == false and err.data.source == "message_box")
local list = err.data.messages
assert(#list == 3 and list[1].message == "" and list[1].type == kind and list[1].time < list[2].time)
assert(list[2].dialog_action == "acknowledged" and list[3].dialog_action == "cancelled")
assert(one.answer == true and unrelated.answer == false and not one.visible and not unrelated.visible)
assert(err.data.before == 7 and err.data.after == 7)
begin()
warn(raw)
capture.finish(generation - 1, false, {code = "E_TIMEOUT"})
local observed = finish(true, {road_id = "7"}).result
assert(observed.road_id == "7" and observed.game_messages[1].message == raw)

local function deletion(target, count)
    begin()
    local w = widget(3)
    w.visible = false
    local b = {RemoveElement = function() w.visible = true; for _ = 1, count do show(w, true) end end,
        IsValid = function() return true end, GetEditRoadId = function() return target end,
        HasRoad = function(_, id) return id == 7 end}
    capture.remove_element(b, 7, function() if w.visible then return w end end)
    return w, finish(true, {}).result.game_messages
end
local deleted, audit = deletion(7, 1)
assert(deleted.answer and audit[1].dialog_action == "confirmed")
assert(deletion(8, 1).answer == false)
local ambiguous, history = deletion(7, 2)
assert(ambiguous.answer == false and history[1].dialog_action == "superseded")

-- The native answer can reopen the same widget synchronously. The second
-- question cannot inherit deletion authority or the first close animation.
begin()
local reused, answers, closes = widget(8), {}, 0
reused.visible = false
function reused:OnUserConfirmed(answer)
    answers[#answers + 1] = answer
    answered(param(self))
    if #answers == 1 then show(self, true) end
end
function reused:OnAnimationCloseFinished() closes = closes + 1; self.visible = false end
capture.remove_element({RemoveElement = function() reused.visible = true; show(reused, true) end,
    IsValid = function() return true end, GetEditRoadId = function() return 7 end, HasRoad = function() return true end},
    7, function() if reused.visible then return reused end end)
local both = finish(true, {}).result.game_messages
assert(#answers == 2 and answers[1] == true and answers[2] == false and closes == 1)
assert(both[1].dialog_action == "confirmed" and both[2].dialog_action == "cancelled")

begin()
local user = widget(4)
show(user, true)
user:OnUserConfirmed(true)
assert(finish(true, {}).result.game_messages[1].dialog_action == nil)
assert(user.visible, "must not close a widget the user already handled")

begin()
local stale = widget(5)
show(stale, false)
generation = generation + 1
warn("stale")
capture.drain()
capture.finish(generation - 1, false, {code = "E_TIMEOUT"})
assert(stale.answer == nil)
begin()
assert(#finish(true, {}).result.game_messages == 0)

begin()
warn(string.rep("中", 2000))
local clipped = finish(false, {code = "E_GAME_STATE"}).error
assert(clipped.data.truncated and #clipped.message == 4095 and utf8.len(clipped.message) == 1365)
begin()
for i = 1, 1000 do warn(tostring(i)) end
local flooded = finish(true, {}).result
assert(flooded.data.truncated and #flooded.game_messages < 1000 and flooded.game_messages[#flooded.game_messages].message == "1000")
begin()
local undecodable = widget(6)
show(undecodable, false)
box(param(undecodable), wrapped(title), wrapped(raw), param(nil))
assert(not pcall(capture.drain) and undecodable.answer == nil)
capture.finish(generation, false, {code = "E_INTERNAL"})
local missing = new(function() error("fixture") end, clock, current, 4096)
assert(not pcall(missing.begin, generation))
print("request isolation, native text, dialog ownership and bounded buffering passed")
