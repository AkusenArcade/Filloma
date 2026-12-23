--!strict
-- The document's pages side by side, to be put in another order, turned,
-- taken out, and joined by those of other documents dropped among them.
-- What comes of it is always a new file (core/write.luau).
local g = require("@genoma")
local portal = require("@genoma/portal")
local docs = require("core/docs")
local write = require("core/write")
local look = require("ui/look")
local ui = require("ui/controls")
local reading = require("ui/reading")
local scroll_mark = require("ui/scroll_mark")

local M = {}

type Entry = write.Entry
type Sheet = {
    source: write.Source,
    first: { Entry },
    list: any,
    before: { { Entry } },
    after: { { Entry } },
    -- By id; `last` where a choice with Shift starts.
    chosen: any,
    last: number,
    at: any,
}

local CELL_W, CELL_H, THUMB_W, THUMB_H, PAD, FOOT = 164, 222, 132, 172, 16, 64
M.on = g.signal(false)
M.say = function(_: string) end
local area = g.signal({ w = 1, h = 1 })

local function quiet<T>(f: () -> T): T return g.untracked(f) end
local sheets: { [number]: Sheet } = {}
local made = g.signal(0)
local ids = 0
local function entries(source: write.Source, count: number): { Entry }
    local out: { Entry } = {}
    for n = 1, count do
        ids += 1
        out[n] = { id = ids, source = source, page = n, turn = 0 }
    end
    return out
end

-- The seen document's pages, once it is open and this view was asked for.
g.effect(function()
    local d = docs.tab.value
    if not M.on.value or not d or d.size().count == 0 or sheets[d.id] then return end
    quiet(function()
        local source = { path = d.path, password = d.password, pdf = d.pdf }
        local first = entries(source, d.size().count)
        sheets[d.id] = g.lasting(function(): Sheet
            return { source = source, first = first, list = g.signal(first), before = {}, after = {}, chosen = g.signal({}), last = 0, at = g.signal(0) }
        end)
        made.value += 1
    end)
end)
local function sheet(): Sheet?
    local _ = made.value
    local d = docs.tab.value
    return if d then sheets[d.id] else nil
end
function M.shown(): boolean return M.on.value and sheet() ~= nil end
function M.toggle() M.on.value = not quiet(function() return M.on.value end) end
docs.unsaved = function(d: docs.Doc): boolean
    local s = sheets[d.id]
    return s ~= nil and quiet(function() return s.list.value end) ~= s.first
end

-- ---- What is done to them ---------------------------------------------------------

local function set(s: Sheet, list: { Entry })
    table.insert(s.before, quiet(function() return s.list.value end))
    s.after = {}
    s.list.value = list
end
local function step(from: string, to: string)
    local s = quiet(sheet) :: any
    if not s then return end
    local list = table.remove(s[from])
    if not list then return end
    table.insert(s[to], quiet(function() return s.list.value end))
    s.list.value = list
end
local function chosen(s: Sheet): { Entry }
    local out: { Entry } = {}
    for _, e in s.list.value do if s.chosen.value[e.id] then table.insert(out, e) end end
    return out
end
local function some(): number local s = sheet() return if s then #chosen(s) else 0 end

local function turn(by: number)
    local s = quiet(sheet)
    if not s or quiet(some) == 0 then return end
    local picked = quiet(function() return s.chosen.value end)
    local list = table.clone(quiet(function() return s.list.value end))
    for i, e in list do
        if picked[e.id] then
            local out = table.clone(e)
            out.turn = (e.turn + by) % 4
            list[i] = out
        end
    end
    set(s, list)
end
local function remove()
    local s = quiet(sheet)
    if not s or quiet(some) == 0 then return end
    local picked, list = quiet(function() return s.chosen.value end), quiet(function() return s.list.value end)
    local out: { Entry } = {}
    for _, e in list do if not picked[e.id] then table.insert(out, e) end end
    if #out == 0 then
        M.say("A document keeps one page at least")
        return
    end
    set(s, out)
    s.chosen.value = {}
