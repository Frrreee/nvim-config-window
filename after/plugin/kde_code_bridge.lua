if vim.fn.has("unix") ~= 1 then
    return
end

local device_id = vim.env.KDE_CONNECT_DEVICE_ID or vim.g.kde_code_bridge_device_id
if not device_id or device_id == "" then
    return
end

vim.opt.runtimepath:append(vim.fn.stdpath("data") .. "/site/pack/kde-code-bridge/start/kde-code-bridge")

local ok, bridge = pcall(require, "kde_code_bridge")
if not ok then
    return
end

bridge.setup({
    device_id = device_id,
})
