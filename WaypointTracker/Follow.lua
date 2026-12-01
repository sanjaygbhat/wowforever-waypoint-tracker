-- Follow: the arrow can pick up
--   * the game's own map pin (Ctrl + click on the map in the default UI, or
--     clicking a map pin link someone shared in chat), and
--   * the quest you're tracking (optional).
local _, ns = ...
local L, WP, Places = ns.L, ns.WP, ns.Places

-- ---------------------------------------------------------------------------
-- The game's map pin
-- ---------------------------------------------------------------------------
local function ImportMapPin()
    -- (checked first so a pin you placed with this off isn't picked up later)
    if not WP.IsNewPin() or not ns.Get("followMapPins") then
        return
    end
    local point = C_Map.GetUserWaypoint()
    if not point or not point.uiMapID or not point.position then
        return
    end
    local x, y = ns.XY(point.position)
    x, y = ns.Num(x), ns.Num(y)
    if not x or not y or WP.IsOurBlizzardPin(point.uiMapID, x, y) then
        return
    end
    WP.Add(point.uiMapID, x, y, { title = L.MAP_PIN_NAME, source = "mappin" })
end

-- Clicking a map pin link runs the game's own code, which places the pin,
-- tracks it and opens the map. Wait until it has finished before we look,
-- so we never run in the middle of it.
local importPending = false
ns.RegisterEvent("USER_WAYPOINT_UPDATED", function()
    if importPending then
        return
    end
    importPending = true
    C_Timer.After(0, function()
        importPending = false
        ns.Call(ImportMapPin)
    end)
end)

-- ---------------------------------------------------------------------------
-- The quest you're tracking
-- ---------------------------------------------------------------------------
local questWp, questID, clickedQuest
-- a quest the player stopped navigating to (ns.StopNavigating): the game's tracked
-- quest isn't followed again until another is tracked or it is clicked
local dismissed
-- questWp's quest stage when it was placed, and whether the game's marker
-- on your map placed it
local questStage, questFromMap
local beforeDeath -- corpse navigation restores this after resurrection
local Follow = {}
ns.Follow = Follow

local function ClearQuestWaypoint()
    if questWp and WP.IsValid(questWp) then
        WP.Remove(questWp, true)
    end
    questWp, questID, clickedQuest, questStage, questFromMap = nil, nil, nil, nil, nil
end

local function Ask(fn, id)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, id)
    if ok then return ns.Plain(v) end
end

-- Done or not, and which objectives are finished (not how far along).
local function Stage(id)
    local log = type(C_QuestLog) == "table" and C_QuestLog or {}
    local stage = Ask(log.IsComplete, id) == true and "done" or "open"
    local objectives = Ask(log.GetQuestObjectives, id)
    if type(objectives) == "table" then
        for _, o in ipairs(objectives) do
            stage = stage .. (type(o) == "table" and ns.Plain(o.finished) == true and "+" or "-")
        end
    end
    return stage
end

