# shepherd-characters

Standalone characters for FiveM: creation, selection, switching, deletion, paid slots from Discord roles, spawn points and last location. No framework needed.

## Files

- `config.lua`: genders, selector camera, AOP and respawn. Shared with clients.
- `server/config.lua`: limits, slots, roles, commands, switching and spawn points. Never sent to clients.
- `server/blocked_names.lua`: word list for the name filter.
- `client/`: selector, camera, spawning, respawn and AOP.
- `server/`: sessions, database, Discord roles, validation and staff log.
- `html/`: selector page and fonts.
- `sql/`: tables for new installs, and upgrades in `migrations/`.

The server decides everything. The client sends only a choice ("this character ID, this spawn point") or the form. Player identity comes from the server's `license:` identifier, positions from the server's own copy of the ped, and roles from Discord through the server.

## Install

You need OneSync, [oxmysql](https://github.com/CommunityOx/oxmysql), [ox_lib](https://github.com/overextended/ox_lib) (the release zip), and MySQL 5.7.8+/8 or MariaDB 10.3+. `shepherd-discord` is needed for paid slots and `shepherd-hud` for the AOP.

1. Put this folder in `resources` as `shepherd-characters`. Keep that name: shepherd-policejob looks for it.
2. Make sure the database in your `mysql_connection_string` exists. The tables are created on the first start, see [Database](#database).
3. In `server.cfg`, in this order:

   ```cfg
   set onesync on
   set mysql_connection_string "mysql://user:password@localhost/database?charset=utf8mb4"
   set shepherd_discord_token "YOUR_BOT_TOKEN"

   # optional: posts staff events to a private channel. Must be above the ensure lines
   set shepherd_characters_log_webhook "https://discord.com/api/webhooks/..."

   ensure chat
   ensure spawnmanager
   ensure oxmysql
   ensure ox_lib
   ensure shepherd-discord
   ensure shepherd-hud
   ensure shepherd-characters

   add_ace group.admin command.refreshcharslots allow
   add_ace group.admin command.findcharacters allow
   add_ace group.admin command.restorecharacter allow
   add_ace group.admin command.deletecharacter allow
   ```

4. Remove `basic-gamemode` and anything else that spawns players or opens its own character menu.
5. Set up paid slots, below.
6. Check the spawn points in `server/config.lua` and the respawn points in `config.lua` in game. Have a death or EMS script? Set `Config.Respawn.enabled = false`.
7. Start the server. The console must say `[info] ready`. If not, the line above it says what to fix. Nobody can load a character until then.

### Database

On every start the resource checks its three tables. Missing ones are created from `sql/schema.sql`, and older ones are upgraded with the files in `sql/migrations`. Existing data is never replaced or removed, and when everything is up to date nothing is changed.

The database user needs the `CREATE`, `ALTER`, `INDEX` and `REFERENCES` privileges for this. If yours doesn't have them, the console says so. Then import `sql/schema.sql` yourself, or the migration it names.

### Paid slots

Set up `shepherd-discord` first (`GuildId` in its `config.lua`, and the token). Then map role IDs to extra slots in `server/config.lua`:

```lua
roles = {
    ['123456789012345678'] = 1, -- in quotes
    ['234567890123456789'] = 3,
},
```

`combine = 'highest'` gives someone with both roles 3 extra slots, `'sum'` gives 4. The total never goes above `Slots.max`. No role is mapped out of the box, so nobody gets paid slots until you do this.

## Commands

| Command | Who | |
| --- | --- | --- |
| `/switchcharacter` | players | Save the location and go back to the selector |
| `/refreshslots` | players | Read the Discord roles again, once per 60 seconds. The selector has a button for it too |
| `refreshcharslots <server ID \| all>` | console, or the `command.refreshcharslots` ace | The same for someone else, without the cooldown |
| `findcharacters <server ID \| id:3005 \| license:...>` | console, or its ace | A player's characters, including deleted ones and who deleted them |
| `restorecharacter <character ID>` | console, or its ace | Undo a deletion, even if that puts the player over their slots |
| `deletecharacter <character ID>` | console, or its ace | Delete any character. Someone playing it goes back to the selector |
| `changecharacterid <current ID> <new ID>` | server console only | See [Changing an ID](#changing-an-id) |

Names and cooldowns are in `server/config.lua`.

## Accepted values

| Field | Rules |
| --- | --- |
| First and last name | 2 to 24 characters. Letters, including accented Latin ones, with single spaces, hyphens or apostrophes between them. Outer and double spaces are removed and the first letter is capitalised |
| Date of birth | `YYYY-MM-DD`, a real date, 18 to 100 years old |
| Gender | `male`, `female` or `nonbinary`, from `Config.Genders` |

Anything else is refused, including control characters, other types and extra fields.

`ServerConfig.NameFilter` blocks names. `anywhere` also matches inside longer names, `words` only whole words, `fullNames` first and last name together. Accents, spaces, hyphens and stretched letters don't get around it. Keep short entries in `words`: "shit" is also inside Yoshitaka.

On top of that, `server/blocked_names.lua` has about 500 more words, mostly insults, slurs and sexual terms, in English. They were compared with 94,000 real names so that common names aren't blocked. To let one through, add it to `allow`. `useList = false` turns the whole list off. Add your own language's words to the config.

## How it works

### Character IDs

Each character has two IDs:

- `character_id` is the public one, from 3000. It has a unique key and the console can change it.
- `uid` is internal and never changes.

The next ID is a row in `shepherd_characters_meta`, set to 3000 by `schema.sql`. Creating a character is one transaction: lock that row, take the ID, move the row on, insert the character. The lock makes creations wait for each other, so two can't get the same ID, even from two servers on one database. The slot limit is checked inside the same transaction. If an admin already gave the next ID to someone, the first free one after it is used. If the transaction fails, nothing is saved and no ID is used up.

Never lower `next_character_id`.

### Lifecycle

A session goes through `waiting` (loading from the database), `selecting`, `spawning` (chosen, client is loading in) and `playing`.

- Every request carries the revision of the selector it was made in. An old or repeated request no longer matches and is ignored.
- Create, select and switch can't overlap for one player, and one character can't be in play twice.
- Selecting looks the character up by license and ID, so another player's character is never found.
- Players in the selector are each in their own routing bucket, where clients can't create entities.
- After every database or Discord answer the server checks that the player is still there.
- If a client doesn't finish loading in within 90 seconds, it goes back to the selector.
- If the database is down, the selector says so and tries again every 10 seconds.
- Restarting the resource saves locations and sends everyone back to the selector.

### Slot refresh

1. The player's cached roles are dropped with `ClearCache`.
2. The roles are read with `GetDiscordRolesResult`.
3. The mapped slots are added up and the allowance changes at once. No reconnect needed.

This runs on joining, on both refresh commands, on the selector button, when `shepherd-discord` starts, and on its `shepherd-discord:rolesChanged` event. The roles are also checked right before a character takes a paid slot.

That event only fires when `shepherd-discord` re-reads roles. For automatic updates, turn on its `RoleWatch` or `AcePerms.AutoRefresh`.

Any answer but a clear yes counts as 0 paid slots: Discord down, a timeout, no linked account, not a member. The base slots and all existing characters stay. By default, characters over the allowance stay playable and only creating is blocked. `Slots.lockOverLimit = true` allows only the oldest ones within the allowance, also while Discord is down.

### Switching

`/switchcharacter` is refused while dead, in a vehicle, moving faster than 8 m/s (falling), or within 60 seconds of dealing or taking weapon or melee damage. Each rule can be changed or turned off in `ServerConfig.Switch`, and `canSwitch` adds your own, e.g. for cuffs.

The location is saved first. If that fails, the player keeps playing the character. Then the character is unloaded, other resources are told, and the selector opens with a new list.

### Deleting

Choose a character, then "Delete character", and confirm. The server checks ownership, that nobody is playing it, and the limit of 3 per day (`ServerConfig.Delete`, which also turns deletion off). A locked character can be deleted too.

The slot is free at once. The row stays with `deleted_at` set, so the ID is never given out again and staff can undo it with `restorecharacter`.

### Last location

The server reads each playing character's position every 5 seconds and saves it every 60, and on switching, leaving, resource stop and txAdmin shutdown. It skips positions outside `LastLocation.bounds`, near 0,0, in another routing bucket (interiors, instances), or in the first 10 seconds after spawning.

New characters have no last location, so the option isn't shown. If a stored one is missing or out of bounds, the player starts at the first spawn point and is told why. Someone saved in mid-air is put on the ground below.

A client can't send coordinates, but a cheat that teleports its own ped changes the position the server sees. That needs an anticheat.

Nothing is written while a player stands still.

### Staff log

With the webhook set, these are posted to Discord: characters created, deleted, restored and refused by the name filter, ID changes, who starts playing or switches away from which character, players who disconnect dead or in combat, and suspicious requests: asking for someone else's character, sending too many events, or trying a console-only command. A suspicious request is posted at most once every 5 minutes per player and kind. Turn each one on or off in `ServerConfig.StaffLog`. Messages have the player's name, server ID and Discord account, never the license. Names can't ping anyone. Without the webhook, the same is still in the server console.

### vMenu Enhanced

vMenu keeps looks on each player's own computer and has no export for them, so this resource can't store a look per character. What works:

- A player saves their look in vMenu's character creator and picks Set As Default Character. vMenu puts it on when they join and after every respawn.
- `Config.KeepAppearance` keeps that look when the model fits the character's gender.
- When switching to a character with the same model, the look stays the same. Pick another saved character in vMenu to change it.

Remove `basic-gamemode`, which vMenu's server template starts.

### AOP

`client/aop.lua` reads the AOP with the `getAop` export of `shepherd-hud` and updates live on its `shepherd-hud:aopChanged` client event. Both are in the HUD's README. With an older `shepherd-hud` that doesn't have them, the selector shows "Not available". For another AOP script, change `Config.Aop`, or replace the body of `Aop.get`.

## Changing an ID

In the server console:

```
changecharacterid 3005 100
```

IDs from 1 to 2147483647 work, as long as the new one is free. Success and failure are both logged with the old ID, new ID, name and `uid`. The change is one transaction and is also recorded in `shepherd_characters_id_changes`. A player who is online keeps playing with the new ID.

The console includes everything that can run console commands: the txAdmin live console, RCON and other server resources using `ExecuteCommand`. Limit who has those.

Other resources that store character IDs don't follow by themselves. Pick one:

- Store `uid` instead. It never changes.
- Use a foreign key, and the database updates it in the same transaction:

  ```sql
  FOREIGN KEY (character_id) REFERENCES shepherd_characters (character_id) ON UPDATE CASCADE
  ```

  The column must be `INT UNSIGNED`. Without `ON UPDATE CASCADE` the database refuses the change, and nothing happens.
- Handle the `characterIdChanged` event, below.

A freed ID can be given out again by an admin. If it is above `next_character_id`, a new character will get it once the sequence reaches it. Clean up data stored under the old ID first.

## For other resources

Server:

```lua
exports['shepherd-characters']:GetCharacter(src)
-- { uid, characterId, firstName, lastName, dateOfBirth, gender }, or nil when not playing
exports['shepherd-characters']:GetCharacterId(src)
exports['shepherd-characters']:GetSourceByCharacterId(3000)
exports['shepherd-characters']:RefreshSlots(src) -- yields, returns the slot total

AddEventHandler('shepherd_characters:characterLoaded', function(src, character) end)
AddEventHandler('shepherd_characters:characterUnloaded', function(src, character, reason) end) -- switch, dropped, deleted, resourceStop
AddEventHandler('shepherd_characters:characterDeleted', function(src, character) end) -- src is nil when staff deleted it while not in play
AddEventHandler('shepherd_characters:characterIdChanged', function(uid, oldId, newId, src) end) -- src is nil when offline
```

Client: `shepherd_characters:client:characterLoaded` (character), for example to apply saved clothing. This resource only sets the ped for the gender, it doesn't save appearance. `playerSpawned` is also triggered, like spawnmanager does.

## Upgrading

Changes between releases are in [CHANGELOG.md](CHANGELOG.md).

The tables are upgraded by the next start.

1. Stop the server and back up the database.
2. Replace the files, keeping your own `config.lua` and `server/config.lua` settings.
3. Start the server. It says `upgrading to schema version ...` if the tables changed, then `ready`.

Going back to an older release after an upgrade isn't supported: it refuses to load characters. Restore the backup for that.

## Credits

The font is Barlow Condensed (OFL, see `html/fonts/OFL.txt`). The word list is based on [profanity-list](https://github.com/dsojevic/profanity-list) by David Sojevic (MIT, license in `server/blocked_names.lua`).

## License

MIT with the Commons Clause, see [LICENSE](LICENSE). You may use, change and share this for free.

Running this on a server that takes donations is allowed. Selling the script itself, or a modified version of it, is not.

The font and the word list keep their own licenses, see Credits.
