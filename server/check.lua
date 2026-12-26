local MAX_NAME_COLUMN = 50

local function isNumber(value, min, max)
    return type(value) == 'number' and value == value and value >= min and value <= max
end

local function isCoords(value)
    local kind = type(value)
    return (kind == 'vector4' or kind == 'table') and isNumber(value.w, -360, 360) and Validate.inBounds(value)
end

function CheckConfig()
    local errors = {}

    local function expect(ok, message)
        if not ok then
            errors[#errors + 1] = message
        end
    end

    local cfg = ServerConfig
    local names, age, slots, discord = cfg.Names, cfg.Age, cfg.Slots, cfg.Discord
    local switch, last = cfg.Switch, cfg.LastLocation

    expect(
        Util.isInteger(names.minLength, 1, MAX_NAME_COLUMN)
            and Util.isInteger(names.maxLength, names.minLength, MAX_NAME_COLUMN),
        'Names: minLength and maxLength must be whole numbers from 1 to 50, smallest first'
    )
    expect(
        Util.isInteger(age.min, 0, 150) and Util.isInteger(age.max, age.min, 150),
        'Age: min and max must be whole numbers from 0 to 150, smallest first'
    )
    expect(
        Util.isInteger(slots.base, 1, 100) and Util.isInteger(slots.max, slots.base, 100),
        'Slots: base must be at least 1, and max between base and 100'
    )
    expect(type(slots.lockOverLimit) == 'boolean', 'Slots.lockOverLimit must be true or false')

    expect(
        type(cfg.Delete.enabled) == 'boolean' and Util.isInteger(cfg.Delete.maxPerDay, 1, 1000),
        'Delete: enabled must be true or false, and maxPerDay a whole number from 1 to 1000'
    )

    expect(type(cfg.NameFilter.enabled) == 'boolean', 'NameFilter.enabled must be true or false')
    for _, list in ipairs({ 'anywhere', 'words', 'fullNames' }) do
        for i, entry in ipairs(cfg.NameFilter[list]) do
            -- An entry without letters would block every name
            expect(
                type(entry) == 'string' and entry:find('%a%A*%a') ~= nil,
                ('NameFilter.%s[%d] needs at least two letters from A to Z'):format(list, i)
            )
        end
    end
    expect(
        type(cfg.StaffLog.username) == 'string' and type(cfg.StaffLog.events) == 'table',
        'StaffLog needs a username and events'
    )

    if discord.enabled then
        expect(discord.combine == 'highest' or discord.combine == 'sum', "Discord.combine must be 'highest' or 'sum'")
        expect(isNumber(discord.timeoutSeconds, 1, 120), 'Discord.timeoutSeconds must be from 1 to 120')
        expect(discord.guild == nil or type(discord.guild) == 'string', 'Discord.guild must be nil or a string')
        for role, extra in pairs(discord.roles) do
            expect(
                type(role) == 'string' and role:match('^%d+$') and #role >= 15 and #role <= 21,
                ('Discord.roles: %s is not a role ID; use the numeric ID in quotes'):format(tostring(role))
            )
            expect(
                Util.isInteger(extra, 1, 100),
                ('Discord.roles: the slots for %s must be a whole number from 1 to 100'):format(tostring(role))
            )
        end
    end

    local commands = {}
    for _, key in ipairs({ 'switch', 'refresh', 'adminRefresh', 'changeId', 'find', 'restore', 'delete' }) do
        local name = cfg.Commands[key]
        local valid = type(name) == 'string' and name:match('^[%w_]+$') ~= nil
        expect(valid, ('Commands.%s must be letters, digits or _'):format(key))
        if valid then
            expect(not commands[name:lower()], ('Commands: %s is used twice'):format(name))
            commands[name:lower()] = true
        end
    end

    expect(isNumber(cfg.RefreshCooldownSeconds, 5, 86400), 'RefreshCooldownSeconds must be at least 5')
    expect(isNumber(switch.cooldownSeconds, 0, 86400), 'Switch.cooldownSeconds must be 0 or more')
    expect(isNumber(switch.combatSeconds, 0, 86400), 'Switch.combatSeconds must be 0 or more')
    expect(
        switch.blockAboveSpeed == false or isNumber(switch.blockAboveSpeed, 0, 1000),
        'Switch.blockAboveSpeed must be a number or false'
    )
    expect(switch.canSwitch == nil or type(switch.canSwitch) == 'function', 'Switch.canSwitch must be a function')

    local boundsOk = true
    for _, axis in ipairs({ 'X', 'Y', 'Z' }) do
        local min, max = last.bounds['min' .. axis], last.bounds['max' .. axis]
        boundsOk = boundsOk and isNumber(min, -20000, 20000) and isNumber(max, -20000, 20000) and min < max
    end
    expect(boundsOk, 'LastLocation.bounds needs minX, maxX, minY, maxY, minZ and maxZ')
    expect(isNumber(last.saveSeconds, 10, 3600), 'LastLocation.saveSeconds must be from 10 to 3600')

    expect(#cfg.Spawns > 0, 'Spawns needs at least one spawn point')
    local spawnIds = {}
    for i, spawn in ipairs(cfg.Spawns) do
        local id = spawn.id
        local validId = type(id) == 'string' and #id <= 32 and id:match('^[%w_]+$') ~= nil and id ~= 'last'
        expect(validId, ("Spawns[%d].id must be letters, digits or _, and not 'last'"):format(i))
        if validId then
            expect(not spawnIds[id], ('Spawns: %s is used twice'):format(id))
            spawnIds[id] = true
        end
        expect(type(spawn.label) == 'string' and spawn.label ~= '', ('Spawns[%d].label is missing'):format(i))
        expect(boundsOk and isCoords(spawn.coords), ('Spawns[%d].coords must be a vec4 within the bounds'):format(i))
    end

    expect(#Config.Genders > 0, 'Genders needs at least one entry')
    for i, gender in ipairs(Config.Genders) do
        expect(
            type(gender.value) == 'string' and #gender.value <= 16 and gender.value:match('^[a-z0-9_]+$'),
            ('Genders[%d].value must be lowercase letters, digits or _, up to 16'):format(i)
        )
        expect(
            type(gender.label) == 'string' and type(gender.model) == 'string',
            ('Genders[%d] needs a label and a model'):format(i)
        )
    end

    expect(Util.isInteger(cfg.WorldBucket, 0, 1000000), 'WorldBucket must be 0 or more')
    expect(
        Util.isInteger(cfg.SelectorBucketBase, 1, 1000000) and cfg.SelectorBucketBase > cfg.WorldBucket,
        'SelectorBucketBase must be above WorldBucket'
    )

    return errors
end
