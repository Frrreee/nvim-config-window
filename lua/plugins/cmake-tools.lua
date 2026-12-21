return {
    "Civitasv/cmake-tools.nvim",
    ft = { "cmake", "c", "cpp" },
    dependencies = {
        "nvim-lua/plenary.nvim",
        "stevearc/overseer.nvim",
    },
    opts = {
        cmake_build_directory = "build",
        cmake_generate_options = { "-DCMAKE_EXPORT_COMPILE_COMMANDS=1" },
    },
    config = function(_, opts)
        require("cmake-tools").setup(opts)

        -- After cmake generates or builds, sync compile_commands.json to project root
        -- so clangd automatically picks up the compilation database.
        local function sync_compile_commands()
            local cwd = vim.fn.getcwd()
            local build_db = vim.fs.joinpath(cwd, "build", "compile_commands.json")
            local root_db = vim.fs.joinpath(cwd, "compile_commands.json")

            if vim.fn.filereadable(build_db) == 1 then
                -- Prefer a symlink so edits to the build db are reflected instantly;
                -- fall back to copying on Windows without Developer Mode / admin rights.
                local stat = vim.uv.fs_lstat(root_db)
                if stat and (stat.type == "link" or stat.type == "file") then
                    pcall(vim.uv.fs_unlink, root_db)
                end

                if not stat or stat.type == "link" or stat.type == "file" then
                    local ok = vim.uv.fs_symlink(build_db, root_db)
                    if not ok then
                        vim.uv.fs_copyfile(build_db, root_db)
                    end
                end

                -- Notify active clangd clients to refresh their compilation database
                for _, client in ipairs(vim.lsp.get_clients({ name = "clangd" })) do
                    client:notify("$/cacheRestart", {})
                end

                vim.notify(
                    "clangd: compile_commands.json synced from build/",
                    vim.log.levels.INFO,
                    { title = "CMake" }
                )
            end
        end

        vim.api.nvim_create_autocmd("User", {
            pattern = { "CMakeBuildComplete", "CMakeGenerateComplete" },
            group = vim.api.nvim_create_augroup("cmake_clangd_sync", { clear = true }),
            callback = sync_compile_commands,
        })
    end,
    keys = {
        { "<leader>Bg", "<cmd>CMakeGenerate<cr>", desc = "CMake: Generate" },
        { "<leader>Bb", "<cmd>CMakeBuild<cr>", desc = "CMake: Build" },
        { "<leader>Br", "<cmd>CMakeRun<cr>", desc = "CMake: Run" },
        { "<leader>Bd", "<cmd>CMakeDebug<cr>", desc = "CMake: Debug" },
        { "<leader>Bt", "<cmd>CMakeSelectBuildTarget<cr>", desc = "CMake: Select Build Target" },
    },
}
