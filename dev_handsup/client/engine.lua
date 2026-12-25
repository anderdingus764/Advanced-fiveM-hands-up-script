--[[
    Loads, plays, blends and unloads animations. Knows nothing about keys,
    vehicles or rules.
]]

Engine = {}

local LOAD_TIMEOUT = 3000

local held = {}    -- dictionaries this resource has asked the game to keep loaded
local missing = {} -- [setId] = true once an entry is known not to exist in this game build
local played = {}  -- every part started since the last sweep, so none can be left behind

---@param speed number
---@return integer milliseconds a blend at this speed takes
function Engine.blendMs(speed)
    return math.floor(1000 / speed)
end

---@return boolean loaded, boolean exists
local function loadDict(dict)
    if not DoesAnimDictExist(dict) then return false, false end

    RequestAnimDict(dict)
    held[dict] = true

    local giveUpAt = GetGameTimer() + LOAD_TIMEOUT

    while not HasAnimDictLoaded(dict) do
        if GetGameTimer() > giveUpAt then return false, true end
        Wait(0)
    end

    return true, true
end

---Loads one entry and confirms that its clips are real. Yields.
---A missing enter or exit is tolerated (blending covers it), a missing idle is not.
---@return boolean usable
function Engine.prepare(set)
    if missing[set.id] then return false end

    for _, name in ipairs({ 'idle', 'enter', 'exit' }) do
        local part = set[name]

        if part and not part.length then
            local loaded, exists = loadDict(part.dict)
            local length = loaded and GetAnimDuration(part.dict, part.clip) or 0.0

            if length > 0.0 then
                part.length = math.floor(length * 1000)
            elseif name == 'idle' then
                -- A slow disk is not the same as a missing animation, so only
                -- remember the failure when the game says it does not exist.
                if loaded or not exists then
                    missing[set.id] = true
                    lib.print.warn(('%s is not available in this game build (%s / %s)'):format(set.id, part.dict, part.clip))
                end

                return false
            elseif loaded or not exists then
                lib.print.warn(('%s has no %s clip in this game build (%s / %s)'):format(set.id, name, part.dict, part.clip))
                set[name] = nil
            end
        elseif part and not loadDict(part.dict) and name == 'idle' then
            return false
        end
    end

    return true
end

---The first usable entry from a list of ids. Yields.
function Engine.pick(ids)
    for i = 1, #ids do
        local set = Registry.sets[ids[i]]
        if set and Engine.prepare(set) then return set end
    end
end

---@param part table
---@param options? { blendIn?: number, phase?: number }
function Engine.play(ped, part, options)
    local blendIn = options and options.blendIn or part.blendIn
    local phase = options and options.phase or 0.0

    played[part] = true
    TaskPlayAnim(ped, part.dict, part.clip, blendIn, part.blendOut, -1, part.flag, phase, false, false, false)
end

function Engine.isPlaying(ped, part)
    return IsEntityPlayingAnim(ped, part.dict, part.clip, 3)
end

---@return number 0.0 to 1.0
function Engine.progress(ped, part)
    return GetEntityAnimCurrentTime(ped, part.dict, part.clip)
end

---How long to let a part run before the next one should start blending in.
---@param nextBlend number blend speed of whatever comes next
function Engine.timeFor(part, nextBlend)
    local length = part.length or 1000
    if part.maxMs and length > part.maxMs then length = part.maxMs end

    return math.max(150, length - Engine.blendMs(nextBlend))
end

---Softly stops everything this resource has started, and nothing else.
---@param speed number
function Engine.blendOut(ped, speed)
    if not DoesEntityExist(ped) then return end

    for part in pairs(played) do
        if Engine.isPlaying(ped, part) then
            StopAnimTask(ped, part.dict, part.clip, speed + 0.0)
        end
    end
end

---Final cleanup: stop any straggler and let the game unload the dictionaries.
function Engine.release(ped)
    Engine.blendOut(ped, 8.0)
    played = {}

    for dict in pairs(held) do
        RemoveAnimDict(dict)
    end

    held = {}
end
