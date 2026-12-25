--[[
    The state machine. Hands are always in exactly one phase:

      down       nothing is running, no threads, no cost
      preparing  accepted, waiting for a weapon to be put away
      entering   moving into a pose
      idle       holding a pose
      paused     getting in or out of a vehicle; the pose resumes afterwards
      lowering   on the way down

    Every transition takes a new ticket. A thread that wakes up and finds a newer
    ticket simply ends, so two transitions can never fight over the arms.
]]

-- ox_lib raises an error for languages this resource has no file for.
if not pcall(lib.locale) then lib.locale('en') end

local STATE_KEY = 'handsup' -- Player(id).state.handsup
local CHECK_INTERVAL = 150  -- ms between safety checks while hands are up
local FALL_CHECKS = 2       -- consecutive checks, so that kerbs and stairs do not count
local PAUSE_LIMIT = 15000   -- ms before giving up on a vehicle entry that never ends
local MAX_REPLAYS = 3       -- times to restore the pose if another script clears it
local STUCK_LIMIT = 15000   -- ms before a transition that never ends is abandoned

local hands = {
    phase = 'down',
    phaseAt = 0,
    ticket = 0,
    ped = 0
}

local UP = { entering = true, idle = true, paused = true }

local cooldownUntil = 0
local currentPress
local published -- what other scripts and the server were last told
local hintText

--------------------------------------------------------------------------------
-- SMALL HELPERS
--------------------------------------------------------------------------------

local function isUp()
    return UP[hands.phase] == true
end

local function setPhase(phase)
    hands.phase = phase
    hands.phaseAt = GetGameTimer()
end

local function newTicket()
    hands.ticket = hands.ticket + 1
    return hands.ticket
end

---Yields, then says whether the calling thread is still in charge.
local function sleep(ticket, ms)
    Wait(ms)
    return hands.ticket == ticket
end

local function debugPrint(message)
    if Config.Debug then lib.print.info(message) end
end

local function notify(key, kind, ...)
    lib.notify({
        id = 'dev_handsup',
        description = locale(key, ...),
        type = kind or 'inform',
        duration = 3500
    })
end

local function savedStyle()
    return Registry.validStyle(GetResourceKvpString('style'))
end

--------------------------------------------------------------------------------
-- TELLING OTHER SCRIPTS
--------------------------------------------------------------------------------

---Compares the pose with what was last announced and reports only real changes.
local function publish()
    local old = published
    local vehicle = hands.ctx.vehicle ~= nil

    if old and old.pose == hands.pose and old.style == hands.style
        and old.set == hands.set.id and old.vehicle == vehicle then
        return
    end

    published = { pose = hands.pose, style = hands.style, set = hands.set.id, vehicle = vehicle }
    TriggerServerEvent('dev_handsup:server:update', hands.pose, hands.style, hands.set.id, vehicle)

    if not old then
        TriggerEvent('dev_handsup:raised', hands.pose, hands.style)
    elseif old.pose ~= hands.pose or old.style ~= hands.style then
        TriggerEvent('dev_handsup:changed', hands.pose, old.pose, hands.style)
    end
end

local function publishLowered(reason)
    if not published then return end

    published = nil
    TriggerServerEvent('dev_handsup:server:update', false, nil, nil, nil, reason)
    TriggerEvent('dev_handsup:lowered', reason)
end

--------------------------------------------------------------------------------
-- FIRST-TIME HINT
--------------------------------------------------------------------------------

local function hideHint()
    if not hintText then return end

    -- Only close it if it is still ours; another script may have replaced it.
    local open, text = lib.isTextUIOpen()
    if open and text == hintText then lib.hideTextUI() end
    hintText = nil
end

local function showHint()
    if not Config.Hint.enabled or GetResourceKvpInt('hint_seen') == 1 or lib.isTextUIOpen() then return end

    SetResourceKvpInt('hint_seen', 1)

    local text = locale('hint', Keys.label())
    hintText = text
    lib.showTextUI(text, { position = 'bottom-center', icon = 'hand' })

    SetTimeout(Config.Hint.duration, function()
        if hintText == text then hideHint() end
    end)
