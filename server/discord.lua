-- To use another source for paid slots, replace the body of Discord.lookup.
Discord = {}

local MESSAGES = {
    no_discord = 'Link Discord to FiveM, then reconnect to use paid slots',
    not_member = 'Join our Discord server to use paid slots',
}
local FAILED = 'Paid slots could not be checked. Try again later'

local function countSlots(roles)
    local settings = ServerConfig.Discord
    local total, seen = 0, {}
    for _, role in ipairs(roles) do
        local extra = not seen[role] and settings.roles[role]
        seen[role] = true
        if extra then
            total = settings.combine == 'sum' and total + extra or math.max(total, extra)
        end
    end
    return total
end

function Discord.enabled()
    return ServerConfig.Discord.enabled and next(ServerConfig.Discord.roles) ~= nil
end

-- Anything but a clear answer from Discord counts as 0.
function Discord.lookup(src, fresh)
    local settings = ServerConfig.Discord
    if not Discord.enabled() then
        return 0
    end
    if GetResourceState(settings.resource) ~= 'started' then
        Util.log('warn', '%s is not running: no paid slots', settings.resource)
        return 0, FAILED
    end

    local ok, result = Util.timed(settings.timeoutSeconds * 1000, function()
        local discord = exports[settings.resource]
        local identifier = fresh and GetPlayerIdentifierByType(src, 'discord')
        if identifier then
            discord:ClearCache((identifier:gsub('^discord:', '')))
        end
        return discord:GetDiscordRolesResult(src, settings.guild)
    end)

    if ok and type(result) == 'table' and result.ok == true and type(result.roles) == 'table' then
        return countSlots(result.roles)
    end

    local reason = ok and type(result) == 'table' and result.reason or result
    if MESSAGES[reason] then
        return 0, MESSAGES[reason]
    end
    Util.log('warn', 'Discord roles of %s could not be checked (%s): no paid slots', Util.playerLabel(src), tostring(reason))
    return 0, FAILED
end
