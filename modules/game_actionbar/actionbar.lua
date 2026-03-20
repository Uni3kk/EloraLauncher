local ACTIONBAR_VOC_OPCODE = 202
local customVocationId = 0
local actionBars = {}
local settings = {}
local settingsFile = ""
local cachedSettings = nil
local window = nil
local mouseGrabberWidget = nil
local vocationRetryEvent = nil

local TYPE = {
  BLANK = 0,
  TEXT = 1,
  SPELL = 2,
  ITEM = 3
}

local ACTION = {
  BLANK = 0,
  EQUIP = 1,
  USE = 2,
  USE_SELF = 3,
  USE_TARGET = 4,
  USE_CROSS = 5
}

local function getVocationGroup(id)
  if id == 1 or id == 5 or id == 11 then
    return "sorcerer"
  elseif id == 2 or id == 6 or id == 12 then
    return "druid"
  elseif id == 3 or id == 7 or id == 13 then
    return "paladin"
  elseif id == 4 or id == 8 or id == 14 then
    return "knight"
  end
  return nil
end

local function getCurrentVocationId()
  local player = g_game.getLocalPlayer()
  if player then
    local voc = player:getVocation()
    if voc and voc > 0 then
      return voc
    end
  end

  if customVocationId and customVocationId > 0 then
    return customVocationId
  end

  return 0
end

local function onActionbarExtendedOpcode(protocol, opcode, buffer)
  local voc = tonumber(buffer) or 0
  if voc > 0 then
    customVocationId = voc
    g_logger.info("[VOC] custom vocation received: " .. tostring(voc) .. " group: " .. tostring(getVocationGroup(voc)))
  end
end

local function canUseSpellForCurrentVocation(spellVocations)
  if not spellVocations or #spellVocations == 0 then
    return true
  end

  local vocation = getCurrentVocationId()
  if not vocation or vocation == 0 then
    return true
  end

  local playerGroup = getVocationGroup(vocation)
  if not playerGroup then
    return true
  end

  for _, spellVoc in ipairs(spellVocations) do
    if spellVoc == vocation then
      return true
    end

    if getVocationGroup(spellVoc) == playerGroup then
      return true
    end
  end

  return false
end

local function logPlayerVocation(retries)
  if vocationRetryEvent then
    removeEvent(vocationRetryEvent)
    vocationRetryEvent = nil
  end

  local player = g_game.getLocalPlayer()
  if not player then
    return
  end

  local voc = player:getVocation()
  local group = getVocationGroup(voc)

  if voc and voc > 0 then
    g_logger.info("[VOC] vocation id: " .. tostring(voc) .. " group: " .. tostring(group))
    return
  end

  if retries and retries > 0 then
    vocationRetryEvent = scheduleEvent(function()
      logPlayerVocation(retries - 1)
    end, 500)
  end
end

local function isSpell(text)
  text = text:lower():trim()

  for spellName, spellData in pairs(SpellInfo['Default']) do
    local words = spellData.words
    local param = spellData.parameter
    local data = spellData
    data.spellName = spellName

    if not param then
      if words == text then
        return {data=data}
      end
    else
      if text:find(words) then
        text = text:gsub(words, ""):trim()
        text = text:gsub('"', "")
        text = text:gsub("'", "")
        return {data=data, param=text}
      end
    end
  end

  return false
end

function init()
  connect(g_game, {
    onGameStart = online,
    onGameEnd = offline,
    onSpellGroupCooldown = onSpellGroupCooldown,
    onSpellCooldown = onSpellCooldown
  })
  ProtocolGame.registerExtendedOpcode(ACTIONBAR_VOC_OPCODE, onActionbarExtendedOpcode)
  if g_game.isOnline() then
    online()
  end

  mouseGrabberWidget = g_ui.createWidget('UIWidget')
  mouseGrabberWidget:setVisible(false)
  mouseGrabberWidget:setFocusable(false)
  mouseGrabberWidget.onMouseRelease = onDropActionButton
end

function terminate()
  disconnect(g_game, {
    onGameStart = online,
    onGameEnd = offline,
    onSpellGroupCooldown = onSpellGroupCooldown,
    onSpellCooldown = onSpellCooldown
  })
  
  ProtocolGame.unregisterExtendedOpcode(ACTIONBAR_VOC_OPCODE)
end

function createActionBars()
  local bottomPanel = modules.game_interface.getBottomActionPanel()
  local leftPanel = modules.game_interface.getLeftActionPanel()
  local rightPanel = modules.game_interface.getRightActionPanel()

  for i = 1, 9 do
    local parent
    local index
    local layout

    if i <= 3 then
      parent = bottomPanel
      index = i
      layout = 'actionbar'
    elseif i <= 6 then
      parent = leftPanel
      index = i - 3
      layout = 'sideactionbar'
    else
      parent = rightPanel
      index = i - 6
      layout = 'sideactionbar'
    end

    actionBars[i] = g_ui.loadUI(layout, parent)
    actionBars[i]:setId("actionbar." .. i)
    actionBars[i].n = i
    parent:moveChildToIndex(actionBars[i], index)
  end
