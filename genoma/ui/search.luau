--!strict
-- Looking for words: a cell under the tabs, top right, open while they are
-- looked for (Ctrl+F).
local g = require("@genoma")
local docs = require("core/docs")
local look = require("ui/look")
local ui = require("ui/controls")
local reading = require("ui/reading")
local pages = require("ui/pages")

local M = {}

M.open = g.signal(false)
local function quiet<T>(f: () -> T): T return g.untracked(f) end
local function doc(): docs.Doc? return docs.tab.value end

local waiting: any = nil
local function look_for(words: string)
    local d = quiet(doc)
    if not d then return end
    docs.find(d, words, quiet(function() return reading.page(d) end), function(i: number) reading.reveal(d, i) end)
end
local function typed(words: string)
    if waiting then waiting:stop() end
    waiting = g.after(0.15, function()
        waiting = nil
        look_for(words)
    end)
end
function M.step(by: number)
    local d = quiet(doc)
    if not d or #d.search.list == 0 then return end
    local i = (quiet(function() return d.search.at.value end) - 1 + by) % #d.search.list + 1
    d.search.at.value = i
    reading.reveal(d, i)
end
function M.show() M.open.value = true end
function M.close()
    if waiting then waiting:stop() end
    waiting = nil
    M.open.value = false
    for _, d in quiet(function() return docs.tabs.value end) do
        if quiet(function() return d.search.words.value end) ~= "" then docs.find(d, "", 1, function() end) end
    end
end
M.look_for = look_for

local function count(): string
    local d = doc()
    if not d or d.search.words.value == "" then return "" end
    local _ = d.search.rev.value
    local n = #d.search.list
    if n == 0 then return if d.search.done.value then "None" else "" end
    return `{d.search.at.value} / {n}`
end

function M.new(): any
    return g.capsule {
        id = "search-cell",
        overlay = true,
        right = look.margin_edge * 1.5,
        top = look.margin_edge,
        present = function() return M.open.value and doc() ~= nil and not pages.on.value end,
        height = look.cell_height,
        direction = "row",
        align = "center",
        gap = 6,
        padding_x = 14,
        radius = look.round(look.cell_height / 2),
        fill = look.glass_over,
        rim_top = look.rim,
        rim_bottom = look.line,
        backdrop_blur = look.glass_blur,
        shadow = function() return if look.is_dark() then "#00000099" else "#0000004d" end,
        shadow_y = 24,
        shadow_blur = 52,
        on_press = function() end,
        ui.glyph("search", 18),
        g.field {
            id = "search",
            width = 200,
            font = look.expressive,
            size = look.font_label,
            color = look.text,
            caret_color = look.primary,
            selection_color = look.chosen,
            placeholder = "Find in the document",
            focused = function() return M.open.value and not pages.on.value end,
            text = function() local d = doc() return if d then d.search.words.value else "" end,
            select = "all",
            on_change = typed,
            on_submit = function(words: string)
                local d = quiet(doc)
                if d and quiet(function() return d.search.words.value end) ~= words then
                    if waiting then waiting:stop() end
                    look_for(words)
                else
                    M.step(if quiet(function() return g.modifiers().shift end) then -1 else 1)
                end
            end,
        },
        g.text { text = count, min_width = 56, color = look.text_faint, font = look.technical, size = look.font_meta, tabular = true },
        ui.small("search-before", "The one before", "chevron-up", function() M.step(-1) end),
        ui.small("search-next", "The next one", "chevron-down", function() M.step(1) end),
        ui.small("search-close", "Close", "close", M.close),
    }
end

return M
