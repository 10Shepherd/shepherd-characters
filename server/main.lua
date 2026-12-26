local EVENT = 'shepherd_characters:'
local MAX_ID = 2147483647
local SPAWN_TIMEOUT_MS = 90000
local RETRY_MS = 10000
local SAMPLE_MS = 5000
local SETTLE_MS = 10000 -- after spawning, while the server may still see the ped at the selector
local EVENT_BUDGET, EVENT_WINDOW_MS = 20, 10000
local ACTION_COOLDOWN_MS = 1000
local REPORT_INTERVAL_MS = 300000

-- src -> session. One per connected player that has reported ready.
--   state: waiting   (characters not loaded, retried by the sweeper)
--          selecting (in the selector)
--          spawning  (character chosen, client is loading in)
--          playing
--   busy: a create, select, delete or switch is running; no other may start
--   revision: changes whenever older requests stop making sense; requests carry the one they were made for
local sessions = {}
local activeByUid = {} -- character uid -> session, so a character is never in play twice
local budgets = {}
local reported = {} -- src -> what -> when it was last posted
local stopping = false

local function alive(session)
    return not stopping and sessions[session.src] == session
end

local function tell(src, message)
    if src == 0 then
        print(message)
    else
        TriggerClientEvent('ox_lib:notify', src, Notification('Characters', message))
    end
end

-- For what a normal client never does. The console has every time; Discord gets one post per kind every few minutes.
local function reportSuspicious(src, what, message, ...)
    local now = GetGameTimer()
    local times = reported[src] or {}
    reported[src] = times
    if not times[what] or now - times[what] >= REPORT_INTERVAL_MS then
        times[what] = now
        StaffLog('suspicious', src, 'SUSPICIOUS: ' .. message, ...)
    end
end

local function cooldown(session, name, ms)
    local now = GetGameTimer()
    local readyAt = session.cooldowns[name]
    if readyAt and readyAt > now then
        return math.ceil((readyAt - now) / 1000)
    end
    session.cooldowns[name] = now + ms
end

-- Runs fn while holding the session. Returns false if something else holds it.
local function withLock(session, fn)
    if session.busy then
        return false
    end
    session.busy = true
    local ok, err = pcall(fn)
    session.busy = false
    if not ok then
        Util.log('error', 'internal error for %s: %s', Util.playerLabel(session.src), tostring(err))
    end
    return true
end

local function describe(character)
    return ('character %d "%s %s" (uid %d)'):format(
        character.characterId,
        character.firstName,
        character.lastName,
        character.uid
    )
end

local function publicCharacter(character)
    return {
        uid = character.uid,
        characterId = character.characterId,
        firstName = character.firstName,
        lastName = character.lastName,
        dateOfBirth = character.dateOfBirth,
        gender = character.gender,
    }
end

local function slotTotal(session)
    return math.min(ServerConfig.Slots.base + session.paid, ServerConfig.Slots.max)
end

-- characters are ordered oldest first
local function isLocked(session, index)
    return ServerConfig.Slots.lockOverLimit and index > slotTotal(session)
end

local function sendSelector(session, notice)
    local characters = {}
    for i, character in ipairs(session.characters) do
        characters[i] = {
            characterId = character.characterId,
            firstName = character.firstName,
            lastName = character.lastName,
            dateOfBirth = character.dateOfBirth,
            gender = character.gender,
            hasLast = ServerConfig.LastLocation.enabled and character.last ~= nil
                and Validate.inBounds(character.last),
            locked = isLocked(session, i),
        }
    end

    local spawns = {}
    for i, spawn in ipairs(ServerConfig.Spawns) do
        spawns[i] = { id = spawn.id, label = spawn.label }
    end

    TriggerClientEvent(EVENT .. 'client:selector', session.src, {
        revision = session.revision,
        available = session.state == 'selecting',
        notice = notice,
        characters = characters,
        spawns = spawns,
        slots = {
            used = #session.characters,
            total = slotTotal(session),
            paid = slotTotal(session) - ServerConfig.Slots.base,
            checking = session.refreshing == true,
            message = session.slotMessage,
            canRefresh = Discord.enabled(),
        },
        canDelete = ServerConfig.Delete.enabled,
        rules = { names = ServerConfig.Names, age = ServerConfig.Age },
    })
end

local function fail(session, message)
    TriggerClientEvent(EVENT .. 'client:error', session.src, message)
end

