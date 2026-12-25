--[[
    Everything that takes control away from the player and gives it back:
    the key binding, blocked controls, walking speed and weapons.
]]

Controls = {}
Keys = {}

--------------------------------------------------------------------------------
-- KEY BINDING
--------------------------------------------------------------------------------

Keys.command = 'dev_handsup'

-- Everything GTA binds to X inside a vehicle.
local GAME_X_CONTROLS = {
    73,  -- duck
    105, -- drop projectile
    120, -- duck (aircraft)
    337, -- hydraulics
    345, -- melee (motorcycle)
    354, -- wings (Oppressor)
    357  -- transform (Deluxo, Stromberg)
}

local BINDING = joaat('+' .. Keys.command) | 0x80000000

local function buttonOf(control)
    return GetControlInstructionalButton(0, control, true)
end

---@return string the key this player really uses, for display
function Keys.label()
    local button = buttonOf(BINDING)
    return type(button) == 'string' and button:match('^t_(.+)$') or Config.Key
end

---GTA vehicle controls that sit on the same key as ours, so that a player who
---has moved hands up to another key keeps duck, hydraulics and the rest on X.
function Keys.shared()
    local ours = buttonOf(BINDING)
    if ours == 't_X' then return GAME_X_CONTROLS end

    local same = {}

    for i = 1, #GAME_X_CONTROLS do
        if buttonOf(GAME_X_CONTROLS[i]) == ours then same[#same + 1] = GAME_X_CONTROLS[i] end
    end

    return same
end

--------------------------------------------------------------------------------
-- BLOCKED CONTROLS
--------------------------------------------------------------------------------

local GROUPS = {
    aiming = { 25, 50, 68, 91 },
    shooting = { 24, 47, 53, 54, 58, 69, 70, 92, 114, 257, 331 },
    melee = { 140, 141, 142, 143, 263, 264, 345, 346, 347 },
    reloading = { 45 },
    weaponSwitching = { 12, 13, 14, 15, 16, 17, 37, 99, 100, 115, 116, 157, 158, 159, 160, 161, 162, 163, 164, 165, 261, 262 },
    jumping = { 22 },
    climbing = { 22 },
    sprinting = { 21 },
    cover = { 44 },
    enterExitVehicle = { 23, 75 }
}

local DRIVING = {
    59, 60, 61, 62, 63, 64,                    -- steering and leaning
    71, 72, 73, 76, 86,                        -- throttle, brake, duck, handbrake, horn
    87, 88, 89, 90,                            -- aircraft throttle and yaw
    107, 108, 109, 110, 111, 112, 119,         -- aircraft roll, pitch, vertical flight
    123, 124, 125, 126, 127, 128, 129, 130,    -- submersibles
    131, 132, 133, 134,
    136, 137, 138, 139,                        -- bicycles
    102, 278, 279, 280, 281,
    337, 338, 339, 340, 341, 342, 343,         -- hydraulics
    350, 351, 352, 353, 354, 355, 356, 357     -- special vehicle functions
}

-- Ducking makes no sense with raised hands, whoever is driving.
local ALWAYS = { 73, 105, 120 }

local blocked, blockedDriving = {}, {}

do
    local seen = {}

    local function add(list)
        for i = 1, #list do
            if not seen[list[i]] then
                seen[list[i]] = true
                blocked[#blocked + 1] = list[i]
            end
        end
    end

    add(ALWAYS)

    for name, list in pairs(GROUPS) do
        if Config.Restrictions[name] then add(list) end
    end

    if Config.Restrictions.driving then
        for i = 1, #DRIVING do
            if not seen[DRIVING[i]] then blockedDriving[#blockedDriving + 1] = DRIVING[i] end
        end
    end
end

local function disable(list)
    for i = 1, #list do
        DisableControlAction(0, list[i], true)
    end
end

---Runs every frame, but only while hands are up.
function Controls.frame(ped, ctx)
    disable(blocked)

    if Config.Restrictions.shooting then
        DisablePlayerFiring(PlayerId(), true)
    end

    if ctx and ctx.vehicle then
        if ctx.driver then disable(blockedDriving) end
    else
        SetPedMaxMoveBlendRatio(ped, Config.WalkSpeed + 0.0)
    end
end

---Stops GTA from acting on the same key press, for as long as `isDown` says so.
---@param isDown fun(): boolean
function Controls.suppressGameKey(isDown)
    local list = Keys.shared()
    if #list == 0 then return end

    disable(list)

    CreateThread(function()
        local giveUpAt = GetGameTimer() + 10000

        while isDown() and GetGameTimer() < giveUpAt do
            disable(list)
            Wait(0)
        end
    end)
end

--------------------------------------------------------------------------------
-- WEAPONS AND LASTING CHANGES
--------------------------------------------------------------------------------

local LADDERS_DISABLED = 146 -- CPED_CONFIG_FLAG_DisableLadderClimbing
local UNARMED = joaat('WEAPON_UNARMED')

local lockedWeapons, lockedHotkeys = false, false
local ladderPed

local function setPlayerState(key, value)
    LocalPlayer.state:set(key, value, false)
end

---Applies the changes that last longer than one frame. Safe to call repeatedly.
function Controls.begin(ped)
    local state = LocalPlayer.state

    -- Setting this to false is ox_inventory's own switch: it holsters the current
    -- weapon, saves its ammo and refuses to draw another. Only ever undo our own
    -- change, in case another script has already switched it off.
    if Config.Restrictions.weaponSwitching and not lockedWeapons and state.canUseWeapons then
        lockedWeapons = true
        setPlayerState('canUseWeapons', false)
    end

    if Config.Restrictions.itemHotkeys and not lockedHotkeys and state.invHotkeys then
        lockedHotkeys = true
        setPlayerState('invHotkeys', false)
    end

    if Config.Restrictions.climbing and ladderPed ~= ped then
        ladderPed = ped
        SetPedConfigFlag(ped, LADDERS_DISABLED, true)
    end
end

---Undoes everything from Controls.begin. Safe to call repeatedly.
---@param loggedOut? boolean ox_inventory resets its own switches at the next login
function Controls.finish(loggedOut)
    local restore = not loggedOut and not Guards.isCuffed(PlayerPedId())

    -- A cuff script that took over in the meantime wants weapons to stay blocked.
    if lockedWeapons then
        lockedWeapons = false
        if restore then setPlayerState('canUseWeapons', true) end
    end

    if lockedHotkeys then
        lockedHotkeys = false
        if restore then setPlayerState('invHotkeys', true) end
    end

    if ladderPed then
        if DoesEntityExist(ladderPed) then SetPedConfigFlag(ladderPed, LADDERS_DISABLED, false) end
        ladderPed = nil
    end
end

local function heldWeapon()
    if GetResourceState('ox_inventory') ~= 'started' then return nil end

    local ok, weapon = pcall(function()
        return exports.ox_inventory:getCurrentWeapon()
    end)

    return ok and weapon or nil
end

---Waits until ox_inventory has finished holstering. The item is never removed
---and ox_inventory saves the ammo itself. Yields.
---@param stillWanted fun(): boolean
---@return boolean empty true once both hands are free
function Controls.putWeaponAway(ped, stillWanted)
    if heldWeapon() then
        local started = GetGameTimer()
        local asked = false

        -- With weaponSwitching allowed in the config, nothing has asked yet.
        if not lockedWeapons then
            asked = true
            TriggerEvent('ox_inventory:disarm')
        end

        while heldWeapon() do
            Wait(50)
            if not stillWanted() then return false end

            local waited = GetGameTimer() - started
            if waited > Config.HolsterTimeout then return false end

            if not asked and waited > Config.HolsterTimeout / 2 then
                asked = true
                TriggerEvent('ox_inventory:disarm', true)
            end
        end
    end

    -- A weapon that ox_inventory does not manage: hold nothing, but keep the weapon.
    if (GetSelectedPedWeapon(ped) & 0xFFFFFFFF) ~= (UNARMED & 0xFFFFFFFF) then
        SetCurrentPedWeapon(ped, UNARMED, true)
    end

    return true
end
