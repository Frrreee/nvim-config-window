local platform = require("utils.platform")

local M = {}

--- Locate a native POSIX shell, skipping the Windows WSL bash.exe shim.
---@param preferred string[]
---@return string|nil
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

--- Build a unique output binary path inside the platform temp directory.
---@param src_path string
---@param base_name string
---@return string
local function temp_binary_path(src_path, base_name)
  local safe = base_name:gsub("[^%w%._-]", "_")
  local hash = vim.fn.sha256(src_path):sub(1, 8)
  local ext = platform.is_win and ".exe" or ""
  return vim.fs.joinpath(platform.temp_dir(), "nvim_run_" .. safe .. "_" .. hash .. ext)
end

---@param cmd string|string[]
---@return string
local function format_cmd(cmd)
  if type(cmd) == "table" then
    return table.concat(cmd, " ")
  end
  return cmd
end

--- Resolve the run command steps for the current filetype, mirroring
-- code_runner.nvim's filetype config.
---@return string[][]|nil steps List of argv tables executed sequentially on success
---@return string|nil err Human-readable error when filetype or tool is unavailable
local function get_filetype_steps()
  local ft = vim.bo.filetype
  local path = vim.fn.expand("%:p")
  local file_dir = vim.fn.expand("%:p:h")
  local file_name_without_ext = vim.fn.expand("%:t:r")

  local function require_tool(bin, args, missing_msg)
    if not platform.exe_path(bin) then
      return nil, missing_msg or (bin .. " not found in PATH")
    end
    return { platform.resolve_cmd(bin, args) }
  end

  local function compile_and_run(compiler, args)
    if not platform.exe_path(compiler) then
      return nil, compiler .. " not found in PATH"
    end
    local out_bin = temp_binary_path(path, file_name_without_ext)
    local compile_args = vim.list_extend(vim.deepcopy(args), { "-o", out_bin })
    return {
      platform.resolve_cmd(compiler, compile_args),
      { out_bin },
    }
  end

  local filetype_builders = {
    python = function()
      local py_bin = platform.venv_python(file_dir) or platform.system_python()
      if not py_bin then
        return nil, "No Python interpreter found in PATH or virtualenv"
      end
      return { { py_bin, "-u", path } }
    end,
    typescript = function()
      return require_tool("deno", { "run", "--allow-all", path }, "deno not found in PATH")
    end,
    javascript = function()
      return require_tool("node", { path }, "node not found in PATH")
    end,
    rust = function()
      return compile_and_run("rustc", { path })
    end,
    c = function()
      return compile_and_run("gcc", { path })
    end,
    cpp = function()
      return compile_and_run("g++", { "-std=c++20", path })
    end,
    sh = function()
      local shell = find_posix_shell({ "bash", "sh" })
      if not shell then
        return nil, "No native POSIX shell found (install Git Bash / MSYS2)"
      end
      return { { shell, path } }
    end,
    bash = function()
      local shell = find_posix_shell({ "bash", "sh" })
      if not shell then
        return nil, "No native POSIX shell found (install Git Bash / MSYS2)"
      end
      return { { shell, path } }
    end,
    zsh = function()
      local shell = find_posix_shell({ "zsh" })
      if not shell then
        return nil, "zsh not found in PATH"
      end
      return { { shell, path } }
    end,
    ps1 = function()
      local ps = platform.exe_path("pwsh") or platform.exe_path("powershell")
      if not ps then
        return nil, "PowerShell (pwsh or powershell) not found in PATH"
      end
      return { { ps, "-ExecutionPolicy", "Bypass", "-File", path } }
    end,
    bat = function()
      if not platform.is_win then
        return nil, "Batch scripts require Windows cmd.exe"
      end
      return { { platform.exe_path("cmd.exe") or "cmd.exe", "/c", path } }
    end,
    cmd = function()
      if not platform.is_win then
        return nil, "Batch scripts require Windows cmd.exe"
      end
      return { { platform.exe_path("cmd.exe") or "cmd.exe", "/c", path } }
    end,
    lua = function()
      local nvim = platform.exe_path("nvim") or vim.v.progpath
      return { { nvim, "-l", path } }
    end,
    go = function()
      return require_tool("go", { "run", path }, "go not found in PATH")
    end,
    markdown = function()
      return require_tool("report-tool", { path }, "report-tool not found in PATH")
    end,
  }

  local builder = filetype_builders[ft]
  if not builder then
    return nil, "No run command configured for filetype: " .. ft
  end
  return builder()
end

--- Internal jobstart runner supporting optional chaining via on_success.
---@param cmd string|string[] The command or argv list to execute
---@param cwd string Working directory
---@param label string Notification title
---@param on_success? fun() Called after exit code 0 instead of showing completion notification
local function run_job(cmd, cwd, label, on_success)
  label = label or "Code Runner"
  cwd = cwd or vim.fn.expand("%:p:h")

  vim.notify("Running: " .. format_cmd(cmd), vim.log.levels.INFO, { title = label })

  local output_lines = {}

  local job_id = vim.fn.jobstart(cmd, {
    cwd = cwd,
    stdout_buffered = true,
    stderr_buffered = true,
    on_stdout = function(_, data)
      if data then
        for _, line in ipairs(data) do
          if line ~= "" then
            table.insert(output_lines, line)
            vim.schedule(function()
              print(line)
            end)
          end
        end
      end
    end,
    on_stderr = function(_, data)
      if data then
        for _, line in ipairs(data) do
          if line ~= "" then
            table.insert(output_lines, line)
            vim.schedule(function()
              vim.notify(line, vim.log.levels.WARN, { title = label })
            end)
          end
        end
      end
    end,
    on_exit = function(_, code)
      vim.schedule(function()
        if code == 0 then
          if on_success then
            on_success()
          else
            vim.notify("Run OK", vim.log.levels.INFO, { title = label })
          end
        else
          local tail = table.concat(output_lines, "\n")
          if #tail > 0 then
            tail = tail:sub(-200)
          end
          vim.notify(
            "Run failed (exit " .. code .. ")" .. (#tail > 0 and "\n" .. tail or ""),
            vim.log.levels.ERROR,
            { title = label }
          )
        end
      end)
    end,
  })

  if job_id <= 0 then
    vim.notify("Failed to start command: " .. format_cmd(cmd), vim.log.levels.ERROR, { title = label })
  end
end

--- Run a command via jobstart with live output and completion notification.
---@param cmd string|string[] The shell command or argv table to execute
---@param cwd string Working directory
---@param label string Notification title
function M.run_with_notify(cmd, cwd, label)
  run_job(cmd, cwd, label)
end

--- Run the current file with completion notification.
function M.run_current_file()
  local steps, err = get_filetype_steps()
  if not steps or #steps == 0 then
    vim.notify(err or ("No run command configured for filetype: " .. vim.bo.filetype), vim.log.levels.WARN, { title = "Code Runner" })
    return
  end
  vim.cmd("silent write")
  local cwd = vim.fn.expand("%:p:h")
  local function run_step(idx)
    local next_step = steps[idx + 1] and function()
      run_step(idx + 1)
    end or nil
    run_job(steps[idx], cwd, "Code Runner", next_step)
  end
  run_step(1)
end

return M
