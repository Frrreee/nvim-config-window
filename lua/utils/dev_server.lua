--- lua/utils/dev_server.lua
--- Automatic development server dispatcher.
--- One server per project root. No keybindings — driven by BufEnter autocmds in
--- lua/plugins/live-server.lua.
---
--- Supported project kinds:
---   "php"    → php -S 127.0.0.1:<port> -t <docroot>
---   "static" → live-server.nvim (port 5500)
---   "vite"   → npm run dev (or yarn/pnpm equivalent)
---   "none"   → no server started
---
--- Global flags:
---   vim.g.dev_server_auto  (bool, default true) — master on/off switch
---   vim.g.dev_server_debug (bool, default false) — verbose notifications

local platform = require("utils.platform")

local M = {}

--- Table of running servers.
--- Key: project root (absolute, no trailing slash)
--- Value: { kind, port, handle (uv process for php/vite), pid }
M._servers = {}

-- ─── Helpers ─────────────────────────────────────────────────────────────────

local function dbg(msg)
    if vim.g.dev_server_debug then
        vim.notify("[dev_server] " .. msg, vim.log.levels.DEBUG, { title = "DevServer" })
    end
end

local function info(msg)
    vim.notify(msg, vim.log.levels.INFO, { title = "DevServer" })
end

local function warn(msg)
    vim.notify(msg, vim.log.levels.WARN, { title = "DevServer" })
end

--- Walk *up* from `start_dir` until `predicate(dir)` returns truthy or root.
--- Returns the matching directory or nil.
local function walk_up(start_dir, predicate)
    local dir = vim.fs.normalize(start_dir)
    while true do
        if predicate(dir) then
            return dir
        end
        local parent = vim.fs.dirname(dir)
        if parent == dir then
            return nil
        end
        dir = parent
    end
end

--- Return true when `path` is a readable file.
local function is_file(path)
    return vim.fn.filereadable(path) == 1
end

--- Return true when `path` is an existing directory.
local function is_dir(path)
    return vim.fn.isdirectory(path) == 1
end

--- Try to connect to 127.0.0.1:port; if connection is refused the port is free.
--- Uses a synchronous-style approach via uv with a short timeout.
local function port_free(port)
    local busy = false
    local done = false
    local handle = vim.uv.new_tcp()
    if not handle then return true end -- assume free on failure

    handle:connect("127.0.0.1", port, function(err)
        if not err then
            busy = true -- connection succeeded → something is listening
        end
        handle:close()
        done = true
    end)

    -- Spin the event loop briefly to get the connect callback
    local deadline = vim.uv.now() + 300
    while not done and vim.uv.now() < deadline do
        vim.uv.run("nowait")
    end
    if not done then
        -- timed out → treat as free (nothing responded)
        pcall(function() handle:close() end)
    end

    return not busy
end

--- Return the first free port starting from `start`.
local function find_free_port(start)
    local port = start
    for _ = 1, 20 do
        if port_free(port) then
            return port
        end
        port = port + 1
    end
    return nil
end

--- Check whether a server is already tracked for `root` or any ancestor.
local function already_running(root)
    local nroot = vim.fs.normalize(root)
    -- exact match
    if M._servers[nroot] then
        return M._servers[nroot]
    end
    local cmp_root = platform.is_win and nroot:lower() or nroot
    -- ancestor match (e.g. opened a sub-file of the same project)
    for tracked_root, entry in pairs(M._servers) do
        local ntracked = vim.fs.normalize(tracked_root)
        local cmp_tracked = platform.is_win and ntracked:lower() or ntracked
        if cmp_root == cmp_tracked then
            return entry
        end
        local prefix = vim.endswith(cmp_tracked, "/") and cmp_tracked or (cmp_tracked .. "/")
        if vim.startswith(cmp_root, prefix) then
            return entry
        end
    end
    return nil
end

-- ─── Project detection ────────────────────────────────────────────────────────

--- PHP project markers (searched upward from buffer dir).
local PHP_MARKERS = { "composer.json", "index.php", "artisan", "wp-config.php" }

--- Frontend / Vite markers.
local VITE_MARKERS = { "vite.config.js", "vite.config.ts", "vite.config.mjs", "vite.config.cjs" }

