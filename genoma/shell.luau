--!strict
-- Filloma, the suite's PDF viewer (docs/plan.md).
--
--   filloma [file.pdf …]        (the launcher; one window, a tab each)
local g = require("@genoma")
g.icon_dir(g.dir)
local look = require("ui/look")
local docs = require("core/docs")
local config = require("core/config")
local reading = require("ui/reading")
local tabs = require("ui/tabs")
local pages = require("ui/pages")
local side = require("ui/side")
local search = require("ui/search")
local foot = require("ui/foot")
local unready = require("ui/unready")
local settings = require("ui/settings")

local function quiet<T>(f: () -> T): T return g.untracked(f) end
local function open_all(list: string)
    for path in string.gmatch(list, "[^\n]+") do docs.open(path) end
end
open_all(g.env("FILLOMA_OPEN") or "")

local function leave()
    for _, d in quiet(function() return docs.tabs.value end) do reading.leave(d) end
    config.flush()
    g.quit()
end
docs.on_empty = leave

g.ipc("filloma", {
    here = function(): string return "ok" end,
    -- `open TOKEN LIST`: the launcher's activation token ("-" for none) and a
    -- file with the paths, one a line.
    open = function(token: string, list: string): string
        local file = g.file { path = list, watch = false }
        open_all(file.text or "")
        if token ~= "-" then g.activate(token) end
        return "ok"
    end,
})

local full = g.signal(false)
local width = g.signal(1)
local height = g.signal(1)

local function key(k: string, _: string?, mods: any)
    if mods.logo then return end
    local low = string.lower(k)
    local d = quiet(function() return docs.tab.value end)
    if quiet(pages.shown) and not quiet(function() return settings.open.value end) and pages.key(k, mods) then return end
    if mods.ctrl then
        if low == "f" then search.show()
        elseif low == "o" or low == "t" then docs.choose()
        elseif low == "w" then if d then docs.close(d) else leave() end
        elseif low == "c" then reading.copy()
        elseif low == "a" then reading.choose_all()
        elseif low == "g" then search.step(if mods.shift then -1 else 1)
        elseif k == "Tab" or k == "Page_Down" then docs.step(1)
        elseif k == "ISO_Left_Tab" or k == "Page_Up" then docs.step(-1)
        elseif k == "plus" or k == "equal" or k == "KP_Add" then reading.zoom_by(1.2)
        elseif k == "minus" or k == "KP_Subtract" then reading.zoom_by(1 / 1.2)
        elseif k == "0" or k == "KP_0" then reading.zoom_to(96 / 72)
        end
        return
    end
    if k == "Escape" then
        if quiet(function() return settings.open.value end) then settings.close()
        elseif quiet(function() return search.open.value end) then search.close()
        elseif d and quiet(function() return d.chosen.value end) then d.chosen.value = nil
        elseif quiet(function() return side.open.value end) then side.close()
        elseif quiet(function() return full.value end) then full.value = false
        end
        return
    end
    if k == "F3" then search.step(if mods.shift then -1 else 1)
    elseif k == "F11" then full.value = not quiet(function() return full.value end)
    elseif quiet(function() return search.open.value or unready.locked() end) then return
    elseif not d then return
    elseif k == "F9" then side.toggle()
    elseif mods.alt and k == "Left" or k == "BackSpace" then reading.go_back()
    elseif k == "space" then reading.hold_bar(mods.shift)
    elseif k == "Page_Down" then reading.scroll_by(0.9)
    elseif k == "Page_Up" then reading.scroll_by(-0.9)
    elseif k == "Down" then reading.scroll_by(0, 1)
    elseif k == "Up" then reading.scroll_by(0, -1)
    elseif k == "Right" then reading.go(d, quiet(function() return reading.page(d) end) + 1)
    elseif k == "Left" then reading.go(d, quiet(function() return reading.page(d) end) - 1)
    elseif k == "Home" then reading.go(d, 1)
    elseif k == "End" then reading.go(d, quiet(d.size).count)
    elseif k == "plus" or k == "equal" or k == "KP_Add" then reading.zoom_by(1.2)
    elseif k == "minus" or k == "KP_Subtract" then reading.zoom_by(1 / 1.2)
    elseif low == "g" then pages.toggle()
    elseif low == "w" then reading.fit("width")
    elseif low == "p" then reading.fit("page")
    end
end

local side_cell, side_button = side.new(function() return height.value end)
local settings_cell, settings_button = settings.new()
local foot_cell, notice = foot.new()
local words, lock = unready.new()
local pages_view, pages_bar = pages.new()
local HEAD = tabs.HEIGHT + look.margin_edge * 2

return g.window {
    title = function()
        local d = docs.tab.value
        return if d then docs.name(d) else "Filloma"
    end,
    app_id = "dev.akusen.filloma",
    width = 1000,
    height = 1100,
    min = { 420, 320 },
    fullscreen = function() return full.value end,
    on_fullscreen = function(on: boolean) full.value = on end,
    on_scale = function(scale: number) reading.pixels.value = scale end,
    on_close = leave,
    g.capsule {
        id = "window",
        grow = 1,
        radius = 0,
        fill = look.background,
        rim_top = look.CLEAR,
        rim_bottom = look.CLEAR,
        direction = "column",
        align = "stretch",
        catch = true,
        on_key = key,
        on_key_up = function(k: string) if k == "space" then reading.let_bar_go() end end,
        on_size = function(w: number, _: number) width.value = w end,
        on_drop = function(drop: any)
            for _, path in drop.files do
                if string.lower(string.sub(path, -4)) == ".pdf" then docs.open(path) end
            end
        end,
        g.box {
            id = "head",
            present = function() return not full.value end,
            height = HEAD,
            direction = "row",
            align = "center",
            padding_x = look.margin_edge * 1.5,
            tabs.new(function() return width.value - look.margin_edge * 3 end),
        },
        g.box {
            id = "body",
            grow = 1,
            direction = "column",
            align = "stretch",
            clip = true,
            on_size = function(_: number, h: number) height.value = h end,
            reading.new(function() return not pages.shown() end),
            pages_view,
            words,
            lock,
            foot_cell,
            pages_bar,
            side_cell,
            side_button,
            search.new(),
            settings_cell,
            settings_button,
            notice,
        },
    },
}
