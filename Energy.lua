-- F7: energy ticks and the five-second mana rule on your power bar: a bright
-- line runs to the next tick (OnUpdate while it shows: animation, VANILLAFORGE §2).
-- Width 6, the player's values. No flash on a tick: 1.4.x drew the line and a
-- flash by the engine and neither showed in play; the player asked for 1.3.0's
-- line with no flash (2026-11-30).
local _, F = ...
local db = UnitFramesDB

local bar = PlayerFrameManaBar
local line = CreateFrame("Frame", nil, bar)
line:SetAllPoints(bar)
line:Hide()
-- OVERLAY: the bar's own fill is drawn on ARTWORK and covered the line wherever the
-- bar was full (the player, 2026-11-30: it showed only on the empty part, never at
-- 100%). The power number and frame art are on PlayerFrameTextureFrame, above.
local spark = bar:CreateTexture(nil, "OVERLAY")
spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
spark:SetBlendMode("ADD")
spark:SetVertexColor(1, 1, 1, 0.9)
local glow = bar:CreateTexture(nil, "OVERLAY")
glow:SetTexture("Interface\\Buttons\\WHITE8X8")
glow:SetBlendMode("ADD")
glow:SetVertexColor(1, 1, 1, 0.45)
glow:SetPoint("CENTER", spark, "CENTER", 0, 0)
local core = bar:CreateTexture(nil, "OVERLAY")
core:SetTexture("Interface\\Buttons\\WHITE8X8")
core:SetPoint("CENTER", spark, "CENTER", 0, 0)
local parts = { spark, glow, core }

-- The tick clock: the line runs from `start` for `period` (2 s; after mana was
-- spent, to the first tick after the five seconds); `beat` is the last tick seen
-- (synced) or guessed.
local start, period, beat, blockedUntil, synced = 0, 2, 0, nil, false
local power, last, width, half, scale, lastX

local function Render()
    local now = GetTime()
    if period > 2 and now >= start + period then start, period = start + period, 2 end
    local elapsed = (now - start) % period
    local x = half + (width - 2 * half) * elapsed / period
    x = math.floor(x * scale + 0.5) / scale -- move only when the screen pixel changes
    if x ~= lastX then lastX = x; spark:SetPoint("CENTER", bar, "LEFT", x, 0) end
end

-- Shown for energy and mana, alive, on a visible bar; laid out when its size changes.
local function Refresh()
    local on = db.energyTicks and bar:IsVisible() and not UnitIsDeadOrGhost("player")
        and (power == 0 or power == 3) and bar:GetWidth() > 0
    if not on then
        line:SetScript("OnUpdate", nil)
        for _, t in ipairs(parts) do t:Hide() end
        return
    end
    if width ~= bar:GetWidth() then
        width = bar:GetWidth()
        local h = bar:GetHeight()
        half = math.min(12, width) / 2
        spark:SetWidth(half * 2); spark:SetHeight(math.min(16, h))
        core:SetWidth(math.min(6, half * 2)); core:SetHeight(math.min(16, h))
        glow:SetWidth(math.min(8, half * 2)); glow:SetHeight(math.min(16, h))
        lastX = nil
    end
    scale = bar:GetEffectiveScale()
    for _, t in ipairs(parts) do t:Show() end
    line:Show()
    line:SetScript("OnUpdate", Render) -- vanillaforge-ignore: countdown-text-per-frame (the tick line's animation)
    Render()
end
F.apply.energyTicks = Refresh

-- Until a gain shows where the server's tick falls, a 2 s cycle from now.
local gain, gainAt, spellGain, spellAt, candidate = 0, nil, 0, nil, nil
local function Reset()
    power, last = UnitPowerType("player"), UnitMana("player")
    gain, gainAt, candidate = 0, nil, nil
    start, period, blockedUntil, synced = GetTime(), 2, nil, false
    beat = start
    Refresh()
end

-- A gain is a tick unless a spell gave it (NamPower SPELL_ENERGIZE_ON_SELF, which
-- can arrive just after the power update: the gain is judged 0.15 s later).
local function Judge()
    local at, amount = gainAt, gain
    if not at then return end -- a reset since
    if spellAt and math.abs(at - spellAt) <= 0.35 then amount = amount - spellGain end
    gain, gainAt, spellGain, spellAt = 0, nil, 0, nil
    if amount <= 0 then return end
    if power == 3 then
        -- 20 a tick, 40 doubled; a smaller last tick fills the bar. Once synced,
        -- an off-phase gain moves the clock only when two come 2 s apart.
        local capped = UnitMana("player") == UnitManaMax("player") and amount <= 44
        local tick = amount >= 20 and amount <= 22 or amount >= 40 and amount <= 44 or capped
        if tick and synced then
            local phase = (at - start) % 2
            if phase >= 0.35 and phase <= 1.65 then
                tick = candidate and at - candidate >= 1.65 and at - candidate <= 2.35
                candidate = at
            else
                candidate = nil
            end
        end
        if tick then start, period, beat, candidate, synced = at, 2, at, nil, true end
    elseif not blockedUntil or at >= blockedUntil then
        start, period, beat, synced = at, 2, at, true
    end
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
    "UI_SCALE_CHANGED", "SPELL_ENERGIZE_ON_SELF" }) do events:RegisterEvent(e) end
events:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
events:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
events:SetScript("OnEvent", function(_, e, _, _, _, kind, amount)
    if e == "SPELL_ENERGIZE_ON_SELF" then
        if kind == power and amount and amount > 0 then
            local now = GetTime()
            if not spellAt or now - spellAt > 0.35 then spellGain = 0 end
            spellGain, spellAt = spellGain + amount, now
        end
    elseif e == "UI_SCALE_CHANGED" then
        Refresh()
    elseif e ~= "UNIT_POWER_UPDATE" or UnitPowerType("player") ~= power then
        Reset()
    else
        local value = UnitMana("player")
        local diff = value - last
        last = value
        if diff < 0 and power == 0 then -- mana spent: five seconds without a tick
            -- The server's 2 s beat goes on through them (ElvUI's oUF_EnergyManaRegen
            -- keeps it): the line runs to its first tick after them. UNVERIFIED on
            -- OctoWoW; the next gain sets the clock again either way.
            local now = GetTime()
            blockedUntil = now + 5
            local ends = synced and beat + math.ceil((blockedUntil - beat) / 2) * 2 or blockedUntil
            start, period = now, ends - now
        elseif diff > 0 then
            if not gainAt then C_Timer.After(0.15, Judge) end
            gain, gainAt = gain + diff, GetTime()
        end
    end
end)
for _, frame in ipairs({ PlayerFrame, bar }) do
    frame:HookScript("OnShow", Refresh)
    frame:HookScript("OnHide", Refresh)
    frame:HookScript("OnSizeChanged", Refresh)
end
Reset()
