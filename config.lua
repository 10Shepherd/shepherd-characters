-- Shared with every client: no secrets here. Limits, slots, roles and spawn points are in server/config.lua.

Config = {}

-- value is stored in the database (lowercase letters, digits and _, up to 16 characters).
-- Don't rename a value once characters use it.
Config.Genders = {
    { value = 'male', label = 'Male', model = 'mp_m_freemode_01' },
    { value = 'female', label = 'Female', model = 'mp_f_freemode_01' },
    { value = 'nonbinary', label = 'Non-binary', model = 'mp_m_freemode_01' },
}

-- Keeps the look someone already has when their model fits the character's gender, so the default character they
-- set in vMenu isn't undone on spawning. false: always start from the plain ped.
Config.KeepAppearance = true

Config.Selector = {
    -- The hidden ped waits at the camera so the view behind the menu streams in
    camera = vec3(-260.0, -1100.0, 160.0),
    lookAt = vec3(-75.0, -819.0, 230.0),
    fov = 50.0,
    hud = 'shepherd-hud', -- hidden through its setVisible export while the selector is open. false: leave it alone
}

-- Read through shepherd-hud's getAop export and change event, see "AOP" in README.md
Config.Aop = {
    enabled = true,
    resource = 'shepherd-hud',
    changedEvent = 'shepherd-hud:aopChanged',
    unavailable = 'Not available',
}

-- Basic respawn for servers without a death or EMS script. Turn it off if you have one.
Config.Respawn = {
    enabled = true,
    delaySeconds = 10,
    points = { -- the nearest one is used
        vec4(298.6, -584.5, 43.3, 70.0), -- Pillbox Hill
        vec4(1839.6, 3672.9, 34.3, 210.0), -- Sandy Shores
        vec4(-247.8, 6331.5, 32.4, 220.0), -- Paleto Bay
    },
}
