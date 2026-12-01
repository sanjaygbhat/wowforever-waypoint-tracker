-- Chat commands: /wp and /waypoint always, plus /way, /wayb and /cway
-- unless another arrow addon already owns them.
local _, ns = ...
local L, Geo, WP = ns.L, ns.Geo, ns.WP

local function Help()
    ns.Print(L.HELP_HEADER, true)
    -- when another addon owns /way, /wp does the same job
    local wayTaken = ns.IsOtherArrowAddonPresent()
    for _, key in ipairs({ "HELP_OPEN", "HELP_OPTIONS", "HELP_EDITMODE", "HELP_WAY", "HELP_WAY_SEARCH", "HELP_FIND", "HELP_HERE", "HELP_SHARE", "HELP_CLEAR", "HELP_STOP", "HELP_LIST", "HELP_ARROW", "HELP_CLOSEST", "HELP_TREASURE", "HELP_TREASURE_SHOW", "HELP_TREASURE_STATUS", "HELP_ROUTES", "HELP_ROUTES_MORE", "HELP_TRAVEL", "HELP_HELP" }) do
        local line = L[key]
        if wayTaken then
            line = line:gsub("/way ", "/wp ")
        end
        DEFAULT_CHAT_FRAME:AddMessage("   " .. line)
    end
end

local function List()
    local list = WP.List()
    if #list == 0 then
        ns.Print(L.NO_WAYPOINTS, true)
        return
    end
    ns.Print(L.LIST_HEADER, true)
    local activeWp = WP.GetActive()
    for i, wp in ipairs(list) do
        local dist = Geo.GetVector(wp)
        local line = ("   %d. %s%s"):format(i, WP.Describe(wp), dist and (" - " .. Geo.FormatDistance(dist)) or "")
        if wp == activeWp then
            line = "|cffffd100" .. line .. "|r"
        end
        DEFAULT_CHAT_FRAME:AddMessage(line)
    end
end

-- The map for "[zone] x y": the zone typed, or the one you're in. Prints
-- what's wrong and returns nil when it can't tell.
local function ResolveZone(zoneText)
    local mapID
    if zoneText == "" then
        mapID = C_Map.GetBestMapForUnit("player")
        if not mapID then
            ns.Print(L.NO_POSITION, true)
            return
        end
    elseif zoneText:match("^#%d+$") then
        mapID = tonumber(zoneText:sub(2))
        if not Geo.IsValidMap(mapID) then
            ns.Print(L.UNKNOWN_ZONE:format(zoneText), true)
            return
        end
    else
        local extra
        mapID, extra = Geo.FindZone(zoneText)
        local suggestions = type(extra) == "table" and extra or nil
        if mapID and extra == true then
            -- typo fixed for you ("trisifal" -> Tirisfal Glades)
            ns.Print(L.USING_ZONE:format(Geo.GetMapName(mapID)), true)
        end
        if not mapID then
            ns.Print(L.UNKNOWN_ZONE:format(zoneText), true)
            if suggestions and #suggestions > 0 then
                ns.Print(L.DID_YOU_MEAN:format(table.concat(suggestions, ", ")), true)
            end
            return
        end
    end
    return mapID
end

-- "/way [zone] x y [name]"
local function AddFromText(msg)
    local zoneText, x, y, title = Geo.ParseWayArgs(msg)
    if not x then
        -- no coordinates, just a name: "/way hogger" goes to Hogger, or
        -- opens Find when the name isn't exact or matches several things
        if msg:find("%a") or msg:find("[\128-\255]") then
            return ns.Find.Way(msg)
        end
        ns.Print(L.INVALID_COORDS, true)
        return
    end
    local mapID = ResolveZone(zoneText)
    if not mapID then
        return
    end
    local wp = WP.Add(mapID, x / 100, y / 100, { title = title })
    if not wp then
        ns.Print(L.INVALID_COORDS, true)
    end
    return wp
end
ns.AddFromText = AddFromText

