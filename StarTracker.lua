-- Devourer Demon Hunter: how many Collapsing Stars were cast in this Void
-- Metamorphosis. The count comes from public cast IDs; the Impending
-- Apocalypse stacks are only a correction when they happen to be readable.
local METAMORPHOSIS = 1217605
local META_CASTS = { [1217605] = true, [191427] = true, [200166] = true }
local COLLAPSING_STAR = 1221150
local VOID_FORM_AURA = 1217607
local IMPENDING_APOCALYPSE = 1227707
local HAVOC, VENGEANCE = 577, 581
-- "Not in void form" must hold this long before the count is closed.
local END_CONFIRM = 0.4
-- Right after the cast the form signals may not have switched yet.
local START_GRACE = 1
local FLASH_SECONDS = 0.6
local PREVIEW_SECONDS = 8
local INTERVAL = 0.2
local SAMPLE = 3

local driver = CreateFrame("Frame")
local frame, moving, onMoving, tracking, preview, debugCasts
local state = {}
local starIDs = { [COLLAPSING_STAR] = true }
local elapsed = 0

local function isSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value)
end

local function readable(func, ...)
    if type(func) ~= "function" then return nil end
    local ok, value = pcall(func, ...)
    if not ok or isSecret(value) then return nil end
    if type(value) == "table" and type(issecrettable) == "function" and issecrettable(value) then return nil end
    return value
end

local function field(data, key)
    local ok, value = pcall(function() return data[key] end)
    if not ok or isSecret(value) then return nil end
    return value
end

local function setting(key, fallback)
    local value = type(MimQoLDB) == "table" and MimQoLDB[key]
    if value == nil then return fallback end
    return value
end

local function enabled()
    return setting("starTracker", true) == true
end

local function now()
    return GetTime()
end

local function isDevourer()
    local ok, _, class = pcall(UnitClass, "player")
    if not ok or isSecret(class) or class ~= "DEMONHUNTER" then return false end
    local api = C_SpecializationInfo or {}
    local index = readable(api.GetSpecialization or GetSpecialization)
    if type(index) ~= "number" or index < 1 then return false end
    local specID = readable(api.GetSpecializationInfo or GetSpecializationInfo, index)
    return type(specID) == "number" and specID > 0 and specID ~= HAVOC and specID ~= VENGEANCE
end

local function spellName(spellID)
    local api = C_Spell or {}
    local name = readable(api.GetSpellName, spellID)
    if type(name) ~= "string" then
        local info = readable(api.GetSpellInfo, spellID)
        name = type(info) == "table" and field(info, "name") or nil
    end
    return type(name) == "string" and name or nil
end

-- Diagnostics (/mq stardebug, session only). Only plain values are formatted.
local function log(format, ...)
    if not debugCasts then return end
    print("|cffffd100[MimQoL 붕괴하는 별]|r " .. string.format(format, ...))
end

-- A missing aura means "absent" only when the client says it is not secret.
local function auraPublic(spellID)
    local api = C_Secrets
    if api and type(api.ShouldSpellAuraBeSecret) == "function" then
        return readable(api.ShouldSpellAuraBeSecret, spellID) == false
    end
    return readable(InCombatLockdown) == false
end

-- true: in void form, false: certainly not, nil: cannot tell. A negative is
-- trusted only from a signal that was seen positive during this count.
local function formSignal()
    local override = readable(C_Spell and C_Spell.GetOverrideSpell, METAMORPHOSIS)
    if type(override) == "number" and override > 0 and override ~= METAMORPHOSIS then
        if not starIDs[override] then
            starIDs[override] = true
            log("탈태 버튼이 %d(%s)로 바뀜 → 붕괴하는 별로 기억", override, spellName(override) or "?")
        end
        state.sawOverride = true
        return true
    end
    local aura = readable(C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID, VOID_FORM_AURA)
    if aura ~= nil then
        state.sawAura = true
        return true
    end
    if state.sawOverride and override == METAMORPHOSIS then return false end
    if state.sawAura and auraPublic(VOID_FORM_AURA) then return false end
    return nil
end

local function readStacks()
    local aura = readable(C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID, IMPENDING_APOCALYPSE)
    if type(aura) ~= "table" then return nil end
    local stacks = field(aura, "applications")
    if type(stacks) ~= "number" then return nil end
    -- A buff without a shown count still means one cast.
    return math.max(1, stacks)