end

function offline()
  customVocationId = 0
  if vocationRetryEvent then
    removeEvent(vocationRetryEvent)
    vocationRetryEvent = nil
  end

  for index, actionbar in ipairs(actionBars) do
    if actionbar.tabBar then
      for i, actionButton in ipairs(actionbar.tabBar:getChildren()) do
        if actionButton.cooldownEvent then
          removeEvent(actionButton.cooldownEvent)
          actionButton.cooldownEvent = nil
        end
      end
    end
  end

  save()

  destroyAssignWindows()

  if mouseGrabberWidget then
    mouseGrabberWidget:destroy()
    mouseGrabberWidget = nil
  end

  for index, actionbar in ipairs(actionBars) do
    if actionbar.tabBar then
      for i, actionButton in ipairs(actionbar.tabBar:getChildren()) do
        local callback = actionButton.callback
        local hotkey = actionButton.hotkey and actionButton.hotkey:len() > 0 and actionButton.hotkey or false

        if callback and hotkey then
          local gameRootPanel = modules.game_interface.getRootPanel()
          g_keyboard.unbindKeyPress(hotkey, callback, gameRootPanel)
        end
      end
    end
  end

  for i, panel in ipairs(actionBars) do
    panel:destroy()
  end

  actionBars = {}
end

function online()
  settingsFile = modules.client_profiles.getSettingsFilePath("actionbar_v2.json")

  load()
  createActionBars()
  show()
  destroyAssignWindows()

  logPlayerVocation(10)

  g_logger.info("[ActionBar] SpellInfo istnieje: " .. tostring(SpellInfo ~= nil))
  if SpellInfo and SpellInfo['Default'] then
    local count = 0
    for k, v in pairs(SpellInfo['Default']) do
      count = count + 1
    end
    g_logger.info("[ActionBar] Liczba spelli: " .. count)
  else
    g_logger.info("[ActionBar] SpellInfo['Default'] jest NIL")
  end
  g_logger.info("[ActionBar] SpelllistSettings istnieje: " .. tostring(SpelllistSettings ~= nil))
  g_logger.info("[ActionBar] Spells istnieje: " .. tostring(Spells ~= nil))
  g_logger.info("[ActionBar] SpellIcons istnieje: " .. tostring(SpellIcons ~= nil))
end

function show()
  for i = 1, #actionBars do
    local actionbar = actionBars[i]
    local enabled = g_settings.getBoolean("actionbar" .. i, false)

    actionbar:setOn(enabled)
    setupActionBar(i)
  end
end

function refresh()
  save()

  settingsFile = modules.client_profiles.getSettingsFilePath("actionbar_v2.json")

  load()
  show()
  destroyAssignWindows()
end

function translateHotkeyDesc(text)
  if not text then
    return ""
  end

  local values = {
    {"Shift", "S"},
    {"Ctrl", "C"},
    {"+", ""},
    {"PageUp", "PgUp"},
    {"PageDown", "PgDown"},
    {"Enter", "Return"},
    {"Insert", "Ins"},
    {"Delete", "Del"},
    {"Escape", "Esc"}
  }

  for i, v in pairs(values) do
    text = text:gsub(v[1], v[2])
  end

  if text:len() > 6 then
    text = text:sub(text:len() - 3, text:len())
    text = "..." .. text
  end

  return text
end

function destroyAssignWindows()
  local windows = {
    'assignItemWindow',
    'assignSpellWindow',
    'assignTextWindow',
    'assignHotkeyWindow'
  }

  local rootWidget = g_ui.getRootWidget()
  for i, id in ipairs(windows) do
    local widget = rootWidget[id]

    if widget then
      widget:destroy()
    end
  end
end

function changeLockState(widget)
  local actionbar = widget:getParent():getParent()

  widget:setOn(not widget:isOn())
  widget.image:setOn(widget:isOn())
  actionbar.locked = not widget:isOn()

  settings[actionbar:getId()] = not widget:isOn() or nil
end

function moveActionButtons(widget)
  local dir = widget:getId()
  local actionBar = widget:getParent():getParent()
  local scroll = actionBar.actionScroll
  local buttons = {actionBar.prevPanel.prev, actionBar.prevPanel.first, actionBar.nextPanel.next, actionBar.nextPanel.last}

  if dir == "next" then
    scroll:increment(37)
  elseif dir == "last" then
    scroll:setValue(scroll:getMaximum())
  elseif dir == "prev" then
    scroll:decrement(37)
  else
    scroll:setValue(scroll:getMinimum())
  end

  local prevEnabled = scroll:getValue() > 0
  local nextEnabled = scroll:getValue() < scroll:getMaximum()

  buttons[1]:setOn(prevEnabled)
  buttons[2]:setOn(prevEnabled)
  buttons[3]:setOn(nextEnabled)
  buttons[4]:setOn(nextEnabled)
  buttons[1].image:setOn(prevEnabled)
  buttons[2].image:setOn(prevEnabled)
  buttons[3].image:setOn(nextEnabled)
  buttons[4].image:setOn(nextEnabled)
