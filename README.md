# dev_handsup

Hands up, hands behind head and seated surrender poses, for ox_core servers.
Needs OneSync, ox_lib and ox_inventory. No database. Uses only animations that ship with GTA V.

## Install

1. Put the `dev_handsup` folder in your `resources` folder.
2. In `server.cfg`, below the lines that start ox_lib and ox_inventory, add:

   ```
   ensure dev_handsup
   ```

3. Restart the server.

## Controls and commands

| Input | Result |
|---|---|
| Tap X | Hands up. Tap again to lower them, also from behind the head |
| Hold X, half a second | Between hands up and behind the head |
| `/handsupstyle` | Menu with Calm, Nervous and Surrender. `/handsupstyle calm` also works |
| `/handsuptest` | Admins only. Steps through every pose with its name on screen |

`/handsuptest` also accepts `auto`, `stop`, `calm`, `nervous`, `surrender`, `behindhead` and `seated`.
Sit in a car to preview the seated poses. The full list is also printed to the F8 console.

Players rebind the key in **Settings > Key Bindings > FiveM**. The chosen style is saved on the
player's own PC, for all of their characters.

To let another group use the preview: `add_ace group.yourgroup command.handsuptest allow`

## Choosing different animations

Run `/handsuptest`, note the id of the pose you like (for example `surrender_2`), then move that
entry to the top of its list in `config.lua`. The first entry that exists in the game is used.

## Robbery through ox_inventory

ox_inventory has a `/steal` command that is **on by default**. It lets anyone within 1.8 metres open
the inventory of a player who is playing one of these two animations:

- `random@mugging3` / `handsup_standing_base`
- `missminuteman_1ig_2` / `handsup_base`

The default poses here use neither, so putting your hands up does not make you robbable by itself.
Both are present as last fallbacks, marked `oxSteal = true`. If you want no `/steal` at all:

```
setr inventory:enablestealcommand 0
```

If you *do* want raised hands to allow it, move an `oxSteal` entry to the top of its list.

---

## For other scripts

### Read this first

**The pose is reported by the player's own game. Never trust it on its own.** It tells you how
somebody looks, not what another player is allowed to do. Before a search, robbery or arrest, your
*server* code must check for itself that:

1. the person doing it has permission,
2. both players exist, are alive and are in the same routing bucket,
3. they are close to each other,
4. and only then, as an extra condition, that the hands are up.

```lua
RegisterNetEvent('police:server:search', function(target)
    local officer = source
    target = tonumber(target)

    if not target or target == officer or not GetPlayerName(target) then return end
    if not IsPlayerAceAllowed(officer, 'police.search') then return end
    if GetPlayerRoutingBucket(officer) ~= GetPlayerRoutingBucket(target) then return end

    local distance = #(GetEntityCoords(GetPlayerPed(officer)) - GetEntityCoords(GetPlayerPed(target)))
    if distance > 2.5 then return end

    -- Last, and never the only check.
    if not exports.dev_handsup:isHandsUp(target) then return end

    -- Allowed. Your search code goes here.
end)
```

Check the distance again when a timed search finishes, not only when it starts.

### Client exports

| Export | Returns |
|---|---|
| `isHandsUp()` | `true` for either pose |
| `getPose()` | `'handsup'`, `'behindhead'` or `nil` |
| `setHandsUp(pose?, style?)` | `true`, or `false` and a reason. Does not change the player's saved style |
| `clearHandsUp(instant?)` | `true` if hands were up |

```lua
exports.dev_handsup:setHandsUp('behindhead', 'surrender')
```

### Server exports

The same four names, with the player's server id first: `isHandsUp(id)`, `getPose(id)`,
`setHandsUp(id, pose, style)`, `clearHandsUp(id, instant)`.

On the server, `setHandsUp` and `clearHandsUp` send a *request* and return `true` once it is sent.
The player's game can still refuse, for example while swimming. Use the event or the state bag to
see what really happened.

### State bag

```lua
local state = Player(id).state.handsup

if state then
    print(state.pose, state.style, state.vehicle, state.since)
end
```

It is `false` or `nil` while hands are down. `since` is the server time (`os.time()`) at which the hands went up.
Only the server writes it.

### Events

| Client event | Arguments |
|---|---|
| `dev_handsup:raised` | pose, style |
| `dev_handsup:changed` | pose, previous pose, style |
| `dev_handsup:lowered` | reason |

| Server event | Arguments |
|---|---|
| `dev_handsup:server:raised` | player id, pose, style |
| `dev_handsup:server:changed` | player id, pose, previous pose, style |
| `dev_handsup:server:lowered` | player id, reason |

Listen with `AddEventHandler`. Do **not** use `RegisterNetEvent` for the server events, because that
would let players send fake ones to your script.

Reasons: `player`, `script`, `dead`, `ragdoll`, `falling`, `swimming`, `parachuting`, `climbing`,
`cutscene`, `cuffed`, `teleport`, `vehicle`, `weapon`, `logout`, `ped_changed`, `interrupted`,
`no_animation`, `error`, `resource_stop`, and on the server also `disconnected` and `unknown`.

### Adding handcuffs later

1. Check permission and distance on the server, as above.
2. Call `exports.dev_handsup:clearHandsUp(target, true)` so that both scripts never hold the arms at once.
3. Apply your cuffs. If your script stores its status in a player state bag, add that name to
   `Config.CuffStates`, so hands up stays blocked and weapons are not handed back.

## If something does not work

| Problem | Try |
|---|---|
| X does nothing | Set `Config.Debug = true`, restart the resource, press X and read F8. It prints the reason |
| X does nothing for one player | They may have rebound it. Settings > Key Bindings > FiveM |
| Another action also happens on X | Another resource uses the key. Rebind one of the two |
| X does not work as the driver of a Deluxo, Stromberg, Toreador, Oppressor or lowrider | Intended: GTA needs X there. Rebind hands up, or edit `Config.LeaveKeyToGame` |
| A pose looks wrong | Pick another with `/handsuptest` |

## Other languages

Copy `locales/en.json`, for example to `locales/es.json`, and translate the texts. ox_lib picks the
file that matches its own language setting and falls back to English.
