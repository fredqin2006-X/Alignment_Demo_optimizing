-- Reflected controls only. No game process or hook result supplies fixture text.
local M = {}
function M.widget(fields)
    fields = fields or {}
    fields.IsValid = function() return true end
    fields.IsVisible = function(self) return self.visible ~= false end
    fields.IsInViewport = function(self) return self.attached == true end
    fields.GetParent = function(self) return self.parent end
    fields.GetAddress = function(self) return self end
    return fields
end
function M.label(raw)
    return M.widget({TextBlock = M.widget({GetText = function() return {ToString = function() return raw end} end})})
end
function M.box(title, message, choice)
    return M.widget({Text_Title = M.label(title), Text_Message = M.label(message), SizeBox_OK = M.widget(),
        SizeBox_Cancel = M.widget({visible = choice}), Button_Cancel = M.widget(),
        OnUserConfirmed = function(self, answer) self.answer = answer end,
        OnAnimationCloseFinished = function(self) self.attached = false end})
end
function M.tips()
    local panel = M.widget({items = {}, GetChildrenCount = function(p) return #p.items end,
        GetChildAt = function(p, i) return p.items[i + 1] end})
    return M.widget({attached = true, CanvasPanel = panel})
end
return M