--- Detect what kind of project the buffer belongs to.
--- Returns a table or nil.
---   { kind, root, docroot, port }
function M.detect(bufnr)
    bufnr = bufnr or vim.api.nvim_get_current_buf()
    local bufpath = vim.api.nvim_buf_get_name(bufnr)
    if bufpath == "" then
        return nil
    end
    local buf_dir = vim.fs.normalize(vim.fn.fnamemodify(bufpath, ":p:h"))

    -- ── PHP detection ────────────────────────────────────────────────────────
    local php_root = walk_up(buf_dir, function(dir)
        for _, marker in ipairs(PHP_MARKERS) do
            if is_file(vim.fs.joinpath(dir, marker)) then
                return true
            end
        end
        return false
    end)

    if php_root then
        -- Also treat the buffer's own dir as PHP if the file is .php
        local ext = vim.fn.fnamemodify(bufpath, ":e")
        if ext ~= "php" and not php_root then
            -- non-php file in a php project → still serve through php
        end

        local docroot = php_root
        local public_dir = vim.fs.joinpath(php_root, "public")
        -- Laravel / Symfony style: prefer public/ if it has index.php
        if is_file(vim.fs.joinpath(public_dir, "index.php")) and is_dir(public_dir) then
            docroot = public_dir
        end

        local port = find_free_port(8000)
        if not port then
            warn("No free port found starting at 8000")
            return nil
        end
        return { kind = "php", root = php_root, docroot = docroot, port = port }
    end

    -- ── Mixed: HTML dir that also contains PHP files ─────────────────────────
    -- (e.g. opened style.css in a folder that has index.php)
    local php_in_dir = #vim.fn.glob(vim.fs.joinpath(buf_dir, "*.php"), false, true) > 0
    if php_in_dir then
        local docroot = buf_dir
        local port = find_free_port(8000)
        if not port then
            warn("No free port found starting at 8000")
            return nil
        end
        return { kind = "php", root = buf_dir, docroot = docroot, port = port }
    end

    -- ── Vite / frontend detection ────────────────────────────────────────────
    local vite_root = walk_up(buf_dir, function(dir)
        for _, marker in ipairs(VITE_MARKERS) do
            if is_file(vim.fs.joinpath(dir, marker)) then
                return true
            end
        end
        -- package.json with a "dev" script that includes vite/react/vue
        local pkg = vim.fs.joinpath(dir, "package.json")
        if is_file(pkg) then
            local ok, data = pcall(vim.fn.json_decode, table.concat(vim.fn.readfile(pkg), "\n"))
            if ok and type(data) == "table" and type(data.scripts) == "table" then
                local dev = data.scripts.dev or ""
                if dev:find("vite") or dev:find("react") or dev:find("vue") then
                    return true
                end
            end
        end
        return false
    end)

    if vite_root then
        return { kind = "vite", root = vite_root, docroot = vite_root, port = nil }
    end

    -- ── Static HTML ──────────────────────────────────────────────────────────
    local static_root = walk_up(buf_dir, function(dir)
        return is_file(vim.fs.joinpath(dir, "index.html"))
    end)

    if static_root then
        return { kind = "static", root = static_root, docroot = static_root, port = 5500 }
    end

    -- No recognised project
    return nil
end

-- ─── Server start helpers ─────────────────────────────────────────────────────

--- Start `php -S 127.0.0.1:<port> -t <docroot>` and track the handle.
local function start_php(root, docroot, port)
    local argv = platform.resolve_cmd("php", { "-S", "127.0.0.1:" .. port, "-t", docroot })
    local cmd = argv[1]
    local args = vim.list_slice(argv, 2)
    local handle, pid
    handle, pid = vim.uv.spawn(cmd, {
        args = args,
        cwd = root,
        stdio = { nil, nil, nil },
        detached = false,
    }, function(code, signal)
        dbg(string.format("php -S exited: code=%d signal=%d root=%s", code, signal, root))
        M._servers[root] = nil
    end)

    if not handle then
        warn("Failed to spawn php -S")
        return false
    end

    M._servers[root] = { kind = "php", port = port, handle = handle, pid = pid, docroot = docroot }
    info(string.format("PHP server started → http://127.0.0.1:%d  (%s)", port, docroot))
    return true
end

--- Detect the package manager from project root.
local function pkg_manager(root)
    if is_file(vim.fs.joinpath(root, "pnpm-lock.yaml")) then return "pnpm" end
    if is_file(vim.fs.joinpath(root, "yarn.lock")) then return "yarn" end
    return "npm"
