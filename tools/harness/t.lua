------------------------------------------------------------------------
-- t.lua: the test API (global T) used by tests/*.lua; suite.py runs it.
--   T.case(name, opts, fn)   opts: { templates = true|false, strict = bool, allowErrors = bool }
--   T.ok(v, msg) T.eq(a, b, msg) T.fail(msg) T.note(msg)
--   T.layout(label[, root])  run the layout checks now; findings are collected
--   T.errorsSince()          Lua errors since the case started (or the last call)
------------------------------------------------------------------------
local WOW = WOW
local T = { cases = {}, failures = {}, notes = {}, findings = {}, findingKeys = {}, checks = 0, layoutRuns = 0 }
_G.T = T
function T.case(name, opts, fn)
  if type(opts) == "function" then fn, opts = opts, {} end
  T.cases[#T.cases + 1] = { name = name, opts = opts or {}, fn = fn }
end
local function where()
  local info = debug.getinfo(3, "Sl")
  return info and (WOW.shortPath(info.source:sub(2)) .. ":" .. info.currentline) or "?"
end
function T.ok(v, msg)
  T.checks = T.checks + 1
  if not v then T.failures[#T.failures + 1] = (msg or "check failed") .. "  (" .. where() .. ")" end
  return v
end
function T.eq(a, b, msg)
  T.checks = T.checks + 1
  if a ~= b then T.failures[#T.failures + 1] = ("%s: expected %s, got %s  (%s)"):format(msg or "values differ", tostring(b), tostring(a), where()) return false end
  return true
end
function T.fail(msg) T.failures[#T.failures + 1] = msg .. "  (" .. where() .. ")" end
function T.note(msg) T.notes[#T.notes + 1] = msg end
-- run the layout checks; findings are kept once each (with the step that first showed them)
function T.layout(label, root)
  T.layoutRuns = T.layoutRuns + 1
  local found = LAYOUT.check(root)
  for _, f in ipairs(found) do
    local k = LAYOUT.key(f)
    if not T.findingKeys[k] then
      T.findingKeys[k] = true
      T.findings[#T.findings + 1] = { step = label, kind = f.kind, path = f.path, detail = f.detail, text = f.text }
    end
  end
  return found
end
local errMark = 0
function T.errorsSince()
  local out = {}
  for i = errMark + 1, #WOW.errors do out[#out + 1] = WOW.errors[i] end
  errMark = #WOW.errors
  return out
end
function T.run(name)
  for _, c in ipairs(T.cases) do
    if c.name == name then
      WOW.ctx = "test " .. name
      local ok, err = WOW.safecall("test " .. name, c.fn)
      if not ok then T.failures[#T.failures + 1] = "test raised: " .. tostring(err):match("^[^\n]*") end
      return
    end
  end
  error("no case " .. name)
end
return T
