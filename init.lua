local platform = require("utils.platform")
local home = platform.home()
local extra_paths = {}

if platform.is_win then
    if vim.env.APPDATA and vim.env.APPDATA ~= "" then
        extra_paths[#extra_paths + 1] = vim.fs.joinpath(vim.env.APPDATA, "npm")
    end
    if vim.env.LOCALAPPDATA and vim.env.LOCALAPPDATA ~= "" then
        extra_paths[#extra_paths + 1] = vim.fs.joinpath(vim.env.LOCALAPPDATA, "Microsoft", "WinGet", "Links")
        extra_paths[#extra_paths + 1] = vim.fs.joinpath(vim.env.LOCALAPPDATA, "Programs", "Lua", "bin")
    end
    extra_paths[#extra_paths + 1] = vim.fs.joinpath(home, "scoop", "shims")
    extra_paths[#extra_paths + 1] = "C:/Program Files/LLVM/bin"
    extra_paths[#extra_paths + 1] = "C:/msys64/ucrt64/bin"
    extra_paths[#extra_paths + 1] = "C:/Program Files/Lua/bin"
    extra_paths[#extra_paths + 1] = vim.fs.joinpath(home, ".platformio", "penv", "Scripts")
    extra_paths[#extra_paths + 1] = vim.fs.joinpath(home, ".cargo", "bin")
    extra_paths[#extra_paths + 1] = vim.fs.joinpath(vim.fn.stdpath("data"), "mason", "bin")
else
    extra_paths = {
        "/opt/homebrew/bin",
        "/opt/homebrew/sbin",
        "/usr/local/bin",
        "/usr/local/sbin",
        vim.fs.joinpath(home, ".cargo", "bin"),
        vim.fs.joinpath(home, ".local", "bin"),
        vim.fs.joinpath(vim.fn.stdpath("data"), "mason", "bin"),
    }
end

local current_path = vim.env.PATH or ""
local path_set = {}
for segment in string.gmatch(current_path, "[^" .. platform.path_sep .. "]+") do
    local key = platform.is_win and vim.fs.normalize(segment):lower() or segment
    path_set[key] = true
end

for _, p in ipairs(extra_paths) do
    local candidate = platform.is_win and vim.fs.normalize(p):lower() or p
    if p ~= "" and vim.fn.isdirectory(p) == 1 and not path_set[candidate] then
        current_path = p .. platform.path_sep .. current_path
        path_set[candidate] = true
    end
end
vim.env.PATH = current_path

-- ── XDG Runtime Dir safety ─────────────────────────────────────────
-- Prevents "Failed to start server: operation not permitted" spam in nvim.log
-- when $XDG_RUNTIME_DIR is unwritable (containers, restricted environments).
if vim.fn.has("unix") == 1 then
    local xdg_rt = vim.env.XDG_RUNTIME_DIR
    if not xdg_rt or vim.fn.isdirectory(xdg_rt) ~= 1 or vim.fn.filewritable(xdg_rt) ~= 2 then
        vim.env.XDG_RUNTIME_DIR = vim.fn.stdpath("run") or "/tmp"
    end
end

vim.g.mapleader = " "
vim.g.maplocalleader = " "

-- ── Safety Gutter for Headless Mode & Plugins ───────────────────
-- Ensures core highlights exist early to prevent crashes in plugins
-- that calculate color blends (like snacks.nvim) before the theme loads.
if #vim.api.nvim_list_uis() == 0 then
    vim.api.nvim_set_hl(0, "Normal", { fg = "#ffffff", bg = "#000000" })
    vim.api.nvim_set_hl(0, "NormalFloat", { link = "Normal" })
    vim.api.nvim_set_hl(0, "FloatBorder", { fg = "#ffffff" })
end

vim.g.autoformat_enabled = false
vim.g.blink_ghost_text = true

-- SQL Schema Sidebar / Viewer configuration.
-- position: "sidebar" | "float" | "bottom" | "right"
-- sidebar_side: "left" | "right" (only for position = "sidebar")
vim.g.sql_schema = {
    position = "sidebar",
    sidebar_side = "left",
    width = 35,
    height = 12,
    auto_open = false,
}
vim.g.loaded_node_provider = 0
vim.g.loaded_perl_provider = 0
vim.g.loaded_ruby_provider = 0
local python_path = platform.is_win and vim.fs.joinpath(home, ".venvs", "neovim", "Scripts", "python.exe")
    or vim.fs.joinpath(home, ".venvs", "neovim", "bin", "python")
if vim.fn.executable(python_path) == 1 then
    vim.g.python3_host_prog = python_path
else
    local sys_python = platform.system_python()
    if sys_python then
        vim.g.python3_host_prog = sys_python
    end
end

local function ensure_dir(path)
    pcall(vim.fn.mkdir, path, "p")
    return vim.fn.isdirectory(path) == 1 and vim.fn.filewritable(path) == 2
end

local cache_dir = vim.fn.stdpath("cache")
local state_dir = vim.fn.stdpath("state")
vim.g.user_disable_lazy_cache = not ensure_dir(cache_dir)
vim.g.user_state_writable = ensure_dir(state_dir)
vim.g.user_undo_writable = ensure_dir(vim.fs.joinpath(state_dir, "undo"))

if vim.loader then
    vim.loader.enable()
end

if not vim.g.user_state_writable then
    vim.opt.shadafile = "NONE"
end

-- vim.opt.runtimepath:append(vim.fn.stdpath("data") .. "/site")

require("core.options")
require("core.autocmds")
require("core.lazy")
require("utils.status_style").load()
require("utils.theme").setup()
require("utils.sql_schema").setup(vim.g.sql_schema)
require("core.keymaps")

-- Lazy-loaded utility commands (zero startup cost)
vim.api.nvim_create_user_command("ConfigUpdate", function()
    require("utils.updater").update()
end, { desc = "Pull latest configuration changes from Git repository" })

vim.api.nvim_create_user_command("ReportBuild", function()
    require("utils.report_tool").build({ pdf = true })
end, { desc = "Build practical report from current markdown file" })

vim.api.nvim_create_user_command("ReportPreview", function()
    require("utils.report_tool").build({ pdf = true, open_pdf = true })
end, { desc = "Build practical report and open PDF preview" })

vim.api.nvim_create_user_command("ReportInit", function()
    require("utils.report_tool").init_template()
end, { desc = "Scaffold a new practical report template" })

-- Fix "Unknown filetype" warnings for LSP and Noice
vim.filetype.add({
    extension = {
        mdx = "markdown.mdx",
    },
    pattern = {
        ["docker%-compose%.ya?ml"] = "yaml.docker-compose",
        ["gitlab%-ci%.ya?ml"] = "yaml.gitlab",
    },
})
