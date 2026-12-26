fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'shepherd_characters'
author '10Shepherd'
description 'Standalone roleplay characters: creation, selection, switching, paid slots and last location'
version '1.0.0'

dependencies {
    '/server:5848',
    '/onesync', -- the server reads player positions and uses routing buckets
    'oxmysql',
    'ox_lib',
}

ui_page 'html/index.html'

shared_scripts {
    'config.lua',
    'shared/notify.lua',
}

client_scripts {
    'client/aop.lua',
    'client/main.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/config.lua', -- never sent to clients
    'server/blocked_names.lua',
    'server/util.lua',
    'server/check.lua',
    'server/validate.lua',
    'server/db.lua',
    'server/discord.lua',
    'server/stafflog.lua',
    'server/main.lua',
}

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/fonts/*.ttf',
}