end
-- The chosen ones, together, before the page now at `to`.
local function move(s: Sheet, to: number)
    local picked, list = quiet(function() return s.chosen.value end), quiet(function() return s.list.value end)
    local out: { Entry } = {}
    for i = 1, #list + 1 do
        if i == to then for _, e in list do if picked[e.id] then table.insert(out, e) end end end
        local e = list[i]
        if e and not picked[e.id] then table.insert(out, e) end
    end
    for i, e in out do
        if e ~= list[i] then
            set(s, out)
            return
        end
    end
end
-- One place earlier or later: for a finger, which scrolls the pages.
local function nudge(by: number)
    local s = quiet(sheet)
    if not s or quiet(some) == 0 then return end
    local picked, list = quiet(function() return s.chosen.value end), quiet(function() return s.list.value end)
    local first, last = #list, 1
    for i, e in list do if picked[e.id] then first, last = math.min(first, i), math.max(last, i) end end
    move(s, if by < 0 then math.max(1, first - 1) else math.min(#list + 1, last + 2))
end
local function choose_all()
    local s = quiet(sheet)
    if not s then return end
    local all: { [number]: boolean } = {}
    for _, e in quiet(function() return s.list.value end) do all[e.id] = true end
    s.chosen.value = all
end

-- The pages of another document, before the one at `at`; at the end without.
function M.add(path: string, at: number?)
    local s = quiet(sheet)
    if not s then return end
    local source: write.Source? = nil
    for _, d in quiet(function() return docs.tabs.value end) do
        if d.path == path and quiet(function() return d.pdf.state end) == "ready" then source = { path = path, password = d.password, pdf = d.pdf } end
    end
    if path == s.source.path then source = s.source end
    local found: write.Source = source or { path = path, password = "", pdf = g.lasting(function() return (g :: any).pdf { src = path, keep = 24 } end) }
    local name = string.match(path, "[^/]*$") or path
    local function wait()
        local state = quiet(function() return found.pdf.state end)
        if state == "loading" then g.after(0.03, wait)
        elseif state == "locked" then M.say(`{name} asks for a password: open it in a tab first`)
        elseif state ~= "ready" then M.say(`{name} cannot be read`)
        else
            local new = entries(found, quiet(function() return found.pdf.count end))
            local list = table.clone(quiet(function() return s.list.value end))
            local to = math.clamp(at or #list + 1, 1, #list + 1)
            table.move(list, to, #list, to + #new)
            table.move(new, 1, #new, to, list)
            local picked: { [number]: boolean } = {}
            for _, e in new do picked[e.id] = true end
            g.batch(function()
                set(s, list)
                s.chosen.value = picked
            end)
        end
    end
    wait()
end
local function choose_added()
    portal:open_file({
        title = "Add the pages of",
        multiple = true,
        filters = { { name = "PDF documents", mime = { "application/pdf" } } },
    }, function(paths: { string }?, e: string?)
        if e then M.say("No file chooser: " .. e) end
        for _, path in paths or {} do M.add(path) end
    end)
end

local function file_name(path: string): string return string.match(path, "[^/]*$") or path end
-- `only`: the chosen ones alone (an extract); all of them otherwise.
function M.save_to(to: string, only: boolean)
    local s, d = quiet(sheet), quiet(function() return docs.tab.value end)
    if not s or not d then return end
    if string.lower(string.sub(to, -4)) ~= ".pdf" then to ..= ".pdf" end
    local list = quiet(function() return if only then chosen(s) else s.list.value end)
    write.save(list, s.source, to, function(e: string?)
        if e then
            M.say("Not saved: " .. e)
            return
        end
        M.say("Saved as " .. file_name(to))
        if only then return end
        -- The document is as it was: what was made of it is the new one,
        -- open beside it.
        s.first = quiet(function() return s.list.value end)
        s.before, s.after = {}, {}
        sheets[d.id] = nil
        g.batch(function()
            made.value += 1
            M.on.value = false
        end)
        docs.reopen(to, s.source.password)
    end)
end
local function save(only: boolean)
    local d = quiet(function() return docs.tab.value end)
    if not d or only and quiet(some) == 0 then return end
    portal:save_file({
        title = if only then "Extract the pages to" else "Save as a new document",
        name = docs.name(d) .. (if only then "-pages.pdf" else "-new.pdf"),
        folder = docs.folder(d),
    }, function(path: string?, e: string?)
        if e then M.say("No file chooser: " .. e) end
        if path then M.save_to(path, only) end
    end)
end

function M.key(k: string, mods: any): boolean
    local low = string.lower(k)
    if mods.ctrl then
        if low == "z" then
            if mods.shift then step("after", "before") else step("before", "after") end
        elseif low == "y" then step("after", "before")
        elseif low == "a" then choose_all()
        elseif low == "s" then save(false)
        else return false
        end
        return true
    end
    local s = quiet(sheet)
    if k == "Escape" then
        if s and quiet(some) > 0 then s.chosen.value = {} else M.on.value = false end
    elseif k == "Delete" or k == "BackSpace" then remove()
    elseif low == "r" then turn(if mods.shift then -1 else 1)
    elseif mods.alt and k == "Left" then nudge(-1)
    elseif mods.alt and k == "Right" then nudge(1)
    else return k ~= "F11"
    end
    return true
end

-- ---- Drawn ------------------------------------------------------------------------

local function columns(): number return math.max(1, (area.value.w - PAD * 2) // CELL_W) end
local function left(): number return (area.value.w - columns() * CELL_W) / 2 end
local function tall(s: Sheet): number return PAD * 2 + FOOT + math.ceil(#s.list.value / columns()) * CELL_H end
local function place(i: number): (number, number)
    local c = columns()
    return left() + (i - 1) % c * CELL_W, PAD + (i - 1) // c * CELL_H
end
-- The page under a point, and the gap between pages nearest to it.
local function under(s: Sheet, x: number, y: number): number?
    return quiet(function()
        local c, r = (x - left()) // CELL_W, (y - PAD) // CELL_H
        local i = r * columns() + c + 1
        return if c >= 0 and c < columns() and r >= 0 and i <= #s.list.value then i else nil
    end)
end
local function gap(s: Sheet, x: number, y: number): number
    return quiet(function()
        local c = math.clamp(math.floor((x - left()) / CELL_W + 0.5), 0, columns())
        local r = math.max(0, (y - PAD) // CELL_H)
        return math.clamp(r * columns() + c + 1, 1, #s.list.value + 1)
    end)
end

type Cell = { sheet: Sheet, entry: Entry, at: number }
local function cells(): { Cell }
    local s = sheet()
    if not s or not M.on.value then return {} end
    local c, y = columns(), s.at.value
    local first = math.max(0, (y - PAD) // CELL_H - 1) * c + 1
    local last = ((y + area.value.h - PAD) // CELL_H + 2) * c
    local out: { Cell } = {}
    for i = first, math.min(last, #s.list.value) do table.insert(out, { sheet = s, entry = s.list.value[i], at = i }) end
    return out
end

local dropping = g.signal(nil :: number?)
local dragging = g.signal(false)

local function cell(item: () -> Cell): any
    local function e(): Entry return item().entry end
    local function on(): boolean return item().sheet.chosen.value[e().id] == true end
    -- Its size as turned; and as the file has it, turned about its middle.
    local function fit(): (number, number)
        local w, h = e().source.pdf:size(e().page)
        if w == 0 then return 1, 1 end
        local flat = e().turn % 2 == 1
        local k = if flat then math.min(THUMB_W / h, THUMB_H / w) else math.min(THUMB_W / w, THUMB_H / h)
        return w * k, h * k
    end
    local function shape(): (number, number)
        local w, h = fit()
        if e().turn % 2 == 1 then return h, w end
        return w, h
    end
    return g.box {
        overlay = true,
        attach = "corner",
        offset_x = function() return (place(item().at)) end,
        offset_y = function() return (select(2, place(item().at))) end,
        transition = { offset_x = "page_move", offset_y = "page_move" },
        width = CELL_W,
        height = CELL_H,
        direction = "column",
        align = "center",
        justify = "center",
        gap = 8,
        opacity = function() return if dragging.value and on() then 0.4 else 1 end,
        g.capsule {
            width = function() return (shape()) end,
            height = function() return (select(2, shape())) end,
            radius = 0,
            fill = "#ffffff",
            rim_top = look.CLEAR,
            rim_bottom = look.CLEAR,
            outline = function() return if on() then look.secondary() else look.CLEAR end,
            outline_offset = 4,
            shadow = "#00000040",
            shadow_y = 2,
            shadow_blur = 10,
            g.image {
                overlay = true,
                attach = "corner",
                offset_x = function() return ((shape()) - (fit())) / 2 end,
                offset_y = function() return (select(2, shape()) - select(2, fit())) / 2 end,
                width = function() return (fit()) end,
                height = function() return (select(2, fit())) end,
                rotate = function() return e().turn * 90 end,
                fit = "fill",
                src = function() return e().source.pdf:page(e().page, math.floor((fit()) * reading.pixels.value + 0.5)) end,
            },
        },
        g.text {
            text = function() return tostring(item().at) end,
            color = function() return if on() then look.text() else look.text_faint() end,
            font = look.technical,
            size = look.font_meta,
            tabular = true,
        },
    }
end

function M.new(): (any, any)
    local hand = { x = 0, y = 0 }
    local pressed: { x: number, y: number, at: number }? = nil
    local dragged = false
    local pulling: any = nil
    local mark = scroll_mark.new { height = function() return area.value.h end, x = function() return area.value.w - 7 end }

    local function choose(s: Sheet, i: number?, button_mods: any)
        local list = quiet(function() return s.list.value end)
        local e = if i then list[i] else nil
        if not e or not i then
            s.chosen.value = {}
            return
        end
        if button_mods.shift and s.last > 0 then
            local out: { [number]: boolean } = {}
            for n = math.min(i, s.last), math.max(i, s.last) do if list[n] then out[list[n].id] = true end end
            s.chosen.value = out
            return
        end
        s.last = i
        if button_mods.ctrl then
            local out = table.clone(quiet(function() return s.chosen.value end))
            out[e.id] = if out[e.id] then nil else true
            s.chosen.value = out
        else
            s.chosen.value = { [e.id] = true }
        end
    end
    local function drag()
        local s, p = quiet(sheet), pressed
        if not s or not p then return end
        local x, y = hand.x, hand.y + quiet(function() return s.at.value end)
        if not dragged then
            if math.abs(x - p.x) + math.abs(y - p.y) < 6 then return end
            dragged = true
            local e = quiet(function() return s.list.value end)[p.at]
            if e and not quiet(function() return s.chosen.value end)[e.id] then s.chosen.value = { [e.id] = true } end
            dragging.value = true
        end
        dropping.value = gap(s, x, y)
    end
    local function let_go()
        local s = quiet(sheet)
        local to = quiet(function() return dropping.value end)
        if dragged and s and to then move(s, to) end
        pressed = nil
        dropping.value = nil
        dragging.value = false
        if pulling then pulling:stop() end
        pulling = nil
    end
    local function pull()
        local s = quiet(sheet)
        if not s or not dragged then return end
        local h = quiet(function() return area.value.h end)
        local by = if hand.y < 40 then hand.y - 40 elseif hand.y > h - 40 then hand.y - h + 40 else 0
        if by == 0 then return end
        s.at.value = math.clamp(quiet(function() return s.at.value end) + by * 0.4, 0, math.max(0, quiet(function() return tall(s) end) - h))
        drag()
    end

    local view = g.box {
        id = "pages",
        present = M.shown,
        grow = 1,
        on_size = function(w: number, h: number) area.value = { w = w, h = h } end,
        g.box {
            id = "pages-scroller",
            overlay = true,
            left = 0,
            top = 0,
            width = function() return area.value.w end,
            height = function() return area.value.h end,
            scroll = "y",
            align = "start",
            justify = "start",
            scroll_y = function() local s = sheet() return if s then s.at.value else 0 end,
            on_scroll = function(_: number, y: number)
                local s = quiet(sheet)
                if not s then return end
                s.at.value = y
                mark.follow(y, math.max(0, quiet(function() return tall(s) - area.value.h end)))
            end,
            g.box {
                id = "pages-ground",
                width = function() return area.value.w end,
                height = function() local s = sheet() return if s then math.max(area.value.h, tall(s)) else 1 end,
                on_move = function(x: number, y: number)
                    local s = quiet(sheet)
                    if not s then return end
                    hand.x, hand.y = x, y - quiet(function() return s.at.value end)
                    if pressed then drag() end
                end,
                on_press = function(button: number, x: number, y: number, touch: boolean)
                    dragged = false
                    local s = quiet(sheet)
                    if not s or button ~= 272 or touch then return end
                    local i = under(s, x, y)
                    if not i then return end
                    pressed = { x = x, y = y, at = i }
                    pulling = g.timer { every = 1 / 60, on_tick = pull }
                end,
                on_release = let_go,
                on_click = function(button: number, x: number, y: number, count: number)
                    local s, d = quiet(sheet), quiet(function() return docs.tab.value end)
                    if not s or not d or button ~= 272 then return end
                    if dragged then
                        dragged = false
                        return
                    end
                    local i = under(s, x, y)
                    local e = if i then quiet(function() return s.list.value end)[i] else nil
                    -- Pressed twice, a page of this document is read.
                    if count == 2 and e and e.source == s.source then
                        M.on.value = false
                        reading.go(d, e.page)
                        return
                    end
                    choose(s, i, quiet(function() return g.modifiers() end))
                end,
                on_drop = function(drop: any)
                    local s = quiet(sheet)
                    if not s then return end
                    local at: number? = gap(s, drop.x, drop.y)
                    for _, path in drop.files do
                        if string.lower(string.sub(path, -4)) == ".pdf" then M.add(path, at) end
                    end
                end,
                g.each {
                    overlay = true,
                    attach = "corner",
                    items = cells,
                    key = function(c: Cell) return c.entry.id end,
                    row = cell,
                },
                -- Where they would go.
                g.capsule {
                    overlay = true,
                    attach = "corner",
                    present = function() return dropping.value ~= nil end,
                    offset_x = function()
                        local i = dropping.value or 1
                        -- At a row's end, not at the start of the next.
                        local hand_right = i > 1 and (i - 1) % columns() == 0 and hand.x > area.value.w / 2
                        return (if hand_right then (place(i - 1)) + CELL_W else (place(i))) - 1.5
                    end,
                    offset_y = function()
                        local i = dropping.value or 1
                        local hand_right = i > 1 and (i - 1) % columns() == 0 and hand.x > area.value.w / 2
                        return select(2, place(if hand_right then i - 1 else i)) + 14
                    end,
                    width = 3,
                    height = CELL_H - 44,
                    radius = 1.5,
                    fill = look.primary,
                    rim_top = look.CLEAR,
                    rim_bottom = look.CLEAR,
                },
            },
        },
        mark.mark,
    }

    local function none(): boolean return some() == 0 end
    local function thread(): any
        return g.capsule { width = 1, height = 18, radius = 0, fill = look.line, rim_top = look.CLEAR, rim_bottom = look.CLEAR }
    end
    local bar = g.box {
        overlay = true,
        left = 0,
        right = 0,
        bottom = look.margin_edge * 1.5,
        direction = "row",
        justify = "center",
        present = M.shown,
        g.capsule {
            id = "pages-bar",
            height = look.cell_height,
            direction = "row",
            align = "center",
            gap = 6,
            padding_x = 6,
            radius = look.round(look.cell_height / 2),
            fill = look.glass_over,
            rim_top = look.rim,
            rim_bottom = look.line,
            backdrop_blur = look.glass_blur,
            on_press = function() end,
            ui.small("pages-add", "Add another document's pages", "plus", choose_added),
            thread(),
            ui.small("pages-earlier", "Earlier", "chevron-left", function() nudge(-1) end, none),
            ui.small("pages-later", "Later", "chevron-right", function() nudge(1) end, none),
            ui.small("pages-turn-left", "Turn left", "turn-left", function() turn(-1) end, none),
            ui.small("pages-turn-right", "Turn right", "turn-right", function() turn(1) end, none),
            ui.small("pages-remove", "Take out", "trash", remove, none),
            thread(),
            ui.action { id = "pages-extract", name = "The chosen pages as a new document", label = "Extract", disabled = none, on_click = function() save(true) end },
            ui.action { id = "pages-save", name = "All of them as a new document", label = "Save as", kind = "filled", on_click = function() save(false) end },
        },
    }
    return view, bar
end

return M
