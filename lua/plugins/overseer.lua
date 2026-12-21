return {
    "stevearc/overseer.nvim",
    cmd = { "OverseerToggle", "OverseerOpen", "OverseerClose", "OverseerRun", "OverseerShell", "OverseerTaskAction" },
    keys = {
        { "<leader>tt", "<cmd>OverseerToggle<cr>", desc = "Open or close the task list" },
        { "<leader>tr", "<cmd>OverseerRun<cr>", desc = "Choose and run a project task" },
        { "<leader>ta", "<cmd>OverseerTaskAction<cr>", desc = "Run a task action on the current item" },
    },
    opts = {
        task_list = {
            direction = "bottom",
            min_height = 10,
            max_height = 16,
        },
        component_aliases = {
            -- overseer v2 defaults, plus diagnostics parsed from task results
            default = {
                "on_exit_set_status",
                "on_complete_notify",
                { "on_complete_dispose", require_view = { "SUCCESS", "FAILURE" } },
                "on_result_diagnostics",
            },
        },
        -- Template definitions contributed by other specs (lua/plugins/zephyr.lua).
        -- Not an overseer option: registered after setup() below.
        extra_templates = {},
    },
    config = function(_, opts)
        local extra_templates = opts.extra_templates or {}
        opts.extra_templates = nil
        require("overseer").setup(opts)

        local overseer = require("overseer")
        local platform = require("utils.platform")
        for _, template in ipairs(extra_templates) do
            overseer.register_template(template)
        end

        local function find_posix_shell(preferred)
            for _, bin in ipairs(preferred) do
                local resolved = platform.exe_path(bin)
                if resolved then
                    if not platform.is_win then
                        return resolved
                    end
                    local norm = vim.fs.normalize(resolved):lower()
                    if not norm:match("/windows/system32/bash%.exe$") and not norm:match("/windows/sysnative/bash%.exe$") then
                        return resolved
                    end
                end
            end
            return nil
        end

        overseer.register_template({
            name = "cpp_run_current",
            builder = function()
                if vim.bo.filetype ~= "cpp" and vim.bo.filetype ~= "c" then
                    return nil
                end

                local compiler = vim.bo.filetype == "c" and "gcc" or "g++"
                if not platform.exe_path(compiler) then
                    vim.notify("Overseer: " .. compiler .. " not found in PATH", vim.log.levels.ERROR, { title = "Overseer" })
                    return nil
                end

                pcall(vim.cmd, "silent! write")

                local file = vim.fn.expand("%:p")
                local dir = vim.fn.expand("%:p:h")
                local exe = vim.fn.expand("%:p:r") .. (platform.is_win and ".exe" or "")
                local standard = vim.bo.filetype == "c" and "-std=c11" or "-std=c++20"
                local kind = platform.shell_kind()
                local q_file = platform.quote(file, kind)
                local q_exe = platform.quote(exe, kind)
                local compile_cmd = string.format("%s %s -Wall -Wextra %s -o %s", compiler, standard, q_file, q_exe)
                local run_cmd = (kind == "pwsh" or kind == "powershell") and ("& " .. q_exe) or q_exe
                local command = platform.shell_chain({ compile_cmd, run_cmd }, kind)

                local cmd
                if kind == "pwsh" then
                    cmd = { platform.exe_path("pwsh") or vim.o.shell, "-NoProfile", "-Command", command }
                elseif kind == "powershell" then
                    cmd = { platform.exe_path("powershell") or vim.o.shell, "-NoProfile", "-Command", command }
                elseif kind == "cmd" then
                    cmd = command
                else
                    cmd = { "sh", "-c", command }
                end

                return {
                    cmd = cmd,
                    cwd = dir,
                    components = {
                        { "default" },
                        { "open_output", direction = "float", focus = true, on_start = "always", on_complete = "always" },
                    },
                }
            end,
            condition = {
                filetype = { "c", "cpp" },
            },
        })

        overseer.register_template({
            name = "python_run_current",
            builder = function()
                if vim.bo.filetype ~= "python" then
                    return nil
                end

                local dir = vim.fn.expand("%:p:h")
                local py = platform.venv_python(dir) or platform.system_python() or "python"
                if vim.fn.executable(py) ~= 1 then
                    vim.notify("Overseer: No Python interpreter found in PATH or virtualenv", vim.log.levels.ERROR, { title = "Overseer" })
                    return nil
                end

                pcall(vim.cmd, "silent! write")

                return {
                    cmd = { py, vim.fn.expand("%:p") },
                    cwd = dir,
                    components = {
                        { "default" },
                        { "open_output", direction = "float", focus = true, on_start = "always", on_complete = "always" },
                    },
                }
            end,
            condition = {
                filetype = { "python" },
            },
        })

        overseer.register_template({
            name = "shell_run_current",
            builder = function()
                local ft = vim.bo.filetype
                if not vim.tbl_contains({ "sh", "bash", "zsh", "ps1", "bat", "cmd" }, ft) then
                    return nil
                end

                local file = vim.fn.expand("%:p")
                local cmd
                if ft == "zsh" then
                    local shell = find_posix_shell({ "zsh" })
                    if not shell or vim.fn.executable(shell) ~= 1 then
                        vim.notify("Overseer: zsh not found in PATH", vim.log.levels.ERROR, { title = "Overseer" })
                        return nil
                    end
                    cmd = { shell, file }
                elseif ft == "ps1" then
                    local shell = platform.exe_path("pwsh") or platform.exe_path("powershell")
                    if not shell or vim.fn.executable(shell) ~= 1 then
                        vim.notify("Overseer: PowerShell (pwsh or powershell) not found in PATH", vim.log.levels.ERROR, { title = "Overseer" })
                        return nil
                    end
                    cmd = { shell, "-ExecutionPolicy", "Bypass", "-File", file }
                elseif ft == "bat" or ft == "cmd" then
                    if not platform.is_win or vim.fn.executable("cmd.exe") ~= 1 then
                        vim.notify("Overseer: Batch scripts require Windows cmd.exe", vim.log.levels.ERROR, { title = "Overseer" })
                        return nil
                    end
                    cmd = { platform.exe_path("cmd.exe") or "cmd.exe", "/c", file }
                else
                    local shell = find_posix_shell({ "bash", "sh" })
                    if not shell or vim.fn.executable(shell) ~= 1 then
                        vim.notify("Overseer: No native POSIX shell found (install Git Bash / MSYS2)", vim.log.levels.ERROR, { title = "Overseer" })
                        return nil
                    end
                    cmd = { shell, file }
                end

                pcall(vim.cmd, "silent! write")

                return {
                    cmd = cmd,
                    cwd = vim.fn.expand("%:p:h"),
                    components = {
                        { "default" },
                        { "open_output", direction = "float", focus = true, on_start = "always", on_complete = "always" },
                    },
                }
            end,
            condition = {
                filetype = { "sh", "bash", "zsh", "ps1", "bat", "cmd" },
            },
        })

        vim.api.nvim_create_autocmd("FileType", {
            group = vim.api.nvim_create_augroup("OverseerBufferKeymaps", { clear = true }),
            pattern = { "OverseerList", "OverseerOutput", "overseer" },
            callback = function(event)
                vim.keymap.set("n", "q", "<Cmd>close<CR>", { buffer = event.buf, silent = true, desc = "Close Overseer window" })
                vim.keymap.set("n", "<Esc>", "<Cmd>close<CR>", { buffer = event.buf, silent = true, desc = "Close Overseer window" })
            end,
        })
    end,
}
