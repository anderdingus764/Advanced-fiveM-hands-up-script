fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'dev_handsup'
description 'Hands up, hands behind head and seated surrender poses for ox_core servers'
version '1.0.0'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
    'shared/registry.lua'
}

client_scripts {
    'client/engine.lua',
    'client/guards.lua',
    'client/controls.lua',
    'client/main.lua',
    'client/preview.lua'
}

server_scripts {
    'server/main.lua'
}

files {
    'locales/*.json'
}

dependencies {
    '/onesync',
    'ox_lib',
    'ox_inventory'
}
