local EVENT = 'shepherd_characters:'

local view = nil
local nuiReady = false
local selectorOpen = false
local moving = false
local playing = false
local camera = nil

local function notify(message)
    TriggerEvent('ox_lib:notify', Notification('Characters', message))
end

local function waitFor(ms, check)
    local deadline = GetGameTimer() + ms
    while not check() do
        if GetGameTimer() >= deadline then
            return false
        end
        Wait(0)
    end
    return true
end

local function fadeOut()
    DoScreenFadeOut(500)
    waitFor(2000, IsScreenFadedOut)
end

local function transition(fn)
    while moving do
        Wait(0)
    end
    moving = true
    local ok, err = pcall(fn)
    moving = false
    if not ok then
        print(('^1[error]^7 %s'):format(err))
        DoScreenFadeIn(500)
    end
end

local function setAutoSpawn(enabled)
    if GetResourceState('spawnmanager') == 'started' then
        pcall(function()
            exports.spawnmanager:setAutoSpawn(enabled)
        end)
    end
end

local function setHudVisible(visible)
    local hud = Config.Selector.hud
    if hud and GetResourceState(hud) == 'started' then
        pcall(function()
            exports[hud]:setVisible(visible)
        end)
    end
end

local function sendView()
    if nuiReady and selectorOpen and view then
        SendNUIMessage({ action = 'open', view = view, genders = Config.Genders, aop = Aop.get() })
    end
end

local function holdPed()
    local ped = PlayerPedId()
    local spot = Config.Selector.camera
    FreezeEntityPosition(ped, true)
    SetEntityVisible(ped, false, false)
    SetEntityCollision(ped, false, false)
    SetEntityInvincible(ped, true)
    if #(GetEntityCoords(ped) - spot) > 5.0 then
        SetEntityCoordsNoOffset(ped, spot.x, spot.y, spot.z, false, false, false)
    end
end

local function removeCamera()
    if camera then
        RenderScriptCams(false, false, 0, true, true)
        DestroyCam(camera, false)
        camera = nil
    end
end

local function enterSelector()
    selectorOpen = true
    playing = false
    setAutoSpawn(false)
    fadeOut()

    local ped = PlayerPedId()
    if IsEntityDead(ped) then
        local coords = GetEntityCoords(ped)
        NetworkResurrectLocalPlayer(coords.x, coords.y, coords.z, 0.0, true, false)
        ped = PlayerPedId()
    end
    ClearPedTasksImmediately(ped)
    RemoveAllPedWeapons(ped, true)
    holdPed()

    local settings = Config.Selector
    camera = CreateCamWithParams(
        'DEFAULT_SCRIPTED_CAMERA',
        settings.camera.x,
        settings.camera.y,
        settings.camera.z,
        0.0,
        0.0,
        0.0,
        settings.fov,
        false,
        2
    )
    PointCamAtCoord(camera, settings.lookAt.x, settings.lookAt.y, settings.lookAt.z)
    SetCamActive(camera, true)
    RenderScriptCams(true, false, 0, true, true)

    setHudVisible(false)
    DisplayRadar(false)
    ShutdownLoadingScreen()
    ShutdownLoadingScreenNui()
    SetNuiFocus(true, true)
    sendView()
    DoScreenFadeIn(500)

    -- Other scripts can move the ped, take the focus or turn auto spawn back on
    CreateThread(function()
        while selectorOpen do
            if not moving then
                holdPed()
                setAutoSpawn(false)
                if not IsNuiFocused() then
                    SetNuiFocus(true, true)
                end
            end
            Wait(500)
        end
    end)
end

local function closeSelector()
    selectorOpen = false
    SendNUIMessage({ action = 'close' })
    SetNuiFocus(false, false)
end

-- Returns without a change when the ped already fits, see Config.KeepAppearance.
local function applyModel(gender)
    local name
    for _, entry in ipairs(Config.Genders) do
        if entry.value == gender then
            name = entry.model
        end
    end
    local model = joaat(name or Config.Genders[1].model)
    if Config.KeepAppearance and GetEntityModel(PlayerPedId()) == model then
        return
    end
    if not IsModelInCdimage(model) or not IsModelValid(model) then
        print(('^1[error]^7 the model for gender "%s" does not exist'):format(gender))
        return
    end
    RequestModel(model)
    if waitFor(15000, function()
        return HasModelLoaded(model)
    end) then
        SetPlayerModel(PlayerId(), model)
        SetPedDefaultComponentVariation(PlayerPedId())
        SetModelAsNoLongerNeeded(model)
    end
end

-- Puts someone saved in mid-air, or slightly under the map, on whatever is below. Floors count as ground.
local function safeHeight(x, y, z)
    local found, ground = GetGroundZFor_3dCoord(x, y, z + 1.0, false)
    if not found then
        return z
    end
    local onWater, water = GetWaterHeight(x, y, z)
    local surface = onWater and water > ground and water or ground + 1.0
    return z - surface > 3.0 and surface or math.max(z, ground + 0.5)
end

