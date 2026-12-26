-- Every query the resource runs. Db functions yield, return nil on failure and never throw.
Db = { ready = false }

local SCHEMA_VERSION = 3
local TIMEOUT_MS = 15000
local INSTALL_TIMEOUT_MS = 120000 -- changing a large table takes a while

local MIGRATIONS = {
    [2] = 'sql/migrations/002_deleted_at.sql',
    [3] = 'sql/migrations/003_deleted_by.sql',
}
local TABLE_COUNT = 3

local COLUMNS = [[`uid`, `character_id`, `license`, `deleted_by`,
    IF(`deleted_at` IS NULL, NULL, DATE_FORMAT(`deleted_at`, '%Y-%m-%d %H:%i')) AS `deleted`, `first_name`, `last_name`, `gender`,
    DATE_FORMAT(`date_of_birth`, '%Y-%m-%d') AS `dob`, `last_x`, `last_y`, `last_z`, `last_heading`]]

local SQL = {
    countTables = [[SELECT COUNT(*) FROM information_schema.TABLES WHERE `TABLE_SCHEMA` = DATABASE() AND `TABLE_NAME` IN
        ('shepherd_characters', 'shepherd_characters_meta', 'shepherd_characters_id_changes')]],
    meta = "SELECT `name`, `value` FROM `shepherd_characters_meta` WHERE `name` IN ('schema_version', 'next_character_id')",
    list = 'SELECT ' .. COLUMNS .. ' FROM `shepherd_characters` WHERE `license` = ? AND `deleted_at` IS NULL ORDER BY `uid`',
    owned = 'SELECT ' .. COLUMNS .. [[ FROM `shepherd_characters`
        WHERE `license` = ? AND `character_id` = ? AND `deleted_at` IS NULL]],
    byKey = 'SELECT ' .. COLUMNS .. ' FROM `shepherd_characters` WHERE `license` = ? AND `creation_key` = ?',
    byId = 'SELECT ' .. COLUMNS .. ' FROM `shepherd_characters` WHERE `character_id` = ?',
    idOf = 'SELECT `character_id` FROM `shepherd_characters` WHERE `uid` = ?',
    saveLocation = [[UPDATE `shepherd_characters`
        SET `last_x` = ?, `last_y` = ?, `last_z` = ?, `last_heading` = ? WHERE `uid` = ?]],
    all = 'SELECT ' .. COLUMNS .. ' FROM `shepherd_characters` WHERE `license` = ? ORDER BY `uid`',
    restore = [[UPDATE `shepherd_characters` SET `deleted_at` = NULL, `deleted_by` = NULL
        WHERE `uid` = ? AND `deleted_at` IS NOT NULL]],
    played = 'UPDATE `shepherd_characters` SET `last_played_at` = UTC_TIMESTAMP() WHERE `uid` = ?',

    delete = [[UPDATE `shepherd_characters` SET `deleted_at` = UTC_TIMESTAMP(), `deleted_by` = ?
        WHERE `uid` = ? AND `deleted_at` IS NULL]],
    recentDeletes = [[SELECT COUNT(*) FROM `shepherd_characters`
        WHERE `license` = ? AND `deleted_by` = 'player' AND `deleted_at` > UTC_TIMESTAMP() - INTERVAL 1 DAY]],

    -- Every transaction that touches character IDs locks this row first, so they run one at a time.
    lockSequence = "SELECT `value` FROM `shepherd_characters_meta` WHERE `name` = 'next_character_id' FOR UPDATE",

    -- Takes the next ID and leaves it in LAST_INSERT_ID(). IDs an admin already handed out are skipped:
    -- if the next one is taken, use the first gap after it. Does nothing when the player's slots are full.
    allocate = [[UPDATE `shepherd_characters_meta` m SET m.`value` = LAST_INSERT_ID(
            CASE WHEN NOT EXISTS (SELECT 1 FROM `shepherd_characters` t WHERE t.`character_id` = m.`value`)
            THEN m.`value`
            ELSE (SELECT MIN(a.`character_id`) + 1 FROM `shepherd_characters` a
                WHERE a.`character_id` >= m.`value` AND NOT EXISTS (
                    SELECT 1 FROM `shepherd_characters` b WHERE b.`character_id` = a.`character_id` + 1))
            END) + 1
        WHERE m.`name` = 'next_character_id'
            AND (SELECT COUNT(*) FROM `shepherd_characters` c WHERE c.`license` = ? AND c.`deleted_at` IS NULL) < ?]],

    -- The same slot condition again: without it a stale LAST_INSERT_ID() could be used.
    insert = [[INSERT INTO `shepherd_characters`
            (`character_id`, `license`, `creation_key`, `first_name`, `last_name`, `date_of_birth`, `gender`)
        SELECT LAST_INSERT_ID(), ?, ?, ?, ?, ?, ? FROM DUAL
        WHERE (SELECT COUNT(*) FROM `shepherd_characters` c WHERE c.`license` = ? AND c.`deleted_at` IS NULL) < ?]],

    changeId = 'UPDATE `shepherd_characters` SET `character_id` = ? WHERE `uid` = ? AND `character_id` = ?',
    logChange = [[INSERT INTO `shepherd_characters_id_changes` (`uid`, `old_id`, `new_id`)
        SELECT `uid`, ?, `character_id` FROM `shepherd_characters` WHERE `uid` = ? AND `character_id` = ?]],
}

local function run(method, query, params)
    local ok, result = Util.timed(TIMEOUT_MS, function()
        return MySQL[method].await(query, params)
    end)
    if not ok then
        Util.log('error', 'database %s failed: %s', method, tostring(result))
        return nil
    end
    return result
end

