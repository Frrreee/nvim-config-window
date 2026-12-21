return {
    "rmagatti/auto-session",
    lazy = false,
    keys = {
        { "<leader>wr", "<cmd>SessionRestore<cr>", desc = "Restore session for cwd" },
        { "<leader>ws", "<cmd>SessionSave<cr>", desc = "Save session for cwd" },
        { "<leader>wl", "<cmd>Autosession search<cr>", desc = "Search saved sessions" },
    },
    config = function()
        local auto_session = require("auto-session")
        local platform = require("utils.platform")
        local home = platform.home()

        auto_session.setup({
            auto_restore = false,
            auto_save = true,
            auto_create = true,
            suppressed_dirs = {
                vim.fs.normalize(home),
                vim.fs.normalize(vim.fs.joinpath(home, "Dev")),
                vim.fs.normalize(vim.fs.joinpath(home, "Downloads")),
                vim.fs.normalize(vim.fs.joinpath(home, "Documents")),
                vim.fs.normalize(vim.fs.joinpath(home, "Desktop")),
            },
            -- Lets barbar store its buffer order in a session global (needs "globals" in sessionoptions)
            pre_save_cmds = {
                function()
                    vim.api.nvim_exec_autocmds("User", { pattern = "SessionSavePre" })
                end,
            },
            session_lens = {
                load_on_setup = false,
            },
        })
    end,
}
