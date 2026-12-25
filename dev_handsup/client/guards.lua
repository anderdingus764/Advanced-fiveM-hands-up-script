--[[
    Read-only questions about the player: may the key be used, is the body able
    to do this, and what kind of seat are they in. Nothing here changes anything.
]]

Guards = {}
Context = {}

--------------------------------------------------------------------------------
-- KEY INPUT
--------------------------------------------------------------------------------

local KEYBOARD_EDITING = 0

---@return string? reason why the key should be ignored right now
function Guards.input()
    if IsPauseMenuActive() then return 'pause menu' end
    if IsNuiFocused() then return 'typing or a menu has focus' end
    if UpdateOnscreenKeyboard() == KEYBOARD_EDITING then return 'text box' end

    local state = LocalPlayer.state

    -- invBusy also covers the frame in which X has just cancelled an ox_lib progress bar.
    if state.invOpen then return 'inventory open' end
    if state.invBusy then return 'inventory busy' end
    if lib.progressActive() then return 'progress bar' end

    if Config.IgnoreWhenOpen.oxMenus and (lib.getOpenMenu() or lib.getOpenContextMenu()) then
        return 'ox_lib menu'
    end
end

---vMenu offers no way to ask whether it is open. While it is, MenuAPI switches
---off this unusual combination of phone and interaction menu controls every
---frame, so that is what is checked. Only meaningful after a Wait(0).
function Guards.menuApiOpen()
    if not Config.IgnoreWhenOpen.vMenu then return false end

    return not IsControlEnabled(0, 244) -- interaction menu
        and not IsControlEnabled(0, 177) -- phone cancel
        and not IsControlEnabled(0, 173) -- phone down
end

--------------------------------------------------------------------------------
-- BODY
--------------------------------------------------------------------------------

local TASK_CLIMB_LADDER = 1
local TASK_EXIT_VEHICLE = 2
local TASK_SEAT_SHUFFLE = 165

function Guards.isCuffed(ped)
    if IsPedCuffed(ped) then return true end

    local state = LocalPlayer.state

    for i = 1, #Config.CuffStates do
        if state[Config.CuffStates[i]] then return true end
    end

    return false
end

---@param starting boolean true when hands are about to go up, which is stricter
---@return string? reason
function Guards.body(ped, starting)
    local state = LocalPlayer.state

    -- ox_core revives the ped to play its own death pose, so its flag matters too.
    if state.isDead or state.dead or IsEntityDead(ped) or IsPedFatallyInjured(ped) then return 'dead' end
    if IsPedRagdoll(ped) then return 'ragdoll' end
    if IsPedSwimming(ped) or IsPedSwimmingUnderWater(ped) then return 'swimming' end
    if IsPedInParachuteFreeFall(ped) or GetPedParachuteState(ped) > 0 then return 'parachuting' end
    if IsPedClimbing(ped) or IsPedVaulting(ped) or GetIsTaskActive(ped, TASK_CLIMB_LADDER) then return 'climbing' end
    if IsPedFalling(ped) then return 'falling' end
    if IsCutsceneActive() or IsPlayerSwitchInProgress() then return 'cutscene' end
    if Guards.isCuffed(ped) then return 'cuffed' end

    if starting then
        if IsPedJumping(ped) then return 'jumping' end
        if IsPedGettingUp(ped) or IsPedBeingStunned(ped, 0) then return 'getting up' end
        if NetworkIsInSpectatorMode() or IsScreenFadedOut() then return 'not in control' end
    end
end

--------------------------------------------------------------------------------
-- WHERE THE PLAYER IS
--------------------------------------------------------------------------------

local ON_FOOT = { key = 'foot', kind = 'foot' }

local CLASS_BOAT = 14
local HYDRAULICS_MOD = 38

local lowClasses, keyModels = {}, {}

for i = 1, #Config.LowVehicleClasses do
    lowClasses[Config.LowVehicleClasses[i]] = true
end

for i = 1, #Config.LeaveKeyToGame.models do
    -- Normalised to unsigned, because natives may return either form of a hash.
    keyModels[joaat(Config.LeaveKeyToGame.models[i]) & 0xFFFFFFFF] = true
