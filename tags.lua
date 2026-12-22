-- nyzul: gets what a run needs when you pass the two NPCs in Aht Urhgan Whitegate. Copied from the autotag addon (its
-- Rytaal and Sorrowful Sage parts only):
--   Rytaal          an Imperial Army I.D. tag. After an assault he is talked to twice: the report, then the new tag.
--   Sorrowful Sage  the Nyzul Isle Assault orders, once you hold a tag and no orders.
-- He is only reported to with orders in hand after you were inside an assault, so an assault not yet run is never lost.
-- While autotag itself is loaded this does nothing but watch: two addons talking to one NPC leave you stuck in his menu.
local ok_struct, struct_lib = pcall(require, 'struct');
local struct = (ok_struct and type(struct_lib) == 'table') and struct_lib or _G.struct;

local M = {};
local env;                                           -- from nyzul.lua: cfg(), save(), msg(), dbg(), other()

local NPCS   = {
    rytaal = { name = 'rytaal',         label = 'Rytaal',         item = 'Imperial Army I.D. tag',    wait = 2, retry = 2 },
    sage   = { name = 'sorrowful sage', label = 'Sorrowful Sage', item = 'Nyzul Isle Assault orders', wait = 5, retry = 20 },
};
local ORDER  = { 'rytaal', 'sage' };
local SWITCH = { rytaal = 'tag_rytaal', sage = 'tag_sage' };
-- The menu choices autotag learned on CatsEyeXI. Picking by hand once replaces them for that character.
local CHOICES = {
    rytaal = { { option = 1, auto = 0, unk2 = 0 } },
    sage   = { { option = 817, auto = 0, unk2 = 0 } },
};
-- Ilrusi Atoll, Periqia, Lebros Cavern, Mamool Ja Training Grounds, Leujaoam Sanctum, Nyzul Isle
local ASSAULT_ZONES = { [55] = true, [56] = true, [63] = true, [66] = true, [69] = true, [77] = true };
local HOME_ZONE = 50;                                -- Aht Urhgan Whitegate
local MAX_FAILS = 2;
local STEP_DELAY, STEP_GAP = 0.1, 0.3;               -- before the first menu reply, and between replies
local SCAN_GAP, SCAN_MOVE, SCAN_WAIT, SCAN_STILL = 2, 5, 10, 3;   -- (see scan)
local CANCEL = 0x40000000;

local ki = { tag = 787, nyzul = 878, orders = { 878 } };   -- found by name in M.start; these if that fails
local st;
local function clear_state()
    st = { queue = {}, cooldown = { rytaal = 0, sage = 0 }, fails = { rytaal = 0, sage = 0 }, index = {}, plans = {},
        warned = {}, next_plan = 0, block_5c = 0, tags_left = st and st.tags_left, last_event = st and st.last_event };
end
clear_state();

local function mm() return AshitaCore:GetMemoryManager(); end
local function u8(d, o)  return (struct.unpack('<B', d, o + 1)); end
local function u16(d, o) return (struct.unpack('<H', d, o + 1)); end
local function u32(d, o) return (struct.unpack('<I', d, o + 1)); end
local function send(id, data) AshitaCore:GetPacketManager():AddOutgoingPacket(id, { data:byte(1, -1) }); end

local function has_ki(id) return mm():GetPlayer():HasKeyItem(id) == true; end
local function has_tag() return has_ki(ki.tag); end
local function has_orders()
    for _, id in ipairs(ki.orders) do if (has_ki(id)) then return true; end end
    return false;
end
local function set_ran(v)
    local cfg = env.cfg();
    if (cfg.ran_assault ~= v) then cfg.ran_assault = v; env.save(); end
end
local function tags_text(n) return ('%d I.D. tag%s left'):format(n, n == 1 and '' or 's'); end

