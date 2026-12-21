local M = {}

M.is_win = vim.fn.has("win32") == 1 or vim.fn.has("win64") == 1
M.is_mac = vim.fn.has("mac") == 1
M.is_linux = vim.fn.has("linux") == 1
M.path_sep = M.is_win and ";" or ":"

---Return the current user's home directory, normalized with forward slashes.
---@return string
function M.home()
    local home = M.is_win and (vim.env.USERPROFILE or vim.fn.expand("~")) or (vim.env.HOME or vim.fn.expand("~"))
    return vim.fs.normalize(home)
end

---Return the OS temporary directory, normalized with forward slashes.
---@return string
function M.temp_dir()
    return vim.fs.normalize(vim.fn.fnamemodify(vim.fn.tempname(), ":h"))
end

---Check whether `path` resides inside a known temporary directory.
---@param path any
---@return boolean
function M.is_temp_path(path)
    if type(path) ~= "string" or path == "" then
        return false
    end

    local norm = vim.fs.normalize(path)
    if M.is_win then
        norm = norm:lower()
    end

    local prefixes = { M.temp_dir(), vim.env.TEMP, vim.env.TMP, "/tmp" }
    for _, raw_prefix in ipairs(prefixes) do
        if type(raw_prefix) == "string" and raw_prefix ~= "" then
            local prefix = vim.fs.normalize(raw_prefix)
            if M.is_win then
                prefix = prefix:lower()
            end
            if #prefix > 1 and prefix:sub(-1) == "/" then
                prefix = prefix:sub(1, -2)
            end
            if norm == prefix or norm:sub(1, #prefix + 1) == prefix .. "/" then
                return true
            end
        end
    end

    return false
end

---Return true when the hosting terminal supports the Kitty graphics protocol.
---@return boolean
function M.has_kitty_graphics()
    return vim.env.KITTY_PID ~= nil or vim.env.GHOSTTY_RESOURCES_DIR ~= nil or vim.env.WEZTERM_PANE ~= nil
end

---Classify the configured Neovim shell.
---@return "pwsh"|"powershell"|"cmd"|"posix"
function M.shell_kind()
    local raw = (vim.o.shell or ""):gsub('^"(.*)"$', "%1")
    local sh = vim.fn.fnamemodify(raw, ":t"):lower():gsub("%.exe$", "")
    if sh == "pwsh" then
        return "pwsh"
    elseif sh == "powershell" then
        return "powershell"
    elseif sh == "cmd" then
        return "cmd"
    end
    return "posix"
end

---Quote a single argument for the target shell kind.
---@param str any
---@param kind? "pwsh"|"powershell"|"cmd"|"posix"
---@return string
function M.quote(str, kind)
    local s = tostring(str or "")
    local k = kind or M.shell_kind()
    if k == "pwsh" or k == "powershell" then
        return "'" .. s:gsub("'", "''") .. "'"
    elseif k == "cmd" then
        return '"' .. s:gsub('"', '""') .. '"'
    end
    return "'" .. s:gsub("'", [['\'']]) .. "'"
end

---@param cmds string|string[]
---@return string[]
local function filter_cmds(cmds)
    local filtered = {}
    if type(cmds) == "string" then
        if cmds ~= "" then
            filtered[1] = cmds
        end
    elseif type(cmds) == "table" then
        for _, cmd in ipairs(cmds) do
            if type(cmd) == "string" and cmd ~= "" then
                filtered[#filtered + 1] = cmd
            end
        end
    end
    return filtered
end

---Chain commands sequentially so subsequent commands run only on success.
---@param cmds string|string[]
---@param kind? "pwsh"|"powershell"|"cmd"|"posix"
---@return string
function M.shell_chain(cmds, kind)
    local k = kind or M.shell_kind()
    local filtered = filter_cmds(cmds)
    if #filtered == 0 then
        return ""
    end
    if #filtered == 1 then
        return filtered[1]
    end

    if k == "powershell" then
        local acc = filtered[#filtered]
        for i = #filtered - 1, 1, -1 do
            acc = filtered[i] .. "; if ($?) { " .. acc .. " }"
        end
        return acc
    end

    return table.concat(filtered, " && ")
end

---Build a shell command string that changes into `dir` and executes `cmds`.
---@param dir string
---@param cmds string|string[]
---@param kind? "pwsh"|"powershell"|"cmd"|"posix"
---@return string
function M.shell_cd_run(dir, cmds, kind)
    local k = kind or M.shell_kind()
    local list = filter_cmds(cmds)
    if type(dir) ~= "string" or dir == "" then
        return M.shell_chain(list, k)
    end

    local qdir = M.quote(dir, k)
    local cd_cmd
    if k == "cmd" then
        cd_cmd = "cd /d " .. qdir
    elseif k == "pwsh" or k == "powershell" then
        cd_cmd = "Set-Location -LiteralPath " .. qdir
    else
        cd_cmd = "cd " .. qdir
    end

    table.insert(list, 1, cd_cmd)
    return M.shell_chain(list, k)
end

---Return the resolved executable path from PATH, or nil if not found.
---@param bin string
---@return string|nil
function M.exe_path(bin)
    if type(bin) ~= "string" or bin == "" then
        return nil
    end
    local resolved = vim.fn.exepath(bin)
    if resolved == nil or resolved == "" then
        return nil
    end
    return resolved
end

---Build an argv table for spawning `bin`, wrapping `.cmd`/`.bat` shims via `cmd.exe` on Windows.
---@param bin string
---@param args? string[]
---@return string[]
function M.resolve_cmd(bin, args)
    local resolved = M.exe_path(bin) or bin
    local argv
    if M.is_win and type(resolved) == "string" then
        local lower = resolved:lower()
        if lower:sub(-4) == ".cmd" or lower:sub(-4) == ".bat" then
            argv = { "cmd.exe", "/d", "/s", "/c", "call", resolved }
        else
            argv = { resolved }
        end
    else
        argv = { resolved }
    end

    if type(args) == "table" then
        for _, arg in ipairs(args) do
            argv[#argv + 1] = arg
        end
    end

    return argv
end

---Locate an active or project-local Python interpreter inside `VIRTUAL_ENV`, `.venv`, or `venv`.
---@param start_dir? string
---@return string|nil
function M.venv_python(start_dir)
    local rel_dir = M.is_win and "Scripts" or "bin"
    local rel_exe = M.is_win and "python.exe" or "python"

    local active = vim.env.VIRTUAL_ENV
    if type(active) == "string" and active ~= "" then
        local candidate = vim.fs.joinpath(active, rel_dir, rel_exe)
        if vim.fn.executable(candidate) == 1 then
            return vim.fs.normalize(candidate)
        end
    end

    local search_from = start_dir or vim.fn.getcwd()
    local found = vim.fs.find({ ".venv", "venv" }, {
        path = search_from,
        upward = true,
        type = "directory",
    })
    for _, venv_dir in ipairs(found) do
        local candidate = vim.fs.joinpath(venv_dir, rel_dir, rel_exe)
        if vim.fn.executable(candidate) == 1 then
            return vim.fs.normalize(candidate)
        end
    end

    return nil
end

---Locate a system Python executable in PATH.
---@return string|nil
function M.system_python()
    local candidates = M.is_win and { "python", "py", "python3" } or { "python3", "python" }
    for _, bin in ipairs(candidates) do
        if vim.fn.executable(bin) == 1 then
            local path = M.exe_path(bin)
            if path then
                return path
            end
        end
    end
    return nil
end

---Terminate a spawned process tree cleanly across Windows and Unix.
---@param handle any
---@param pid? integer
---@return nil
function M.kill_tree(handle, pid)
    if M.is_win and pid then
        pcall(vim.system, { "taskkill", "/PID", tostring(pid), "/T", "/F" })
        return
    end
    pcall(function()
        if handle then
            handle:kill(15)
        end
    end)
end

---Locate a MariaDB or MySQL client binary in PATH or common local install locations.
---@return string|nil
function M.mysql_bin()
    for _, bin in ipairs({ "mariadb", "mysql" }) do
        local path = M.exe_path(bin)
        if path then
            return path
        end
    end

    local fallbacks = M.is_win
            and {
                "C:/xampp/mysql/bin/mysql.exe",
                "C:/xampp/mysql/bin/mariadb.exe",
            }
        or {
            "/opt/lampp/bin/mysql",
            "/opt/lampp/bin/mariadb",
        }

    for _, path in ipairs(fallbacks) do
        if vim.fn.executable(path) == 1 or vim.fn.filereadable(path) == 1 then
            return path
        end
    end

    return nil
end

return M
