-- Facts-only extract of QuestieDB's Forever data (docs/data-audit.md, "Forever world layer").
--     lua5.1 tools/extract_questiedb_forever.lua QUESTIEDB_DIR OUT.tsv
-- QUESTIEDB_DIR holds a pinned QuestieDB checkout's files (see tools/fetch_world_sources.py):
--   data/Forever/forever{Npc,Object,Quest,Item}DB.lua                     Classic Era data, converted to Forever maps
--   src/corrections/enum/{zones,npcs}.lua                            zone and rank symbols
--   src/corrections/Forever/traces/forever{Npc,Object,Quest,Item}Traces.lua   what QuestieTrace recorded in the game
--   src/corrections/Forever/forever{NPC,Object,Quest,Item}Fixes.lua           corrections QuestieDB's authors made by hand
-- The generated delta-base (src/corrections/Forever/generated/) is NOT read: it is imported from Wowhead pages.
--
-- The layers apply in QuestieDB's own order (raw base, traces, authored fixes; the delta-base left out):
-- a field set by a later layer replaces it, NAME_add / NAME_remove add to or take from a list.
-- Written are only the NPCs, objects and quests a trace or a fix touched, with the fields we use:
--   N  id  name  minLevel  friendlyTo  subName  spawnsFrom  spawns            waypoints
--   O  id  name  -         -           -        spawnsFrom  spawns
--   Q  id  name  level     minLevel    races    starters    enders            needs   text
--   I  id  name  droppedBy ("U1,O2")   soldBy ("U3")
-- spawns/waypoints: "AREA:x,y,x,y;AREA:..." in percent of that area's zone map (Forever map frames);
-- spawnsFrom: the layer that set them (traces/fixes/base); starters/enders/needs: "U1,O2,I3".
-- The data files are run in an empty sandbox: no io, os, require, loadfile or dofile.
local dir, outPath = arg[1], arg[2]
assert(dir and outPath, "usage: extract_questiedb_forever.lua QUESTIEDB_DIR OUT.tsv")

local SAFE = {}
for _, k in ipairs({ "pairs", "ipairs", "next", "type", "tostring", "tonumber", "select", "unpack", "error",
    "assert", "pcall", "setmetatable", "getmetatable", "rawget", "rawset" }) do
    SAFE[k] = _G[k]
end
SAFE.math, SAFE.string, SAFE.table = math, string, table

local function read(rel)
    local f = assert(io.open(dir .. "/" .. rel, "rb"), rel)
    local t = f:read("*a")
    f:close()
    return t
end

local function sandbox(extra)
    local env = {}
    for k, v in pairs(SAFE) do env[k] = v end
    for k, v in pairs(extra or {}) do env[k] = v end
    return env
end

local function run(rel, env, ...)
    local chunk = assert(loadstring(read(rel), "=" .. rel))
    setfenv(chunk, env)
    return chunk(...)
end

-- Any value: an unknown enum member reads as 0, calling it returns its argument.
local function any()
    return setmetatable({}, { __index = function() return 0 end, __call = function(_, x) return x end })
end

-- Symbols
local Enum = {}
local LibQuestieDB = { Enum = Enum }
run("src/corrections/enum/zones.lua", sandbox(), "LibQuestieDB", LibQuestieDB)
run("src/corrections/enum/npcs.lua", sandbox(), "LibQuestieDB", LibQuestieDB)
assert(type(Enum.zoneIDs) == "table" and Enum.zoneIDs.RIVERGLADES == 16591, "zone symbols")

-- Raw base data and its field numbers
local QuestieDB = {
    npcRanks = Enum.npcRanks, npcFlags = any(), waypointPresets = any(), raceKeys = any(), classKeys = any(),
    sortKeys = any(), specialFlags = any(), factionIDs = any(), questFlags = any(),
}
-- any other symbol a correction file names (item classes, ...) reads as an unknown enum
setmetatable(QuestieDB, { __index = function() return any() end })
local Questie = any()
local base = {}
for _, spec in ipairs({
    { "data/Forever/foreverNpcDB.lua", "npcKeys", "npcData", "N" },
    { "data/Forever/foreverObjectDB.lua", "objectKeys", "objectData", "O" },
    { "data/Forever/foreverQuestDB.lua", "questKeys", "questData", "Q" },
    { "data/Forever/foreverItemDB.lua", "itemKeys", "itemData", "I" },
}) do
    local loader = { ImportModule = function() return QuestieDB end }
    run(spec[1], sandbox({ QuestieLoader = loader }))
    assert(type(QuestieDB[spec[2]]) == "table" and type(QuestieDB[spec[3]]) == "string", spec[1])
    local data = assert(loadstring(QuestieDB[spec[3]], "=" .. spec[3]))
    setfenv(data, sandbox())
    base[spec[4]] = data()
    QuestieDB[spec[3]] = nil