end

function onDropActionButton(self, mousePosition, mouseButton)
  if not g_ui.isMouseGrabbed() then
    return
  end

  local clickedWidget = modules.game_interface.getRootPanel():recursiveGetChildByPos(mousePosition, false)
  if clickedWidget and clickedWidget:getParent() and clickedWidget:getParent():getStyleName():find('ActionButton') then
    if cachedSettings then
      clickedWidget = clickedWidget:getParent()
      if clickedWidget ~= cachedSettings.widget then
        local clickedHotkey = clickedWidget.hotkey
        local cachedHotkey = cachedSettings.widget.hotkey

        settings[cachedSettings.id] = settings[clickedWidget:getId()]
        settings[clickedWidget:getId()] = cachedSettings.data

        local clickedTill = clickedWidget.cooldownTill or 0
        local clickedStart = clickedWidget.cooldownStart or 0
        local cachedTill = cachedSettings.widget.cooldownTill or 0
        local cachedStart = cachedSettings.widget.cooldownStart or 0

        cachedSettings.widget.cooldownTill = clickedTill
        cachedSettings.widget.cooldownStart = clickedStart
        clickedWidget.cooldownTill = cachedTill
        clickedWidget.cooldownStart = cachedStart

        settings[cachedSettings.id] = settings[cachedSettings.id] or {}
        settings[cachedSettings.id].hotkey = cachedHotkey
        settings[clickedWidget:getId()] = settings[clickedWidget:getId()] or {}
        settings[clickedWidget:getId()].hotkey = clickedHotkey

        updateCooldown(clickedWidget)
        updateCooldown(cachedSettings.widget)
        setupButton(cachedSettings.widget)
        setupButton(clickedWidget)
      end
    end
  end

  cachedSettings.widget.item:setBorderColor('#00000000')
  cachedSettings = nil
  g_mouse.popCursor('target')
  self:ungrabMouse()
end

function setupActionBar(n)
  local actionbar = actionBars[n]
  local visible = actionbar:isVisible()
  local locked = settings[actionbar:getId()]
  actionbar.tabBar.onMouseWheel = nil

  actionbar.locked = locked
  actionbar.nextPanel.lock:setOn(not locked)
  actionbar.nextPanel.lock.image:setOn(not locked)

  if not visible then
    return actionbar.tabBar:destroyChildren()
  else
    actionbar.tabBar:destroyChildren()
    for i = 1, 50 do
      local layout = n < 4 and 'ActionButton' or 'SideActionButton'
      local widget = g_ui.createWidget(layout, actionbar.tabBar)
      widget:setId(actionbar.n .. "." .. i)

      setupButton(widget)
    end
  end
end