local function find_key_items()
    local rm, orders = AshitaCore:GetResourceManager(), {};
    for id = 1, 4095 do
        local ok, name = pcall(function () return rm:GetString('keyitems.names', id); end);
        if (ok and type(name) == 'string' and name ~= '') then
            name = name:lower();
            if (name == 'imperial army i.d. tag') then
                ki.tag = id;
            elseif (name:find('assault orders', 1, true)) then
                orders[#orders + 1] = id;
                if (name:find('nyzul', 1, true)) then ki.nyzul = id; end
            end
        end
    end
    if (#orders > 0) then ki.orders = orders; end
end

local function choices(key)
    local own = env.cfg().tag_own[key];
    return own ~= nil and #own > 0 and own or CHOICES[key];
end

-- What this NPC is needed for right now.
local function needed(key)
    if (key == 'sage') then return has_tag() and not has_orders(); end
    if (has_tag()) then st.out_of_tags = false; return false; end
    if (st.out_of_tags) then return false; end
    return not has_orders() or env.cfg().ran_assault == true;
end

-------------------------------------------------------------------------------- finding them
local function key_for(idx)
    local name = mm():GetEntity():GetName(idx);
    name = name ~= nil and name:lower() or '';
    for key, n in pairs(NPCS) do if (n.name == name) then return key; end end
    return nil;
end
local function find(key)
    local idx = st.index[key];
    return idx ~= nil and mm():GetEntity():GetRawEntity(idx) ~= nil and key_for(idx) == key and idx or nil;
end
-- One look through the entity list for both. Only after moving, or a few times just after zoning in.
local function scan(me, now)
    local ent  = mm():GetEntity();
    local x, y = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
    local s, still = st.scan, 0;
    if (s ~= nil) then
        if (now - s.at < SCAN_GAP) then return; end
        if ((x - s.x) ^ 2 + (y - s.y) ^ 2 < SCAN_MOVE ^ 2) then
            if (s.still >= SCAN_STILL or now - s.at < SCAN_WAIT) then return; end
            still = s.still + 1;
        end
    end
    st.scan = { at = now, x = x, y = y, still = still };
    for i = 1, 0x8FF do
        if (ent:GetRawEntity(i) ~= nil) then
            local key = key_for(i);
            if (key ~= nil) then st.index[key] = i; end
        end
    end
end

-------------------------------------------------------------------------------- talking
local function talk(key, idx, now)
    local id = mm():GetEntity():GetServerId(idx);
    if (id == nil or id == 0) then return; end
    send(0x1A, struct.pack('<BBHIHHHHfff', 0x1A, 0x0E, 0, id, idx, 0, 0, 0, 0, 0, 0));
    st.cooldown[key] = now + 15;
    st.pending = { key = key, npc_id = id, expires = now + (key == 'rytaal' and NPCS.rytaal.wait or 4) };
    if (key == 'rytaal' and has_orders()) then
        env.msg('Reporting to Rytaal after your assault...');
    else
        env.msg(('Talking to %s for %s...'):format(NPCS[key].label, NPCS[key].item));
    end
end

local function answer(key, ev)                       -- queue the replies to his menu
    local now, steps = os.clock(), choices(key);
    st.queue = {};
    for i, s in ipairs(steps) do
        local auto = i == #steps and 0 or s.auto or 0;   -- (the last reply must have auto 0, or the menu stays open)
        st.queue[i] = { at = now + STEP_DELAY + (i - 1) * STEP_GAP,
            data = struct.pack('<BBHIIHBBHH', 0x5B, 0x0A, 0, ev.npc_id, s.option or 0, ev.npc_index, auto, s.unk2 or 0, ev.zone, ev.menu) };
    end
    local last = now + STEP_DELAY + (#steps - 1) * STEP_GAP;
    st.block_5c, st.last_event, st.stuck_since = last + 2, ev, nil;
    st.watch_until = last + NPCS[key].wait + 8;
    st.verify = { key = key, had_orders = has_orders(), ran = env.cfg().ran_assault, deadline = last + NPCS[key].wait };
    env.dbg(('tags: answering %s menu %d'):format(NPCS[key].label, ev.menu));
end

local function close_menu(ev)                        -- cancel, so you aren't left in it
    ev = ev or st.last_event;
    st.queue, st.block_5c = {}, 0;
    if (ev == nil) then return; end
    send(0x5B, struct.pack('<BBHIIHBBHH', 0x5B, 0x0A, 0, ev.npc_id, CANCEL, ev.npc_index, 0, 0, ev.zone, ev.menu));
end
local function free_character()                      -- tell this game client that the menu is over
    AshitaCore:GetPacketManager():AddIncomingPacket(0x52, { 0x52, 0x04, 0, 0, 0, 0, 0, 0 });
    st.pending, st.verify, st.queue, st.block_5c = nil, nil, {}, 0;
end

local function fail(key, why)
    local n = NPCS[key];
    st.fails[key], st.cooldown[key] = st.fails[key] + 1, os.clock() + n.retry;
    env.msg(('%s: %s. %s'):format(n.label, why, st.fails[key] >= MAX_FAILS and 'Leaving it until you change zones or type /nyzul reset.'
        or ('Trying again in %d seconds.'):format(n.retry)));
end
local function again(now) st.cooldown.rytaal, st.next_plan = now, 0; end
local function no_tags()
    st.retried, st.out_of_tags, st.tags_left = false, true, 0;
    set_ran(false);
    env.msg('You are out of Imperial Army I.D. tags. Leaving Rytaal alone until you change zones or type /nyzul reset.');
end

local function check_result(now)
    local v = st.verify;
    if (v == nil or #st.queue > 0) then return; end
    if (v.key == 'sage') then
        if (has_ki(ki.nyzul)) then
            env.msg('Got the Nyzul Isle Assault orders from Sorrowful Sage.');
            st.fails.sage, st.cooldown.sage, st.verify = 0, now + 5, nil;
        elseif (now > v.deadline) then
            st.verify = nil;
            close_menu();
            fail('sage', 'no Nyzul Isle Assault orders');
        end
    elseif (has_tag()) then
        env.msg('Got an Imperial Army I.D. tag from Rytaal.' .. (st.tags_left ~= nil and (' You have %s.'):format(tags_text(st.tags_left)) or ''));
        st.fails.rytaal, st.cooldown.rytaal, st.verify, st.retried, st.after_report = 0, now + 5, nil, false, false;
        set_ran(false);
    elseif (v.had_orders and not has_orders()) then
        env.msg('Assault report done. Talking to Rytaal again for a new I.D. tag...');
        st.verify, st.retried, st.after_report = nil, false, true;
        set_ran(false);
        again(now);
    elseif (now > v.deadline) then
        st.verify = nil;
        if (v.ran and not st.retried) then           -- that talk was the report
            st.retried, st.after_report = true, true;
            set_ran(false);
            again(now);
        else
            close_menu();
            no_tags();
        end
    end
end

-- A talk you did by hand: keep what you picked once it gave the key item.
local function check_recording(now)
    local r = st.rec;
    if (r == nil) then return; end
    local got = r.key == 'sage' and not r.had_nyzul and has_ki(ki.nyzul) or r.key == 'rytaal' and not r.had_tag and has_tag();
    if (r.finished and got) then
        local own = T{};
        for i, s in ipairs(r.steps) do own[i] = T{ option = s.option, auto = s.auto, unk2 = s.unk2 }; end
        env.cfg().tag_own[r.key] = own;
        env.save();
        env.dbg('tags: kept your choices for ' .. NPCS[r.key].label);
        st.rec = nil;
    elseif (now > (r.finished and r.finished + 5 or r.started + 180)) then
        st.rec = nil;
    end
end

-------------------------------------------------------------------------------- called by nyzul.lua
function M.start(e)
    env = e;
    find_key_items();
end

function M.tick(now)                                 -- five times a second
    local cfg, party = env.cfg(), mm():GetParty();
    local zone = party:GetMemberZone(0);
    local me   = party:GetMemberTargetIndex(0) or 0;
    for i = #st.queue, 1, -1 do
        if (now >= st.queue[i].at) then send(0x5B, table.remove(st.queue, i).data); end
    end
    if (me == 0) then return; end
    if (now >= (st.next_ran or 0)) then              -- was an assault run with these orders? (so the report is due)
        st.next_ran = now + 1;
        if (has_tag()) then
            set_ran(false);
        elseif (ASSAULT_ZONES[zone] and has_orders()) then
            set_ran(true);
        end
        st.other = zone == HOME_ZONE and env.other() or nil;
    end
    if (zone ~= HOME_ZONE) then return; end

    if (st.pending ~= nil and now > st.pending.expires) then
        local key = st.pending.key;
        st.pending = nil;
        if (key == 'rytaal' and not st.retried) then -- the first talk after an assault is only text, with no menu
            st.retried, st.after_report = true, true;
            set_ran(false);
            again(now);
        else
            fail(key, 'no answer');
        end
    end
    check_result(now);
    check_recording(now);
    if (st.pending ~= nil or st.verify ~= nil or #st.queue > 0) then return; end

    local ent = mm():GetEntity();
    local status = ent:GetStatus(me);
    if (st.watch_until ~= nil) then                  -- left standing in a menu this answered: close it
        if (now > st.watch_until) then
            st.watch_until, st.stuck_since = nil, nil;
        elseif (status == 4) then
            st.stuck_since = st.stuck_since or now;
            if (now - st.stuck_since > 3) then
                M.unstick();
                env.msg('You were stuck in an NPC menu, so it was closed for you.');
            end
        else
            st.stuck_since = nil;
        end
    end

    if (not cfg.tag_auto or st.other ~= nil or st.rec ~= nil or status ~= 0) then return; end
    if (now >= st.next_plan) then
        st.next_plan = now + 1;
        for _, key in ipairs(ORDER) do st.plans[key] = cfg[SWITCH[key]] and st.fails[key] < MAX_FAILS and needed(key); end
    end
    for _, key in ipairs(ORDER) do
        if (st.plans[key] and now >= st.cooldown[key]) then
            local idx = find(key);
            if (idx == nil) then
                scan(me, now);
            elseif (math.sqrt(ent:GetDistance(idx)) <= cfg.tag_range and needed(key)) then
                st.other = env.other();              -- (it may have been loaded within the last second)
                if (st.other == nil) then talk(key, idx, now); end
                return;
            end
        end
    end
end

function M.packet_in(e)
    if (e.id == 0x00A) then clear_state(); return; end
    if (e.id == 0x05C) then
        if (os.clock() < st.block_5c) then e.blocked = true; end
        return;
    end
    local at = e.id == 0x032 and 0x08 or e.id == 0x034 and 0x28 or nil;
    if (at == nil or #e.data < at + 6 or u16(e.data, at + 2) ~= HOME_ZONE) then return; end
    local ev  = { npc_id = u32(e.data, 0x04), npc_index = u16(e.data, at), zone = HOME_ZONE, menu = u16(e.data, at + 4) };
    local p   = st.pending;
    local key = p ~= nil and p.npc_id == ev.npc_id and p.key or key_for(ev.npc_index);
    if (key == nil) then return; end

    -- Rytaal's menu carries the tag's key item id, then how many tags he has for you.
    local stock;
    if (key == 'rytaal' and e.id == 0x034) then
        for i = 0, 6 do
            if (stock == nil and u32(e.data, 0x08 + i * 4) == ki.tag) then stock = u32(e.data, 0x0C + i * 4); end
        end
        if (stock ~= nil and stock <= 99) then
            local free = has_tag() or has_orders() or stock == 0 or st.after_report;   -- (this talk takes none)
            st.tags_left = free and stock or stock - 1;
        end
    end

    if (p ~= nil and p.npc_id == ev.npc_id) then     -- the answer to our own talk
        e.blocked  = true;
        st.pending = nil;
        if (stock == 0 and not has_tag() and not has_orders()) then
            close_menu(ev);
            no_tags();
        else
            answer(key, ev);
        end
    elseif (st.other == nil and not e.blocked) then  -- you talked to them yourself
        st.rec = { key = key, npc_id = ev.npc_id, steps = {}, had_tag = has_tag(), had_nyzul = has_ki(ki.nyzul), started = os.clock() };
    end
end

function M.packet_out(e)
    local r = st.rec;
    if (e.id ~= 0x05B or e.injected or r == nil or r.finished or #e.data < 0x10 or u32(e.data, 0x04) ~= r.npc_id) then return; end
    r.steps[#r.steps + 1] = { option = u32(e.data, 0x08), auto = u8(e.data, 0x0E), unk2 = u8(e.data, 0x0F) };
    if (u8(e.data, 0x0E) == 0) then r.finished = os.clock(); end
end

function M.unstick()
    close_menu();
    free_character();
    st.watch_until, st.stuck_since = nil, nil;
end
function M.reset() clear_state(); end

-- For the menu: what you hold, and what each NPC is waiting for.
function M.status()
    local cfg = env.cfg();
    local tag, orders, nyzul = has_tag(), has_orders(), has_ki(ki.nyzul);
    local s = { tag = tag, orders = nyzul and 'Nyzul Isle' or orders and 'another assault' or 'none', left = st.tags_left,
        report = cfg.ran_assault == true, other = env.other() };
    s.rytaal = tag and 'you have a tag' or st.fails.rytaal >= MAX_FAILS and 'stopped (Reset)' or st.out_of_tags and 'out of tags until you zone'
        or orders and (cfg.ran_assault and 'report due' or 'run your assault first') or 'ready';
    s.sage = nyzul and 'you have the orders' or st.fails.sage >= MAX_FAILS and 'stopped (Reset)' or orders and 'you have other orders'
        or tag and 'ready' or 'needs a tag first';
    return s;
end

return M;
