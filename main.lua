-- What the commands of venule-php do. Each function in `php` belongs to an entry in plugin.toml.
local php = {}

-- The last test run, for "again".
local last

local function starts(s, with) return s:sub(1, #with) == with end
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

-- Tests ----------------------------------------------------------------------

-- Pest if the project has it, or else PHPUnit.
local function runner()
  if ven.exists("vendor/bin/pest") then return "vendor/bin/pest" end
  if ven.exists("vendor/bin/phpunit") then return "vendor/bin/phpunit" end
end

local function is_test(path) return path:match("Test%.php$") or path:match("^tests/.*%.php$") end

local escapes = { n = "\n", r = "\r", ["'"] = "'", ["|"] = "|", ["["] = "[", ["]"] = "]" }

-- The values of one line of `--teamcity` output: ##teamcity[testFailed name='...' message='...']
local function event(line)
  local kind = line:match("^##teamcity%[(%w+)")
  if not kind then return end
  local values, at = {}, 1
  while true do
    local _, stop, key = line:find("(%w+)='", at)
    if not stop then break end
    local out, i = {}, stop + 1
    while i <= #line do
      local c = line:sub(i, i)
      if c == "'" then break end
      if c == "|" then
        i = i + 1
        local code = line:sub(i, i)
        if code == "0" then
          out[#out + 1] = "?"
          i = i + 5
        else
          out[#out + 1] = escapes[code] or code
        end
      else
        out[#out + 1] = c
      end
      i = i + 1
    end
    values[key], at = table.concat(out), i + 1
  end
  return kind, values
end

-- Where a test failed: the last line of the trace that is in a test file, or else the first one
-- in the project itself.
local function place(details, test_file)
  local first, best
  for path, row in details:gmatch("([^%s:]+%.php):(%d+)") do
    if not path:find("/vendor/", 1, true) and not starts(path, "vendor/") then
      first = first or { path = path, row = tonumber(row) }
      if path == test_file or (test_file and path:sub(-#test_file - 1) == "/" .. test_file) then best = { path = path, row = tonumber(row) } end
    end
  end
  return best or first
end

local function count(n, one) return n .. " " .. one .. (n == 1 and "" or "s") end

local function show(what, result)
  local problems, report, total, skipped, other, file = {}, {}, 0, 0, {}, nil
  for line in (result.out .. "\n"):gmatch("(.-)\n") do
    local kind, v = event(line)
    if kind == "testStarted" then
      total = total + 1
      local hint = v.locationHint or ""
      file = hint:match("^php_qn://(.-%.php)") or hint:match("^pest_qn://(.-%.php)")
    elseif kind == "testIgnored" then
      skipped = skipped + 1
      report[#report + 1] = "-  " .. v.name .. "  skipped"
    elseif kind == "testFailed" then
      local where = place(v.details or "", file) or { path = file or what, row = 1 }
      local message = v.message == "" and "Failed" or v.message
      problems[#problems + 1] = { path = where.path, row = where.row, message = v.name .. ": " .. message }
      report[#report + 1] = "✗  " .. v.name
      for part in (message .. "\n" .. (v.details or "")):gmatch("[^\n]+") do report[#report + 1] = "     " .. part end
    elseif not kind and trim(line) ~= "" and not line:match("^%s*{\"tool\"") then
      other[#other + 1] = line
    end
  end
  if #report > 0 then report[#report + 1] = "" end
  for _, line in ipairs(other) do report[#report + 1] = line end
  if trim(result.err) ~= "" then report[#report + 1] = result.err end
  ven.problems("tests", problems)

  if #problems > 0 then
    ven.panel("Tests", report, "keep")
    ven.say(#problems .. " of " .. count(total, "test") .. " failed. ]d goes there, Space o shows more", "bad")
  elseif total == 0 or result.code ~= 0 then
    -- It did not get as far as running tests, or something outside of one went wrong.
    ven.panel("Tests", #report > 0 and report or { "There was no output" })
    ven.say(total == 0 and "No tests ran" or "The tests passed, but the run ended with an error", "bad")
  else
    ven.panel("Tests", report, "keep")
    ven.say(count(total, "test") .. " passed" .. (skipped > 0 and ", " .. skipped .. " skipped" or ""), "good")
  end
end

local function run(what, args)
  local program = runner()
  if not program then return ven.say("There is no vendor/bin/phpunit or vendor/bin/pest here. composer install brings it", "bad") end
  last = { what = what, args = args }
  local command = { program, "--teamcity" }
  for _, a in ipairs(args) do command[#command + 1] = a end
  ven.say("Running " .. what .. "…")
  ven.run(command, function(result) show(what, result) end)
end

-- The name of the test around `row`, and whether it is one of Pest's.
local function test_at(file, row)
  -- On a comment or an attribute, the test is the one below it.
  while (file:line(row) or ""):match("^%s*[#/*]") do row = row + 1 end
  for r = row, 1, -1 do
    local line = file:line(r) or ""
    local word, quote, name = line:match("^%s*([%w_]+)%s*%(%s*(['\"])(.-)%2")
    if word == "test" or word == "it" then return (word == "it" and "it " or "") .. name, true end
    name = line:match("function%s+([%w_]+)%s*%(")
    if name then
      if starts(name, "test") then return name end
      -- #[Test] and @test make a test of any name.
      for above = r - 1, math.max(r - 12, 1), -1 do
        local note = file:line(above) or ""
        if not note:match("^%s*[#/*]") then break end
        if note:match("#%[.*%f[%w]Test%f[%W]") or note:match("@test%f[%W]") then return name end
      end
    end
  end
end

function php.test_here(file)
  local name, pest = test_at(file, file:cursor().row)
  if not name then return ven.say("The cursor is in no test. Space a T runs the whole file") end
  local filter = pest and name:gsub("%p", "\\%0") or "/::" .. name .. "( |$)/"
  run(name, { "--filter", filter, file.path })
end

function php.test_file(file)
  if not is_test(file.path) then return ven.say("This is no test file. Space a j jumps to the tests of this class") end
  run(file.path, { file.path })
end

function php.test_all() run("all tests", {}) end

function php.test_again()
  if not last then return ven.say("No test has run yet") end
  run(last.what, last.args)
end

-- Namespaces -----------------------------------------------------------------

-- The psr-4 entries of composer.json as { prefix, folder }, the longest prefix first.
local function folders()
  local composer = ven.json(ven.read("composer.json") or "") or {}
  local out = {}
  for _, part in ipairs({ "autoload", "autoload-dev" }) do
    for prefix, dirs in pairs((composer[part] or {})["psr-4"] or {}) do
      if type(dirs) ~= "table" then dirs = { dirs } end
      for _, dir in ipairs(dirs) do
        if dir ~= "" and dir:sub(-1) ~= "/" then dir = dir .. "/" end
        out[#out + 1] = { prefix = prefix, dir = dir }
      end
    end
  end
  table.sort(out, function(a, b)
    if #a.prefix ~= #b.prefix then return #a.prefix > #b.prefix end
    return a.prefix < b.prefix
  end)
  return out
end

-- App\Models\User for app/Models/User.php, or nothing outside of the psr-4 folders.
local function class_of(path)
  local best
  for _, f in ipairs(folders()) do
    if starts(path, f.dir) and (not best or #f.dir > #best.dir) then best = f end
  end
  if best then return best.prefix .. path:sub(#best.dir + 1):gsub("%.php$", ""):gsub("/", "\\") end
end

local function path_of(class)
  for _, f in ipairs(folders()) do
    if starts(class, f.prefix) then return f.dir .. class:sub(#f.prefix + 1):gsub("\\", "/") .. ".php" end
  end
end

-- The lines of a new file with one class, and the row to write in.
local function skeleton(class, kind)
  local space, name = class:match("^(.*)\\([^\\]+)$")
  name = name or class
  local out = { "<?php", "" }
  if ven.setting("strict_types") then
    out[#out + 1] = "declare(strict_types=1);"
    out[#out + 1] = ""
  end
  if space then
    out[#out + 1] = "namespace " .. space .. ";"
    out[#out + 1] = ""
  end
  local extends = ""
  if name:match(".Test$") and kind == "class" then
    -- Laravel's own test case where there is one.
    local own = ven.exists("tests/TestCase.php") and class_of("tests/TestCase.php")
    if own and not starts(class, "Tests\\Unit\\") then
      if own ~= (space or "") .. "\\TestCase" then out[#out + 1] = "use " .. own .. ";" end
    else
      out[#out + 1] = "use PHPUnit\\Framework\\TestCase;"
    end
    if out[#out] ~= "" then out[#out + 1] = "" end
    extends = " extends TestCase"
  end
  out[#out + 1] = kind .. " " .. name .. extends
  out[#out + 1] = "{"
  out[#out + 1] = "    "
  out[#out + 1] = "}"
  return out, #out - 1
end

function php.new_class(file)
  local class = file.path ~= "" and class_of(file.path)
  local space = class and class:match("^(.*\\)")
  if not space then space = (folders()[1] or { prefix = "" }).prefix end
  ven.ask("New class (interface, enum or trait can follow the name):", function(answer)
    local name, kind = trim(answer):match("^(%S+)%s+(%l+)$")
    if not name then name, kind = trim(answer), "class" end
    if kind ~= "class" and kind ~= "interface" and kind ~= "enum" and kind ~= "trait" then return ven.say("There is no kind called " .. kind, "bad") end
    name = name:gsub("/", "\\"):gsub("^\\", "")
    if kind == "class" and name:match("Interface$") then kind = "interface" end
    if not name:match("^[%w_\\]+$") or name:match("\\$") then return ven.say("“" .. answer .. "” is no name for a class", "bad") end
    local path = path_of(name)
    if not path then return ven.say("composer.json has no psr-4 folder for " .. name, "bad") end
    if ven.exists(path) then
      ven.open(path)
      return ven.say(path .. " is there already")
    end
    local lines, row = skeleton(name, kind)
    ven.create(path, table.concat(lines, "\n") .. "\n")
    ven.open(path, row, 5)
  end, space)
end

-- A new file starts with its namespace and an empty class.
function php.created(file)
  if file:text():match("%S") or not ven.setting("fill_new_files") then return end
  local class = class_of(file.path)
  -- Pest's tests have no class.
  if class and class:match("Test$") and ven.exists("vendor/bin/pest") then class = nil end
  local lines, row = { "<?php", "", "" }, 3
  if class and class:match("\\%u[%w_]*$") then lines, row = skeleton(class, class:match("Interface$") and "interface" or "class") end
  file:edit({ row = 1, end_row = file:rows(), lines = lines })
  ven.open(file.path, row, 5)
end

-- How many folders at the end two paths have in common.
local function alike(a, b)
  local parts, n = {}, 0
  for p in b:gmatch("[^/]+") do parts[p] = true end
  for p in a:gmatch("[^/]+") do if parts[p] then n = n + 1 end end
  return n
end

function php.class_and_test(file)
  local name = file.path:match("([^/]+)%.php$")
  if not name then return end
  local wanted = name:match("^(.+)Test$")
  local dir = file.path:match("^(.*)/") or ""
  local found = {}
  for _, path in ipairs(ven.find("**/" .. (wanted or name .. "Test") .. ".php")) do
    if wanted or is_test(path) then found[#found + 1] = path end
  end
  table.sort(found, function(a, b)
    local x, y = alike(a, dir), alike(b, dir)
    if x ~= y then return x > y end
    return a < b
  end)
  if #found == 1 then return ven.open(found[1]) end
  if #found > 1 then return ven.pick(wanted and "Class" or "Test", found, function(path) ven.open(path) end) end
  if wanted then return ven.say("There is no class called " .. wanted, "bad") end

  -- app/Services/Mailer.php gets tests/Unit/Services/MailerTest.php.
  local base = ""
  for _, f in ipairs(folders()) do if starts(file.path, f.dir) and #f.dir > #base then base = f.dir end end
  local rest = file.path:sub(#base + 1):gsub("%.php$", "Test.php")
  local places = ven.exists("tests/Unit") and { "tests/Unit/" .. rest, "tests/Feature/" .. rest } or { "tests/" .. rest }
  ven.pick("There is no test yet. Create it?", places, function(path)
    if runner() == "vendor/bin/pest" then
      ven.create(path, "<?php\n\nit('', function () {\n    \n});\n")
      return ven.open(path, 3, 5)
    end
    local lines, row = skeleton(class_of(path) or name .. "Test", "class")
    ven.create(path, table.concat(lines, "\n") .. "\n")
    ven.open(path, row, 5)
  end)
end

-- Artisan and Composer ---------------------------------------------------------

-- Splits what you type like a shell does: at spaces, except in quotes.
local function words(s)
  local out, at = {}, 1
  while true do
    at = s:find("%S", at)
    if not at then return out end
    local word = ""
    while at <= #s and not s:sub(at, at):match("%s") do
      local c = s:sub(at, at)
      local stop = (c == "'" or c == '"') and s:find(c, at + 1, true)
      if stop then
        word, at = word .. s:sub(at + 1, stop - 1), stop + 1
      else
        word, at = word .. c, at + 1
      end
    end
    out[#out + 1] = word
  end
end

local function pick_command(title, base, hidden)
  local list = {}
  for i, w in ipairs(base) do list[i] = w end
  list[#list + 1] = "list"
  list[#list + 1] = "--format=json"
  ven.run(list, function(result)
    local all = ven.json(result.out:match("{.*") or "")
    if result.code ~= 0 or not all then return ven.panel(title .. " did not answer", result.out .. result.err) end
    local items = {}
    for _, c in ipairs(all.commands or {}) do
      if not c.hidden and not hidden[c.name] then items[#items + 1] = { title = c.name, note = c.description, usage = (c.usage or {})[1] } end
    end
    ven.pick(title, items, function(item)
      ven.ask(title:lower(), function(line)
        local command = { output = "show" }
        for i, w in ipairs(base) do command[i] = w end
        for _, w in ipairs(words(line)) do command[#command + 1] = w end
        -- Nobody could answer its questions in the panel.
        if not line:find("--no-interaction", 1, true) then command[#command + 1] = "--no-interaction" end
        ven.run(command, function(done)
          -- What `make:` commands made.
          local made, more
          for path in done.out:gmatch("%[([%w_/%.%-]+%.php)%] created") do made, more = made or path, made end
          if made and ven.exists(made) then
            ven.open(made)
            ven.say(made .. " created" .. (more and ", and others. Space o lists them" or ""), "good")
          else
            ven.say(done.code == 0 and line .. " is done" or line .. " failed", done.code == 0 and "good" or "bad")
          end
        end)
      end, item.title .. " ")
    end)
  end)
end

function php.artisan()
  if not ven.exists("artisan") then return ven.say("There is no artisan in this project") end
  -- These need a terminal of their own.
  pick_command("Artisan", { "php", "artisan" }, { tinker = true, db = true, pail = true, _complete = true })
end

function php.composer()
  if not ven.exists("composer.json") then return ven.say("There is no composer.json in this project") end
  pick_command("Composer", { "composer" }, { _complete = true, init = true })
end

return php
