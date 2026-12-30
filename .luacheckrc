-- Settings for luacheck, run by .github/workflows/lint.yml
-- "accessing undefined variable" on a FiveM native means a typo, a native from the wrong side (client or server),
-- or one that is new here: then add it to the right list below.

std = 'lua54'
max_line_length = 130

-- Both sides
read_globals = {
    'AddEventHandler', 'Citizen', 'CreateThread', 'GetCurrentResourceName', 'GetEntityCoords', 'GetGameTimer',
    'GetResourceState', 'RegisterNetEvent', 'SetTimeout', 'TriggerEvent', 'Wait', 'exports', 'joaat', 'json',
    'promise', 'source', 'vec3', 'vec4',
    'Config', 'Notification',
}

files['config.lua'] = { globals = { 'Config' } }
files['shared/notify.lua'] = { globals = { 'Notification' } }

files['client'] = {
    globals = { 'Aop' },
    read_globals = {
        'ClearPedBloodDamage', 'ClearPedTasksImmediately', 'ClearPlayerWantedLevel', 'CreateCamWithParams',
        'DestroyCam', 'DisplayRadar', 'DoScreenFadeIn', 'DoScreenFadeOut', 'FreezeEntityPosition',
        'GetEntityMaxHealth', 'GetEntityModel', 'GetGroundZFor_3dCoord', 'GetWaterHeight',
        'HasCollisionLoadedAroundEntity', 'HasModelLoaded', 'IsEntityDead', 'IsModelInCdimage', 'IsModelValid',
        'IsNuiFocused', 'IsScreenFadedOut', 'NetworkIsSessionStarted', 'NetworkResurrectLocalPlayer', 'PlayerId',
        'PlayerPedId', 'PointCamAtCoord', 'RegisterNUICallback', 'RemoveAllPedWeapons', 'RenderScriptCams',
        'RequestCollisionAtCoord', 'RequestModel', 'SendNUIMessage', 'SetCamActive', 'SetEntityCollision',
        'SetEntityCoordsNoOffset', 'SetEntityHeading', 'SetEntityHealth', 'SetEntityInvincible', 'SetEntityVisible',
        'SetGameplayCamRelativeHeading', 'SetModelAsNoLongerNeeded', 'SetNuiFocus', 'SetPedArmour',
        'SetPedDefaultComponentVariation', 'SetPlayerModel', 'ShutdownLoadingScreen', 'ShutdownLoadingScreenNui',
        'TriggerServerEvent',
    },
}

files['server'] = {
    globals = { 'BlockedNames', 'CheckConfig', 'Db', 'Discord', 'ServerConfig', 'StaffLog', 'Util', 'Validate' },
    read_globals = {
        'DoesEntityExist', 'DropPlayer', 'GetConvar', 'GetEntityHeading', 'GetEntityHealth', 'GetEntityType',
        'GetPlayerIdentifierByType', 'GetPlayerName', 'GetPlayerPed', 'GetPlayerRoutingBucket', 'GetVehiclePedIsIn',
        'LoadResourceFile', 'MySQL', 'NetworkGetEntityFromNetworkId', 'NetworkGetEntityOwner',
        'PerformHttpRequest', 'RegisterCommand',
        'SetPlayerRoutingBucket', 'SetRoutingBucketEntityLockdownMode',
        'SetRoutingBucketPopulationEnabled', 'TriggerClientEvent',
    },
}

files['fxmanifest.lua'] = {
    read_globals = {
        'author', 'client_scripts', 'dependencies', 'description', 'files', 'fx_version', 'game', 'lua54', 'name',
        'server_scripts', 'shared_scripts', 'ui_page', 'version',
    },
}