end

--- Start `npm run dev` (or pnpm/yarn) and track the handle.
local function start_vite(root)
    local pm = pkg_manager(root)
    local raw_args = pm == "npm" and { "run", "dev" } or { "dev" }
    local argv = platform.resolve_cmd(pm, raw_args)
    local cmd = argv[1]
    local args = vim.list_slice(argv, 2)

    local handle, pid
    handle, pid = vim.uv.spawn(cmd, {
        args = args,
        cwd = root,
        stdio = { nil, nil, nil },
        detached = false,
    }, function(code, signal)
        dbg(string.format("%s dev exited: code=%d signal=%d root=%s", pm, code, signal, root))
        M._servers[root] = nil
    end)

    if not handle then
        warn("Failed to spawn " .. pm .. " run dev")
        return false
    end

    M._servers[root] = { kind = "vite", port = nil, handle = handle, pid = pid }
    info(string.format("Vite dev server started via %s run dev  (%s)", pm, root))
    return true
end

--- Start live-server.nvim for a static HTML project.
local function start_static(root)
    local ok, ls = pcall(require, "live-server")
    if not ok then
        warn("live-server.nvim not loaded yet; skipping static server")
        return false
    end
    ls.start(root)
    -- live-server tracks its own state; record it here too so we can skip duplicates
    -- without calling ls.start() again (it already deduplicates, but we avoid even that call).
    M._servers[root] = { kind = "static", port = 5500, handle = nil }
    -- No info() here — live-server.nvim fires its own notification
    return true
end

-- ─── Public API ───────────────────────────────────────────────────────────────

--- Start the appropriate server for the buffer's project, if not already running.
function M.start(bufnr)
    if vim.g.dev_server_auto == false then
        dbg("auto-dispatch disabled (vim.g.dev_server_auto == false)")
        return
    end

    bufnr = bufnr or vim.api.nvim_get_current_buf()
    local info_tbl = M.detect(bufnr)
    if not info_tbl or info_tbl.kind == "none" then
        dbg("no recognised project for buf " .. bufnr)
        return
    end

    local root = info_tbl.root

    -- Check if another server is already running for this project
    local running = already_running(root)
    if running then
        dbg(string.format("server already running for %s (kind=%s port=%s)", root, running.kind, tostring(running.port)))
        return
    end

    local kind = info_tbl.kind
    dbg(string.format("starting %s server for %s", kind, root))

    if kind == "php" then
        -- Re-check port: find_free_port was called at detect time; re-check in case
        -- something claimed that port between detect() and now.
        local port = find_free_port(info_tbl.port)
        if not port then
            warn("No free port found for PHP server")
            return
        end
        start_php(root, info_tbl.docroot, port)

    elseif kind == "static" then
        start_static(root)

    elseif kind == "vite" then
        start_vite(root)
    end
end

--- Stop and clean up the server for `root`.
function M.stop(root)
    root = vim.fs.normalize(root)
    local entry = M._servers[root]
    if not entry then
        warn("No server tracked for " .. root)
        return
    end

    if entry.kind == "php" or entry.kind == "vite" then
        if entry.pid or (entry.handle and not entry.handle:is_closing()) then
            platform.kill_tree(entry.handle, entry.pid)
        end
    elseif entry.kind == "static" then
        local ok, ls = pcall(require, "live-server")
        if ok then
            ls.stop(root)
        end
    end

    M._servers[root] = nil
    info("Dev server stopped: " .. root)
end

--- Stop all tracked servers (called on VimLeavePre).
function M.stop_all()
    for root, _ in pairs(M._servers) do
        M.stop(root)
    end
end

--- Return a summary of running servers (useful for statusline or debugging).
function M.status()
    local lines = {}
    for root, entry in pairs(M._servers) do
        local port_str = entry.port and (":" .. entry.port) or "(port managed by tool)"
        table.insert(lines, string.format("[%s] %s%s", entry.kind, root, port_str))
    end
    if #lines == 0 then
        return "No dev servers running"
    end
    return table.concat(lines, "\n")
end

-- ─── Lifecycle autocmd ────────────────────────────────────────────────────────

vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("DevServerCleanup", { clear = true }),
    callback = function()
        M.stop_all()
    end,
    desc = "DevServer: clean up all spawned servers on exit",
})

return M
