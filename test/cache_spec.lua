-- Vérifie le cache compilé des modules d'exécution, y compris ceux situés
-- dans des sous-dossiers : chaque `.moon` hors de test/, tools/, moonscript/
-- et tmp/ doit avoir un `.lua` identique à `moonc -p` et un sidecar
-- `.lua.sha256` contenant exactement le sha256 du `.moon` (64 hex, sans saut
-- de ligne).
local ROOT = (debug.getinfo(1, "S").source:match("@(.*/)") or "./"):gsub("test/$", "")
if ROOT == "" then ROOT = "./" end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function is_dir(path)
    return os.execute("test -d " .. shell_quote(path)) == 0
end

-- Racine du checkout KOReader dérivée de l'emplacement du script : le plugin
-- vit dans <checkout>/custom_plugins/sliderule.koplugin, et le checkout est
-- parfois lui-même dans un sous-dossier `koreader`. Si le script tourne
-- depuis une copie du plugin hors du checkout (worktree imbriqué), on remonte
-- jusqu'au premier dossier qui en est un. Surcharge : KOROOT=...
local KOROOT = os.getenv("KOROOT")
if not KOROOT then
    local dir = ROOT .. "../.."
    for _ = 1, 8 do
        if is_dir(dir .. "/koreader/base") then
            KOROOT = dir .. "/koreader"
            break
        elseif is_dir(dir .. "/base") then
            KOROOT = dir
            break
        end
        dir = dir .. "/.."
    end
    KOROOT = KOROOT or ROOT .. "../.."
end

package.path = (KOROOT .. "/base/?.lua;" .. KOROOT .. "/frontend/?.lua;"
    .. "./?.lua;") .. package.path
local sha256 = require("ffi/sha2").sha256
local MOONC = os.getenv("MOONC") or "moonc"

local function read_file(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local content = f:read("*a")
    f:close()
    return content
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function compile(name)
    local cmd = MOONC .. " -p " .. shell_quote(ROOT .. name .. ".moon")
    local f = assert(io.popen(cmd, "r"), "cannot run " .. cmd)
    local out = f:read("*a")
    local ok, why, code = f:close()
    assert(ok, ("%s failed: %s %s"):format(cmd, tostring(why), tostring(code)))
    return out
end

local count = 0
-- find, plutôt qu'un glob : les modules peuvent vivre dans des sous-dossiers.
local list = assert(io.popen("cd " .. shell_quote(ROOT)
    .. " && find . -type d \\( -name test -o -name tools -o -name moonscript"
    .. " -o -name tmp \\) -prune -o -type f -name '*.moon' -print"
    .. " | sed 's|^\\./||' | sort", "r"))
for path in list:lines() do
    local name = path:match("^(.*)%.moon$")
    local lua_path = ROOT .. name .. ".lua"
    local hash_path = lua_path .. ".sha256"
    local moon_src = assert(read_file(ROOT .. name .. ".moon"),
        "cannot read " .. path)
    local expected = sha256(moon_src)

    local recorded = assert(read_file(hash_path), "missing sidecar: " .. hash_path)
    assert(recorded == expected, ("stale sidecar %s: got %q, expected %q")
        :format(hash_path, recorded, expected))

    local compiled = assert(read_file(lua_path), "missing compiled module: " .. lua_path)
    local fresh = compile(name)
    assert(compiled == fresh, ("stale compiled module %s: differs from `%s -p`")
        :format(lua_path, MOONC))

    print(("OK: %s (sha256 %s)"):format(path, expected:sub(1, 12)))
    count = count + 1
end
list:close()
assert(count > 0, "no runtime .moon found under " .. ROOT)
print(("OK: %d runtime module(s): .lua and .lua.sha256 are up to date"):format(count))