function setupButton(widget)
  local id = widget:getId()
  local config = settings[id]
  local actionbar = widget:getParent():getParent()

  widget.item:setShowCount(false)
  widget.item.onItemChange = nil

  widget.type = TYPE.BLANK
  widget.text:setText("")
  widget.parameterText:setText("")
  if widget.item:getItemId() ~= 0 then
    widget.item:setItemId(0)
  end
  widget.item:setOn(false)
  widget.autoSay = nil
  widget.action = ACTION.BLANK
  widget.spellData = nil
  widget.item:setItemVisible(true)
  widget.text:setImageSource('')
  widget.hotkey = config and config.hotkey or ""
  widget.callback = nil

  if config and config.type then
    widget.item:setOn(true)
    widget.type = config.type
    widget.text:setText(config.sayText or "")
    if widget.item:getItemId() ~= (config.itemId and config.itemId > 100 and config.itemId or 0) then
      widget.item:setItem(Item.create(config.itemId, 50))
    end
    widget.sayText = config.sayText
    widget.autoSay = config.autoSay
    widget.action = config.action
    widget.spellData = config.spellData
    if config.type ~= 0 and config.type ~= 3 then
      widget.item:setItemVisible(false)
    end
  end

  setupAction(widget)

  widget.hotkeyLabel:setText(translateHotkeyDesc(widget.hotkey))

  if widget.spellData then
    widget.text:setImageSource(widget.spellData.source)
    widget.text:setImageClip(widget.spellData.clip)

    local param = widget.spellData.param
    if param and param:len() > 6 then
      param = param:sub(1, 5) .. "..."
    end
    widget.parameterText:setText(param or "")
  else
    widget.text:setImageSource('')
  end

  widget.item.onDragEnter = function(self)
    if g_ui.isMouseGrabbed() or actionbar.locked then
      return
    end
    mouseGrabberWidget:grabMouse()
    g_mouse.pushCursor('target')

    self:setBorderColor('#FFFFFF')
    cachedSettings = {id = widget:getId(), data = settings[widget:getId()], widget = widget}
  end

  widget.onMouseRelease = function(widget, mousePos, mouseButton)
    if mouseButton == MouseRightButton then
      local menu = g_ui.createWidget('PopupMenu')
      menu:setGameMenu(true)
      menu:addOption(widget.spellId and tr('Edit Spell') or tr('Assign Spell'), function() assignSpell(widget) end)
      menu:addOption(widget.item:getItemId() > 100 and tr('Edit Object') or tr('Assign Object'), function() assignItem(widget) end)
      menu:addOption(widget.text:getText():len() > 0 and tr('Edit Text') or tr('Assign Text'), function() assignText(widget) end)
      menu:addOption(widget.hotkey and tr('Edit Hotkey') or tr('Assign Hotkey'), function() assignHotkey(widget) end)

      if widget.type > 0 then
        menu:addSeparator()
        menu:addOption(tr('Clear Action'), function() resetSlot(widget) end)
      end
      menu:display(mousePos)
    elseif mouseButton == MouseLeftButton and widget.callback then
      widget.callback()
    end
  end

  widget.item.onItemChange = function(widget)
    widget:setOn(true)
    assignItem(widget:getParent())
  end

  local itemAction
  if widget.type == TYPE.ITEM then
    if widget.action == ACTION.EQUIP then
      itemAction = "Equip/Unequip this object"
    elseif widget.action == ACTION.USE then
      itemAction = "Use this object"
    elseif widget.action == ACTION.USE_SELF then
      itemAction = "Use this object on Yourself"
    elseif widget.action == ACTION.USE_TARGET then
      itemAction = "Use this object on Attack Target"
    elseif widget.action == ACTION.USE_CROSS then
      itemAction = "Use this object with Crosshair"
    end
  end

  local actionDesc
  local spellData = widget.spellData
  if widget.type == TYPE.BLANK then
    actionDesc = "None"
  elseif widget.type == TYPE.TEXT then
    actionDesc = 'Say: "' .. widget.text:getText() .. '"\n'
    actionDesc = actionDesc .. "Auto sent:  " .. (widget.autoSay and "Yes" or "No")
  elseif widget.type == TYPE.SPELL then
    local paramText
    if spellData.param and spellData.param:len() > 0 then
      paramText = ' "' .. spellData.param .. '"'
    else
      paramText = ""
    end
    actionDesc = "Cast " .. spellData.name .. "\n"
    actionDesc = actionDesc .. "Formula:  " .. spellData.words .. paramText .. "\n"
    actionDesc = actionDesc .. "Cooldown:  " .. spellData.cd .. "s\n"
    actionDesc = actionDesc .. "Mana:  " .. spellData.mana
  elseif widget.type == TYPE.ITEM then
    actionDesc = itemAction
  end

  local hotkeyDesc = widget.hotkey and widget.hotkey:len() > 0 and widget.hotkey or "None"
  local tooltip = "Action Button " .. id
  tooltip = tooltip .. "\n\n\tAction:  " .. actionDesc
  tooltip = tooltip .. "\nHotkeys:  " .. hotkeyDesc

  widget.item:setTooltip(tooltip)
end

function resetSlot(widget)
  local hotkey = settings[widget:getId()] and settings[widget:getId()].hotkey or nil
  if hotkey and hotkey:len() > 0 and widget.callback then
    local gameRootPanel = modules.game_interface.getRootPanel()
    g_keyboard.unbindKeyPress(widget.hotkey, widget.callback, gameRootPanel)
  end

  if hotkey then
    settings[widget:getId()] = {hotkey = hotkey}
  else
    settings[widget:getId()] = nil
  end

  setupButton(widget)
end

