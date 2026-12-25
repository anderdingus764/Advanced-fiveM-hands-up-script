--[[
    dev_handsup - configuration

    Everything you are likely to change is in this file.
    Restart the resource after saving.
]]

Config = {}

-- Prints to the F8 console why an X press was ignored. Useful while testing.
Config.Debug = false

--------------------------------------------------------------------------------
-- KEY
--------------------------------------------------------------------------------

-- Default key. FiveM remembers it per player, so changing it here only affects
-- players who have never joined with this resource running. Everyone can rebind
-- it in Settings > Key Bindings > FiveM.
Config.Key = 'X'

-- How long X must be held, with hands up, to switch to or from behind the head.
Config.HoldTime = 500 -- milliseconds

-- Presses closer together than this are ignored, so spamming cannot glitch the arms.
Config.Cooldown = 750 -- milliseconds

-- Ignore the key while one of these is open. Chat, the pause menu, text boxes
-- and ox_inventory are always respected.
Config.IgnoreWhenOpen = {
    oxMenus = true, -- ox_lib menus and context menus
    vMenu = true    -- vMenu, and any other menu built on MenuAPI
}

-- GTA itself uses X in some vehicles. In these, the DRIVER's X is left to the
-- game. Those drivers can rebind hands up to another key and use both.
Config.LeaveKeyToGame = {
    hydraulics = true, -- any lowrider that has hydraulics fitted
    models = { 'deluxo', 'stromberg', 'toreador', 'oppressor', 'oppressor2' }
}

--------------------------------------------------------------------------------
-- MOVEMENT AND RESTRICTIONS (only active while hands are up)
--------------------------------------------------------------------------------

-- 1.0 is a normal walk, 2.0 is a jog. Lower values give a slower walk.
Config.WalkSpeed = 1.0

-- Set any of these to false to allow that action while hands are up.
Config.Restrictions = {
    aiming = true,
    shooting = true,
    melee = true,
    reloading = true,
    weaponSwitching = true, -- also stops ox_inventory from drawing a weapon
    itemHotkeys = true,     -- ox_inventory hotbar keys 1 to 5
    jumping = true,         -- GTA uses one key for jumping and climbing,
    climbing = true,        -- so blocking either one blocks both. Also blocks ladders
    sprinting = true,
    cover = true,
    driving = true,         -- throttle, brake, steering, handbrake and horn. The engine
                            -- stays on and the vehicle coasts to a stop
    enterExitVehicle = false -- false = players can still get in and out (the pose follows)
}

-- How long to wait for ox_inventory to put a weapon away before giving up.
Config.HolsterTimeout = 4000 -- milliseconds

--------------------------------------------------------------------------------
-- SAFETY
--------------------------------------------------------------------------------

-- Moving further than this in one instant counts as a teleport and lowers the hands.
Config.TeleportDistance = 25.0 -- metres

-- GTA's own handcuffed flag is always checked. If your future cuff script stores
-- its status in a player state bag, add the name here.
Config.CuffStates = { 'isCuffed', 'cuffed', 'handcuffed' }

--------------------------------------------------------------------------------
-- VEHICLES
--------------------------------------------------------------------------------
--[[
    pose        'seated' = compact in-car pose that stays below the roof
                'style'  = the player's own hands up style (open vehicles)
    driver      may the driver raise their hands?
    passenger   may passengers raise their hands?
    behindHead  may they hold X for hands behind the head?
    maxSpeed    km/h. Above this the DRIVER is refused, so nobody loses control
                of something that needs balancing or flying. false = no limit
    grounded    true = the driver is refused unless the vehicle is on the ground
]]
Config.Vehicles = {
    car        = { pose = 'seated', driver = true, passenger = true, behindHead = false, maxSpeed = false },
    motorcycle = { pose = 'style',  driver = true, passenger = true, behindHead = true,  maxSpeed = 8.0 },
    bicycle    = { pose = 'style',  driver = true, passenger = true, behindHead = true,  maxSpeed = 5.0 },
    quad       = { pose = 'style',  driver = true, passenger = true, behindHead = true,  maxSpeed = 8.0 },
    boat       = { pose = 'style',  driver = true, passenger = true, behindHead = true,  maxSpeed = 15.0 },
    helicopter = { pose = 'seated', driver = true, passenger = true, behindHead = false, maxSpeed = 5.0, grounded = true },
    plane      = { pose = 'seated', driver = true, passenger = true, behindHead = false, maxSpeed = 5.0, grounded = true }
}

