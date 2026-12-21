return {
    "CRAG666/code_runner.nvim",
    ft = { "python", "c", "cpp", "javascript", "typescript", "markdown" },
    cmd = { "RunCode", "RunFile", "RunProject", "RunClose" },
    keys = {
        { "<leader>rf", function() require("utils.code_runner_notify").run_current_file() end, desc = "Run: Current file (notification)" },
        { "<leader>rp", "<cmd>RunProject<cr>", desc = "Run: Project" },
        { "<leader>rc", "<cmd>RunClose<cr>", desc = "Run: Close runner window" },
    },
    opts = function()
        local platform = require("utils.platform")

        local function call_prefix(bin, args)
            local kind = platform.shell_kind()
            local quoted = platform.quote(bin, kind)
            if kind == "pwsh" or kind == "powershell" then
                quoted = "& " .. quoted
            end
            if args and args ~= "" then
                return quoted .. " " .. args
            end
            return quoted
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

        local function compile_and_run(compiler, extra_flags)
            return function()
                if not platform.exe_path(compiler) then
                    vim.notify(compiler .. " not found in PATH", vim.log.levels.WARN, { title = "Code Runner" })
                    return nil
                end
                local path = vim.fn.expand("%:p")
                local dir = vim.fn.expand("%:p:h")
                local base = vim.fn.expand("%:t:r"):gsub("[^%w%._-]", "_")
                local out_name = "nvim_run_" .. base .. "_" .. vim.fn.sha256(path):sub(1, 8) .. (platform.is_win and ".exe" or "")
                local out_bin = vim.fs.joinpath(platform.temp_dir(), out_name)
                local kind = platform.shell_kind()
                local q_path = platform.quote(path, kind)
                local q_out = platform.quote(out_bin, kind)
                local flag_str = (extra_flags and extra_flags ~= "") and (extra_flags .. " ") or ""
                local compile_cmd = string.format("%s %s%s -o %s", compiler, flag_str, q_path, q_out)
                local run_cmd = (kind == "pwsh" or kind == "powershell") and ("& " .. q_out) or q_out
                return platform.shell_cd_run(dir, { compile_cmd, run_cmd }, kind) .. "$end"
            end
        end

        return {
            mode = "toggleterm",
            focus = true,
            startinsert = true,
            filetype = {
                python = function()
                    local file_dir = vim.fn.expand("%:p:h")
                    local py_bin = platform.venv_python(file_dir) or platform.system_python() or (platform.is_win and "python" or "python3")
                    return call_prefix(py_bin, "-u")
                end,
                typescript = "deno run --allow-all",
                javascript = "node",
                rust = compile_and_run("rustc"),
                c = compile_and_run("gcc"),
                cpp = compile_and_run("g++", "-std=c++20"),
                sh = function()
                    local shell = find_posix_shell({ "bash", "sh" })
                    if not shell then
                        vim.notify("No native POSIX shell found (install Git Bash / MSYS2)", vim.log.levels.WARN, { title = "Code Runner" })
                        return nil
                    end
                    return call_prefix(shell)
                end,
                bash = function()
                    local shell = find_posix_shell({ "bash", "sh" })
                    if not shell then
                        vim.notify("No native POSIX shell found (install Git Bash / MSYS2)", vim.log.levels.WARN, { title = "Code Runner" })
                        return nil
                    end
                    return call_prefix(shell)
                end,
                zsh = function()
                    local shell = find_posix_shell({ "zsh" })
                    if not shell then
                        vim.notify("zsh not found in PATH", vim.log.levels.WARN, { title = "Code Runner" })
                        return nil
                    end
                    return call_prefix(shell)
                end,
                ps1 = function()
                    local ps = platform.exe_path("pwsh") or platform.exe_path("powershell")
                    if not ps then
                        vim.notify("PowerShell (pwsh or powershell) not found in PATH", vim.log.levels.WARN, { title = "Code Runner" })
                        return nil
                    end
                    return call_prefix(ps, "-ExecutionPolicy Bypass -File")
                end,
                bat = function()
                    if not platform.is_win then
                        vim.notify("Batch scripts require Windows cmd.exe", vim.log.levels.WARN, { title = "Code Runner" })
                        return nil
                    end
                    return "cmd.exe /c"
                end,
                cmd = function()
                    if not platform.is_win then
                        vim.notify("Batch scripts require Windows cmd.exe", vim.log.levels.WARN, { title = "Code Runner" })
                        return nil
                    end
                    return "cmd.exe /c"
                end,
                lua = "nvim -l",
                go = "go run",
                markdown = function()
                    local tool = platform.exe_path("report-tool")
                    if not tool then
                        vim.notify("report-tool not found in PATH", vim.log.levels.WARN, { title = "Code Runner" })
                        return nil
                    end
                    return call_prefix(tool)
                end,
            },
        }
    end,
    config = function(_, opts)
        require("code_runner").setup(opts)
    end,
}
