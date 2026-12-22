--[[
nyzul - Nyzul Isle Investigation helper for CatsEyeXI (Ashita v4, running under VanaCore).
  Info box: floor, objective, archaic gear rule, floors cleared, estimated tokens.
  Finder:   what this floor needs (target enemies, lamps, then the Rune of Transfer): distance and direction.
  Map:      a plan of the block you are in pops up on each floor, with lamps, target enemies, doors and party.
  Beacon:   a beam of light on the enemy leader and the specified enemies (beams.lua).
  Gears:    where each archaic gear notices you, laid on the floor round it (sight.lua).
  Sharing:  what your other characters on this PC see shows on this map too (link.lua, game windows only).
  Tags:     an I.D. tag from Rytaal and the Nyzul orders from Sorrowful Sage as you pass them (tags.lua, from autotag).
  Callouts: objective, lamp type and the specified enemy to party chat. Each can be switched off in the menu.
  /nyzul            open or close the menu (a right click on the map or the list opens it too)
  /nyzul box        show or hide the box
  /nyzul map        show or hide the map
  /nyzul clear      clear the colors of the rooms you visited
  /nyzul call       party callouts on or off (starts off)
  /nyzul check      check enemies in range by itself, to find the specified enemy, on or off (starts on)
  /nyzul tags       get the I.D. tag and Nyzul orders by itself, on or off (starts on)
  /nyzul reset      try Rytaal and Sorrowful Sage again after they were given up on
  /nyzul unstick    close an NPC menu you are stuck in
  /nyzul debug      debug output (chat and debug.log) on or off
It reads the game. It sends three things, each with its own switch: the party chat callouts (off until you turn them on),
the automatic /check (on, only on a "specified enemy" floor), and the talks to Rytaal and Sorrowful Sage (on, only when
one is needed).
The time left on the map is the instancetimer addon's own count (/itimer). Without that addon it is counted from the start
of the run, marked with a ~, and doesn't know about time taken off.
]]
addon.name    = 'nyzul';
addon.author  = 'Claude';
addon.version = '0.9.2';
addon.desc    = 'Nyzul Isle Investigation: objective, map, finder, tokens and party callouts.';
addon.link    = 'https://github.com/Benthere407/nyzul';

require('common');
local imgui    = require('imgui');
local chat     = require('chat');
local settings = require('settings');
local vc       = require('vcmenu');
local beams    = require('beams');
local sight    = require('sight');
local link     = require('link');
local tags     = require('tags');
local PLANS    = require('floors');
local LAYOUTS  = require('layouts');
local C        = vc.colors;

local ZONE        = 77;    -- Nyzul Isle
local PENALTY     = 117;   -- tokens lost per "Potential token reward reduced." (from real runs in December 2026)
local MAX_HISTORY = 30;
local RUN_SECONDS = 45 * 60;   -- a saved run older than this is not picked up again after a reload

-------------------------------------------------------------------------------- settings (per character)
local defaults = T{
    debug       = false,
    ui_scale    = 1.0,
    box         = true,
    box_locked  = false,
    box_scale   = 1.0,
    box_x       = 300,
    box_y       = 300,
    rows        = 6,
    show_gears  = true,
    gear_warn   = 20,
    gear_sight  = true,    -- where an archaic gear notices you, on the floor round it
    map         = true,
    combine     = true,    -- the box's lines under the map, in one window
    map_time    = true,
    map_locked  = false,
    map_size    = 360,
    map_scale   = 1.0,
    map_zoom    = 1.0,     -- 1 is the whole floor
    map_reach   = true,    -- only the rooms that can be reached
    map_alpha   = 0.85,    -- the rooms
    map_bg      = 0.85,    -- the background of the map window, 0 is see-through
    box_bg      = 0.88,
    map_follow  = false,
    map_radius  = 90,
    map_mobs    = true,
    loot        = true,    -- NMs and Armoury Crates that are not the objective
    share       = true,
    visited     = true,
    visit_color = '#3F8F5F',
    map_x       = 40,
    map_y       = 200,
    beam        = true,
    beam_lamps  = true,
    beam_style  = 'simple',
    beam_color  = '#A45CFF',
    beam_accent = '#FFFFFF',
    beam_size   = 1.0,
    beam_bright = 1.0,
    beam_preview = true,   -- the beacon on yourself while its page is open
    beam_height = 1.6,
    check_auto  = true,    -- /check the regular enemies in range by itself on a "specified enemy" floor
    check_range = 40,
    call_party  = false,   -- party callouts, off until you turn them on
    call_leader = true,    -- only while this character leads the party, so two characters don't both post
    call_obj    = true,
    call_lamps  = true,
    call_target = true,
    call_clear  = false,
    tag_auto    = true,    -- talk to Rytaal and Sorrowful Sage when passing them
    tag_rytaal  = true,
    tag_sage    = true,
    tag_range   = 5,
    tag_own     = T{},     -- menu choices this character made by hand
    ran_assault = false,   -- was in an assault with these orders, so the report to Rytaal is due
    lamp_menus  = T{},     -- what a lamp's menu looked like -> its type (learned as you play)
    history     = T{},
    run         = T{},
};
local cfg = settings.load(defaults);
settings.register('settings', 'nyzul_settings', function (s)
    if (s ~= nil) then cfg = s; end
end);

local function msg(s) print(chat.header(addon.name):append(chat.message(s))); end
local function dbg(s)
    if (not cfg.debug) then return; end
    msg('[debug] ' .. s);
    local f = io.open(addon.path:gsub('[\\/]+$', '') .. '\\debug.log', 'a');
    if (f ~= nil) then
        f:write(os.date('%Y-%m-%d %H:%M:%S ') .. s .. '\n');
        f:close();
    end
end