function assignItem(widget)
  destroyAssignWindows()
  local radio = UIRadioGroup.create()
  local id = widget.item:getItemId()

  if id == 0 and widget.item:isOn() then
    return resetSlot(widget)
  end

  window = g_ui.loadUI('object', g_ui.getRootWidget())
  window:show()
  window:raise()
  window:focus()

  window:setText("Assign Object to Action Button " .. widget:getId())
  window:setId("assignItemWindow")

  window.select.onClick = function()
    modules.game_itemselector.show(widget.item)
  end

  window.item:setShowCount(false)
  window.item.onItemChange = function(widget)
    local item = window.item:getItem()

    if item then
      for i, child in ipairs(window.checks:getChildren()) do
        radio:addWidget(child)

        if item:getId() < 100 then
          child:setEnabled(false)
        elseif i < 4 then
          local check = item:isMultiUse()
          child:setEnabled(check)
          if check then
            radio:selectWidget(child)
          end
        elseif g_game.getClientVersion() >= 910 then
          if i == 4 then
            local check = true
            child:setEnabled(check)
            if check then
              radio:selectWidget(child)
            end
          else
            child:setEnabled(true)
            radio:selectWidget(child)
          end
        else
          child:setVisible(false)
        end
      end
    end

    window.buttonOk:setEnabled(item and item:getId() > 100)
    window.buttonApply:setEnabled(item and item:getId() > 100)
  end

  window.item:setItemId(id)

  local actionType = widget.action or 0
  if actionType > ACTION.BLANK then
    local selectedId
    if actionType == ACTION.USE_SELF then
      selectedId = "useSelf"
    elseif actionType == ACTION.USE_TARGET then
      selectedId = "useTarget"
    elseif actionType == ACTION.USE_CROSS then
      selectedId = "useCross"
    elseif actionType == ACTION.EQUIP then
      selectedId = "equip"
    elseif actionType == ACTION.USE then
      selectedId = "use"
    end

    for i, child in ipairs(radio.widgets) do
      local childId = child:getId()
      if childId == selectedId then
        radio:selectWidget(child)
        break
      end
    end
  end

  local okFunc = function(destroy)
    local hotkey = settings[widget:getId()] and settings[widget:getId()].hotkey
    if hotkey and hotkey:len() > 0 and widget.callback then
      local gameRootPanel = modules.game_interface.getRootPanel()
      g_keyboard.unbindKeyPress(widget.hotkey, widget.callback, gameRootPanel)
    end

    settings[widget:getId()] = {hotkey = hotkey}
    settings[widget:getId()].itemId = window.item:getItemId()
    settings[widget:getId()].type = TYPE.ITEM

    local selected = radio:getSelectedWidget():getId()
    if selected == "useSelf" then
      settings[widget:getId()].action = ACTION.USE_SELF
    elseif selected == "useTarget" then
      settings[widget:getId()].action = ACTION.USE_TARGET
    elseif selected == "useCross" then
      settings[widget:getId()].action = ACTION.USE_CROSS
    elseif selected == "equip" then
      settings[widget:getId()].action = ACTION.EQUIP
    else
      settings[widget:getId()].action = ACTION.USE
    end

    if destroy then
      window:destroy()
      radio:destroy()
    end
    setupButton(widget)
  end

  local cancelFunc = function()
    setupButton(widget)
    window:destroy()
    radio:destroy()
  end

  window.buttonOk.onClick = function() okFunc(true) end
  window.onEnter = function() okFunc(true) end
  window.buttonApply.onClick = function() okFunc(false) end
  window.buttonClose.onClick = cancelFunc
  window.onEscape = cancelFunc

  local actionbar = widget:getParent():getParent()
  if actionbar.locked then
    cancelFunc()
  end
end

function assignText(widget)
  destroyAssignWindows()

  window = g_ui.loadUI('text', g_ui.getRootWidget())
  window:show()
  window:raise()
  window:focus()

  window.text.onTextChange = function(self, text)
    window.buttonOk:setEnabled(text:len() > 0)
    window.buttonApply:setEnabled(text:len() > 0)
  end

  window.text:setText(widget.text:getText())
  if widget.type > 0 then
    window.checkPanel.tick:setChecked(widget.autoSay)
  end

  local okFunc = function(destroy)
    local autoSay = window.checkPanel.tick:isChecked()
    local text = window.text:getText()

    local hotkey = settings[widget:getId()] and settings[widget:getId()].hotkey
    if hotkey and hotkey:len() > 0 and widget.callback then
      local gameRootPanel = modules.game_interface.getRootPanel()
      g_keyboard.unbindKeyPress(hotkey, widget.callback, gameRootPanel)
    end

    settings[widget:getId()] = {hotkey = hotkey}

    local spell = isSpell(text)
    if spell then
      local paramText = spell.param
      local spellData = spell.data
      local newGroup = {}
      for groupId, duration in pairs(spellData.group) do
        table.insert(newGroup, groupId)
      end
      spellData.group = newGroup

      settings[widget:getId()].type = TYPE.SPELL
      settings[widget:getId()].spellData = {
        words = spellData.words,
        cd = spellData.exhaustion / 1000,
        mana = spellData.mana,
        source = SpelllistSettings['Default'].iconFile,
        clip = Spells.getImageClip(SpellIcons[spellData.icon][1], 'Default'),
        name = spellData.spellName,
        param = paramText,
        group = spellData.group,
        id = spellData.id
      }
    else
      settings[widget:getId()].sayText = text
      settings[widget:getId()].type = TYPE.TEXT
      settings[widget:getId()].autoSay = autoSay
    end

    if destroy then
      window:destroy()
    end
    setupButton(widget)
  end

  local cancelFunc = function()
    window:destroy()
    setupButton(widget)
  end

  window.buttonOk.onClick = function() okFunc(true) end
  window.buttonApply.onClick = function() okFunc(false) end
  window.buttonClose.onClick = cancelFunc
  window.onEscape = cancelFunc
  window.onEnter = function() okFunc(true) end

  local actionbar = widget:getParent():getParent()
  if actionbar.locked then
    cancelFunc()
  end
end