-- "/wp share [zone] x y [name]" puts a spot in the chat box without setting
-- a waypoint; "/wp share [name]" shares where you stand.
local function ShareFromText(msg)
    local zoneText, x, y, title = Geo.ParseWayArgs(msg)
    local spot
    if not x then
        spot = ns.Share.MySpot(msg)
        if not spot then
            ns.Print(L.NO_POSITION, true)
            return
        end
    else
        local mapID = ResolveZone(zoneText)
        if not mapID then
            return
        end
        spot = ns.Share.Spot(mapID, x / 100, y / 100, title)
        if not spot then
            ns.Print(L.INVALID_COORDS, true)
            return
        end
    end
    -- the chat box you typed this in is emptied and closed once the command
    -- finishes, so open it again a moment later with the message in it
    C_Timer.After(0, function()
        ns.Call(ns.Share.ToChatBox, spot)
    end)
    return spot
end
ns.ShareFromText = ShareFromText

local function Clear(rest)
    rest = Geo.Lower(ns.Trim(rest))
    if rest == "all" then
        WP.ClearAll()
    else
        WaypointTracker_ClearActive()
    end
end

local function ToggleTravel(on)
    if on == nil then
        on = not ns.Get("realRoutes")
    end
    ns.Set("realRoutes", on)
    ns.Print(on and L.TRAVEL_NOW_ON or L.TRAVEL_NOW_OFF, true)
    if on and ns.Travel and not ns.Travel.KnowsAnyFlight() then
        ns.Print(L.TRAVEL_OPEN_FLIGHT_MAP, true)
    end
end

function WaypointTracker_ToggleTravel()
    ToggleTravel()
end

local function Handle(msg, isWayCommand)
    msg = ns.Trim(msg)
    local cmd, rest = msg:match("^(%S+)%s*(.-)$")
    cmd = cmd and Geo.Lower(cmd) or ""

    if cmd == "" or cmd == "show" then
        if isWayCommand and cmd == "" then
            Help()
        elseif ns.Window and ns.Window.Toggle then
            ns.Window.Toggle()
        end
    elseif cmd == "help" or cmd == "?" then
        Help()
    elseif cmd == "list" then
        List()
    elseif cmd == "clear" or cmd == "reset" or cmd == "remove" then
        Clear(rest)
    elseif cmd == "stop" then
        WaypointTracker_StopNavigating()
    elseif cmd == "here" then
        WP.AddHere(rest)
    elseif cmd == "arrow" then
        WaypointTracker_ToggleArrow()
    elseif cmd == "closest" then
        if not WP.SetClosest() then
            ns.Print(L.NO_WAYPOINT_ACTIVE, true)
        end
    elseif cmd == "share" then
        ShareFromText(rest)
    elseif cmd == "treasure" or cmd == "hunt" or cmd == "treasures" then
        if rest:lower() == "show" then
            ns.Window.Show("treasure")
        elseif rest:lower() == "status" then
            ns.Treasure.Status()
        else
            ns.Treasure.Toggle()
        end
    elseif cmd == "routes" or cmd == "route" or cmd == "lists" then
        local sub = Geo.Lower(ns.Trim(rest))
        if sub == "next" or sub == "skip" then
            ns.Routes.Skip()
        elseif sub == "record" or sub == "new" or sub == "create" then
            if ns.Routes.Recording() then
                local draft = ns.Routes.RecordFinish()
                if draft then
                    ns.RoutesUI.ShowEditor(draft)
                end
            else
                ns.Routes.RecordStart()
            end
        elseif sub == "add" then
            WaypointTracker_RouteRecordAdd()
        elseif sub == "stop" then
            ns.Routes.Stop()
        elseif sub == "test" then
            ns.RoutesNet.SelfTest()
        elseif sub == "fast" then
            -- for trying the "how was it?" question without waiting 5 minutes
            ns.Routes.feedbackAfter = ns.Routes.feedbackAfter == 20 and 300 or 20
            ns.Print(L.ROUTE_FAST:format(ns.Routes.feedbackAfter), true)
        elseif sub == "status" then
            local s = ns.RoutesNet.Status()
            ns.Print(L.ROUTE_STATUS:format(s.sharing and (s.channel and ("#" .. s.channel) or L.ROUTES_NET_JOINING) or L.ROUTES_NET_OFF,
                s.guild and L.YES or L.NO, s.group or "-", s.peers, s.sent, s.got, s.routes, s.votes), true)
        elseif ns.Window and ns.Window.Toggle then
            ns.Window.Toggle("routes")
        end
    elseif cmd == "travel" or cmd == "realroutes" or cmd == "rr" then
        local sub = Geo.Lower(ns.Trim(rest))
        local T = ns.Travel
        if sub == "steps" or sub == "route" then
            local lines = T.Describe()
            if #lines == 0 then
                ns.Print(T.Enabled() and L.TRAVEL_NO_PLAN or L.TRAVEL_OFF, true)
            end
            for i, line in ipairs(lines) do
                ns.Print(("%d. %s"):format(i, line), true)
            end
        elseif sub == "status" then
            local found = 0
            for _, v in pairs(T.Know().flights) do
                if v == true then
                    found = found + 1
                end
            end
            local own, shared, crossings = ns.Trails.Stats()
            local _, bind = T.BindNode()
            ns.Print(L.TRAVEL_STATUS:format(T.Enabled() and L.YES or L.NO, found, bind or "-", own, shared, crossings), true)
        else
            local on
            if sub == "on" then on = true elseif sub == "off" then on = false end
            ToggleTravel(on)
        end
    elseif cmd == "find" or cmd == "search" then
        if ns.Find and ns.Find.Show then ns.Find.Show(rest) end
    elseif cmd == "settings" or cmd == "options" or cmd == "config" then
        if ns.Options and ns.Options.Open then ns.Options.Open() end
    elseif cmd == "editmode" then
        local ok, why
        if ns.EditMode and ns.EditMode.Enter then ok, why = ns.EditMode.Enter() end
        if not ok then
            ns.Print(why == "combat" and L.IN_COMBAT_NO_PANELS or L.EDIT_MODE_HINT, true)
        end
    else
        AddFromText(msg)
    end
