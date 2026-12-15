local _, NW = ...

-- A local export for players who choose to share their crafting availability.
-- This makes no chat calls and excludes character names, prices and inventory.
function NW.BuildRecipeShare(prof, filter)
  local known = NW.charDB and NW.charDB.known
  local recipes = known and known[prof.key]
  local names = {}
  filter = (filter or ""):lower()
  for name, learned in pairs(recipes or {}) do
    if learned == true and type(name) == "string" and name ~= ""
      and not name:find("[|%c]") and name:lower():find(filter, 1, true) then
      names[#names + 1] = name
    end
  end
  if #names == 0 then return nil end
  table.sort(names)
  return prof.name .. " recipes I can craft: " .. table.concat(names, ", "), #names
end

local window, copyBox, title
local function showShare(prof, text, count)
  if not window then
    local UI = NW.UI
    window = UI.Panel("NodewalkerRecipeShare", UIParent, 420, 111)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    table.insert(UISpecialFrames, window:GetName())

    local close = UI.Close(window, function() window:Hide() end)
    close:SetPoint("TOPRIGHT", -5, -5)
    title = UI.Text(window, 14)
    title:SetPoint("TOPLEFT", 16, -16)
    local hint = UI.Text(window, 12)
    hint:SetPoint("TOPLEFT", 16, -43)
    hint:SetText("Copy the selected text and share it wherever you choose.")
    copyBox = UI.EditBox(window, 380, 24)
    copyBox:SetPoint("TOPLEFT", 20, -66)
    copyBox:SetMaxLetters(0)
    copyBox:SetScript("OnEscapePressed", function() window:Hide() end)
    window:SetScript("OnHide", function()
      copyBox:ClearFocus()
      copyBox:SetText("")
    end)
  end
  title:SetText(("%s recipes (%d)"):format(prof.name, count))
  copyBox:SetText(text)
  window:Show()
  copyBox:SetFocus()
  copyBox:HighlightText()
end

SLASH_NODEWALKERSHARE1 = "/nwshare"
SlashCmdList.NODEWALKERSHARE = function(msg)
  local request = strtrim(msg or "")
  local lower = request:lower()
  for _, prof in ipairs(NW.PROFS) do
    local name = prof.name:lower()
    for _, prefix in ipairs({ name, prof.key }) do
      if lower == prefix or lower:sub(1, #prefix + 1) == prefix .. " " then
        local filter = strtrim(request:sub(#prefix + 1))
        local export, count = NW.BuildRecipeShare(prof, filter)
        if export then
          showShare(prof, export, count)
        else
          if window then window:Hide() end
          NW.Print("No matching learned recipes recorded. Open the profession to scan its recipes.")
        end
        return
      end
    end
  end
  NW.Print("Usage: /nwshare profession [recipe filter]. Example: /nwshare first aid runecloth")
end