function assignSpell(actionWidget)
  destroyAssignWindows()
  local radio = UIRadioGroup.create()

  window = g_ui.loadUI('spell', g_ui.getRootWidget())
  window:show()
  window:raise()
  window:focus()
  window:setId('assignSpellWindow')

  window:setText("Assign Spell to Action Button " .. actionWidget:getId())

  if g_game.getClientVersion() < 910 then
    window.checkPanel:setVisible(false)
  end

  local spells = modules.gamelib.SpellInfo['Default']
  for spellName, spellData in pairs(spells) do
    if SpellIcons[spellData.icon] and SpellIcons[spellData.icon][1] then
      local spellWidget = g_ui.createWidget('SpellPreview', window.spellList)
      if spellWidget then
        radio:addWidget(spellWidget)

        local newGroup = {}
        for groupId, duration in pairs(spellData.group) do
          table.insert(newGroup, groupId)
        end

        local iconClip = ""
        local ok, result = pcall(function()
          return Spells.getImageClip(SpellIcons[spellData.icon][1], 'Default')
        end)
        if ok then
          iconClip = result
        else
          iconClip = "0 0 32 32"
        end

        spellWidget:setId(tostring(spellData.id) .. "_" .. spellName:gsub("[%s%p]", "_"))
        spellWidget:setText(spellName .. "\n" .. spellData.words)
        spellWidget.voc = spellData.vocations
        spellWidget.param = spellData.parameter
        spellWidget.source = SpelllistSettings['Default'].iconFile
        spellWidget.clip = iconClip
        spellWidget.image:setImageSource(spellWidget.source)
        spellWidget.image:setImageClip(spellWidget.clip)

        spellWidget.spellData = {
          words = spellData.words,
          cd = spellData.exhaustion / 1000,
          mana = spellData.mana,
          source = spellWidget.source,
          clip = spellWidget.clip,
          name = spellName,
          param = spellData.parameter,
          group = newGroup,
          id = spellData.id
        }
      end
    end
  end

  local allSpellWidgets = window.spellList:getChildren()
  table.sort(allSpellWidgets, function(a, b)
    if not a.spellData or not b.spellData then
      return false
    end
    return a.spellData.name < b.spellData.name
  end)
  for i, w in ipairs(allSpellWidgets) do
    window.spellList:moveChildToIndex(w, i)
  end

  local function filterByVocation(a, filter)
    window.spellList.onChildFocusChange = nil
    local allWidgets = window.spellList:getChildren()
    local firstVisible = nil

    for i, w in ipairs(allWidgets) do
      local viable = not filter or canUseSpellForCurrentVocation(w.voc)
      w:setVisible(viable)

      if viable and not firstVisible then
        firstVisible = w
      end
    end

    if firstVisible then
      radio:selectWidget(firstVisible)
    end

    local currentSpell = actionWidget.spellData and actionWidget.spellData.id or 0
    if currentSpell > 0 then
      for i, child in ipairs(radio.widgets) do
        local childId = child.spellData and child.spellData.id or 0
        if childId == currentSpell then
          child:setVisible(true)
          radio:selectWidget(child)
          break
        end
      end
    end
  end

radio.onSelectionChange = function()
  if not window then
    return
  end

  local selected = radio:getSelectedWidget()
  if not selected or not selected.spellData then
    return
  end

  local previewText = ""
  if selected.spellData.name and selected.spellData.words then
    previewText = selected.spellData.name .. "\n" .. selected.spellData.words
  elseif selected.getText then
    previewText = selected:getText()
  end

  window.preview:setText(previewText)
  window.preview.image:setImageSource(selected.source or "")
  window.preview.image:setImageClip(selected.clip or "0 0 32 32")
  window.paramLabel:setOn(selected.param and true or false)
  window.paramText:setEnabled(selected.param and true or false)

  if selected.spellData.param then
    window.paramText:setText(selected.spellData.param)
  else
    window.paramText:setText("")
  end
end

  window.checkPanel.tick.onCheckChange = filterByVocation
  filterByVocation(nil, true)

  local okFunc = function(destroy)
    local selected = radio:getSelectedWidget()
    if not selected or not selected.spellData then
      return
    end

    selected.spellData.param = window.paramText:getText()

    local hotkey = settings[actionWidget:getId()] and settings[actionWidget:getId()].hotkey
    if hotkey and hotkey:len() > 0 and actionWidget.callback then
      local gameRootPanel = modules.game_interface.getRootPanel()
      g_keyboard.unbindKeyPress(actionWidget.hotkey, actionWidget.callback, gameRootPanel)
    end

    settings[actionWidget:getId()] = {hotkey = hotkey}
    settings[actionWidget:getId()].spellData = selected.spellData
    settings[actionWidget:getId()].type = TYPE.SPELL

    if destroy then
      window:destroy()
    end
    setupButton(actionWidget)
  end

  local cancelFunc = function()
    window:destroy()
    setupButton(actionWidget)
  end

  window.buttonOk.onClick = function() okFunc(true) end
  window.buttonApply.onClick = function() okFunc(false) end
  window.buttonClose.onClick = cancelFunc
  window.onEscape = cancelFunc
  window.onEnter = function() okFunc(true) end

  local actionbar = actionWidget:getParent():getParent()
  if actionbar.locked then
    cancelFunc()
  end
end