end

SLASH_WAYPOINTTRACKER1 = "/wp"
SLASH_WAYPOINTTRACKER2 = "/waypoint"
SLASH_WAYPOINTTRACKER3 = "/waypointtracker"
SlashCmdList.WAYPOINTTRACKER = ns.Safe(function(msg)
    Handle(msg, false)
end)

-- True when another addon has already registered this slash command.
local function SlashTaken(cmd)
    for key in pairs(SlashCmdList) do
        if type(key) == "string" and not key:find("^WAYPOINTTRACKER") then
            local i = 1
            local name = _G["SLASH_" .. key .. i]
            while name do
                if type(name) == "string" and name:lower() == cmd then
                    return true
                end
                i = i + 1
                name = _G["SLASH_" .. key .. i]
            end
        end
    end
    return false
end

-- Registers a short command unless another addon already has it.
local function Claim(key, cmd, fn)
    if SlashTaken(cmd) then
        return false
    end
    _G["SLASH_" .. key .. "1"] = cmd
    SlashCmdList[key] = ns.Safe(fn)
    return true
end

ns.On("LOGIN", function()
    -- one hello on the very first login, so new players know where to start
    if not ns.settings.welcomeShown then
        ns.settings.welcomeShown = true
        ns.Print(L.WELCOME, true)
    end
    local ours = not ns.IsOtherArrowAddonPresent()
        and Claim("WAYPOINTTRACKERWAY", "/way", function(msg)
            Handle(msg, true)
        end)
    if not ours then
        -- tell people once why /way isn't ours; /wayb and /cway go with it
        if not ns.settings.wayNoticeShown then
            ns.settings.wayNoticeShown = true
            ns.Print(L.WAY_IN_USE, true)
        end
        return
    end
    Claim("WAYPOINTTRACKERWAYB", "/wayb", function(msg)
        WP.AddHere(ns.Trim(msg))
    end)
    Claim("WAYPOINTTRACKERCWAY", "/cway", function()
        if not WP.SetClosest() then
            ns.Print(L.NO_WAYPOINT_ACTIVE, true)
        end
    end)
end)
