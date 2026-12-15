-- Run from the addon root with Lua 5.1.
local function section(path, first, last)
  local f = assert(io.open(path))
  local code = f:read("*a")
  f:close()
  local start = assert(code:find(first, 1, true))
  return code:sub(start, assert(code:find(last, start, true)) - 1)
end

local goals = { [2] = { n = 12, base = 3 } }
local sources = { [1] = { nodes = true }, [2] = { loot = true }, [3] = { vendor = true } }
local found, active, message, returned
local stock = { [1] = 3 }
local makers = {}
local env = setmetatable({
  MS = {},
  NW = {
    ItemCount = function(id) return stock[id] or 0 end,
    RecipeFor = function(id) return makers[id], "test" end,
    charDB = { known = { test = {} } },
    Mat = {
      Get = function(id) return sources[id] and { src = sources[id] } end,
      Sources = function(e) local keys = {}; for k in pairs(e.src) do keys[#keys + 1] = k end; return keys end,
      Goal = function(id) return goals[id] end,
      SetGoal = function(id, mode, n, key)
        assert(mode == "more" and key == "test")
        assert(not goals[id])
        if id == 4 then return nil, "full" end
        goals[id] = { n = n }
        return goals[id]
      end,
      SetActive = function(id) active = id end,
    },
    FindMaterial = function(id, key, n, returnTo) assert(key == "test"); found = {id, n}; returned = returnTo end,
    Print = function(text) message = text end,
  },
}, {__index = _G})
local ui = section("Professions/UI.lua", "MS.FARM =", "function MS.farmNeeds")
  .. section("Professions/UI.lua", "function MS.recipeFarmNeeds", "-- the right column's send section")
setfenv(assert(loadstring(ui)), env)()
env.MS.openRecipeFarm("test", {reagents = {{1, 2}, {1, 1}, {2, 2}, {3, 1}}}, 3)
assert(goals[1].n == 6 and goals[2].base == 3 and goals[2].n == 12 and not goals[3])
assert(active == 1 and found[1] == 1 and found[2] == 6)
assert(message:find("1 existing kept", 1, true) and message:find("1 reagent", 1, true))
found = nil
env.MS.openRecipeFarm("test", {reagents = {{1, 2}}})
assert(not found and message:find("already have", 1, true))
env.MS.openRecipeFarm("test", {reagents = {{3, 1}}})
assert(found[1] == 3 and not goals[3])
sources[4] = { fishing = true }
env.MS.openRecipeFarm("test", {reagents = {{4, 1}}})
assert(found[1] == 4 and not goals[4] and message:find("full", 1, true))

-- Two subcomponents and the finished recipe share inputs. Stock and batches
-- apply to the total demand, including surplus produced by a batch.
local known = env.NW.charDB.known.test
local function maker(id, name, yield, reagents, learned)
  sources[id] = { craft = true }
  makers[id] = { item = id, name = name, yield = yield, reagents = reagents }
  known[name] = learned
end
maker(10, "First", 2, {{12, 1}}, true)
maker(11, "Second", 1, {{12, 1}}, true)
maker(12, "Shared", 2, {{1, 4}}, true)
stock[10], stock[12] = 1, 1
local nested = { item = 20, reagents = {{10, 2}, {11, 1}, {12, 1}, {1, 1}} }
local entries, needsCraft = env.MS.recipeFarmNeeds(nested, 1)
assert(needsCraft and #entries == 1 and entries[1].id == 1 and entries[1].remain == 2)
goals[1] = nil
local back = function() end
env.MS.openRecipeFarm("test", nested, 1, back)
assert(goals[1].n == 2 and returned == back)
assert(message:find("components you can craft", 1, true))
stock[1] = 5
found = nil
env.MS.openRecipeFarm("test", nested, 1)
assert(not found and message:find("current stock", 1, true))
stock[1] = 3
known.Shared = false
entries = env.MS.recipeFarmNeeds(nested, 1)
assert(#entries == 1 and entries[1].id == 12 and entries[1].remain == 2)
known.Shared = true
env.NW.RecipeOnCooldown = function(r) return r.name == "Shared" end
entries = env.MS.recipeFarmNeeds(nested, 1)
assert(#entries == 1 and entries[1].id == 12 and entries[1].remain == 2)
env.NW.RecipeOnCooldown = nil

-- Cycles stop at an unresolved component. Never plan to use the result of
-- the main recipe as an input for one of its own components.
maker(13, "Loop A", 1, {{14, 1}}, true)
maker(14, "Loop B", 1, {{13, 1}}, true)
entries = env.MS.recipeFarmNeeds({ item = 20, reagents = {{13, 1}} }, 1)
assert(#entries == 1 and entries[1].id == 14)
maker(13, "Loop A", 1, {{20, 1}}, true)
entries, needsCraft = env.MS.recipeFarmNeeds({ item = 20, reagents = {{13, 1}} }, 1)
assert(not needsCraft and #entries == 1 and entries[1].id == 13)


local settings = {}
local recipes = {
  { name = "Buy", src = "trainer", green = 50, grey = 60, reagents = {{3, 1}}, price = 1 },
  { name = "Gather", src = "trainer", green = 50, grey = 60, reagents = {{1, 2}}, price = 200 },
}
local planEnv = setmetatable({
  NW = {
    db = {settings = settings}, RECIPES = {test = recipes}, RANKS = {}, NO_LEVEL = {},
    Mat = env.NW.Mat,
    ProfSkill = function() return 1 end,
    Obtainable = function() return true, nil, 0 end,
    BuyPrice = function() return 1 end,
    SkillUpChance = function() return 1 end,
  },
  craftCost = function(r) return r.price, 0 end,
  required = function() return 1 end,
  isKnown = function() return true end,
}, {__index = _G})
local pickPoints = setfenv(assert(loadstring(
  section("Professions/Engine.lua", "local function pickPoints", "-- runs of one recipe")
  .. "\nreturn pickPoints")), planEnv)()
assert(pickPoints("test", 1, 2)[1].i == 1)
settings.planStrategy = "gather"
assert(pickPoints("test", 1, 2)[1].i == 2)
planEnv.NW.Mat = nil
assert(pickPoints("test", 1, 2)[1].i == 1)
print("Recipe farming and gathering-first leveling checks passed")
