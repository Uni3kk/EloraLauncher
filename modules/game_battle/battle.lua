battleWindow = nil
battleButton = nil
battlePanel = nil
filterPanel = nil
toggleFilterButton = nil

mouseWidget = nil
updateEvent = nil

hoveredCreature = nil
newHoveredCreature = nil
prevCreature = nil

battleButtons = {}
local ageNumber = 1
local ages = {}

function init()
  g_ui.importStyle('battlebutton')
  battleButton = modules.client_topmenu.addRightGameToggleButton('battleButton', tr('Battle') .. ' (Ctrl+B)', '/images/topbuttons/battle', toggle, false, 2)
  battleButton:setOn(true)
  battleWindow = g_ui.loadUI('battle', modules.game_interface.getRightPanel())

  Keybind.new("Windows", "Toggle battle list", "Ctrl+B", "")
  Keybind.bind("Windows", "Toggle battle list", {
    {
      type = KEY_DOWN,
      callback = toggle,
    }
  })

  local scrollbar = battleWindow:getChildById('miniwindowScrollBar')
  scrollbar:mergeStyle({ ['$!on'] = { } })

  battlePanel = battleWindow:recursiveGetChildById('battlePanel')
  filterPanel = battleWindow:recursiveGetChildById('filterPanel')
  toggleFilterButton = battleWindow:recursiveGetChildById('toggleFilterButton')

  if isHidingFilters() then
    hideFilterPanel()
  end

  local sortTypeBox = filterPanel.sortPanel.sortTypeBox
  local sortOrderBox = filterPanel.sortPanel.sortOrderBox

  mouseWidget = g_ui.createWidget('UIButton')
  mouseWidget:setVisible(false)
  mouseWidget:setFocusable(false)
  mouseWidget.cancelNextRelease = false

  battleWindow:setContentMinimumHeight(80)

  sortTypeBox:addOption('Name', 'name')
  sortTypeBox:addOption('Distance', 'distance')
  sortTypeBox:addOption('Total age', 'age')
  sortTypeBox:addOption('Screen age', 'screenage')
  sortTypeBox:addOption('Health', 'health')
  sortTypeBox:setCurrentOptionByData(getSortType())
  sortTypeBox.onOptionChange = onChangeSortType

  sortOrderBox:addOption('Asc.', 'asc')
  sortOrderBox:addOption('Desc.', 'desc')
  sortOrderBox:setCurrentOptionByData(getSortOrder())
  sortOrderBox.onOptionChange = onChangeSortOrder

  battleWindow:setup()

  for i = 1, 30 do
    local btn = g_ui.createWidget('BattleButton', battlePanel)
    btn:setup()
    btn:hide()
    btn.onHoverChange = onBattleButtonHoverChange
    btn.onMouseRelease = onBattleButtonMouseRelease
    table.insert(battleButtons, btn)
  end

  updateBattleList()

  connect(LocalPlayer, {
    onPositionChange = onPlayerPositionChange
  })
  connect(Creature, {
    onAppear = updateSquare,
    onDisappear = updateSquare
  })
  connect(g_game, {
    onAttackingCreatureChange = updateSquare,
    onFollowingCreatureChange = updateSquare
  })
end

function terminate()
  if battleButton == nil then
    return
  end

  battleButtons = {}

  Keybind.delete("Windows", "Toggle battle list")

  if updateEvent then
    removeEvent(updateEvent)
    updateEvent = nil
  end

  disconnect(LocalPlayer, {
    onPositionChange = onPlayerPositionChange
  })
  disconnect(Creature, {
    onAppear = updateSquare,
    onDisappear = updateSquare
  })
  disconnect(g_game, {
    onAttackingCreatureChange = updateSquare,
    onFollowingCreatureChange = updateSquare
  })

  if mouseWidget then
    mouseWidget:destroy()
    mouseWidget = nil
  end

  if battleWindow then
    battleWindow:destroy()
    battleWindow = nil
  end

  if battleButton then
    battleButton:destroy()
    battleButton = nil
  end

  battlePanel = nil
  filterPanel = nil
  toggleFilterButton = nil
end

function toggle()
  if not battleButton or not battleWindow then
    return
  end

  if battleButton:isOn() then
    battleWindow:close()
    battleButton:setOn(false)
  else
    battleWindow:open()
    battleButton:setOn(true)
  end
end

function onMiniWindowClose()
  if battleButton then
    battleButton:setOn(false)
  end
end

function getSortType()
  local settings = g_settings.getNode('BattleList')
  if not settings then
    if g_app.isMobile() then
      return 'distance'
    else
      return 'name'
    end
  end
  return settings['sortType'] or 'name'
end

function setSortType(state)
  local settings = {}
  settings['sortType'] = state
  g_settings.mergeNode('BattleList', settings)
  checkCreatures()
end

function getSortOrder()
  local settings = g_settings.getNode('BattleList')
  if not settings then
    return 'asc'
  end
  return settings['sortOrder'] or 'asc'
end