end

--------------------------------------------------------------------------------
-- GOING DOWN
--------------------------------------------------------------------------------

---The one place where a pose ends, whatever the reason was.
local function finish(loggedOut)
    newTicket()
    setPhase('down')
    hands.pose, hands.set, hands.base, hands.ctx = nil, nil, nil, nil
    Controls.finish(loggedOut)
    Engine.release(hands.ped)
    hideHint()
end

---Plays the exit animation, or just relaxes the arms if they were barely up.
local function playExit(ticket, fromPhase, fromPose, base)
    local ped = hands.ped
    local exit = base and base.exit

    local barelyUp = fromPhase == 'entering' and fromPose == 'handsup' and base and base.enter
        and Engine.isPlaying(ped, base.enter) and Engine.progress(ped, base.enter) < 0.5

    if fromPhase == 'paused' or barelyUp or not exit then
        Engine.blendOut(ped, 2.5)
        if sleep(ticket, Engine.blendMs(2.5)) then finish() end
        return
    end

    Engine.play(ped, exit, fromPose == 'behindhead' and { blendIn = Config.BehindHeadLowerBlend + 0.0 } or nil)
    if not sleep(ticket, Engine.timeFor(exit, exit.blendOut)) then return end

    Engine.blendOut(ped, exit.blendOut)
    if sleep(ticket, Engine.blendMs(exit.blendOut)) then finish() end
end

---@param reason string passed on to other scripts
---@param mode 'exit' | 'fade' | 'instant'
---@return boolean stopped false if hands were not up
local function stop(reason, mode)
    if hands.phase == 'down' then return false end
    if hands.phase == 'lowering' and mode ~= 'instant' then return false end

    debugPrint(('lowering hands: %s'):format(reason))

    local fromPhase, fromPose, base = hands.phase, hands.pose, hands.base
    local ticket = newTicket()

    setPhase('lowering')
    publishLowered(reason)

    -- Nothing has been played yet while a weapon is still being put away.
    if mode == 'instant' or fromPhase == 'preparing' then
        finish(reason == 'logout')
    elseif mode == 'fade' then
        Engine.blendOut(hands.ped, 4.0)
        CreateThread(function()
            if sleep(ticket, Engine.blendMs(4.0)) then finish() end
        end)
    else
        CreateThread(function()
            playExit(ticket, fromPhase, fromPose, base)
        end)
    end

    return true
end

--------------------------------------------------------------------------------
-- GOING UP AND CHANGING POSE
--------------------------------------------------------------------------------

---Plays parts one after another, each blending into the next, and ends in the idle.
local function playInto(ticket, parts, idle, idleOptions)
    local ped = hands.ped

    for i = 1, #parts do
        Engine.play(ped, parts[i])
        local following = parts[i + 1] or idle
        if not sleep(ticket, Engine.timeFor(parts[i], following.blendIn)) then return false end
    end

    Engine.play(ped, idle, idleOptions)
    setPhase('idle')
    hands.missed = 0
    return true
end