end

local function count()
    return math.max(state.casts or 0, state.stacks or 0)
end

local function placeFrame()
    if not frame then return end
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER",
        tonumber(setting("starTrackerX", 0)) or 0, tonumber(setting("starTrackerY", 120)) or 120)
end

local function applyFont()
    if not frame then return end
    local size = tonumber(setting("starTrackerSize", 32)) or 32
    size = math.max(12, math.min(96, size))
    local font = frame.count:GetFont()
    if font then
        frame.count:SetFont(font, size, "OUTLINE")
        frame.tag:SetFont(font, math.max(10, math.floor(size * 0.5 + 0.5)), "OUTLINE")
    end
    frame:SetSize(math.max(200, size * 7), size * 2)
end

local function createFrame()
    if frame then return end
    frame = CreateFrame("Frame", nil, UIParent)
    -- Below windows such as the map and bags; above the world only.
    frame:SetFrameStrata("LOW")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame.count = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    frame.count:SetPoint("TOP", 0, 0)
    frame.tag = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.tag:SetPoint("TOP", frame.count, "BOTTOM", 0, -2)
    frame.tag:SetTextColor(0.8, 0.8, 0.8)
    for _, text in ipairs({ frame.count, frame.tag }) do
        text:SetShadowColor(0, 0, 0, 0.9)
        text:SetShadowOffset(2, -2)
    end
    frame:SetScript("OnDragStart", function(self) if moving then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if not moving then return end
        local x, y = self:GetCenter()
        local px, py = UIParent:GetCenter()
        if x and y and px and py then
            MimQoLDB.starTrackerX = math.floor(x - px + 0.5)
            MimQoLDB.starTrackerY = math.floor(y - py + 0.5)
        end
        placeFrame()
        if onMoving then onMoving(true) end
    end)
    frame:Hide()
    applyFont()
    placeFrame()
end

local function render()
    local time = now()
    if preview and time >= preview then preview = nil end
    if state.holdUntil and time >= state.holdUntil then state = {} end
    local showing = enabled() and (state.active or state.holdUntil or moving or preview)
    if not showing then
        if frame then frame:Hide() end
        return
    end
    createFrame()
    local value, label
    if state.active then
        value, label = count(), spellName(COLLAPSING_STAR) or "붕괴하는 별"
    elseif state.holdUntil then
        value, label = state.result or 0, "이번 탈태"
    else
        value, label = SAMPLE, (spellName(COLLAPSING_STAR) or "붕괴하는 별") .. " (미리보기)"
    end
    frame.count:SetText(value .. "회")
    frame.tag:SetText(label)
    if state.active and state.flashUntil and time < state.flashUntil then
        frame.count:SetTextColor(1, 0.82, 0)
    else
        frame.count:SetTextColor(0.6, 0.55, 1)
    end
    frame:Show()
end

local function start(reason)
    state = { active = true, casts = 0, startedAt = now() }
    log("집계 시작 (%s)", reason)
end

local function finish(reason)
    if not state.active then return end
    local result = count()
    local hold = math.max(0, math.min(30, tonumber(setting("starTrackerHold", 8)) or 8))
    log("집계 종료 (%s): %d회", reason, result)
    if result > 0 and hold > 0 then
        state = { holdUntil = now() + hold, result = result }
    else
        state = {}
    end
    render()
end

local function isStar(spellID)
    if starIDs[spellID] then return true end
    if readable(C_Spell and C_Spell.GetBaseSpell, spellID) == COLLAPSING_STAR then
        starIDs[spellID] = true
        return true
    end
    local name, starName = spellName(spellID), spellName(COLLAPSING_STAR)
    if name and starName and name == starName then
        starIDs[spellID] = true
        return true
    end
    return false
end

