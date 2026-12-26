-- The URL is a secret: it is only read from the convar and never logged.

local SEND_INTERVAL_MS = 3000
local MAX_BACKLOG = 200
local MAX_MESSAGE = 1900 -- Discord allows 2000 characters
local MAX_TRIES = 3

local backlog = {}
local running = false
local url = GetConvar('shepherd_characters_log_webhook', '')

if url ~= '' and not url:match('^https://discord%.com/api/webhooks/%d+/[%w_%-]+$')
    and not url:match('^https://discordapp%.com/api/webhooks/%d+/[%w_%-]+$') then
    url = ''
    Util.log('error', 'shepherd_characters_log_webhook is not a Discord webhook URL: nothing is posted to Discord')
end

local function escape(text)
    return (tostring(text):gsub('%c', ' '):gsub('([\\`*_~|>#%[%]()@<])', '\\%1'))
end

local function post(content)
    local ok, result = Util.timed(15000, function()
        local pending = promise.new()
        -- allowed_mentions: a player called @everyone pings nobody
        local body = ('{"username":%s,"content":%s,"allowed_mentions":{"parse":[]}}'):format(
            json.encode(ServerConfig.StaffLog.username),
            json.encode(content)
        )
        PerformHttpRequest(url, function(status, _, headers)
            local wait = 0
            for name, value in pairs(type(headers) == 'table' and headers or {}) do
                if tostring(name):lower() == 'retry-after' then
                    wait = tonumber(value) or 0
                end
            end
            pending:resolve({ status = tonumber(status) or 0, wait = wait })
        end, 'POST', body, { ['Content-Type'] = 'application/json' })
        return Citizen.Await(pending)
    end)
    if not ok then
        return 0, 0
    end
    return result.status, math.min(result.wait, 60)
end

local function send()
    while #backlog > 0 do
        local lines, size = {}, 0
        while backlog[1] and size + #backlog[1] + 1 <= MAX_MESSAGE do
            size = size + #backlog[1] + 1
            lines[#lines + 1] = table.remove(backlog, 1)
        end

        for try = 1, MAX_TRIES do
            local status, wait = post(table.concat(lines, '\n'))
            if status >= 200 and status < 300 then
                break
            end
            local retry = status == 429 or status == 0 or status >= 500
            if not retry or try == MAX_TRIES then
                Util.log('warn', 'the staff log could not be posted to Discord (HTTP %d)', status)
                break
            end
            Wait(math.ceil(math.max(wait, 2 * try) * 1000))
        end
        Wait(SEND_INTERVAL_MS)
    end
    running = false
end

function StaffLog(kind, src, message, ...)
    if url == '' or not ServerConfig.StaffLog.events[kind] then
        return
    end
    local text = escape(message:format(...))
    if src and src ~= 0 then
        local discord = GetPlayerIdentifierByType(src, 'discord')
        local id = discord and discord:match('^discord:(%d+)$')
        text = ('%s%s: %s'):format(escape(Util.playerLabel(src)), id and (' <@%s>'):format(id) or '', text)
    end
    if #backlog >= MAX_BACKLOG then
        table.remove(backlog, 1)
    end
    backlog[#backlog + 1] = text:sub(1, 900)
    if not running then
        running = true
        CreateThread(function()
            Wait(500)
            local ok, err = pcall(send)
            if not ok then
                running = false
                Util.log('error', 'staff log failed: %s', tostring(err))
            end
        end)
    end
end
