--!strict
-- What comes with the pointer or a movement and goes after it: the page and
-- how close it is seen, bottom centre. And what is told once (M.say).
local g = require("@genoma")
local docs = require("core/docs")
local look = require("ui/look")
local ui = require("ui/controls")
local reading = require("ui/reading")
local pages = require("ui/pages")

local M = {}

local REST = 1.6
local awake, held = g.signal(false), g.signal(false)
local resting: any = nil
function M.wake()
    if resting then resting:stop() end
    if not g.untracked(function() return awake.value end) then awake.value = true end
    resting = g.after(REST, function()
        resting = nil
        awake.value = false
    end)
end
reading.on_active = M.wake

local said = g.signal("")
local unsaying: any = nil
function M.say(text: string)
    said.value = text
    if unsaying then unsaying:stop() end
    unsaying = g.after(look.NOTE, function() said.value = "" end)
end
reading.on_say = M.say
pages.say = M.say
docs.on_trouble = M.say

local function ready(): docs.Doc?
    local d = docs.tab.value
    return if d and d.size().count > 0 then d else nil
end
local function figure(text: () -> string, width: number): any
    return g.box {
        width = width,
        direction = "row",
        justify = "center",
        g.text { text = text, color = look.text, font = look.technical, size = look.font_action, tabular = true },
    }
end

function M.new(): (any, any)
    local function out(): boolean return (awake.value or held.value) and ready() ~= nil and not pages.on.value end
    -- Gone from the hand too once it is not seen.
    local there = g.signal(false)
    g.watch(out, function(on: boolean)
        if on then there.value = true else g.after(0.2, function() if not g.untracked(out) then there.value = false end end) end
    end)
    local foot = g.box {
        overlay = true,
        left = 0,
        right = 0,
        bottom = look.margin_edge * 1.5,
        direction = "row",
        justify = "center",
        present = function() return there.value end,
        g.capsule {
            id = "foot",
            height = look.cell_height,
            direction = "row",
            align = "center",
            gap = 4,
            padding_x = 10,
            radius = look.round(look.cell_height / 2),
            fill = look.glass_over,
            rim_top = look.rim,
            rim_bottom = look.line,
            backdrop_blur = look.glass_blur,
            opacity = function() return if out() then 1 else 0 end,
            transition = { opacity = "ui_change" },
            on_hover = function(on: boolean) held.value = on end,
            on_press = function() end,
            figure(function() local d = ready() return if d then `{reading.page(d)} / {d.size().count}` else "" end, 96),
            ui.small("closer-less", "Further", "minus", function() reading.zoom_by(1 / 1.2) end),
            figure(function()
                local d = ready()
                -- 100%: its own size, 72 points to 96 units.
                return if d then `{math.floor(reading.scale(d) * 75 + 0.5)}%` else ""
            end, 52),
            ui.small("closer-more", "Closer", "plus", function() reading.zoom_by(1.2) end),
            ui.small("fit-toggle", "Fit the page or its width", function()
                local d = ready()
                return if d and d.fit.value == "width" then "fit-page" else "fit-width"
            end, function()
                local d = g.untracked(ready)
                if d then reading.fit(if g.untracked(function() return d.fit.value end) == "width" then "page" else "width") end
            end),
        },
    }
    local notice = g.box {
        overlay = true,
        left = 0,
        right = 0,
        top = look.margin_edge,
        direction = "row",
        justify = "center",
        present = function() return said.value ~= "" end,
        g.capsule {
            id = "notice",
            height = look.cell_height,
            direction = "row",
            align = "center",
            padding_x = 18,
            radius = look.round(look.cell_height / 2),
            fill = look.glass_over,
            rim_top = look.rim,
            rim_bottom = look.line,
            backdrop_blur = look.glass_blur,
            g.text {
                text = function() return said.value end,
                max_width = function() return math.max(80, reading.area.value.w - 240) end,
                ellipsize = "middle",
                color = look.text,
                font = look.expressive,
                size = look.font_text,
            },
        },
    }
    return foot, notice
end

return M
