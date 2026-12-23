--!strict
-- The document's pages, small, and its outline: a cell on the left, closed
-- until asked for, that grows from its button bottom left.
local g = require("@genoma")
local docs = require("core/docs")
local look = require("ui/look")
local ui = require("ui/controls")
local reading = require("ui/reading")
local pages = require("ui/pages")

local M = {}

local WIDTH, INNER, ROW, THUMB_W, THUMB_H = 216, 188, 196, 132, 160
M.open = g.signal(false)
local grown = g.signal(false)
local shows = g.signal("pages")
local leaving: any = nil

local function quiet<T>(f: () -> T): T return g.untracked(f) end

function M.close()
    if not quiet(function() return grown.value end) then return end
    grown.value = false
    leaving = g.after(look.CLOSE, function()
        leaving = nil
        M.open.value = false
    end)
end
function M.toggle()
    if quiet(function() return grown.value end) then
        M.close()
        return
    end
    if leaving then leaving:stop() end
    leaving = nil
    M.open.value = true
    g.after(0, function() grown.value = true end)
end

local function doc(): docs.Doc? return docs.tab.value end
local function outline(): { any }
    local d = doc()
    return if d then d.pdf.outline else {}
end
local function chosen(): string return if #outline() == 0 then "pages" else shows.value end

local function thumb(item: () -> any): any
    local over = g.signal(false)
    local function n(): number return item().page end
    local function d(): docs.Doc return item().doc end
    local function fit(): (number, number)
        local s = d().size()
        local w, h = s.w[n()] or 1, s.h[n()] or 1
        local k = math.min(THUMB_W / w, THUMB_H / h)
        return w * k, h * k
    end
    local function on(): boolean return reading.page(d()) == n() end
    return g.box {
        id = "thumb-" .. quiet(n),
        role = "button",
        name = "Page " .. quiet(n),
        width = INNER,
        height = ROW,
        direction = "column",
        align = "center",
        justify = "center",
        gap = 6,
        on_hover = function(v: boolean) over.value = v end,
        on_click = function() reading.go(quiet(d), quiet(n)) end,
        g.capsule {
            width = function() return (fit()) end,
            height = function() return (select(2, fit())) end,
            radius = 0,
            fill = "#ffffff",
            rim_top = look.CLEAR,
            rim_bottom = look.CLEAR,
            outline = function() return if on() then look.secondary() elseif over.value then look.node() else look.CLEAR end,
            outline_offset = 3,
            g.image {
                overlay = true,
                attach = "corner",
                width = function() return (fit()) end,
                height = function() return (select(2, fit())) end,
                fit = "fill",
                src = function() return d().pdf:page(n(), math.floor((fit()) * reading.pixels.value + 0.5)) end,
            },
        },
        g.text {
            text = function() return tostring(n()) end,
            color = function() return if on() then look.text() else look.text_faint() end,
            font = look.technical,
            size = look.font_meta,
            tabular = true,
        },
    }
end

local function heading(item: () -> any): any
    local over = g.signal(false)
    local function e(): any return item().entry end
    local function inset(): number return math.min(e().level, 5) * 12 end
    return g.capsule {
        role = "button",
        name = quiet(e).title,
        width = INNER,
        height = look.row_height,
        radius = look.within(14),
        fill = function() return if over.value then look.hovered() else look.CLEAR end,
        rim_top = look.CLEAR,
        rim_bottom = look.CLEAR,
        transition = { fill = "ui_change" },
        direction = "row",
        align = "center",
        justify = "start",
        on_hover = function(v: boolean) over.value = v end,
        on_click = function()
            local d = quiet(doc)
            if d then reading.follow(d, quiet(e)) end
        end,
        g.box { width = function() return 8 + inset() end, height = 1 },
        g.text {
            text = function() return e().title end,
            max_width = function() return INNER - 16 - inset() end,
            color = function() return if e().level == 0 then look.text() else look.text_muted() end,
            font = look.expressive,
            size = look.font_text,
        },
    }
end

function M.new(height: () -> number): (any, any)
    local function tall(): number return math.max(120, height() - look.margin_edge * 3 - look.cell_height - 8) end
    local function head(): number return if #outline() > 0 then 30 + 10 else 0 end
    local function room(): number return tall() - 28 - head() end
    local cell = g.capsule {
        id = "side-cell",
        overlay = true,
        present = function() return M.open.value and doc() ~= nil and not pages.on.value end,
        left = look.margin_edge * 1.5,
        bottom = look.margin_edge * 1.5 + look.cell_height + 8,
        width = WIDTH,
        height = function() return if grown.value then tall() else 0 end,
        opacity = function() return if grown.value then 1 else 0 end,
        transition = { height = "cell_open", opacity = "cell_open" },
        clip = true,
        radius = look.round(look.radius_panel),
        fill = look.glass_over,
        rim_top = look.rim,
        rim_bottom = look.line,
        backdrop_blur = look.glass_blur,
        shadow = function() return if look.is_dark() then "#00000099" else "#0000004d" end,
        shadow_y = 24,
        shadow_blur = 52,
        on_press = function() end,
        on_wheel = function() return true end,
        g.box {
            overlay = true,
            left = 0,
            top = 0,
            width = WIDTH,
            direction = "column",
            align = "center",
            gap = 10,
            padding_y = 14,
            g.box {
                present = function() return #outline() > 0 end,
                ui.segmented {
                    id = "side-shows",
                    options = { { key = "pages", label = "Pages" }, { key = "outline", label = "Outline" } },
                    current = chosen,
                    on_choose = function(key: string) shows.value = key end,
                },
            },
            g.list {
                id = "thumbs",
                present = function() return chosen() == "pages" end,
                width = INNER,
                height = room,
                clip = true,
                fade_bottom = 28,
                row_height = ROW,
                count = function() local d = doc() return if d then d.size().count else 0 end,
                item = function(i: number) return { doc = quiet(doc), page = i } end,
                key = function(it: any) return `{it.doc and it.doc.id}:{it.page}` end,
                reveal = function() local d = doc() return if d and d.size().count > 0 then reading.page(d) else nil end,
                row = thumb,
            },
            g.list {
                id = "outline",
                present = function() return chosen() == "outline" end,
                width = INNER,
                height = room,
                clip = true,
                fade_bottom = 28,
                row_height = look.row_height,
                count = function() return #outline() end,
                item = function(i: number) return { at = i, entry = outline()[i] } end,
                key = function(it: any) return `{(doc() :: any).id}:{it.at}` end,
                row = heading,
            },
        },
    }
    local button = g.box {
        overlay = true,
        left = look.margin_edge * 1.5,
        bottom = look.margin_edge * 1.5,
        direction = "row",
        gap = 8,
        present = function() return doc() ~= nil and (doc() :: any).size().count > 0 end,
        ui.round {
            id = "pages-view",
            name = "Arrange the pages",
            glyph = "grid",
            lit = function() return pages.on.value end,
            on_click = pages.toggle,
            props = { backdrop_blur = look.glass_blur, fill = look.glass_over },
        },
        ui.round {
            id = "side",
            present = function() return not pages.on.value end,
            name = "Pages and outline",
            glyph = "side",
            lit = function() return M.open.value end,
            on_click = M.toggle,
            props = { backdrop_blur = look.glass_blur, fill = look.glass_over },
        },
    }
    return cell, button
end

return M