local function openSelector(session, notice)
    session.state = 'waiting'
    session.retryAt = GetGameTimer() + RETRY_MS
    session.revision = session.revision + 1
    session.characters = {}
    SetPlayerRoutingBucket(session.src, session.bucket)

    local characters = Db.ready and Db.list(session.license)
    if not alive(session) then
        return
    end
    if characters then
        session.characters = characters
        session.state = 'selecting'
    end
    sendSelector(session, notice)
end

local function refreshSlots(session, fresh)
    if session.refreshing then
        return false
    end
    session.refreshing = true
    local ok, paid, message = pcall(Discord.lookup, session.src, fresh)
    session.refreshing = false
    if not alive(session) then
        return true
    end
    if not ok then
        Util.log('error', 'slot check failed: %s', tostring(paid))
        paid, message = 0, 'Paid slots could not be checked. Try again later'
    end

    if paid ~= session.paid then
        Util.log('info', '%s now has %d paid slot(s), was %d', Util.playerLabel(session.src), paid, session.paid)
    end
    session.paid = paid
    session.slotMessage = message
    if session.state == 'selecting' then
        sendSelector(session)
    end
    return true
end

local function slotSummary(session)
    local text = ('%d of %d character slots used'):format(#session.characters, slotTotal(session))
    return session.slotMessage and ('%s. %s'):format(text, session.slotMessage) or text
end

local function playerRefresh(session)
    if not Discord.enabled() then
        return false, 'Paid slots are not set up on this server'
    end
    if session.refreshing then
        return false, 'Your slots are already being checked'
    end
    local left = cooldown(session, 'refresh', ServerConfig.RefreshCooldownSeconds * 1000)
    if left then
        return false, ('You can check again in %d seconds'):format(left)
    end
    refreshSlots(session, true)
    return true, slotSummary(session)
end

local function isDead(ped)
    return GetEntityHealth(ped) <= 100 -- player peds die at 100, not 0
end

local function inCombat(session)
    return session.combatAt ~= nil
        and GetGameTimer() - session.combatAt < ServerConfig.Switch.combatSeconds * 1000
end

local function markUnsaved(session, exact)
    local saved, location = session.saved, session.location
    if not saved then
        session.unsaved = true
        return
    end
    local dx, dy, dz = location.x - saved.x, location.y - saved.y, location.z - saved.z
    session.unsaved = math.sqrt(dx * dx + dy * dy + dz * dz) > (exact and 0.05 or 1.0)
        or (exact and math.abs(location.heading - saved.heading) > 1.0)
end

-- Reads the position from the server's own copy of the ped. Nothing is ever taken from a client event.
local function sampleLocation(session, exact)
    if session.state ~= 'playing' or not ServerConfig.LastLocation.enabled then
        return
    end
    if GetGameTimer() < session.settledAt or GetPlayerRoutingBucket(session.src) ~= ServerConfig.WorldBucket then
        return
    end
    local ped = GetPlayerPed(session.src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then
        return
    end
    local coords = GetEntityCoords(ped)
    if Validate.inBounds(coords) then
        session.location = { x = coords.x, y = coords.y, z = coords.z, heading = GetEntityHeading(ped) }
        markUnsaved(session, exact)
    end
end

local function saveLocation(session, wait)
    if not session.active or not session.location or not session.unsaved then
        return true
    end
    local location = session.location
    session.unsaved = false
    if Db.saveLocation(session.active.uid, location, wait) then
        session.saved = location
        return true
    end
    session.unsaved = true
    return false
end

-- Ends the current character without yielding. Save its location first.
local function unload(session, reason)
    local character = session.active
    if not character then
        return
    end
    local wasPlaying = session.state == 'playing'
    activeByUid[character.uid] = nil
    session.active = nil
    session.location = nil
    session.saved = nil
    session.unsaved = false
    session.state = 'waiting'
    if wasPlaying then
        TriggerEvent(EVENT .. 'characterUnloaded', session.src, publicCharacter(character), reason)
    end
end

-- Unique, not secret: tells the new row apart from every other one
local function newKey(src)
    return ('%08x%08x%08x%08x'):format(os.time(), GetGameTimer() & 0xFFFFFFFF, src, math.random(0, 0xFFFFFFFF))
end

local function create(session, data)
    local input, message = Validate.character(data)
    if not input then
        return fail(session, message)
    end
    local blocked = Validate.blockedName(input.firstName, input.lastName)
    if blocked then
        Util.log('info', '%s tried the blocked name "%s %s"', Util.playerLabel(session.src), input.firstName, input.lastName)
        StaffLog('nameRefused', session.src, 'tried the name "%s %s", blocked by "%s"', input.firstName, input.lastName, blocked)
        return fail(session, 'That name is not allowed on this server')
    end

    local used = #session.characters
    if used >= slotTotal(session) then
        return fail(session, 'All your character slots are in use')
    end
    -- This one takes a paid slot, so the role has to be there right now
    if used >= ServerConfig.Slots.base then
        refreshSlots(session, false)
        if not alive(session) then
            return
        end
    end
    local total = slotTotal(session)
    if used >= total then
        return fail(session, 'All your character slots are in use')
    end

    local character = Db.create(session.license, newKey(session.src), input, total)
    if not alive(session) then
        return
    end
    if character == nil then
        return openSelector(session, 'The character could not be saved. Check the list before trying again')
    elseif character == false then
        return openSelector(session, 'All your character slots are in use')
    end

    Util.log('info', '%s created %s', Util.playerLabel(session.src), describe(character))
    StaffLog('created', session.src, 'created %s', describe(character))
    openSelector(session)
end

local function delete(session, characterId)
    if not ServerConfig.Delete.enabled then
        return fail(session, 'Characters cannot be deleted on this server')
    end
    if not Util.isInteger(characterId, 1, MAX_ID) then
        return fail(session, 'That choice is not valid')
    end

    local character = Db.getOwned(session.license, characterId)
    local recent = character and Db.recentDeletes(session.license)
    if not alive(session) then
        return
    end
    if character == false then
        Util.log('warn', '%s tried to delete character %d, which is not theirs', Util.playerLabel(session.src), characterId)
        reportSuspicious(session.src, 'delete', 'tried to delete character %d, which is not theirs', characterId)
        return openSelector(session, 'That character is not available')
    elseif not character or not recent then
        return fail(session, 'The character could not be deleted. Try again')
    end
    if recent >= ServerConfig.Delete.maxPerDay then
        return fail(session, ('You can delete %d characters per day. Try again later'):format(ServerConfig.Delete.maxPerDay))
    end
    if activeByUid[character.uid] then
        return fail(session, 'That character is already being played')
    end

    activeByUid[character.uid] = session -- nobody can start playing it meanwhile
    local deleted = Db.delete(character.uid, 'player')
    activeByUid[character.uid] = nil
    if deleted then
        Util.log('info', '%s deleted %s', Util.playerLabel(session.src), describe(character))
        StaffLog('deleted', session.src, 'deleted %s', describe(character))
        TriggerEvent(EVENT .. 'characterDeleted', session.src, publicCharacter(character))
    end
    if alive(session) then
        openSelector(session, not deleted and 'The character could not be deleted. Check the list before trying again' or nil)
    end
end

local function findSpawn(id)
    for _, spawn in ipairs(ServerConfig.Spawns) do
        if spawn.id == id then
            return spawn
        end
    end
end

local function select(session, characterId, spawnId)
    if not Util.isInteger(characterId, 1, MAX_ID) or type(spawnId) ~= 'string' or #spawnId > 32 then
        return fail(session, 'That choice is not valid')
    end
    local spawn = spawnId ~= 'last' and findSpawn(spawnId)
    if not spawn and (spawnId ~= 'last' or not ServerConfig.LastLocation.enabled) then
        return fail(session, 'That spawn point is not available')
    end

    -- The query only finds characters that belong to this license
    local character = Db.getOwned(session.license, characterId)
    if not alive(session) then
        return
    end
    if character == nil then
        return fail(session, 'The character could not be loaded. Try again')
    elseif character == false then
        Util.log('warn', '%s asked for character %d, which is not theirs', Util.playerLabel(session.src), characterId)
        reportSuspicious(session.src, 'select', 'tried to play character %d, which is not theirs', characterId)
        return openSelector(session, 'That character is not available')
    end
    for i, own in ipairs(session.characters) do
        if own.uid == character.uid and isLocked(session, i) then
            return fail(session, 'That character needs a paid slot')
        end
    end
    if activeByUid[character.uid] then
        return fail(session, 'That character is already being played')
    end

    local coords, notice
    local canResume = ServerConfig.LastLocation.enabled and character.last and Validate.inBounds(character.last)
    local resumed = not spawn and canResume or false
    if spawn then
        coords = { x = spawn.coords.x, y = spawn.coords.y, z = spawn.coords.z, heading = spawn.coords.w }
    elseif resumed then
        local heading = tonumber(character.last.heading)
        coords = {
            x = character.last.x,
            y = character.last.y,
            z = character.last.z,
            heading = heading and heading >= -360 and heading <= 360 and heading or 0.0,
        }
    else
        local default = ServerConfig.Spawns[1]
        coords = { x = default.coords.x, y = default.coords.y, z = default.coords.z, heading = default.coords.w }
        notice = ('No usable last location, so you start at %s'):format(default.label)
        if character.last then
            Util.log('warn', '%s has an invalid last location, using %s', describe(character), default.id)
        end
    end

    -- No yields from here on
    activeByUid[character.uid] = session
    session.active = character
    session.state = 'spawning'
    session.revision = session.revision + 1
    session.spawnDeadline = GetGameTimer() + SPAWN_TIMEOUT_MS
    session.location = coords
    session.unsaved = false
    TriggerClientEvent(EVENT .. 'client:spawn', session.src, {
        revision = session.revision,
        character = publicCharacter(character),
        coords = coords,
        resumed = resumed,
        notice = notice,
    })
end

local function finishSpawn(session)
    session.state = 'playing'
    session.settledAt = GetGameTimer() + SETTLE_MS
    session.unsaved = true
    SetPlayerRoutingBucket(session.src, ServerConfig.WorldBucket)
    Util.log('info', '%s is playing %s', Util.playerLabel(session.src), describe(session.active))
    StaffLog('played', session.src, 'is playing %s', describe(session.active))
    TriggerEvent(EVENT .. 'characterLoaded', session.src, publicCharacter(session.active))
    TriggerClientEvent(EVENT .. 'client:loaded', session.src)
    Db.markPlayed(session.active.uid)
end

local function switchBlocker(session)
    local rules = ServerConfig.Switch
    local ped = GetPlayerPed(session.src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then
        return "You can't switch right now"
    end
    if rules.blockWhenDead and isDead(ped) then
        return "You can't switch while you're dead"
    end
    if rules.blockInVehicle and GetVehiclePedIsIn(ped, false) ~= 0 then
        return 'Get out of the vehicle first'
    end
    if rules.blockAboveSpeed then
        -- Measured from two positions: the server has no reliable velocity for peds
        local before = GetEntityCoords(ped)
        Wait(500)
        if not alive(session) or not DoesEntityExist(ped) or #(GetEntityCoords(ped) - before) * 2 > rules.blockAboveSpeed then
            return 'Stand still first'
        end
    end
    if inCombat(session) then
        local combatLeft = rules.combatSeconds * 1000 - (GetGameTimer() - session.combatAt)
        return ('You were just in combat. Try again in %d seconds'):format(math.ceil(combatLeft / 1000))
    end
    if rules.canSwitch then
        local ok, allowed, reason = pcall(rules.canSwitch, session.src, publicCharacter(session.active))
        if not ok then
            Util.log('error', 'Switch.canSwitch failed: %s', tostring(allowed))
        end
        if not ok or allowed ~= true then
            return ok and type(reason) == 'string' and reason or "You can't switch right now"
        end
    end
end

local function switch(session)
    local blocker = switchBlocker(session)
    if not alive(session) or session.state ~= 'playing' then
        return
    end
    if blocker then
        return tell(session.src, blocker)
    end
    local left = cooldown(session, 'switch', ServerConfig.Switch.cooldownSeconds * 1000)
    if left then
        return tell(session.src, ('You can switch again in %d seconds'):format(left))
    end

    sampleLocation(session, true)
    local saved = saveLocation(session)
    if not alive(session) then
        return
    end
    if not saved then
        session.cooldowns.switch = nil
        return tell(session.src, 'Your location could not be saved, so you have not been switched. Try again')
    end

    Util.log('info', '%s left %s to switch', Util.playerLabel(session.src), describe(session.active))
    StaffLog('played', session.src, 'left %s to switch', describe(session.active))
    unload(session, 'switch')
    openSelector(session)
end

local function withinBudget(src)
    local now = GetGameTimer()
    local budget = budgets[src]
    if not budget or now >= budget.resetAt then
        budget = { count = 0, resetAt = now + EVENT_WINDOW_MS }
        budgets[src] = budget
    end
    budget.count = budget.count + 1
    if budget.count <= EVENT_BUDGET then
        return true
    end
    if not budget.warned then
        budget.warned = true
        Util.log('warn', '%s is sending too many events, ignoring them', Util.playerLabel(src))
        reportSuspicious(src, 'events', 'is sending too many events, they are being ignored')
    end
    return false
end

-- source is set by the server, so a client can only ever act as itself.
local function onClient(name, handler)
    RegisterNetEvent(EVENT .. 'server:' .. name, function(...)
        local src = tonumber(source)
        if stopping or not src or src <= 0 or not GetPlayerName(src) or not withinBudget(src) then
            return
        end
        handler(src, ...)
    end)
end

local function onRequest(name, state, handler)
    onClient(name, function(src, revision, ...)
        local session = sessions[src]
        if not session or session.state ~= state or revision ~= session.revision then
            return
        end
        handler(session, ...)
    end)
end

onClient('ready', function(src)
    if sessions[src] then
        return
    end
    local license = GetPlayerIdentifierByType(src, 'license')
    if not license or #license > 64 then
        Util.log('warn', '%s has no usable license identifier', Util.playerLabel(src))
        DropPlayer(src, 'Your Rockstar license could not be read. Restart FiveM and try again.')
        return
    end

    local session = {
        src = src,
        license = license,
        bucket = ServerConfig.SelectorBucketBase + src,
        state = 'waiting',
        revision = 0,
        characters = {},
        paid = 0,
        cooldowns = {},
        settledAt = 0,
    }
    sessions[src] = session
    SetRoutingBucketPopulationEnabled(session.bucket, false)

    -- Side by side, so a slow Discord never delays the characters
    CreateThread(function()
        if Discord.enabled() then
            refreshSlots(session, false)
        end
    end)
    withLock(session, function()
        openSelector(session)
    end)
end)

local function exclusive(session, fn, ...)
    local args = table.pack(...)
    if session.busy or cooldown(session, 'action', ACTION_COOLDOWN_MS) then
        return fail(session, 'One moment, then try again')
    end
    withLock(session, function()
        fn(session, table.unpack(args, 1, args.n))
    end)
end

onRequest('create', 'selecting', function(session, data)
    exclusive(session, create, data)
end)

onRequest('select', 'selecting', function(session, characterId, spawnId)
    exclusive(session, select, characterId, spawnId)
end)

onRequest('delete', 'selecting', function(session, characterId)
    exclusive(session, delete, characterId)
end)

onRequest('spawned', 'spawning', function(session)
    finishSpawn(session)
end)

onClient('refresh', function(src)
    local session = sessions[src]
    if not session or session.state ~= 'selecting' then
        return
    end
    local ok, message = playerRefresh(session)
    if not ok and alive(session) then
        fail(session, message)
    end
end)

RegisterCommand(ServerConfig.Commands.switch, function(src)
    if src == 0 then
        return tell(src, 'This command is for players')
    end
    local session = sessions[src]
    if not session or session.state ~= 'playing' then
        return tell(src, "You're not playing a character yet")
    end
    if not withLock(session, function()
        switch(session)
    end) then
        tell(src, 'A switch is already in progress')
    end
end, false)

RegisterCommand(ServerConfig.Commands.refresh, function(src)
    if src == 0 then
        return tell(src, ('This command is for players. Use %s'):format(ServerConfig.Commands.adminRefresh))
    end
    local session = sessions[src]
    if not session then
        return tell(src, 'Your characters are still loading')
    end
    local _, message = playerRefresh(session)
    tell(src, message)
end, false)

RegisterCommand(ServerConfig.Commands.adminRefresh, function(src, args)
    local targets = {}
    if args[1] == 'all' then
        for _, session in pairs(sessions) do
            targets[#targets + 1] = session
        end
    else
        targets[1] = sessions[tonumber(args[1])]
    end
    if not args[1] or #targets == 0 then
        return tell(src, ('Usage: %s <server ID | all>. The player must be online'):format(ServerConfig.Commands.adminRefresh))
    end
    Util.log('info', 'slot refresh of %s by %s', args[1], src == 0 and 'console' or Util.playerLabel(src))
    for i, session in ipairs(targets) do
        if i > 1 then
            Wait(500) -- spares Discord's rate limit
        end
        if alive(session) then
            local started = refreshSlots(session, true)
            if alive(session) then
                local label = Util.playerLabel(session.src)
                tell(src, started and ('%s: %s'):format(label, slotSummary(session)) or label .. ': already being checked')
            end
        end
    end
end, true)

local function parseId(value)
    if type(value) ~= 'string' or #value > 10 or not value:match('^%d+$') then
        return nil
    end
    local id = math.tointeger(tonumber(value))
    return id and id >= 1 and id <= MAX_ID and id or nil
end

local changingId = false

local function changeId(args)
    local function failed(reason, oldId, newId, who)
        Util.log(
            'error',
            'character ID change FAILED: old ID %s, new ID %s, %s: %s',
            tostring(oldId or args[1]):gsub('%c', ' '):sub(1, 20),
            tostring(newId or args[2]):gsub('%c', ' '):sub(1, 20),
            who or 'no character',
            reason
        )
    end

    local oldId, newId = parseId(args[1]), parseId(args[2])
    if #args ~= 2 or not oldId or not newId then
        return failed(('usage: %s <current ID> <new ID>, both from 1 to %d'):format(ServerConfig.Commands.changeId, MAX_ID))
    end
    if oldId == newId then
        return failed('both IDs are the same', oldId, newId)
    end
    if not Db.ready then
        return failed('the database is not ready', oldId, newId)
    end

    local character = Db.getById(oldId)
    if character == nil then
        return failed('the database did not answer', oldId, newId)
    elseif character == false then
        return failed('no character has the old ID', oldId, newId)
    end
    local who = describe(character)
    local taken = Db.getById(newId)
    if taken == nil then
        return failed('the database did not answer', oldId, newId, who)
    elseif taken then
        return failed('the new ID belongs to ' .. describe(taken), oldId, newId, who)
    end
    if not Db.changeId(character.uid, oldId, newId) then
        return failed('the database refused it and nothing should have changed; see the oxmysql error above', oldId, newId, who)
    end

    Util.log('info', 'character ID change OK: old ID %d, new ID %d, %s', oldId, newId, who)
    StaffLog('idChanged', nil, 'console changed ID %d to %d: %s', oldId, newId, who)
    local src
    for _, session in pairs(sessions) do
        if session.active and session.active.uid == character.uid then
            session.active.characterId = newId
            src = session.src
        end
        for _, listed in ipairs(session.characters) do
            if listed.uid == character.uid then
                listed.characterId = newId
                if session.state == 'selecting' then
                    sendSelector(session)
                end
            end
        end
    end
    TriggerEvent(EVENT .. 'characterIdChanged', character.uid, oldId, newId, src)
end

-- Restricted, and checked again here: an ace must never be enough for this one.
RegisterCommand(ServerConfig.Commands.changeId, function(src, args)
    if src ~= 0 then
        Util.log('warn', '%s tried the console-only command %s', Util.playerLabel(src), ServerConfig.Commands.changeId)
        reportSuspicious(src, 'command', 'tried the console-only command %s', ServerConfig.Commands.changeId)
        return
    end
    if changingId then
        return Util.log('error', 'another character ID change is still running')
    end
    changingId = true
    local ok, err = pcall(changeId, args)
    changingId = false
    if not ok then
        Util.log('error', 'character ID change failed: %s', tostring(err))
    end
end, true)

local function refreshOwner(license, notice)
    for _, session in pairs(sessions) do
        if session.license == license and session.state == 'selecting' then
            CreateThread(function()
                withLock(session, function()
                    if alive(session) and session.state == 'selecting' then
                        openSelector(session, notice)
                    end
                end)
            end)
        end
    end
end

local function staffLabel(src)
    return src == 0 and 'console' or Util.playerLabel(src)
end

local function staffTarget(src, args, command)
    local id = #args == 1 and parseId(args[1])
    if not id then
        tell(src, ('Usage: %s <character ID>'):format(command))
        return nil
    end
    local character
    if Db.ready then
        character = Db.getById(id)
    end
    if character == nil then
        tell(src, 'The database did not answer. The server console says why')
        return nil
    elseif character == false then
        tell(src, ('There is no character %d. Use the character ID, not the server ID: /%s <server ID> lists them'):format(
            id,
            ServerConfig.Commands.find
        ))
        return nil
    end
    return character
end

RegisterCommand(ServerConfig.Commands.find, function(src, args)
    local license
    local online = sessions[tonumber(args[1])]
    if online then
        license = online.license
    elseif args[1] and args[1]:match('^license:%x+$') then
        license = args[1]
    elseif args[1] and args[1]:match('^id:') then
        local character = staffTarget(src, { args[1]:sub(4) }, ServerConfig.Commands.find .. ' id:')
        if not character then
            return
        end
        license = character.license
    else
        return tell(src, ('Usage: %s <server ID | id:character ID | license:...>'):format(ServerConfig.Commands.find))
    end

    local characters = Db.ready and Db.list(license, true) or nil
    if not characters then
        return tell(src, 'The database did not answer')
    end
    -- The license identifies a player everywhere, so only the console shows it
    local lines = { ('%d character(s)%s'):format(#characters, src == 0 and ' of ' .. license or '') }
    for _, character in ipairs(characters) do
        local status = ''
        if character.deleted then
            status = (', deleted %s UTC by %s'):format(character.deleted, character.deletedBy or 'unknown')
        elseif activeByUid[character.uid] then
            status = (', in use by %s'):format(Util.playerLabel(activeByUid[character.uid].src))
        end
        lines[#lines + 1] = ('%d: %s %s, %s, %s%s'):format(
            character.characterId,
            character.firstName,
            character.lastName,
            character.dateOfBirth,
            character.gender,
            status
        )
    end
    tell(src, table.concat(lines, '\n'))
end, true)

RegisterCommand(ServerConfig.Commands.restore, function(src, args)
    local character = staffTarget(src, args, ServerConfig.Commands.restore)
    if not character then
        return
    end
    if not character.deleted then
        return tell(src, ('%s is not deleted'):format(describe(character)))
    end
    if not Db.restore(character.uid) then
        return tell(src, 'The character could not be restored. Try again')
    end
    Util.log('info', '%s restored %s', staffLabel(src), describe(character))
    StaffLog('restored', src, '%srestored %s', src == 0 and 'console ' or '', describe(character))
    if src ~= 0 then
        tell(src, ('Restored %s'):format(describe(character)))
    end
    refreshOwner(character.license, ('%s %s was restored by staff'):format(character.firstName, character.lastName))
end, true)

RegisterCommand(ServerConfig.Commands.delete, function(src, args)
    local character = staffTarget(src, args, ServerConfig.Commands.delete)
    if not character then
        return
    end
    if character.deleted then
        return tell(src, ('%s is already deleted'):format(describe(character)))
    end

    local notice = ('%s %s was deleted by staff'):format(character.firstName, character.lastName)
    local function remove()
        if not Db.delete(character.uid, staffLabel(src):sub(1, 40)) then
            tell(src, 'The character could not be deleted. Try again')
            return false
        end
        Util.log('info', '%s deleted %s', staffLabel(src), describe(character))
        StaffLog('deleted', src, '%sdeleted %s, as staff', src == 0 and 'console ' or '', describe(character))
        if src ~= 0 then
            tell(src, ('Deleted %s. Undo: /%s %d'):format(
                describe(character),
                ServerConfig.Commands.restore,
                character.characterId
            ))
        end
        return true
    end

    local owner = activeByUid[character.uid]
    if not owner then
        -- Reserved, so nobody starts playing it while it is being deleted
        activeByUid[character.uid] = { src = src }
        local removed = remove()
        activeByUid[character.uid] = nil
        if removed then
            TriggerEvent(EVENT .. 'characterDeleted', nil, publicCharacter(character))
            refreshOwner(character.license, notice)
        end
        return
    end

    if owner.state ~= 'playing' or not withLock(owner, function()
        if remove() and alive(owner) and owner.active and owner.active.uid == character.uid then
            local ownerSrc = owner.src
            unload(owner, 'deleted')
            TriggerEvent(EVENT .. 'characterDeleted', ownerSrc, publicCharacter(character))
            openSelector(owner, notice)
        end
    end) then
        tell(src, 'The player is just loading or switching. Try again in a moment')
    end
end, true)

-- Local event from shepherd-discord. The change is only a hint: the roles are read again through the export.
AddEventHandler('shepherd-discord:rolesChanged', function(src)
    local session = sessions[tonumber(src)]
    if session and Discord.enabled() then
        CreateThread(function()
            refreshSlots(session, false)
        end)
    end
end)

AddEventHandler('onResourceStart', function(resource)
    if resource ~= ServerConfig.Discord.resource or not Discord.enabled() then
        return
    end
    CreateThread(function()
        Wait(2000)
        for _, session in pairs(sessions) do
            CreateThread(function()
                refreshSlots(session, false)
            end)
        end
    end)
end)

AddEventHandler('weaponDamageEvent', function(sender, data)
    local now = GetGameTimer()
    local victims = {}
    for _, netId in ipairs(type(data.hitGlobalIds) == 'table' and data.hitGlobalIds or { data.hitGlobalId }) do
        local entity = netId ~= 0 and NetworkGetEntityFromNetworkId(netId) or 0
        if entity ~= 0 and DoesEntityExist(entity) and GetEntityType(entity) == 1 then
            victims[#victims + 1] = entity
        end
    end
    if #victims == 0 then
        return
    end
    local attacker = sessions[tonumber(sender)]
    if attacker then
        attacker.combatAt = now
    end
    for _, session in pairs(sessions) do
        local ped = GetPlayerPed(session.src)
        for _, victim in ipairs(victims) do
            if ped == victim then
                session.combatAt = now
            end
        end
    end
end)

AddEventHandler('playerDropped', function()
    local src = tonumber(source)
    budgets[src] = nil
    reported[src] = nil
    local session = sessions[src]
    if not session then
        return
    end
    sampleLocation(session, true)
    if session.state == 'playing' then
        local ped = GetPlayerPed(src)
        local dead = GetGameTimer() >= session.settledAt and ped ~= 0 and DoesEntityExist(ped) and isDead(ped)
        if dead or inCombat(session) then
            local how = dead and 'while dead' or 'during combat'
            Util.log('info', '%s left %s as %s', Util.playerLabel(src), how, describe(session.active))
            StaffLog('leftInCombat', src, 'left %s as %s', how, describe(session.active))
        end
    end
    saveLocation(session, false)
    unload(session, 'dropped')
    sessions[src] = nil -- anything still waiting on a callback for this player now stops
end)

local function saveAll()
    for _, session in pairs(sessions) do
        sampleLocation(session, true)
        saveLocation(session, false)
    end
end

AddEventHandler('txAdmin:events:serverShuttingDown', saveAll)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then
        return
    end
    saveAll()
    stopping = true
    for src, session in pairs(sessions) do
        unload(session, 'resourceStop')
        SetPlayerRoutingBucket(src, ServerConfig.WorldBucket)
    end
end)

local function playing(src)
    local session = sessions[tonumber(src)]
    return session and session.state == 'playing' and session or nil
end

exports('GetCharacter', function(src)
    local session = playing(src)
    return session and publicCharacter(session.active) or nil
end)

exports('GetCharacterId', function(src)
    local session = playing(src)
    return session and session.active.characterId or nil
end)

exports('GetSourceByCharacterId', function(characterId)
    for src, session in pairs(sessions) do
        if session.state == 'playing' and session.active.characterId == characterId then
            return src
        end
    end
end)

exports('RefreshSlots', function(src)
    local session = sessions[tonumber(src)]
    if not session then
        return nil
    end
    refreshSlots(session, true)
    return slotTotal(session)
end)

CreateThread(function()
    local ran, errors = pcall(CheckConfig)
    if not ran then
        errors = { 'a setting is missing or has the wrong type: ' .. tostring(errors) }
    end
    for _, message in ipairs(errors) do
        Util.log('error', 'config: %s', message)
    end
    if #errors > 0 then
        return Util.log('error', 'nobody can load a character until the errors above are fixed')
    end

    if not ServerConfig.Discord.enabled then
        Util.log('info', 'paid slots are off')
    elseif not Discord.enabled() then
        Util.log('warn', 'no roles in ServerConfig.Discord.roles, so nobody gets paid slots')
    elseif GetResourceState(ServerConfig.Discord.resource) ~= 'started' then
        Util.log('warn', '%s is not running, so nobody gets paid slots until it starts', ServerConfig.Discord.resource)
    end
    if Config.Aop.enabled and GetResourceState(Config.Aop.resource) ~= 'started' then
        Util.log('warn', '%s is not running, so the selector has no AOP', Config.Aop.resource)
    end
    if GetResourceState('basic-gamemode') == 'started' then
        Util.log('warn', 'basic-gamemode spawns players by itself: remove it from server.cfg')
    end

    local lastProblem
    while true do
        local ok, problem = Db.prepare()
        if ok then
            break
        end
        if problem ~= lastProblem then
            lastProblem = problem
            Util.log('error', 'database: %s. Trying again every 10 seconds', problem)
        end
        Wait(RETRY_MS)
    end
    Db.ready = true
    Util.log('info', 'ready')

    for _, session in pairs(sessions) do
        session.retryAt = 0
    end
end)

CreateThread(function()
    while true do
        Wait(SAMPLE_MS)
        local now = GetGameTimer()
        for _, session in pairs(sessions) do
            if session.state == 'playing' then
                sampleLocation(session)
            elseif session.state == 'waiting' and not session.busy and Db.ready and now >= session.retryAt then
                CreateThread(function()
                    withLock(session, function()
                        openSelector(session)
                    end)
                end)
            elseif session.state == 'spawning' and not session.busy and now >= session.spawnDeadline then
                Util.log('warn', '%s did not finish loading in, back to the selector', Util.playerLabel(session.src))
                unload(session, 'timeout')
                CreateThread(function()
                    withLock(session, function()
                        openSelector(session, 'Loading took too long. Try again')
                    end)
                end)
            end
        end
    end
end)

CreateThread(function()
    while true do
        Wait(math.max(10, tonumber(ServerConfig.LastLocation.saveSeconds) or 60) * 1000)
        local due = {}
        for _, session in pairs(sessions) do
            due[#due + 1] = session
        end
        for _, session in ipairs(due) do
            if alive(session) and session.state == 'playing' and not session.busy and not saveLocation(session) then
                break -- the database is down: try everyone again next time
            end
        end
    end
end)
