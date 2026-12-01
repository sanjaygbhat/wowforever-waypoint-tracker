-- Regression: "Stop navigating" (CurseForge comment, 2026-11-30: the clear
-- key didn't close the arrow). Clearing the arrow's waypoint moves the arrow
-- on to a route's next stop, the closest other waypoint or the tracked quest,
-- so it never went away. Stop navigating ends the route, lets go of the
-- quest and leaves the arrow with nothing, from the key binding, /wp stop,
-- Ctrl+click on the minimap button and the Addon Compartment, and the quick menu.
-- Run from repo root: lua5.1 tests/run_stop_navigating.lua
package.path = './tests/?.lua;' .. package.path
local M = require('wowmock')
local passed, failed = 0, 0
local function check(ok, message)
    if ok then passed = passed + 1 else failed = failed + 1; print('FAIL: ' .. message) end
end

local ID = 'stoptest01'
local pts = {
    { m = 37, x = .40, y = .40, t = 'One' },
    { m = 37, x = .45, y = .45, t = 'Two' },
    { m = 37, x = .50, y = .50, t = 'Three' },
}
WaypointTrackerDB = { routes = { list = { [ID] = { id = ID, v = 1, name = 'Stop test', cat = 'quests', mode = 'order',
    author = 'Tester-Realm', src = 'mine', made = 1, pts = pts } } } }
WaypointTrackerCharDB = nil
local ns = M.LoadAddon('WaypointTracker', 'WaypointTracker')
M.FireEvent('ADDON_LOADED', 'WaypointTracker'); M.FireEvent('PLAYER_LOGIN'); M.FireEvent('PLAYER_ENTERING_WORLD')
ns.Set('realRoutes', false)
M.Tick(1)
local WP, Routes = ns.WP, ns.Routes
M.player.wx, M.player.wy, M.player.inst = -1000, -1500, 0

local function Fresh()
    if Routes.Run() then Routes.Stop(true) end
    WP.ClearAll(true)
    M.superTracked = 0
    ns.Set('followQuest', false)
    M.Tick(.7)
end

-- 1. Two plain waypoints: clear moves on, stop does not.
Fresh()
local a = WP.Add(37, .30, .30, { title = 'A', silent = true })
local b = WP.Add(37, .60, .60, { title = 'B', silent = true, setActive = true })
WaypointTracker_ClearActive()
check(WP.GetActive() == a, 'clear moves the arrow on to the other waypoint (the reported behaviour)')
check(type(WaypointTracker_StopNavigating) == 'function', 'the stop binding has a function')
WaypointTracker_StopNavigating()
check(WP.GetActive() == nil, 'stop leaves the arrow with no waypoint')
check(WP.Count() == 0, 'stop takes away the waypoint the arrow was on')
local c = WP.Add(37, .30, .30, { title = 'C', silent = true, setActive = false })
local d = WP.Add(37, .70, .70, { title = 'D', silent = true, setActive = true })
WaypointTracker_StopNavigating()
check(WP.GetActive() == nil and WP.IsValid(c) and not WP.IsValid(d), 'other waypoints stay in the list, the arrow stays off')
M.Tick(2)
check(WP.GetActive() == nil, 'and nothing puts the arrow back')

-- 2. A route: stop ends it.
Fresh()
check(Routes.Start(ID) ~= false and Routes.Run() ~= nil and WP.GetActive() ~= nil, 'setup: route started')
WaypointTracker_ClearActive()
check(WP.GetActive() ~= nil and Routes.Run() ~= nil, 'clear only skips a route stop')
WaypointTracker_StopNavigating()
check(Routes.Run() == nil, 'stop ends the route')
check(WP.GetActive() == nil and WP.Count() == 0, 'stop removes the route stops and the arrow')
M.Tick(2)
check(WP.GetActive() == nil, 'the route does not come back')

-- 3. Following the tracked quest: stop lets go and it isn't followed again
-- until a quest is tracked again.
Fresh()
M.quests = { { id = 101, title = 'The Fargodeep Mine', onMap = { [37] = { .39, .82 } } },
    { id = 102, title = 'Report to Gryan', complete = true, next = { 52, .56, .47 } } }
ns.Set('followQuest', true)
M.superTracked = 101; M.FireEvent('SUPER_TRACKING_CHANGED'); M.Tick(.7)
local q = WP.GetActive()
check(q and q.source == 'quest', 'setup: the tracked quest is followed')
WaypointTracker_StopNavigating()
check(WP.GetActive() == nil, 'stop lets go of the followed quest')
M.FireEvent('QUEST_LOG_UPDATE'); M.Tick(.7)
check(WP.GetActive() == nil, 'a quest log update does not follow the same quest again')
M.superTracked = 102; M.FireEvent('SUPER_TRACKING_CHANGED'); M.Tick(.7)
check(WP.GetActive() and WP.GetActive().source == 'quest', 'tracking another quest is followed again')
WaypointTracker_StopNavigating()
M.superTracked = 101; M.FireEvent('SUPER_TRACKING_CHANGED'); M.Tick(.7)
check(WP.GetActive() and WP.GetActive().source == 'quest', 'tracking the first quest again is followed again')

-- 3b. Review findings (1.6.0): the stopped quest, clicked again, is followed again
-- after its waypoint goes; Stop with nothing followed lets nothing go; a ghost's
-- stopped corpse waypoint does not come back; a click stops a route without chat.
Fresh()
M.quests = { { id = 101, title = 'The Fargodeep Mine', onMap = { [37] = { .39, .82 } } },
    { id = 102, title = 'Report to Gryan', complete = true, next = { 52, .56, .47 } } }
ns.Set('followQuest', true)
M.superTracked = 101; M.FireEvent('SUPER_TRACKING_CHANGED'); M.Tick(.7)
WaypointTracker_StopNavigating()
check(WP.GetActive() == nil, 'setup: stopped following quest 101')
ns.Follow.TrackQuest(101)
local clicked = WP.GetActive()
check(clicked and clicked.source == 'quest', 'clicking the stopped quest follows it')
WP.Remove(clicked, true, true)
M.FireEvent('QUEST_LOG_UPDATE'); M.Tick(.7)
check(WP.GetActive() and WP.GetActive().source == 'quest', 'and the tracked quest is followed again after its waypoint goes')
check(rawget(_G, 'dismissed') == nil, 'no stray global')

Fresh()
ns.Set('followQuest', true)
M.quests = { { id = 103, title = 'No position yet' } }
M.superTracked = 103; M.FireEvent('SUPER_TRACKING_CHANGED'); M.Tick(.7)
check(WP.GetActive() == nil, 'setup: a tracked quest with no position')
WaypointTracker_StopNavigating()
M.quests[1].onMap = { [37] = { .5, .5 } }
M.FireEvent('QUEST_LOG_UPDATE'); M.Tick(.7)
check(WP.GetActive() and WP.GetActive().source == 'quest', 'stopping with nothing followed does not block the quest once it has a position')

Fresh()
local chatBefore = #(M.chat or {})
check(Routes.Start(ID) ~= false and Routes.Run() ~= nil, 'setup: route started again')
local printed = {}
local print0 = ns.Print
ns.Print = function(msg, force) printed[#printed + 1] = tostring(msg) end
ns.StopNavigating(true)
ns.Print = print0
check(Routes.Run() == nil and #printed == 0, 'a click stops the route without a chat line (' .. tostring(printed[1]) .. ')')
check(Routes.Run() == nil and not (WaypointTrackerCharDB and WaypointTrackerCharDB.routeRun), 'and nothing of the run is kept')

Fresh()
ns.Set('corpseWaypoint', true)
M.player.dead = true; M.FireEvent('PLAYER_DEAD')
M.player.ghost = true; M.FireEvent('PLAYER_ALIVE'); M.Tick(1.5)
local body = WP.GetActive()
check(body and body.source == 'corpse', 'setup: as a ghost the arrow points to the body')
WaypointTracker_StopNavigating()
check(WP.GetActive() == nil, 'stop takes the body waypoint away')
M.FireEvent('ZONE_CHANGED_NEW_AREA'); M.Tick(1.5)
check(WP.GetActive() == nil, 'and a loading screen does not put it back')
M.player.dead, M.player.ghost = false, false; M.FireEvent('PLAYER_UNGHOST'); M.Tick(.5)
check(WP.GetActive() == nil, 'nor does coming back to life')

-- 4. Clicking: Ctrl+left-click on the minimap button and on the compartment;
-- without Ctrl they still open the window.
Fresh()
ns.Set('minimapButton', true)
local button
for _, f in ipairs(M.frames or {}) do
    if f.GetName and f:GetName() == 'WaypointTrackerMinimapButton' then button = f end
end
button = button or _G.WaypointTrackerMinimapButton
check(button ~= nil, 'the minimap button exists')
WP.Add(37, .60, .60, { title = 'E', silent = true, setActive = true })
WP.Add(37, .30, .30, { title = 'F', silent = true, setActive = false })
if button then
    M.ctrl = true
    button:GetScript('OnClick')(button, 'LeftButton')
    M.ctrl = false
    check(WP.GetActive() == nil, 'Ctrl+click on the minimap button stops navigating')
    check(WP.Count() == 1, 'and keeps the other waypoint')
end
WP.SetActive(WP.List()[1], true)
M.ctrl = true
WaypointTracker_OnAddonCompartmentClick(nil, 'LeftButton', UIParent)
M.ctrl = false
check(WP.GetActive() == nil, 'Ctrl+click on the Addon Compartment entry stops navigating')
ns.Window.Hide()
WaypointTracker_OnAddonCompartmentClick(nil, 'LeftButton', UIParent)
check(ns.Window.IsShown(), 'a plain click on the compartment still opens the window')
ns.Window.Hide()

-- 5. /wp stop and nothing to stop.
Fresh()
WP.Add(37, .60, .60, { title = 'G', silent = true, setActive = true })
SlashCmdList.WAYPOINTTRACKER('stop')
check(WP.GetActive() == nil, '/wp stop stops navigating')
check(ns.StopNavigating() == false, 'stopping with nothing going reports nothing stopped')
local ok, err = pcall(WaypointTracker_StopNavigating)
check(ok, 'the binding with nothing going runs without error: ' .. tostring(err))

-- 6. The quick menu has the entry.
local labels = {}
local function Collect(desc)
    local root = {}
    local function node()
        local n = {}
        function n:CreateTitle() return node() end
        function n:CreateDivider() end
        function n:CreateCheckbox(label) labels[#labels + 1] = label; return node() end
        function n:CreateButton(label) labels[#labels + 1] = label; return node() end
        function n:SetEnabled() end
        function n:SetTooltip() end
        function n:SetOnEnter() end
        return n
    end
    ns.QuickMenu.Build(node())
end
Collect()
local found = false
for _, l in ipairs(labels) do if l == ns.L.BINDING_STOP then found = true end end
check(found, 'the quick menu has Stop navigating')

check(#M.errors == 0, 'no Lua errors: ' .. tostring(M.errors[1]))
print(('stop navigating: %d passed, %d failed'):format(passed, failed))
if failed > 0 then os.exit(1) end
