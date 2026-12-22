-- nyzul: talks to the nyzul addon in your other game windows on this PC. Nothing goes to the game server.
-- Kept out of nyzul.lua because it needs VanaCore's own API (see beams.lua).
local M = {};
local v = rawget(_G, 'vana');
local usable = v ~= nil and v.ipc ~= nil and v.ipc.send ~= nil and v.on ~= nil;

function M.usable() return usable; end
function M.send(text)
    if (usable) then v.ipc.send(text); end
end
function M.listen(fn)
    if (usable) then v.on('ipc', function (e) fn(e.message or ''); end); end
end

-- Is another addon loaded in this game? (0 is one that crashed, 4 one being unloaded)
function M.addon_loaded(name)
    if (v == nil or v.addons == nil or v.addons.loaded == nil) then return false; end
    for _, a in ipairs(v.addons.loaded()) do
        if ((a.name or ''):lower() == name and a.state ~= 0 and a.state ~= 4) then return true; end
    end
    return false;
end

return M;