function assignHotkey(widget)
  destroyAssignWindows()

  window = g_ui.loadUI('hotkey', g_ui.getRootWidget())
  window:show()
  window:raise()
  window:focus()

  local barN = widget:getParent():getParent().n
  local barDesc
  if barN < 4 then
    barDesc = "Bottom"
  elseif barN < 7 then
    barDesc = "Left"
  else
    barDesc = "Right"
  end

  barDesc = barDesc .. " Action Bar: Action Button " .. widget:getId()
  window:setText('Edit Hotkey for "' .. barDesc)
  window.desc:setText(window.desc:getText() .. barDesc .. '"')
  window.display:setText(widget.hotkey or "")

  window:grabKeyboard()
  window.onKeyDown = function(window, keyCode, keyboardModifiers)
    local keyCombo = determineKeyComboDesc(keyCode, keyboardModifiers)
    window.display:setText(keyCombo)
    return true
  end

  local okFunc = function()
    local hotkey = window.display:getText()

    settings[widget:getId()] = settings[widget:getId()] or {}

    if settings[widget:getId()].hotkey and settings[widget:getId()].hotkey:len() > 0 and widget.callback then
      local gameRootPanel = modules.game_interface.getRootPanel()
      g_keyboard.unbindKeyPress(widget.hotkey, widget.callback, gameRootPanel)
    end

    settings[widget:getId()].hotkey = hotkey
    window:destroy()
    setupButton(widget)
  end

  local clearFunc = function()
    settings[widget:getId()] = settings[widget:getId()] or {}

    if settings[widget:getId()].hotkey and settings[widget:getId()].hotkey:len() > 0 and widget.callback then
      local gameRootPanel = modules.game_interface.getRootPanel()
      g_keyboard.unbindKeyPress(widget.hotkey, widget.callback, gameRootPanel)
    end

    settings[widget:getId()].hotkey = ''
    window.display:setText('')
    window:destroy()
    setupButton(widget)
  end

  local closeFunc = function()
    window:destroy()
    setupButton(widget)
  end

  window.buttonOk.onClick = okFunc
  window.buttonClear.onClick = clearFunc
  window.buttonClose.onClick = closeFunc

  local actionbar = widget:getParent():getParent()
  if actionbar.locked then
    closeFunc()
  end
end

function setupAction(widget)
  if widget.type == TYPE.BLANK then
    if widget.hotkey and widget.hotkey:len() > 0 then
      local gameRootPanel = modules.game_interface.getRootPanel()
      widget.callback = function()
      end
      g_keyboard.bindKeyPress(widget.hotkey, widget.callback, gameRootPanel)
    end
    return
  end

  if widget.type == TYPE.TEXT then
    widget.callback = function()
      if modules.game_interface.isChatVisible() then
        if widget.autoSay then
          modules.game_console.sendMessage(widget.sayText)
        else
          modules.game_console.setTextEditText(widget.sayText)
        end
      elseif widget.autoSay then
        g_game.talk(widget.sayText)
      end
    end
  elseif widget.type == TYPE.SPELL then
    widget.callback = function()
      if g_app.isMobile() then
        local target = g_game.getAttackingCreature()
        if target then
          local pos = g_game.getLocalPlayer():getPosition()
          local tpos = target:getPosition()
          if pos and tpos then
            local offx = tpos.x - pos.x
            local offy = tpos.y - pos.y
            if offy < 0 and offx <= 0 and math.abs(offx) < math.abs(offy) then
              g_game.turn(Directions.North)
            elseif offy > 0 and offx >= 0 and math.abs(offx) < math.abs(offy) then
              g_game.turn(Directions.South)
            elseif offx < 0 and offy <= 0 and math.abs(offx) > math.abs(offy) then
              g_game.turn(Directions.West)
            elseif offx > 0 and offy >= 0 and math.abs(offx) > math.abs(offy) then
              g_game.turn(Directions.East)
            end
          end
        end
      end

      local paramText
      if widget.spellData.param and widget.spellData.param:len() > 0 then
        paramText = ' "' .. widget.spellData.param .. '"'
      else
        paramText = ""
      end
      g_game.talk(widget.spellData.words .. paramText)
    end
  elseif widget.type == TYPE.ITEM then
    widget.callback = function()
      if widget.action == ACTION.BLANK then
        return
      elseif widget.action == ACTION.EQUIP then
        if g_game.getClientVersion() >= 910 then
          local item = Item.create(widget.item:getItemId())
          return g_game.equipItem(item)
        end
      elseif widget.action == ACTION.USE then
        if g_game.getClientVersion() < 780 then
          local item = g_game.findPlayerItem(widget.item:getItemId(), widget.item:getItemSubType() or -1)
          if item then
            g_game.use(item)
          end
        else
          g_game.useInventoryItem(widget.item:getItemId())
        end
      elseif widget.action == ACTION.USE_SELF then
        if g_game.getClientVersion() < 780 then
          local item = g_game.findPlayerItem(widget.item:getItemId(), widget.item:getItemSubType() or -1)
          if item then
            g_game.useWith(item, g_game.getLocalPlayer())
          end
        else
          g_game.useInventoryItemWith(widget.item:getItemId(), g_game.getLocalPlayer(), widget.item:getItemSubType() or -1)
        end
      elseif widget.action == ACTION.USE_TARGET then
        local attackingCreature = g_game.getAttackingCreature()
        if not attackingCreature then
          local item = Item.create(widget.item:getItemId())
          if g_game.getClientVersion() < 780 then
            local tmpItem = g_game.findPlayerItem(widget.item:getItemId(), widget.item:getItemSubType() or -1)
            if not tmpItem then
              return
            end
            item = tmpItem
          end
          modules.game_interface.startUseWith(item, widget.item:getItemSubType() or -1)
          return
        end

        if not attackingCreature:getTile() then
          return
        end

        if g_game.getClientVersion() < 780 then
          local item = g_game.findPlayerItem(widget.item:getItemId(), widget.item:getItemSubType() or -1)
          if item then
            g_game.useWith(item, attackingCreature, widget.item:getItemSubType() or -1)
          end
        else
          g_game.useInventoryItemWith(widget.item:getItemId(), attackingCreature, widget.item:getItemSubType() or -1)
        end
      elseif widget.action == ACTION.USE_CROSS then
        local item = Item.create(widget.item:getItemId())
        if g_game.getClientVersion() < 780 then
          local tmpItem = g_game.findPlayerItem(widget.item:getItemId(), widget.item:getItemSubType() or -1)
          if not tmpItem then
            return true
          end
          item = tmpItem
        end
        modules.game_interface.startUseWith(item, widget.item:getItemSubType() or -1)
      end
    end
  end

  if widget.hotkey and widget.hotkey:len() > 0 and widget.callback then
    local gameRootPanel = modules.game_interface.getRootPanel()
    g_keyboard.bindKeyPress(widget.hotkey, widget.callback, gameRootPanel)
  end
