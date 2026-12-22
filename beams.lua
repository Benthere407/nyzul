-- nyzul: the beacon of light on the enemies and lamps a floor asks for, in the styles of the beacon addon (styles.lua).
-- It needs VanaCore's own API, so it is kept out of nyzul.lua: that API's name in the main file would make VanaCore load
-- nyzul as one of its own addons instead of an Ashita one.
local styles = require('styles');
local M = { styles = styles };
local MAX    = 8;       -- lights at once
local YALMS  = 12;      -- the pictures are their own size this far from the camera
local PIXELS = 512;
local GROUND, AIR = 200, 60;   -- the most dots and sparks one light draws
local floor, min = math.floor, math.min;

local v = rawget(_G, 'vana');
local usable = v ~= nil and v.world ~= nil and v.world.place ~= nil and v.ui ~= nil and v.ui.image ~= nil;
local pool, style = {}, nil;
local at = {};
local opt = { at = at };

local function by_id(id)
    for _, s in ipairs(styles) do if (s.id == id) then return s; end end
    return styles[1];
end
M.by_id = by_id;

local function image(file, w, h, pivot)
    local box = v.ui.image({ file = file, width = w, height = h, visible = false });
    v.world.place(box, 0, 0, 0, { pivot = pivot, distance = YALMS, walls = false });
    return box;
end
local function put(box, x, y, z, up, scale, opacity)
    at.x, at.y, at.z, opt.up, opt.scale = x, y, z, up, scale;
    v.world.update(box, opt);
    box.opacity = opacity;
end

-- The boxes of one light. The dots are made as the style asks for them.
local function make()
    local b = { shown = false, beams = {}, tint = {} };
    if (style.pool) then b.glow = image('images/dot.png', style.pool.width, style.pool.height, 'center'); end
    for i, beam in ipairs(style.beams or {}) do b.beams[i] = image(beam.file, beam.width, PIXELS, 'bottom'); end
    b.ground = { used = 0, shown = 0, max = GROUND, file = 'images/dot.png', size = 26 };
    b.air    = { used = 0, shown = 0, max = AIR, file = style.spark or 'images/spark.png', size = 24 };
    return b;
end
local function free(b)
    if (b.glow) then b.glow:destroy(); end
    for _, list in ipairs({ b.beams, b.ground, b.air }) do
        for _, box in ipairs(list) do box:destroy(); end
    end
end
local function finish(dots)                          -- hides what the last frame showed and this one didn't
    for i = dots.used + 1, dots.shown do dots[i].visible = false; end
    dots.shown, dots.used = dots.used, 0;
end
local function solid(b, on)
    if (b.shown == on) then return; end
    b.shown = on;
    if (b.glow) then b.glow.visible = on; end
    for _, box in ipairs(b.beams) do box.visible = on; end
end
local function tint(b, key, box, color)
    if (b.tint[key] ~= color) then b.tint[key] = color; box.color = color; end
end

-- What a style draws with (styles.lua has what each does). With several lights up each shows only some of its dots:
-- every second one from three lights, every third from five.
local g = { t = 0, r = 1, size = 1, height = 1 };
local cur, cx, cy, cz, light, accent, bright, skip, count;
local function dot(dots, dx, dy, up, scale, alpha, second)
    count = count + 1;
    if (count % skip ~= 0 or dots.used >= dots.max) then return; end
    local n = dots.used + 1;
    dots.used = n;
    if (dots[n] == nil) then dots[n] = image(dots.file, dots.size, dots.size, 'center'); end
    tint(cur, dots[n], dots[n], second and accent or light);
    put(dots[n], cx + dx, cy + dy, cz, up, scale * g.size, min(alpha * bright, 1));
    if (n > dots.shown) then dots[n].visible = true; end
end
function g.ground(dx, dy, scale, alpha, second) dot(cur.ground, dx, dy, 0.05, scale, alpha, second); end
function g.air(dx, dy, up, scale, alpha, second) dot(cur.air, dx, dy, up, scale, alpha, second); end

function M.usable() return usable; end
function M.destroy()
    for _, b in ipairs(pool) do free(b); end
    pool = {};
end

-- Each frame. list: entity indexes; look: { style, color, accent, height, size, bright }, height 1 is the beacon addon's own.
function M.draw(list, look)
    if (not usable) then return; end
    local s = by_id(look.style);
    if (s ~= style) then M.destroy(); style = s; end
    local n = 0;
    if (#list > 0 and not v.ui.interface_hidden()) then
        g.t, g.size, g.height = os.clock(), look.size, look.height;
        light, accent, bright = look.color, look.accent, look.bright;
        skip = #list <= 2 and 1 or #list <= 4 and 2 or 3;
        for _, idx in ipairs(list) do
            local e = n < MAX and v.game.entity(idx) or nil;
            if (e ~= nil) then
                n = n + 1;
                pool[n] = pool[n] or make();
                cur, cx, cy, cz, count = pool[n], e.x, e.y, e.z, 0;
                g.r = (e.hitbox_size or 0.5) * g.size + 0.5;
                if (cur.glow) then
                    tint(cur, 'glow', cur.glow, light);
                    put(cur.glow, cx, cy, cz, 0.05, g.size, min(style.pool.alpha(g.t) * bright, 1));
                end
                for i, box in ipairs(cur.beams) do
                    local beam = style.beams[i];
                    tint(cur, i, box, beam.accent and accent or light);
                    local high = floor(PIXELS * beam.height * g.height);
                    if (cur.tint['h' .. i] ~= high) then cur.tint['h' .. i] = high; box.height = high; end
                    put(box, cx, cy, cz, 0, g.size, min(beam.alpha(g.t) * bright, 1));
                end
                solid(cur, true);
                style.ground(g);
                finish(cur.ground);
                if (style.air) then style.air(g); end
                finish(cur.air);
            end
        end
    end
    for i = n + 1, #pool do
        solid(pool[i], false);
        finish(pool[i].ground);
        finish(pool[i].air);
    end
end

return M;
