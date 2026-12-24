--!strict
-- The pages in one column, as they are read. Genoma scrolls them; only
-- those near the window are drawn, at the screen's own pixels: while a zoom
-- moves, the page as last drawn stands in, sharp again once it rests. Closer
-- than a whole page is worth drawing, what is seen of it is drawn in tiles.
local g = require("@genoma")
local clipboard = require("@genoma/clipboard")
local docs = require("core/docs")
local places = require("core/places")
local config = require("core/config")
local look = require("ui/look")
local scroll_mark = require("ui/scroll_mark")

local M = {}

-- The column has no margin: across the window, a page reaches its edges, and
-- the buttons stand wholly on it (Akusen, 2026-12-24).
local PAD, GAP = 0, 12
-- The most a whole page is drawn at, pixels in all; and a tile's side.
local WHOLE, TILE = 9e6, 1024
local LEAST, MOST = 0.1, 16
local PAPER = "#ffffff"

-- The view's room, and the screen's pixels to a unit: kept over a reload,
-- which is not told them again.
M.area = g.signal({ w = 1, h = 1 })
M.pixels = g.state("pixels", 1)
M.on_active = function() end
M.on_say = function(_: string) end

local function quiet<T>(f: () -> T): T return g.untracked(f) end
local function doc(): docs.Doc? return docs.tab.value end

-- ---- Where things are ---------------------------------------------------------

function M.scale(d: docs.Doc): number
    local fit, a = d.fit.value, M.area.value
    if fit == "free" then return d.zoom.value end
    local s = d.size()
    local across = (a.w - PAD * 2) / s.widest
    if fit == "width" then return math.clamp(across, LEAST, MOST) end
    return math.clamp(math.min(across, (a.h - PAD * 2) / s.highest), LEAST, MOST)
end
local function top(d: docs.Doc, n: number, z: number): number return PAD + d.size().sum[n] * z + (n - 1) * GAP end
local function whole(d: docs.Doc, z: number): (number, number)
    local s, a = d.size(), M.area.value
    return math.max(a.w, s.widest * z + PAD * 2), PAD * 2 + s.sum[s.count + 1] * z + math.max(0, s.count - 1) * GAP
end
local function left(d: docs.Doc, n: number, z: number): number
    return ((whole(d, z)) - d.size().w[n] * z) / 2
end
-- The page at `y` down the column, or the one above the gap there.
local function page_at(d: docs.Doc, y: number, z: number): number
    local low, high = 1, math.max(1, d.size().count)
    while low < high do
        local mid = math.ceil((low + high) / 2)
        if top(d, mid, z) <= y then low = mid else high = mid - 1 end
    end
    return low
end
-- The page read now.
function M.page(d: docs.Doc): number
    return page_at(d, d.at.value.y + M.area.value.h * 0.4, M.scale(d))
end

-- What stands under a point of the view, whatever the scale becomes: a page,
-- how far down it, and how far from the column's middle, points.
type Anchor = { page: number, down: number, across: number }
local function anchor(d: docs.Doc, vx: number, vy: number): Anchor
    return quiet(function()
        local z, at = M.scale(d), d.at.value
        local y = at.y + vy
        local n = page_at(d, y, z)
        return { page = n, down = (y - top(d, n, z)) / z, across = (at.x + vx - (whole(d, z)) / 2) / z }
    end)
end
local function put(d: docs.Doc, a: Anchor, vx: number, vy: number)
    quiet(function()
        local z, area = M.scale(d), M.area.value
        local w, h = whole(d, z)
        d.at.value = {
            x = math.clamp(w / 2 + a.across * z - vx, 0, math.max(0, w - area.w)),
            y = math.clamp(top(d, a.page, z) + a.down * z - vy, 0, math.max(0, h - area.h)),
        }
    end)
end
-- Changes how it is seen, what was at that point staying there.
local function hold(d: docs.Doc, vx: number, vy: number, change: () -> ())
    if quiet(function() return d.size().count end) == 0 then
        change()
        return
    end
    local a = anchor(d, vx, vy)
    g.batch(function()
        change()
        put(d, a, vx, vy)
    end)
end

