-- nyzul: where an archaic gear notices you, laid on the floor round it. A cone in front (sight) and a ring all round
-- (sound). Ranges are those of the public CatsEyeXI server code: 15 yalms and 45 degrees to each side of where it faces,
-- and 8 yalms. Gears have true sight and true hearing, so Invisible and Sneak don't help.
-- Kept out of nyzul.lua for the same reason as beams.lua. A picture laid on the floor vanishes when a corner of it is
-- behind the camera, so the cone and the ring are made of small pieces.
local M = {};
local MAX = 6;                                       -- gears at once
local SIGHT, SOUND, HALF = 15, 8, math.pi / 4;
local STEP = math.pi / 8;                            -- one piece is an eighth of half a turn wide
local sin, cos, pi, sqrt, abs = math.sin, math.cos, math.pi, math.sqrt, math.abs;
local CALM, CLOSE = '#FFB03C', '#FF3030';

local v = rawget(_G, 'vana');
local usable = v ~= nil and v.world ~= nil and v.world.place ~= nil and v.ui ~= nil and v.ui.image ~= nil;
local pool = {};

-- The pieces: picture, turned this far from the way the gear faces, yalms out to its middle, width, length.
local PIECES = {};
for band = 1, 3 do
    local r1, low = band * 5, (band - 1) * 5 * cos(STEP / 2);
    for i = 0, 3 do
        PIECES[#PIECES + 1] = { 'images/sight_' .. band .. '.png', (i - 1.5) * STEP, (r1 + low) / 2, 2 * r1 * sin(STEP / 2), r1 - low };
    end
    for side = -1, 1, 2 do                           -- (the two straight edges)
        PIECES[#PIECES + 1] = { 'images/line.png', side * HALF, r1 - 2.5, 0.15, 5 };
    end
end
do
    local low = (SOUND - 0.25) * cos(STEP / 2);
    for i = 0, 15 do
        PIECES[#PIECES + 1] = { 'images/sound.png', i * STEP, (SOUND + low) / 2, 2 * SOUND * sin(STEP / 2), SOUND - low };
    end
end

local function make()
    local g = { shown = false, all = {} };
    for i, p in ipairs(PIECES) do
        local box = v.ui.image({ file = p[1], width = 64, height = 64, visible = false });
        v.world.place(box, 0, 0, 0, { facing = 'ground', pivot = 'center', width = p[4], height = p[5], up = 0.06 });
        box.opacity = 0.75;
        g.all[i] = box;
    end
    return g;
end
local function show(g, on)
    if (g.shown == on) then return; end
    g.shown = on;
    for _, box in ipairs(g.all) do box.visible = on; end
end

-- Would a gear at e notice someone at x, y? room: this many yalms before it does.
local function notices(e, x, y, room)
    local dx, dy = x - e.x, y - e.y;
    local d = sqrt(dx * dx + dy * dy);
    if (d < SOUND + room) then return true; end
    if (d >= SIGHT + room) then return false; end
    local h = e.heading or 0;                        -- (it faces cos h east, -sin h north)
    local ahead, side = dx * cos(h) - dy * sin(h), abs(dx * sin(h) + dy * cos(h));
    return side * cos(HALF) - ahead * sin(HALF) < room;
end
M.notices = notices;
function M.usable() return usable; end

-- Each frame. list: the entity indexes of the gears, nearest first; me: your own entity index.
function M.draw(list, me)
    if (not usable) then return; end
    local n = 0;
    if (#list > 0 and not v.ui.interface_hidden()) then
        local you = v.game.entity(me);
        for _, idx in ipairs(list) do
            local e = n < MAX and v.game.entity(idx) or nil;
            if (e ~= nil and e.status ~= 1) then     -- (already fighting: too late)
                n = n + 1;
                pool[n] = pool[n] or make();
                local g, h = pool[n], e.heading or 0;
                local color = you ~= nil and notices(e, you.x, you.y, 2) and CLOSE or CALM;
                if (g.color ~= color) then
                    g.color = color;
                    for _, box in ipairs(g.all) do box.color = color; end
                end
                if (g.x ~= e.x or g.y ~= e.y or g.z ~= e.z or g.h ~= h) then
                    g.x, g.y, g.z, g.h = e.x, e.y, e.z, h;
                    for i, p in ipairs(PIECES) do
                        local a = h + p[2];
                        v.world.update(g.all[i], { at = { x = e.x + cos(a) * p[3], y = e.y - sin(a) * p[3], z = e.z }, heading = a });
                    end
                end
                show(g, true);
            end
        end
    end
    for i = n + 1, #pool do show(pool[i], false); end
end

function M.destroy()
    for _, g in ipairs(pool) do
        for _, box in ipairs(g.all) do box:destroy(); end
    end
    pool = {};
end

return M;
