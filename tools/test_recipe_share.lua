-- Run from the addon root with Lua 5.1.
local message, copied, selected, isVisible
local function widget()
  local w = setmetatable({}, { __index = function() return function() end end })
  function w:GetName() return "NodewalkerRecipeShare" end
  function w:Show() isVisible = true end
  function w:Hide() isVisible = false end
  return w
end
UISpecialFrames = {}
local NW = {
  PROFS = { { key = "firstaid", name = "First Aid" } },
  charDB = { known = { firstaid = {
    ["Linen Bandage"] = true, ["Heavy Linen Bandage"] = true,
    ["Wool Bandage"] = false, ["|Hplayer:Other|hOther|h"] = true,
    ["Heavy\nLinen"] = true,
  } } },
  Print = function(text) message = text end,
  UI = {
    Panel = widget, Close = widget, Text = widget,
    EditBox = function()
      local w = widget()
      function w:SetText(text) copied = text end
      function w:HighlightText() selected = true end
      return w
    end,
  },
}
SlashCmdList = {}
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
assert(loadfile("Professions/RecipeShare.lua"))("Nodewalker", NW)

local prof = NW.PROFS[1]
local text, count = NW.BuildRecipeShare(prof)
assert(text == "First Aid recipes I can craft: Heavy Linen Bandage, Linen Bandage" and count == 2)
text, count = NW.BuildRecipeShare(prof, "HEAVY")
assert(text == "First Aid recipes I can craft: Heavy Linen Bandage" and count == 1)
assert(NW.BuildRecipeShare(prof, "%") == nil)
assert(NW.BuildRecipeShare(prof, "Wool") == nil)

SlashCmdList.NODEWALKERSHARE("First Aid Linen")
assert(copied == "First Aid recipes I can craft: Heavy Linen Bandage, Linen Bandage")
assert(isVisible and selected and UISpecialFrames[1] == "NodewalkerRecipeShare")
SlashCmdList.NODEWALKERSHARE("first aid wool")
assert(not isVisible)
assert(message:find("No matching learned recipes", 1, true))
SlashCmdList.NODEWALKERSHARE("first aidish")
assert(message:find("Usage:", 1, true))

NW.charDB = nil
assert(NW.BuildRecipeShare(prof) == nil)
print("Recipe share export passed")