end
local KEYS = { N = QuestieDB.npcKeys, O = QuestieDB.objectKeys, Q = QuestieDB.questKeys, I = QuestieDB.itemKeys }
-- NAME_add / NAME_remove get their own numbers: 1000 + n / 2000 + n
for _, keys in pairs(KEYS) do
    local extra = {}
    for name, n in pairs(keys) do
        extra[name .. "_add"], extra[name .. "_remove"] = 1000 + n, 2000 + n
    end
    for name, n in pairs(extra) do keys[name] = n end
end

-- Correction modules
local zoneIDs = setmetatable({}, { __index = function(_, k)
    local v = Enum.zoneIDs[k]
    if v == nil then error("unknown zone symbol " .. tostring(k)) end
    return v
end })
local modules = {}
local function import(_, name)
    if name == "QuestieDB" then return QuestieDB end
    if name == "ZoneDB" then return { zoneIDs = zoneIDs } end
    if name == "Phasing" then return { phases = any() } end
    return setmetatable({}, { __index = function() return any() end, __call = function(_, x) return x end })
end
local loader = { CreateModule = function(_, name) local m = {}; modules[name] = m; return m end, ImportModule = import }
local function layer(rel, name)
    run(rel, sandbox({ QuestieLoader = loader, Questie = Questie }))
    local m = assert(modules[name], name)
    return m:Load(QuestieDB, { zoneIDs = zoneIDs })
end
local LAYERS = {
    N = { { "traces", layer("src/corrections/Forever/traces/foreverNpcTraces.lua", "ForeverNpcTraces") },
          { "fixes", layer("src/corrections/Forever/foreverNPCFixes.lua", "ForeverNpcFixes") } },
    O = { { "traces", layer("src/corrections/Forever/traces/foreverObjectTraces.lua", "ForeverObjectTraces") },
          { "fixes", layer("src/corrections/Forever/foreverObjectFixes.lua", "ForeverObjectFixes") } },
    Q = { { "traces", layer("src/corrections/Forever/traces/foreverQuestTraces.lua", "ForeverQuestTraces") },
          { "fixes", layer("src/corrections/Forever/foreverQuestFixes.lua", "ForeverQuestFixes") } },
    I = { { "traces", layer("src/corrections/Forever/traces/foreverItemTraces.lua", "ForeverItemTraces") },
          { "fixes", layer("src/corrections/Forever/foreverItemFixes.lua", "ForeverItemFixes") } },
}

-- Applying a layer
local function copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x) end
    return t
