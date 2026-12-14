------------------------------------------------------------------------
-- load.lua: load Nodewalker (every file in Nodewalker.toc, in order, with
-- its real data) into the mock, then run the login sequence.
--   WOW.loadAddon(root)  -> NW (the addon table)
------------------------------------------------------------------------
local WOW = WOW

function WOW.tocFiles(root)
  local files = {}
  local meta = {}
  for line in io.lines(root .. "/Nodewalker.toc") do
    line = line:gsub("\r", "")
    local k, v = line:match("^##%s*([%w%-_]+):%s*(.-)%s*$")
    if k then meta[k] = v
    elseif line:match("%S") and not line:match("^#") then
      files[#files + 1] = (line:gsub("\\", "/"):gsub("^%s+", ""):gsub("%s+$", ""))
    end
  end
  return files, meta
end

-- item names the harness can show: the addon's own data (material names, what recipes make)
local function nameHook(NW)
  local names = {}
  local src = NW.SRC and NW.SRC.items
  if src then for id, e in pairs(src) do if type(e) == "table" and type(e[1]) == "string" then names[id] = e[1] end end end
  local prefix = { alchemy = "Recipe", blacksmithing = "Plans", enchanting = "Formula", engineering = "Schematic",
    leatherworking = "Pattern", tailoring = "Pattern", cooking = "Recipe", firstaid = "Manual" }
  for _, set in ipairs({ NW.RECIPES or {}, NW.CATALOG or {} }) do
    for key, list in pairs(set) do
      for _, r in ipairs(list) do
        if r.item and not names[r.item] then names[r.item] = r.name end
        if type(r.recipeItem) == "number" and not names[r.recipeItem] then names[r.recipeItem] = (prefix[key] or "Recipe") .. ": " .. r.name end
      end
    end
  end
  WOW.itemNames = names
  WOW.itemNameHook = function(id) return names[id] end
end

function WOW.loadAddon(root, opts)
  opts = opts or {}
  WOW.addonRoot = root
  local files, meta = WOW.tocFiles(root)
  WOW.toc = meta
  local NW = {}
  WOW.NW = NW
  -- SavedVariables exist before the addon's files run (nil on a first login)
  rawset(_G, "NodewalkerDB", opts.savedVariables)
  WOW.loadedFiles = {}
  for _, f in ipairs(files) do
    if f:match("%.lua$") then
      WOW.ctx = "load " .. f
      local chunk, err = loadfile(root .. "/" .. f)
      if not chunk then
        WOW.errors[#WOW.errors + 1] = { msg = tostring(err), trace = tostring(err), ctx = WOW.ctx, origin = "addon" }
        WOW.loadedFiles[f] = "syntax error"
      else
        local ok = WOW.safecall(WOW.ctx, chunk, "Nodewalker", NW)
        WOW.loadedFiles[f] = ok and "ok" or "error"
        -- (note the Nodewalker window's tabs as they are added, for the screenshots)
        if NW.UI and NW.UI.AddTab and not WOW.windowTabs then
          WOW.windowTabs = {}
          local add = NW.UI.AddTab
          NW.UI.AddTab = function(key, label, ...)
            WOW.windowTabs[#WOW.windowTabs + 1] = { key = key, label = label }
            return add(key, label, ...)
          end
        end
      end
    else
      WOW.loadedFiles[f] = "skipped (not Lua)"
    end
  end
  nameHook(NW)
  -- the login sequence
  WOW.ctx = "login"
  WOW.fire("ADDON_LOADED", "Nodewalker")
  WOW.settle()
  WOW.fire("SPELLS_CHANGED")
  WOW.fire("PLAYER_LOGIN")
  WOW.fire("PLAYER_ENTERING_WORLD", true, false)
  WOW.fire("SKILL_LINES_CHANGED")
  WOW.fire("BAG_UPDATE_DELAYED")
  WOW.settle()
  WOW.advance(3)
  WOW.ctx = "after login"
  return NW
end

-- what the client writes at logout (for a reload test)
function WOW.savedVariables() return rawget(_G, "NodewalkerDB") end
