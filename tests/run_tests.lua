-- ============================================================================
-- Neovim Configuration Rigorous Test Suite
-- ============================================================================

-- Captured before the runner prints anything (print() also lands in :messages)
local startup_messages = vim.api.nvim_exec2("messages", { output = true }).output

local test_count = 0
local pass_count = 0
local fail_count = 0
local skip_count = 0
local failures = {}

-- Write straight to stdout: once noice starts it swallows print()
local function print(text)
    io.stdout:write((text or "") .. "\n")
end

local function color(code, text)
    return string.format("\27[%dm%s\27[0m", code, text)
end

local function describe(suite_name, fn)
    print(string.format("\n%s %s", color(36, "󰙨"), color(1, suite_name)))
    fn()
end

local function it(test_name, fn)
    test_count = test_count + 1
    local ok, err = pcall(fn)
    if ok then
        pass_count = pass_count + 1
        print(string.format("  %s %s", color(32, "✔"), test_name))
    else
        fail_count = fail_count + 1
        table.insert(failures, { name = test_name, err = err })
        print(string.format("  %s %s\n    %s", color(31, "✖"), test_name, color(31, tostring(err))))
    end
end

--- Report a test as skipped (missing external service, tool, ...)
local function skip(test_name, reason)
    test_count = test_count + 1
    skip_count = skip_count + 1
    print(string.format("  %s %s %s", color(33, "○"), test_name, color(90, "(skipped: " .. reason .. ")")))
end

local function assert_eq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", msg or "assertion failed", vim.inspect(expected), vim.inspect(actual)))
    end
end

local function assert_true(val, msg)
    if not val then
        error(msg or ("assertion failed: expected true, got " .. vim.inspect(val)))
    end
end

local function assert_false(val, msg)
    if val then
        error(msg or ("assertion failed: expected false, got " .. vim.inspect(val)))
    end
end

local function assert_not_nil(val, msg)
    if val == nil then
        error(msg or "assertion failed: expected not nil")
    end
end

local platform = require("utils.platform")

-- ============================================================================
-- 1. CORE & ENVIRONMENT TESTS
-- ============================================================================
describe("Core Options & Settings", function()
    it("should have sensible editor options set", function()
        assert_true(vim.o.termguicolors, "termguicolors should be enabled")
        assert_true(vim.o.number, "line numbers should be enabled")
        assert_true(vim.o.relativenumber, "relative numbers should be enabled")
        assert_eq(vim.o.tabstop, 4, "tabstop should be 4")
        assert_eq(vim.o.shiftwidth, 4, "shiftwidth should be 4")
        assert_true(vim.o.expandtab, "expandtab should be enabled")
    end)

    it("should have essential global variables initialized", function()
        assert_not_nil(vim.g.mapleader, "mapleader should be set")
        assert_not_nil(vim.g.maplocalleader, "maplocalleader should be set")
    end)
end)