end

local function vehicleKind(vehicle, model)
    if IsThisModelABicycle(model) then return 'bicycle' end
    if IsThisModelAJetski(model) or IsThisModelABoat(model) then return 'boat' end
    if IsThisModelAQuadbike(model) or IsThisModelAnAmphibiousQuadbike(model) then return 'quad' end
    if IsThisModelABike(model) then return 'motorcycle' end
    if IsThisModelAHeli(model) then return 'helicopter' end
    if IsThisModelAPlane(model) then return 'plane' end
    if GetVehicleClass(vehicle) == CLASS_BOAT then return 'boat' end -- submarines
    return 'car'
end

local function findSeat(ped, vehicle, model)
    for seat = -1, GetVehicleModelNumberOfSeats(model) - 2 do
        if GetPedInVehicleSeat(vehicle, seat) == ped then return seat end
    end
end

---@return table? context nil while the player is getting in, getting out or changing seat
function Context.read(ped)
    if GetVehiclePedIsTryingToEnter(ped) ~= 0
        or IsPedGettingIntoAVehicle(ped)
        or GetIsTaskActive(ped, TASK_EXIT_VEHICLE)
        or GetIsTaskActive(ped, TASK_SEAT_SHUFFLE) then
        return nil
    end

    local vehicle = GetVehiclePedIsIn(ped, false)
    if vehicle == 0 then return ON_FOOT end

    local model = GetEntityModel(vehicle)
    local seat = findSeat(ped, vehicle, model)
    if not seat then return nil end

    return {
        key = ('%d:%d'):format(vehicle, seat),
        kind = vehicleKind(vehicle, model),
        vehicle = vehicle,
        model = model,
        seat = seat,
        driver = seat == -1
    }
end

function Context.rule(ctx)
    return Config.Vehicles[ctx.kind]
end

---@return string? localeKey why the pose is not allowed in this seat right now
function Context.refusal(ctx)
    local rule = Context.rule(ctx)
    if not rule then return nil end

    -- A gunner's hands belong to the turret.
    if IsTurretSeat(ctx.vehicle, ctx.seat) then return 'vehicle_blocked' end

    if not ctx.driver then
        return not rule.passenger and 'vehicle_blocked' or nil
    end

    if not rule.driver then return 'vehicle_blocked' end
    if rule.grounded and IsEntityInAir(ctx.vehicle) then return 'vehicle_flying' end
    if rule.maxSpeed and GetEntitySpeed(ctx.vehicle) * 3.6 > rule.maxSpeed then return 'vehicle_moving' end
end

---True when a pilot has left the ground with hands up and needs the controls back.
function Context.needsControlsBack(ctx)
    local rule = Context.rule(ctx)
    return ctx.driver and rule and rule.grounded and IsEntityInAir(ctx.vehicle)
end

function Context.allowsBehindHead(ctx)
    local rule = Context.rule(ctx)
    return not rule or rule.behindHead == true
end

---True when the hands up style is visible here, false when the shared seated pose is.
function Context.usesStyle(ctx)
    local rule = Context.rule(ctx)
    return not rule or rule.pose == 'style'
end

---@return string[] ids animation entries that suit this place, best first
function Context.candidates(ctx, style)
    if Context.usesStyle(ctx) then return Registry.styles[style] end

    local side

    if ctx.seat == -1 then
        side = 'ds'
    elseif ctx.seat == 0 then
        side = 'ps'
    else
        side = ctx.seat % 2 == 1 and 'rds' or 'rps'
    end

    return Registry.forSeat(side, lowClasses[GetVehicleClass(ctx.vehicle)] == true)
end

---Vehicles in which GTA needs X for something more important than ducking.
function Context.gameNeedsKey(ctx)
    if not ctx.driver then return false end
    if keyModels[ctx.model & 0xFFFFFFFF] then return true end

    return Config.LeaveKeyToGame.hydraulics and GetVehicleMod(ctx.vehicle, HYDRAULICS_MOD) ~= -1
end
