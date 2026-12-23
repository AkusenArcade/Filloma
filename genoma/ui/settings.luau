--!strict
-- The settings, over the document, from the round logo button bottom right
-- (as every app of the suite). It grows from the button and casts the
-- floating shadow (tokens.css --shadow-float: 0 24px 52px).
local g = require("@genoma")
local look = require("ui/look")
local ui = require("ui/controls")
local config = require("core/config")

local M = {}

M.open = g.signal(false)
local grown = g.signal(false)
local leaving: any = nil

function M.close()
    if not g.untracked(function() return M.open.value end) then return end
    grown.value = false
    if leaving then leaving:stop() end
    leaving = g.after(look.CLOSE, function()
        leaving = nil
        M.open.value = false
    end)
end
local function toggle()
    if g.untracked(function() return grown.value end) then
        M.close()
        return
    end
    if leaving then
        leaving:stop()
        leaving = nil
    end
    M.open.value = true
    g.after(0, function() grown.value = true end)
end

local function setting(label: string, key: string, name: string): any
    return g.box {
        direction = "row",
        align = "center",
        justify = "between",
        height = look.action_height,
        g.text { text = label, color = look.text, font = look.expressive, size = look.font_text },
        ui.switch {
            id = "switch-" .. key,
            name = name,
            on = function() return config.get(key) end,
            on_toggle = function(on: boolean) config.set(key, on) end,
        },
    }
end

function M.new(): (any, any)
    local tall = g.signal(0)
    local cell = g.capsule {
        id = "settings-cell",
        overlay = true,
        present = function() return M.open.value end,
        right = look.margin_edge * 1.5,
        bottom = look.margin_edge * 1.5 + look.cell_height + 8,
        width = 300,
        height = function() return if grown.value then tall.value else 0 end,
        opacity = function() return if grown.value then 1 else 0 end,
        transition = { height = "cell_open", opacity = "cell_open" },
        clip = true,
        direction = "column",
        align = "stretch",
        radius = look.round(look.radius_panel),
        fill = look.glass_over,
        rim_top = look.rim,
        rim_bottom = look.line,
        backdrop_blur = look.glass_blur,
        shadow = function() return if look.is_dark() then "#00000099" else "#0000004d" end,
        shadow_y = 24,
        shadow_blur = 52,
        on_press = function() end,
        g.box {
            direction = "column",
            align = "stretch",
            gap = 6,
            padding = 14,
            on_size = function(_: number, h: number) tall.value = h end,
            g.box {
                direction = "row",
                align = "center",
                justify = "between",
                height = look.action_height,
                g.text { text = "Open to fit", color = look.text, font = look.expressive, size = look.font_text },
                ui.segmented {
                    id = "fit",
                    options = { { key = "width", label = "Width" }, { key = "page", label = "Page" } },
                    current = function() return config.get("fit") end,
                    on_choose = function(key: string) config.set("fit", key) end,
                },
            },
            setting("Start where it was left", "resume", "A document opens again at the page where it was left"),
        },
    }
    local button = g.box {
        overlay = true,
        right = look.margin_edge * 1.5,
        bottom = look.margin_edge * 1.5,
        ui.round {
            id = "settings",
            name = "Filloma",
            glyph = "filloma",
            glyph_size = 20,
            lit = function() return M.open.value end,
            on_click = toggle,
            props = { backdrop_blur = look.glass_blur, fill = look.glass_over },
        },
    }
    return cell, button
end

return M
