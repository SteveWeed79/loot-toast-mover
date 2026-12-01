-- Checks on the GitHub workflows, and on the guard that keeps releases on the default branch.
--
--   lua5.1 tests/check_workflows.lua
--
-- Exits non-zero on failure. See tests/README.md.

local here = (arg and arg[0] or "tests/check_workflows.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here .. "/.."
local WORKFLOWS = { "ci.yml", "release.yml", "translations.yml", "blizzard-source.yml" }
local GUARD = "tools/require_default_branch.sh"
local UPLOAD = "tools/upload_translations.sh"

local failures, checks = 0, 0

local function check(cond, what)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        print("FAIL  " .. what)
    end
    return cond
end

local function readLines(path)
    local lines = {}
    local fh = io.open(path)
    if not fh then return nil end
    for line in fh:lines() do table.insert(lines, (line:gsub("\r$", ""))) end
    fh:close()
    return lines
end

--- Every shell script a workflow runs, as { line = n, text = "..." } per script line. A
--- `run:` value is either inline or a block scalar (`|`, `>`, with any chomping indicator),
--- whose lines are those indented deeper than the key.
local function runScripts(lines)
    local found = {}
    local i = 1
    while i <= #lines do
        local indent, value = lines[i]:match("^(%s*%-?%s*)run:%s*(.-)%s*$")
        if indent then
            if value:match("^[|>][+-]?%d?$") then
                local keyColumn = #indent
                i = i + 1
                while i <= #lines do
                    local line = lines[i]
                    local lead = #line:match("^%s*")
                    if line:match("%S") and lead <= keyColumn then break end
                    table.insert(found, { line = i, text = line })
                    i = i + 1
                end
            else
                table.insert(found, { line = i, text = value })
                i = i + 1
            end
        else
            i = i + 1
        end
    end
    return found
end

--- The first script line that mentions `needle`, or nil. Comments do not count.
local function firstRun(scripts, needle)
    for _, script in ipairs(scripts) do
        if script.text:find(needle, 1, true) and not script.text:match("^%s*#") then
            return script.line
        end
    end
end

------------------------------------------------------------------------------------------
-- An expression pasted into a script becomes shell code before the shell sees it, so a
-- release note with a backtick ran as a command. Values reach scripts through env: instead.
for _, name in ipairs(WORKFLOWS) do
    local path = ".github/workflows/" .. name
    local lines = readLines(root .. "/" .. path)
    if check(lines ~= nil, path .. " exists") then
        local scripts = runScripts(lines)
        check(#scripts > 0, path .. ": its run scripts were found")
        for _, script in ipairs(scripts) do
            check(not script.text:find("${{", 1, true),
                  ("%s:%d: a run script interpolates ${{ }}; pass the value through env: instead")
                      :format(path, script.line))
        end

        -- Sending the English deletes every phrase it does not send from CurseForge, so the
        -- default-branch guard has to run before any upload.
        local upload = firstRun(scripts, UPLOAD)
        if upload then
            local guard = firstRun(scripts, GUARD)
            check(guard ~= nil and guard < upload,
                  path .. ": " .. GUARD .. " runs before " .. UPLOAD)
        end
    end
end

------------------------------------------------------------------------------------------
-- The guard itself, against a real repository: an upstream with the default branch and a
-- feature branch, and a clone standing in for the workflow's checkout.
local function sh(cmd)
    local result = os.execute(cmd)
    return result == 0 or result == true
end

local function quote(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end

local pipe = io.popen("mktemp -d 2>/dev/null")
local tmp = pipe and pipe:read("*l")
if pipe then pipe:close() end

if not check(tmp and tmp ~= "" and sh("command -v git >/dev/null && command -v bash >/dev/null"),
             "git, bash and a temporary directory are available to test " .. GUARD) then
    tmp = nil
end

if tmp then
    -- Absolute, since each run below changes into the test checkout first.
    local abs = io.popen("cd " .. quote(root) .. " && pwd")
    local guard = quote((abs and abs:read("*l") or root) .. "/" .. GUARD)
    if abs then abs:close() end
    local git = "git -c user.name=test -c user.email=test@example.invalid -c init.defaultBranch=main"
    local setup = table.concat({
        "set -e",
        "cd " .. quote(tmp),
        git .. " init -q upstream",
        "cd upstream",
        git .. " commit -q --allow-empty -m main",
        git .. " checkout -q -b feature",
        git .. " commit -q --allow-empty -m feature",
        git .. " checkout -q main",
        "cd ..",
        git .. " clone -q upstream checkout",
    }, " && ")
    if check(sh(setup .. " >/dev/null 2>&1"), "a test repository can be set up") then
        --- Run the guard in the checkout, at `commit`, as a run for `ref`.
        local function guardPasses(ref, commit, defaultBranch)
            return sh(("cd %s && git checkout -q %s && DEFAULT_BRANCH=%s GITHUB_REF=%s bash %s"
                    .. " >/dev/null 2>&1")
                :format(quote(tmp .. "/checkout"), quote(commit), quote(defaultBranch or "main"),
                        quote(ref), guard))
        end
        check(guardPasses("refs/heads/main", "origin/main"), "a run on the default branch goes ahead")
        check(not guardPasses("refs/heads/feature", "origin/feature"), "a run on another branch is stopped")
        check(guardPasses("refs/tags/v1.0.0", "origin/main"),
              "a tag on a commit the default branch holds goes ahead")
        check(not guardPasses("refs/tags/v1.0.0", "origin/feature"),
              "a tag on a commit only another branch holds is stopped")
        check(not guardPasses("refs/pull/1/merge", "origin/main"), "any other kind of ref is stopped")
        check(not guardPasses("refs/heads/main", "origin/main", ""),
              "a missing default branch name is stopped")
    end
    sh("rm -rf " .. quote(tmp))
end

------------------------------------------------------------------------------------------
if failures > 0 then
    print(("%d of %d workflow checks failed"):format(failures, checks))
    os.exit(1)
end
print(("workflows ok (%d checks)"):format(checks))
