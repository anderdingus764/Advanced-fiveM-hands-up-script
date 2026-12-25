--[[
    /handsuptest - steps through every pose with its name on screen, so that the
    best ones can be chosen for config.lua. The server decides who may use it.
    Other scripts are not told about these poses, so nobody can be robbed or
    arrested because of a preview.
]]

Preview = {}

local KEY_PREVIOUS, KEY_NEXT, KEY_REPLAY, KEY_STOP = 174, 175, 191, 194

local session -- the running preview, or nil

function Preview.isActive()
    return session ~= nil
end

---@param instant? boolean
function Preview.stop(instant)
    local current = session
    if not current then return end

    session = nil
    lib.hideTextUI()

    if instant then
        Controls.finish()
        Engine.release(current.ped)
        return
    end

    Engine.blendOut(current.ped, 3.0)

    CreateThread(function()
        Wait(Engine.blendMs(3.0))

        -- Another preview or a real pose may have started in the meantime.
        if session or Hands.isActive() then return end
        Controls.finish()
        Engine.release(current.ped)
    end)
end

local function notify(key, kind)
    lib.notify({ id = 'dev_handsup', description = locale(key), type = kind, duration = 4000 })
end

---@return table[] entries { set, pose, position }
local function buildList(ctx, filter)
    local entries = {}

    local function add(pose, ids)
        if filter and filter ~= pose then return end

        for i = 1, #ids do
            entries[#entries + 1] = { set = Registry.sets[ids[i]], pose = pose, position = i }
        end
    end

    if ctx.vehicle and not Context.usesStyle(ctx) then
        -- The hands up styles are not used in this seat, so show what is.
        add('seated', Context.candidates(ctx, Registry.validStyle()))
        return entries
    end

    for i = 1, #Config.StyleOrder do
        add(Config.StyleOrder[i], Registry.styles[Config.StyleOrder[i]])
    end

    add('behindhead', Registry.behindHead)
    return entries
end

local function describe(entry, index, total, inUse)
    local set = entry.set
    local status

    if not entry.usable then
        status = locale('test_missing')
    elseif inUse then
        status = locale('test_in_use')
    else
        status = locale('test_fallback', entry.position - 1)
    end

    local clips = {}

    for _, name in ipairs({ 'enter', 'idle', 'exit' }) do
        if set[name] then clips[#clips + 1] = set[name].clip end
    end

    local lines = {
        ('**%d / %d - %s**'):format(index, total, locale('pose_' .. entry.pose)),
        set.label,
        ('%s - %s'):format(set.id, status),
        set.idle.dict,
        table.concat(clips, ' > ')
    }

    if set.oxSteal then lines[#lines + 1] = locale('test_steal') end
    lines[#lines + 1] = locale('test_keys')

    return table.concat(lines, '  \n')
end

---The first usable entry of each pose is the one players will see.
local function isInUse(entries, index)
    local entry = entries[index]
    if not entry.usable then return false end

    for i = 1, index - 1 do
        if entries[i].pose == entry.pose and entries[i].usable then return false end
    end

    return true
end

local function printList(entries)
    print('dev_handsup - available poses:')

    for i = 1, #entries do
        local entry = entries[i]
        local set = entry.set

        print(('  %-14s %-9s %s / %s%s'):format(
            set.id,
            entry.usable and (isInUse(entries, i) and 'IN USE' or 'fallback') or 'MISSING',
            set.idle.dict, set.idle.clip,
            set.oxSteal and ' (robbable through ox_inventory /steal)' or ''
        ))
    end
end

---Waits while still allowing the keys to work. Returns the step to take, if any.
local function waitForStep(current, ms)
    local untilTime = ms and GetGameTimer() + ms

    while session == current do
        if IsControlJustPressed(0, KEY_NEXT) then return 1 end
        if IsControlJustPressed(0, KEY_PREVIOUS) then return -1 end
        if IsControlJustPressed(0, KEY_REPLAY) then return 0 end
        if untilTime and GetGameTimer() >= untilTime then return nil end
        Wait(0)
    end
end

local function run(current, entries, automatic)
    local index = 1

    while session == current do
        local entry = entries[index]
        local set = entry.set
        local step

        lib.showTextUI(describe(entry, index, #entries, isInUse(entries, index)), { position = 'left-center' })

        if entry.usable then
            -- Behind the head is always reached from hands up, so show it that way.
            local lead = entry.pose == 'behindhead' and current.lead or nil

            if lead and lead.enter then
                Engine.play(current.ped, lead.enter)
                step = waitForStep(current, Engine.timeFor(lead.enter, (set.enter or set.idle).blendIn))
            end

            if not step and set.enter then
                Engine.play(current.ped, set.enter)
                step = waitForStep(current, Engine.timeFor(set.enter, set.idle.blendIn))
            end

            if session ~= current then return end

            if not step then
                Engine.play(current.ped, set.idle)
                step = waitForStep(current, automatic and Config.TestAutoTime)
            end

            if session ~= current then return end

            local exit = set.exit or lead and lead.exit

            if exit then
                Engine.play(current.ped, exit)
                Wait(Engine.timeFor(exit, exit.blendOut))
            end

            if session ~= current then return end
            Engine.blendOut(current.ped, 3.0)
            Wait(Engine.blendMs(3.0))
        else
            step = waitForStep(current, automatic and 1500)
        end

        if session ~= current then return end

        -- Running out of time in automatic mode counts as "next".
        index = index + (step or 1)

        if index > #entries then
            if automatic then
                Preview.stop()
                return
            end

            index = 1
        elseif index < 1 then
            index = #entries
        end
    end
end

---Blocks the same controls as the real pose and ends the preview if anything happens.
local function supervise(current)
    while session == current do
        local ped = PlayerPedId()
        local ctx = Context.read(ped)

        if ped ~= current.ped or Guards.body(ped, false) or not ctx or ctx.key ~= current.ctx.key then
            Preview.stop()
            return
        end

        Controls.frame(ped, ctx)
        if IsControlJustPressed(0, KEY_STOP) then
            Preview.stop()
            return
        end

        Wait(0)
    end
end

local function start(filter, automatic)
    Hands.lowerNow()

    Preview.stop(true)

    local ped = PlayerPedId()
    local ctx = Context.read(ped)

    if Guards.body(ped, true) or not ctx then
        notify('test_unavailable', 'error')
        return
    end

    local refusal = Context.refusal(ctx)

    if refusal then
        notify(refusal, 'inform')
        return
    end

    local entries = buildList(ctx, filter)

    if #entries == 0 then
        notify('test_nothing', 'inform')
        return
    end

    local current = { ped = ped, ctx = ctx }
    session = current

    Controls.begin(ped)

    CreateThread(function()
        supervise(current)
    end)

    local empty = Controls.putWeaponAway(ped, function()
        return session == current
    end)

    if session ~= current then return end

    if not empty then
        notify('weapon_failed', 'error')
        Preview.stop(true)
        return
    end

    for i = 1, #entries do
        entries[i].usable = Engine.prepare(entries[i].set)
        if session ~= current then return end
    end

    current.lead = Engine.pick(Registry.styles[Registry.validStyle(GetResourceKvpString('style'))])
    if session ~= current then return end

    printList(entries)
    run(current, entries, automatic)
end

RegisterNetEvent('dev_handsup:client:test', function(action)
    if action == 'stop' then
        Preview.stop()
    elseif action == 'auto' then
        start(nil, true)
    elseif action and action ~= 'all' then
        start(action, false)
    else
        start(nil, false)
    end
end)