---Chooses animations for where the player is now and moves into the pose. Yields.
local function enterPose(ticket)
    local base = Engine.pick(Context.candidates(hands.ctx, hands.style))
    if hands.ticket ~= ticket then return end

    if not base then
        notify('no_animation', 'error')
        stop('no_animation', 'fade')
        return
    end

    local parts, set = {}, base
    if base.enter then parts[1] = base.enter end

    if hands.pose == 'behindhead' then
        local behind = Engine.pick(Registry.behindHead)
        if hands.ticket ~= ticket then return end

        if behind then
            set = behind
            if behind.enter then parts[#parts + 1] = behind.enter end
        else
            hands.pose = 'handsup'
        end
    end

    hands.base, hands.set = base, set
    setPhase('entering')
    publish()

    if playInto(ticket, parts, set.idle) then
        showHint()

        -- Have the next pose ready so that holding the key responds at once.
        if Context.allowsBehindHead(hands.ctx) then Engine.pick(Registry.behindHead) end
    end
end

---Switches between hands up and behind the head.
---@param style? string
---@return boolean ok, string? reason
local function changePose(pose, style)
    if hands.phase ~= 'idle' and hands.phase ~= 'entering' or not hands.set then return false, 'busy' end
    if hands.pose == pose then return true end

    if pose == 'behindhead' and not Context.allowsBehindHead(hands.ctx) then
        notify('behindhead_vehicle', 'inform')
        return false, 'vehicle'
    end

    local ticket = newTicket()

    CreateThread(function()
        local parts = {}

        if style and style ~= hands.style then
            local base = Engine.pick(Context.candidates(hands.ctx, style))
            if hands.ticket ~= ticket then return end

            hands.style = style
            hands.base = base or hands.base
        end

        if pose == 'behindhead' then
            local behind = Engine.pick(Registry.behindHead)
            if hands.ticket ~= ticket then return end

            if not behind then
                notify('no_animation', 'error')
                playInto(ticket, parts, hands.set.idle)
                return
            end

            hands.set = behind
            parts[1] = behind.enter
        else
            parts[1] = hands.set.exit
            hands.set = hands.base
        end

        hands.pose = pose
        setPhase('entering')
        publish()
        playInto(ticket, parts, hands.set.idle)
    end)

    return true
end

---Swaps the style of a pose that is already up.
local function changeStyle(style)
    if hands.style == style or hands.phase ~= 'idle' and hands.phase ~= 'entering' then return end

    hands.style = style

    local ticket = newTicket()

    CreateThread(function()
        local base = Engine.pick(Context.candidates(hands.ctx, style))
        if hands.ticket ~= ticket then return end

        local before = hands.set

        if base then
            hands.base = base
            if hands.pose == 'handsup' then hands.set = base end
        end

        -- Seated and behind the head look the same in every style: carry on from
        -- the same moment instead of starting the animation over.
        local phase = hands.set == before and Engine.isPlaying(hands.ped, before.idle)
            and Engine.progress(hands.ped, before.idle) or 0.0

        setPhase('entering')
        publish()
        playInto(ticket, {}, hands.set.idle, { blendIn = 2.0, phase = phase })
    end)
end

--------------------------------------------------------------------------------
-- SUPERVISION WHILE HANDS ARE UP
--------------------------------------------------------------------------------

local function hasTeleported(ped, ctx, time)
    local position = GetEntityCoords(ped)
    local speed = GetEntitySpeed(ctx and ctx.vehicle or ped)
    local last = hands.last

    hands.last = { position = position, speed = speed, time = time }
    if not last then return false end

    -- Allow for real travel, including a long frame at high speed.
    local seconds = (time - last.time) / 1000
    local travelled = math.max(speed, last.speed) * seconds * 1.5

    return #(position - last.position) > Config.TeleportDistance + travelled
end

---Follows the player in and out of vehicles.
---@return boolean settled true if nothing is changing
local function followContext(ped, time)
    local ctx = Context.read(ped)

    if not ctx then
        if hands.phase ~= 'paused' then
            -- Free the arms for the door, then pick the pose up again afterwards.
            newTicket()
            setPhase('paused')
            Engine.blendOut(ped, 3.0)
        elseif time - hands.phaseAt > PAUSE_LIMIT then
            stop('interrupted', 'fade')
        end

        return false
    end

    if hands.phase == 'paused' or ctx.key ~= hands.ctx.key then
        local refusal = Context.refusal(ctx)

        if refusal then
            notify(refusal, 'inform')
            stop('vehicle', 'fade')
            return false
        end

        hands.ctx = ctx
        setPhase('entering')
        if hands.pose == 'behindhead' and not Context.allowsBehindHead(ctx) then hands.pose = 'handsup' end

        local ticket = newTicket()

        CreateThread(function()
            enterPose(ticket)
        end)

        return false
    end

    if Context.needsControlsBack(ctx) then
        notify('vehicle_flying', 'inform')
        stop('vehicle', 'fade')
        return false
    end

    return true
end

---Puts the idle back if another script cleared it, but never fights over it.
local function keepPose(ped, time)
    if hands.phase ~= 'idle' then return end

    if Engine.isPlaying(ped, hands.set.idle) then
        hands.missed = 0
        return
    end

    hands.missed = hands.missed + 1
    if hands.missed < 2 or lib.progressActive() then return end

    if not hands.replayedAt or time - hands.replayedAt > 15000 then
        hands.replayedAt = time
        hands.replays = 0
    end

    hands.replays = hands.replays + 1
    hands.missed = 0

    if hands.replays > MAX_REPLAYS then
        stop('interrupted', 'fade')
    else
        Engine.play(ped, hands.set.idle)
    end
end

local function supervise(ped, time)
    local problem = Guards.body(ped, false)

    if problem == 'falling' then
        hands.falling = (hands.falling or 0) + 1
        if hands.falling < FALL_CHECKS then return end
    else
        hands.falling = 0
    end

    if problem then
        stop(problem, 'instant')
        return
    end

    if hasTeleported(ped, hands.ctx, time) then
        stop('teleport', 'instant')
        return
    end

    if hands.phase ~= 'idle' and hands.phase ~= 'paused' and time - hands.phaseAt > STUCK_LIMIT then
        stop('interrupted', 'instant')
        return
    end

    if isUp() and hands.set and followContext(ped, time) then
        keepPose(ped, time)
    end
end

local function frame()
    local ped = PlayerPedId()

    if ped ~= hands.ped then
        stop('ped_changed', 'instant')
        return
    end

    Controls.frame(ped, hands.ctx)

    local time = GetGameTimer()

    if time >= hands.nextCheck then
        hands.nextCheck = time + CHECK_INTERVAL
        supervise(ped, time)
    end
end

---The only per-frame thread, alive from the first press until hands are down.
local function startLoop()
    if hands.looping then return end
    hands.looping = true

    CreateThread(function()
        while hands.phase ~= 'down' do
            local ok, problem = pcall(frame)

            if not ok then
                -- Whatever went wrong, the player must get their controls back.
                lib.print.error(('hands up stopped after an error: %s'):format(problem))
                hands.looping = false
                pcall(publishLowered, 'error')
                pcall(finish)
                setPhase('down')
                Controls.finish()
                return
            end

            Wait(0)
        end

        hands.looping = false
    end)
end

--------------------------------------------------------------------------------
-- RAISING
--------------------------------------------------------------------------------

---@return table? context, string? reason, boolean? tellPlayer
local function checkRaise(ped)
    local reason = Guards.body(ped, true)
    if reason then return nil, reason, false end

    local ctx = Context.read(ped)
    if not ctx then return nil, 'changing seat', false end

    reason = Context.refusal(ctx)
    if reason then return nil, reason, true end

    return ctx
end

---@param pose 'handsup' | 'behindhead'
---@return boolean ok, string? reason, boolean? tellPlayer
local function raise(pose, style)
    local ped = PlayerPedId()
    local ctx, reason, tellPlayer = checkRaise(ped)
    if not ctx then return false, reason, tellPlayer end

    local ticket = newTicket()

    setPhase('preparing')
    hands.ped = ped
    hands.ctx = ctx
    hands.style = style
    hands.pose = pose == 'behindhead' and Context.allowsBehindHead(ctx) and 'behindhead' or 'handsup'
    hands.base, hands.set = nil, nil
    hands.last, hands.replayedAt = nil, nil
    hands.falling, hands.nextCheck = 0, 0

    Controls.begin(ped)
    startLoop()

    CreateThread(function()
        local empty = Controls.putWeaponAway(ped, function()
            return hands.ticket == ticket
        end)

        if hands.ticket ~= ticket then return end

        if not empty then
            notify('weapon_failed', 'error')
            stop('weapon', 'instant')
            return
        end

        -- Holstering takes a moment, so ask everything again.
        local current, why, tell = checkRaise(ped)

        if not current then
            if tell then notify(why, 'inform') end
            stop('interrupted', 'instant')
            return
        end

        hands.ctx = current
        enterPose(ticket)
    end)

    return true
end

--------------------------------------------------------------------------------
-- THE KEY
--------------------------------------------------------------------------------

local function togglePose()
    if hands.phase == 'preparing' then return end
    changePose(hands.pose == 'behindhead' and 'handsup' or 'behindhead')
end

local function onPress()
    local press = { down = true, at = GetGameTimer() }
    currentPress = press

    if Preview.isActive() then
        Preview.stop()
        return
    end

    local ignored = Guards.input()
    if not ignored and press.at < cooldownUntil then ignored = 'cooldown' end

    if ignored then
        debugPrint(('key ignored: %s'):format(ignored))
        return
    end

    local function isDown()
        return press.down and currentPress == press
    end

    -- Hands are up: a tap lowers them, a hold changes the pose.
    if hands.phase ~= 'down' and hands.phase ~= 'lowering' then
        CreateThread(function()
            Wait(0)

            if Guards.menuApiOpen() then
                debugPrint('key ignored: vMenu')
                return
            end

            while isDown() do
                if GetGameTimer() - press.at >= Config.HoldTime then
                    cooldownUntil = GetGameTimer() + Config.Cooldown
                    togglePose()
                    return
                end

                Wait(0)
            end

            -- A newer press means this one's release was never seen.
            if currentPress ~= press then return end

            cooldownUntil = GetGameTimer() + Config.Cooldown
            stop('player', 'exit')
        end)

        return
    end

    -- Hands are down: raise them at once. Keeping the key held does nothing more.
    local ped = PlayerPedId()
    local ctx, reason, tellPlayer = checkRaise(ped)

    if not ctx then
        debugPrint(('cannot raise hands: %s'):format(reason))
        if tellPlayer then notify(reason, 'inform') end
        return
    end

    if ctx.vehicle then
        if #Keys.shared() > 0 and Context.gameNeedsKey(ctx) then
            debugPrint('key left to the game in this vehicle')
            return
        end

        Controls.suppressGameKey(isDown)
    end

    CreateThread(function()
        Wait(0)

        if Guards.menuApiOpen() then
            debugPrint('key ignored: vMenu')
            return
        end

        -- An export may have raised them during that frame.
        if hands.phase ~= 'down' and hands.phase ~= 'lowering' then return end

        cooldownUntil = GetGameTimer() + Config.Cooldown

        local ok, why, tell = raise('handsup', savedStyle())
        if not ok and tell then notify(why, 'inform') end
    end)
end

local function onRelease()
    if currentPress then currentPress.down = false end
end

RegisterCommand('+' .. Keys.command, onPress, false)
RegisterCommand('-' .. Keys.command, onRelease, false)
RegisterKeyMapping('+' .. Keys.command, locale('keybind'), 'keyboard', Config.Key)

--------------------------------------------------------------------------------
-- /handsupstyle
--------------------------------------------------------------------------------

local function styleName(style)
    return locale('style_' .. style)
end

local function chooseStyle(style)
    SetResourceKvp('style', style)
    changeStyle(style)
    notify('style_saved', 'success', styleName(style))
end

local function openStyleMenu()
    local current = savedStyle()
    local options = {}

    for i = 1, #Config.StyleOrder do
        local style = Config.StyleOrder[i]

        options[i] = {
            title = styleName(style),
            description = locale('style_' .. style .. '_info'),
            icon = style == current and 'circle-check' or 'circle',
            onSelect = function()
                chooseStyle(style)
            end
        }
    end

    lib.registerContext({ id = 'dev_handsup_styles', title = locale('style_menu'), options = options })
    lib.showContext('dev_handsup_styles')
end

RegisterCommand('handsupstyle', function(_, args)
    local style = args[1] and args[1]:lower()

    if not style then
        openStyleMenu()
    elseif Registry.styles[style] then
        chooseStyle(style)
    else
        notify('style_unknown', 'error', table.concat(Config.StyleOrder, ', '))
    end
end, false)

CreateThread(function()
    TriggerEvent('chat:addSuggestion', '/handsupstyle', locale('style_help'), {
        { name = 'style', help = table.concat(Config.StyleOrder, ' / ') }
    })

    -- FiveM lists both halves of a key binding as chat commands. Hide them.
    Wait(1000)
    TriggerEvent('chat:removeSuggestion', '/+' .. Keys.command)
    TriggerEvent('chat:removeSuggestion', '/-' .. Keys.command)
end)

--------------------------------------------------------------------------------
-- FOR OTHER SCRIPTS
--------------------------------------------------------------------------------

---@param pose? 'handsup' | 'behindhead' defaults to 'handsup'
---@param style? string defaults to the player's own choice
---@return boolean accepted, string? reason
local function setHandsUp(pose, style)
    pose = pose or 'handsup'
    if pose ~= 'handsup' and pose ~= 'behindhead' then return false, 'unknown pose' end
    if style ~= nil and not Registry.styles[style] then return false, 'unknown style' end

    if Preview.isActive() then Preview.stop(true) end

    if isUp() then
        if hands.pose ~= pose then return changePose(pose, style) end
        if style then changeStyle(style) end
        return true
    end

    if hands.phase == 'preparing' then return false, 'busy' end

    local ok, reason = raise(pose, style or savedStyle())
    return ok, reason
end

---@param instant? boolean skip the exit animation
---@return boolean lowered false if hands were not up
local function clearHandsUp(instant)
    return stop('script', instant and 'instant' or 'exit')
end

exports('isHandsUp', isUp)
exports('setHandsUp', setHandsUp)
exports('clearHandsUp', clearHandsUp)
exports('getPose', function()
    return isUp() and hands.pose or nil
end)

RegisterNetEvent('dev_handsup:client:set', setHandsUp)
RegisterNetEvent('dev_handsup:client:clear', clearHandsUp)

-- Used by the preview, which must not overlap with the real thing.
Hands = {
    isActive = function()
        return hands.phase ~= 'down'
    end,
    lowerNow = function()
        stop('script', 'instant')
    end
}

--------------------------------------------------------------------------------
-- PLAYERS WHO COME INTO RANGE LATER
--------------------------------------------------------------------------------

---Another player's hands are up. Check once that this game can see it.
RegisterNetEvent('dev_handsup:client:verify', function(owner)
    Wait(Config.Sync.checkDelay)

    local player = GetPlayerFromServerId(owner)
    if player == -1 then return end

    local ped = GetPlayerPed(player)
    local state = Player(owner).state[STATE_KEY]
    local set = state and Registry.sets[state.set]
    if ped == 0 or not set or not DoesEntityExist(ped) then return end

    for _, part in ipairs({ set.idle, set.enter }) do
        if Engine.isPlaying(ped, part) then return end
    end

    TriggerServerEvent('dev_handsup:server:requestRefresh', owner)
end)

---Someone could not see our pose. Restarting the idle from where it already is
---sends it out again without any visible change here.
RegisterNetEvent('dev_handsup:client:refresh', function()
    if hands.phase ~= 'idle' then return end

    local idle = hands.set.idle
    if not Engine.isPlaying(hands.ped, idle) then return end

    Engine.play(hands.ped, idle, { phase = Engine.progress(hands.ped, idle) })
end)

--------------------------------------------------------------------------------
-- CHARACTER SWITCH AND SHUTDOWN
--------------------------------------------------------------------------------

local function onLogout()
    if Preview.isActive() then Preview.stop(true) end
    stop('logout', 'instant')
end

AddEventHandler('ox:playerLogout', onLogout)
RegisterNetEvent('ox:startCharacterSelect', onLogout)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource then return end
    if Preview.isActive() then Preview.stop(true) end

    stop('resource_stop', 'instant')
end)
