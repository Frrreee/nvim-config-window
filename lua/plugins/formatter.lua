return {
    "stevearc/conform.nvim",

    event = "BufWritePre",
    cmd = { "FormatToggle", "ConformInfo" },

    config = function()
        local conform = require("conform")

        conform.setup({
            formatters_by_ft = {
                c = { "clang_format" },
                cpp = { "clang_format" },

                python = {
                    "ruff_organize_imports",
                    "ruff_format",
                },

                javascript = { "prettierd", "prettier", stop_after_first = true },
                typescript = { "prettierd", "prettier", stop_after_first = true },
                typescriptreact = { "prettierd", "prettier", stop_after_first = true },
                javascriptreact = { "prettierd", "prettier", stop_after_first = true },

                html = { "prettierd", "prettier", stop_after_first = true },
                css = { "prettierd", "prettier", stop_after_first = true },
                scss = { "prettierd", "prettier", stop_after_first = true },
                less = { "prettierd", "prettier", stop_after_first = true },

                json = { "prettierd", "prettier", stop_after_first = true },
                jsonc = { "prettierd", "prettier", stop_after_first = true },

                lua = { "stylua" },

                markdown = { "prettierd", "prettier", stop_after_first = true },
                ["markdown.mdx"] = { "prettierd", "prettier", stop_after_first = true },

                sh = { "shfmt" },
                bash = { "shfmt" },
                zsh = { "shfmt" },

                sql = { "sql_formatter" },

                php = { "php_cs_fixer", lsp_format = "fallback" },

                yaml = { "prettierd", "prettier", stop_after_first = true },
            },

            formatters = {
                -- Respect a project's .clang-format when one exists; otherwise
                -- fall back to a reasonable LLVM-based style with 4-space indent.
                clang_format = {
                    prepend_args = function(self, ctx)
                        local bufnr = vim.api.nvim_get_current_buf()

                        if vim.b[bufnr]._clang_format_root == nil then
                            local found = vim.fs.find({ ".clang-format", "_clang-format" }, {
                                upward = true,
                                path = ctx.dirname,
                            })

                            vim.b[bufnr]._clang_format_root = #found > 0
                        end

                        if vim.b[bufnr]._clang_format_root then
                            return { "--style=file" }
                        end

                        return {
                            "--style={BasedOnStyle: LLVM, IndentWidth: 4, TabWidth: 4, UseTab: Never, AccessModifierOffset: -4}",
                        }
                    end,
                },

                -- Default to 4 spaces when no project-level config (.prettierrc, package.json,
                -- or .editorconfig) is present. When a project configuration exists, let Prettier
                -- discover and apply it naturally without overriding.
                prettier = {
                    prepend_args = function(self, ctx)
                        local bufnr = vim.api.nvim_get_current_buf()
                        if vim.b[bufnr]._prettier_has_config == nil then
                            local config_files = {
                                ".prettierrc",
                                ".prettierrc.json",
                                ".prettierrc.yml",
                                ".prettierrc.yaml",
                                ".prettierrc.json5",
                                ".prettierrc.js",
                                ".prettierrc.cjs",
                                ".prettierrc.mjs",
                                ".prettierrc.toml",
                                "prettier.config.js",
                                "prettier.config.cjs",
                                "prettier.config.mjs",
                                ".editorconfig",
                            }
                            local root = vim.fs.root(ctx.dirname, function(name, path)
                                if vim.tbl_contains(config_files, name) then
                                    return true
                                end
                                if name == "package.json" then
                                    local f = io.open(vim.fs.joinpath(path, name), "r")
                                    if f then
                                        local content = f:read("*a")
                                        f:close()
                                        local ok, data = pcall(vim.json.decode, content)
                                        if ok and data and data.prettier then
                                            return true
                                        end
                                    end
                                end
                                return false
                            end)
                            vim.b[bufnr]._prettier_has_config = (root ~= nil)
                        end

                        if vim.b[bufnr]._prettier_has_config then
                            return {}
                        end

                        return { "--tab-width", "4", "--use-tabs", "false" }
                    end,
                },

                prettierd = {
                    prepend_args = function(self, ctx)
                        local bufnr = vim.api.nvim_get_current_buf()
                        if vim.b[bufnr]._prettier_has_config == nil then
                            local config_files = {
                                ".prettierrc",
                                ".prettierrc.json",
                                ".prettierrc.yml",
                                ".prettierrc.yaml",
                                ".prettierrc.json5",
                                ".prettierrc.js",
                                ".prettierrc.cjs",
                                ".prettierrc.mjs",
                                ".prettierrc.toml",
                                "prettier.config.js",
                                "prettier.config.cjs",
                                "prettier.config.mjs",
                                ".editorconfig",
                            }
                            local root = vim.fs.root(ctx.dirname, function(name, path)
                                if vim.tbl_contains(config_files, name) then
                                    return true
                                end
                                if name == "package.json" then
                                    local f = io.open(vim.fs.joinpath(path, name), "r")
                                    if f then
                                        local content = f:read("*a")
                                        f:close()
                                        local ok, data = pcall(vim.json.decode, content)
                                        if ok and data and data.prettier then
                                            return true
                                        end
                                    end
                                end
                                return false
                            end)
                            vim.b[bufnr]._prettier_has_config = (root ~= nil)
                        end

                        if vim.b[bufnr]._prettier_has_config then
                            return {}
                        end

                        -- prettierd requires `--flag=value` syntax
                        return { "--tab-width=4", "--use-tabs=false" }
                    end,
                },
            },

            format_on_save = function(bufnr)
                if not vim.g.autoformat_enabled or vim.b[bufnr].autoformat_enabled == false then
                    return nil
                end

                if vim.b[bufnr].large_file or vim.b[bufnr].bigfile then
                    return nil
                end

                if not vim.api.nvim_buf_is_valid(bufnr) or not vim.bo[bufnr].modifiable then
                    return nil
                end

                return {
                    timeout_ms = 500,
                    lsp_format = "fallback",
                }
            end,
        })

        vim.api.nvim_create_user_command("FormatToggle", function()
            vim.g.autoformat_enabled = not vim.g.autoformat_enabled

            vim.notify(vim.g.autoformat_enabled and "Format on save is on" or "Format on save is off")
        end, {
            desc = "Toggle format on save",
        })
    end,
}