local function onCast(spellID)
    if isSecret(spellID) or type(spellID) ~= "number" then
        log("시전 성공: 비밀 ID (판정 불가)")
        return
    end
    local verdict = "무시"
    if META_CASTS[spellID] or readable(C_Spell and C_Spell.GetBaseSpell, spellID) == METAMORPHOSIS
        and not isStar(spellID) then
        -- The button is the star while in form, so this cast opens a new one.
        if state.active then finish("새 탈태") end
        start("탈태 시전")
        verdict = "탈태 → 새 집계"
    elseif isStar(spellID) then
        if not state.active then start("붕괴하는 별 시전") end
        state.casts = state.casts + 1
        state.flashUntil = now() + FLASH_SECONDS
        verdict = "붕괴하는 별 → " .. count() .. "회"
    end
    log("시전 성공 %d(%s): %s", spellID, spellName(spellID) or "?", verdict)
    render()
end

local function tick()
    if state.active then
        local stacks = readStacks()
        if stacks and stacks > (state.stacks or 0) then
            if stacks > count() then log("임박한 종말 %d중첩으로 보정", stacks) end
            state.stacks = stacks
        end
        local signal = formSignal()
        if signal == false and now() - state.startedAt >= START_GRACE then
            state.outSince = state.outSince or now()
            if now() - state.outSince >= END_CONFIRM then finish("탈태 종료") end
        else
            state.outSince = nil
        end
    end
    render()
end

local function stopMoving(notify)
    if not moving then return end
    local callback = onMoving
    moving, onMoving = false, nil
    if frame then frame:EnableMouse(false) end
    if notify and callback then callback(false) end
end

-- Position, font and hold only; never touches the running count.
local function applyLayout()
    if frame then
        applyFont()
        placeFrame()
    end
    render()
end

local function applySettings()
    if not enabled() then
        stopMoving(true)
        preview = nil
    end
    local want = enabled() and isDevourer()
    if want == tracking then applyLayout(); return end
    tracking = want
    state = {}
    driver:UnregisterAllEvents()
    driver:RegisterEvent("PLAYER_LOGIN")
    driver:RegisterEvent("PLAYER_ENTERING_WORLD")
    driver:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
    if want then
        driver:RegisterEvent("PLAYER_DEAD")
        driver:RegisterEvent("PLAYER_REGEN_ENABLED")
        if type(driver.RegisterUnitEvent) == "function" then
            driver:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        else
            driver:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
        end
    end
    applyLayout()
end

-- The frame also has to expire the preview and the held result when the
-- class is not tracked, so the ticker always runs while something shows.
driver:SetScript("OnUpdate", function(_, delta)
    elapsed = elapsed + delta
    if elapsed < INTERVAL then return end
    elapsed = 0
    if tracking or preview or state.holdUntil then tick() end
end)

driver:SetScript("OnEvent", function(_, event, unit, _, spellID)
    if event == "PLAYER_LOGIN" then applySettings(); return end
    if isSecret(unit) then return end
    if event == "PLAYER_SPECIALIZATION_CHANGED" then
        if unit == "player" or unit == nil then applySettings() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- The spec may not have been readable at login; a running count stays.
        if tracking ~= (enabled() and isDevourer()) then applySettings() end
    elseif not tracking then
        return
    elseif event == "PLAYER_DEAD" then
        finish("사망")
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- Without a readable form signal the fight's end closes the count.
        if state.active and formSignal() ~= true then finish("전투 종료") end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if unit == "player" then onCast(spellID) end
    end
end)
driver:RegisterEvent("PLAYER_LOGIN")

_G.MimQoLStarTracker = {
    ApplySettings = applySettings,
    ApplyLayout = applyLayout,
    -- A running or held count stays on screen; the sample shows otherwise.
    Preview = function()
        if not enabled() then return false end
        if preview and not moving then
            preview = nil
        else
            preview = now() + PREVIEW_SECONDS
        end
        render()
        return true
    end,
    SetMoving = function(value, callback)
        if not value then
            stopMoving(false)
            preview = nil
            render()
            return false
        end
        if not enabled() then return false end
        moving, onMoving = true, callback
        render()
        frame:EnableMouse(true)
        return true
    end,
    IsMoving = function() return moving == true end,
    -- Session only: prints every player cast while tracking, with the verdict.
    ToggleDebug = function()
        debugCasts = not debugCasts
        return debugCasts
    end,
    -- For tests.
    GetState = function()
        return { active = state.active == true, count = state.active and count() or (state.result or 0),
            holding = state.holdUntil ~= nil, shown = frame ~= nil and frame:IsShown() }
    end,
}