end
-- add/remove on a flat list, or on a list of lists (starters: {npcs, objects, items})
local function addTo(list, add, remove)
    list = list or {}
    for k, v in pairs(add or {}) do
        if type(v) == "table" then
            list[k] = addTo(list[k], v, nil)
        else
            local found = false
            for _, x in ipairs(list) do if x == v then found = true end end
            if not found then list[#list + 1] = v end
        end
    end
    for k, v in pairs(remove or {}) do
        if type(v) == "table" then
            if list[k] then list[k] = addTo(list[k], nil, v) end
        else
            for i = #list, 1, -1 do if list[i] == v then table.remove(list, i) end end
        end
    end
    return list
end

local effective = { N = {}, O = {}, Q = {}, I = {} }
local spawnsFrom = { N = {}, O = {} }
for kind, layers in pairs(LAYERS) do
    local keys = KEYS[kind]
    local names = {}
    for name, n in pairs(keys) do names[n] = name end
    for _, L in ipairs(layers) do
        local lname, data = L[1], L[2]
        for id, fix in pairs(data) do
            local rec = effective[kind][id]
            if not rec then
                rec = copy(base[kind][id]) or {}
                effective[kind][id] = rec
            end
            for key, value in pairs(fix) do
                local name = names[key]
                if name then
                    local field, op = name:match("^(.-)_(add)$")
                    if not field then field, op = name:match("^(.-)_(remove)$") end
                    if field then
                        local n = keys[field]
                        rec[n] = addTo(rec[n], op == "add" and value or nil, op == "remove" and value or nil)
                    else
                        rec[key] = copy(value)
                        if name == "spawns" and spawnsFrom[kind] then spawnsFrom[kind][id] = lname end
                    end
                end
            end
        end
    end
end

-- Writing
local function clean(s)
    s = tostring(s or "")
    return (s:gsub("[\t\r\n]", " "))
end
local function num(v)
    if type(v) ~= "number" then return "" end
    if v == math.floor(v) then return ("%d"):format(v) end
    return (("%.2f"):format(v):gsub("0+$", ""):gsub("%.$", ""))
end
local function spots(t)
    if type(t) ~= "table" then return "" end
    local areas = {}
    for area in pairs(t) do if type(area) == "number" then areas[#areas + 1] = area end end
    table.sort(areas)
    local parts = {}
    for _, area in ipairs(areas) do
        local nums = {}
        local function add(p)
            if type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number" and p[1] >= 0 and p[2] >= 0 then
                nums[#nums + 1] = num(p[1])
                nums[#nums + 1] = num(p[2])
            end
        end
        for _, p in ipairs(t[area]) do
            if type(p) == "table" and type(p[1]) == "table" then
                for _, q in ipairs(p) do add(q) end -- a path: a list of points
            else
                add(p)
            end
        end
        if #nums > 0 then parts[#parts + 1] = area .. ":" .. table.concat(nums, ",") end
    end
    return table.concat(parts, ";")
end
local function refs(t)
    if type(t) ~= "table" then return "" end
    local out, seen = {}, {}
    for i, letter in ipairs({ "U", "O", "I" }) do
        local list = t[i]
        if type(list) == "table" then
            local ids = {}
            for _, id in ipairs(list) do if type(id) == "number" then ids[#ids + 1] = id end end
            table.sort(ids)
            for _, id in ipairs(ids) do
                local r = letter .. id
                if not seen[r] then seen[r] = true; out[#out + 1] = r end
            end
        end
    end
    return table.concat(out, ",")
end
-- objectives: {creatures, objects, items, reputation, killCredit, spells}; creature/object/item
-- entries are {id, text, ...}; killCredit entries are {{ids...}, rootId, text}
local function needs(o)
    if type(o) ~= "table" then return "" end
    local ids = { {}, {}, {} }
    for i = 1, 3 do
        for _, e in ipairs(type(o[i]) == "table" and o[i] or {}) do
            if type(e) == "table" and type(e[1]) == "number" then ids[i][#ids[i] + 1] = e[1] end
        end
    end
    for _, e in ipairs(type(o[5]) == "table" and o[5] or {}) do
        if type(e) == "table" then
            if type(e[2]) == "number" then ids[1][#ids[1] + 1] = e[2] end
            for _, id in ipairs(type(e[1]) == "table" and e[1] or {}) do
                if type(id) == "number" then ids[1][#ids[1] + 1] = id end
            end
        end
    end
    return refs(ids)
end
local function text(t)
    if type(t) == "string" then return clean(t) end
    if type(t) ~= "table" then return "" end
    local parts = {}
    for _, s in ipairs(t) do if type(s) == "string" then parts[#parts + 1] = clean(s) end end
    return table.concat(parts, " ")
end

local out = assert(io.open(outPath, "wb"))
local function ids(kind)
    local list = {}
    for id in pairs(effective[kind]) do if type(id) == "number" then list[#list + 1] = id end end
    table.sort(list)
    return list
end
local K = KEYS
for _, id in ipairs(ids("N")) do
    local r = effective.N[id]
    local k = K.N
    out:write(table.concat({ "N", id, clean(r[k.name]), num(r[k.minLevel]), clean(r[k.friendlyToFaction] or ""),
        clean(r[k.subName] or ""), spawnsFrom.N[id] or "base", spots(r[k.spawns]), spots(r[k.waypoints]) }, "\t"), "\n")
end
for _, id in ipairs(ids("O")) do
    local r = effective.O[id]
    local k = K.O
    out:write(table.concat({ "O", id, clean(r[k.name]), "", "", "", spawnsFrom.O[id] or "base", spots(r[k.spawns]) }, "\t"), "\n")
end
for _, id in ipairs(ids("Q")) do
    local r = effective.Q[id]
    local k = K.Q
    out:write(table.concat({ "Q", id, clean(r[k.name]), num(r[k.questLevel]), num(r[k.requiredLevel]),
        num(r[k.requiredRaces]), refs(r[k.startedBy]), refs(r[k.finishedBy]), needs(r[k.objectives]),
        text(r[k.objectivesText]) }, "\t"), "\n")
end
local function list(letter, t)
    local ids = {}
    for _, id in ipairs(type(t) == "table" and t or {}) do if type(id) == "number" then ids[#ids + 1] = id end end
    table.sort(ids)
    for i, id in ipairs(ids) do ids[i] = letter .. id end
    return table.concat(ids, ",")
end
for _, id in ipairs(ids("I")) do
    local r = effective.I[id]
    local k = K.I
    local from = list("U", r[k.npcDrops])
    local objs = list("O", r[k.objectDrops])
    if objs ~= "" then from = from ~= "" and (from .. "," .. objs) or objs end
    out:write(table.concat({ "I", id, clean(r[k.name]), from, list("U", r[k.vendors]) }, "\t"), "\n")
end
out:close()
