-- nyzul's beacon styles: those of the beacon addon, and 'simple', the light nyzul had first. One is:
--   id, name, desc
--   kind               'beam' or 'ground': which list the window puts it in
--   pool               soft glow at the feet: { width, height, alpha = function (t) }
--   beams              pictures standing on the target, drawn in this order:
--                      { file, width, height (1: the height slider's own), accent, alpha = function (t) }
--   spark              the picture for `air` sparks (default images/spark.png)
--   ground(g)          dots lying on the ground, each frame
--   air(g)             sparks above it, each frame; left out in Ground only
--
-- g: t seconds, r the ring round the target, size, height, and
--   g.ground(dx, dy, scale, alpha, accent)      a dot, yalms from the target
--   g.air(dx, dy, up, scale, alpha, accent)     a spark, `up` yalms over the ground
-- accent: the second colour, not the first.

local sin, cos, sqrt, ceil, min, max = math.sin, math.cos, math.sqrt, math.ceil, math.min, math.max
local TWO_PI = math.pi * 2
local GOLDEN = 2.39996
local GAP    = 0.26          -- yalms between a line's dots, so they read as a line

local function ring(g, r, spin, alpha, accent, scale, wave)
    local gap = GAP * g.size
    local n = min(ceil(TWO_PI * r / gap), 64)
    local s = max(TWO_PI * r / n / gap, 1) * (scale or 1)    -- a big target's ring: fatter dots, not more
    for i = 1, n do
        local a = i / n * TWO_PI + spin
        local shade = wave and (0.7 + 0.3 * sin(a * 3 + g.t * 2)) or 1
        g.ground(cos(a) * r, sin(a) * r, s, alpha * shade, accent)
    end
end

local function line(g, x1, y1, x2, y2, alpha, accent, scale)
    local gap = GAP * g.size
    local n = min(ceil(sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) / gap), 16)
    for i = 0, n - 1 do
        local f = i / n
        g.ground(x1 + (x2 - x1) * f, y1 + (y2 - y1) * f, scale or 1, alpha, accent)
    end
end

local function triangle(g, r, spin, alpha, accent)
    for i = 0, 2 do
        local a, b = spin + i / 3 * TWO_PI, spin + (i + 1) / 3 * TWO_PI
        line(g, cos(a) * r, sin(a) * r, cos(b) * r, sin(b) * r, alpha, accent, 0.8)
    end
end

local function ripples(g, count, time, reach, alpha, accent)
    for i = 0, count - 1 do
        local life = ((g.t / time) + i / count) % 1
        ring(g, g.r + life * reach * g.size, 0, (1 - life) * alpha, accent, 0.7)
    end
end

-- Sparks climbing a slow spiral round the target.
local function climb(g, count, time, top, spread)
    for i = 1, count do
        local life = ((g.t / time) + i * 0.618) % 1
        local a = i / count * TWO_PI + life * 5
        local r = g.r * spread * (1 - 0.7 * life)
        g.air(cos(a) * r, sin(a) * r, life * top * g.height, 1, min(life * 6, 1) * (1 - life), true)
    end
end

local function breathe(low, high, speed, shift)
    return function (t) return low + (high - low) * (0.5 + 0.5 * sin(t * speed + (shift or 0))) end
end

return {
    {
        id = 'simple', name = 'Simple', desc = 'Column and a plain ring', kind = 'beam',
        pool = { width = 340, height = 130, alpha = breathe(0.34, 0.5, 1.7) },
        beams = {
            { file = 'images/beam_a.png', width = 280, height = 1, alpha = breathe(0.5, 0.9, 1.7) },
            { file = 'images/beam_core.png', width = 84, height = 1, accent = true, alpha = breathe(0.65, 0.95, 3.1) },
        },
        ground = function (g)
            for i = 1, 14 do
                local a = i / 14 * TWO_PI + g.t * 0.5
                g.ground(cos(a) * g.r, sin(a) * g.r, 1, 0.85, false)
            end
        end,
    },
    {
        id = 'sunwell', name = 'Sunwell', desc = 'Wide shimmering column', kind = 'beam',
        pool = { width = 340, height = 130, alpha = breathe(0.35, 0.5, 1.7) },
        beams = {
            { file = 'images/beam_a.png', width = 280, height = 1, alpha = breathe(0.45, 0.9, 1.7) },
            { file = 'images/beam_b.png', width = 280, height = 1, alpha = breathe(0.45, 0.9, 1.7, math.pi) },
            { file = 'images/beam_core.png', width = 84, height = 1, accent = true, alpha = breathe(0.65, 0.95, 3.1) },
        },
        ground = function (g)
            ring(g, g.r, g.t * 0.5, 0.85, false, 1, true)
            ripples(g, 1, 1.8, 2.2, 0.85, true)
        end,
        air = function (g) climb(g, 8, 2.6, 4.4, 0.9) end,
    },
    {
        id = 'lance', name = 'Lance', desc = 'Thin, tall and fierce', kind = 'beam',
        beams = {
            { file = 'images/beam_a.png', width = 90, height = 1.25, alpha = breathe(0.7, 0.95, 5) },
            { file = 'images/beam_core.png', width = 34, height = 1.25, accent = true, alpha = breathe(0.85, 1, 7) },
        },
        ground = function (g) ring(g, g.r * 0.6, -g.t * 2, 0.95, true, 0.7) end,
        air = function (g) climb(g, 4, 1.1, 6, 0.4) end,
    },
    {
        id = 'cathedral', name = 'Cathedral', desc = 'A fan of soft light shafts', kind = 'beam', spark = 'images/star.png',
        pool = { width = 420, height = 150, alpha = breathe(0.3, 0.45, 0.9) },
        beams = {
            { file = 'images/beam_rays.png', width = 620, height = 1, alpha = breathe(0.7, 1, 0.9) },
            { file = 'images/beam_a.png', width = 240, height = 0.9, alpha = breathe(0.25, 0.45, 1.3) },
            { file = 'images/beam_core.png', width = 60, height = 0.7, accent = true, alpha = breathe(0.45, 0.7, 1.3) },
        },
        ground = function (g) ring(g, g.r * 1.2, g.t * 0.2, 0.7, false, 1, true) end,
        air = function (g)
            for i = 1, 10 do
                local life = ((g.t / 5) + i * 0.618) % 1
                local a = i * GOLDEN
                local r = g.r * (0.5 + 1.2 * life)
                g.air(cos(a) * r, sin(a) * r, 0.5 + life * 4 * g.height, 0.9, sin(life * math.pi) * 0.9, true)
            end
        end,
    },
    {
        id = 'helix', name = 'Helix', desc = 'Two strands spiralling up', kind = 'beam',
        beams = {
            { file = 'images/beam_core.png', width = 60, height = 1, alpha = breathe(0.25, 0.4, 2) },
        },
        ground = function (g) ring(g, g.r, g.t, 0.7, false, 1, true) end,
        air = function (g)
            local top, steps = 6 * g.height, 26
            for i = 0, steps - 1 do
                local f = i / steps
                local a = f * TWO_PI * 2 + g.t * 2
                local r = g.r * (1 - 0.65 * f)
                local alpha = (1 - f) ^ 0.7
                g.air(cos(a) * r, sin(a) * r, f * top, 1, alpha, false)
                g.air(-cos(a) * r, -sin(a) * r, f * top, 1, alpha, true)
            end
        end,
    },
    {
        id = 'geyser', name = 'Geyser', desc = 'Light fountaining up and falling', kind = 'beam',
        pool = { width = 300, height = 110, alpha = breathe(0.3, 0.55, 3) },
        beams = {
            { file = 'images/beam_a.png', width = 200, height = 0.75, alpha = breathe(0.35, 0.8, 3) },
            { file = 'images/beam_core.png', width = 70, height = 0.75, accent = true, alpha = breathe(0.5, 0.9, 3) },
        },
        ground = function (g) ripples(g, 2, 1.4, 1.8, 0.8, true) end,
        air = function (g)
            for i = 1, 24 do
                local life = ((g.t / 1.5) + i * 0.618) % 1
                local a = i * GOLDEN
                local r = g.r * 0.45 * (0.3 + life)
                local arc = life * (1.3 - 0.6 * life) * 7 * g.height     -- up, slowing, and falling back
                g.air(cos(a) * r, sin(a) * r, arc, 0.9, (1 - life) ^ 0.6, i % 3 == 0)
            end
        end,
    },
    {
        id = 'halo', name = 'Halo', desc = 'One clean breathing ring', kind = 'ground',
        ground = function (g)
            local swell = 0.5 + 0.5 * sin(g.t * 1.6)
            ring(g, g.r + swell * 0.12, 0, 0.2 + swell * 0.15, false, 2.4)
            ring(g, g.r + swell * 0.12, 0, 0.95, true, 0.75)
        end,
    },
    {
        id = 'ripple', name = 'Ripple', desc = 'Rings spreading outward', kind = 'ground',
        ground = function (g)
            ripples(g, 3, 2.4, 3.2, 0.9, false)
            ring(g, g.r, 0, 0.8, true, 0.7)
        end,
    },
    {
        id = 'sigil', name = 'Sigil', desc = 'Turning hexagram circle', kind = 'ground',
        ground = function (g)
            local r = g.r * 1.15
            ring(g, r, -g.t * 0.25, 0.85, false, 0.8)
            ring(g, r * 0.68, g.t * 0.4, 0.7, true, 0.6)
            triangle(g, r, g.t * 0.4, 0.8, true)
            triangle(g, r, g.t * 0.4 + TWO_PI / 6, 0.8, false)
        end,
    },
    {
        id = 'compass', name = 'Compass', desc = 'Four marks closing in', kind = 'ground',
        ground = function (g)
            ring(g, g.r, 0, 0.55, false, 0.7)
            local reach = g.r + 0.7 + 0.3 * sin(g.t * 3)        -- four marks closing on the target
            for i = 0, 3 do
                local a = i / 4 * TWO_PI + g.t * 0.3
                local tip, wing = reach - 0.25, reach + 0.35
                local ax, ay = cos(a), sin(a)
                local px, py = -ay * 0.45, ax * 0.45
                line(g, ax * tip, ay * tip, ax * wing + px, ay * wing + py, 1, true, 0.85)
                line(g, ax * tip, ay * tip, ax * wing - px, ay * wing - py, 1, true, 0.85)
            end
        end,
    },
    {
        id = 'bloom', name = 'Bloom', desc = 'Rotating flower', kind = 'ground',
        ground = function (g)
            for layer = 0, 1 do
                local spin = g.t * (layer == 0 and 0.35 or -0.25)
                for i = 1, 60 do
                    local a = i / 60 * TWO_PI
                    local r = g.r * 1.15 * (0.55 + 0.45 * cos(a * 5))
                    local at = a + spin + layer * 0.63
                    g.ground(cos(at) * r, sin(at) * r, 0.8, layer == 0 and 0.9 or 0.65, layer == 1)
                end
            end
        end,
    },
    {
        id = 'embers', name = 'Embers', desc = 'A swirl of twinkling dots', kind = 'ground',
        ground = function (g)
            for i = 1, 100 do
                local r = g.r * 1.3 * sqrt(i / 100)
                local a = i * GOLDEN + g.t * 0.3
                local glow = max(sin(g.t * 2.3 + i * 1.7), 0)
                g.ground(cos(a) * r, sin(a) * r, 0.8 + glow * 0.5, 0.15 + glow * 0.85, i % 4 == 0)
            end
        end,
    },
    {
        id = 'orbit', name = 'Orbit', desc = 'Three comets circling', kind = 'ground',
        ground = function (g)
            ring(g, g.r, 0, 0.3, false, 0.6)
            for k = 0, 2 do
                local head = g.t * 2.4 + k / 3 * TWO_PI
                for i = 0, 22 do
                    local a = head - i * 0.085
                    g.ground(cos(a) * g.r, sin(a) * g.r, 1.2 - i * 0.04, (1 - i / 23) ^ 1.4, i < 6)
                end
            end
        end,
    },
}
