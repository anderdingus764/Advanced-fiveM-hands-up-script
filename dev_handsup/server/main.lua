--[[
    Keeps the replicated state, tells other server scripts about changes, and
    guards /handsuptest.

    IMPORTANT for other scripts: the pose is reported by the player's own game.
    It says how somebody LOOKS, not what you may do to them. Always check distance,
    permission and everything else yourself, on the server. See README.md.
]]

if not pcall(lib.locale) then lib.locale('en') end

local STATE_KEY = 'handsup'

-- Generous for a real player (the key has a cooldown), tight for a modified client.
local UPDATES_ALLOWED = 20
local UPDATE_WINDOW = 10000 -- milliseconds

local MAX_VIEW_DISTANCE = 500.0

local POSES = { handsup = true, behindhead = true }

local REASONS = {
    player = true, script = true, dead = true, ragdoll = true, falling = true,
    swimming = true, parachuting = true, climbing = true, cutscene = true,
    cuffed = true, teleport = true, vehicle = true, weapon = true, logout = true,
    ped_changed = true, interrupted = true, no_animation = true, error = true,
    resource_stop = true, disconnected = true
}

local active = {}    -- [source] = the value stored in the state bag
local budgets = {}   -- [source] = { count, resetAt }
local refreshes = {} -- [source] = { at, pending }

--------------------------------------------------------------------------------
-- STATE
--------------------------------------------------------------------------------

local function setState(source, value)
    Player(source).state:set(STATE_KEY, value, true)
end

local function withinBudget(source)
    local now = GetGameTimer()
    local budget = budgets[source]

    if not budget or now >= budget.resetAt then
        budget = { count = 0, resetAt = now + UPDATE_WINDOW }
        budgets[source] = budget
    end

    budget.count = budget.count + 1
    return budget.count <= UPDATES_ALLOWED
end

local function lowered(source, reason)
    if not active[source] then return end

    active[source] = nil
    if reason ~= 'disconnected' then setState(source, false) end

    TriggerEvent('dev_handsup:server:lowered', source, REASONS[reason] and reason or 'unknown')
end

RegisterNetEvent('dev_handsup:server:update', function(pose, style, setId, inVehicle, reason)
    local source = source

    -- Lowering is always accepted, so nobody can be left marked as surrendered.
    if pose == false then
        lowered(source, reason)
        return
    end

    if not POSES[pose] or type(style) ~= 'string' or not Registry.styles[style] then return end
    if type(setId) ~= 'string' or not Registry.sets[setId] then return end
    if not withinBudget(source) then return end

    local old = active[source]
    local new = {
        pose = pose,
        style = style,
        vehicle = inVehicle == true,
        set = setId,
        since = old and old.since or os.time()
    }

    active[source] = new
    setState(source, new)

    if not old then
        TriggerEvent('dev_handsup:server:raised', source, pose, style)
    elseif old.pose ~= pose or old.style ~= style then
        TriggerEvent('dev_handsup:server:changed', source, pose, old.pose, style)
    end
end)

AddEventHandler('playerDropped', function()
    local source = source

    lowered(source, 'disconnected')
    budgets[source] = nil
    refreshes[source] = nil
end)

--------------------------------------------------------------------------------
-- PLAYERS WHO COME INTO RANGE LATER
--------------------------------------------------------------------------------

if Config.Sync.enabled then
    -- OneSync raises this when `player` becomes visible to `for`.
    AddEventHandler('playerEnteredScope', function(data)
        local owner, viewer = tonumber(data.player), tonumber(data['for'])

        if owner and viewer and active[owner] then
            TriggerClientEvent('dev_handsup:client:verify', viewer, owner)
        end
    end)
end

local function sendRefresh(owner)
    refreshes[owner] = { at = GetGameTimer(), pending = false }
    TriggerClientEvent('dev_handsup:client:refresh', owner)
end

---@return boolean plausible whether the viewer could really be looking at the owner
local function canSee(viewer, owner)
    if GetPlayerRoutingBucket(viewer) ~= GetPlayerRoutingBucket(owner) then return false end

    local viewerPed, ownerPed = GetPlayerPed(viewer), GetPlayerPed(owner)
    if viewerPed == 0 or ownerPed == 0 then return false end

    return #(GetEntityCoords(viewerPed) - GetEntityCoords(ownerPed)) <= MAX_VIEW_DISTANCE
end

RegisterNetEvent('dev_handsup:server:requestRefresh', function(owner)
    local viewer = source

    if not Config.Sync.enabled or type(owner) ~= 'number' or owner == viewer or not active[owner] then return end
    if not canSee(viewer, owner) then return end

    local last = refreshes[owner]
    local wait = last and last.at + Config.Sync.refreshCooldown - GetGameTimer() or 0

    if wait <= 0 then
        sendRefresh(owner)
    elseif not last.pending then
        -- Several people arriving together share a single refresh.
        last.pending = true

        SetTimeout(wait, function()
            if active[owner] then sendRefresh(owner) end
        end)
    end
end)

--------------------------------------------------------------------------------
-- FOR OTHER SCRIPTS
--------------------------------------------------------------------------------

local function isOnline(source)
    return type(source) == 'number' and GetPlayerName(source) ~= nil
end

exports('isHandsUp', function(source)
    return active[tonumber(source)] ~= nil
end)

exports('getPose', function(source)
    local state = active[tonumber(source)]
    return state and state.pose or nil
end)

---Asks the player's game to raise their hands. The result arrives through the
---state bag and events, because their game may still refuse (dead, swimming...).
exports('setHandsUp', function(source, pose, style)
    source = tonumber(source)
    if not isOnline(source) then return false end

    TriggerClientEvent('dev_handsup:client:set', source, pose, style)
    return true
end)

exports('clearHandsUp', function(source, instant)
    source = tonumber(source)
    if not isOnline(source) then return false end

    TriggerClientEvent('dev_handsup:client:clear', source, instant == true)
    return true
end)

--------------------------------------------------------------------------------
-- /handsuptest
--------------------------------------------------------------------------------

local TEST_ACTIONS = { all = true, auto = true, stop = true, behindhead = true, seated = true }

for style in pairs(Registry.styles) do
    TEST_ACTIONS[style] = true
end

lib.addCommand('handsuptest', {
    help = locale('test_help'),
    params = {
        { name = 'action', type = 'string', help = locale('test_help_action'), optional = true }
    },
    restricted = Config.TestCommandGroup
}, function(source, args)
    if source == 0 then
        print('/handsuptest has to be used in the game, not in the console.')
        return
    end

    local action = args.action and args.action:lower() or 'all'

    if not TEST_ACTIONS[action] then
        TriggerClientEvent('ox_lib:notify', source, {
            id = 'dev_handsup',
            description = locale('test_help_action'),
            type = 'error'
        })
        return
    end

    TriggerClientEvent('dev_handsup:client:test', source, action)
end)

--------------------------------------------------------------------------------
-- START AND STOP
--------------------------------------------------------------------------------

-- Nobody can have their hands up when this starts, so clear any leftovers.
for _, id in ipairs(GetPlayers()) do
    local source = tonumber(id)
    if source and Player(source).state[STATE_KEY] then setState(source, false) end
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource then return end

    for source in pairs(active) do
        lowered(source, 'resource_stop')
    end
end)