-------------------------------------------------------------------------------- what is what in the zone
-- Entity indexes are fixed in zone 77 (read from the client's own entity list, ROM4/1/76.DAT).
local RANGES = {
    { 1, 20, 'crate' },          -- Armoury Crates, the chests the NMs leave
    { 21, 22, 'rampart' },
    { 23, 214, 'mob' },
    { 215, 305, 'nm' },
    { 306, 335, 'gear' },
    { 336, 353, 'leader' },      -- (354 is a Qiqirn Mine)
    { 355, 360, 'leader' },
    { 361, 390, 'family' },      -- Heraldic Imp, Psycheflayer, Poroggo Gent, Ebony Pudding, Qiqirns, Racing Chariot
    { 391, 396, 'leader' },      -- the bosses of floors 20, 40, 60, 80 and 100
    { 722, 723, 'rune' },
    { 724, 728, 'lamp' },
};
local DOORS = { 746, 813 };      -- the doors between rooms: status 8 is open, 9 is shut
local LAMP_FIRST = 724;
local ROLE = {};
for _, r in ipairs(RANGES) do
    for i = r[1], r[2] do ROLE[i] = r[3]; end
end

local ENEMY = { mob = true, nm = true, gear = true, rampart = true, leader = true, family = true };   -- a white dot, unless it has its own mark

local OBJECTIVES = {
    { 'Eliminate enemy leader',       'leader', 'Enemy leader' },
    { 'Eliminate specified enemies',  'family', 'Specified enemies' },
    { 'Eliminate specified enemy',    'enemy',  'Specified enemy' },
    { 'Eliminate all enemies',        'all',    'All enemies' },
    { 'Activate all lamps',           'lamps',  'Activate all lamps' },
};
local OBJ_LABEL = {};
for _, o in ipairs(OBJECTIVES) do OBJ_LABEL[o[2]] = o[3]; end

local WANTED = {
    leader = { leader = true },
    family = { family = true },
    enemy  = { mob = true },
    all    = { mob = true, nm = true, rampart = true, leader = true, family = true },
    lamps  = { lamp = true },
};
local GEAR_RULE = { avoid = 'Avoid discovery by archaic gears', nokill = 'Do not destroy archaic gears' };
local LAMP_RULE = {
    code  = 'Everyone in the party touches the lamp',
    all   = 'Light every lamp at the same time',
    order = 'Lamps must be lit in the right order',
};

local function rate(floor) return 200 + 10 * math.floor((floor - 1) / 5); end   -- tokens for clearing a floor
local PARTY_CUT = { [4] = 0.9, [5] = 0.8, [6] = 0.7 };

-------------------------------------------------------------------------------- the run and the floor
local in_zone = false;
local run     = nil;   -- { at, first, floor, cleared = { floors }, skipped, cuts, size }
local fl      = {};    -- this floor: objective, gears, lamp, done, checked, target, touched, called
local doors   = {};    -- index -> { x, y, shut, mine } for the doors seen on this floor (mine: by this character)
local map_open = false;
local stop_test;
local test    = nil;   -- { x, y, sample }: a made-up floor is shown outside Nyzul (the Test page), with you standing there
local gone    = {};    -- dead or left since the last message to your other characters
local seen    = {};    -- index -> { idx, role, name, x, y, dist, live }
local scan_at = 0;
local save_at = nil;           -- when to save the settings after a change that comes in many small steps
local calls, call_at = {}, 0;

local mob_raw = {};                                  -- index -> the first full entity packet of an enemy on this floor
local function new_floor()
    mob_raw = {};
    fl      = { asked = {}, looked = {}, checked = {}, touched = {}, called = {}, visited = {}, num = {} };
    seen    = {};
    doors   = {};
    gone    = {};
    scan_at = os.clock() + 2;   -- the last floor's enemies take a moment to go
end
local function new_run() return { at = os.time(), first = 0, floor = 0, cleared = {}, skipped = 0, cuts = 0, size = 1 }; end
new_floor();

local function mm() return AshitaCore:GetMemoryManager(); end
local function party_size()
    local p, n = mm():GetParty(), 0;
    for i = 0, 5 do
        local id = p:GetMemberServerId(i) or 0;      -- (trusts sit in the party too, with an NPC's id: they don't count)
        if (p:GetMemberIsActive(i) == 1 and p:GetMemberZone(i) == ZONE and id > 0 and id < 0x1000000) then n = n + 1; end
    end
    return n;
end

local function save_run()
    if (test ~= nil) then return; end                -- (a made-up run is not yours)
    cfg.run = T{};
    if (run ~= nil) then
        cfg.run = T{ at = run.at, first = run.first, floor = run.floor, cleared = table.concat(run.cleared, ','),
                     skipped = run.skipped, cuts = run.cuts, size = run.size,
                     objective = fl.objective or '', gears = fl.gears or '', done = fl.done == true,
                     layout = fl.layout or 0 };
    end
    settings.save();
end
local function load_run()
    local r = cfg.run;
    if (r == nil or tonumber(r.at) == nil or os.time() - r.at > RUN_SECONDS) then return; end
    run = new_run();
    run.at, run.first, run.floor = r.at, r.first or 0, r.floor or 0;
    run.skipped, run.cuts, run.size = r.skipped or 0, r.cuts or 0, math.max(1, party_size());
    for n in tostring(r.cleared or ''):gmatch('%d+') do run.cleared[#run.cleared + 1] = tonumber(n); end
    if (r.objective ~= nil and r.objective ~= '') then fl.objective = r.objective; end
    if (r.gears ~= nil and r.gears ~= '') then fl.gears = r.gears; end
    fl.done = r.done == true;
    if (LAYOUTS[tonumber(r.layout) or 0] ~= nil) then fl.layout = tonumber(r.layout); end
end

local function estimate()
    if (run == nil) then return 0; end
    local t = 0;
    for _, f in ipairs(run.cleared) do t = t + rate(f); end
    t = (t - PENALTY * run.cuts) * (PARTY_CUT[run.size] or 1);
    return math.max(0, math.floor(t));
end

-------------------------------------------------------------------------------- game access
local function me_index() return mm():GetParty():GetMemberTargetIndex(0) or 0; end
local function is_leader()
    local ok, r = pcall(function ()
        local p = mm():GetParty();
        return p:GetAlliancePartyLeaderServerId1() == p:GetMemberServerId(0);
    end);
    return ok and r;
end

-- The camera's heading, read as fancycompass does. Without it the box shows compass letters only.
local cam_ptr = nil;
local function camera_heading()
    local ok, h = pcall(function ()
        if (cam_ptr == nil) then
            cam_ptr = 0;
            local sig = ashita.memory.find('FFXiMain.dll', 0, '83C40485C974118B116A01FF5218C705', 0, 0);
            if (sig ~= 0) then cam_ptr = ashita.memory.read_uint32(sig + 0x10); end
        end
        if (cam_ptr == 0) then return nil; end
        local b = ashita.memory.read_uint32(cam_ptr);
        if (b == 0) then return nil; end
        local cx, cn = ashita.memory.read_float(b + 0x44), ashita.memory.read_float(b + 0x4C);
        local fx, fn = ashita.memory.read_float(b + 0x50), ashita.memory.read_float(b + 0x58);
        if (cx ~= cx or fx ~= fx or math.abs(cx) > 10000) then return nil; end
        return math.atan2(cx - fx, cn - fn);
    end);
    return ok and h or nil;
end

local POINTS = { 'N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW' };
local function compass(dx, dy)                       -- x runs east, y runs north
    return POINTS[math.floor(math.atan2(dx, dy) / (math.pi / 4) + 0.5) % 8 + 1];
end

-------------------------------------------------------------------------------- party callouts
local function callout(key, text)
    if (not in_zone or not cfg.call_party or not cfg['call_' .. key] or fl.called[text]) then return; end
    if (cfg.call_leader and not is_leader()) then return; end
    if ((mm():GetParty():GetMemberIsActive(1) or 0) == 0) then return; end   -- nobody to tell
    fl.called[text] = true;
    calls[#calls + 1] = text;
end
local function send_calls(now)
    if (#calls == 0 or now < call_at) then return; end
    call_at = now + 1.5;
    AshitaCore:GetChatManager():QueueCommand(1, '/p [Nyzul] ' .. table.remove(calls, 1));
end
local function call_objective()
    if (fl.objective == nil or run == nil or run.floor == 0) then return; end
    callout('obj', ('Floor %d: %s.%s'):format(run.floor, OBJ_LABEL[fl.objective],
        fl.gears and (' ' .. GEAR_RULE[fl.gears] .. '!') or ''));
end

-------------------------------------------------------------------------------- the finder
local function scan()
    local ent, me = mm():GetEntity(), me_index();
    if (me == 0) then return; end
    local px, py = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
    for _, r in ipairs(RANGES) do
        for i = r[1], r[2] do
            local fixed = r[3] == 'lamp' or r[3] == 'rune';
            local shown = bit.band(ent:GetRenderFlags0(i) or 0, 0x200) ~= 0;
            local s = seen[i];
            if (shown and (fixed or r[3] == 'crate' or (ent:GetHPPercent(i) or 0) > 0)) then
                local x, y = ent:GetLocalPositionX(i), ent:GetLocalPositionY(i);
                if (s == nil and (x - px) ^ 2 + (y - py) ^ 2 < 80 * 80) then   -- (further off is left over from the last floor)
                    s = { idx = i, role = r[3], name = ent:GetName(i) or '?' };
                    seen[i] = s;
                    dbg(('seen #%d %s (%s) status %s'):format(i, s.name, s.role, tostring(ent:GetStatus(i))));
                end
                if (s ~= nil) then
                    s.x, s.y, s.live = x, y, true;
                    local st = ent:GetStatus(i);
                    if (fixed and s.status ~= nil and s.status ~= st) then
                        dbg(('%s #%d status %s to %s'):format(s.name, i, s.status, tostring(st)));
                    end
                    s.status = st;
                end
            elseif (s ~= nil) then
                s.live = false;
            end
            if (s ~= nil) then
                s.dx, s.dy = s.x - px, s.y - py;
                s.dist = math.sqrt(s.dx * s.dx + s.dy * s.dy);
                -- Dead, or gone from where it should be in view: forget it. Far away: keep where it was last seen.
                if (not s.live and not fixed and (shown or (s.dist < 25 and not (s.fresh and os.clock() < s.fresh)))) then
                    seen[i] = nil;
                    gone[#gone + 1] = i;
                end
                if (s.live and s.dist > (fl.far or 0) + 5) then
                    fl.far = s.dist;
                    dbg(('furthest seen so far on this floor: %s at %d yalms'):format(s.name, s.dist));
                end
            end
        end
    end
end

-- A floor has one rune in use. The last floor's can linger, so a rune in sight puts out any that is not.
local function one_rune()
    local function here(s) return s.live or (s.fresh ~= nil and os.clock() < s.fresh); end   -- (seen now, by any of your characters)
    local lit = false;
    for _, s in pairs(seen) do lit = lit or (s.role == 'rune' and here(s)); end
    if (not lit) then return; end
    for i, s in pairs(seen) do
        if (s.role == 'rune' and not here(s)) then seen[i] = nil; end
    end
end

-- The game is only told about doors near you: one further off still shows how it stood on an earlier floor.
local DOOR_RANGE = 50;
local function door_near(x, y)
    local ent, me = mm():GetEntity(), me_index();
    return (x - ent:GetLocalPositionX(me)) ^ 2 + (y - ent:GetLocalPositionY(me)) ^ 2 < DOOR_RANGE * DOOR_RANGE;
end
local function scan_doors()
    local ent = mm():GetEntity();
    for i = DOORS[1], DOORS[2] do
        local x, y = ent:GetLocalPositionX(i), ent:GetLocalPositionY(i);
        if (ent:GetServerId(i) ~= 0 and (x ~= 0 or y ~= 0) and door_near(x, y)) then
            local st = ent:GetStatus(i);
            if (st == 8 or st == 9) then doors[i] = { x = x, y = y, shut = st == 9, mine = true }; end
        end
    end
end

-- The lamp type: what the game said when a lamp was touched, else what the lamps in view leave possible. In the public
-- server code the kind everyone registers at only ever uses lamp 1. Lit together uses three lamps up to one for each
-- party member (never fewer than three), and in order uses three to five, so a lamp past that count means in order.
-- Each layout has its own few lamp spots: once lamp 1 is the only lamp and fewer than two spots are left where another
-- could stand, there can't be three, so it is the kind everyone registers at.
local LOOK_RANGE, LOOK_TICKS = 35, 4;                -- a spot this close for this many ticks, with no lamp, is empty
local function lamp_on(x, y)
    for _, s in pairs(seen) do
        if (s.role == 'lamp' and math.abs(s.x - x) < 3 and math.abs(s.y - y) < 3) then return true; end
    end
    return false;
end
local function look_for_lamps()
    local lay = LAYOUTS[fl.layout or 0];
    if (fl.objective ~= 'lamps' or lay == nil) then return; end
    local ent, me = mm():GetEntity(), me_index();
    local px, py = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
    for i = 1, #lay.lamps, 2 do
        local x, y = lay.lamps[i], lay.lamps[i + 1];
        if ((x - px) ^ 2 + (y - py) ^ 2 < LOOK_RANGE * LOOK_RANGE and not lamp_on(x, y)) then
            fl.looked[i] = math.min((fl.looked[i] or 0) + 1, LOOK_TICKS);
        end
    end
end
local function lamp_spots_left()                     -- spots not looked at yet, or nil when the layout can't tell
    local lay = LAYOUTS[fl.layout or 0];
    if (lay == nil) then return nil; end
    local left, on = 0, 0;
    for i = 1, #lay.lamps, 2 do
        if (lamp_on(lay.lamps[i], lay.lamps[i + 1])) then on = on + 1;
        elseif ((fl.looked[i] or 0) < LOOK_TICKS) then left = left + 1; end
    end
    return on == 1 and left or nil;                  -- (a lamp that is on none of the spots: the list is wrong here)
end
local function lamp_type()
    if (fl.lamp ~= nil) then return LAMP_RULE[fl.lamp], true; end
    if (fl.lamp_menu ~= nil) then return 'By its menu: ' .. LAMP_RULE[fl.lamp_menu]:lower(), true; end
    local n = 0;                                     -- the highest lamp number seen on this floor
    for i, s in pairs(seen) do if (s.role == 'lamp') then n = math.max(n, i - LAMP_FIRST + 1); end end
    if (n > math.max(3, run and run.size or 6)) then return 'Likely: ' .. LAMP_RULE.order:lower(), false; end
    if (n >= 2) then return 'Not the everyone-touches kind: all together or in order', false; end
    local left = n == 1 and lamp_spots_left() or nil;
    if (left ~= nil and left < 2) then return 'Likely: ' .. LAMP_RULE.code:lower(), false; end
    if (left ~= nil) then return ('One lamp so far, %d spots left to look for more'):format(left), false; end
    return 'Touch a lamp to learn its type', false;
end

-- What gets the light: the lamps of a lamp floor, the leader, the specified family, or the specified enemy once it is known.
local function lit_enemies()
    local out = {};
    if (fl.done or fl.objective == nil) then return out; end
    for i, s in pairs(seen) do
        if (s.live and ((s.role == 'lamp' and fl.objective == 'lamps' and cfg.beam_lamps) or (cfg.beam and ((s.role == fl.objective and (s.role == 'leader' or s.role == 'family')) or i == fl.target)))) then
            out[#out + 1] = i;
        end
    end
    table.sort(out);
    return out;
end

-- Your other characters: once a second each sends what it sees itself, what died, and what it learned by /check.
-- Only a character of your party on the same floor is listened to.
local function in_sight(s) return s.live or (s.fresh ~= nil and os.clock() < s.fresh); end
local share_at = 0;
local function share(now)
    if (not cfg.share or not link.usable() or run == nil or run.floor == 0 or now < share_at) then return; end
    share_at = now + 1;
    local out = {};
    for i, s in pairs(seen) do
        if (s.live) then out[#out + 1] = ('S,%d,%.1f,%.1f,%s'):format(i, s.x, s.y, s.name); end
    end
    for i, d in pairs(doors) do
        if (d.mine) then out[#out + 1] = ('D,%d,%.1f,%.1f,%d'):format(i, d.x, d.y, d.shut and 1 or 0); end
    end
    for _, i in ipairs(gone) do out[#out + 1] = ('G,%d'):format(i); end
    for i in pairs(fl.checked) do out[#out + 1] = ('C,%d'):format(i); end
    if (fl.target ~= nil) then out[#out + 1] = ('T,%d'):format(fl.target); end
    if (fl.lamp ~= nil) then out[#out + 1] = 'L,' .. fl.lamp; end
    if (fl.layout ~= nil) then
        out[#out + 1] = ('Y,%d'):format(fl.layout);
        for i, n in pairs(fl.looked) do if (n >= LOOK_TICKS) then out[#out + 1] = ('K,%d,%d'):format(fl.layout, i); end end
    end
    gone = {};
    if (#out == 0) then return; end
    link.send(('%s|%d|%s'):format(mm():GetParty():GetMemberName(0), run.floor, table.concat(out, ';')));
end

local function in_party(name)
    local p = mm():GetParty();
    for i = 1, 5 do
        if (p:GetMemberIsActive(i) == 1 and p:GetMemberName(i) == name) then return true; end
    end
    return false;
end
local function on_share(text)
    if (not cfg.share or not in_zone or run == nil or os.clock() < scan_at - 0.5) then return; end   -- (a new floor is still settling)
    local name, floor, body = text:match('^([^|]*)|(%d+)|(.*)$');
    if (name == nil or tonumber(floor) ~= run.floor or not in_party(name)) then return; end
    for part in body:gmatch('[^;]+') do
        local kind, rest = part:match('^(%a),(.*)$');
        local i = tonumber((rest or ''):match('^%d+'));
        if (kind == 'S') then
            local x, y, n = rest:match('^%d+,(%-?[%d%.]+),(%-?[%d%.]+),(.*)$');
            if (x ~= nil and ROLE[i] ~= nil and not (seen[i] and seen[i].live)) then
                local s = seen[i] or { idx = i, role = ROLE[i], name = n, live = false };
                s.x, s.y, s.fresh = tonumber(x), tonumber(y), os.clock() + 3;
                seen[i] = s;                         -- (the next scan works out its distance)
            end
        elseif (kind == 'D') then
            local x, y, shut = rest:match('^%d+,(%-?[%d%.]+),(%-?[%d%.]+),([01])$');
            x, y = tonumber(x), tonumber(y);
            if (x ~= nil and y ~= nil and i >= DOORS[1] and i <= DOORS[2] and not (doors[i] and door_near(x, y))) then
                doors[i] = { x = x, y = y, shut = shut == '1' };
            end
        elseif (kind == 'G') then
            if (i ~= nil and seen[i] and not seen[i].live) then seen[i] = nil; end
        elseif (kind == 'C') then
            if (i ~= nil) then fl.checked[i] = true; end
        elseif (kind == 'T') then
            if (fl.objective == 'enemy' and ROLE[i] == 'mob') then fl.target = i; end
        elseif (kind == 'L') then
            if (LAMP_RULE[rest] ~= nil) then fl.lamp = rest; end
        elseif (kind == 'K') then                    -- a lamp spot it found empty
            local k = tonumber(rest:match('^%d+,(%d+)$'));
            if (k ~= nil and i == fl.layout) then fl.looked[k] = LOOK_TICKS; end
        elseif (kind == 'Y') then
            if (fl.layout == nil and LAYOUTS[i or 0] ~= nil) then fl.layout = i; end
        end
    end
end
link.listen(function (text) vc.safe(on_share, text); end);

local function by_distance(a, b) return a.dist < b.dist; end
local function wanted()                              -- what this floor needs now, nearest first
    local out, want = {}, nil;
    if (fl.done) then want = { rune = true };
    elseif (fl.objective ~= nil) then want = WANTED[fl.objective]; end
    if (want == nil) then return out; end
    for i, s in pairs(seen) do
        if (s.dist ~= nil and want[s.role]) then
            local skip = (cfg.loot and s.role == 'nm')   -- (it has its own line)
                or fl.objective == 'enemy' and not fl.done
                and ((fl.target ~= nil and i ~= fl.target) or fl.checked[i]);
            if (not skip) then out[#out + 1] = s; end
        end
    end
    table.sort(out, by_distance);
    return out;
end
local function loot_list()                           -- NMs worth killing for loot, and their chests, nearest first
    local out = {};
    if (not cfg.loot) then return out; end
    for _, s in pairs(seen) do
        if (s.dist ~= nil and (s.role == 'nm' or s.role == 'crate')) then out[#out + 1] = s; end
    end
    table.sort(out, by_distance);
    return out;
end
local function loot_name(s) return s.role == 'crate' and 'Loot chest' or 'Loot NM: ' .. s.name; end
local function nearest_gear()
    local g = nil;
    for _, s in pairs(seen) do
        if (s.role == 'gear' and s.live and s.dist ~= nil and (g == nil or s.dist < g.dist)) then g = s; end
    end
    return g;
end

-------------------------------------------------------------------------------- learning the lamp types
-- The type is only said once a lamp is used. So keep what the server sent before that (the lamp itself, its Yes/No
-- menu) and file it under the type: a menu seen before names the type while it is still open. lamps.log keeps
-- the whole of it, to see whether the lamp gives itself away before it is touched at all.
local lamp_raw = {};                                 -- index -> the last entity packet of a lamp, as hex
local function hex(d, n) return (d:sub(1, n):gsub('.', function (c) return ('%02X'):format(c:byte()); end)); end

local function learn_lamp(kind)
    if (fl.menu ~= nil) then
        local known = cfg.lamp_menus[fl.menu];
        cfg.lamp_menus[fl.menu] = (known == nil or known == kind) and kind or 'both';
        settings.save();
    end
    local f = io.open(addon.path:gsub('[\\/]+$', '') .. '\\lamps.log', 'a');
    if (f == nil) then return; end
    f:write(('%s floor %d type %s menu %s\n'):format(os.date('%Y-%m-%d %H:%M:%S'), run and run.floor or 0, kind, fl.menu or 'none'));
    for i, s in pairs(seen) do
        if (s.role == 'lamp') then
            f:write(('  lamp %d status %s at %.1f %.1f packet %s\n'):format(i - LAMP_FIRST + 1, tostring(s.status), s.x, s.y, lamp_raw[i] or 'none'));
        end
    end
    f:close();
end

local function on_lamp_menu(sig)
    fl.menu = sig;
    local kind = cfg.lamp_menus[sig];
    if (fl.lamp == nil and LAMP_RULE[kind or ''] ~= nil) then
        fl.lamp_menu = kind;
        callout('lamps', LAMP_RULE[kind] .. '.');
    end
end

-------------------------------------------------------------------------------- what the server says
local function on_line(s)
    local n = tonumber(s:match('Welcome to Floor (%d+)'));
    if (n ~= nil) then
        if (run == nil) then run = new_run(); end
        if (run.first == 0) then run.first = n; end
        run.floor, run.size = n, math.max(run.size, party_size());
        new_floor();
        map_open = cfg.map;
        fl.call_at = os.clock() + 1.5;               -- the objective and gear lines follow at once: one callout for all
        save_run();
        return;
    end
    if (s:find('Commencing Nyzul Isle Investigation', 1, true)) then
        run = new_run();
        new_floor();
        save_run();
        return;
    end
    for _, o in ipairs(OBJECTIVES) do
        if (s:find('Objective: ' .. o[1], 1, true)) then
            if (fl.objective ~= o[2]) then fl.objective = o[2]; save_run(); end
            return;
        end
    end
    if (s:find('Avoid discovery by archaic gears', 1, true)) then fl.gears = 'avoid'; save_run(); return; end
    if (s:find('Do not destroy archaic gears', 1, true)) then fl.gears = 'nokill'; save_run(); return; end

    n = tonumber(s:match('Floor (%d+) objective complete'));
    if (n ~= nil) then
        if (run == nil) then run = new_run(); run.first, run.floor = n, n; end
        if (not fl.done) then
            fl.done = true;
            run.cleared[#run.cleared + 1] = n;
            callout('clear', ('Floor %d clear. Head for the Rune of Transfer.'):format(n));
            save_run();
        end
        return;
    end
    if (s:find('Skipping floor...', 1, true)) then   -- a skipped floor pays no tokens
        fl.done = true;
        if (run ~= nil) then run.skipped = run.skipped + 1; end
        save_run();
        return;
    end
    if (s:find('Potential token reward reduced', 1, true)) then
        if (run ~= nil) then run.cuts = run.cuts + 1; save_run(); end
        return;
    end

    local lamp = nil;
    if (s:find('certification code', 1, true)) then lamp = 'code';
    elseif (s:find('unless all other lamps are activated at the same time', 1, true)) then lamp = 'all';
    elseif (s:find('lamp must be activated in a specific order', 1, true)) then lamp = 'order'; end
    if (lamp ~= nil) then
        if (fl.lamp ~= lamp) then
            fl.lamp = lamp;
            learn_lamp(lamp);
            callout('lamps', LAMP_RULE[lamp] .. '.');
        end
        return;
    end

    n = tonumber(s:match('You obtain (%d+) tokens?!'));
    if (n ~= nil) then
        local guess = estimate();
        dbg(('paid %d tokens, estimated %d'):format(n, guess));
        local h = T{ at = os.time(), first = run and run.first or 0, last = run and run.floor or 0,
                     cleared = run and #run.cleared or 0, tokens = n };
        table.insert(cfg.history, 1, h);
        while (#cfg.history > MAX_HISTORY) do table.remove(cfg.history); end
        run = nil;
        new_floor();
        save_run();
    end
end

ashita.events.register('text_in', 'nyzul_text', function (e)
    if (e.injected or mm():GetParty():GetMemberZone(0) ~= ZONE) then return; end
    local m = (tonumber(e.mode) or 0) % 256;
    if ((m >= 1 and m <= 15) or (m >= 212 and m <= 215)) then return; end   -- players talking
    local s = (e.message or ''):gsub('[\30\31\127].', ''):gsub('%c', '');
    vc.safe(on_line, s);
end);

-- Your own /check: the specified enemy is the ordinary enemy that is "Impossible to gauge" (message 249).
-- Any other answer (170 to 178) rules that one out.
-- Does anything set the specified enemy apart before it is checked? When it is found, enemies.log keeps what the server
-- had sent about it (*) and about the other enemies in view, to compare. Nothing is sent to find out.
local function learn_enemy(idx)
    local f = io.open(addon.path:gsub('[\\/]+$', '') .. '\\enemies.log', 'a');
    if (f == nil) then return; end
    f:write(('%s floor %d\n'):format(os.date('%Y-%m-%d %H:%M:%S'), run and run.floor or 0));
    local ent = mm():GetEntity();
    for i, s in pairs(seen) do
        if (s.role == 'mob' and s.live) then
            f:write(('%s #%d %s flags %X %X %X packet %s\n'):format(i == idx and '*' or ' ', i, s.name, ent:GetRenderFlags0(i),
                ent:GetRenderFlags1(i), ent:GetRenderFlags2(i), mob_raw[i] and hex(mob_raw[i], 0x48) or 'none'));
        end
    end
    f:close();
end
local function on_check(idx, message)
    if (fl.objective ~= 'enemy' or fl.done or ROLE[idx] ~= 'mob') then return; end
    if (message == 249) then
        if (fl.target ~= idx) then vc.safe(learn_enemy, idx); end
        fl.target = idx;
        local s, ent = seen[idx], mm():GetEntity();
        dbg(('specified enemy #%d, render flags %X %X %X'):format(idx, ent:GetRenderFlags0(idx), ent:GetRenderFlags1(idx), ent:GetRenderFlags2(idx)));
        callout('target', ('Specified enemy found: %s.'):format(s and s.name or ent:GetName(idx) or '?'));
    elseif (message >= 170 and message <= 178) then
        fl.checked[idx] = true;
    end
end

-- The automatic /check: the nearest regular enemy in range that nobody has checked yet, one at a time, until the
-- specified enemy is found. The server logs a check from more than 50 yalms away, so the range stops at 45.
local CHECK_EVERY, CHECK_AGAIN, CHECK_TRIES = 1.0, 6, 2;
local check_at = 0;
local function auto_check(now)
    if (not cfg.check_auto or fl.objective ~= 'enemy' or fl.done or fl.target ~= nil or now < check_at) then return; end
    local best = nil;
    for i, s in pairs(seen) do
        local a = fl.asked[i];
        if (s.role == 'mob' and s.live and not fl.checked[i] and s.dist <= math.min(cfg.check_range, 45)
            and (a == nil or (a.n < CHECK_TRIES and now >= a.at + CHECK_AGAIN)) and (best == nil or s.dist < best.dist)) then
            best = s;
        end
    end
    if (best == nil) then return; end
    local i, id = best.idx, mm():GetEntity():GetServerId(best.idx) or 0;
    fl.asked[i] = { at = now, n = (fl.asked[i] and fl.asked[i].n or 0) + 1 };
    check_at = now + CHECK_EVERY;
    if (id == 0) then return; end
    local function b(v, k) return math.floor(v / 256 ^ k) % 256; end
    AshitaCore:GetPacketManager():AddOutgoingPacket(0x0DD,
        { 0xDD, 0x08, 0, 0, b(id, 0), b(id, 1), b(id, 2), b(id, 3), b(i, 0), b(i, 1), 0, 0, 0, 0, 0, 0 });
    dbg(('auto check #%d %s at %d yalms'):format(i, best.name, best.dist));
end

local function u16(d, o) return d:byte(o + 1) + d:byte(o + 2) * 256; end

ashita.events.register('packet_in', 'nyzul_in', function (e)
    vc.safe(tags.packet_in, e);
    if (e.id == 0x00A) then
        stop_test();
        in_zone = false;
        new_floor();
        calls = {};
    elseif (e.id == 0x029 and in_zone and #e.data >= 0x1A) then
        vc.safe(on_check, u16(e.data, 0x16), u16(e.data, 0x18));
    elseif (e.id == 0x00E and #e.data >= 0x0A and ROLE[u16(e.data, 0x08)] == 'lamp') then
        lamp_raw[u16(e.data, 0x08)] = hex(e.data, 0x48);
    elseif (e.id == 0x00E and #e.data >= 0x30 and ROLE[u16(e.data, 0x08)] == 'mob') then
        local i = u16(e.data, 0x08);
        if (mob_raw[i] == nil and bit.band(e.data:byte(0x0B), 0x07) == 0x07) then mob_raw[i] = e.data; end   -- (position, state and health all in it)
    elseif (e.id == 0x032 and in_zone and #e.data >= 0x0E and ROLE[u16(e.data, 0x08)] == 'lamp') then
        vc.safe(on_lamp_menu, ('32:%d'):format(u16(e.data, 0x0C)));
    elseif (e.id == 0x034 and in_zone and #e.data >= 0x2E and ROLE[u16(e.data, 0x28)] == 'lamp') then
        vc.safe(on_lamp_menu, ('34:%d:%s'):format(u16(e.data, 0x2C), hex(e.data:sub(0x09), 0x20)));
    end
end);

-- Lamps you touch, numbered in the order you touched them (for a floor where the order matters).
ashita.events.register('packet_out', 'nyzul_out', function (e)
    vc.safe(tags.packet_out, e);
    if (e.id ~= 0x01A or not in_zone or fl.objective ~= 'lamps' or #e.data < 0x0C) then return; end
    local idx = u16(e.data, 0x08);
    if (u16(e.data, 0x0A) ~= 0 or ROLE[idx] ~= 'lamp') then return; end
    if (fl.touched[#fl.touched] ~= idx) then
        fl.touched[#fl.touched + 1] = idx;
        if (fl.lamp == 'order') then
            callout('lamps', ('Touch %d: lamp %d.'):format(#fl.touched, fl.num[idx] or idx - LAMP_FIRST + 1));
        end
    end
end);

-------------------------------------------------------------------------------- the box

local function draw_arrow(dl, x, y, r, a, col)       -- a: 0 is straight ahead of the camera, clockwise
    local sx, sy = math.sin(a), -math.cos(a);
    dl:AddTriangleFilled({ x + sx * r, y + sy * r },
        { x - sx * r * 0.7 - sy * r * 0.65, y - sy * r * 0.7 + sx * r * 0.65 },
        { x - sx * r * 0.7 + sy * r * 0.65, y - sy * r * 0.7 - sx * r * 0.65 }, vc.u32(col));
end

local LOOT, MAP_GOLD, BLACK, FAINT = { 1.00, 0.45, 0.75, 1 }, { 1.00, 0.80, 0.20, 1 }, { 0, 0, 0, 0.8 }, { 0.45, 0.47, 0.52, 1 };
local function hex_color(h)
    local r, g, b = tostring(h):match('^#(%x%x)(%x%x)(%x%x)$');
    if (r == nil) then return C.acc; end
    return { tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255, 1 };
end

-- What gets a number, the same one on the map and in the box: lamps, leaders, specified enemies, loot and, once the
-- floor is clear, the rune. The many plain enemies of the other floors stay small dots.
local function mark_color(s)
    if (s.role == 'rune') then return fl.done and MAP_GOLD or nil; end
    if (s.role == 'nm' or s.role == 'crate') then return cfg.loot and LOOT or nil; end
    if (fl.done) then return nil; end
    if (s.role == 'lamp') then return fl.objective == 'lamps' and MAP_GOLD or nil; end
    if (s.idx == fl.target or s.role == fl.objective) then return hex_color(cfg.beam_color); end
    return nil;
end
local function number_of(s)                          -- kept for as long as the thing is there; a freed number is used again
    local n = fl.num[s.idx];
    if (n ~= nil) then return n; end
    local used = {};
    for _, k in pairs(fl.num) do used[k] = true; end
    n = 1;
    while (used[n]) do n = n + 1; end
    fl.num[s.idx] = n;
    return n;
end

local function draw_star(dl, x, y, r, col)
    local c = vc.u32(col);
    local lx, ly = x, y - r;
    for i = 1, 10 do                                 -- five points, going round from the top
        local a, d = i * math.pi / 5, i % 2 == 0 and r or r * 0.5;
        local nx, ny = x + math.sin(a) * d, y - math.cos(a) * d;
        dl:AddTriangleFilled({ x, y }, { lx, ly }, { nx, ny }, c);
        lx, ly = nx, ny;
    end
end

-- A numbered mark: a star for the rune, a diamond for a loot NM, a square for a chest, a circle for the rest.
local function draw_badge(dl, x, y, r, role, n, col, faded)
    col = faded and vc.alpha(col, 0.5) or col;
    for _, q in ipairs({ { 1.5, BLACK }, { 0, col } }) do
        local c = vc.u32(q[2]);
        if (role == 'rune') then
            draw_star(dl, x, y, r * 1.6 + q[1] * 1.6, q[2]);
        elseif (role == 'nm') then
            local e = r * 1.3 + q[1];
            dl:AddTriangleFilled({ x - e, y }, { x, y - e }, { x + e, y }, c);
            dl:AddTriangleFilled({ x - e, y }, { x + e, y }, { x, y + e }, c);
        elseif (role == 'crate') then
            local e = r * 0.9 + q[1];
            dl:AddRectFilled({ x - e, y - e }, { x + e, y + e }, c, 2);
        else
            dl:AddCircleFilled({ x, y }, r + q[1], c);
        end
    end
    local text = tostring(n);
    local w, h = vc.xy(imgui.CalcTextSize(text));
    dl:AddText({ math.floor(x - w / 2 + 0.5), math.floor(y - h / 2 + 0.5) }, vc.u32({ 0.05, 0.05, 0.08, 1 }), text);
end

local function box_rows()                            -- { name, distance text, dx, dy, colour, mark = { number, role, colour, faded } }
    local rows, marks = {}, {};
    for i in pairs(fl.num) do
        if (seen[i] == nil or mark_color(seen[i]) == nil) then fl.num[i] = nil; end
    end
    local function add(s, name, col)
        local m, c = nil, mark_color(s);
        if (c ~= nil) then
            m = { number_of(s), s.role, c, not in_sight(s) };
            marks[s.idx] = m;
        end
        rows[#rows + 1] = { name, ('%dy %s'):format(s.dist, compass(s.dx, s.dy)), s.dx, s.dy, col, mark = m };
    end
    local all, list = wanted(), {};                  -- (regular enemies are dots on the map only)
    for _, s in ipairs(all) do
        if (mark_color(s) ~= nil) then list[#list + 1] = s; end
    end
    for k = 1, math.min(#list, cfg.rows) do
        local s = list[k];
        local col = in_sight(s) and C.text or C.mute;     -- grey: where it was last seen
        if (fl.done or s.idx == fl.target) then col = C.good; end
        add(s, s.role == 'lamp' and 'Lamp' or s.name, col);
    end
    for k, s in ipairs(loot_list()) do
        if (k > 4) then break; end
        add(s, loot_name(s), in_sight(s) and LOOT or C.mute);
    end
    if (cfg.show_gears and fl.gears ~= nil and not fl.done) then
        local g = nearest_gear();
        if (g ~= nil) then add(g, g.name, g.dist <= cfg.gear_warn and C.bad or C.gold); end
    end
    return rows, #all, marks, math.max(0, #list - cfg.rows);
end

-------------------------------------------------------------------------------- the scaling box and the resize triangle
local function mouse()
    local io = imgui.GetIO();
    return tonumber(io.MousePos.x) or 0, tonumber(io.MousePos.y) or 0;
end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)); end

-- The menu window's own < 100% > box, on the current line. Returns the new scale when an arrow was clicked.
local function scaler(id, sc)
    local x, y = vc.screen_pos();
    local h = imgui.GetTextLineHeight();
    local tw, th = vc.xy(imgui.CalcTextSize('000%'));
    local new, dl = nil, imgui.GetWindowDrawList();
    local function arrow(name, ax, dir)
        local hit = imgui.InvisibleButton('##nyzul_' .. id .. name, { h * 1.2, h });
        local hov = imgui.IsItemHovered();
        local mx, my, e = ax + h * 0.6, y + h / 2, h * 0.24;
        local c = vc.u32(hov and C.text or C.dim);
        dl:AddLine({ mx - dir * e * 0.5, my - e }, { mx + dir * e * 0.5, my }, c, 1.5);
        dl:AddLine({ mx + dir * e * 0.5, my }, { mx - dir * e * 0.5, my + e }, c, 1.5);
        if (hit) then new = clamp(math.floor((sc + dir * 0.05) * 20 + 0.5) / 20, 0.6, 2); end
    end
    dl:AddRect({ x, y - 1 }, { x + h * 2.4 + tw, y + h + 1 }, vc.u32(C.line), 4, 0, 1);
    arrow('down', x, -1);
    imgui.SameLine(0, 0);
    local text = ('%d%%'):format(math.floor(sc * 100 + 0.5));
    dl:AddText({ x + h * 1.2 + (tw - vc.xy(imgui.CalcTextSize(text))) / 2, y + (h - th) / 2 }, vc.u32(C.text), text);
    imgui.Dummy({ tw, h });
    imgui.SameLine(0, 0);
    arrow('up', x + h * 1.2 + tw, 1);
    return new;
end

-- The triangle in the bottom right corner. It is not an ImGui item (one there would make a window that fits itself
-- round its contents grow for ever), so the window is told not to move while the mouse is on it.
local grips = { box = {}, map = {} };
local function grip(g, value, on_drag, on_done)
    local wx, wy = vc.xy(imgui.GetWindowPos());
    local ww, wh = vc.xy(imgui.GetWindowSize());
    local x1, y1, e = wx + ww, wy + wh, 16;
    local mx, my = mouse();
    local over = imgui.IsWindowHovered() and mx > x1 - e - 2 and mx <= x1 and my > y1 - e - 2 and my <= y1;
    if (g.drag ~= nil) then
        if (imgui.IsMouseDown(0)) then on_drag(g.drag, mx - g.drag.x, my - g.drag.y);
        else g.drag = nil; on_done(); end
    elseif (over and g.hot and imgui.IsMouseClicked(0)) then
        g.drag = { x = mx, y = my, w = ww, h = wh, from = value };
    end
    g.hot = over or g.drag ~= nil;
    imgui.GetWindowDrawList():AddTriangleFilled({ x1 - 3, y1 - e }, { x1 - 3, y1 - 3 }, { x1 - e, y1 - 3 },
        vc.u32(g.hot and { 1, 1, 1, 0.8 } or { 0.85, 0.85, 0.85, 0.35 }));
end

-- The time left. instancetimer keeps when it runs out in a small file (zone, then os.time()), so that is asked once a
-- second. Without it: half an hour from the start of the run.
local RUN_TIME = 30 * 60;
local clock = { at = 0, ends = nil, rough = false };
local function read_clock(now)
    if (now < clock.at) then return; end
    clock.at, clock.ends, clock.rough = now + 1, nil, false;
    if (not cfg.map_time) then return; end
    local name = mm():GetParty():GetMemberName(0) or '';
    local f = io.open(('%s\\..\\instancetimer\\itimer_%s.txt'):format(addon.path:gsub('[\\/]+$', ''), name), 'r');
    if (f ~= nil) then
        local zone, ends = (f:read('*a') or ''):match('(%d+)%s+(%d+)');
        f:close();
        if (tonumber(zone) == ZONE) then clock.ends = tonumber(ends); end
    end
    if (clock.ends == nil and run ~= nil and run.first > 0) then clock.ends, clock.rough = run.at + RUN_TIME, true; end
end
local function time_left()                           -- text and its color, or nil
    local left = clock.ends ~= nil and clock.ends - os.time() or -1;
    if (left < 0) then return nil; end
    return ('%s%d:%02d'):format(clock.rough and '~' or '', math.floor(left / 60), left % 60),
        left <= 5 * 60 and C.bad or left <= 10 * 60 and C.gold or C.text;
end

local win = vc.new_state('map');
local function push_back(a)                          -- the background, and an outline that fades with it
    imgui.PushStyleColor(ImGuiCol_WindowBg, vc.alpha(C.bg, a));
    imgui.PushStyleColor(ImGuiCol_Border, vc.alpha(C.line, (C.line[4] or 1) * math.min(1, a * 2)));
end

-- A right click on the map or the list opens the menu. A right drag doesn't: that turns the camera when the window is
-- locked. (A locked window isn't told about the mouse, so where it is counts.)
local function menu_click(g, locked)
    local mx, my = mouse();
    if (imgui.IsMouseClicked(1)) then
        local wx, wy = vc.xy(imgui.GetWindowPos());
        local ww, wh = vc.xy(imgui.GetWindowSize());
        local over = mx >= wx and mx < wx + ww and my >= wy and my < wy + wh and (locked or imgui.IsWindowHovered());
        g.right = over and { mx, my } or nil;
    elseif (g.right ~= nil and imgui.IsMouseReleased(1)) then
        if (math.abs(mx - g.right[1]) < 5 and math.abs(my - g.right[2]) < 5) then win.open[1] = true; end
        g.right = nil;
    end
end
local box = { at = 0, rows = {}, total = 0, marks = {}, more = 0 };

local function box_hint()
    if (fl.done) then return box.total > 0 and 'Floor clear. To the rune:' or 'Floor clear. Rune of Transfer not seen yet.', C.good; end
    if (fl.objective == nil) then return 'Touch the Rune of Transfer to see the objective.', C.dim; end
    if (fl.objective == 'enemy' and fl.target == nil) then
        local n = 0;
        for _ in pairs(fl.checked) do n = n + 1; end
        if (cfg.check_auto) then return ('Checking the enemies in range for you (%d ruled out)'):format(n), C.dim; end
        return ('/check the white dots: "Impossible to gauge" is it (%d ruled out)'):format(n), C.dim;
    end
    if (fl.objective == 'lamps') then
        return lamp_type(), C.gold;
    end
    if (box.total == 0) then return (cfg.loot and fl.objective == 'all' and #box.rows > 0) and 'Only NMs in sight.' or 'None seen yet.', C.dim; end
    if (fl.objective ~= 'leader') then return ('%d seen'):format(box.total), C.dim; end
    return nil;
end

local function draw_rows(sc)                          -- number, arrow, name, distance
    local lw, any = 0, false;
    for _, r in ipairs(box.rows) do
        lw = math.max(lw, (vc.xy(imgui.CalcTextSize(r[1]))));
        any = any or r.mark ~= nil;
    end
    local heading = #box.rows > 0 and camera_heading() or nil;
    local x0 = imgui.GetCursorPosX();
    local h = imgui.GetTextLineHeight();
    local n = any and h * 1.5 + 4 * sc or 0;         -- (room for the numbers)
    for _, r in ipairs(box.rows) do
        local x, y = vc.screen_pos();
        local dl = imgui.GetWindowDrawList();
        if (r.mark ~= nil) then draw_badge(dl, x + h * 0.7, y + h * 0.5, h * 0.52, r.mark[2], r.mark[1], r.mark[3], r.mark[4]); end
        if (heading ~= nil) then
            draw_arrow(dl, x + n + h * 0.5, y + h * 0.5, h * 0.42, math.atan2(-r[3], -r[4]) - heading, r[5]);
        end
        imgui.Dummy({ n + h, any and h * 1.25 or h });
        imgui.SameLine(x0 + n + h + 6 * sc);
        imgui.TextColored(r[5], r[1]);
        imgui.SameLine(x0 + n + h + lw + 20 * sc);
        imgui.TextColored(r[5], r[2]);
    end
end

local function draw_box()
    local preview = win.open[1] and win.page == 'box' and not in_zone and test == nil;
    if (not cfg.box or not (in_zone or test ~= nil or preview)) then return; end
    if (not preview and cfg.combine and map_open) then return; end   -- (its lines are under the map)
    local sc = tonumber(cfg.box_scale) or 1;
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoResize, ImGuiWindowFlags_AlwaysAutoResize,
        ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_NoFocusOnAppearing,
        ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoSavedSettings,
        cfg.box_locked and bit.bor(ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoInputs) or grips.box.hot and ImGuiWindowFlags_NoMove or 0);
    imgui.SetNextWindowPos({ cfg.box_x, cfg.box_y }, ImGuiCond_Once);
    push_back(cfg.box_bg);
    imgui.PushStyleVar(ImGuiStyleVar_WindowRounding, 6 * sc);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 10 * sc, 7 * sc });
    if (imgui.Begin('Nyzul###nyzul_box', { true }, flags)) then
        vc.safe(function ()
            imgui.SetWindowFontScale(sc);
            local floor = run ~= nil and run.floor or 0;
            local head = preview or not map_open;    -- (the map shows the floor and the objective itself)
            local function scale_row(beside)
                if (cfg.box_locked) then return; end
                if (beside) then imgui.SameLine(0, 14 * sc); end
                local new = scaler('box', sc);
                if (new ~= nil) then cfg.box_scale = new; settings.save(); end
            end
            if (head) then
                imgui.TextColored(C.teal, floor > 0 and ('NYZUL  FLOOR %d'):format(floor) or 'NYZUL');
                local left, col = time_left();
                if (left ~= nil and not preview) then imgui.SameLine(0, 14 * sc); imgui.TextColored(col, left); end
                scale_row(true);
            end
            if (preview) then
                imgui.TextColored(C.dim, 'Shown here so you can place it. Drag it where you want it.');
            else
                if (head) then imgui.TextColored(C.text, fl.objective and OBJ_LABEL[fl.objective] or 'Objective not known yet'); end
                if (fl.gears ~= nil and not fl.done) then imgui.TextColored(C.bad, GEAR_RULE[fl.gears]); end
                local hint, hint_col = box_hint();
                if (hint ~= nil) then imgui.TextColored(hint_col, hint); end

                draw_rows(sc);
                if (box.more > 0) then imgui.TextColored(C.mute, ('and %d more'):format(box.more)); end
                if (run ~= nil and run.floor > 0) then
                    imgui.TextColored(C.gold, ('%d cleared   about %s tokens'):format(#run.cleared, vc.commas(estimate())));
                end
                if (not head) then scale_row(floor > 0); end
            end
            menu_click(grips.box, cfg.box_locked);
            if (not cfg.box_locked) then             -- (the box fits its text, so dragging the triangle sizes the text)
                grip(grips.box, sc, function (d, dx, dy)
                    cfg.box_scale = clamp(d.from * math.max((d.w + dx) / d.w, (d.h + dy) / d.h), 0.6, 2);
                end, settings.save);
            end
            if (not cfg.box_locked and imgui.IsMouseReleased(0)) then
                local x, y = vc.xy(imgui.GetWindowPos());
                if (math.abs(x - cfg.box_x) > 0.5 or math.abs(y - cfg.box_y) > 0.5) then
                    cfg.box_x, cfg.box_y = math.floor(x), math.floor(y);
                    settings.save();
                end
            end
        end);
    end
    imgui.End();
    imgui.PopStyleVar(2);
    imgui.PopStyleColor(2);
end

-------------------------------------------------------------------------------- the map
-- floors.lua holds the plan of every block of rooms in the zone. The one you stand in is drawn, north up.
local function my_spot()
    if (test ~= nil) then return test.x, test.y; end
    local ent, me = mm():GetEntity(), me_index();
    return ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
end
local flip, votes = 1, { 0, 0 };                     -- (should the plans turn out upside down against the game's y, it turns them)

local function plan_at(x, y)
    for _, p in ipairs(PLANS) do
        local b = p.bounds;
        if (x >= b[1] - 4 and x <= b[3] + 4 and y >= b[2] - 4 and y <= b[4] + 4) then return p; end
    end
    return nil;
end
local function room_at(x, y)                          -- the room or corridor of the plan at a point, or nil
    local p = plan_at(x, y);
    if (p == nil) then return nil; end
    for _, r in ipairs(p.rooms) do
        for i = 1, #r, 4 do
            if (x >= r[i] and x <= r[i + 2] and y >= r[i + 1] and y <= r[i + 3]) then return r; end
        end
    end
    return nil;
end
local function has(list, v)
    for _, k in ipairs(list) do if (k == v) then return true; end end
    return false;
end
-- Which layout this floor is: the one whose rune is in sight. (Just after a transfer the last floor's rune can still
-- show, so you must be standing in a room of it, and the nearest one counts.)
local function find_layout(plan, n, x, y)
    local best, near = nil, 1e9;
    for _, s in pairs(seen) do
        if (s.role == 'rune' and in_sight(s)) then
            for i, lay in ipairs(LAYOUTS) do
                local d = (s.x - x) ^ 2 + (s.y * flip - y) ^ 2;
                if (d < near and math.abs(s.x - lay.x) < 6 and math.abs(s.y - lay.y) < 6 and plan_at(lay.x, lay.y * flip) == plan
                    and (n == nil or has(lay.rooms, n))) then
                    best, near = i, d;
                end
            end
        end
    end
    if (best ~= nil and best ~= fl.layout) then
        fl.layout = best;
        dbg(('layout %d'):format(best));
        save_run();
    end
    local lay = LAYOUTS[fl.layout or 0];
    if (lay == nil or n == nil or plan_at(lay.x, lay.y * flip) ~= plan or not has(lay.rooms, n)) then return nil; end
    return lay;                                      -- (standing outside it: the list is wrong here, so go by the doors)
end
-- The rooms that can be reached: those of the layout when it is known, else from where you, your party and everything seen stand, through every doorway without a
-- shut door in it. The doors change as the game shows them, so this is worked out again on each tick.
local reach = {};                                    -- { plan, rooms = { [n] = true }, shut = { doors to draw }, bounds }
local function find_reach()
    local ent = mm():GetEntity();
    local x, y = my_spot();
    y = y * flip;
    local plan = plan_at(x, y);
    if (plan == nil) then reach = {}; return; end
    local number = {};
    for n, room in ipairs(plan.rooms) do number[room] = n; end
    local rooms, todo = {}, {};
    local function start(sx, sy)
        local n = plan_at(sx, sy) == plan and number[room_at(sx, sy)] or nil;
        if (n ~= nil and not rooms[n]) then rooms[n] = true; todo[#todo + 1] = n; end
    end
    start(x, y);
    if (#todo == 0) then                             -- (between two rooms: as it was)
        if (reach.plan == plan) then return; end
        reach = {};
        return;
    end
    local lay = find_layout(plan, todo[1], x, y);
    for _, s in pairs(seen) do
        if (in_sight(s)) then start(s.x, s.y * flip); end
    end
    for room in pairs(fl.visited) do
        local n = number[room];
        if (n ~= nil and not rooms[n]) then rooms[n] = true; todo[#todo + 1] = n; end
    end
    local party = mm():GetParty();
    for i = 1, 5 do
        local idx = party:GetMemberIsActive(i) == 1 and party:GetMemberZone(i) == ZONE and party:GetMemberTargetIndex(i) or 0;
        if (idx ~= 0) then start(ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx) * flip); end
    end
    local next_to, shut, L = {}, {}, plan.links;
    for i = 1, #L, 4 do
        local a, b, door = L[i], L[i + 1], nil;
        for _, d in pairs(doors) do
            if (d.shut and math.abs(d.x - L[i + 2]) < 8 and math.abs(d.y * flip - L[i + 3]) < 8) then door = d; end
        end
        if (door ~= nil) then shut[#shut + 1] = { a, b, door };
        else
            next_to[a], next_to[b] = next_to[a] or {}, next_to[b] or {};
            table.insert(next_to[a], b);
            table.insert(next_to[b], a);
        end
    end
    if (lay ~= nil) then
        rooms, todo = {}, {};
        for _, n in ipairs(lay.rooms) do rooms[n] = true; end
    end
    while (#todo > 0) do
        for _, n in ipairs(next_to[table.remove(todo)] or {}) do
            if (not rooms[n]) then rooms[n] = true; todo[#todo + 1] = n; end
        end
    end
    local out = { plan = plan, rooms = rooms, shut = {}, bounds = { 1e9, 1e9, -1e9, -1e9 } };
    for _, d in ipairs(shut) do
        if (rooms[d[1]] or rooms[d[2]]) then out.shut[#out.shut + 1] = d[3]; end
    end
    local b = out.bounds;
    for n in pairs(rooms) do
        local room = plan.rooms[n];
        for i = 1, #room, 4 do
            b[1], b[2] = math.min(b[1], room[i]), math.min(b[2], room[i + 1]);
            b[3], b[4] = math.max(b[3], room[i + 2]), math.max(b[4], room[i + 3]);
        end
    end
    reach = out;
end
local function visit()
    if (not cfg.visited) then return; end
    local ent, me = mm():GetEntity(), me_index();
    local r = room_at(ent:GetLocalPositionX(me), ent:GetLocalPositionY(me) * flip);
    if (r ~= nil) then fl.visited[r] = true; end
end
local function check_flip()
    local ent, me = mm():GetEntity(), me_index();
    local x, y = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
    if (x == 0 and y == 0) then return; end
    local a, b = room_at(x, y) ~= nil, room_at(x, -y) ~= nil;
    if (a == b) then return; end                     -- both or neither: says nothing
    votes[a and 1 or 2] = votes[a and 1 or 2] + 1;
    local want = votes[2] > votes[1] and -1 or 1;
    if (want ~= flip) then
        flip = want;
        fl.visited = {};
        dbg(('floor plans turned: y times %d'):format(flip));
    end
end

local ROOM, SHUT = { 0.27, 0.40, 0.60, 1 }, { 0.90, 0.30, 0.30, 1 };
local FRIEND = { 0.36, 0.78, 1.00, 1 };

local function draw_plan(size)
    local ent = mm():GetEntity();
    local px, py = my_spot();
    local plan = plan_at(px, py * flip);
    if (plan == nil) then
        imgui.TextColored(C.dim, 'No plan for where you are standing.');
        return;
    end
    local x0, y0 = vc.screen_pos();
    imgui.Dummy({ size, size });
    local dl = imgui.GetWindowDrawList();
    local wheel = imgui.IsItemHovered() and tonumber(imgui.GetIO().MouseWheel) or 0;
    if (wheel ~= 0) then
        local by = wheel > 0 and 1.15 or 1 / 1.15;
        if (cfg.map_follow) then cfg.map_radius = clamp(cfg.map_radius / by, 15, 300);
        else cfg.map_zoom = clamp(cfg.map_zoom * by, 0.5, 10); end
        if (math.abs(cfg.map_zoom - 1) < 0.05) then cfg.map_zoom = 1; end
        save_at = os.clock() + 1;                    -- (saved once the wheel rests)
    end
    local only = cfg.map_reach and reach.plan == plan and reach.rooms or nil;
    local b = only and reach.bounds or plan.bounds;
    local mx, my = (b[1] + b[3]) / 2, (b[2] + b[4]) / 2;
    local k = math.min(size / (math.max(b[3] - b[1], b[4] - b[2]) + 16), size / 90) * cfg.map_zoom;
    if (cfg.map_follow) then mx, my, k = px, py * flip, size / (2 * cfg.map_radius);
    else                                             -- zoomed in: round you, but not past the edge of the floor
        local half = size / 2 / k - 8;
        if (b[3] - b[1] > 2 * half) then mx = clamp(px, b[1] + half, b[3] - half); end
        if (b[4] - b[2] > 2 * half) then my = clamp(py * flip, b[2] + half, b[4] - half); end
    end
    local cx, cy = x0 + size / 2, y0 + size / 2;
    local function at(x, y) return cx + (x - mx) * k, cy - (y * flip - my) * k; end

    dl:PushClipRect({ x0, y0 }, { x0 + size, y0 + size }, true);
    local plain, been = vc.u32(vc.alpha(ROOM, cfg.map_alpha)), vc.u32(vc.alpha(hex_color(cfg.visit_color), cfg.map_alpha));
    for n, r in ipairs(plan.rooms) do
        local room = (cfg.visited and fl.visited[r]) and been or plain;
        for i = 1, (only == nil or only[n]) and #r or 0, 4 do
            local ax, ay = math.floor(cx + (r[i] - mx) * k), math.floor(cy - (r[i + 3] - my) * k);   -- (whole pixels: no seams)
            local bx, by = math.floor(cx + (r[i + 2] - mx) * k), math.floor(cy - (r[i + 1] - my) * k);
            if (bx > x0 and ax < x0 + size and by > y0 and ay < y0 + size) then
                dl:AddRectFilled({ ax, ay }, { bx, by }, room);
            end
        end
    end
    local d = math.max(2.5, 2.5 * k);
    for _, s in pairs(only and reach.shut or doors) do
        local x, y = at(s.x, s.y);
        if (s.shut) then dl:AddRectFilled({ x - d, y - d }, { x + d, y + d }, vc.u32(SHUT)); end
    end

    local function dot(s, radius, col)
        local x, y = at(s.x, s.y);
        dl:AddCircleFilled({ x, y }, radius + 1.5, vc.u32(BLACK));
        dl:AddCircleFilled({ x, y }, radius, vc.u32((s.role ~= nil and not in_sight(s)) and vc.alpha(col, 0.55) or col));
    end
    local badges = {};
    for i, s in pairs(seen) do
        local m, c = box.marks[i], mark_color(s);
        if (m ~= nil) then
            local x, y = at(s.x, s.y);
            badges[#badges + 1] = { x = x, y = y, tx = x, ty = y, m = m };
        elseif (c ~= nil) then dot(s, 4, c);         -- (more of them than the box lists)
        elseif (s.role == 'rune') then               -- (not to be used yet: smaller, and it doesn't blink)
            local x, y = at(s.x, s.y);
            draw_star(dl, x, y, 10, BLACK);
            draw_star(dl, x, y, 8, in_sight(s) and MAP_GOLD or vc.alpha(MAP_GOLD, 0.55));
        elseif (s.role == 'gear' and fl.gears ~= nil and not fl.done) then dot(s, 3, C.bad);
        elseif (cfg.map_mobs and ENEMY[s.role]) then -- (fainter: looking for the specified enemy, and this isn't it)
            local out = fl.objective == 'enemy' and not fl.done and (s.role ~= 'mob' or fl.target ~= nil or fl.checked[i]);
            dot(s, 2.5, out and FAINT or C.text);
        end
    end
    -- Marks on top of each other are pushed apart, with a short line back to the true spot.
    table.sort(badges, function (a, b) return a.m[1] < b.m[1]; end);
    local rad = math.max(8, imgui.GetTextLineHeight() * 0.55);
    local apart = rad * 2.3;
    local ux, uy = at(px, py);
    for _ = 1, 8 do
        for i, b in ipairs(badges) do                -- (and clear of your own arrow)
            local dx, dy = b.x - ux, b.y - uy;
            local gap = math.sqrt(dx * dx + dy * dy);
            if (gap < 0.5) then dx, dy, gap = math.cos(i), math.sin(i), 1; end
            if (gap < rad + 8) then b.x, b.y = ux + dx / gap * (rad + 8), uy + dy / gap * (rad + 8); end
        end
        for i = 1, #badges do
            for j = i + 1, #badges do
                local a, b = badges[i], badges[j];
                local dx, dy = b.x - a.x, b.y - a.y;
                local gap = math.sqrt(dx * dx + dy * dy);
                if (gap < apart) then
                    if (gap < 0.5) then dx, dy, gap = math.cos(j), math.sin(j), 1; end
                    local push = (apart - math.min(gap, apart)) / 2 / gap;
                    if (gap == 1) then push = apart / 2; end
                    a.x, a.y, b.x, b.y = a.x - dx * push, a.y - dy * push, b.x + dx * push, b.y + dy * push;
                end
            end
        end
    end
    for _, b in ipairs(badges) do
        if ((b.x - b.tx) ^ 2 + (b.y - b.ty) ^ 2 > 16) then
            dl:AddLine({ b.tx, b.ty }, { b.x, b.y }, vc.u32(b.m[3]), 1.5);
            dl:AddCircleFilled({ b.tx, b.ty }, 2.5, vc.u32(b.m[3]));
        end
    end
    local dim = os.clock() % 0.8 > 0.5;              -- the rune blinks once the floor is clear
    for _, b in ipairs(badges) do
        local col, faded = b.m[3], b.m[4];
        if (b.m[2] == 'rune') then col, faded = dim and vc.alpha(col, 0.2) or col, false; end
        draw_badge(dl, b.x, b.y, rad, b.m[2], b.m[1], col, faded);
    end

    local party = mm():GetParty();
    for i = 1, 5 do
        local idx = party:GetMemberIsActive(i) == 1 and party:GetMemberZone(i) == ZONE and party:GetMemberTargetIndex(i) or 0;
        if (idx ~= 0) then
            local x, y = ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx);
            if (x ~= 0 or y ~= 0) then dot({ x = x, y = y }, 3, FRIEND); end
        end
    end
    local x, y = at(px, py);
    local h = camera_heading();
    if (h ~= nil) then
        draw_arrow(dl, x, y, 8, math.atan2(-math.sin(h), -math.cos(h)), BLACK);
        draw_arrow(dl, x, y, 6.5, math.atan2(-math.sin(h), -math.cos(h)), C.knob);
    else
        dl:AddCircleFilled({ x, y }, 4, vc.u32(C.knob));
    end
    dl:AddText({ x0 + size - 12, y0 + 2 }, vc.u32(C.mute), 'N');
    if (not cfg.map_follow and cfg.map_zoom ~= 1) then dl:AddText({ x0 + 2, y0 + 2 }, vc.u32(C.mute), ('%.1fx'):format(cfg.map_zoom)); end
    dl:PopClipRect();
end

local function draw_map()
    if (not (in_zone or test ~= nil) or not map_open) then return; end
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoResize, ImGuiWindowFlags_AlwaysAutoResize,
        ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_NoFocusOnAppearing,
        ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoSavedSettings,
        ImGuiWindowFlags_NoScrollWithMouse,
        cfg.map_locked and bit.bor(ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoInputs) or grips.map.hot and ImGuiWindowFlags_NoMove or 0);
    imgui.SetNextWindowPos({ cfg.map_x, cfg.map_y }, ImGuiCond_Once);
    push_back(cfg.map_bg);
    imgui.PushStyleVar(ImGuiStyleVar_WindowRounding, 6);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 10, 8 });
    if (imgui.Begin('Nyzul map###nyzul_map', { true }, flags)) then
        vc.safe(function ()
            local floor = run ~= nil and run.floor or 0;
            local sc = tonumber(cfg.map_scale) or 1;
            local size = math.floor(cfg.map_size * sc);
            local left = imgui.GetCursorPosX();
            imgui.SetWindowFontScale(sc);
            if (not cfg.map_locked) then
                if (imgui.SmallButton('x##nyzul_map_close')) then map_open = false; end
                imgui.SameLine();
                if (cfg.visited) then
                    if (imgui.SmallButton('Clear##nyzul_map_clear')) then fl.visited = {}; end
                    imgui.SameLine();
                end
                if (imgui.SmallButton('Menu##nyzul_map_menu')) then win.open[1] = not win.open[1]; end
                imgui.SameLine();
            end
            imgui.TextColored(C.teal, floor > 0 and ('FLOOR %d'):format(floor) or 'NYZUL ISLE');
            if (not cfg.map_locked) then
                imgui.SameLine(0, 14 * sc);
                local w = imgui.GetTextLineHeight() * 2.4 + vc.xy(imgui.CalcTextSize('000%'));
                imgui.SetCursorPosX(math.max(imgui.GetCursorPosX(), left + size - w));   -- (at the right edge)
                local new = scaler('map', sc);
                if (new ~= nil) then cfg.map_scale = new; settings.save(); end
            end
            imgui.TextColored(C.text, fl.done and 'Clear' or OBJ_LABEL[fl.objective or ''] or 'Objective not known yet');
            local time, time_col = time_left();
            if (time ~= nil) then
                imgui.SameLine(0, 14 * sc);
                imgui.SetCursorPosX(math.max(imgui.GetCursorPosX(), left + size - vc.xy(imgui.CalcTextSize(time))));
                imgui.TextColored(time_col, time);
            end
            if (cfg.combine) then                    -- (said under the map)
            elseif (fl.objective == 'lamps' and not fl.done) then
                local text, sure = lamp_type();
                imgui.TextColored(sure and C.gold or C.dim, text);
            elseif (fl.objective == 'enemy' and fl.target == nil and not fl.done and not cfg.check_auto) then
                imgui.TextColored(C.dim, '/check the white dots to find it');
            end
            draw_plan(size);
            if (cfg.combine) then
                imgui.PushTextWrapPos(left + size);
                if (fl.gears ~= nil and not fl.done) then imgui.TextColored(C.bad, GEAR_RULE[fl.gears]); end
                local hint, hint_col = box_hint();
                if (hint ~= nil) then imgui.TextColored(hint_col, hint); end
                imgui.PopTextWrapPos();
                draw_rows(sc);
                if (box.more > 0) then imgui.TextColored(C.mute, ('and %d more'):format(box.more)); end
                if (floor > 0) then
                    imgui.TextColored(C.gold, ('%d cleared   about %s tokens'):format(#run.cleared, vc.commas(estimate())));
                end
            elseif (not cfg.box) then draw_rows(sc); end   -- (the box is off: the numbers are explained here)
            menu_click(grips.map, cfg.map_locked);
            if (not cfg.map_locked) then
                grip(grips.map, cfg.map_size, function (d, dx, dy)
                    cfg.map_size = math.floor(clamp(d.from + math.max(dx, dy) / sc, 200, 1000));
                end, settings.save);
            end
            if (not cfg.map_locked and imgui.IsMouseReleased(0)) then
                local x, y = vc.xy(imgui.GetWindowPos());
                if (math.abs(x - cfg.map_x) > 0.5 or math.abs(y - cfg.map_y) > 0.5) then
                    cfg.map_x, cfg.map_y = math.floor(x), math.floor(y);
                    settings.save();
                end
            end
        end);
    end
    imgui.End();
    imgui.PopStyleVar(2);
    imgui.PopStyleColor(2);
end

-------------------------------------------------------------------------------- the test floor
-- A made-up floor put where the real one would be, so the map and the list can be placed and sized anywhere. Nothing is
-- saved or sent, and it goes away when you zone.
local TEST_LAYOUT = 1;
local TESTS = { { 'leader', 'Leader' }, { 'enemy', 'Specified' }, { 'lamps', 'Lamps' }, { 'done', 'Floor clear' } };
function stop_test()
    if (test == nil) then return; end
    test, run, map_open, reach, clock.ends = nil, nil, false, {}, nil;
    new_floor();
    box.rows, box.total, box.marks, box.more = {}, 0, {}, 0;
end
local function start_test(sample)
    local lay = LAYOUTS[TEST_LAYOUT];
    local first, open = test == nil, map_open;
    test = { x = lay.x + 5, y = (lay.y - 5) * flip, sample = sample };
    new_floor();
    run = new_run();
    run.first, run.floor, run.cleared = 81, 85, { 81, 82, 83, 84 };
    clock.ends, clock.rough = os.time() + 24 * 60 + 42, false;
    fl.layout, fl.objective, fl.done = TEST_LAYOUT, sample == 'done' and 'leader' or sample, sample == 'done';
    fl.gears = 'avoid';
    local function put(i, role, name, spot, dx, dy)  -- at one of the layout's lamp spots, or beside it (spot 0: the rune)
        local x = (spot == 0 and lay.x or lay.lamps[spot * 2 - 1]) + (dx or 0);
        local y = ((spot == 0 and lay.y or lay.lamps[spot * 2]) + (dy or 0)) * flip;
        local ex, ey = x - test.x, y - test.y;
        seen[i] = { idx = i, role = role, name = name, x = x, y = y, dx = ex, dy = ey, dist = math.sqrt(ex * ex + ey * ey), live = true };
    end
    put(722, 'rune', 'Rune of Transfer', 0);
    for k = 1, 6 do put(29 + k, 'mob', 'Test Mousse', k, 3, 2); end
    put(230, 'nm', 'Test Loot NM', 2);
    put(310, 'gear', 'Archaic Gear', 6, 8);
    if (sample == 'leader') then put(336, 'leader', 'Test Leader', 5); end
    if (sample == 'enemy') then fl.target, fl.checked = 32, { [30] = true, [31] = true }; end
    if (sample == 'lamps') then for k = 1, 3 do put(LAMP_FIRST - 1 + k, 'lamp', 'Runic Lamp', ({ 4, 8, 7 })[k]); end end
    local plan = plan_at(lay.x, lay.y);
    for _, n in ipairs({ lay.rooms[1], lay.rooms[2] }) do fl.visited[plan.rooms[n]] = true; end
    map_open = first or open;
    find_reach();
    box.rows, box.total, box.marks, box.more = box_rows();
end

-------------------------------------------------------------------------------- the menu
local PAGES = {};
local function sw(label, key)
    local v = vc.switch_row('nz_' .. key, label, cfg[key]);
    if (v ~= nil) then cfg[key] = v; settings.save(); end
end
local function slide(label, key, lo, hi, step, fmt)
    vc.label_row(label, 200);
    local v = vc.slider('nz_' .. key, cfg[key], lo, hi, step, fmt, 150);
    if (v ~= nil and v ~= cfg[key]) then cfg[key] = v; settings.save(); end
end

PAGES.map = function ()
    vc.title('Map window', 'the floor plan, with the list under it');
    vc.section('WINDOW');
    sw('Pop up on each new floor', 'map');
    sw('Put the list of targets under the map, in one window', 'combine');
    sw('Show the time left at the top', 'map_time');
    sw('Locked (clicks go through, can\'t be dragged)', 'map_locked');
    slide('Size', 'map_size', 200, 1000, 10, '%.0f');
    slide('Scale (text and marks too)', 'map_scale', 0.6, 2.0, 0.05, '%.2f');
    slide('Background (0 is see-through)', 'map_bg', 0, 1.0, 0.05, '%.2f');
    slide('Rooms (lower is more see-through)', 'map_alpha', 0.2, 1.0, 0.05, '%.2f');
    if vc.button(map_open and 'Hide the map now' or 'Show the map now', nil, 160) then map_open = not map_open; end
    vc.section('WHAT IT SHOWS');
    sw('Only show the rooms that are part of this floor', 'map_reach');
    sw('Show the other enemies as white dots, on every floor', 'map_mobs');
    sw('Show loot NMs and chests (also in the list)', 'loot');
    sw('Add what my other characters on this PC see', 'share');
    sw('Follow me, instead of showing the whole floor', 'map_follow');
    if (cfg.map_follow) then slide('Yalms shown around you', 'map_radius', 15, 300, 5, '%.0f'); end
    slide('Zoom (or the mouse wheel over the map)', 'map_zoom', 0.5, 10, 0.1, '%.1f');
    vc.section('VISITED ROOMS');
    sw('Color each room I enter', 'visited');
    vc.label_row('Color', 330);
    local c = vc.seg('nz_visit_color', { { '#3F8F5F', 'Green' }, { '#7A55B0', 'Purple' }, { '#A8772E', 'Orange' }, { '#59606E', 'Gray' } }, cfg.visit_color);
    if (c ~= nil) then cfg.visit_color = c; settings.save(); end
    if vc.button('Clear the colors', nil, 160) then fl.visited = {}; end
    vc.note('The colors start fresh on every floor. A gold star is the Rune of Transfer: it blinks once the floor is clear. A gold circle is a lamp, a violet one your target, a pink diamond a loot NM, a pink square a chest. Red squares are shut doors, blue dots are your party. The time left comes from the Instance Timer addon (/itimer); a ~ means that addon isn\'t running and it is only counted from the start.');
end

PAGES.box = function ()
    vc.title('Targets and list', 'what this floor needs, and how it is found');
    vc.section('LIST');
    slide('Most lines to list', 'rows', 1, 15, 1, '%.0f');
    vc.section('SPECIFIED ENEMY');
    sw('/check the enemies in range by itself until it is found', 'check_auto');
    slide('Within (yalms)', 'check_range', 10, 45, 1, '%.0f');
    vc.note('This sends a real /check to the server for each regular enemy, one a second at most, only on a "specified enemy" floor. CatsEyeXI allows addons that send nothing by default; one that sends things may need a look from the staff first (a ticket on their Discord).');
    vc.section('SEPARATE BOX');
    sw('Show the list in its own box when it isn\'t under the map', 'box');
    sw('Locked (clicks go through, can\'t be dragged)', 'box_locked');
    slide('Size', 'box_scale', 0.6, 2.0, 0.05, '%.2f');
    slide('Background (0 is see-through)', 'box_bg', 0, 1.0, 0.05, '%.2f');
    vc.note('The game only knows about things near you, so the list grows as you explore. Grey lines are where something was last seen.');
end

PAGES.gears = function ()
    vc.title('Archaic gears', 'staying out of their sight');
    vc.section('GEARS');
    sw('Show on the floor where archaic gears notice you', 'gear_sight');
    sw('List the nearest archaic gear when the floor has a gear rule', 'show_gears');
    slide('Gear turns red within (yalms)', 'gear_warn', 5, 40, 1, '%.0f');
    vc.note('The cone is what a gear sees, the ring is what it hears. Orange turns red when you are within 2 yalms of being noticed. Sneak and Invisible don\'t help against gears.');
end

local COLORS = { { '#A45CFF', 'Violet' }, { '#FF5A3C', 'Red' }, { '#FFC83C', 'Gold' }, { '#3CDCFF', 'Cyan' }, { '#5AFF78', 'Green' }, { '#FFFFFF', 'White' } };
local function style_rows(kind)
    for _, st in ipairs(beams.styles) do
        if (st.kind == kind) then
            if (vc.row('##nz_style_' .. st.id, { no_icon = true, name = st.name, selected = cfg.beam_style == st.id })) then
                cfg.beam_style = st.id;
                settings.save();
            end
            local _, top = vc.xy(imgui.GetItemRectMin());   -- (vc.row's own middle column is too narrow for these)
            local _, high = vc.xy(imgui.CalcTextSize('Ag'));
            imgui.GetWindowDrawList():AddText({ (vc.row_left or 0) + vc.z(130), top + (vc.row_height() - high) / 2 }, vc.u32(C.dim), st.desc);
        end
    end
end
PAGES.beacon = function ()
    vc.title('Beacon', 'the light on your targets');
    vc.section('SHOW IT ON');
    sw('The leader and the specified enemies', 'beam');
    sw('Lamps (in gold)', 'beam_lamps');
    sw('Me, while this page is open and nothing else is lit', 'beam_preview');
    vc.section('BEAMS');
    style_rows('beam');
    vc.section('GROUND ONLY');
    style_rows('ground');
    vc.section('LOOK');
    for _, k in ipairs({ { 'Color', 'beam_color' }, { 'Second color', 'beam_accent' } }) do
        vc.label_row(k[1], 380);
        local v = vc.seg('nz_' .. k[2], COLORS, cfg[k[2]]);
        if (v ~= nil) then cfg[k[2]] = v; settings.save(); end
    end
    slide('Size', 'beam_size', 0.25, 3, 0.05, '%.2f');
    slide('Beam height', 'beam_height', 0.5, 4, 0.1, '%.1f');
    slide('Brightness', 'beam_bright', 0.2, 1.5, 0.05, '%.2f');
end

PAGES.test = function ()
    vc.title('Test', 'show the map and the list outside Nyzul');
    if (in_zone) then
        vc.note('You are in Nyzul Isle, so the real floor is shown. The test works anywhere else.');
        return;
    end
    vc.section('MADE-UP FLOOR');
    local on = vc.switch_row('nz_test', 'Show a test floor', test ~= nil);
    if (on == true) then start_test('leader'); elseif (on == false) then stop_test(); end
    if (test == nil) then
        vc.note('Shows the map and the list with made-up targets, so you can drag, resize and set them up here. Nothing is sent or saved except where you put them and how you set them.');
        return;
    end
    vc.label_row('Kind of floor', 380);
    local pick = vc.seg('nz_test_kind', TESTS, test.sample);
    if (pick ~= nil) then start_test(pick); end
    vc.section('WINDOWS');
    local m = vc.switch_row('nz_test_map', 'Map open', map_open);
    if (m ~= nil) then map_open = m; end
    sw('Put the list under the map, in one window', 'combine');
    sw('Show the list in its own box when it isn\'t under the map', 'box');
    slide('Map background (0 is see-through)', 'map_bg', 0, 1.0, 0.05, '%.2f');
    slide('List box background', 'box_bg', 0, 1.0, 0.05, '%.2f');
    vc.note('Drag the windows where you want them. Changes on the other pages show here at once. The test stays up when you close this menu, and ends when you zone. The Beacon page shows the light on you.');
end

PAGES.tags = function ()
    local s = tags.status();
    vc.title('Tag and orders', 'walk past the NPC and it is done for you');
    if (s.other ~= nil) then
        vc.note(s.other .. ' is loaded and does this already, so Nyzul leaves both NPCs to it. Unload it and Nyzul takes over.');
    end
    vc.section('GET BY ITSELF');
    sw('Talk to the NPCs below when I pass them', 'tag_auto');
    sw('Rytaal: Imperial Army I.D. tag', 'tag_rytaal');
    sw('Sorrowful Sage: Nyzul Isle Assault orders', 'tag_sage');
    slide('Within (yalms)', 'tag_range', 1, 6, 0.5, '%.1f');
    vc.section('NOW');
    vc.stat('Rytaal', s.rytaal, s.rytaal == 'ready' and C.teal or nil);
    vc.stat('Sorrowful Sage', s.sage, s.sage == 'ready' and C.teal or nil);
    vc.stat('I.D. tag', s.tag and 'yes' or 'no', s.tag and C.good or nil);
    vc.stat('Tags left at Rytaal', s.left ~= nil and tostring(s.left) or 'not known until you talk', C.gold);
    vc.stat('Orders', s.orders, s.orders == 'Nyzul Isle' and C.good or nil);
    if vc.button('Try again', nil, 120) then tags.reset(); end
    imgui.SameLine();
    if vc.button('Close a stuck menu', nil, 160) then tags.unstick(); end
    vc.note('Both are in Aht Urhgan Whitegate. After an assault Rytaal is talked to twice: the report, then the new tag. With orders in hand Rytaal is left alone until you have been inside the assault. If you pick other choices by hand, those are used from then on.');
end

PAGES.calls = function ()
    vc.title('Party callouts', 'what it says in party chat');
    vc.section('CALLOUTS');
    sw('Post to party chat', 'call_party');
    sw('Only while this character leads the party', 'call_leader');
    vc.section('WHAT TO POST');
    sw('Floor, objective and gear rule', 'call_obj');
    sw('Lamp type and lamp order', 'call_lamps');
    sw('The specified enemy, once you /check it', 'call_target');
    sw('Floor cleared', 'call_clear');
    vc.note('With two characters in the party, "only while leading" keeps them from both posting. Nothing is posted when you are alone.');
end

PAGES.tokens = function ()
    local total = 0;
    for _, h in ipairs(cfg.history) do total = total + (tonumber(h.tokens) or 0); end
    vc.title('Tokens', ('%s over the last %d runs'):format(vc.commas(total), #cfg.history));
    if (run ~= nil and test == nil and run.floor > 0) then
        vc.section('THIS RUN');
        vc.stat('Floors', ('%d to %d'):format(run.first, run.floor));
        vc.stat('Cleared', ('%d (%d skipped)'):format(#run.cleared, run.skipped));
        vc.stat('Gear penalties', tostring(run.cuts), run.cuts > 0 and C.bad or nil);
        vc.stat('Estimate', vc.commas(estimate()), C.gold);
    end
    vc.section('LAST RUNS');
    if (#cfg.history == 0) then
        vc.note('Nothing yet. A run is added when you leave by the Rune of Transfer and get your tokens.');
        return;
    end
    vc.list('##nz_runs', 0, function ()
        for i, h in ipairs(cfg.history) do
            vc.row('nz_run' .. i, { name = os.date('%d %b %H:%M', h.at),
                mid = ('Floors %d to %d, %d cleared'):format(h.first, h.last, h.cleared),
                right = vc.commas(h.tokens), right_col = C.gold });
        end
    end);
end

PAGES.about = function ()
    vc.title('About', 'nyzul ' .. addon.version);
    vc.section('COMMANDS');
    vc.stat('/nyzul', 'open or close this window (or right click the map or list)');
    vc.stat('/nyzul box', 'show or hide the box');
    vc.stat('/nyzul map', 'show or hide the map');
    vc.stat('/nyzul clear', 'clear the visited room colors');
    vc.stat('/nyzul call', 'party callouts on or off');
    vc.stat('/nyzul check', 'automatic /check on or off');
    vc.stat('/nyzul tags', 'automatic I.D. tag and orders on or off');
    vc.stat('/nyzul reset', 'try Rytaal and Sorrowful Sage again');
    vc.stat('/nyzul unstick', 'close an NPC menu you are stuck in');
    vc.stat('/nyzul debug', 'debug output on or off');
    vc.section('DEBUG');
    sw('Debug (chat and debug.log)', 'debug');
    vc.note('The !skipfloor lockout is in Instance Timer (/itimer).');
end

local PAGE_NAME = { map = 'Map window', beacon = 'Beacon', box = 'Targets and list', gears = 'Archaic gears', tags = 'Tag and orders', test = 'Test', calls = 'Party callouts', tokens = 'Tokens', about = 'About' };
local WINDOW = {
    id       = 'nyzul',
    title    = 'Nyzul Isle',
    size     = { 700, 480 },
    min      = { 560, 380 },
    pages    = PAGES,
    scaler   = true,
    on_scale = function (s) cfg.ui_scale = s; settings.save(); end,
    subtitle = function (page) return PAGE_NAME[page]; end,
    sidebar  = function (nav)
        if nav.head('about', 'About', win.page == 'about') then win.page = 'about'; end
        nav.gap();
        nav.caption('NYZUL ISLE');
        if nav.item('Map window', win.page == 'map') then win.page = 'map'; end
        if nav.item('Beacon', win.page == 'beacon') then win.page = 'beacon'; end
        if nav.item('Targets and list', win.page == 'box') then win.page = 'box'; end
        if nav.item('Archaic gears', win.page == 'gears') then win.page = 'gears'; end
        if nav.item('Tag and orders', win.page == 'tags') then win.page = 'tags'; end
        if nav.item('Party callouts', win.page == 'calls') then win.page = 'calls'; end
        if nav.item('Tokens', win.page == 'tokens') then win.page = 'tokens'; end
        if nav.item('Test', win.page == 'test') then win.page = 'test'; end
    end,
};

-------------------------------------------------------------------------------- events
local lit = {};
local watchers = {};                                 -- the gears to draw a cone for, nearest first
local function find_watchers()
    local out = {};
    if (cfg.gear_sight and not fl.done) then
        for _, s in pairs(seen) do
            if (s.role == 'gear' and s.live and s.dist ~= nil and s.dist < 50) then out[#out + 1] = s; end
        end
        table.sort(out, by_distance);
        for i, s in ipairs(out) do out[i] = s.idx; end
    end
    return out;
end
local function tick(now)
    local here = mm():GetParty():GetMemberZone(0) == ZONE and me_index() ~= 0;
    if (here ~= in_zone) then
        in_zone = here;
        if (here) then stop_test(); end
        if (here) then
            if (run == nil) then load_run(); end
            map_open = cfg.map;
        elseif (mm():GetParty():GetMemberZone(0) ~= ZONE and me_index() ~= 0) then
            run = nil;                               -- out of Nyzul (the saved run stays until the next one or it is too old)
        end
    end
    if (not in_zone) then lit, watchers = {}, {}; return; end
    if (fl.call_at ~= nil and now >= fl.call_at) then
        fl.call_at = nil;
        call_objective();
    end
    send_calls(now);
    read_clock(now);
    if (now >= scan_at) then
        scan_at = now + 0.4;
        scan();
        vc.safe(auto_check, now);
        one_rune();
        scan_doors();
        share(now);
        check_flip();
        visit();
        find_reach();
        look_for_lamps();
        if (save_at ~= nil and now > save_at) then save_at = nil; settings.save(); end
        lit = lit_enemies();
        watchers = find_watchers();
        box.rows, box.total, box.marks, box.more = box_rows();
    end
end

local next_tick, look = 0, {};
ashita.events.register('d3d_present', 'nyzul_present', function ()
    win.scale = tonumber(cfg.ui_scale) or 1;
    vc.window(win, WINDOW);
    draw_box();
    draw_map();
    local on, gold = in_zone and lit or {}, fl.objective == 'lamps';
    if (#on == 0 and cfg.beam_preview and win.open[1] and win.page == 'beacon' and me_index() ~= 0) then
        on, gold = { me_index() }, false;            -- (to see the style while choosing it)
    end
    look.style, look.accent, look.height = cfg.beam_style, cfg.beam_accent, cfg.beam_height;
    look.color, look.size, look.bright = gold and '#FFC83C' or cfg.beam_color, cfg.beam_size, cfg.beam_bright;
    vc.safe(beams.draw, on, look);
    vc.safe(sight.draw, in_zone and watchers or {}, me_index());
    local now = os.clock();
    if (now < next_tick) then return; end
    next_tick = now + 0.2;
    vc.safe(tick, now);
    vc.safe(tags.tick, now);
end);

tags.start({
    cfg = function () return cfg; end, save = function () settings.save(); end, msg = msg, dbg = dbg,
    other = function ()                              -- the addon this was copied from, or its older self
        return link.addon_loaded('autotag') and 'AutoTag' or link.addon_loaded('autoassault') and 'AutoAssault' or nil;
    end,
});

ashita.events.register('unload', 'nyzul_unload', function () beams.destroy(); sight.destroy(); end);

ashita.events.register('command', 'nyzul_command', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1]:lower() ~= '/nyzul') then return; end
    e.blocked = true;
    local sub = (args[2] or ''):lower();
    local KEYS = { box = { 'box', 'Box' }, call = { 'call_party', 'Party callouts' }, check = { 'check_auto', 'Automatic /check' },
        tags = { 'tag_auto', 'Automatic I.D. tag and orders' }, debug = { 'debug', 'Debug' } };
    if (sub == 'map') then
        map_open = not map_open;
    elseif (sub == 'clear') then
        fl.visited = {};
    elseif (sub == 'reset') then
        tags.reset();
        msg('Rytaal and Sorrowful Sage will be tried again.');
    elseif (sub == 'unstick') then
        tags.unstick();
        msg('Closed the last NPC menu.');
    elseif (KEYS[sub] ~= nil) then
        local key, label = KEYS[sub][1], KEYS[sub][2];
        cfg[key] = not cfg[key];
        settings.save();
        msg(label .. ' ' .. (cfg[key] and 'ON' or 'OFF') .. '.');
    else
        win.open[1] = not win.open[1];
    end
end);
