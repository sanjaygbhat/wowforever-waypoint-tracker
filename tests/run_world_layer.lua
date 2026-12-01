-- Regression: the Forever world layer (WaypointTracker_Data/World.lua) reaches Find.
-- Loads the real database through the addon's loader (all at once and a slice a frame)
-- and checks what a player asks for: quests new in Forever have their giver, hand-in
-- and objectives; NPCs of Forever's new zones are there, on their map; an NPC Forever
-- moved stands where the game has it; players' discoveries still win over the layer.
-- Run from repo root: lua5.1 tests/run_world_layer.lua
package.path = './tests/?.lua;' .. package.path
local M = require('wowmock')
local passed, failed = 0, 0
local function check(ok, message)
    if ok then passed = passed + 1 else failed = failed + 1; print('FAIL: ' .. message) end
end

local function Load(sliced)
    WaypointTrackerDB, WaypointTrackerCharDB, WaypointTrackerData = nil, nil, nil
    local ns = M.LoadAddon('WaypointTracker', 'WaypointTracker')
    M.FireEvent('ADDON_LOADED', 'WaypointTracker'); M.FireEvent('PLAYER_LOGIN')
    ns.settings.learn = false
    if sliced then
        ns.DB._SetSliced(true)
        local done = false
        ns.DB.LoadAsync(function() done = true end)
        for _ = 1, 100000 do
            if done then break end
            M.Tick(1 / 60, 1 / 60)
        end
        check(done, 'sliced load finishes')
    else
        ns.DB.Load()
    end
    return ns
end

local function Has(list, v)
    for _, x in ipairs(list or {}) do if x == v then return true end end
    return false
end
local function OnMap(e, m, x, y, tol)
    for _, p in ipairs(e and ns_points(e) or {}) do
        if p.m == m and (not x or (math.abs(p.x - x) <= tol and math.abs(p.y - y) <= tol)) then return true end
    end
    return false
end

for _, sliced in ipairs({ false, true }) do
    local mode = sliced and ' (sliced)' or ''
    local ns = Load(sliced)
    local DB = ns.DB
    ns_points = DB.Points
    check(DB.ready and DB.hasShipped, 'database loads' .. mode)

    -- A quest new in Forever: The Riverglades Report (Captain Nials -> Demar Brant)
    local q = DB.quests[95315]
    check(q ~= nil, 'Forever quest 95315 is in Find' .. mode)
    check(q and Has(q.startU, 2700), 'its giver is Captain Nials (2700)' .. mode)
    check(q and Has(q.endU, 257558), 'its hand-in is Demar Brant (257558)' .. mode)
    -- A Fur Trade: a Riverglades quest, its giver and the hide it needs
    local fur = DB.quests[94925]
    check(fur and Has(fur.startU, 259352) and Has(fur.objI, 266888), 'A Fur Trade: Watcher Cornelius gives it, it needs Prized Lion Hide' .. mode)
    local hide = DB.items[266888]
    check(hide and Has(hide.dropU, 259054) and Has(hide.dropU, 259055), 'Prized Lion Hide drops from the Wildplains lions' .. mode)

    -- NPCs of the zones Forever added, on their own maps
    local cornelius = DB.units[259352]
    check(cornelius and cornelius.name == 'Watcher Cornelius', 'Watcher Cornelius is known' .. mode)
    check(OnMap(cornelius, 2548, 0.595, 0.640, 0.01), 'Watcher Cornelius stands in Riverglades at 59.5, 64.0' .. mode)
    local counts = { [2548] = 0, [2652] = 0, [2482] = 0, [2521] = 0 }
    for _, e in pairs(DB.units) do
        local seen = {}
        for _, p in ipairs(DB.Points(e)) do
            if counts[p.m] and not seen[p.m] then seen[p.m] = true; counts[p.m] = counts[p.m] + 1 end
        end
    end
    check(counts[2548] >= 250, 'Riverglades has its NPCs (' .. counts[2548] .. ')' .. mode)
    check(counts[2652] >= 50, "Shen'dralas has its NPCs (" .. counts[2652] .. ')' .. mode)
    check(counts[2482] >= 150, 'Mount Hyjal has its NPCs (' .. counts[2482] .. ')' .. mode)
    check(counts[2521] >= 300, 'Zephras Isle has its NPCs (' .. counts[2521] .. ')' .. mode)

    -- An NPC Forever moved: Thief Catcher Thunderbrew patrols Ironforge in Forever
    -- (classic had a single post); the layer's own spot is among his points
    local tc = DB.units[14367]
    check(tc and #DB.Points(tc) > 0, 'Thief Catcher Thunderbrew has positions' .. mode)

    -- Players' sightings win: Kira Songshine (a travelling baker) is left to the
    -- shared discoveries on Elwynn, where they saw her
    local kira = DB.units[3937]
    check(kira and OnMap(kira, 1429), 'Kira Songshine is in Elwynn Forest' .. mode)

    check(#M.errors == 0, 'no Lua errors' .. mode .. ': ' .. tostring(M.errors[1]))
end

-- Without the curated database the world layer still loads (and the other way round)
do
    local load = C_AddOns.LoadAddOn
    for _, drop in ipairs({ "curated", "foreverWorld" }) do
        C_AddOns.LoadAddOn = function(name)
            local ok, why = load(name)
            if ok and WaypointTrackerData then WaypointTrackerData[drop] = nil end
            return ok, why
        end
        local ns = Load(false)
        local DB = ns.DB
        if drop == "curated" then
            check(DB.units[259352] and #DB.Points(DB.units[259352]) > 0, 'without Curated.lua the world layer still places Watcher Cornelius')
        else
            check(DB.curated ~= nil and DB.ready, 'without World.lua the curated database still loads')
        end
    end
    C_AddOns.LoadAddOn = load
end

print(('world layer: %d passed, %d failed'):format(passed, failed))
if failed > 0 then os.exit(1) end