describe("Cross-platform helpers (lua/utils/platform.lua)", function()
    it("home() and temp_dir() should return non-empty strings", function()
        local home = platform.home()
        local tmp = platform.temp_dir()
        assert_true(type(home) == "string" and #home > 0, "platform.home() should return a non-empty string")
        assert_true(type(tmp) == "string" and #tmp > 0, "platform.temp_dir() should return a non-empty string")
    end)

    it("is_temp_path() should recognize temp directories and respect boundaries", function()
        local tmp_file = vim.fs.joinpath(platform.temp_dir(), "nvim_test_sample.lua")
        assert_true(platform.is_temp_path(tmp_file), "file inside temp_dir should be temp")
        assert_true(platform.is_temp_path("/tmp/nvim_test_sample.lua"), "/tmp path should be temp")
        assert_false(platform.is_temp_path(""), "empty string should not be temp")
        assert_false(platform.is_temp_path(nil), "nil should not be temp")
        assert_false(platform.is_temp_path("/tmp_not_really/file.lua"), "boundary prefix should not match /tmp")
    end)

    it("shell_kind() should return a supported shell identifier", function()
        local kind = platform.shell_kind()
        local valid = { pwsh = true, powershell = true, cmd = true, posix = true }
        assert_true(valid[kind] == true, "unexpected shell_kind: " .. tostring(kind))
    end)

    it("quote() should quote strings safely per shell kind", function()
        assert_eq(platform.quote("a'b", "pwsh"), "'a''b'", "pwsh quoting")
        assert_eq(platform.quote("a'b", "powershell"), "'a''b'", "powershell quoting")
        assert_eq(platform.quote("a'b", "posix"), "'a'\\''b'", "posix quoting")
        local cmd_q = platform.quote('a "b"', "cmd")
        assert_true(type(cmd_q) == "string" and cmd_q:sub(1, 1) == '"' and cmd_q:sub(-1) == '"', "cmd quoting should wrap in double quotes")
    end)

    it("shell_cd_run() should build valid commands for each shell kind", function()
        local pwsh_cmd = platform.shell_cd_run("C:/proj", { "echo 1", "echo 2" }, "pwsh")
        assert_true(pwsh_cmd:find("Set%-Location") ~= nil, "pwsh should use Set-Location")
        assert_true(pwsh_cmd:find("&&") ~= nil, "pwsh should chain with &&")

        local ps5_cmd = platform.shell_cd_run("C:/proj", { "echo 1", "echo 2" }, "powershell")
        assert_true(ps5_cmd:find("Set%-Location") ~= nil, "powershell should use Set-Location")
        assert_true(ps5_cmd:find("if %(%$%?%)") ~= nil, "powershell 5.1 should guard chaining with if ($?)")

        local cmd_cmd = platform.shell_cd_run("C:/proj", { "echo 1", "echo 2" }, "cmd")
        assert_true(cmd_cmd:find("cd /d") ~= nil, "cmd should use cd /d")
        assert_true(cmd_cmd:find("&&") ~= nil, "cmd should chain with &&")

        local posix_cmd = platform.shell_cd_run("/tmp/proj", { "echo 1", "echo 2" }, "posix")
        assert_true(posix_cmd:find("^cd ") ~= nil, "posix should start with cd")
        assert_true(posix_cmd:find("&&") ~= nil, "posix should chain with &&")
    end)

    it("resolve_cmd() should return an argv list table", function()
        local argv = platform.resolve_cmd("git", { "--version" })
        assert_true(type(argv) == "table" and #argv >= 2, "resolve_cmd should return argv list")
        assert_true(type(argv[1]) == "string" and #argv[1] > 0, "argv[1] should be a non-empty command string")
        assert_eq(argv[#argv], "--version", "args should be preserved")
    end)
end)

-- ============================================================================
-- 2. AUTOCOMMANDS & WINDOW SAFETY TESTS
-- ============================================================================
describe("Autocommands & Buffer Safety", function()
    it("QuickDismissWindows should NOT hijack dbui or dadbod buffers", function()
        local dbui_buf = vim.api.nvim_create_buf(false, true)
        vim.bo[dbui_buf].filetype = "dbui"
        vim.bo[dbui_buf].buftype = "nofile"

        -- Trigger FileType event
        vim.api.nvim_exec_autocmds("FileType", { buffer = dbui_buf })

        -- Check that 'q' in this buffer was NOT mapped by QuickDismissWindows
        local q_map = vim.fn.maparg("q", "n", false, true)
        local desc = q_map.desc or ""
        assert_false(desc:find("Close window") ~= nil and q_map.buffer == 1, "QuickDismissWindows should not map 'q' on dbui buffers")

        vim.api.nvim_buf_delete(dbui_buf, { force = true })
    end)

    it("QuickDismissWindows should NOT hijack dbout buffers", function()
        local dbout_buf = vim.api.nvim_create_buf(false, true)
        vim.bo[dbout_buf].filetype = "dbout"
        vim.bo[dbout_buf].buftype = "nofile"

        vim.api.nvim_exec_autocmds("FileType", { buffer = dbout_buf })

        local q_map = vim.fn.maparg("q", "n", false, true)
        local desc = q_map.desc or ""
        assert_false(desc:find("Close window") ~= nil and q_map.buffer == 1, "QuickDismissWindows should not map 'q' on dbout buffers")

        vim.api.nvim_buf_delete(dbout_buf, { force = true })
    end)
end)

-- ============================================================================
-- 3. AUTO-SAVE CONFIGURATION TESTS
-- ============================================================================
describe("Auto-Save Configuration", function()
    it("auto-save setup should ignore dbui, dbout, and unmodifiable buffers", function()
        local ok, autosave_cnf = pcall(require, "auto-save.config")
        assert_true(ok, "auto-save.config should be loadable")

        local condition = autosave_cnf.opts.condition
        assert_not_nil(condition, "auto-save condition function should exist")

        -- Test 1: dbui buffer
        local dbui_buf = vim.api.nvim_create_buf(false, true)
        vim.bo[dbui_buf].filetype = "dbui"
        assert_false(condition(dbui_buf), "auto-save should reject dbui buffer")

        -- Test 2: dbout buffer
        local dbout_buf = vim.api.nvim_create_buf(false, true)
        vim.bo[dbout_buf].filetype = "dbout"
        assert_false(condition(dbout_buf), "auto-save should reject dbout buffer")

        -- Test 3: unmodifiable buffer
        local ro_buf = vim.api.nvim_create_buf(false, true)
        vim.bo[ro_buf].modifiable = false
        assert_false(condition(ro_buf), "auto-save should reject unmodifiable buffer")

        -- Test 4: un-named buffer
        local noname_buf = vim.api.nvim_create_buf(false, true)
        assert_false(condition(noname_buf), "auto-save should reject un-named buffer")

        -- Clean up
        vim.api.nvim_buf_delete(dbui_buf, { force = true })
        vim.api.nvim_buf_delete(dbout_buf, { force = true })
        vim.api.nvim_buf_delete(ro_buf, { force = true })
        vim.api.nvim_buf_delete(noname_buf, { force = true })
    end)
end)

-- ============================================================================
-- 4. CONFORM FORMATTER INTEGRATION TESTS
-- ============================================================================
describe("Conform.nvim Formatter Configurations", function()
    local conform = require("conform")

    local test_fts = {
        "javascript",
        "typescript",
        "typescriptreact",
        "javascriptreact",
        "python",
        "lua",
        "json",
        "jsonc",
        "html",
        "css",
        "scss",
        "less",
        "markdown",
        "markdown.mdx",
        "sh",
        "bash",
        "zsh",
        "sql",
        "yaml",
        "c",
        "cpp",
    }

    for _, ft in ipairs(test_fts) do
        it(string.format("should list valid formatters for '%s' without assertion errors", ft), function()
            local buf = vim.api.nvim_create_buf(false, true)
            vim.bo[buf].filetype = ft
            vim.api.nvim_buf_set_name(buf, vim.fs.joinpath(platform.temp_dir(), "test_file." .. ft))

            local ok, result = pcall(conform.list_formatters_for_buffer, buf)
            assert_true(ok, string.format("list_formatters_for_buffer failed for %s: %s", ft, tostring(result)))
            assert_true(type(result) == "table", "result should be a table")

            vim.api.nvim_buf_delete(buf, { force = true })
        end)
    end
end)

-- ============================================================================
-- 5. BLINK.CMP & DADBOD COMPLETION TESTS
-- ============================================================================
describe("Blink.cmp Database Icons & Completion", function()
    local cmp = require("blink.cmp")

    it("blink.cmp should load properly", function()
        assert_not_nil(cmp, "blink.cmp module should exist")
    end)

    it("should have custom database kind icons configured", function()
        local config = require("blink.cmp.config")
        local kind_icons = config.appearance.kind_icons
        assert_not_nil(kind_icons.Table, "Table icon should be defined")
        assert_not_nil(kind_icons.Column, "Column icon should be defined")
        assert_not_nil(kind_icons.Database, "Database icon should be defined")
        assert_not_nil(kind_icons.Alias, "Alias icon should be defined")
    end)

    it("dadbod transform_items should accurately classify table and column items", function()
        local config = require("blink.cmp.config")
        local dadbod_provider = config.sources.providers.dadbod
        assert_not_nil(dadbod_provider, "dadbod provider should be configured")
        assert_not_nil(dadbod_provider.transform_items, "dadbod transform_items should exist")

        local mock_items = {
            { label = "student", documentation = "table", kind = 7 },
            { label = "student_id", documentation = "student table column", kind = 5 },
            { label = "ccet_committees", documentation = "schema", kind = 19 },
            { label = "s", documentation = "alias for table student", kind = 6 },
        }

        local transformed = dadbod_provider.transform_items(nil, mock_items)
        assert_eq(#transformed, 4, "all items should be returned")

        local CompletionItemKind = vim.lsp.protocol.CompletionItemKind
        local function kind_to_name(kind_idx)
            return CompletionItemKind[kind_idx]
        end

        assert_eq(kind_to_name(transformed[1].kind), "Table", "student should be Table kind")
        assert_eq(kind_to_name(transformed[2].kind), "Column", "student_id should be Column kind")
        assert_eq(kind_to_name(transformed[3].kind), "Database", "ccet_committees should be Database kind")
        assert_eq(kind_to_name(transformed[4].kind), "Alias", "s should be Alias kind")
    end)
end)

-- ============================================================================
-- 6. DADBOD & MARIADB UTILITIES TESTS
-- ============================================================================
describe("Dadbod & MariaDB Utilities (lua/utils/dadbod.lua)", function()
    local dadbod = require("utils.dadbod")

    -- Tests that query a live server only run when MariaDB answers
    local mysql_bin = (dadbod.get_mysql_bin and dadbod.get_mysql_bin()) or platform.mysql_bin()
    local db_up = false
    if mysql_bin then
        vim.fn.system({ mysql_bin, "-u", "root", "-s", "-N", "-e", "SELECT 1;" })
        db_up = vim.v.shell_error == 0
    end
    local function db_it(name, fn)
        if db_up then
            it(name, fn)
        else
            skip(name, "MariaDB not reachable")
        end
    end

    db_it("get_databases should query active databases and filter system tables", function()
        local dbs = dadbod.get_databases()
        assert_true(type(dbs) == "table", "get_databases should return a table")
        assert_true(#dbs > 0, "should discover active MariaDB databases from XAMPP")

        -- Check that system databases are excluded
        local db_set = {}
        for _, name in ipairs(dbs) do
            db_set[name] = true
        end
        assert_false(db_set["information_schema"], "information_schema should be excluded")
        assert_false(db_set["performance_schema"], "performance_schema should be excluded")
        assert_false(db_set["mysql"], "mysql should be excluded")
        assert_false(db_set["phpmyadmin"], "phpmyadmin should be excluded")

        -- Check that user database is present
        assert_true(db_set["ccet_committees"] or db_set["campus_placement"], "user databases should be discovered")
    end)

    db_it("describe table should fetch schema correctly from MariaDB", function()
        local schema = vim.fn.systemlist({ mysql_bin, "-D", "ccet_committees", "-t", "-e", "DESCRIBE Committees;" })
        assert_true(#schema > 0, "DESCRIBE Committees should return schema lines")
        local header_found = false
        local col_found = false
        for _, line in ipairs(schema) do
            if line:find("Field") and line:find("Type") then header_found = true end
            if line:find("Committee_ID") then col_found = true end
        end
        assert_true(header_found, "Schema header (Field, Type) should be present")
        assert_true(col_found, "Column 'Committee_ID' should be present in schema")
    end)

    db_it("run_sql should execute queries and populate [SQL Output] buffer", function()
        local buf = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_buf_set_name(buf, vim.fs.joinpath(platform.temp_dir(), "test_query.sql"))
        vim.bo[buf].filetype = "sql"
        vim.b[buf].db = "mariadb://root@127.0.0.1:3306/ccet_committees"
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "SELECT Committee_ID, Committee FROM Committees LIMIT 2;" })

        -- Switch to test buffer and run query
        local orig_win = vim.api.nvim_get_current_win()
        vim.api.nvim_set_current_buf(buf)
        vim.api.nvim_win_set_buf(orig_win, buf)

        dadbod.run_sql("n")

        -- Wait for async execution to complete
        local out_buf = nil
        vim.wait(3000, function()
            for _, b in ipairs(vim.api.nvim_list_bufs()) do
                if vim.api.nvim_buf_is_valid(b) and vim.api.nvim_buf_get_name(b):find("%[SQL Output%]") then
                    local lines = vim.api.nvim_buf_get_lines(b, 0, -1, false)
                    if #lines > 2 then
                        out_buf = b
                        return true
                    end
                end
            end
            return false
        end, 50)

        assert_not_nil(out_buf, "[SQL Output] buffer should be created and populated")
        local lines = vim.api.nvim_buf_get_lines(out_buf, 0, -1, false)
        assert_true(#lines > 3, "Output buffer should contain query results")

        local output_text = table.concat(lines, "\n")
        assert_true(output_text:find("Database: ccet_committees"), "Header should show database name")
        assert_true(output_text:find("Committee_ID"), "Results should contain Committee_ID column")

        -- Verify editor window maintained focus
        assert_eq(vim.api.nvim_get_current_win(), orig_win, "Editor window should retain focus after run_sql")

        -- Clean up
        vim.api.nvim_buf_delete(buf, { force = true })
    end)

    db_it("run_sql should support continuous reruns without creating duplicate buffers", function()
        local buf = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_buf_set_name(buf, vim.fs.joinpath(platform.temp_dir(), "test_rerun_suite.sql"))
        vim.bo[buf].filetype = "sql"
        vim.b[buf].db = "mariadb://root@127.0.0.1:3306/ccet_committees"

        local orig_win = vim.api.nvim_get_current_win()
        vim.api.nvim_set_current_buf(buf)
        vim.api.nvim_win_set_buf(orig_win, buf)

        -- Run 1
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "SELECT * FROM Committees LIMIT 1;" })
        dadbod.run_sql("n")
        vim.wait(1500, function() return false end, 50)

        -- Run 2
        vim.api.nvim_set_current_buf(buf)
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "SELECT Committee_ID FROM Committees LIMIT 3;" })
        dadbod.run_sql("n")
        vim.wait(1500, function() return false end, 50)

        -- Count [SQL Output] buffers
        local out_buf_count = 0
        for _, b in ipairs(vim.api.nvim_list_bufs()) do
            if vim.api.nvim_buf_is_valid(b) and vim.api.nvim_buf_get_name(b):find("%[SQL Output%]") then
                out_buf_count = out_buf_count + 1
            end
        end

        assert_eq(out_buf_count, 1, "Should reuse a single [SQL Output] buffer across multiple runs")

        vim.api.nvim_buf_delete(buf, { force = true })
    end)
end)

-- ============================================================================
-- 7. KEYMAPPING INTEGRITY TESTS
-- ============================================================================
describe("Keymapping Configurations", function()
    it("<leader>rr should be mapped to run SQL in SQL files and RunCode in code files", function()
        local rr_map = vim.fn.maparg("<leader>rr", "n", false, true)
        assert_true(not vim.tbl_isempty(rr_map), "<leader>rr mapping should exist")
        assert_not_nil(rr_map.callback or rr_map.rhs, "<leader>rr should have an executable action")
    end)

    it("<leader>cf should be mapped to conform.format", function()
        local cf_map = vim.fn.maparg("<leader>cf", "n", false, true)
        assert_true(not vim.tbl_isempty(cf_map), "<leader>cf mapping should exist")
        assert_not_nil(cf_map.callback or cf_map.rhs, "<leader>cf should have a format action")
    end)

    it("<leader>Ds should be mapped to select_database", function()
        local ds_map = vim.fn.maparg("<leader>Ds", "n", false, true)
        assert_true(not vim.tbl_isempty(ds_map), "<leader>Ds mapping should exist")
    end)

    it("<leader>DS should be mapped to view_table_schema", function()
        local ds_upper_map = vim.fn.maparg("<leader>DS", "n", false, true)
        assert_true(not vim.tbl_isempty(ds_upper_map), "<leader>DS mapping should exist")
    end)

    it("<leader>Db should be mapped to DBUIToggle", function()
        local db_map = vim.fn.maparg("<leader>Db", "n", false, true)
        assert_true(not vim.tbl_isempty(db_map), "<leader>Db mapping should exist")
    end)
end)


-- ============================================================================
-- 8. CONFIG INTEGRITY (regression guards for whole classes of bugs)
-- ============================================================================

-- Headless Neovim never fires UIEnter, so lazy.nvim never emits VeryLazy;
-- fire it so the UI plugins (which-key, lualine, barbar, ...) load.
vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy", modeline = false })
-- `-c luafile` runs before VimEnter; which-key only registers its labels then
if vim.v.vim_did_enter == 0 then
    vim.api.nvim_exec_autocmds("VimEnter", { modeline = false })
end
vim.wait(2000, function()
    return #require("which-key")._queue == 0 and require("which-key.config").loaded == true
end, 50)

describe("Startup", function()
    it("should start without error messages", function()
        local errors = {}
        for line in startup_messages:gmatch("[^\n]+") do
            -- E1568: terminal didn't answer the background-colour query (no TTY)
            if line:match("E%d+:") and not line:match("E1568") then
                table.insert(errors, line)
            end
        end
        assert_eq(#errors, 0, "startup errors: " .. table.concat(errors, " | "))
    end)
end)

describe("Keymap documentation", function()
    -- LspAttach maps only exist in buffers with a language server
    local lsp_keys = {}
    local lsp_file = io.open(vim.fs.joinpath(vim.fn.stdpath("config"), "lua", "plugins", "lsp.lua"), "r")
    local lsp_src = lsp_file and lsp_file:read("*a") or ""
    if lsp_file then
        lsp_file:close()
    end
    for key in lsp_src:gmatch('map_lsp%([^,{]+,%s*"([^"]+)"') do
        lsp_keys[key] = true
    end
    for key in lsp_src:gmatch('map_lsp%(%b{}%s*,%s*"([^"]+)"') do
        lsp_keys[key] = true
    end

    local function is_mapped(key)
        local lhs = key:gsub("<leader>", vim.g.mapleader)
        for _, mode in ipairs({ "n", "v", "x", "o", "i", "t" }) do
            if not vim.tbl_isempty(vim.fn.maparg(lhs, mode, false, true)) then
                return true
            end
        end
        return false
    end

    it("every which-key label should point at a real mapping", function()
        -- Labels are registered with wk.add() in which.lua's config
        local registered = require("which-key.config").mappings
        assert_true(#registered > 0, "which-key registered no labels (did it load?)")
        -- Mapped per-buffer for their filetype only
        local buffer_local = { "^<leader>P", "^<leader>nr$", "^<leader>ch$", "^<leader>cT$" }
        local missing = {}
        for _, km in ipairs(registered) do
            local key = km.lhs and vim.fn.keytrans(vim.keycode(km.lhs)):gsub("^" .. vim.pesc(vim.fn.keytrans(vim.g.mapleader)), "<leader>")
            -- `preset` labels describe Vim's builtin motions/operators
            if key and km.desc and not km.preset and not km.group and not km.rhs and not km.callback and not is_mapped(key) then
                local allowed = false
                for _, pat in ipairs(buffer_local) do
                    allowed = allowed or key:match(pat) ~= nil
                end
                if not allowed and not lsp_keys[key] then
                    table.insert(missing, key)
                end
            end
        end
        assert_eq(#missing, 0, "labels without a mapping: " .. table.concat(missing, ", "))
    end)

    it("every key in the README key tables should exist", function()
        local readme_file = io.open(vim.fs.joinpath(vim.fn.stdpath("config"), "README.md"), "r")
        local readme = readme_file and readme_file:read("*a") or ""
        if readme_file then
            readme_file:close()
        end
        local not_keys = { ["git-delta"] = true, ["zen-browser"] = true, ["<leader>z"] = true, ["<C-w>="] = true }
        local buffer_local = vim.tbl_extend("force", { ["<leader>nr"] = true, ["<Esc><Esc>"] = true }, lsp_keys)
        local missing, seen = {}, {}
        for line in readme:gmatch("[^\n]+") do
            local first = line:match("^|%s*([^|]+)|")
            for key in (first or ""):gmatch("`([^`]+)`") do
                local looks_like_key = key:match("^<[%w%-]+>") or key:match("^[%[%]]")
                if looks_like_key and not seen[key] and not not_keys[key] and not buffer_local[key] then
                    seen[key] = true
                    if not is_mapped(key) then
                        table.insert(missing, key)
                    end
                end
            end
        end
        assert_eq(#missing, 0, "README documents unmapped keys: " .. table.concat(missing, ", "))
    end)
end)

describe("Treesitter", function()
    local samples = { python = "def f():\n    pass", cpp = "int main() {}", typescript = "const a = 1",
        sh = "echo hi", lua = "local a = 1", json = "{}", markdown = "# hi" }
    for ft, text in pairs(samples) do
        local lang = vim.treesitter.language.get_lang(ft)
        if not pcall(vim.treesitter.language.add, lang) then
            skip(ft .. " should get treesitter highlighting", "parser not installed")
        else
            it(ft .. " should get treesitter highlighting", function()
                local buf = vim.api.nvim_create_buf(true, false)
                vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(text, "\n"))
                vim.api.nvim_set_current_buf(buf)
                vim.bo[buf].filetype = ft
                local active = vim.treesitter.highlighter.active[buf] ~= nil
                vim.api.nvim_buf_delete(buf, { force = true })
                assert_true(active, "treesitter highlighter not attached for " .. ft)
            end)
        end
    end
end)

describe("Statusline styles (lua/ui/statusline)", function()
    local layouts = require("ui.statusline.layouts")
    local styles = require("ui.styles")

    for _, style in ipairs(styles.list) do
        it(style.id .. " should render without statusline errors", function()
            layouts[style.id]()
            local line = require("lualine").statusline(true) or ""
            local ok, err = pcall(vim.api.nvim_eval_statusline, line, { maxwidth = 200 })
            assert_true(ok, tostring(err))
        end)
    end

    it("LSP progress with a % sign should render safely", function()
        local real_status = vim.lsp.status
        vim.lsp.status = function()
            return "100%: Loading workspace"
        end
        local ok_fn, rendered = pcall(require("ui.statusline.parts").lsp_progress)
        vim.lsp.status = real_status
        assert_true(ok_fn, tostring(rendered))
        local ok, err = pcall(vim.api.nvim_eval_statusline, rendered, {})
        assert_true(ok, "unescaped % in lsp_progress: " .. tostring(err))
        assert_true(rendered:find("100%%%%") ~= nil, "expected escaped percent, got " .. rendered)
    end)

    -- Restore whichever style the user has active
    require("ui.statusline.layouts")[styles.current()]()
end)

describe("Mason tool list", function()
    local reg_ok, registry = pcall(require, "mason-registry")
    local names = reg_ok and registry.get_all_package_names() or {}
    if #names == 0 then
        skip("every ensure_installed entry should be a Mason package", "Mason registry not downloaded")
    else
        it("every ensure_installed entry should be a Mason package", function()
            local spec = dofile(vim.fn.stdpath("config") .. "/lua/plugins/mason.lua")
            local known = {}
            for _, n in ipairs(names) do
                known[n] = true
            end
            local unknown = {}
            for _, n in ipairs(spec[2].opts.ensure_installed) do
                if not known[n] then
                    table.insert(unknown, n)
                end
            end
            assert_eq(#unknown, 0, "unknown Mason packages: " .. table.concat(unknown, ", "))
        end)
    end
end)

describe("Plugin integrity", function()
    local Config = require("lazy.core.config")
    local root = vim.fn.stdpath("config")

    local function read(path)
        local f = io.open(root .. "/" .. path)
        local text = f and f:read("*a") or ""
        if f then
            f:close()
        end
        return text
    end

    it("no global key should be claimed by two plugin specs", function()
        local owners, clashes = {}, {}
        for name, plugin in pairs(Config.plugins) do
            for _, key in pairs(plugin._.handlers and plugin._.handlers.keys or {}) do
                if not key.ft then
                    local modes = type(key.mode) == "table" and key.mode or { key.mode or "n" }
                    for _, mode in ipairs(modes) do
                        local id = mode .. " " .. vim.fn.keytrans(vim.keycode(key.lhs))
                        if owners[id] and owners[id] ~= name then
                            table.insert(clashes, id .. " (" .. owners[id] .. ", " .. name .. ")")
                        end
                        owners[id] = name
                    end
                end
            end
        end
        assert_eq(#clashes, 0, "key clashes: " .. table.concat(clashes, "; "))
    end)

    it("rplugin should stay enabled while molten-nvim is installed", function()
        local disabled = Config.options.performance.rtp.disabled_plugins or {}
        assert_true(not Config.plugins["molten-nvim"] or not vim.tbl_contains(disabled, "rplugin"),
            "molten-nvim is a remote plugin; disabling rplugin removes its commands")
    end)

    it("molten-nvim should not lazy-load on cmd (stubs delete its remote commands)", function()
        local molten = Config.plugins["molten-nvim"]
        assert_true(not molten or molten.cmd == nil, "lazy cmd stubs replace and then delete :Molten* commands")
    end)

    it("nothing should call :LspStart (nvim-lspconfig skips it on 0.12+)", function()
        local hits = {}
        for _, file in ipairs(vim.fn.globpath(root, "lua/**/*.lua", false, true)) do
            for line in io.lines(file) do
                if line:match('"[^"]*LspStart') then
                    table.insert(hits, vim.fn.fnamemodify(file, ":t"))
                end
            end
        end
        assert_eq(#hits, 0, ":LspStart used in " .. table.concat(hits, ", "))
    end)

    it("LSP configs should not use lspconfig's legacy on_new_config hook", function()
        local servers = require("lsp.servers")
        for name, config in pairs(servers) do
            assert_true(config.on_new_config == nil, name .. " uses on_new_config, which vim.lsp.config ignores")
        end
        assert_true(type(servers.jsonls.before_init) == "function", "jsonls should inject SchemaStore in before_init")
        assert_true(type(servers.yamlls.before_init) == "function", "yamlls should inject SchemaStore in before_init")
    end)

    it("overseer key commands should exist once overseer is loaded", function()
        require("lazy").load({ plugins = { "overseer.nvim" } })
        local missing = {}
        for _, key in pairs(Config.plugins["overseer.nvim"]._.handlers.keys or {}) do
            local command = type(key.rhs) == "string" and key.rhs:match("<cmd>(%w+)")
            if command and vim.fn.exists(":" .. command) ~= 2 then
                table.insert(missing, command)
            end
        end
        assert_eq(#missing, 0, "missing overseer commands: " .. table.concat(missing, ", "))
    end)

    it("zephyr west templates should be registered with overseer", function()
        local names, done = {}, false
        require("overseer.template").list({ dir = vim.fn.getcwd() }, function(templates)
            for _, tmpl in ipairs(templates) do
                names[tmpl.name] = true
            end
            done = true
        end)
        vim.wait(5000, function()
            return done
        end)
        assert_true(names["west build"] and names["west flash"], "west templates not registered")
    end)

    it("live-server should be configured through vim.g.live_server", function()
        assert_true(type(vim.g.live_server) == "table", "vim.g.live_server is not set")
        assert_true(not read("lua/plugins/live-server.lua"):find('require%("live%-server"%)%.setup'),
            "live-server removed setup() in v0.2")
    end)

    it("snacks indent guides should use a box-drawing character", function()
        assert_eq(require("snacks").config.indent.char, "│")
    end)
end)

-- ============================================================================
-- SUMMARY REPORT
-- ============================================================================
print("\n" .. string.rep("─", 60))
print(string.format("Test Suite Completed: %s total, %s passed, %s failed, %s skipped",
    color(1, tostring(test_count)),
    color(32, tostring(pass_count)),
    fail_count > 0 and color(31, tostring(fail_count)) or color(32, "0"),
    color(33, tostring(skip_count))
))
print(string.rep("─", 60) .. "\n")

if fail_count > 0 then
    print(color(31, "Failed Tests Summary:"))
    for i, fail in ipairs(failures) do
        print(string.format(" %d) %s\n    %s", i, color(1, fail.name), tostring(fail.err)))
    end
    vim.cmd("cquit 1")
else
    print(color(32, "🎉 All tests passed successfully!"))
    vim.cmd("qall!")
end
