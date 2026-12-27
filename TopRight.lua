-- F9: Blizzard's buffs, debuffs and weapon enchants at the top right, each area
-- moved with Ctrl+Shift; each hand's poison over its weapon, main hand left; F10's
-- borders. The stock buttons redraw themselves every frame (BuffFrame.xml: the
-- buttons' BuffButton_OnUpdate, TemporaryEnchantFrame's BuffFrame_Enchant_OnUpdate,
-- BuffFrame's flash clock). Here the time left is a countdown on the icon (F12),
-- the flash an animation, and a button runs its stock redraw only while it holds
-- the tooltip.
local _, F = ...
local db = UnitFramesDB

local function Area(name, label, width, height, x, y)
    local area = CreateFrame("Frame", "UnitFrames" .. name, UIParent)
    area:SetWidth(width); area:SetHeight(height)
    area:SetFrameStrata("LOW")
    if not area:IsUserPlaced() then area:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", x, y) end
    F.Movable(area, label)
    area.buttons = {}
    return area
end
local buffs = Area("TopBuffs", "Buffs", 275, 70, -250, -13)
local debuffs = Area("TopDebuffs", "Debuffs", 275, 35, -250, -95)
local enchants = Area("Enchants", "Weapon enchants", 65, 30, -180, -13)
local areas = { buffs, debuffs }

-- The stock clocks. BuffFrame's paces the tooltip's redraw (TOOLTIP_UPDATE_TIME):
-- it runs while a button holds the tooltip, as does that button's stock redraw.
-- TemporaryEnchantFrame's drew the enchants' flash and time; the flash is the
-- animation below and Weapons lays them out on their events, so it never runs.
local frameClock = BuffFrame:GetScript("OnUpdate")
BuffFrame:SetScript("OnUpdate", nil)
TemporaryEnchantFrame:SetScript("OnUpdate", nil)
local hovered = {}
local function Hover(b, on)
    if (hovered[b] or false) == on then return end
    hovered[b] = on or nil
    b:SetScript("OnUpdate", on and b.stock or nil) -- vanillaforge-ignore: countdown-text-per-frame (the stock tooltip, while hovered)
    BuffFrame:SetScript("OnUpdate", next(hovered) and frameClock or nil) -- vanillaforge-ignore: countdown-text-per-frame (while hovered)
end

-- The flash of a button's last BUFF_WARNING_TIME seconds, played by the engine
-- (### AnimationGroup): the stock look (BuffFrame.lua: 0.75 s each way down to
-- BUFF_MIN_ALPHA). Played from the start, as Auras' pulse that shows in play: the
-- energy flash, played with an offset, never showed (1.4.0-1.4.3).
local FLASH = BUFF_FLASH_TIME_ON
local function Flash(b, on)
    if b.flashing == on then return end
    b.flashing = on
    if on then
        b.flash:Play()
    else
        b.flash:Stop()
        b:SetAlpha(1)
    end
end

-- When each button starts to flash (its last BUFF_WARNING_TIME seconds); one
-- shared timer wakes at the earliest. It is armed again only when that moment
-- comes sooner, so an aura change makes no new timer or closure (a timer each
-- was 0.5 KB/s of garbage, /lag 2026-11-17). GetTime() reads the clock live
-- (Time.md "GetTimeCached()"), so a wake can come a little early: it waits the
-- rest. Giving up there left wakeAt set and no timer, and no buff flashed again.
local flashAt, wakeAt, wake, Wake = {}, nil, nil, nil
local function Arm(at)
    if wakeAt and wakeAt <= at then return end
    if wake then wake:Cancel() end
    wakeAt = at
    wake = C_Timer.NewTimer(at - GetTime(), Wake)
end
Wake = function()
    wake = nil
    local now, at = GetTime() + 0.01, wakeAt
    wakeAt = nil
    if not at then return end
    if now < at then return Arm(at) end
    for b, at in pairs(flashAt) do
        if at <= now then flashAt[b] = nil; Flash(b, true) end
    end
    for _, at in pairs(flashAt) do Arm(at) end
end

-- The countdown from the time left, and the flash in its last seconds.
local function Countdown(b, left)
    if not left or left <= 0 then
        flashAt[b] = nil
        b.cd:Clear(); b.ends = nil
        return Flash(b, false)
    end
    local ends = GetTime() + left
    if not b.ends or math.abs(b.ends - ends) > 0.1 then
        b.ends = ends
        b.cd:SetCooldown(GetTime(), left)
        flashAt[b] = left > BUFF_WARNING_TIME and ends - BUFF_WARNING_TIME or nil
        if flashAt[b] then Arm(flashAt[b]) end
    end
    Flash(b, left <= BUFF_WARNING_TIME)
end

-- Shown buttons, eight to a line, closing up round hidden ones: from the left
-- (the switch on) or from the right; once a frame after they change. The enchants are placed by Weapons: only they
-- swap (BuffFrame_Enchant_OnUpdate gives TempEnchant1 the off hand when it has one).
local pending
local function Layout()
    pending = nil
    for _, area in ipairs(areas) do
        local n = 0
        for _, b in ipairs(area.buttons) do
            if b:IsShown() then
                b:ClearAllPoints()
                local row = -math.floor(n / 8) * 35
                if db.topFromLeft then b:SetPoint("TOPLEFT", area, "TOPLEFT", (n % 8) * 35, row)
                else b:SetPoint("TOPRIGHT", area, "TOPRIGHT", -(n % 8) * 35, row) end
                n = n + 1
            end
        end
    end
end
local function LayoutSoon()
    if not pending then pending = true; C_Timer.After(0, Layout) end
end

local function Setup(b, area)
    local name = b:GetName()
    b:SetParent(area)
    b.stock = b:GetScript("OnUpdate")
    b:SetScript("OnUpdate", nil)
    _G[name .. "Duration"]:SetAlpha(0) -- the stock label; the countdown replaces it
    _G[name .. "Icon"]:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    -- The stock icon and count are on BACKGROUND (BuffFrame.xml:9-18), the edge's
    -- layer, and one layer draws in no fixed order: the edge hid the icon.
    _G[name .. "Icon"]:SetDrawLayer("ARTWORK")
    _G[name .. "Count"]:SetDrawLayer("OVERLAY")
    b.border = _G[name .. "Border"]
    b.cd = F.Cooldown(b, 12)
    b.cd:SetDrawSwipe(false)
    b.edge = F.Edge(b)
    b.flash = b:CreateAnimationGroup()
    b.flash:SetLooping("BOUNCE")
    local fade = b.flash:CreateAnimation("Alpha")
    fade:SetFromAlpha(1); fade:SetToAlpha(BUFF_MIN_ALPHA); fade:SetDuration(FLASH)
    b:HookScript("OnEnter", function() Hover(b, true) end)
    b:HookScript("OnLeave", function() Hover(b, false) end)
    area.buttons[#area.buttons + 1] = b
end


-- After the stock BuffButton_Update (every PLAYER_AURAS_CHANGED): hidden when the
-- aura has no icon or shows elsewhere (SuperWoW's GetPlayerBuffID names it), then
-- its countdown. An aura with no icon (a tracking aura such as Find Herbs) would
-- be a bare grey edge; the rows under the frames leave those out too.
-- Per spell ID: its name, or false when its aura has no icon. Read once: the two
-- reads made new strings for every button at every change (0.13 KB/s, /lag
-- 2026-11-18).
-- GAP: ClassicAPI should give the spell ID of a GetPlayerBuff index: this is all
-- UnitFrames needs SuperWoW for.
local auraName = {}
hooksecurefunc("BuffButton_Update", function()
    local b = this -- vanillaforge-ignore: this-global (BuffButton_Update reads it)
    if not b.cd then return end
    local index = b.buffIndex
    local id = index >= 0 and GetPlayerBuffID(index)
    local name = id and auraName[id]
    if id and name == nil then
        name = GetPlayerBuffTexture(index) and (GetSpellInfo(id) or "") or false
        auraName[id] = name
    end
    if index >= 0 and (id and not name or not id and not GetPlayerBuffTexture(index)) then b:Hide()
    elseif name and F.Hidden(name, "player", "top") then b:Hide() end
    Countdown(b, b:IsShown() and b.untilCancelled ~= 1 and GetPlayerBuffTimeLeft(index))
    local shown = b:IsShown() and true or false
    if b.wasShown ~= shown then b.wasShown = shown; LayoutSoon() end
end)
hooksecurefunc("BuffButtons_UpdatePositions", LayoutSoon) -- it re-anchors stock buttons

-- A new duration is an update in UNIT_AURA_DELTA (Events.md, updatedAuraInstanceIDs);
-- the stock redraw that caught one each frame is off, so the shown icons read
-- their time again. An aura added or gone waits for the stock update, which
-- renumbers them. UNVERIFIED: that a stun's time (diminishing returns included)
-- arrives after PLAYER_AURAS_CHANGED; the second Cheap Shot showed no time at
-- the top right (2026-11-18).
local times = CreateFrame("Frame")
times:RegisterUnitEvent("UNIT_AURA_DELTA", "player")
times:SetScript("OnEvent", function(_, _, _, info)
    if info.isFullUpdate or info.addedAuraInstanceIDs or info.removedAuraInstanceIDs
        or not info.updatedAuraInstanceIDs then return end
    for _, area in ipairs(areas) do
        for _, b in ipairs(area.buttons) do
            if b:IsShown() and b.untilCancelled ~= 1 then Countdown(b, GetPlayerBuffTimeLeft(b.buffIndex)) end
        end
    end
end)

-- The weapons: the stock redraw once per change (WEAPON_ENCHANT_CHANGED fires on
-- apply, renew, removal and each charge; WEAPON_SLOT_CHANGED on a new weapon).
local poisons, missed, bag = {}, {}, {}
-- GAP: the icon of a temporary enchant (a DLL could give the item that made it).
-- The item of the enchant's name in your bags (the poison itself), else its spell's.
local function PoisonIcon(id)
    if not id or id == 0 then return nil end
    if poisons[id] then return poisons[id] end
    local info = C_Item.GetEnchantInfo(id)
    if not info then return nil end
    if (missed[id] or 0) > GetTime() then return info.spellID and select(3, GetSpellInfo(info.spellID)) end
    missed[id] = GetTime() + 60 -- not in the bags: look again in a minute, not at every charge
    for b = 0, 4 do
        for s = 1, C_Container.GetContainerNumSlots(b) do
            local item = C_Container.GetContainerItemInfo(b, s, bag)
            if item and item.itemName and item.iconFileID and string.find(item.itemName, info.name, 1, true) == 1 then
                poisons[id] = item.iconFileID
                return poisons[id]
            end
        end
    end
    return info.spellID and select(3, GetSpellInfo(info.spellID))
end

local function Weapons()
    BuffFrame_Enchant_OnUpdate(0)
    local _, mainMs, _, mainID, _, offMs, _, offID = C_Item.GetWeaponEnchantInfo()
    for _, b in ipairs(enchants.buttons) do
        local main = b:GetID() == 16
        local ms, id = main and mainMs or offMs, main and mainID or offID
        Countdown(b, b:IsShown() and ms and ms / 1000)
        local poison = b:IsShown() and PoisonIcon(id)
        F.Texture(b.poison, poison or nil)
        b.poison:SetShown(poison and true or false)
        local quality = b:IsShown() and GetInventoryItemQuality("player", b:GetID())
        if quality and quality >= 0 then b.edge:SetVertexColor(GetItemQualityColor(quality)) end
        b.edge:SetShown(quality and quality >= 0 and true or false)
        if b.hand ~= b:GetID() then -- by the hand it shows, main hand left; the stock update swaps them
            b.hand = b:GetID()
            b:ClearAllPoints()
            b:SetPoint("TOPRIGHT", enchants, "TOPRIGHT", b.hand == 17 and 0 or -35, 0)
        end
    end
end

-- Areas and switches.
local function Shown()
    buffs:SetShown(db.topBuffs)
    debuffs:SetShown(db.topDebuffs)
    enchants:SetShown(db.enchants)
end
function F.TopRight()
    Shown()
    local was = this -- vanillaforge-ignore: this-global (BuffButton_Update reads its button from it)
    for _, area in ipairs(areas) do
        for _, b in ipairs(area.buttons) do this = b; BuffButton_Update() end -- vanillaforge-ignore: this-global (BuffButton_Update reads it)
    end
    this = was
    Weapons()
end
F.apply.topBuffs, F.apply.topDebuffs, F.apply.enchants = F.TopRight, F.TopRight, F.TopRight
F.apply.topFromLeft = LayoutSoon

local i = 0
while _G["BuffButton" .. i] do
    local b = _G["BuffButton" .. i]
    Setup(b, b.buffFilter == "HARMFUL" and debuffs or buffs)
    if b.buffFilter ~= "HARMFUL" then -- a debuff keeps the stock border in its dispel colour
        b.edge:SetVertexColor(0.15, 0.15, 0.15, 1)
        b.edge:Show()
    end
    i = i + 1
end
for n = 1, 2 do
    local b = _G["TempEnchant" .. n]
    Setup(b, enchants)
    b.border:SetAlpha(0) -- quality belongs to the weapon, drawn by the edge
    b.poison = b:CreateTexture(nil, "OVERLAY")
    b.poison:SetAllPoints(_G["TempEnchant" .. n .. "Icon"])
    b.poison:SetTexCoord(0.07, 0.93, 0.07, 0.93)
end

local events = CreateFrame("Frame")
events:RegisterEvent("WEAPON_ENCHANT_CHANGED")
events:RegisterEvent("WEAPON_SLOT_CHANGED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", Weapons)

F.TopRight() -- the switches and every button once at load