-- Explicit clicks and automatic super-tracking share one waypoint. A click
-- works even when automatic following is off, and immediately takes the arrow.
-- A click looks the quest up as always; automatic updates ask Places to
-- reuse its recent continent scan ("auto").
local function TrackQuest(id, explicit)
    id = ns.Int(ns.Num(id))
    if not id then return end
    if explicit then Places.FollowQuest(id) end
    local ok, m, x, y, kind = pcall(Places.QuestPosition, id, not explicit and "auto" or nil)
    if not ok then return end
    m, x, y = ns.Int(ns.Num(m)), ns.Num(x), ns.Num(y)
    if not m or not x or not y or x < 0 or x > 1 or y < 0 or y > 1 then return end
    local changedQuest = id ~= questID
    if questWp and WP.IsValid(questWp) and not changedQuest and questWp.m == m and math.abs(questWp.x - x) < 0.002 and math.abs(questWp.y - y) < 0.002 then
        if explicit then WP.SetActive(questWp, true) end
        return questWp
    end
    -- The game's marker shows one of the quest's objective areas, and can
    -- hop to another as you move or cross into another zone. An update keeps
    -- the area the marker gave until an objective is finished or the quest
    -- is done (or it can't be reached from here); a click picks again.
    local stage = Stage(id)
    if not explicit and not changedQuest and questFromMap and stage == questStage
        and questWp and WP.IsValid(questWp) and ns.Geo.GetVector(questWp) then
        return questWp
    end
    local wasActive = questWp and WP.GetActive() == questWp
    local previous = questWp
    local preference = not changedQuest and previous and previous.travelPreference
    local chosen = not changedQuest and previous and previous.travelChosen
    local travelTrip = not changedQuest and previous and previous.travelTrip
    if questWp and WP.IsValid(questWp) then
        WP.Remove(questWp, true, true)
    end
    local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and ns.Str(C_QuestLog.GetTitleForQuestID(id))
    questWp = WP.Add(m, x, y, {
        title = title,
        persistent = false,
        silent = true,
        source = "quest",
        noReuse = true, -- Follow removes this object; never borrow a user's pin.
        -- a newly tracked quest takes the arrow; an update keeps what you had
        setActive = explicit or (changedQuest and not (ns.IsPlayerDead and ns.IsPlayerDead())) or wasActive or WP.GetActive() == nil,
    })
    questID = questWp and id or nil
    questStage, questFromMap = stage, kind == "map"
    if questWp then
        questWp.travelPreference, questWp.travelChosen = preference or nil, chosen or nil
        questWp.travelTrip = travelTrip or nil
        if previous and beforeDeath == previous then beforeDeath = questWp end
    end
    return questWp
end

function Follow.TrackQuest(id)
    dismissed = nil
    local wp = TrackQuest(id, true)
    if wp then
        WP.UserChose() -- (a click on the quest's icon; what follows it by itself is not)
        clickedQuest = questID
        ns.Fire("QUEST_TRACKING_CHANGED")
    end
    return wp
end

-- Stop navigating (ns.StopNavigating): the quest the arrow followed is let go,
-- and the game's tracked quest isn't followed again until another is tracked.
-- Nothing followed: nothing is let go (a quest with no position yet stays followable).
function Follow.Dismiss()
    -- (questID stays set while a quest is followed, also once Stop has taken its waypoint)
    local had = questID ~= nil
    if had then
        local id = questID or clickedQuest
        if ns.Get("followQuest") and C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID then
            local tracked = ns.Num(C_SuperTrack.GetSuperTrackedQuestID())
            if tracked and tracked ~= 0 then id = tracked end
        end
        dismissed = id
    end
    beforeDeath = nil
    ClearQuestWaypoint()
    if had then ns.Fire("QUEST_TRACKING_CHANGED") end
    return had
end

-- The quest you picked was deselected (its tracker icon clicked again).
function Follow.StopQuest(id)
    if id and clickedQuest == id then
        ClearQuestWaypoint()
        ns.Fire("QUEST_TRACKING_CHANGED")
    end
end

function Follow.GetTrackedQuestID()
    return questWp and WP.IsValid(questWp) and WP.GetActive() == questWp and questID or nil
end

local function UpdateTrackedQuest()
    -- Removing an explicit waypoint must not recreate it at the next log event.
    if clickedQuest and not (questWp and WP.IsValid(questWp)) then clickedQuest = nil end
    if clickedQuest and C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        local ok, index = pcall(C_QuestLog.GetLogIndexForQuestID, clickedQuest)
        if ok and not (issecretvalue and issecretvalue(index)) then
            index = ns.Num(index)
            if not index or index == 0 then ClearQuestWaypoint() end
        end
    end
    local id = clickedQuest
    if not id and ns.Get("followQuest") then
        id = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and ns.Num(C_SuperTrack.GetSuperTrackedQuestID())
    end
    if not id or id == 0 then
        ClearQuestWaypoint()
        Places.FollowQuest(nil)
        return
    end
    if id == dismissed and not clickedQuest then return end
    TrackQuest(id)
end

-- Quest events come in bursts; look at most twice a second.
local pending = false
local function Schedule()
    if pending then
        return
    end
    pending = true
    C_Timer.After(0.5, function()
        pending = false
        ns.Call(UpdateTrackedQuest)
    end)
end

ns.RegisterEvent("SUPER_TRACKING_CHANGED", function()
    if ns.Get("followQuest") then
        clickedQuest = nil
        -- Untracked: the next quest tracked (even this one again) is looked up afresh.
        local id = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and ns.Num(C_SuperTrack.GetSuperTrackedQuestID())
        if not id or id == 0 then Places.FollowQuest(nil) end
        if id ~= dismissed then dismissed = nil end
    end
    Schedule()
end)
ns.RegisterEvent("QUEST_TURNED_IN", function(id)
    id = ns.Num(id)
    if id and id == clickedQuest then ClearQuestWaypoint() end
    Schedule()
end)
for _, event in ipairs({ "QUEST_LOG_UPDATE", "ZONE_CHANGED_NEW_AREA" }) do
    ns.RegisterEvent(event, Schedule)
end
ns.On("LOGIN", Schedule)
ns.On("SETTING_CHANGED", function(key)
    if key == "followQuest" or key == nil then
        Schedule()
    end
end)

-- ---------------------------------------------------------------------------
-- Your corpse: dying drops a waypoint on your body and points the arrow at
-- it. Releasing your spirit points the arrow at it again (whatever took it
-- meanwhile), and coming back to life removes it and puts back the waypoint
-- you had.
-- ---------------------------------------------------------------------------
local corpseWp, deathMap, reached

local function HasCorpseWaypoint()
    return corpseWp ~= nil and WP.IsValid(corpseWp)
end

local function IsDead()
    return UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") and true or false
end
ns.IsPlayerDead = IsDead

local function AddCorpse(m, x, y)
    if HasCorpseWaypoint() then
        return
    end
    local active = WP.GetActive()
    if active and active.source ~= "corpse" then
        beforeDeath = active
    end
    corpseWp = WP.Add(m, x, y, { title = L.CORPSE_NAME, source = "corpse", persistent = false, silent = true, noReuse = true })
end

local function OnDeath()
    reached = false
    if not ns.Get("corpseWaypoint") then
        return
    end
    local m, x, y = ns.Geo.GetPlayerMapPosition()
    deathMap = m or C_Map.GetBestMapForUnit("player")
    if m then
        AddCorpse(m, x, y)
    end
end

-- Where the game says your body is: asked on the map you're on, the map you
-- died on, and the maps around them (the game only answers for a map that
-- holds the body).
local function CorpsePosition()
    if not (C_DeathInfo and C_DeathInfo.GetCorpseMapPosition) then
        return nil
    end
    local tried = {}
    local function Try(m)
        while m and m ~= 0 and not tried[m] do
            tried[m] = true
            local ok, pos = pcall(C_DeathInfo.GetCorpseMapPosition, m)
            if ok and pos then
                local x, y = ns.XY(pos)
                x, y = ns.Num(x), ns.Num(y)
                if x and y and (x > 0 or y > 0) and x <= 1 and y <= 1 then
                    return m, x, y
                end
            end
            local info = C_Map.GetMapInfo and C_Map.GetMapInfo(m)
            m = info and info.parentMapID
        end
    end
    local m, x, y = Try(C_Map.GetBestMapForUnit("player"))
    if not m then
        m, x, y = Try(deathMap)
    end
    return m, x, y
end

-- As a ghost (after releasing, or logging in as one) the game knows where
-- the body is, even after dying somewhere that has no position.
local function OnGhost()
    if not ns.Get("corpseWaypoint") or not (UnitIsGhost and UnitIsGhost("player")) or reached then
        return
    end
    if not HasCorpseWaypoint() then
        local m, x, y = CorpsePosition()
        if m then
            AddCorpse(m, x, y)
        end
    end
    -- the arrow goes to your body, whatever was picked up while you were dead
    if HasCorpseWaypoint() and WP.GetActive() ~= corpseWp then
        WP.SetActive(corpseWp, true)
    end
end

local function OnAlive()
    -- PLAYER_ALIVE also fires when you release your spirit
    if IsDead() then
        -- a moment later: the game places you at the graveyard first
        C_Timer.After(0.5, function()
            ns.Call(OnGhost)
        end)
        return
    end
    if HasCorpseWaypoint() then
        local wasActive = WP.GetActive() == corpseWp
        local restore = wasActive and beforeDeath and WP.IsValid(beforeDeath) and beforeDeath
        WP.Remove(corpseWp, true, restore and true or false)
        if restore then
            WP.SetActive(restore, true)
        end
    end
    corpseWp, beforeDeath, deathMap, reached = nil, nil, nil, false
end

-- walking up to your body counts: don't put the waypoint back
ns.On("ARRIVED", function(wp)
    if wp == corpseWp then
        reached = true
        -- Auto-clear would otherwise advance to the nearest unrelated pin,
        -- leaving no corpse object for OnAlive to restore from. Restore now;
        -- any destination the player selects afterwards remains their choice.
        if WP.GetActive() == corpseWp and beforeDeath and WP.IsValid(beforeDeath) then
            WP.SetActive(beforeDeath, true)
        end
    end
end)

ns.RegisterEvent("PLAYER_DEAD", OnDeath)
ns.RegisterEvent("PLAYER_ALIVE", OnAlive)
ns.RegisterEvent("PLAYER_UNGHOST", OnAlive)
-- releasing inside a dungeon, or a loading screen, puts you on another map
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do
    ns.RegisterEvent(event, function()
        if IsDead() then
            C_Timer.After(1, function()
                ns.Call(OnGhost)
            end)
        end
    end)
end
ns.On("LOGIN", OnGhost)

-- ---------------------------------------------------------------------------
-- Stop navigating: end the route you're following, let go of the followed
-- quest and take the arrow's waypoint away without moving on to another.
-- Your other waypoints stay in the list. True when something was stopped.
-- ---------------------------------------------------------------------------
-- quiet: no chat line from the route ending (a click; the arrow going is the answer)
function ns.StopNavigating(quiet)
    local stopped = false
    local Routes = ns.Routes
    if Routes and Routes.Run and Routes.Run() then
        Routes.Stop(true, quiet)
        stopped = true
    end
    local wp = WP.GetActive()
    if wp then
        -- the body's waypoint, stopped as a ghost, is not put back at the next loading screen
        if wp == corpseWp then reached = true end
        WP.Remove(wp, true, true)
        stopped = true
    end
    if Follow.Dismiss() then stopped = true end
    return stopped
end

function WaypointTracker_StopNavigating()
    if ns.StopNavigating(true) then
        ns.Print(L.NAV_STOPPED)
    else
        ns.Print(L.NO_WAYPOINT_ACTIVE, true)
    end
end
