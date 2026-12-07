-- Collapsing Star counter. Native API boundaries are simulated; the real spell
-- IDs, the button override and which values are secret must be checked in game.
local frames, now, checks = {}, 100, 0
local function check(value, message) checks = checks + 1; assert(value, message) end
local function noop() end
local secret = {}
function issecretvalue(value) return rawequal(value, secret) end
function issecrettable() return false end
local Frame = {}
Frame.__index = function(_, key)
    if Frame[key] then return Frame[key] end
    if key:match("^Set") or key:match("^Enable") or key:match("^Clear") or key:match("^Stop")
        or key:match("^Start") then return noop end
end
function CreateFrame(kind, _, parent)
    local frame = setmetatable({ kind = kind, parent = parent, scripts = {}, events = {}, shown = true, text = "" }, Frame)
    frames[#frames + 1] = frame
    return frame
end
function Frame:SetScript(name, callback) self.scripts[name] = callback end
function Frame:RegisterEvent(event) self.events[event] = true end
function Frame:RegisterUnitEvent(event) self.events[event] = true end
function Frame:UnregisterAllEvents() self.events = {} end
function Frame:RegisterForDrag() end
function Frame:SetText(value) self.text = value end
function Frame:GetText() return self.text end
function Frame:GetFont() return "Fonts\\2002.TTF", 14, "" end
function Frame:GetCenter() return 500, 400 end
function Frame:IsShown() return self.shown end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:EnableMouse(value) self.mouse = value end
function Frame:CreateFontString() return CreateFrame("FontString", nil, self) end
UIParent = CreateFrame("Frame")
local env = { class = "DEMONHUNTER", spec = 1480, override = nil, auras = {}, secretAuras = false, combat = false }
function GetTime() return now end
function UnitClass() return "악마사냥꾼", env.class end
function GetSpecialization() return 3 end
function GetSpecializationInfo() return env.spec, "포식" end
function InCombatLockdown() return env.combat end
C_Spell = {
    GetOverrideSpell = function(id) return id == 1217605 and env.override or id end,
    GetBaseSpell = function(id) return id end,
    GetSpellName = function(id) return ({ [1221150] = "붕괴하는 별", [1217605] = "탈태", [5555] = "붕괴하는 별" })[id] or ("주문" .. id) end,
}
C_UnitAuras = { GetPlayerAuraBySpellID = function(id)
    if env.secretAuras then return nil end
    return env.auras[id]
end }
C_Secrets = { ShouldSpellAuraBeSecret = function() return env.secretAuras end }
MimQoLDB = { starTracker = true, starTrackerHold = 8 }
assert(loadfile("StarTracker.lua"))()
local api = MimQoLStarTracker
local driver
for _, frame in ipairs(frames) do if frame.scripts.OnEvent then driver = frame end end
local function event(name, ...) if driver.events[name] then driver.scripts.OnEvent(driver, name, ...) end end
local function tick(seconds)
    for _ = 1, math.floor((seconds or 0.2) / 0.2 + 0.5) do
        now = now + 0.2
        driver.scripts.OnUpdate(driver, 0.2)
    end
end
local function cast(id) event("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", id) end
local function label()
    for _, frame in ipairs(frames) do
        if frame.kind == "FontString" and frame.text:find("회$") then return frame.text end
    end
end

event("PLAYER_LOGIN")
check(driver.events.UNIT_SPELLCAST_SUCCEEDED, "Devourer registers cast tracking")
check(not api.GetState().shown, "nothing shows before a Metamorphosis")

-- Button override as the form signal: counts casts, ends when the button returns.
cast(1217605); env.override = 1221150; tick(0.4)
check(api.GetState().active and api.GetState().count == 0 and label() == "0회", "Metamorphosis opens a count at zero")
cast(1221150); cast(1221150); cast(999)
check(api.GetState().count == 2 and label() == "2회", "only Collapsing Star casts count")
cast(secret)
check(api.GetState().count == 2, "a secret cast ID is ignored without error")
tick(2); cast(1221150)
check(api.GetState().count == 3, "count continues through the form")
env.override = nil; tick(0.2)
check(api.GetState().active, "a brief loss of the signal does not end the count")
tick(0.6)
local s = api.GetState()
check(not s.active and s.holding and s.count == 3 and s.shown, "form end holds the result")
tick(9)
check(not api.GetState().shown and not api.GetState().holding, "held result expires")

-- A replacement star ID is learned from the button and from its name.
cast(1217605); env.override = 7777; tick(0.4); cast(7777); cast(5555)
check(api.GetState().count == 2, "override ID and same-named spell count as the star")
-- A new Metamorphosis starts from zero.
cast(1217605)
check(api.GetState().active and api.GetState().count == 0, "a new Metamorphosis restarts the count")

-- Readable Impending Apocalypse stacks correct a missed cast.
cast(1221150); env.auras[1227707] = { applications = 3 }; tick(0.2)
check(api.GetState().count == 3, "readable stacks raise the count")
env.auras[1227707] = nil; cast(1221150)
check(api.GetState().count == 3, "casts do not double count below the seen stacks")
event("PLAYER_DEAD")
check(not api.GetState().active and api.GetState().holding, "death closes the count")
tick(9)

-- No readable signal at all (secret auras, no override): ends with the fight.
env.override, env.secretAuras, env.combat = nil, true, true
cast(1221150); tick(5)
check(api.GetState().active and api.GetState().count == 1, "a star cast alone opens a count that survives unknown signals")
env.combat = false; event("PLAYER_REGEN_ENABLED")
check(not api.GetState().active and api.GetState().holding, "leaving combat closes a count with no form signal")
tick(9)
env.secretAuras = false

-- Layout edits and preview keep a running count; preview shows a sample otherwise.
check(api.Preview() and label() == "3회", "preview shows the sample")
cast(1217605); env.override = 1221150; cast(1221150); MimQoLDB.starTrackerSize = 40; api.ApplyLayout(); api.Preview()
check(api.GetState().count == 1 and label() == "1회", "layout and preview keep the real count")
local moved
check(api.SetMoving(true, function(value) moved = value end) and api.IsMoving(), "move mode starts")
MimQoLDB.starTracker = false; api.ApplySettings()
check(not api.IsMoving() and moved == false and not api.GetState().shown, "disabling ends move mode and hides")
check(not driver.events.UNIT_SPELLCAST_SUCCEEDED, "disabled feature drops its events")
MimQoLDB.starTracker = true; env.spec = 577; api.ApplySettings()
check(not driver.events.UNIT_SPELLCAST_SUCCEEDED, "other specs are not tracked")
env.spec = 1480; event("PLAYER_SPECIALIZATION_CHANGED", "player")
check(driver.events.UNIT_SPELLCAST_SUCCEEDED, "switching to Devourer starts tracking")
print("star_tracker_smoke: " .. checks .. " checks passed")
