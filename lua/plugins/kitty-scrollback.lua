return {
    "mikesmithgh/kitty-scrollback.nvim",
    enabled = vim.fn.has("win32") == 0,
    lazy = true,
    cmd = { "KittyScrollbackGenerateKittens", "KittyScrollbackCheckHealth" },
    event = { "User KittyScrollbackLaunch" },
    opts = {},
}
