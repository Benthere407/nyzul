-- nyzul: the beacon of light on the enemies a floor asks for. The look (and the pictures in images\) are the
-- Sunwell beam from the beacon addon. It needs VanaCore's own API, so it is kept out of nyzul.lua: that API's
-- name in the main file would make VanaCore load nyzul as one of its own addons instead of an Ashita one.
local M = {};
local MAX    = 8;       -- lights at once
local DOTS   = 14;      -- in the ring on the ground
local YALMS  = 12;      -- the pictures are their own size this far from the camera
local PIXELS = 512;
local sin, cos, pi = math.sin, math.cos, math.pi;

local v = rawget(_G, 'vana');
local usable = v ~= nil and v.world ~= nil and v.world.place ~= nil and v.ui ~= nil and v.ui.image ~= nil;
local pool = {};
local at = {};
local opt = { at = at };

local function image(file, w, h, pivot)
    local box = v.ui.image({ file = file, width = w, height = h, visible = false });
    v.world.place(box, 0, 0, 0, { pivot = pivot, distance = YALMS, walls = false });
    return box;
end
local function make()
    local b = { shown = false };
    b.glow = image('images/dot.png', 340, 130, 'center');
    b.beam = image('images/beam_a.png', 280, PIXELS, 'bottom');
    b.core = image('images/beam_core.png', 84, PIXELS, 'bottom');
    b.core.color = '#FFFFFF';
    b.all = { b.glow, b.beam, b.core };
    b.dots = {};
    for i = 1, DOTS do
        b.dots[i] = image('images/dot.png', 26, 26, 'center');
        b.all[#b.all + 1] = b.dots[i];
    end
    return b;
end
local function show(b, on)
    if (b.shown == on) then return; end
    b.shown = on;
    for _, box in ipairs(b.all) do box.visible = on; end
end
local function put(box, x, y, z, up, opacity)
    at.x, at.y, at.z, opt.up, opt.scale = x, y, z, up, 1;
    v.world.update(box, opt);
    box.opacity = opacity;
end

function M.usable() return usable; end

-- Each frame. list: entity indexes; color '#RRGGBB'; height 1 is the beacon addon's own.
function M.draw(list, color, height)
    if (not usable) then return; end
    local n, t = 0, os.clock();
    if (#list > 0 and not v.ui.interface_hidden()) then
        for _, idx in ipairs(list) do
            local e = n < MAX and v.game.entity(idx) or nil;
            if (e ~= nil) then
                n = n + 1;
                pool[n] = pool[n] or make();
                local b = pool[n];
                local r = (e.hitbox_size or 0.5) + 0.5;
                if (b.color ~= color) then
                    b.color = color;
                    b.glow.color, b.beam.color = color, color;
                    for _, d in ipairs(b.dots) do d.color = color; end
                end
                if (b.height ~= height) then
                    b.height = height;
                    b.beam.height, b.core.height = math.floor(PIXELS * height), math.floor(PIXELS * height);
                end
                put(b.glow, e.x, e.y, e.z, 0.05, 0.42 + 0.08 * sin(t * 1.7));
                put(b.beam, e.x, e.y, e.z, 0, 0.7 + 0.2 * sin(t * 1.7));
                put(b.core, e.x, e.y, e.z, 0, 0.8 + 0.15 * sin(t * 3.1));
                for i, d in ipairs(b.dots) do
                    local a = i / DOTS * 2 * pi + t * 0.5;
                    put(d, e.x + cos(a) * r, e.y + sin(a) * r, e.z, 0.05, 0.85);
                end
                show(b, true);
            end
        end
    end
    for i = n + 1, #pool do show(pool[i], false); end
end

function M.destroy()
    for _, b in ipairs(pool) do
        for _, box in ipairs(b.all) do box:destroy(); end
    end
    pool = {};
end

return M;