function M.set_area(w: number, h: number)
    local d = quiet(doc)
    local function change() M.area.value = { w = w, h = h } end
    if d and d.placed then hold(d, w / 2, 0, change) else change() end
end

function M.zoom_to(to: number, x: number?, y: number?)
    local d = quiet(doc)
    if not d then return end
    local a = quiet(function() return M.area.value end)
    hold(d, x or a.w / 2, y or a.h / 2, function()
        d.fit.value = "free"
        d.zoom.value = math.clamp(to, LEAST, MOST)
    end)
    M.on_active()
end
function M.zoom_by(by: number, x: number?, y: number?)
    local d = quiet(doc)
    if d then M.zoom_to(quiet(function() return M.scale(d) end) * by, x, y) end
end
function M.fit(how: string)
    local d = quiet(doc)
    if not d then return end
    hold(d, quiet(function() return M.area.value.w end) / 2, 0, function() d.fit.value = how end)
    M.on_active()
end

function M.go(d: docs.Doc, page: number, down: number?)
    local n = quiet(function() return d.size().count end)
    if n == 0 then return end
    page = math.clamp(math.floor(page), 1, n)
    put(d, { page = page, down = down or 0, across = 0 }, quiet(function() return M.area.value.w end) / 2, if down then 24 else 0)
    M.on_active()
end
function M.scroll_by(share: number, lines: number?)
    local d = quiet(doc)
    if not d then return end
    quiet(function()
        local a, at = M.area.value, d.at.value
        local _, h = whole(d, M.scale(d))
        d.at.value = { x = at.x, y = math.clamp(at.y + a.h * share + (lines or 0) * 60, 0, math.max(0, h - a.h)) }
    end)
end
-- Follows a link; and back to where it was followed from.
local function follow(d: docs.Doc, l: any)
    if l.page then
        table.insert(d.back, quiet(function() return d.at.value end))
        if #d.back > 50 then table.remove(d.back, 1) end
        M.go(d, l.page, l.top)
    elseif l.address then
        -- Only what a browser or a mail program opens: a document does not
        -- start anything else.
        local scheme = string.lower(string.match(l.address, "^(%a[%w+.-]*):") or "")
        if scheme == "http" or scheme == "https" or scheme == "mailto" then
            g.process { command = { "xdg-open", l.address } }
            M.on_say(l.address)
        else
            M.on_say("Not opened: " .. l.address)
        end
    end
end
M.follow = follow
function M.go_back()
    local d = quiet(doc)
    local to = d and table.remove(d.back)
    if d and to then d.at.value = to end
end
-- A place found, brought into view with room around it.
function M.reveal(d: docs.Doc, i: number)
    local p = d.search.list[i]
    if not p or not p.areas[1] then return end
    local at = p.areas[1]
    quiet(function()
        local z, a = M.scale(d), M.area.value
        local y, x = top(d, p.page, z) + at.y * z, left(d, p.page, z) + at.x * z
        local now = d.at.value
        local w, h = whole(d, z)
        local to = { x = now.x, y = now.y }
        if y < now.y + 70 or y > now.y + a.h - 90 then to.y = y - a.h * 0.35 end
        if x < now.x + 10 or x + at.w * z > now.x + a.w - 10 then to.x = x - a.w * 0.4 end
        d.at.value = { x = math.clamp(to.x, 0, math.max(0, w - a.w)), y = math.clamp(to.y, 0, math.max(0, h - a.h)) }
    end)
end

-- Where it was left, once it can be known.
g.effect(function()
    local d = doc()
    if not d or d.placed or d.size().count == 0 or M.area.value.w <= 1 then return end
    d.placed = true
    local was = if quiet(function() return config.get("resume") end) then places.at(d.path) else nil
    if was then
        put(d, { page = math.clamp(was.page, 1, quiet(d.size).count), down = was.down, across = 0 }, quiet(function() return M.area.value.w end) / 2, 0)
    end
end)
function M.leave(d: docs.Doc)
    if not d.placed or quiet(function() return d.size().count end) == 0 then return end
    local a = anchor(d, 0, 0)
    places.leave(d.path, a.page, a.down)
end
docs.on_leave = M.leave

-- ---- What is chosen -------------------------------------------------------------

