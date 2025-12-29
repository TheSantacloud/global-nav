local M = {}

M.config = {
	terminal_app = "Ghostty",
	binary_path = "global-nav",
}

local directions = {
	h = { wincmd = "h", tmux = "-L", dir = "west", at_edge = "#{pane_at_left}" },
	j = { wincmd = "j", tmux = "-D", dir = "south", at_edge = "#{pane_at_bottom}" },
	k = { wincmd = "k", tmux = "-U", dir = "north", at_edge = "#{pane_at_top}" },
	l = { wincmd = "l", tmux = "-R", dir = "east", at_edge = "#{pane_at_right}" },
}

local function focus(dir)
	vim.fn.system(M.config.binary_path .. " " .. dir .. " " .. M.config.terminal_app)
end

local function navigate(dir)
	local d = directions[dir]
	local win_before = vim.fn.winnr()
	vim.cmd("wincmd " .. d.wincmd)
	if vim.fn.winnr() ~= win_before then
		return
	end
	if not vim.env.TMUX then
		focus(d.dir)
		return
	end
	local at_edge = vim.fn.system("tmux display-message -p '" .. d.at_edge .. "'"):gsub("%s+", "")
	if at_edge == "1" then
		focus(d.dir)
	else
		vim.fn.system("tmux select-pane " .. d.tmux)
	end
end

function M.setup(opts)
	M.config = vim.tbl_deep_extend("force", M.config, opts or {})

	vim.keymap.set("n", "<C-h>", function()
		navigate("h")
	end, { silent = true })
	vim.keymap.set("n", "<C-j>", function()
		navigate("j")
	end, { silent = true })
	vim.keymap.set("n", "<C-k>", function()
		navigate("k")
	end, { silent = true })
	vim.keymap.set("n", "<C-l>", function()
		navigate("l")
	end, { silent = true })
end

return M
