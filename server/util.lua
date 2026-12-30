Util = {}

local LEVELS = { info = '^2', warn = '^3', error = '^1' }

function Util.log(level, message, ...)
    if select('#', ...) > 0 then
        message = message:format(...)
    end
    print(('%s[%s]^7 %s'):format(LEVELS[level], level, message))
end

function Util.debug(message, ...)
    if ServerConfig.Debug then
        Util.log('info', message, ...)
    end
end

-- Strips colour codes and control characters.
function Util.playerLabel(src)
    local name = tostring(GetPlayerName(src) or '?'):gsub('%^%d', ''):gsub('%c', ' ')
    return ('%s (#%s)'):format(name:sub(1, 64), src)
end

function Util.isInteger(value, min, max)
    return math.type(value) == 'integer' and value >= min and value <= max
end

-- Returns ok, result or error.
function Util.timed(ms, fn)
    local pending, settled = promise.new(), false

    local function settle(ok, value)
        if not settled then
            settled = true
            pending:resolve({ ok = ok, value = value })
        end
    end

    CreateThread(function()
        settle(pcall(fn))
    end)
    SetTimeout(ms, function()
        settle(false, 'timed out')
    end)

    local result = Citizen.Await(pending)
    return result.ok, result.value
end