function setSortOrder(state)
  local settings = {}
  settings['sortOrder'] = state
  g_settings.mergeNode('BattleList', settings)
  checkCreatures()
end

function isSortAsc()
  return getSortOrder() == 'asc'
end

function isSortDesc()
  return getSortOrder() == 'desc'
end

function isHidingFilters()
  local settings = g_settings.getNode('BattleList')
  if not settings then
    return false
  end
  return settings['hidingFilters']
end

function setHidingFilters(state)
  local settings = {}
  settings['hidingFilters'] = state
  g_settings.mergeNode('BattleList', settings)
end

function hideFilterPanel()
  if not filterPanel or not toggleFilterButton then
    return
  end

  filterPanel.originalHeight = filterPanel:getHeight()
  filterPanel:setHeight(0)
  toggleFilterButton:getParent():setMarginTop(0)
  toggleFilterButton:setImageClip(torect("0 0 21 12"))
  setHidingFilters(true)
  filterPanel:setVisible(false)
end

function showFilterPanel()
  if not filterPanel or not toggleFilterButton then
    return
  end

  toggleFilterButton:getParent():setMarginTop(5)
  filterPanel:setHeight(filterPanel.originalHeight)
  toggleFilterButton:setImageClip(torect("21 0 21 12"))
  setHidingFilters(false)
  filterPanel:setVisible(true)
end

function toggleFilterPanel()
  if not filterPanel then
    return
  end

  if filterPanel:isVisible() then
    hideFilterPanel()
  else
    showFilterPanel()
  end
end

function onChangeSortType(comboBox, option, value)
  setSortType(value:lower())
end

function onChangeSortOrder(comboBox, option, value)
  setSortOrder(value:lower():gsub('[.]', ''))
end

function updateBattleList()
  if updateEvent then
    removeEvent(updateEvent)
  end
  updateEvent = scheduleEvent(updateBattleList, 100)
  checkCreatures()
end

