-- F7: energy ticks and the five-second mana rule on your power bar: a bright
-- line runs to the next tick and the bar's bottom edge flashes on each tick.
-- The engine draws both, so no Lua runs per frame: the line rides the fill of
-- an unseen timer bar (### statusBar:SetTimerDuration), the flash is an Alpha
-- animation (### AnimationGroup), and Lua wakes once a tick to start the next.
-- Width 6, the player's values.
local _, F = ...
local db = UnitFramesDB

local bar = PlayerFrameManaBar
-- The clock: its fill's right edge is the line. Inset by half the line on each
-- side, so the line stays on the bar.
local clock = CreateFrame("StatusBar", nil, bar)
clock:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
clock:SetStatusBarColor(0, 0, 0, 0)
clock:Hide()
local span = C_DurationUtil.CreateDuration()
clock:SetTimerDuration(span) -- the bar keeps the object and follows its new spans
local spark = bar:CreateTexture(nil, "ARTWORK")   -- below the OVERLAY power text
spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
spark:SetBlendMode("ADD")
spark:SetVertexColor(1, 1, 1, 0.9)
spark:SetPoint("CENTER", clock:GetStatusBarTexture(), "RIGHT", 0, 0)
local glow = bar:CreateTexture(nil, "ARTWORK")
glow:SetTexture("Interface\\Buttons\\WHITE8X8")
glow:SetBlendMode("ADD")
glow:SetVertexColor(1, 1, 1, 0.45)
glow:SetPoint("CENTER", spark, "CENTER", 0, 0)
local core = bar:CreateTexture(nil, "ARTWORK")
core:SetTexture("Interface\\Buttons\\WHITE8X8")
core:SetPoint("CENTER", spark, "CENTER", 0, 0)
local pulse = bar:CreateTexture(nil, "ARTWORK")
pulse:SetTexture("Interface\\Buttons\\WHITE8X8")
pulse:SetBlendMode("ADD")
pulse:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
-- The tick's flash: the bright bottom edge and a white wash over the whole bar,
-- fading out over 0.4 s. Built as our animations that show in play (Auras,
-- Bags): hidden at rest, then shown at full alpha and played from the start. A
-- texture resting at alpha 0 and restarted with an offset showed no flash in
-- play (1.4.0 to 1.4.2).
local wash = bar:CreateTexture(nil, "ARTWORK")
wash:SetTexture("Interface\\Buttons\\WHITE8X8")
wash:SetBlendMode("ADD")
wash:SetAllPoints(bar)
local FLASHES = {}
for _, t in ipairs({ pulse, wash }) do
    t:Hide()
    local g = t:CreateAnimationGroup()
    g:SetToFinalAlpha(true) -- no full-alpha frame between the end and the hide
    local fade = g:CreateAnimation("Alpha")
    fade:SetFromAlpha(t == pulse and 1 or 0.4); fade:SetToAlpha(0); fade:SetDuration(0.4)
    g:SetScript("OnFinished", function() t:Hide() end)
    FLASHES[#FLASHES + 1] = { t, g }
end
local function Flash(play)
    for _, f in ipairs(FLASHES) do
        f[2]:Stop()
        f[1]:SetAlpha(1)
        f[1]:SetShown(play)
        if play then f[2]:Play() end
    end
end
local parts = { spark, glow, core }

-- The tick clock: the last tick (start), the period (2 s, or 5 s after mana was
-- spent), and whether a real tick has been seen (synced: until then no flash).
local start, period, blockedUntil, synced = 0, 2, nil, false
local power, last, width, on, wake

-- The period running now on the clock, its flash, and one wake at its end.
local function Run()
    local now = GetTime()
    if period == 5 and now >= blockedUntil then start, period = blockedUntil, 2 end
    if now >= start + period then start = start + math.floor((now - start) / period) * period end
    span:SetTimeSpan(start, start + period)
    -- A tick: at the end of a period, or the first tick seen (a resync just after
    -- a flash leaves it playing).
    if synced and period == 2 and now - start < 0.4 and not FLASHES[1][2]:IsPlaying() then Flash(true) end
    if wake then wake:Cancel() end
    wake = C_Timer.NewTimer(start + period - now, Run)
end

-- Shown for energy and mana, alive, on a visible bar; laid out when its size changes.
local function Refresh()
    on = db.energyTicks and bar:IsVisible() and not UnitIsDeadOrGhost("player")
        and (power == 0 or power == 3) and bar:GetWidth() > 0
    if not on then
        if wake then wake:Cancel(); wake = nil end
        Flash(false)
        clock:Hide()
        for _, t in ipairs(parts) do t:Hide() end
        return
    end
    if width ~= bar:GetWidth() then
        width = bar:GetWidth()
        local h = bar:GetHeight()
        local half = math.min(12, width) / 2
        clock:ClearAllPoints()
        clock:SetPoint("TOPLEFT", bar, "TOPLEFT", half, 0)
        clock:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -half, 0)
        spark:SetWidth(half * 2); spark:SetHeight(math.min(16, h))
        core:SetWidth(math.min(6, half * 2)); core:SetHeight(math.min(16, h))
        glow:SetWidth(math.min(8, half * 2)); glow:SetHeight(math.min(16, h))
        pulse:SetWidth(width); pulse:SetHeight(math.min(4, h))
    end
    clock:Show()
    for _, t in ipairs(parts) do t:Show() end
    Run()
end
F.apply.energyTicks = Refresh

-- Until a gain shows where the server's tick falls, a 2 s cycle from now, unflashed.
local gain, gainAt, spellGain, spellAt, candidate = 0, nil, 0, nil, nil
local function Reset()
    power, last = UnitPowerType("player"), UnitMana("player")
    gain, gainAt, candidate = 0, nil, nil
    start, period, blockedUntil, synced = GetTime(), 2, nil, false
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
        if tick then start, period, candidate, synced = at, 2, nil, true end
    elseif not blockedUntil or at >= blockedUntil then
        start, period, synced = at, 2, true
    end
    if on then Run() end
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
    "SPELL_ENERGIZE_ON_SELF" }) do events:RegisterEvent(e) end
events:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
events:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
events:SetScript("OnEvent", function(_, e, _, _, _, kind, amount)
    if e == "SPELL_ENERGIZE_ON_SELF" then
        if kind == power and amount and amount > 0 then
            local now = GetTime()
            if not spellAt or now - spellAt > 0.35 then spellGain = 0 end
            spellGain, spellAt = spellGain + amount, now
        end
    elseif e ~= "UNIT_POWER_UPDATE" or UnitPowerType("player") ~= power then
        Reset()
    else
        local value = UnitMana("player")
        local diff = value - last
        last = value
        if diff < 0 and power == 0 then -- mana spent: five seconds without a tick
            start, period = GetTime(), 5
            blockedUntil = start + 5
            if on then Run() end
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
