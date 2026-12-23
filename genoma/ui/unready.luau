--!strict
-- What stands where the pages would be: nothing open, a document that cannot
-- be read, or one that asks for its password.
local g = require("@genoma")
local docs = require("core/docs")
local look = require("ui/look")
local ui = require("ui/controls")

local M = {}

local typed = g.signal("")
local function doc(): docs.Doc? return docs.tab.value end
function M.locked(): boolean
    local d = doc()
    return d ~= nil and d.pdf.state == "locked"
end
g.watch(function() local d = doc() return if d then d.id else 0 end, function() typed.value = "" end)

local function unlock()
    local d = g.untracked(doc)
    if not d then return end
    local password = g.untracked(function() return typed.value end)
    typed.value = ""
    if password ~= "" then
        d.password = password
        d.pdf:open(d.path, password)
    end
end

local function middle(present: () -> boolean, child: any): any
    return g.box { overlay = true, left = 0, right = 0, top = 0, bottom = 0, align = "center", justify = "center", present = present, child }
end
local function line(text: () -> string): any
    return g.text { text = text, color = look.text_muted, font = look.expressive, size = look.font_label }
end

function M.new(): (any, any)
    local words = middle(function()
        local d = doc()
        return d == nil or d.pdf.state == "error"
    end, line(function()
        local d = doc()
        return if d then "This document cannot be read" else "Drop a PDF here, or open one with +"
    end))
    local lock = middle(M.locked, g.box {
        direction = "column",
        align = "center",
        gap = 14,
        line(function()
            local d = doc()
            return if d and d.pdf.error ~= "" then "Not its password. Try again" else "This document asks for its password"
        end),
        g.capsule {
            height = look.cell_height,
            direction = "row",
            align = "center",
            gap = 10,
            padding_x = 8,
            radius = look.round(look.cell_height / 2),
            fill = look.cell,
            rim_top = look.rim,
            rim_bottom = look.line,
            g.box { width = 6 },
            g.field {
                id = "password",
                width = 220,
                secret = true,
                font = look.expressive,
                size = look.font_label,
                color = look.text,
                caret_color = look.primary,
                selection_color = look.chosen,
                placeholder = "Password",
                focused = M.locked,
                text = function() return typed.value end,
                on_change = function(t: string) typed.value = t end,
                on_submit = unlock,
            },
            ui.action { id = "unlock", name = "Open it", label = "Open", kind = "filled", on_click = unlock },
        },
    })
    return words, lock
end

return M