function checkCreatures()
  if not battlePanel or not g_game.isOnline() then
    return
  end

  local player = g_game.getLocalPlayer()
  if not player then
    return
  end

  local playerPos = player:getPosition()
  if not playerPos then
    return
  end

  local mapPanel = modules.game_interface.getMapPanel()
  if not mapPanel then
    return
  end

  local dimension = mapPanel:getVisibleDimension()
  if not dimension or not dimension.width or not dimension.height then
    return
  end

  local spectators = g_map.getSpectatorsInRangeEx(
    playerPos,
    false,
    math.floor(dimension.width / 2),
    math.floor(dimension.width / 2),
    math.floor(dimension.height / 2),
    math.floor(dimension.height / 2)
  )

  if not spectators then
    return
  end

  local maxCreatures = battlePanel:getChildCount()
  local creatures = {}
  local now = g_clock.millis()
  local resetAgePoint = now - 250

  for _, creature in ipairs(spectators) do
    if doCreatureFitFilters(creature) and #creatures < maxCreatures then
      if not creature.lastSeen or creature.lastSeen < resetAgePoint then
        creature.screenAge = now
      end

      creature.lastSeen = now

      if not ages[creature:getId()] then
        if ageNumber > 1000 then
          ageNumber = 1
          ages = {}
        end
        ages[creature:getId()] = ageNumber
        ageNumber = ageNumber + 1
      end

      table.insert(creatures, creature)
    end
  end

  updateSquare()
  sortCreatures(creatures)
  battlePanel:getLayout():disableUpdates()

  local ascOrder = isSortAsc()
  for i = 1, #creatures do
    local creature = creatures[i]
    if ascOrder then
      creature = creatures[#creatures - i + 1]
    end

    local btn = battleButtons[i]
    if btn then
      btn:creatureSetup(creature)
      btn:show()
      btn:setOn(true)
    end
  end

  if g_app.isMobile() and #creatures > 0 and battleButtons[1] then
    onBattleButtonHoverChange(battleButtons[1], true)
  end

  for i = #creatures + 1, maxCreatures do
    if not battleButtons[i] then
      break
    end
    if battleButtons[i]:isHidden() then
      break
    end
    battleButtons[i]:hide()
    battleButtons[i]:setOn(false)
  end

  battlePanel:getLayout():enableUpdates()
  battlePanel:getLayout():update()
end

function doCreatureFitFilters(creature)
  if not creature then
    return false
  end

  if creature:isLocalPlayer() then
    return false
  end

  if creature:getHealthPercent() <= 0 then
    return false
  end

  local pos = creature:getPosition()
  if not pos then
    return false
  end

  local localPlayer = g_game.getLocalPlayer()
  if not localPlayer then
    return false
  end

  local localPos = localPlayer:getPosition()
  if not localPos then
    return false
  end

  if pos.z ~= localPos.z or not creature:canBeSeen() then
    return false
  end

  local hidePlayers = filterPanel and filterPanel.buttons.hidePlayers:isChecked()
  local hideNPCs = filterPanel and filterPanel.buttons.hideNPCs:isChecked()
  local hideMonsters = filterPanel and filterPanel.buttons.hideMonsters:isChecked()
  local hideSkulls = filterPanel and filterPanel.buttons.hideSkulls:isChecked()
  local hideParty = filterPanel and filterPanel.buttons.hideParty:isChecked()

  if hidePlayers and creature:isPlayer() then
    return false
  elseif hideNPCs and creature:isNpc() then
    return false
  elseif hideMonsters and creature:isMonster() then
    return false
  elseif hideSkulls and creature:isPlayer() and creature:getSkull() == SkullNone then
    return false
  elseif hideParty and creature:getShield() > ShieldWhiteBlue then
    return false
  end

  return true
end

local function getDistanceBetween(p1, p2)
  return math.max(math.abs(p1.x - p2.x), math.abs(p1.y - p2.y))
end

function sortCreatures(creatures)
  local player = g_game.getLocalPlayer()
  if not player then
    return
  end

  local playerPos = player:getPosition()
  if not playerPos then
    return
  end

  if getSortType() == 'distance' then
    table.sort(creatures, function(a, b)
      local aPos = a:getPosition()
      local bPos = b:getPosition()

      if not aPos or not bPos then
        return false
      end

      if getDistanceBetween(playerPos, aPos) == getDistanceBetween(playerPos, bPos) then
        return ages[a:getId()] > ages[b:getId()]
      end
      return getDistanceBetween(playerPos, aPos) > getDistanceBetween(playerPos, bPos)
    end)
  elseif getSortType() == 'health' then
    table.sort(creatures, function(a, b)
      if a:getHealthPercent() == b:getHealthPercent() then
        return ages[a:getId()] > ages[b:getId()]
      end
      return a:getHealthPercent() > b:getHealthPercent()
    end)
  elseif getSortType() == 'age' then
    table.sort(creatures, function(a, b)
      return ages[a:getId()] > ages[b:getId()]
    end)
  elseif getSortType() == 'screenage' then
    table.sort(creatures, function(a, b)
      return a.screenAge > b.screenAge
    end)
  else
    table.sort(creatures, function(a, b)
      if a:getName():lower() == b:getName():lower() then
        return ages[a:getId()] > ages[b:getId()]
      end
      return a:getName():lower() > b:getName():lower()
    end)
  end
end

function onBattleButtonMouseRelease(self, mousePosition, mouseButton)
  if mouseWidget.cancelNextRelease then
    mouseWidget.cancelNextRelease = false
    return false
  end

  if not self.creature then
    return false
  end

  if ((g_mouse.isPressed(MouseLeftButton) and mouseButton == MouseRightButton)
    or (g_mouse.isPressed(MouseRightButton) and mouseButton == MouseLeftButton)) then
    mouseWidget.cancelNextRelease = true
    g_game.look(self.creature, true)
    return true
  elseif mouseButton == MouseLeftButton and g_keyboard.isShiftPressed() then
    g_game.look(self.creature, true)
    return true
  elseif mouseButton == MouseRightButton and not g_mouse.isPressed(MouseLeftButton) then
    modules.game_interface.createThingMenu(mousePosition, nil, nil, self.creature)
    return true
  elseif mouseButton == MouseLeftButton and not g_mouse.isPressed(MouseRightButton) then
    if self.isTarget then
      g_game.cancelAttack()
    else
      g_game.attack(self.creature)
    end
    return true
  end

  return false
end

function onBattleButtonHoverChange(battleButton, hovered)
  if not hovered then
    newHoveredCreature = nil
  else
    newHoveredCreature = battleButton.creature
  end

  if battleButton.isHovered ~= hovered then
    battleButton.isHovered = hovered
    battleButton:update()
  end

  updateSquare()
end

function onPlayerPositionChange(creature, newPos, oldPos)
  addEvent(checkCreatures)
end

local CreatureButtonColors = {
  onIdle = { notHovered = '#888888', hovered = '#FFFFFF' },
  onTargeted = { notHovered = '#FF0000', hovered = '#FF8888' },
  onFollowed = { notHovered = '#00FF00', hovered = '#88FF88' }
}

function updateSquare()
  local following = g_game.getFollowingCreature()
  local attacking = g_game.getAttackingCreature()

  if newHoveredCreature == nil then
    if hoveredCreature ~= nil then
      hoveredCreature:hideStaticSquare()
      hoveredCreature = nil
    end
  else
    if hoveredCreature ~= nil then
      hoveredCreature:hideStaticSquare()
    end
    hoveredCreature = newHoveredCreature
    hoveredCreature:showStaticSquare(CreatureButtonColors.onIdle.hovered)
  end

  local color = CreatureButtonColors.onIdle
  local creature = nil

  if attacking then
    color = CreatureButtonColors.onTargeted
    creature = attacking
  elseif following then
    color = CreatureButtonColors.onFollowed
    creature = following
  end

  if prevCreature ~= creature then
    if prevCreature ~= nil then
      prevCreature:hideStaticSquare()
    end
    prevCreature = creature
  end

  if not creature then
    return
  end

  color = creature == hoveredCreature and color.hovered or color.notHovered
  creature:showStaticSquare(color)
end