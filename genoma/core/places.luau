--!strict
-- Where each document was left, so it opens there again: kept in
-- $XDG_STATE_HOME/filloma/places.json, the last 300.
local g = require("@genoma")

local M = {}

local MOST = 300
local state = g.env("XDG_STATE_HOME") or ((g.env("HOME") or "") .. "/.local/state")
local file = g.file { path = state .. "/filloma/places.json", watch = false }

export type Place = { page: number, down: number, when: number }
local places: { [string]: Place } = {}
do
    local ok, read = pcall(g.json.decode, file.text or "")
    if ok and type(read) == "table" then
        for path, p in read do
            if type(path) == "string" and type(p) == "table" and type(p.page) == "number" and type(p.down) == "number" then
                places[path] = { page = p.page, down = p.down, when = tonumber(p.when) or 0 }
            end
        end
    end
end

function M.at(path: string): Place? return places[path] end

-- Left with `down` points of `page` above the window's top.
function M.leave(path: string, page: number, down: number)
    local was = places[path]
    if was == nil and page == 1 and down < 40 then return end
    if was and was.page == page and math.abs(was.down - down) < 1 then return end
    places[path] = { page = page, down = math.floor(down * 10) / 10, when = os.time() }
    local all: { { path: string, when: number } } = {}
    for k, p in places do table.insert(all, { path = k, when = p.when }) end
    table.sort(all, function(a, b) return a.when > b.when end)
    for i = MOST + 1, #all do places[all[i].path] = nil end
    file:write(g.json.encode(places, true))
end

return M