local function before(a: docs.Point, b: docs.Point): boolean return a.page < b.page end
-- What of page `n` is chosen, as g.pdf's select takes it; nil for none.
local function part(d: docs.Doc, n: number): any
    local c = d.chosen.value
    if not c then return nil end
    if c.all then return {} end
    local a, b = c.from, c.to
    if before(b, a) then a, b = b, a end
    if n < a.page or n > b.page then return nil end
    return { from = if n == a.page then a else nil, to = if n == b.page then b else nil, unit = c.unit }
end
function M.choose_all()
    local d = quiet(doc)
    if d then d.chosen.value = { from = { page = 1, x = 0, y = 0 }, to = { page = 1, x = 0, y = 0 }, unit = "letter", all = true } end
end
-- Copies it: pages not read yet are waited for.
function M.copy()
    local d = quiet(doc)
    local c = d and quiet(function() return d.chosen.value end)
    if not d or not c then return end
    local first, last = math.min(c.from.page, c.to.page), math.max(c.from.page, c.to.page)
    if c.all then first, last = 1, quiet(d.size).count end
    local texts: { [number]: string } = {}
    local next_one, tries = first, 0
    local function read()
        if quiet(function() return d.chosen.value end) ~= c then return end
        while next_one <= last do
            local n = next_one
            if quiet(function() return d.pdf:text(n) end) == nil then
                tries += 1
                if tries < 2000 then g.after(0.02, read) else M.on_say("Not copied") end
                return
            end
            local s = quiet(function() return d.pdf:select(n, part(d, n)) end)
            texts[n] = if s then s.text else ""
            next_one += 1
        end
        local out: { string } = {}
        for n = first, last do if texts[n] ~= "" then table.insert(out, texts[n]) end end
        local text = table.concat(out, "\n")
        if text == "" then return end
        clipboard:set_text(text)
        M.on_say("Copied")
    end
    read()
end

-- ---- Drawn ----------------------------------------------------------------------

-- The scale pages are drawn at: the one seen, once it rests.
local sharp = g.signal(0)
do
    local waiting: any = nil
    local whose: docs.Doc? = nil
    g.watch(function(): string
        local d = doc()
        return if d and d.size().count > 0 then `{d.id}:{M.scale(d)}` else ""
    end, function(key: string)
        local d = quiet(doc)
        if key == "" or not d then return end
        if waiting then waiting:stop() end
        local function now()
            waiting = nil
            sharp.value = quiet(function() return M.scale(d) end)
        end
        if whose ~= d then
            whose = d
            now()
        else
            waiting = g.after(0.12, now)
        end
    end)
end

type Seen = { doc: docs.Doc, page: number }
local span = g.computed(function(): string
    local d = doc()
    if not d or d.size().count == 0 then return "" end
    local z, a, y = M.scale(d), M.area.value, d.at.value.y
    return `{page_at(d, y - a.h * 0.5, z)}:{page_at(d, y + a.h * 1.5, z)}`
end)
local function seen(): { Seen }
    local first, last = string.match(span.value, "^(%d+):(%d+)$")
    local d = doc()
    local out: { Seen } = {}
    if d and first and last then
        for n = tonumber(first) :: number, math.min(tonumber(last) :: number, d.size().count) do table.insert(out, { doc = d, page = n }) end
    end
    return out
end