-- Vehicle classes that sit low enough to need the "low car" seated pose in front.
-- 5 = sports classics, 6 = sports, 7 = super, 22 = open wheel
Config.LowVehicleClasses = { 5, 6, 7, 22 }

--------------------------------------------------------------------------------
-- STYLES AND ANIMATIONS
--------------------------------------------------------------------------------

Config.DefaultStyle = 'calm'

-- The order shown by /handsupstyle and /handsuptest.
Config.StyleOrder = { 'calm', 'nervous', 'surrender' }

--[[
    Each list below is tried from top to bottom. The first entry whose animations
    exist in the running game is used, so the rest are fallbacks. To choose a
    different one after /handsuptest, move it to the top of its list.

    enter / idle / exit   the three parts of the pose
      dict       animation dictionary (only if it differs from the entry's dict)
      clip       animation name
      blendIn    how fast it takes over from the previous pose. 2.0 is very soft
                 (half a second), 4.0 is a quarter of a second, 8.0 is a snap
      blendOut   the same, for when it hands over
      flag       48 = play once, upper body, player can walk
                 49 = the same, looping
                 50 = the same as 48 but holds the last frame, which leaves no gap
                      before the idle takes over
      maxMs      cut long clips short and blend on from there

    oxSteal = true marks the two clips ox_inventory itself treats as "robbable".
    With its /steal command enabled (that is the default), anyone standing next
    to a player using one of them can open that player's inventory. They are kept
    last for that reason. See README.md.
]]
local ONCE, LOOP, HOLD = 48, 49, 50

Config.Styles = {
    -- Relaxed: hands open at shoulder height, elbows close to the body.
    calm = {
        {
            label = 'Relaxed, hands at shoulder height',
            dict = 'anim@mp_player_intuppersurrender',
            enter = { clip = 'enter', blendIn = 3.5, blendOut = 3.5, flag = HOLD, maxMs = 1600 },
            idle = { clip = 'idle_a', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
            exit = { clip = 'exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1400 }
        },
        {
            label = 'Steady, hands beside the head',
            dict = 'rcmminute2',
            enter = { clip = 'handsup_enter', blendIn = 3.5, blendOut = 3.5, flag = HOLD, maxMs = 1500 },
            idle = { clip = 'handsup_base', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
            exit = { clip = 'handsup_exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1400 }
        },
        {
            label = 'Classic hands up',
            oxSteal = true,
            dict = 'missminuteman_1ig_2',
            enter = { clip = 'handsup_enter', blendIn = 3.5, blendOut = 3.5, flag = HOLD, maxMs = 1500 },
            idle = { clip = 'handsup_base', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
            exit = { clip = 'handsup_exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1400 }
        }
    },

    -- Frightened: quick to go up, restless, hands protecting the face.
    nervous = {
        {
            label = 'Anxious, hands guarding the face',
            dict = 'missheist_agency2ahands_up',
            enter = { clip = 'handsup_enter', blendIn = 5.5, blendOut = 4.0, flag = HOLD, maxMs = 1100 },
            idle = { clip = 'handsup_anxious', blendIn = 3.5, blendOut = 3.5, flag = LOOP },
            exit = { clip = 'handsup_exit', blendIn = 4.0, blendOut = 3.0, flag = ONCE, maxMs = 1300 }
        },
        {
            label = 'Startled mugging victim',
            dict = 'random@mugging5',
            enter = { clip = 'ig_2_guy_enter_handsup', blendIn = 5.5, blendOut = 4.0, flag = HOLD, maxMs = 1200 },
            idle = { clip = 'ig_2_guy_handsup_loop', blendIn = 3.5, blendOut = 3.5, flag = LOOP },
            exit = { clip = 'ig_2_guy_exit_handsup', blendIn = 4.0, blendOut = 3.0, flag = ONCE, maxMs = 1300 }
        }
    },

    -- Full surrender: hands high and wide, easy to read from a distance.
    surrender = {
        {
            label = 'Hands high and wide',
            dict = 'random@mugging3',
            enter = { clip = 'handsup_standing_enter', blendIn = 4.5, blendOut = 4.0, flag = HOLD, maxMs = 1400 },
            idle = { dict = 'missfra1mcs_2_crew_react', clip = 'handsup_standing_base', blendIn = 2.5, blendOut = 3.0, flag = LOOP },
            exit = { clip = 'handsup_standing_exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1500 }
        },
        {
            label = 'Shop robbery victim',
            dict = 'mp_am_hold_up',
            enter = { clip = 'handsup_enter', blendIn = 4.5, blendOut = 4.0, flag = HOLD, maxMs = 1400 },
            idle = { clip = 'handsup_base', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
            exit = { clip = 'handsup_exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1400 }
        },
        {
            label = 'Standard pedestrian surrender',
            dict = 'ped',
            enter = { clip = 'handsup_enter', blendIn = 4.5, blendOut = 4.0, flag = HOLD, maxMs = 1400 },
            idle = { clip = 'handsup_base', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
            exit = { clip = 'handsup_exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1400 }
        },
        {
            label = 'Classic mugging victim',
            oxSteal = true,
            dict = 'random@mugging3',
            enter = { clip = 'handsup_standing_enter', blendIn = 4.5, blendOut = 4.0, flag = HOLD, maxMs = 1400 },
            idle = { clip = 'handsup_standing_base', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
            exit = { clip = 'handsup_standing_exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1500 }
        }
    }
}

-- Hands behind the head, fingers together, elbows out. These clips were recorded
-- kneeling, but only the upper body is used, so the player keeps standing.
Config.BehindHead = {
    {
        label = 'Fingers laced, elbows wide',
        dict = 'random@arrests@busted',
        enter = { clip = 'enter', blendIn = 3.0, blendOut = 3.0, flag = HOLD, maxMs = 1800 },
        idle = { clip = 'idle_a', blendIn = 3.0, blendOut = 2.5, flag = LOOP },
        exit = { clip = 'exit', blendIn = 3.0, blendOut = 3.0, flag = ONCE, maxMs = 1500 }
    },
    {
        -- No matching enter or exit exists for this one, so it relies on soft blending.
        label = 'Hands clasped behind the head',
        dict = 'busted',
        idle = { clip = 'idle_a', blendIn = 2.0, blendOut = 2.0, flag = LOOP }
    }
}

-- Blend speed used when hands go straight from behind the head to lowered.
Config.BehindHeadLowerBlend = 2.5

-- Seated poses, keyed by cabin and seat:
--   ds = driver, ps = front passenger, rds = rear driver side, rps = rear passenger side
-- "low" only has front seats. "bodhi" is the fallback for every seat.
-- After that, the entries in Config.Styles[Config.SeatedFallback] are tried.
Config.Seated = {
    std_ds = {
        label = 'Seated, driver',
        dict = 'anim@mp_player_intincarsurrenderstd@ds@',
        enter = { clip = 'enter', blendIn = 4.0, blendOut = 4.0, flag = HOLD, maxMs = 1200 },
        idle = { clip = 'idle_a', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
        exit = { clip = 'exit', blendIn = 4.0, blendOut = 3.0, flag = ONCE, maxMs = 1000 }
    },
    std_ps = {
        label = 'Seated, front passenger',
        dict = 'anim@mp_player_intincarsurrenderstd@ps@',
        enter = { clip = 'enter', blendIn = 3.5, blendOut = 3.5, flag = HOLD, maxMs = 1300 },
        idle = { clip = 'idle_a', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
        exit = { clip = 'exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1200 }
    },
    std_rds = {
        label = 'Seated, rear driver side',
        dict = 'anim@mp_player_intincarsurrenderstd@rds@',
        enter = { clip = 'enter', blendIn = 3.5, blendOut = 3.5, flag = HOLD, maxMs = 1300 },
        idle = { clip = 'idle_a', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
        exit = { clip = 'exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1200 }
    },
    std_rps = {
        label = 'Seated, rear passenger side',
        dict = 'anim@mp_player_intincarsurrenderstd@rps@',
        enter = { clip = 'enter', blendIn = 3.5, blendOut = 3.5, flag = HOLD, maxMs = 1300 },
        idle = { clip = 'idle_a', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
        exit = { clip = 'exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1200 }
    },
    low_ds = {
        label = 'Low car, driver',
        dict = 'anim@mp_player_intincarsurrenderlow@ds@',
        enter = { clip = 'enter', blendIn = 4.0, blendOut = 4.0, flag = HOLD, maxMs = 1200 },
        idle = { clip = 'idle_a', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
        exit = { clip = 'exit', blendIn = 4.0, blendOut = 3.0, flag = ONCE, maxMs = 1000 }
    },
    low_ps = {
        label = 'Low car, front passenger',
        dict = 'anim@mp_player_intincarsurrenderlow@ps@',
        enter = { clip = 'enter', blendIn = 3.5, blendOut = 3.5, flag = HOLD, maxMs = 1300 },
        idle = { clip = 'idle_a', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
        exit = { clip = 'exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1200 }
    },
    bodhi_ds = {
        label = 'Upright cab, driver',
        dict = 'anim@mp_player_intincarsurrenderbodhi@ds@',
        enter = { clip = 'enter', blendIn = 4.0, blendOut = 4.0, flag = HOLD, maxMs = 1200 },
        idle = { clip = 'idle_a', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
        exit = { clip = 'exit', blendIn = 4.0, blendOut = 3.0, flag = ONCE, maxMs = 1000 }
    },
    bodhi_ps = {
        label = 'Upright cab, front passenger',
        dict = 'anim@mp_player_intincarsurrenderbodhi@ps@',
        enter = { clip = 'enter', blendIn = 3.5, blendOut = 3.5, flag = HOLD, maxMs = 1300 },
        idle = { clip = 'idle_a', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
        exit = { clip = 'exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1200 }
    },
    bodhi_rds = {
        label = 'Upright cab, rear driver side',
        dict = 'anim@mp_player_intincarsurrenderbodhi@rds@',
        enter = { clip = 'enter', blendIn = 3.5, blendOut = 3.5, flag = HOLD, maxMs = 1300 },
        idle = { clip = 'idle_a', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
        exit = { clip = 'exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1200 }
    },
    bodhi_rps = {
        label = 'Upright cab, rear passenger side',
        dict = 'anim@mp_player_intincarsurrenderbodhi@rps@',
        enter = { clip = 'enter', blendIn = 3.5, blendOut = 3.5, flag = HOLD, maxMs = 1300 },
        idle = { clip = 'idle_a', blendIn = 3.0, blendOut = 3.0, flag = LOOP },
        exit = { clip = 'exit', blendIn = 3.5, blendOut = 2.5, flag = ONCE, maxMs = 1200 }
    }
}

Config.SeatedFallback = 'calm'

--------------------------------------------------------------------------------
-- HINT, PREVIEW AND SYNC
--------------------------------------------------------------------------------

-- Small on-screen reminder of the controls. Shown once per player, ever.
Config.Hint = {
    enabled = true,
    duration = 7000 -- milliseconds
}

-- Who may use /handsuptest. Your group.admin already has access to every command.
Config.TestCommandGroup = 'group.admin'

-- Milliseconds each pose is shown for by "/handsuptest auto".
Config.TestAutoTime = 5000

-- When someone comes into range of a player whose hands are already up, their
-- game checks once that it can see the pose. Only if it cannot, the pose is
-- refreshed, and never more often than refreshCooldown for the same player.
Config.Sync = {
    enabled = true,
    checkDelay = 2500,      -- milliseconds
    refreshCooldown = 10000 -- milliseconds
}
