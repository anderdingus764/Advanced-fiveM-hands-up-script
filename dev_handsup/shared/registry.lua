--[[
    Turns the animation lists in config.lua into one lookup table that the client
    and the server share. Every entry gets a stable id such as "calm_1".
]]

Registry = {
    sets = {},       -- [id] = entry
    styles = {},     -- [style] = { id, id, ... } in order of preference
    behindHead = {}, -- { id, id, ... }
    seated = {}      -- [cabin_seat] = id
}

local PARTS = { 'enter', 'idle', 'exit' }

-- STOP_ANIM_TASK misbehaves when it is given an integer, so every speed is
-- forced to a float here no matter how it was typed in the config.
local function toSpeed(value, fallback)
    value = tonumber(value) or fallback
    if value <= 0 then value = fallback end
    return value + 0.0
end

local function register(id, group, entry)
    assert(type(entry.idle) == 'table', ('dev_handsup config: %s has no idle animation'):format(id))

    local set = {
        id = id,
        group = group,
        label = entry.label or id,
        oxSteal = entry.oxSteal == true
    }

    for i = 1, #PARTS do
        local name = PARTS[i]
        local part = entry[name]

        if part then
            local dict = part.dict or entry.dict
            assert(dict and part.clip, ('dev_handsup config: %s.%s needs a dict and a clip'):format(id, name))

            set[name] = {
                dict = dict,
                clip = part.clip,
                blendIn = toSpeed(part.blendIn, 4.0),
                blendOut = toSpeed(part.blendOut, 4.0),
                flag = part.flag or (name == 'idle' and 49 or 48),
                maxMs = tonumber(part.maxMs)
            }
        end
    end

    Registry.sets[id] = set
    return id
end

for style, entries in pairs(Config.Styles) do
    local ids = {}

    for i = 1, #entries do
        ids[i] = register(('%s_%d'):format(style, i), style, entries[i])
    end

    Registry.styles[style] = ids
end

for i = 1, #Config.BehindHead do
    Registry.behindHead[i] = register(('behindhead_%d'):format(i), 'behindhead', Config.BehindHead[i])
end

for key, entry in pairs(Config.Seated) do
    Registry.seated[key] = register(('seated_%s'):format(key), 'seated', entry)
end

---Entries to try for a seat, best first.
---@param seat 'ds' | 'ps' | 'rds' | 'rps'
---@param low boolean
---@return string[]
function Registry.forSeat(seat, low)
    local ids = {}

    local function add(id)
        if id then ids[#ids + 1] = id end
    end

    if low then add(Registry.seated['low_' .. seat]) end
    add(Registry.seated['std_' .. seat])
    add(Registry.seated['bodhi_' .. seat])

    local fallback = Registry.styles[Config.SeatedFallback] or {}

    for i = 1, #fallback do
        add(fallback[i])
    end

    return ids
end

---@param style any
---@return string style a style that definitely exists
function Registry.validStyle(style)
    if type(style) == 'string' and Registry.styles[style] then return style end
    if Registry.styles[Config.DefaultStyle] then return Config.DefaultStyle end
    return Config.StyleOrder[1]
end