local function row(item: () -> Seen): any
    local it = quiet(item)
    local d, n = it.doc, it.page
    local function own(): (number, number)
        local s = d.size()
        return s.w[n] or 1, s.h[n] or 1
    end
    local function z(): number return M.scale(d) end
    local function w(): number return (own()) * z() end
    local function h(): number return select(2, own()) * z() end
    -- The pixels across it would have, and those it is drawn whole at.
    local function wanted(): number return math.max(1, math.floor((own()) * sharp.value * M.pixels.value + 0.5)) end
    local function drawn(): number
        local pw, ph = own()
        return math.min(wanted(), math.floor(math.sqrt(WHOLE * pw / ph)))
    end
    type Tile = { x: number, y: number, w: number, h: number, across: number, key: string }
    local function tiles(): { Tile }
        local across = wanted()
        local out: { Tile } = {}
        if across <= drawn() then return out end
        local pw, ph = own()
        local tall = across * ph / pw
        local at, a, k = d.at.value, M.area.value, across / w()
        local x0, y0 = (at.x - left(d, n, z())) * k, (at.y - top(d, n, z())) * k
        local i0, i1 = math.max(0, x0 // TILE), math.min(math.ceil(across / TILE) - 1, (x0 + a.w * k) // TILE)
        local j0, j1 = math.max(0, y0 // TILE), math.min(math.ceil(tall / TILE) - 1, (y0 + a.h * k) // TILE)
        for j = j0, j1 do
            for i = i0, i1 do
                local tw, th = math.min(TILE, across - i * TILE), math.min(TILE, tall - j * TILE)
                table.insert(out, { x = i * TILE / across, y = j * TILE / tall, w = tw / across, h = th / tall, across = across, key = `{across}:{i}:{j}` })
            end
        end
        return out
    end
    local function marks(items: () -> { any }, colour: (any) -> string): any
        return g.each {
            overlay = true,
            attach = "corner",
            items = items,
            key = function(a: any) return a.key end,
            row = function(at: () -> any): any
                return g.capsule {
                    overlay = true,
                    attach = "corner",
                    offset_x = function() return at().x * z() end,
                    offset_y = function() return at().y * z() end,
                    width = function() return at().w * z() end,
                    height = function() return at().h * z() end,
                    radius = 2,
                    fill = function() return colour(at()) end,
                    rim_top = look.CLEAR,
                    rim_bottom = look.CLEAR,
                }
            end,
        }
    end
    return g.capsule {
        id = "page-" .. n,
        role = "group",
        name = "Page " .. n,
        overlay = true,
        attach = "corner",
        offset_x = function() return left(d, n, z()) end,
        offset_y = function() return top(d, n, z()) end,
        width = w,
        height = h,
        radius = 0,
        fill = PAPER,
        rim_top = look.CLEAR,
        rim_bottom = look.CLEAR,
        shadow = "#00000040",
        shadow_y = 2,
        shadow_blur = 10,
        g.image {
            overlay = true,
            attach = "corner",
            width = w,
            height = h,
            fit = "fill",
            src = function() return d.pdf:page(n, drawn()) end,
        },
        g.each {
            overlay = true,
            attach = "corner",
            items = tiles,
            key = function(t: Tile) return t.key end,
            row = function(at: () -> Tile): any
                local t = quiet(at)
                return g.image {
                    overlay = true,
                    attach = "corner",
                    offset_x = function() return t.x * w() end,
                    offset_y = function() return t.y * h() end,
                    width = function() return t.w * w() end,
                    height = function() return t.h * h() end,
                    fit = "fill",
                    src = function() return d.pdf:page(n, t.across, { x = t.x, y = t.y, w = t.w, h = t.h }) end,
                }
            end,
        },
        marks(function()
            local s = d.search
            local _ = s.rev.value
            local out: { any } = {}
            for _, i in s.by_page[n] or {} do
                for k, a in s.list[i].areas do
                    table.insert(out, { key = `{i}:{k}`, x = a.x, y = a.y, w = a.w, h = a.h, at = i })
                end
            end
            return out
        end, function(a: any): string
            return g.colour.alpha(if a.at == d.search.at.value then look.secondary() else look.primary(), if a.at == d.search.at.value then 0.6 else 0.3)
        end),
        marks(function()
            local p = part(d, n)
            local s = p and d.pdf:select(n, p)
            local out: { any } = {}
            for k, a in if s then s.areas else {} do
                table.insert(out, { key = k, x = a.x, y = a.y, w = a.w, h = a.h })
            end
            return out
        end, function() return g.colour.alpha(look.primary(), 0.4) end),
    }
end

-- ---- The hand ---------------------------------------------------------------------

local function point(d: docs.Doc, x: number, y: number): docs.Point
    return quiet(function()
        local z = M.scale(d)
        local n = page_at(d, y, z)
        return { page = n, x = (x - left(d, n, z)) / z, y = (y - top(d, n, z)) / z }
    end)
end
local function link(d: docs.Doc, p: docs.Point): any
    for _, l in quiet(function() return d.pdf:links(p.page) end) or {} do
        if p.x >= l.x and p.x <= l.x + l.w and p.y >= l.y and p.y <= l.y + l.h then return l end
    end
    return nil
end

-- The space bar: held, the hand that drags the pages; let go at once, a
-- screen further (back with Shift). A bar held long enough to repeat, or
-- that dragged something, was the hand's.
local holding: { by: number, hand: boolean }? = nil
local held = g.signal(false)
local panning = g.signal(false)
-- Text is being chosen: the bar does not take the pointer away from it.
local choosing = false
function M.hold_bar(back: boolean)
    if holding then
        holding.hand = true
        return
    end
    holding = { by = if back then -0.9 else 0.9, hand = choosing }
    held.value = not choosing
end
function M.let_bar_go()
    local h = holding
    if not h then return end
    holding = nil
    held.value = false
    if not h.hand then M.scroll_by(h.by) end
end

-- Over the pages while the bar is held, until the drag it began ends. In the
-- column, at the part of it seen: a wheel or a pinch goes on to what is there.
local function hand_over(): any
    local last = { x = 0, y = 0 }
    return g.box {
        id = "hand",
        overlay = true,
        attach = "corner",
        offset_x = function() local d = doc() return if d then d.at.value.x else 0 end,
        offset_y = function() local d = doc() return if d then d.at.value.y else 0 end,
        present = function() return held.value or panning.value end,
        width = function() return M.area.value.w end,
        height = function() return M.area.value.h end,
        cursor = function() return if panning.value then "grabbing" else "grab" end,
        on_press = function(button: number, x: number, y: number)
            local d = quiet(doc)
            if not d or button ~= 272 then return end
            if holding then holding.hand = true end
            last = { x = x, y = y }
            panning.value = true
        end,
        on_drag = function(x: number, y: number)
            local d = quiet(doc)
            if not d or not quiet(function() return panning.value end) then return end
            quiet(function()
                local a = M.area.value
                local w, h = whole(d, M.scale(d))
                local at = d.at.value
                d.at.value = {
                    x = math.clamp(at.x + last.x - x, 0, math.max(0, w - a.w)),
                    y = math.clamp(at.y + last.y - y, 0, math.max(0, h - a.h)),
                }
            end)
            last = { x = x, y = y }
            M.on_active()
        end,
        on_release = function() panning.value = false end,
        -- The column's own click chooses and follows links.
        on_click = function() end,
    }
end

function M.new(present: () -> boolean): any
    -- Where the pointer is in the view, and what it took hold of.
    local hand = { x = 0, y = 0 }
    local pressed: { at: docs.Point, x: number, y: number, moved: boolean }? = nil
    local shape = g.signal("default")
    local pinching: { zoom: number, anchor: Anchor }? = nil
    local pulling: any = nil
    -- The press just let go chose something: the click it ends in does not.
    local dragged = false

    local function drag(d: docs.Doc)
        local p = pressed
        if not p then return end
        local at = quiet(function() return d.at.value end)
        local x, y = hand.x + at.x, hand.y + at.y
        if not p.moved and math.abs(x - p.x) + math.abs(y - p.y) < 4 then return end
        p.moved = true
        d.chosen.value = { from = p.at, to = point(d, x, y), unit = "letter" }
    end
    local function let_go()
        dragged = pressed ~= nil and pressed.moved
        pressed = nil
        choosing = false
        if pulling then pulling:stop() end
        pulling = nil
    end
    -- Held at the view's edge, the pages come along.
    local function pull()
        local d = quiet(doc)
        if not d or not pressed or not pressed.moved then return end
        local a = quiet(function() return M.area.value end)
        local by = if hand.y < 24 then hand.y - 24 elseif hand.y > a.h - 24 then hand.y - a.h + 24 else 0
        if by == 0 then return end
        quiet(function()
            local _, h = whole(d, M.scale(d))
            d.at.value = { x = d.at.value.x, y = math.clamp(d.at.value.y + by * 0.5, 0, math.max(0, h - a.h)) }
        end)
        drag(d)
    end
    local mark = scroll_mark.new { height = function() return M.area.value.h end, x = function() return M.area.value.w - 7 end }

    return g.box {
        id = "reading",
        present = present,
        grow = 1,
        on_size = M.set_area,
        g.box {
            id = "scroller",
            overlay = true,
            left = 0,
            top = 0,
            width = function() return M.area.value.w end,
            height = function() return M.area.value.h end,
            scroll = "both",
            align = "start",
            justify = "start",
            scroll_x = function() local d = doc() return if d then d.at.value.x else 0 end,
            scroll_y = function() local d = doc() return if d then d.at.value.y else 0 end,
            on_scroll = function(x: number, y: number)
                local d = quiet(doc)
                if not d or d.size().count == 0 then return end
                d.at.value = { x = x, y = y }
                local _, h = quiet(function() return whole(d, M.scale(d)) end)
                mark.follow(y, math.max(0, h - quiet(function() return M.area.value.h end)))
                M.on_active()
            end,
            g.box {
                id = "column",
                width = function() local d = doc() return if d then (whole(d, M.scale(d))) else 1 end,
                height = function() local d = doc() return if d then select(2, whole(d, M.scale(d))) else 1 end,
                cursor = function() return shape.value end,
                on_move = function(x: number, y: number)
                    local d = quiet(doc)
                    if not d then return end
                    local at = quiet(function() return d.at.value end)
                    hand.x, hand.y = x - at.x, y - at.y
                    M.on_active()
                    if pressed then
                        drag(d)
                        return
                    end
                    local p = point(d, x, y)
                    shape.value = if link(d, p) then "pointer" elseif quiet(function() return d.pdf:over(p.page, p.x, p.y) end) then "text" else "default"
                end,
                on_press = function(button: number, x: number, y: number, touch: boolean)
                    local d = quiet(doc)
                    -- A finger moves the pages; the mouse chooses.
                    if not d or button ~= 272 or touch then return end
                    let_go()
                    choosing = true
                    if quiet(function() return g.modifiers().shift end) and quiet(function() return d.chosen.value end) then
                        local c = quiet(function() return d.chosen.value end)
                        d.chosen.value = { from = c.from, to = point(d, x, y), unit = c.unit }
                        pressed = { at = c.from, x = x, y = y, moved = true }
                        return
                    end
                    pressed = { at = point(d, x, y), x = x, y = y, moved = false }
                    pulling = g.timer { every = 1 / 60, on_tick = pull }
                end,
                on_release = let_go,
                on_click = function(button: number, x: number, y: number, count: number)
                    local d = quiet(doc)
                    if not d or button ~= 272 then return end
                    local p = point(d, x, y)
                    if count >= 2 then
                        d.chosen.value = { from = p, to = p, unit = if count == 2 then "word" else "line" }
                        return
                    end
                    if dragged then
                        dragged = false
                        return
                    end
                    d.chosen.value = nil
                    local l = link(d, p)
                    if l then follow(d, l) end
                end,
                on_wheel = function(_: number, dy: number): boolean?
                    if not quiet(function() return g.modifiers().ctrl end) then return false end
                    if dy ~= 0 then M.zoom_by(if dy > 0 then 1 / 1.15 else 1.15, hand.x, hand.y) end
                    return true
                end,
                on_pinch = function(k: number, _: number, phase: string, x: number, y: number)
                    local d = quiet(doc)
                    if not d then return end
                    local at = quiet(function() return d.at.value end)
                    local vx, vy = x - at.x, y - at.y
                    if phase == "begin" then
                        pinching = { zoom = quiet(function() return M.scale(d) end), anchor = anchor(d, vx, vy) }
                    elseif phase == "update" and pinching then
                        local p = pinching
                        g.batch(function()
                            d.fit.value = "free"
                            d.zoom.value = math.clamp(p.zoom * k, LEAST, MOST)
                            put(d, p.anchor, vx, vy)
                        end)
                        M.on_active()
                    else
                        pinching = nil
                    end
                end,
                g.each {
                    overlay = true,
                    attach = "corner",
                    items = seen,
                    key = function(s: Seen) return `{s.doc.id}:{s.page}` end,
                    row = row,
                },
                hand_over(),
            },
        },
        mark.mark,
    }
end

return M
