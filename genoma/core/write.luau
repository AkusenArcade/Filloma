--!strict
-- Pages of one or more documents written as a new one, by qpdf. The files
-- they come from are never written to, whatever name is asked for.
local g = require("@genoma")

local M = {}

export type Source = { path: string, password: string, pdf: any }
export type Entry = { id: number, source: Source, page: number, turn: number }

-- 1, 2, 3, 7 → "1-3,7"
local function ranges(list: { number }): string
    local out: { string } = {}
    local i = 1
    while i <= #list do
        local j = i
        while list[j + 1] == list[j] + 1 do j += 1 end
        table.insert(out, if j > i then `{list[i]}-{list[j]}` else tostring(list[i]))
        i = j + 1
    end
    return table.concat(out, ",")
end

-- qpdf's arguments, a line each. `own`: the document these are the pages
-- of: its title, its outline and its lock are kept while any page of it is.
local function arguments(list: { Entry }, own: Source, out: string): { string }
    local kept = false
    for _, e in list do kept = kept or e.source == own end
    local a: { string } = {}
    if kept then
        if own.password ~= "" then table.insert(a, "--password=" .. own.password) end
        table.insert(a, own.path)
    else
        table.insert(a, "--empty")
    end
    table.insert(a, "--pages")
    local i = 1
    while i <= #list do
        local s = list[i].source
        local pages: { number } = {}
        while list[i] and list[i].source == s do
            table.insert(pages, list[i].page)
            i += 1
        end
        table.insert(a, s.path)
        if s.password ~= "" then table.insert(a, "--password=" .. s.password) end
        table.insert(a, ranges(pages))
    end
    table.insert(a, "--")
    for turn = 1, 3 do
        local pages: { number } = {}
        for n, e in list do if e.turn == turn then table.insert(pages, n) end end
        if #pages > 0 then table.insert(a, `--rotate=+{turn * 90}:{ranges(pages)}`) end
    end
    table.insert(a, out)
    return a
end
M.arguments = arguments

-- Written beside the target and moved over it once whole. qpdf ends with 3
-- when it mended something on the way: that is done too.
local SCRIPT = [[
args=$1 part=$2 to=$3; shift 3
for from in "$@"; do
    if [ "$from" -ef "$to" ]; then rm -f -- "$args"; exit 90; fi
done
qpdf "@$args"; code=$?
rm -f -- "$args"
if [ $code -ne 0 ] && [ $code -ne 3 ]; then rm -f -- "$part"; exit $code; fi
mv -f -- "$part" "$to"
]]

local count = 0
function M.save(list: { Entry }, own: Source, to: string, done: (string?) -> ())
    local from: { string } = {}
    for _, e in list do
        if table.find(from, e.source.path) == nil then table.insert(from, e.source.path) end
    end
    if table.find(from, own.path) == nil then table.insert(from, own.path) end
    for _, path in { to, table.unpack(from) } do
        if string.find(path, "\n") then
            done("a name with a line break in it")
            return
        end
    end
    count += 1
    -- In a file only this user reads: passwords do not go on a command line.
    local args = `{g.env("XDG_RUNTIME_DIR") or "/tmp"}/filloma-{os.time()}-{count}.args`
    local part = to .. ".part"
    g.file({ path = args, watch = false }):write(table.concat(arguments(list, own, part), "\n") .. "\n", { mode = "600" })
    local last = ""
    local command = { "sh", "-c", SCRIPT, "filloma-save", args, part, to }
    for _, path in from do table.insert(command, path) end
    g.lasting(function()
        g.process {
            command = command,
            on_error_line = function(line: string) last = line end,
            on_exit = function(code: number)
                if code == 0 then done(nil)
                elseif code == 90 then done("that is the original, which is never written to")
                elseif code == 127 then done("qpdf is not installed")
                else done(if last ~= "" then last else `qpdf ended with {code}`)
                end
            end,
        }
    end)
end

return M
