-- Hook arguments are RemoteUnrealParams. Copy text while the callback owns them.
local function unwrap(param)
    if type(param) == "userdata" or type(param) == "table" then
        local ok, value = pcall(function() return param:get() end)
        if ok then return value end
    end
    return param
end

local function text(param)
    local value = unwrap(param)
    if type(value) ~= "string" then value = value:ToString() end
    assert(type(value) == "string")
    return value
end

return function(register, clock, job_active, max_bytes)
    local api, active = {}, nil
    local hooks_ready = true

    local function current()
        return active and job_active(active.generation)
    end

    local function hook(path, callback)
        local ok = pcall(register, "/Script/DSGame." .. path, function(...)
            if not current() then return end
            -- Never substitute a Lua error or userdata address for native text.
            if not pcall(callback, ...) then
                active.capture_failed = true
                active.dialogs = {} -- a reused widget may now hold an undecodable prompt
            end
        end)
        hooks_ready = hooks_ready and ok
    end

    local function append(record, rejection)
        local size = 32 -- lower bound on serialized keys, independent of JSON escaping
        for _, key in ipairs({"title", "type", "message"}) do
            local value = record[key]
            if value then
                if #value > max_bytes then
                    local cut = utf8.offset(value, 0, max_bytes + 1)
                    value = value:sub(1, cut - 1)
                    record[key], active.truncated = value, true
                end
                size = size + #value
            end
        end
        record.time = clock()
        active.last = active.last + 1
        active.records[active.last] = {value = record, bytes = size}
        active.bytes = active.bytes + size
        if rejection then active.rejection = record end
        while active.bytes > max_bytes and active.first < active.last do
            local oldest = active.records[active.first]
            active.bytes = active.bytes - oldest.bytes
            active.records[active.first] = nil
            active.first = active.first + 1
            active.truncated = true
        end
    end

    hook("DSTools:Warning", function(_, message, kind)
        append({source = "tips_warning", message = text(message), type = text(kind)}, true)
    end)
    hook("DSMessageWidget:ShowMessageBox", function(context, title, message, choice)
        local ok_cancel = unwrap(choice)
        assert(type(ok_cancel) == "boolean")
        local record = {source = "message_box", title = text(title), message = text(message), ok_cancel = ok_cancel}
        append(record, not ok_cancel)
        local widget = unwrap(context)
        local address = widget:GetAddress()
        local previous = active.dialogs[address]
        if previous then previous.record.dialog_action = "superseded" end
        active.dialog_count = active.dialog_count + 1
        active.dialogs[address] = {widget = widget, record = record}
    end)
    hook("DSMessageWidget:OnUserConfirmed", function(context)
        -- The user or the game may have answered during the interval between ticks.
        active.dialogs[unwrap(context):GetAddress()] = nil
    end)

    function api.begin(generation)
        if not hooks_ready then
            error({code = "E_GAME_STATE", message = "桥接未适配当前构建的提示钩子"}, 0)
        end
        active = {generation = generation, records = {}, first = 1, last = 0, bytes = 0,
            dialogs = {}, dialog_count = 0}
    end

    local function drain(can_confirm)
        if not active then return end
        -- A native answer can synchronously open another dialog on the same widget.
        for _ = 1, 64 do
            local address, dialog = next(active.dialogs)
            if not address or not current() then return end
            if active.capture_failed then error("原生提示参数读取失败", 0) end
            local widget, record = dialog.widget, dialog.record
            active.dialogs[address] = nil
            if widget:IsValid() and widget:IsInViewport() then
                local confirm = not record.ok_cancel
                if record.ok_cancel and can_confirm then
                    local checked, matches = pcall(can_confirm, widget)
                    confirm = checked and matches == true
                end
                can_confirm = nil
                local shown = active.dialog_count
                record.dialog_action = "answer_failed"
                widget:OnUserConfirmed(confirm)
                record.dialog_action = not record.ok_cancel and "acknowledged" or (confirm and "confirmed" or "cancelled")
                if shown == active.dialog_count and not active.capture_failed and current()
                    and widget:IsValid() and widget:IsInViewport() then
                    widget:OnAnimationCloseFinished()
                end
            else
                record.dialog_action = "no_longer_visible"
            end
        end
        if next(active.dialogs) then error("桥接无法结束连续弹窗", 0) end
    end

    function api.drain()
        drain(nil)
        if active and active.capture_failed then error("原生提示参数读取失败", 0) end
    end

    -- Authority lasts only for a single RemoveElement invocation on the verified
    -- editor target. Never approve a pre-existing, deferred, or ambiguous prompt.
    function api.remove_element(builder, id, visible_dialog)
        assert(current() and not next(active.dialogs))
        if visible_dialog() then error({code = "E_GAME_STATE", message = "请先关闭当前游戏对话框"}, 0) end
        local previous = active.dialog_count
        builder:RemoveElement()
        local function target_matches(widget)
            local unique, visible = pcall(visible_dialog)
            return unique and visible and visible:GetAddress() == widget:GetAddress() and not active.capture_failed
                and builder:IsValid() and builder:GetEditRoadId() == id and builder:HasRoad(id)
        end
        drain(active.dialog_count == previous + 1 and target_matches or nil)
        if visible_dialog() then error({code = "E_GAME_STATE", message = "桥接未能识别或关闭删除操作的弹窗"}, 0) end
    end

    function api.finish(generation, ok, value)
        local window = active
        local reply = ok and {result = value} or {error = type(value) == "table" and value
            or {code = "E_INTERNAL", message = tostring(value)}}
        if not window or window.generation ~= generation then return reply end
        active = nil
        local messages = {}
        for i = window.first, window.last do messages[#messages + 1] = window.records[i].value end
        if ok then
            value.game_messages = messages
            if window.truncated then
                value.data = value.data or {}
                value.data.truncated = true
            end
        else
            local err = reply.error
            local data = err.data or {}
            local last = window.rejection
            if last and err.code ~= "E_INTERNAL" and err.code ~= "E_BAD_PARAMS" then
                err.code, err.message = "E_GAME_REJECTED", last.message
                data.source, data.title, data.type, data.ok_cancel = last.source, last.title, last.type, last.ok_cancel
                data.dialog_action = last.dialog_action
            elseif err.code == "E_NOT_APPLIED" and #messages > 0 then
                -- A confirmation is not a rejection and its text cannot stand in for one.
                err.code, err.message = "E_GAME_STATE", "处理弹窗后未读回请求的变更"
            end
            data.messages = messages
            if window.truncated then data.truncated = true end
            err.data = data
        end
        return reply
    end

    return api
end
