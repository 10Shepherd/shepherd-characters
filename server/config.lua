-- Server only: never sent to clients.

ServerConfig = {
    Debug = false,

    Names = { minLength = 2, maxLength = 24 }, -- characters, for each of first and last name (at most 50)
    Age = { min = 18, max = 100 }, -- years, from the date of birth (YYYY-MM-DD)

    -- Capitals, accents, spaces, hyphens and letters repeated three or more times make no difference.
    -- Only new characters are checked.
    NameFilter = {
        enabled = true,
        useList = true, -- also block the words in server/blocked_names.lua
        allow = {}, -- words from that list to let through, e.g. { 'spunk' }
        anywhere = { 'fuck', 'hitler', 'nigger', 'nigga', 'faggot' }, -- also inside a longer name, or split over both
        words = { 'shit', 'cunt', 'bitch', 'nazi', 'rapist', 'pedo', 'penis', 'admin', 'moderator' }, -- a whole word
        fullNames = { -- first and last name together, so Mike or Hawk alone is fine
            -- Notorious people
            'Adolf Hitler', 'Osama Bin Laden', 'Saddam Hussein', 'Benito Mussolini', 'Joseph Stalin',
            'Heinrich Himmler', 'Jeffrey Epstein', 'Ted Bundy', 'Jeffrey Dahmer', 'Charles Manson',
            -- Politicians and business
            'Donald Trump', 'Joe Biden', 'Barack Obama', 'Kamala Harris', 'Hillary Clinton', 'Vladimir Putin',
            'Volodymyr Zelensky', 'Kim Jong Un', 'Xi Jinping', 'Elon Musk', 'Mark Zuckerberg', 'Jeff Bezos',
            -- Celebrities
            'Taylor Swift', 'Kanye West', 'Kim Kardashian', 'Justin Bieber', 'Ariana Grande', 'Snoop Dogg',
            'Cristiano Ronaldo', 'Lionel Messi', 'Andrew Tate',
            -- GTA characters
            'Michael De Santa', 'Amanda De Santa', 'Franklin Clinton', 'Trevor Philips', 'Lester Crest',
            'Lamar Davis', 'Tommy Vercetti', 'Niko Bellic',
            -- Jokes that only work together
            'Mike Hawk', 'Mike Hunt', 'Mike Oxlong', 'Mike Litoris', 'Ben Dover', 'Hugh Jass', 'Hugh Janus',
            'Hugh Jorgan', 'Phil McCracken', 'Jack Mehoff', 'Moe Lester', 'Barry McKockiner', 'Dixie Normous',
            'Dixon Butts', 'Heywood Jablome', 'Seymour Butts', 'Harry Balls', 'Wayne Kerr', 'Dick Hertz',
            'Connie Lingus', 'Jenna Talia', 'Gabe Itch', 'Rosie Palms', 'Craven Moorehead',
        },
    },

    Slots = {
        base = 2, -- everyone gets these, also when Discord is down
        max = 10, -- base + paid never goes above this

        -- What happens to characters over the allowance, e.g. after a paid role runs out:
        -- false: they stay playable, only creating new ones is blocked
        -- true: only the oldest ones within the allowance can be played (nothing is ever deleted)
        lockOverLimit = false,
    },

    -- Players deleting their own characters. The row stays in the database, so staff can bring it back.
    Delete = {
        enabled = true,
        maxPerDay = 3, -- per player, in any 24 hours
    },

    Discord = {
        enabled = true,
        resource = 'shepherd-discord',
        guild = nil, -- nil: shepherd-discord's own default. Or a name from its Config.Guilds
        combine = 'highest', -- 'highest': only the best role counts. 'sum': roles add up
        timeoutSeconds = 20,

        -- Discord role ID (a string) = extra slots
        roles = {
            -- ['000000000000000000'] = 1,
            -- ['000000000000000000'] = 3,
        },
    },

    Commands = {
        switch = 'switchcharacter',
        refresh = 'refreshslots',
        adminRefresh = 'refreshcharslots', -- console, or the command.refreshcharslots ace
        changeId = 'changecharacterid', -- server console only

        -- Console, or the ace command.<name>
        find = 'findcharacters',
        restore = 'restorecharacter',
        delete = 'deletecharacter',
    },

    RefreshCooldownSeconds = 60, -- for players; the admin command has none

    Switch = {
        cooldownSeconds = 30,
        blockWhenDead = true,
        blockInVehicle = true,
        blockAboveSpeed = 8.0, -- metres per second, so nobody switches while falling. false: off
        combatSeconds = 60, -- after dealing damage to, or taking it from, someone. 0: off

        -- Your own rule, e.g. cuffed players. Return false and a message to block.
        -- An error in here also blocks.
        canSwitch = function(src, _character)
            -- Nobody switches out of an arrest. Without shepherd-policejob there is nothing to ask
            if GetResourceState('shepherd-policejob') ~= 'started' then
                return true
            end
            return exports['shepherd-policejob']:CanSwitchCharacter(src)
        end,
    },

    -- vec4(x, y, z, heading). The first one is used when a last location can't be restored.
    Spawns = {
        { id = 'legion', label = 'Legion Square', coords = vec4(195.17, -933.77, 30.7, 144.5) },
        { id = 'airport', label = 'Los Santos Airport', coords = vec4(-1037.7, -2737.8, 20.2, 330.0) },
        { id = 'sandy', label = 'Sandy Shores', coords = vec4(1841.6, 3668.9, 33.7, 210.0) },
        { id = 'paleto', label = 'Paleto Bay', coords = vec4(80.35, 6424.12, 31.7, 45.5) },
    },

    LastLocation = {
        enabled = true,
        saveSeconds = 60, -- also saved on switching, leaving and resource stop
        -- Anything outside is neither saved nor restored
        bounds = { minX = -5000.0, maxX = 6000.0, minY = -6000.0, maxY = 9000.0, minZ = -250.0, maxZ = 2700.0 },
    },

    -- Posts to a private Discord channel. The webhook goes in server.cfg:
    --   set shepherd_characters_log_webhook "https://discord.com/api/webhooks/..."
    StaffLog = {
        username = 'Characters',
        events = {
            created = true,
            deleted = true, -- by the player or by staff
            restored = true,
            idChanged = true,
            nameRefused = true,
            played = true, -- who starts playing or switches away from which character. The busiest one
            suspicious = true, -- asking for someone else's character, too many events, console-only commands
            leftInCombat = true, -- disconnected while dead, or within Switch.combatSeconds of combat
        },
    },

    WorldBucket = 0, -- the routing bucket people play in
    SelectorBucketBase = 10000, -- each player in the selector is alone in bucket base + server ID
}
