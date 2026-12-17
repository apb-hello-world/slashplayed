-- Optional, Forever only. Report the configured 3D ceiling, not an estimate
-- of the internal resolution Blizzard chose for the last frame.
local get = C_CVar and C_CVar.GetCVar or GetCVar
local set = C_CVar and C_CVar.SetCVar or SetCVar
if not get or not set or not GetBindingAction then return end

local function percent(name)
    local value = tonumber(get(name) or "")
    return value and math.floor(value * 100 + .5) or 0
end

local function ready()
    if (InCombatLockdown and InCombatLockdown()) or
       (GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()) or
       (IsModifierKeyDown and IsModifierKeyDown()) or
       (IsPlayerInWorld and not IsPlayerInWorld()) then return false end
    for _, key in ipairs({"F15", "F20"}) do
        local action = GetBindingAction(key, true)
        if action and action ~= "" then return false end
    end
    return true
end

local seq = 0
local function report()
    local maximum = percent("renderScale")
    local minimum = percent("DynamicRenderScaleMin")
    if maximum < 35 or maximum > 100 or minimum > 100 then return nil end
    return string.char(65, 54, maximum, minimum, ready() and 1 or 0,
                       tonumber(get("DynamicRenderScale")) == 1 and 1 or 0, seq)
end

-- SPKeyboard places this small status record in the unused payload of its
-- checksummed focus strip. Nothing is written to chat or saved bindings.
function SlashplayedControlsStatus()
    local ok, data = pcall(report)
    if ok then return data end
end

local listener = CreateFrame("Frame", nil, UIParent)
listener:EnableKeyboard(true)
listener:SetPropagateKeyboardInput(true)
local function adjust(key)
    if not ready() then return end
    local previous = percent("renderScale")
    local minimum = math.max(35, percent("DynamicRenderScaleMin"))
    local nextValue = previous + (key == "F15" and -5 or 5)
    if previous < 35 or previous > 100 or nextValue < minimum or nextValue > 100 then return end
    set("renderScale", nextValue / 100)
    if percent("renderScale") == nextValue then seq = (seq + 1) % 256 end
end
listener:SetScript("OnKeyDown", function(_, key)
    if key == "F15" or key == "F20" then pcall(adjust, key) end
end)