local function placePed(x, y, z, heading)
    local ped = PlayerPedId()
    FreezeEntityPosition(ped, true)
    RequestCollisionAtCoord(x, y, z)
    SetEntityCoordsNoOffset(ped, x, y, z, false, false, false)
    NetworkResurrectLocalPlayer(x, y, z, heading, true, false)

    ped = PlayerPedId()
    SetEntityCollision(ped, true, true)
    waitFor(10000, function()
        RequestCollisionAtCoord(x, y, z)
        return HasCollisionLoadedAroundEntity(ped)
    end)
    SetEntityCoordsNoOffset(ped, x, y, safeHeight(x, y, z), false, false, false)
    SetEntityHeading(ped, heading)

    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    ClearPedBloodDamage(ped)
    ClearPlayerWantedLevel(PlayerId())
    SetGameplayCamRelativeHeading(0.0)
    SetEntityInvincible(ped, false)
    SetEntityVisible(ped, true, false)
    FreezeEntityPosition(ped, false)
    -- Same event and data as spawnmanager, which other resources listen for
    TriggerEvent('playerSpawned', { x = x, y = y, z = z, heading = heading, model = GetEntityModel(ped) })
end

RegisterNetEvent(EVENT .. 'client:selector', function(data)
    view = data
    if selectorOpen then
        sendView()
        return
    end
    transition(function()
        if not selectorOpen then
            enterSelector()
        end
    end)
end)

RegisterNetEvent(EVENT .. 'client:error', function(message)
    SendNUIMessage({ action = 'error', message = message })
end)

local pendingCharacter = nil

RegisterNetEvent(EVENT .. 'client:spawn', function(data)
    transition(function()
        closeSelector()
        fadeOut()
        removeCamera()
        applyModel(data.character.gender)
        local coords = data.coords
        placePed(coords.x + 0.0, coords.y + 0.0, coords.z + 0.0, coords.heading + 0.0)
        SetPedArmour(PlayerPedId(), 0)

        pendingCharacter = data.character
        if data.notice then
            notify(data.notice)
        end
        TriggerServerEvent(EVENT .. 'server:spawned', data.revision)
    end)
end)

RegisterNetEvent(EVENT .. 'client:loaded', function()
    playing = true
    DisplayRadar(true) -- before the HUD, which decides for itself when to show the map
    setHudVisible(true)
    DoScreenFadeIn(500)
    TriggerEvent(EVENT .. 'client:characterLoaded', pendingCharacter)
end)

-- The page only passes choices on. The server checks all of them.
local function forward(name, send)
    RegisterNUICallback(name, function(data, cb)
        cb('ok')
        if selectorOpen and view and type(data) == 'table' then
            send(data)
        end
    end)
end

RegisterNUICallback('ready', function(_, cb)
    cb('ok')
    nuiReady = true
    sendView()
end)

forward('create', function(data)
    TriggerServerEvent(EVENT .. 'server:create', view.revision, {
        firstName = data.firstName,
        lastName = data.lastName,
        dateOfBirth = data.dateOfBirth,
        gender = data.gender,
    })
end)

forward('select', function(data)
    TriggerServerEvent(EVENT .. 'server:select', view.revision, data.characterId, data.spawnId)
end)

forward('delete', function(data)
    TriggerServerEvent(EVENT .. 'server:delete', view.revision, data.characterId)
end)

forward('refresh', function()
    TriggerServerEvent(EVENT .. 'server:refresh')
end)

Aop.onChange(function(aop)
    if selectorOpen then
        SendNUIMessage({ action = 'aop', aop = aop })
    end
end)

CreateThread(function()
    setAutoSpawn(false)
    while not NetworkIsSessionStarted() do
        Wait(100)
    end
    TriggerServerEvent(EVENT .. 'server:ready')
end)

local function nearestRespawn(coords)
    local best, bestDistance
    for _, point in ipairs(Config.Respawn.points) do
        local distance = #(coords - point.xyz)
        if not bestDistance or distance < bestDistance then
            best, bestDistance = point, distance
        end
    end
    return best
end

if Config.Respawn.enabled then
    CreateThread(function()
        local diedAt
        while true do
            Wait(500)
            local ped = PlayerPedId()
            if not playing or not IsEntityDead(ped) then
                diedAt = nil
            elseif not diedAt then
                diedAt = GetGameTimer()
            elseif GetGameTimer() - diedAt >= Config.Respawn.delaySeconds * 1000 then
                diedAt = nil
                transition(function()
                    local point = nearestRespawn(GetEntityCoords(PlayerPedId()))
                    if playing and point then
                        fadeOut()
                        placePed(point.x, point.y, point.z, point.w)
                        DoScreenFadeIn(500)
                    end
                end)
            end
        end
    end)
end

AddEventHandler('onClientResourceStart', function(resource)
    if resource == 'spawnmanager' then
        setAutoSpawn(false)
    end
end)

AddEventHandler('onClientResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then
        return
    end
    if selectorOpen or moving then
        removeCamera()
        SetNuiFocus(false, false)
        local ped = PlayerPedId()
        SetEntityCollision(ped, true, true)
        SetEntityVisible(ped, true, false)
        SetEntityInvincible(ped, false)
        FreezeEntityPosition(ped, false)
        DisplayRadar(true)
        setHudVisible(true)
        DoScreenFadeIn(0)
    end
end)