end

function onSpellCooldown(iconId, duration)
  for index, actionbar in ipairs(actionBars) do
    for i, child in ipairs(actionbar.tabBar:getChildren()) do
      if child.type == 2 and child.spellData and child.spellData.id == iconId then
        startCooldown(child, duration)
      end
    end
  end
end

function onSpellGroupCooldown(groupId, duration)
  for index, actionbar in ipairs(actionBars) do
    for i, child in ipairs(actionbar.tabBar:getChildren()) do
      if child.type == 2 and child.spellData and child.spellData.group then
        for i, group in ipairs(child.spellData.group) do
          if groupId == group then
            startCooldown(child, duration)
          end
        end
      end
    end
  end
end

function startCooldown(action, duration)
  if not action or not duration then
    return
  end

  local ok = pcall(function()
    return action:getId()
  end)
  if not ok then
    return
  end

  if type(action.cooldownTill) == 'number' and action.cooldownTill > g_clock.millis() + duration then
    return
  end

  action.cooldownStart = g_clock.millis()
  action.cooldownTill = g_clock.millis() + duration
  updateCooldown(action)
end

function updateCooldown(action)
  if not action or not action.cooldownTill then
    return
  end

  local okParent, parent = pcall(function()
    return action:getParent()
  end)
  if not okParent or not parent then
    return
  end

  local okCooldown, cooldown = pcall(function()
    return action.cooldown
  end)
  if not okCooldown or not cooldown then
    return
  end

  local timeleft = action.cooldownTill - g_clock.millis()
  if timeleft <= 50 then
    cooldown:setPercent(100)
    action.cooldownEvent = nil
    cooldown:setText("")
    return
  end

  local duration = action.cooldownTill - action.cooldownStart
  if duration <= 0 then
    cooldown:setPercent(100)
    action.cooldownEvent = nil
    cooldown:setText("")
    return
  end

  local formattedText
  if timeleft > 60000 then
    formattedText = math.floor(timeleft / 60000) .. "m"
  else
    formattedText = timeleft / 1000
    formattedText = math.floor(formattedText * 10) / 10
    formattedText = math.floor(formattedText) .. "." .. math.floor(formattedText * 10) % 10
  end

  local retry
  if timeleft > 60000 then
    retry = math.min(math.floor(timeleft * 0.1), 60 * 1000)
    retry = math.max(retry, 100)
  elseif timeleft > 1000 then
    retry = 100
  else
    retry = 30
  end

  cooldown:setText(formattedText)
  cooldown:setPercent(100 - math.floor(100 * timeleft / duration))

  action.cooldownEvent = scheduleEvent(function()
    updateCooldown(action)
  end, retry)
end

function save()
  local status, result = pcall(function()
    return json.encode(settings, 2)
  end)
  if not status then
    return g_logger.error("Error while saving top bar settings. Data won't be saved. Details: " .. result)
  end
  if result:len() > 100 * 1024 * 1024 then
    return g_logger.error("Something went wrong, file is above 100MB, won't be saved")
  end
  g_resources.writeFileContents(settingsFile, result)
end

function load()
  if g_resources.fileExists(settingsFile) then
    local status, result = pcall(function()
      return json.decode(g_resources.readFileContents(settingsFile))
    end)
    if not status then
      return g_logger.error("Error while reading top bar settings file. Details: " .. result)
    end
    settings = result
  else
    settings = {}
  end
end