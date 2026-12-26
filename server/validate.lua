Validate = {}

local FIELDS = { firstName = true, lastName = true, dateOfBirth = true, gender = true }
local MAX_RAW_BYTES = 128

local function isLetter(code)
    return (code >= 65 and code <= 90)
        or (code >= 97 and code <= 122)
        or (code >= 0xC0 and code <= 0x24F and code ~= 0xD7 and code ~= 0xF7)
end

function Validate.name(value, label)
    local min, max = ServerConfig.Names.minLength, ServerConfig.Names.maxLength

    if type(value) ~= 'string' or #value > MAX_RAW_BYTES or not utf8.len(value) or value:find('%c') then
        return nil, label .. ' is not valid'
    end

    value = value:gsub('\u{2019}', "'"):gsub(' +', ' '):gsub('^ ', ''):gsub(' $', '')

    local length = utf8.len(value)
    if length < min or length > max then
        return nil, ('%s must be %d to %d characters'):format(label, min, max)
    end

    -- Separators only between letters: O'Brien, Anne-Marie, de la Cruz
    local afterLetter = false
    for _, code in utf8.codes(value) do
        local letter = isLetter(code)
        local separator = code == 32 or code == 39 or code == 45
        if not letter and not (separator and afterLetter) then
            return nil, label .. ' can only have letters, with single spaces, hyphens or apostrophes between them'
        end
        afterLetter = letter
    end
    if not afterLetter then
        return nil, label .. ' must end with a letter'
    end

    return (value:gsub('^%l', string.upper))
end

local function daysIn(year, month)
    if month == 2 then
        local leap = year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)
        return leap and 29 or 28
    end
    return (month == 4 or month == 6 or month == 9 or month == 11) and 30 or 31
end

function Validate.dateOfBirth(value)
    if type(value) ~= 'string' or #value ~= 10 then
        return nil, 'Date of birth must be YYYY-MM-DD'
    end
    local y, m, d = value:match('^(%d%d%d%d)%-(%d%d)%-(%d%d)$')
    if not y then
        return nil, 'Date of birth must be YYYY-MM-DD'
    end

    local year, month, day = math.tointeger(tonumber(y)), math.tointeger(tonumber(m)), math.tointeger(tonumber(d))
    if month < 1 or month > 12 or day < 1 or day > daysIn(year, month) then
        return nil, "That date of birth doesn't exist"
    end

    local today = os.date('!*t')
    local age = today.year - year
    if month > today.month or (month == today.month and day > today.day) then
        age = age - 1
    end
    local limits = ServerConfig.Age
    if age < limits.min or age > limits.max then
        return nil, ('Characters must be %d to %d years old'):format(limits.min, limits.max)
    end

    return value
end

local PLAIN = {}
for plain, accented in pairs({
    a = 'ÀÁÂÃÄÅàáâãäåĀāĂăĄąǍǎ',
    ae = 'Ææ',
    c = 'ÇçĆćĈĉĊċČč',
    d = 'ĎďĐđÐð',
    e = 'ÈÉÊËèéêëĒēĔĕĖėĘęĚě',
    g = 'ĜĝĞğĠġĢģ',
    h = 'ĤĥĦħ',
    i = 'ÌÍÎÏìíîïĨĩĪīĬĭĮįİıǏǐ',
    j = 'Ĵĵ',
    k = 'Ķķ',
    l = 'ĹĺĻļĽľĿŀŁł',
    n = 'ÑñŃńŅņŇň',
    o = 'ÒÓÔÕÖØòóôõöøŌōŎŏŐőǑǒ',
    oe = 'Œœ',
    r = 'ŔŕŖŗŘř',
    s = 'ŚśŜŝŞşŠšȘș',
    ss = 'ß',
    t = 'ŢţŤťŦŧȚț',
    u = 'ÙÚÛÜùúûüŨũŪūŬŭŮůŰűŲųǓǔ',
    w = 'Ŵŵ',
    y = 'ÝýÿŶŷŸ',
    z = 'ŹźŻżŽž',
}) do
    for _, code in utf8.codes(accented) do
        PLAIN[utf8.char(code)] = plain
    end
