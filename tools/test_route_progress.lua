-- Run from the addon root with lua5.1 tools/test_route_progress.lua.
-- Only the frame, player, clock and yard-scale inputs are mocked.
local now, map = 0, 1
function GetTime() return now end
function CreateFrame() return { SetScript = function() end, Hide = function() end } end
local NW = {
  db = { routes = {}, settings = { respawnMinutes = 5, arriveYards = 15, mergeYards = 100 } },
  gatherListeners = {},
}
function NW.MapSize() return 1000, 1000 end
function NW.PlayerPos() return map end
function NW.Yards(_, x, y, a, b) return math.sqrt((a - x)^2 + (b - y)^2) * 1000 end
assert(loadfile("Route.lua"))("Nodewalker", NW)

local function start(xs)
  map, now = 1, 0
  NW.session = { started = now, loops = 0 }
  local route = { stops = {}, avoid = {} }
  for i, x in ipairs(xs) do route.stops[i] = { x = x, y = 0.5 } end
  NW.db.routes[map] = route
  NW.ResetProgress(map)
  NW.RouteAroundAvoid(map)
  return route
end

local function step(at, x, expected, laps)
  now = at
  NW.UpdateProgress(map, x, 0.5)
  local _, idx = NW.NextStop(map, x, 0.5)
  assert(idx == expected, ("time %g: expected stop %d, got %d"):format(now, expected, idx))
  assert(NW.session.loops == laps, ("time %g: expected %d loops, got %d"):format(now, laps, NW.session.loops))
end

-- All cooling. A stationary player used to earn a lap on every overlay tick.
start({ 0.1, 0.45 })
step(0, 0.1, 2, 0)
step(30, 0.45, 1, 1)
for i = 1, 100 do step(30 + i * 0.16, 0.45, 1, 1) end
assert(NW.progress[1].visited[2] == 30 and NW.session.lastLoopTime == 30)
step(70, 0.1, 2, 1)
assert(NW.progress[1].visited[1] == 0, "riding past must not restart cooldown")
step(320, 0.45, 1, 2)
step(340, 0.1, 2, 2)
assert(NW.progress[1].visited[1] == 340)

-- Increasing the arrival radius on an existing route can make circles overlap.
start({ 0.1, 0.13 })
for i = 1, 20 do step(i, 0.11, 2, 0) end
step(21, 0.13, 1, 1)

-- Both endpoints turn around, including a saved cut inside the array.
local route = start({ 0.1, 0.45, 0.9 })
assert(route.open == 3)
step(0, 0.9, 2, 0)
step(10, 0.45, 1, 0)
step(20, 0.1, 2, 0)
step(30, 0.45, 3, 1)
step(40, 0.9, 2, 1)
assert(route.open == 3 and route.direction == nil, "progress must not change saved routes")
route = start({ 0.45, 0.9, 0.1 })
assert(route.open == 2)
step(0, 0.1, 1, 0)
step(10, 0.45, 2, 0)
step(20, 0.9, 1, 0)
step(30, 0.45, 3, 1)
NW.SkipNext()
assert(NW.progress[map].index == 1)
NW.SkipNext()
assert(NW.progress[map].index == 2)
NW.SkipNext()
assert(NW.progress[map].index == 1)

-- From a middle start, passing that stop on the outward trip isn't a lap.
start({ 0.1, 0.45, 0.9 })
step(0, 0.45, 3, 0)
step(330, 0.9, 2, 0)
step(360, 0.45, 1, 0)
step(400, 0.1, 2, 1)
NW.ResetProgress(1)
step(450, 0.1, 2, 1)
NW.gatherListeners[1](1, nil, 0.45, 0.5)
assert(NW.progress[1].index == 3)
step(470, 0.9, 2, 1)

-- A skipped middle stop counts only when the chosen path actually crosses it.
start({ 0.1, 0.45, 0.9 })
step(0, 0.45, 3, 0)
step(305, 0.9, 2, 0)
step(410, 0.45, 1, 0)
step(605, 0.1, 3, 1)

-- A stop explicitly reselected in the overlay must still accept arrival.
NW.progress[map].index = 1
step(615, 0.1, 3, 1)

-- A closed route still bypasses a cooling stop when another is ready.
route = start({ 0.1, 0.45, 0.9 })
route.open = nil
NW.NextStop(1, 0.1, 0.5)
NW.progress[1].visited[2] = 0
step(1, 0.1, 3, 0)
step(30, 0.9, 1, 1)

-- Map and session changes must not borrow the previous map's lap timer.
map = 2
NW.db.routes[map] = { stops = { {x = 0.1, y = 0.5}, {x = 0.45, y = 0.5} } }
step(100, 0.1, 2, 1)
step(120, 0.45, 1, 2)
assert(NW.session.lastLoopTime == 20)
NW.session = { started = 130, loops = 0 }
step(140, 0.1, 2, 0)
step(160, 0.45, 1, 1)
assert(NW.session.lastLoopTime == 30)

start({ 0.1 })
step(0, 0.1, 1, 0)
NW.SkipNext()
step(10, 0.1, 1, 0)

-- Rotate both the break and the starting position through 380 configurations.
-- With each stop ready again, exactly 2*(n-1) adjacent legs make one circuit.
for n = 3, 10 do
  local xs = {}
  for i = 1, n do xs[i] = i / n end
  for cut = 1, n do
    local first = cut % n + 1
    for initial = 1, n do
      local r = start(xs)
      r.open = cut
      local current = initial
      for k = 1, 2 * (n - 1) do
        now = now + 301
        NW.UpdateProgress(1, xs[current], 0.5)
        local target = NW.progress[1].index
        assert(target == current % n + 1 or target == (current - 2) % n + 1)
        assert(not (current == cut and target == first or current == first and target == cut))
        assert(NW.session.loops == (k == 2 * (n - 1) and 1 or 0))
        current = target
      end
      assert(current == initial)
    end
  end
end
print("Route progress checks passed")
