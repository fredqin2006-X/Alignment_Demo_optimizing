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

-- WP1 g1-cross-section/native.tsv: literal references on the selected-road
-- OnCrossSectionKeyChanged -> ShowTip branches. Only compare observed text.
local key_change_refusal = {
    ["该道路无法切换横断面"] = true, ["匝道不能单向切换双向"] = true, ["主线左侧存在匝道"] = true,
}

local function native_string(param)
    if type(param) == "string" then return param end
    local value = param:get()
    if type(value) == "string" then return value end
    return value:ToString()
end

return function(register, clock, job_active, max_bytes)
    local api, active = {}, nil
    local late, late_bytes, clipped, last_context = {}, 0, false, nil
    local function outside(source, message, kind)
        if not last_context then return end
        local ok, text = pcall(native_string, message)
        if not ok then return end
        local size = #text + #(kind or "") + 64
        if #late >= 256 or late_bytes + size > max_bytes then clipped = true; return end
        late[#late+1] = {source = source, message = text, type = kind, time = clock(), context = last_context}
        late_bytes = late_bytes + size
    end
    function api.take_late()
        local rows, truncated = late, clipped
        late, late_bytes, clipped = {}, 0, false
        return rows, truncated
    end
    local function current()
        return active and job_active(active.generation)
    end

    local function append(record)
        local complete = #record.message <= max_bytes
        local road
        if record.source == "show_tip" and key_change_refusal[record.message] then
            if active.apply then active.apply.displayed[record.message] = true end
            road = active.apply and active.apply.road or active.tip_calls[record.message]
            active.tip_calls[record.message] = nil
        end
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
        record.phase = active.phase and active.phase() or nil
        record.time = clock()
        active.last = active.last + 1
        active.sequence = active.sequence + 1
        active.records[active.last] = {value = record, bytes = size, seq = active.sequence,
            complete = complete, apply_road = road}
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
        local function refresh(context, message)
            if not current() then
                if path == bp_paths[2] then outside("show_tip", message) end
                return
            end
            if path == bp_paths[1] then
                local widget = context:get()
                pcall(observe, false, widget, widget:GetAddress())
            else
                if active.apply and (path == bp_paths[2] or path:match(":ShowTip$")) then
                    local ok, raw = pcall(native_string, message)
                    if ok and key_change_refusal[raw] and not active.apply.displayed[raw] then
                        active.tip_calls[raw] = active.apply.road
                    end
                end
                pcall(observe, false)
            end
        end
        if native then installed[path] = pcall(register, path, function() end, refresh)
        else installed[path] = pcall(register, path, refresh) end
    end
    for _, name in ipairs({"DSTools:ShowTip", "DSTipsWidget:ShowTip", "DSMessageWidget:ShowMessageBox"}) do
        install("/Script/DSGame." .. name, true)
    end
    for _, name in ipairs({"Warning", "Error"}) do
        pcall(register, "/Script/DSGame.DSTools:" .. name, function(_, message, kind)
            if not current() then
                local got, tag = pcall(native_string, kind)
                outside(name == "Warning" and "tools_warning" or "tools_error", message, got and tag or nil)
                return
            end
            local ok, raw, tag = pcall(function() return native_string(message), native_string(kind) end)
            if not ok then active.truncated = true; return end
            local size = #raw + #tag + 32
            if size > max_bytes then active.truncated = true; return end
            local pending = active.warnings
            active.sequence = active.sequence + 1
            pending.last = pending.last + 1
            pending[pending.last] = {seq = active.sequence, bytes = size,
                value = {source = name == "Warning" and "tips_warning" or "tools_error",
                    message = raw, type = tag, time = clock(), phase = active.phase and active.phase()}}
            pending.bytes = pending.bytes + size
            while pending.bytes > max_bytes do
                pending.bytes = pending.bytes - pending[pending.first].bytes
                pending[pending.first] = nil
                pending.first = pending.first + 1
                active.truncated = true
            end
        end)
    end
    pcall(register, "/Script/DSGame.UserWidget_GeoInfo:SetMetricItems", function(context, items)
        if not current() then return end
        local ok = pcall(function()
            items:get():ForEach(function(_, ref)
                local row = ref:get()
                append({source = "geo_metric", message = row.Value:ToString(), type = row.MetricId:ToString(),
                    state = row.State, color_flag = row.ColorFlag, widget = tostring(context:get():GetAddress())})
            end)
        end)
        if not ok then active.truncated = true end
    end)
    function api.track(state)
        if not current() then return end
        last_context = tostring(state.world:GetAddress()) .. "/" .. tostring(state.builder:GetAddress())
        active.phase = function()
            if state.applied then return "post_apply" end
            if state.did_submit then return "submit" end
            if state.has_started then return "preview" end
        end
        local function failure_text()
            local component = state.builder.m_WC_FailInfo
            if not valid(component) or not component:IsVisible() then return end
            local widget = component:GetUserWidgetObject()
            if valid(widget) then return widget.Text_Log:ToString() end
        end
        local _, prior = pcall(failure_text)
        active.sample_fail = function()
            local ok, text = pcall(failure_text)
            if ok and text and text ~= "" and text ~= prior then append({source = "fail_info", message = text}) end
            prior = ok and text or nil
        end
    end
    local answer_hook = pcall(register, "/Script/DSGame.DSMessageWidget:OnUserConfirmed", function(context)
        if current() then
            local widget = context:get()
            observe(false, widget)
            active.dialogs[widget:GetAddress()] = nil
        end
    end)

    function api.begin(generation, method, requested_id)
        for _, path in ipairs(bp_paths) do install(path, false) end
        active = {generation = generation, records = {}, first = 1, last = 0, bytes = 0,
            dialogs = {}, seen = {}, shown = 0, actions = {}, sequence = 0,
            method = method, requested_id = requested_id, tip_calls = {},
            warnings = {first = 1, last = 0, bytes = 0}}
        observe(true)
    end

    local function drain(can_confirm, apply)
        if not current() then return end
        for _ = 1, 64 do
            local id, dialog = next(active.dialogs)
            if not id or not current() then return end
            active.dialogs[id] = nil
            local widget, record = dialog.widget, dialog.record
            if visible(widget) and widget:IsInViewport() then
                local checked, matches = false, false
                if can_confirm and (record.ok_cancel == true or (not apply and record.ok_cancel == nil)) then
                    checked, matches = pcall(can_confirm, widget, record)
                end
                local authorized = checked and matches == true
                can_confirm = nil
                local applying = active.method == "cross_section.apply"
                if not applying and not authorized and (not answer_hook or record.ok_cancel == nil or record.message == nil) then
                    error({code = "E_GAME_STATE", message = "桥接无法安全识别当前弹窗"}, 0)
                end
                local acknowledge = not applying and record.ok_cancel == false
                local confirm = authorized == true or acknowledge
                local shown = active.shown
                record.dialog_action = "answer_failed"
                if authorized and record.ok_cancel == true then active.apply = apply end
                widget:OnUserConfirmed(confirm)
                record.dialog_action = acknowledge and "acknowledged" or (confirm and "confirmed" or "cancelled")
                if record.message == nil then
                    table.insert(active.actions, {dialog_action = record.dialog_action, text_readback = "unavailable"})
                end
                observe(false, widget)
                active.apply = nil
                if active.shown == shown and current() and visible(widget) and widget:IsInViewport() then
                    widget:OnAnimationCloseFinished()
                end
                observe(false)
            end
        end
        if next(active.dialogs) then error("桥接无法结束连续弹窗", 0) end
    end

    function api.drain()
        if current() and active.sample_fail then active.sample_fail() end
        observe(false)
        drain(nil)
    end

    function api.scoped_operation(road_id, target_matches, visible_dialog, invoke)
        assert(current())
        if visible_dialog() then error({code = "E_GAME_STATE", message = "请先关闭当前游戏对话框"}, 0) end
        observe(false)
        if target_matches() ~= true or not current() then
            error({code = "E_GAME_STATE", message = "原生操作的选中目标已变化"}, 0)
        end
        local shown = active.shown
        local apply
        if active.method == "cross_section.apply" then
            if tostring(road_id) ~= active.requested_id then
                error({code = "E_GAME_STATE", message = "横断面应用目标与请求道路不符"}, 0)
            end
            apply = {road = active.requested_id, displayed = {}}
        end
        local ok, result = pcall(function()
            active.apply = apply
            local native_result = invoke()
            local opened = visible_dialog()
            observe(false, opened)
            active.apply = nil
            local function same_operation(widget, record)
                local still = visible_dialog()
                return valid(opened) and valid(still) and still:GetAddress() == opened:GetAddress()
                    and widget:GetAddress() == opened:GetAddress() and target_matches(record)
            end
            drain(active.shown == shown + 1 and same_operation or nil, apply)
            if visible_dialog() then error({code = "E_GAME_STATE", message = "桥接未能关闭操作的弹窗"}, 0) end
            return native_result
        end)
        active.apply = nil
        if not ok then error(result, 0) end
        return result
    end

    function api.remove_element(builder, id, visible_dialog)
        return api.scoped_operation(id, function()
            return builder:IsValid() and builder:GetEditRoadId() == id and builder:GetEditGeoIndex() == 0 and builder:HasRoad(id)
        end, visible_dialog, function() builder:RemoveElement() end)
    end

    -- Pair each warning at most once. Iteration by widget observation selects
    -- the last corroborated visible message, even if hook delivery is reversed.
    local function correlate(window, data)
        local pending, by_text, preview_failures = window.warnings, {}, {}
        for i = pending.last, pending.first, -1 do
            local entry = pending[i]
            local raw = entry.value.message
            entry.next_match = by_text[raw]
            by_text[raw] = entry
        end
        local selected, kind
        for i = window.first, window.last do
            local entry = window.records[i]
            local msg = entry.value
            if data.destination_preview_failed and entry.complete and msg.source == "fail_info" and msg.phase == "preview" then
                preview_failures[msg.message] = true
            end
            if entry.complete and (msg.source == "show_tip" or msg.ok_cancel == false) then
                local warning = by_text[msg.message]
                if warning then
                    by_text[msg.message] = warning.next_match
                    warning.matched = true
                    warning.value.matched_ui_time = msg.time
                    selected, kind = msg, warning.value.type
                elseif data.destination_preview_failed and msg.source == "show_tip" and msg.phase == "preview"
                    and preview_failures[msg.message] then
                    selected, kind = msg, nil
                elseif entry.apply_road and type(data.before) == "table" and type(data.after) == "table"
                    and tostring(data.before.road_id) == entry.apply_road and tostring(data.after.road_id) == entry.apply_road
                    and type(data.before.template_key) == "string" and data.before.template_key == data.after.template_key then
                    selected, kind = msg, nil
                elseif window.method == "road.structure_set" and msg.source == "show_tip" and
                    (msg.phase == "preview" or msg.phase == "submit") and
                    msg.message == "仅能在挖方超过10米的段落布设隧道" then
                    selected, kind = msg, nil
                end
            end
        end
        return selected, kind
    end

    function api.finish(generation, ok, value)
        local window = active
        local reply = ok and {result = value} or {error = type(value) == "table" and value
            or {code = "E_INTERNAL", message = tostring(value)}}
        if not window or window.generation ~= generation then return reply end
        local live_job = current()
        active = nil
        local body = reply.result or reply.error
        local data = body.data or {}
        local rejection, kind
        local measured = body.code == "E_NOT_APPLIED" and data.before ~= nil and data.after ~= nil
        local native = data.native_return
        local refused_save = body.code == "E_GAME_STATE" and type(native) == "table"
            and native.method == "SaveGameArchive" and native.value == false
        if live_job and (ok or measured or refused_save) then
            rejection, kind = correlate(window, data)
        end
        local messages, pending = {}, window.warnings
        local wi = pending.first
        for i = window.first, window.last do
            local entry = window.records[i]
            while wi <= pending.last and pending[wi].seq < entry.seq do
                if ok or pending[wi].matched then messages[#messages + 1] = pending[wi].value end
                wi = wi + 1
            end
            messages[#messages + 1] = entry.value
        end
        for i = wi, pending.last do
            if ok or pending[i].matched then messages[#messages + 1] = pending[i].value end
        end
        if ok then body.game_messages = messages else
            data.messages = messages
            if rejection then
                body.code, body.message = "E_GAME_REJECTED", rejection.message
                data.source, data.title, data.ok_cancel = rejection.source, rejection.title, rejection.ok_cancel
                data.type, data.dialog_action = kind, rejection.dialog_action
            elseif body.code == "E_NOT_APPLIED" and (#messages > 0 or #window.actions > 0) then
                body.code, body.message = "E_GAME_STATE", "操作后未读回请求的变更"
            elseif body.code == "E_NOT_APPLIED" and data.cleanup_verified == false then
                body.code, body.message = "E_GAME_STATE", "未生成道路预览"
            end
        end
        if #window.actions > 0 then data.dialog_actions = window.actions end
        if window.truncated then data.truncated = true end
        if next(data) then body.data = data end
        return reply
    end
    return api
end