end

local function plainText(text)
    return (text:gsub(utf8.charpattern, PLAIN):lower())
end

local function variants(text)
    local runs = { [text] = true }
    for keep = 1, 2 do
        runs[(text:gsub('%a+', function(word)
            local out, last, count = {}, nil, 0
            for char in word:gmatch('.') do
                count = char == last and count + 1 or 1
                last = char
                out[#out + 1] = { char = char, count = count }
            end
            local result, i = {}, #out
            while i > 0 do
                local length = out[i].count
                result[#result + 1] = out[i].char:rep(length >= 3 and keep or length)
                i = i - length
            end
            return table.concat(result):reverse()
        end))] = true
    end
    return runs
end

local function letters(text)
    return (plainText(text):gsub('[^%a]', ''))
end

local blocked

local function buildFilter()
    local filter = ServerConfig.NameFilter
    blocked = { anywhere = {}, words = {}, fullNames = {} }

    if filter.useList ~= false then
        local allowed = {}
        for _, entry in ipairs(filter.allow or {}) do
            allowed[letters(entry)] = true
        end
        for word in BlockedNames.anywhere:gmatch('%a+') do
            if not allowed[word] then
                blocked.anywhere[#blocked.anywhere + 1] = word
            end
        end
        for word in BlockedNames.words:gmatch('%a+') do
            if not allowed[word] then
                blocked.words[word] = true
            end
        end
    end

    for _, entry in ipairs(filter.anywhere) do
        blocked.anywhere[#blocked.anywhere + 1] = letters(entry)
    end
    for _, entry in ipairs(filter.words) do
        blocked.words[letters(entry)] = true
    end
    for _, entry in ipairs(filter.fullNames) do
        blocked.fullNames[letters(entry)] = entry
    end
end

function Validate.blockedName(firstName, lastName)
    if not ServerConfig.NameFilter.enabled then
        return nil
    end
    if not blocked then
        buildFilter()
    end

    for text in pairs(variants(plainText(firstName .. ' ' .. lastName))) do
        local joined = letters(text)
        if blocked.fullNames[joined] then
            return blocked.fullNames[joined]
        end
        for _, entry in ipairs(blocked.anywhere) do
            if joined:find(entry, 1, true) then
                return entry
            end
        end
        for word in text:gmatch('%a+') do
            if blocked.words[word] then
                return word
            end
        end
    end
end

function Validate.gender(value)
    if type(value) == 'string' then
        for _, gender in ipairs(Config.Genders) do
            if gender.value == value then
                return value
            end
        end
    end
    return nil, 'Choose a gender from the list'
end

function Validate.character(data)
    if type(data) ~= 'table' then
        return nil, 'Fill in every field'
    end
    for key in pairs(data) do
        if not FIELDS[key] then
            return nil, 'The form had an unexpected field'
        end
    end

    local result, err = {}, nil
    result.firstName, err = Validate.name(data.firstName, 'First name')
    if not result.firstName then
        return nil, err
    end
    result.lastName, err = Validate.name(data.lastName, 'Last name')
    if not result.lastName then
        return nil, err
    end
    result.dateOfBirth, err = Validate.dateOfBirth(data.dateOfBirth)
    if not result.dateOfBirth then
        return nil, err
    end
    result.gender, err = Validate.gender(data.gender)
    if not result.gender then
        return nil, err
    end
    return result
end

-- NaN fails every comparison, so it is rejected too.
function Validate.inBounds(coords)
    local x, y, z = tonumber(coords.x), tonumber(coords.y), tonumber(coords.z)
    if not x or not y or not z then
        return false
    end
    local b = ServerConfig.LastLocation.bounds
    -- 0, 0, 0 is what a player without a position reports
    return x >= b.minX and x <= b.maxX and y >= b.minY and y <= b.maxY and z >= b.minZ and z <= b.maxZ
        and not (math.abs(x) < 1.0 and math.abs(y) < 1.0)
end
