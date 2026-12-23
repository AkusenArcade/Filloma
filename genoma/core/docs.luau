--!strict
-- The documents open, a tab each: the PDF, how close it is seen and where,
-- what is chosen in it and what was looked for.
local g = require("@genoma")
local portal = require("@genoma/portal")
local config = require("core/config")

local M = {}

export type Point = { page: number, x: number, y: number }
-- What is chosen: from a point to another, or all of it.
export type Chosen = { from: Point, to: Point, unit: string, all: boolean? }
export type Doc = {
    id: number,
    path: string,
    pdf: any,
    -- What opened it, when it asks for one.
    password: string,
    -- Logical units a point takes when `fit` is "free".
    zoom: any,
    fit: any, -- "width", "page", "free"
    -- How far it is scrolled, logical units.
    at: any,
    -- Set once it was brought to where it was left.
    placed: boolean,
    chosen: any,
    -- The pages' sizes, points; `sum[n]` the heights before page n.
    size: () -> Sizes,
    search: Search,
    -- Where links were followed from, to go back.
    back: { { x: number, y: number } },
    asking: any,
}
export type Sizes = { count: number, w: { number }, h: { number }, sum: { number }, widest: number, highest: number }
export type Search = {
    words: any,
    -- The places found, in order; filled page after page, `rev` says when.
    list: { { page: number, areas: { any } } },
    by_page: { [number]: { number } },
    rev: any,
    at: any, -- which of them is the one seen, 0 for none
    done: any,
}

M.tabs = g.signal({} :: { Doc })
M.tab = g.signal(nil :: Doc?)
M.on_empty = function() end
-- Whether its pages were changed and not saved (ui/pages.luau says).
M.unsaved = function(_: Doc): boolean return false end

local ids = 0
local EMPTY: Sizes = { count = 0, w = {}, h = {}, sum = { 0 }, widest = 1, highest = 1 }

function M.name(d: Doc): string
    local file = string.match(d.path, "[^/]*$") or d.path
    return (string.gsub(file, "%.[pP][dD][fF]$", ""))
end
function M.folder(d: Doc): string return string.match(d.path, "^(.*)/[^/]*$") or "/" end

local function make(path: string): Doc
    ids += 1
    local pdf = (g :: any).pdf { src = path, keep = 96 }
    local sizes = g.computed(function(): Sizes
        local n = pdf.count
        if pdf.state ~= "ready" or n == 0 then return EMPTY end
        local s: Sizes = { count = n, w = table.create(n), h = table.create(n), sum = { 0 }, widest = 1, highest = 1 }
        for i = 1, n do
            local w, h = pdf:size(i)
            s.w[i], s.h[i] = w, h
            s.sum[i + 1] = s.sum[i] + h
            s.widest, s.highest = math.max(s.widest, w), math.max(s.highest, h)
        end
        return s
    end)
    return {
        id = ids,
        path = path,
        pdf = pdf,
        password = "",
        zoom = g.signal(1),
        fit = g.signal(g.untracked(function() return config.get("fit") end)),
        at = g.signal({ x = 0, y = 0 }),
        placed = false,
        chosen = g.signal(nil :: Chosen?),
        size = function() return sizes.value end,
        search = { words = g.signal(""), list = {}, by_page = {}, rev = g.signal(0), at = g.signal(0), done = g.signal(true) },
        back = {},
        asking = g.signal(false),
    }
end

function M.show(d: Doc) M.tab.value = d end
-- Opened, or shown if it is open already.
function M.open(path: string)
    if path == "" then return end
    local list = g.untracked(function() return M.tabs.value end)
    for _, d in list do
        if d.path == path then
            M.show(d)
            return
        end
    end
    local d = g.lasting(function() return make(path) end)
    list = table.clone(list)
    table.insert(list, d)
    g.batch(function()
        M.tabs.value = list
        M.tab.value = d
    end)
end
function M.close(d: Doc)
    if M.unsaved(d) and not g.untracked(function() return d.asking.value end) then
        d.asking.value = true
        M.show(d)
        g.after(4, function() d.asking.value = false end)
        return
    end
    local list = table.clone(g.untracked(function() return M.tabs.value end))
    local at = table.find(list, d)
    if at == nil then return end
    M.on_leave(d)
    table.remove(list, at)
    g.batch(function()
        if g.untracked(function() return M.tab.value end) == d then M.tab.value = list[math.min(at, #list)] end
        M.tabs.value = list
    end)
    d.pdf:close()
    if #list == 0 then M.on_empty() end
end
M.on_leave = function(_: Doc) end
-- A file just written: opened, or read again where it is open already.
function M.reopen(path: string, password: string)
    M.open(path)
    local d = g.untracked(function() return M.tab.value end)
    if d and d.path == path then
        d.password = password
        d.pdf:open(path, password)
    end
end

function M.move(d: Doc, to: number)
    local list = table.clone(g.untracked(function() return M.tabs.value end))
    local at = table.find(list, d)
    if at == nil then return end
    table.remove(list, at)
    table.insert(list, to, d)
    M.tabs.value = list
end
function M.step(by: number)
    local list = g.untracked(function() return M.tabs.value end)
    local at = table.find(list, g.untracked(function() return M.tab.value end) :: any)
    if at then M.show(list[(at - 1 + by) % #list + 1]) end
end

M.on_trouble = function(_: string) end
function M.choose()
    local d = g.untracked(function() return M.tab.value end)
    portal:open_file({
        title = "Open a document",
        multiple = true,
        filters = { { name = "PDF documents", mime = { "application/pdf" } } },
        folder = if d then M.folder(d) else nil,
    }, function(paths: { string }?, e: string?)
        if e then M.on_trouble("No file chooser: " .. e) end
        for _, path in paths or {} do M.open(path) end
    end)
end

-- Looks for words in it, from the page `from` on for the first one shown.
function M.find(d: Doc, words: string, from: number, on_first: (number) -> ())
    local s = d.search
    s.words.value = words
    s.list, s.by_page = {}, {}
    g.batch(function()
        s.at.value = 0
        s.rev.value += 1
        s.done.value = string.match(words, "%S") == nil
    end)
    d.pdf:find(words, function(page: number, places: { any })
        local mine: { number } = {}
        for _, p in places do
            table.insert(s.list, { page = page, areas = p.areas })
            table.insert(mine, #s.list)
        end
        s.by_page[page] = mine
        local first = g.untracked(function() return s.at.value end) == 0 and page >= from
        g.batch(function()
            s.rev.value += 1
            if first then s.at.value = mine[1] end
        end)
        if first then on_first(mine[1]) end
    end, function(count: number)
        s.done.value = true
        -- All of them were before the page seen.
        if count > 0 and g.untracked(function() return s.at.value end) == 0 then
            s.at.value = 1
            on_first(1)
        end
    end)
end

return M
