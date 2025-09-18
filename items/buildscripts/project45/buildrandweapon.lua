require "/scripts/util.lua"
require "/scripts/vec2.lua"
require "/scripts/versioningutils.lua"
require "/scripts/staticrandom.lua"
require "/scripts/project45/project45util.lua"
require "/items/buildscripts/abilities.lua"
require "/items/buildscripts/buildproject45neoneo.lua"

unrandBuild = build

function build(directory, config, parameters, level, seed)
  local configParameter = function(keyName, defaultValue)
    if parameters[keyName] ~= nil then
      return parameters[keyName]
    elseif config[keyName] ~= nil then
      return config[keyName]
    else
      return defaultValue
    end
  end

  if level and not configParameter("fixedLevel", false) then
    parameters.level = level
  end

  -- initialize randomization
  if seed then
    parameters.seed = seed
  else
    seed = configParameter("seed")
    if not seed then
      math.randomseed(util.seedTime())
      seed = math.random(1, 4294967295)
      parameters.seed = seed
    end
  end

  -- select the generation profile to use
  local builderConfig = {}
  if config.builderConfig then
    builderConfig = randomFromList(config.builderConfig, seed, "builderConfig")
  end

  -- sb.logInfo(config.itemName .. ": " .. sb.printJson(config.primaryAbility, 1))
  -- preprocess shared primary attack config
  local rng = sb.makeRandomSource(parameters.seed)
  local intParams = {
    maxAmmo="ceil",
    bulletsPerReload="floor",
    projectileCount="ceil"
  }
  local matchParams = {
    maxAmmo={"bulletsPerReload"}
  }
  local selectParams = set.new({
    "projectileKind",
    "projectileType",
    "burstCount"
  })
  for _, parameter in ipairs({
    
    "baseDamageMultiplier",
    "reloadCost",
    "cycleTime",
    "critChance",
    "critDamageMult",
    
    "chargeTime",
    "overchargeTime",
    "chargeDamageMult",

    "projectileKind",
    "projectileType",
    "burstCount",

    "projectileCount",
    "multishot",
    
    "inaccuracy",
    "spread",
    "recoilAmount",
    "recoilMaxDeg",
    "recoverTime",
    "recoverDelay",
    
    "bulletsPerReload",    
    "maxAmmo",
  }) do
    if config.primaryAbility[parameter] and type(config.primaryAbility[parameter]) == "table" then  
      
      if selectParams[parameter] then
        config.primaryAbility[parameter] = randomFromList(config.primaryAbility[parameter], seed, parameter)
      else
        config.primaryAbility[parameter] = rng:randf(config.primaryAbility[parameter][1], config.primaryAbility[parameter][2])
      end

      if intParams[parameter] then
        config.primaryAbility[parameter] = math[intParams[parameter]](config.primaryAbility[parameter])
      end
      for _, matchParam in ipairs(matchParams[parameter] or {nil}) do
        if not config.primaryAbility[matchParam] then
          config.primaryAbility[matchParam] = config.primaryAbility[parameter]
        end
      end
    end
  end
  
  if (config.primaryAbility.burstCount or 1) > 1 then
    config.primaryAbility.fireTime = config.primaryAbility.cycleTime * 4
    config.primaryAbility.cycleTime = config.primaryAbility.cycleTime / 2
  end

  if config.project45GunModInfo and type(config.project45GunModInfo.upgradeCapacity) == "table" then
    config.project45GunModInfo.upgradeCapacity = math.ceil(rng:randf(
      config.project45GunModInfo.upgradeCapacity[1],
      config.project45GunModInfo.upgradeCapacity[2]
    ))
  end


  -- select, load and merge abilities
  setupAbility(config, parameters, "alt", builderConfig, seed)
  setupAbility(config, parameters, "primary", builderConfig, seed)

  -- elemental type
  if not parameters.elementalType and builderConfig.elementalType then
    parameters.elementalType = randomFromList(builderConfig.elementalType, seed, "elementalType")
  end
  local elementalType = configParameter("elementalType", "physical")

  -- elemental config
  if builderConfig.elementalConfig then
    util.mergeTable(config, builderConfig.elementalConfig[elementalType])
  end
  if config.altAbility and config.altAbility.elementalConfig then
    util.mergeTable(config.altAbility, config.altAbility.elementalConfig[elementalType])
  end

  -- elemental tag
  replacePatternInData(config, nil, "<elementalType>", elementalType)
  replacePatternInData(config, nil, "<elementalName>", elementalType:gsub("^%l", string.upper))

  -- name
  if not parameters.shortdescription and builderConfig.nameGenerator then
    parameters.shortdescription = root.generateName(util.absolutePath(directory, builderConfig.nameGenerator), seed)
  end

  -- merge damage properties
  if builderConfig.damageConfig then
    util.mergeTable(config.damageConfig or {}, builderConfig.damageConfig)
  end

  -- build palette swap directives
  config.paletteSwaps = ""
  if builderConfig.palette then
    local palette = root.assetJson(util.absolutePath(directory, builderConfig.palette))
    local selectedSwaps = randomFromList(palette.swaps, seed, "paletteSwaps")
    for k, v in pairs(selectedSwaps) do
      config.paletteSwaps = string.format("%s?replace=%s=%s", config.paletteSwaps, k, v)
    end
  end

  -- merge extra animationCustom
  if builderConfig.animationCustom then
    util.mergeTable(config.animationCustom or {}, builderConfig.animationCustom)
  end

  -- animation parts
  if builderConfig.animationParts then
    config.animationParts = config.animationParts or {}
    if parameters.animationPartVariants == nil then parameters.animationPartVariants = {} end
    for k, v in pairs(builderConfig.animationParts) do
      if type(v) == "table" then
        if v.variants and (not parameters.animationPartVariants[k] or parameters.animationPartVariants[k] > v.variants) then
          parameters.animationPartVariants[k] = randomIntInRange({1, v.variants}, seed, "animationPart"..k)
        end
        config.animationParts[k] = util.absolutePath(directory, string.gsub(v.path, "<variant>", parameters.animationPartVariants[k] or ""))
        if v.paletteSwap then
          config.animationParts[k] = config.animationParts[k] .. config.paletteSwaps
        end
      else
        config.animationParts[k] = v
      end
    end
  end

  -- set gun part offsets
  local partImagePositions = {}
  if builderConfig.gunParts then
    construct(config, "animationCustom", "animatedParts", "parts")
    local imageOffset = {0,0}
    local gunPartOffset = {0,0}
    for _,part in ipairs(builderConfig.gunParts) do
      local imageSize = root.imageSize(config.animationParts[part])
      construct(config.animationCustom.animatedParts.parts, part, "properties")
      
      imageOffset = vec2.add(imageOffset, {imageSize[1] / 2, 0})
      if part == "middle" then
        config.vanillaBaseOffset =  {config.baseOffset[1] + imageOffset[1] / 8, config.baseOffset[2]}
      else
        config.animationCustom.animatedParts.parts[part].properties.offset = {config.baseOffset[1] + imageOffset[1] / 8, config.baseOffset[2]}
      end
      partImagePositions[part] = copy(imageOffset)
      imageOffset = vec2.add(imageOffset, {imageSize[1] / 2, 0})
    end
    config.muzzleOffset = vec2.add(config.muzzleOffset or {0,0}, vec2.div(imageOffset, 8))
  end

  -- elemental fire sounds
  if config.fireSounds then
    construct(config, "animationCustom", "sounds", "fire")
    local sound = randomFromList(config.fireSounds, seed, "fireSound")
    config.animationCustom.sounds.fire = type(sound) == "table" and sound or { sound }
  end

  if config.boltSounds then
    construct(config, "animationCustom", "sounds", "boltPull")
    construct(config, "animationCustom", "sounds", "boltPush")
    local boltSound = randomFromList(config.boltSounds, seed, "boltSound")
    config.animationCustom.sounds.boltPull = { boltSound.boltPull }
    config.animationCustom.sounds.boltPush = { boltSound.boltPush }
  end

  if config.chargeSounds then
    construct(config, "animationCustom", "sounds", "chargeDrone")
    construct(config, "animationCustom", "sounds", "chargeWhine")
    local chargeSound = randomFromList(config.chargeSounds, seed, "chargeSound")
    config.animationCustom.sounds.chargeDrone = { chargeSound.chargeDrone }
    config.animationCustom.sounds.chargeWhine = { chargeSound.chargeWhine }
  end

  -- build inventory icon
  if not config.inventoryIcon and config.animationParts then
    config.inventoryIcon = jarray()
    local parts = builderConfig.iconDrawables or {}
    for _,partName in pairs(parts) do
      local drawable = {
        image = config.animationParts[partName] .. config.paletteSwaps,
        position = partImagePositions[partName]
      }
      table.insert(config.inventoryIcon, drawable)
    end
  end

  
  config.tooltipKind = "project45gun"

  parameters = sb.jsonMerge(parameters or {}, {rarity = config.rarity or "essential"})

  return unrandBuild(directory, config, parameters, level, seed)
end

function scaleConfig(ratio, value)
  if type(value) == "table" then
    return util.lerp(ratio, value[1], value[2])
  else
    return value
  end
end