local function toCharacter(row)
    return {
        uid = row.uid,
        characterId = row.character_id,
        firstName = row.first_name,
        lastName = row.last_name,
        dateOfBirth = row.dob,
        gender = row.gender,
        license = row.license,
        deleted = row.deleted,
        deletedBy = row.deleted_by,
        last = row.last_x and row.last_y and row.last_z and {
            x = row.last_x,
            y = row.last_y,
            z = row.last_z,
            heading = row.last_heading,
        } or nil,
    }
end

-- Returns a character, false when there is none, or nil when the database failed.
local function one(query, params)
    local rows = run('query', query, params)
    if type(rows) ~= 'table' then
        return nil
    end
    return rows[1] and toCharacter(rows[1]) or false
end

local function runFile(path)
    local text = LoadResourceFile(GetCurrentResourceName(), path)
    if not text then
        return false, path .. ' is missing from the resource'
    end
    text = ('\n' .. text:gsub('\r', '')):gsub('\n%s*%-%-[^\n]*', '')
    for statement in text:gmatch('[^;]+') do
        if statement:find('%S') then
            local ok, err = Util.timed(INSTALL_TIMEOUT_MS, function()
                return MySQL.query.await(statement, {})
            end)
            -- A column that is already there means an earlier run stopped halfway: carry on from there
            if not ok and not tostring(err):lower():find('duplicate column', 1, true) then
                return false, tostring(err)
            end
        end
    end
    return true
end

local function readMeta()
    local rows = run('query', SQL.meta, {})
    if type(rows) ~= 'table' then
        return nil
    end
    local meta = {}
    for _, row in ipairs(rows) do
        meta[row.name] = row.value
    end
    return meta
end

local function install()
    local tables = run('scalar', SQL.countTables, {})
    if not tables then
        return false, 'the database did not answer'
    end

    local meta = tables == TABLE_COUNT and readMeta() or {}
    if tables < TABLE_COUNT or not meta.schema_version or not meta.next_character_id then
        Util.log('info', 'database: creating the tables')
        local ok, err = runFile('sql/schema.sql')
        if not ok then
            return false, ('the tables could not be created (%s). The database user needs the CREATE, INDEX and '
                .. 'REFERENCES privileges, or import sql/schema.sql yourself'):format(err)
        end
        meta = readMeta()
        if not meta then
            return false, 'the tables could not be read'
        end
    end

    for version = (meta.schema_version or 0) + 1, SCHEMA_VERSION do
        local path = MIGRATIONS[version]
        if not path then
            return false, ('there is no upgrade to schema version %d'):format(version)
        end
        Util.log('info', 'database: upgrading to schema version %d', version)
        local ok, err = runFile(path)
        if not ok then
            return false, ('the upgrade failed (%s). The database user needs the ALTER privilege, or run %s yourself')
                :format(err, path)
        end
    end
    return true
end

function Db.prepare()
    if not Util.timed(TIMEOUT_MS, MySQL.ready.await) then
        return false, 'no database connection: check mysql_connection_string and that the database is running'
    end
    local ok, problem = install()
    if not ok then
        return false, problem
    end

    local meta = readMeta()
    if not meta then
        return false, 'the tables could not be read'
    end
    if meta.schema_version ~= SCHEMA_VERSION then
        return false,
            ('schema version is %s, this release needs %d: update the resource'):format(
                tostring(meta.schema_version),
                SCHEMA_VERSION
            )
    end
    if not meta.next_character_id or meta.next_character_id < 3000 then
        return false, 'next_character_id in shepherd_characters_meta must be 3000 or more'
    end
    if not Db.list('') then
        return false, 'shepherd_characters could not be read, see the error above'
    end
    return true
end

function Db.list(license, withDeleted)
    local rows = run('query', withDeleted and SQL.all or SQL.list, { license })
    if type(rows) ~= 'table' then
        return nil
    end
    local characters = {}
    for i, row in ipairs(rows) do
        characters[i] = toCharacter(row)
    end
    return characters
end

function Db.getOwned(license, characterId)
    return one(SQL.owned, { license, characterId })
end

function Db.getById(characterId)
    return one(SQL.byId, { characterId })
end

-- Returns the new character, false when the slots are full, or nil when the database failed.
function Db.create(license, key, input, slotLimit)
    local committed = run('transaction', {
        { SQL.lockSequence, {} },
        { SQL.allocate, { license, slotLimit } },
        {
            SQL.insert,
            {
                license,
                key,
                input.firstName,
                input.lastName,
                input.dateOfBirth,
                input.gender,
                license,
                slotLimit,
            },
        },
    })

    -- Ask even after an error: a lost reply doesn't mean nothing was saved.
    local character = one(SQL.byKey, { license, key })
    if character == false and not committed then
        return nil
    end
    return character
end

function Db.delete(uid, by)
    return run('update', SQL.delete, { by, uid }) == 1
end

function Db.restore(uid)
    return run('update', SQL.restore, { uid }) == 1
end

function Db.recentDeletes(license)
    return run('scalar', SQL.recentDeletes, { license })
end

-- wait = false sends the query without waiting, for when the resource or player is going away.
function Db.saveLocation(uid, coords, wait)
    local params = { coords.x, coords.y, coords.z, coords.heading, uid }
    if wait == false then
        MySQL.update(SQL.saveLocation, params)
        return true
    end
    return run('update', SQL.saveLocation, params) ~= nil
end

function Db.markPlayed(uid)
    run('update', SQL.played, { uid })
end

-- One transaction: if any part fails (the new ID was just taken, a foreign key refuses), nothing changes.
function Db.changeId(uid, oldId, newId)
    run('transaction', {
        { SQL.lockSequence, {} },
        { SQL.changeId, { newId, uid, oldId } },
        { SQL.logChange, { oldId, uid, newId } },
    })
    return run('scalar', SQL.idOf, { uid }) == newId
end
