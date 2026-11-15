return {
    "barrett-ruth/live-server.nvim",
    -- Load for all supported web filetypes so the plugin (and its VimLeavePre
    -- cleanup autocmd) is available whenever a web buffer is opened.
    ft = {
        "html",
        "php",
        "css",
        "javascript",
        "typescript",
        "javascriptreact",
        "typescriptreact",
        "vue",
        "svelte",
    },
    cmd = { "LiveServerStart", "LiveServerStop", "LiveServerToggle" },
    init = function()
        -- live-server.nvim v0.2+: configured via vim.g.live_server global.
        -- The page opens through vim.ui.open (system default browser).
        vim.g.live_server = { port = 5500 }

        -- Master switch for automatic server dispatch.
        -- Set to false to disable auto-start while keeping keybindings.
        if vim.g.dev_server_auto == nil then
            vim.g.dev_server_auto = true
        end
    end,
    config = function()
        -- ── Auto-dispatch ──────────────────────────────────────────────────
        -- Filetypes that should trigger project detection.
        local web_fts = {
            html             = true,
            php              = true,
            css              = true,
            javascript       = true,
            typescript       = true,
            javascriptreact  = true,
            typescriptreact  = true,
            vue              = true,
            svelte           = true,
        }

        vim.api.nvim_create_autocmd("BufEnter", {
            group = vim.api.nvim_create_augroup("DevServerAutoDispatch", { clear = true }),
            desc  = "DevServer: auto-start appropriate server on web file open",
            callback = function(ev)
                if vim.g.dev_server_auto == false then return end
                local ft = vim.bo[ev.buf].filetype
                if not web_fts[ft] then return end

                -- Defer so the buffer is fully settled before we inspect it.
                vim.schedule(function()
                    if not vim.api.nvim_buf_is_valid(ev.buf) then return end
                    require("utils.dev_server").start(ev.buf)
                end)
            end,
        })
    end,
    keys = {
        {
            "<leader>lv",
            function()
                local dir = vim.fn.expand("%:p:h")
                if dir ~= "" and dir ~= "." then
                    vim.cmd("LiveServerStart " .. vim.fn.fnameescape(dir))
                    vim.notify(
                        "Live Server started serving: " .. vim.fn.expand("%:t"),
                        vim.log.levels.INFO,
                        { title = "Live Server" }
                    )
                else
                    vim.cmd("LiveServerStart")
                end
            end,
            desc = "Live Server Start (Current Directory)",
        },
        { "<leader>lV", "<cmd>LiveServerStop<cr>", desc = "Live Server Stop" },
    },
}
