-- Sample the controls actually presented by the game. A ShowTip/Warning call
-- alone cannot establish that anything was displayed, or that a write failed.
local function valid(widget)
    return widget and widget:IsValid()
end

local function visible(widget)
    return valid(widget) and widget:IsVisible()
end

local function displayed_text(label)
    if not visible(label) or not visible(label.TextBlock) then return nil end
    local parent = label:GetParent()
    while valid(parent) do
        if not visible(parent) then return nil end
        parent = parent:GetParent()
    end
    return label.TextBlock:GetText():ToString()
end

local function read_box(widget)
    local message = displayed_text(widget.Text_Message)
    local choice
    if valid(widget.SizeBox_Cancel) and valid(widget.Button_Cancel) and visible(widget.SizeBox_OK) then
        choice = visible(widget.SizeBox_Cancel) and visible(widget.Button_Cancel)
    end
    return {source = "message_box", message = message, title = displayed_text(widget.Text_Title), ok_cancel = choice}
end

return function(register, clock, job_active, max_bytes)
    local api, active = {}, nil
    local function current()
        return active and job_active(active.generation)
    end

    local function append(record)
        local size = 32
        for _, key in ipairs({"title", "message"}) do
            local value = record[key]
            if value then
                if #value > max_bytes then
                    value = value:sub(1, utf8.offset(value, 0, max_bytes + 1) - 1)
                    record[key], active.truncated = value, true
                end
                size = size + #value
            end
        end
        record.time = clock()
        active.last = active.last + 1
        active.records[active.last] = {value = record, bytes = size}
        active.bytes = active.bytes + size
        while active.bytes > max_bytes and active.first < active.last do
            active.bytes = active.bytes - active.records[active.first].bytes
            active.records[active.first] = nil
            active.first = active.first + 1
            active.truncated = true
        end
    end

    -- Snapshot at begin suppresses UI already on screen. The same widget can
    -- be reused with different text, and two distinct tips can have equal text.
    local function observe(baseline, scoped_box, presented)
        if not current() then return end
        local seen = {}
        local function visit(widget, raw, is_box)
            local id = widget:GetAddress()
            if seen[id] then return end
            seen[id] = raw
            local old = active.seen[id]
            local same = old and old.message == raw.message and old.title == raw.title and old.ok_cancel == raw.ok_cancel
            local repeated = presented == id and same and old.bp_seen
            raw.bp_seen = baseline or presented == id or (same and old.bp_seen)
            if baseline or (same and not repeated) then return end
            local record = {source = raw.source, title = raw.title, message = raw.message,
                ok_cancel = raw.ok_cancel, duration = raw.duration}
            if type(record.message) == "string" then append(record) end
            if is_box then
                if active.dialogs[id] then active.dialogs[id].record.dialog_action = "superseded" end
                active.shown = active.shown + 1
                active.dialogs[id] = {widget = widget, record = record}
            end
        end
        local function box(widget)
            if not visible(widget) or not widget:IsInViewport() then return end
            local ok, raw = pcall(read_box, widget)
            visit(widget, ok and raw or {source = "message_box"}, true)
        end
        local ui = active.ui
        if not valid(ui) then
            ui = FindFirstOf("DSGameInstanceSubsystem")
            active.ui = ui
        end
        if valid(ui) then
            box(ui.m_MessageBoxWidget)
            local tips = ui.m_TipsWidget
            if visible(tips) and tips:IsInViewport() and visible(tips.CanvasPanel) then
                local panel = tips.CanvasPanel
                for i = 0, panel:GetChildrenCount() - 1 do
                    local tip = panel:GetChildAt(i)
                    if visible(tip) then
                        local ok, message = pcall(function() return displayed_text(tip.Text_Info) end)
                        if ok and type(message) == "string" then
                            visit(tip, {source = "show_tip", message = message, duration = tip.Time}, false)
                        end
                    end
                end
            end
        end
        if scoped_box then active.scoped = scoped_box end
        box(active.scoped)
        for id, dialog in pairs(active.dialogs) do
            if not seen[id] then
                dialog.record.dialog_action = "no_longer_visible"
                active.dialogs[id] = nil
            end
        end
        active.seen = seen
    end

    local popup = "/Game/Blueprints/UI/Popups/"
    local bp_paths = {popup .. "UI_MessageBox.UI_MessageBox_C:ShowMessageBox",
        popup .. "Tips/UI_Tips.UI_Tips_C:ShowTip"}
    local installed = {}
    local function install(path, native)
        if installed[path] then return end
        -- UE4SS uses the first callback for a Blueprint event and the second
        -- for a native post-hook. Polling also works with unloaded overrides.
        local function refresh(context)
            if not current() then return end
            if path == bp_paths[1] then
                local widget = context:get()
                pcall(observe, false, widget, widget:GetAddress())
            else pcall(observe, false) end
        end
        if native then installed[path] = pcall(register, path, function() end, refresh)
        else installed[path] = pcall(register, path, refresh) end
    end
    for _, name in ipairs({"DSTools:ShowTip", "DSTipsWidget:ShowTip", "DSMessageWidget:ShowMessageBox"}) do
        install("/Script/DSGame." .. name, true)
    end
    local answer_hook = pcall(register, "/Script/DSGame.DSMessageWidget:OnUserConfirmed", function(context)
        if current() then
            local widget = context:get()
            observe(false, widget)
            active.dialogs[widget:GetAddress()] = nil
        end
    end)

    function api.begin(generation)
        for _, path in ipairs(bp_paths) do install(path, false) end
        active = {generation = generation, records = {}, first = 1, last = 0, bytes = 0,
            dialogs = {}, seen = {}, shown = 0, actions = {}}
        observe(true)
    end

    local function drain(can_confirm)
        if not current() then return end
        for _ = 1, 64 do
            local id, dialog = next(active.dialogs)
            if not id or not current() then return end
            active.dialogs[id] = nil
            local widget, record = dialog.widget, dialog.record
            if visible(widget) and widget:IsInViewport() then
                local authorized = can_confirm and can_confirm(widget)
                can_confirm = nil
                if not authorized and (not answer_hook or record.ok_cancel == nil or record.message == nil) then
                    error({code = "E_GAME_STATE", message = "桥接无法安全识别当前弹窗"}, 0)
                end
                local confirm = authorized == true or record.ok_cancel == false
                local shown = active.shown
                record.dialog_action = "answer_failed"
                widget:OnUserConfirmed(confirm)
                record.dialog_action = record.ok_cancel == false and "acknowledged" or (confirm and "confirmed" or "cancelled")
                if record.message == nil then
                    table.insert(active.actions, {dialog_action = record.dialog_action, text_readback = "unavailable"})
                end
                observe(false, widget)
                if active.shown == shown and current() and visible(widget) and widget:IsInViewport() then
                    widget:OnAnimationCloseFinished()
                end
                observe(false)
            end
        end
        if next(active.dialogs) then error("桥接无法结束连续弹窗", 0) end
    end

    function api.drain()
        observe(false)
        drain(nil)
    end

    -- WP6 supplies its unique-in-viewport lookup and validates the selected
    -- geometry. Only the newly opened box from this native call may confirm.
    function api.remove_element(builder, id, visible_dialog)
        assert(current())
        if visible_dialog() then error({code = "E_GAME_STATE", message = "请先关闭当前游戏对话框"}, 0) end
        observe(false)
        local shown = active.shown
        builder:RemoveElement()
        local opened = visible_dialog()
        observe(false, opened)
        local function target_matches(widget)
            local still = visible_dialog()
            return valid(opened) and valid(still) and still:GetAddress() == opened:GetAddress()
                and widget:GetAddress() == opened:GetAddress() and builder:IsValid()
                and builder:GetEditRoadId() == id and builder:GetEditGeoIndex() == 0 and builder:HasRoad(id)
        end
        drain(active.shown == shown + 1 and target_matches or nil)
        if visible_dialog() then error({code = "E_GAME_STATE", message = "桥接未能关闭删除操作的弹窗"}, 0) end
    end

    function api.finish(generation, ok, value)
        local window = active
        local reply = ok and {result = value} or {error = type(value) == "table" and value
            or {code = "E_INTERNAL", message = tostring(value)}}
        if not window or window.generation ~= generation then return reply end
        active = nil
        local messages = {}
        for i = window.first, window.last do messages[#messages + 1] = window.records[i].value end
        local body = reply.result or reply.error
        local data = body.data or {}
        if ok then body.game_messages = messages else
            data.messages = messages
            -- Neither generic tip text nor an OK-only layout identifies a rejection.
            if body.code == "E_NOT_APPLIED" and (#messages > 0 or #window.actions > 0) then
                body.code, body.message = "E_GAME_STATE", "操作后未读回请求的变更"
            end
        end
        if #window.actions > 0 then data.dialog_actions = window.actions end
        if window.truncated then data.truncated = true end
        if next(data) then body.data = data end
        return reply
    end
    return api
end
