--- Sisyphus - Move/sync files to bookmarked locations with rsync
--- Minimal split-pane view adapted from dual-pane.yazi

local set_state = ya.sync(function(state, key, value)
	state[key] = value
end)

local get_state = ya.sync(function(state, key)
	return state[key]
end)

-- Rsync progress state management
local update_progress = ya.sync(function(state, progress)
	state.rsync_progress = progress
	ui.render()
end)

local clear_progress = ya.sync(function(state)
	state.rsync_progress = nil
	ui.render()
end)

-- Pane: renders a single pane with header + file list
local Pane = { _id = "sisyphus_pane" }

function Pane:new(area, tab, pane_num, is_active)
	local me = setmetatable({ _area = area, _is_active = is_active }, { __index = self })
	me:layout()
	me:build(tab, pane_num, is_active)
	return me
end

function Pane:layout()
	self._chunks = ui.Layout()
		:direction(ui.Layout.VERTICAL)
		:constraints({
			ui.Constraint.Length(1),
			ui.Constraint.Fill(1),
		})
		:split(self._area)
end

function Pane:build(tab, pane_num, is_active)
	local header = Header:new(self._chunks[1], tab)
	header._sisyphus_pane = pane_num
	header._sisyphus_active = is_active

	self._children = {
		header,
		Tab:new(self._chunks[2], tab),
	}



	if is_active then
		local border_style = th.mgr.border_style
		self._base = ya.list_merge(self._base or {}, {
			ui.Border(ui.Edge.ALL)
				:area(self._area)
				:type(ui.Border.ROUNDED)
				:style(border_style),
		})
	end
end

setmetatable(Pane, { __index = Root })

-- Panes: renders two panes side by side with status bar
local Panes = { _id = "sisyphus_panes" }

function Panes:new(area, tab_left, tab_right, active_pane)
	local me = setmetatable({ _area = area }, { __index = self })
	me._active_pane = active_pane
	me:layout()
	me:build(tab_left, tab_right)
	return me
end

function Panes:layout()
	self._chunks = ui.Layout()
		:direction(ui.Layout.VERTICAL)
		:constraints({
			ui.Constraint.Fill(1),
			ui.Constraint.Length(1),
		})
		:split(self._area)

	self._panes_chunks = ui.Layout()
		:direction(ui.Layout.HORIZONTAL)
		:constraints({
			ui.Constraint.Percentage(50),
			ui.Constraint.Percentage(50),
		})
		:split(self._chunks[1])
end

function Panes:build(tab_left, tab_right)
	self._children = {
		Pane:new(self._panes_chunks[1], tab_left, 1, self._active_pane == 1),
		Pane:new(self._panes_chunks[2], tab_right, 2, self._active_pane == 2),
		Status:new(self._chunks[2], cx.active),
	}
end

setmetatable(Panes, { __index = Root })

-- SplitView: manages the split pane state
local SplitView = {
	enabled = false,
	active_pane = 1,
	tabs = { 1, 1 },
	_orig_root_layout = nil,
	_orig_root_build = nil,
	_orig_tab_layout = nil,
	_orig_header_cwd = nil,
}

function SplitView:_verify_tabs()
	for i = 1, 2 do
		if cx.tabs[self.tabs[i]] == nil then
			self.tabs[i] = cx.tabs.idx
		end
	end
end

function SplitView:_install_overrides()
	local sv = self

	self._orig_root_layout = Root.layout
	Root.layout = function(root)
		root._chunks = ui.Layout()
			:direction(ui.Layout.HORIZONTAL)
			:constraints({ ui.Constraint.Percentage(100) })
			:split(root._area)
	end

	self._orig_root_build = Root.build
	Root.build = function(root)
		sv:_verify_tabs()
		root._children = {
			Panes:new(
				root._chunks[1],
				cx.tabs[sv.tabs[1]],
				cx.tabs[sv.tabs[2]],
				sv.active_pane
			),
		}
	end

	self._orig_tab_layout = Tab.layout
	Tab.layout = function(tab)
		tab._chunks = ui.Layout()
			:direction(ui.Layout.HORIZONTAL)
			:constraints({
				ui.Constraint.Percentage(0),
				ui.Constraint.Percentage(100),
				ui.Constraint.Percentage(0),
			})
			:split(tab._area)
	end

	self._orig_header_cwd = Header.cwd
	Header.cwd = function(header)
		local max = header._area.w - header._right_width
		if max <= 0 then
			return ui.Span("")
		end

		local s = ya.readable_path(tostring(header._tab.current.cwd)) .. header:flags()
		if header._sisyphus_active then
			return ui.Span(ui.truncate(s, { max = max, rtl = true })):bold()
		else
			return ui.Span(ui.truncate(s, { max = max, rtl = true })):dim()
		end
	end
end

function SplitView:_remove_overrides()
	if self._orig_root_layout then
		Root.layout = self._orig_root_layout
		self._orig_root_layout = nil
	end
	if self._orig_root_build then
		Root.build = self._orig_root_build
		self._orig_root_build = nil
	end
	if self._orig_tab_layout then
		Tab.layout = self._orig_tab_layout
		self._orig_tab_layout = nil
	end
	if self._orig_header_cwd then
		Header.cwd = self._orig_header_cwd
		self._orig_header_cwd = nil
	end
end

-- Complete enable after tab_create finishes
-- Navigates to pending paths if set in state
local do_complete_enable = ya.sync(function(state)
	ya.dbg("sisyphus: completing enable, #cx.tabs=" .. tostring(#cx.tabs))
	SplitView.tabs[1] = 1
	SplitView.tabs[2] = 2
	SplitView:_install_overrides()
	SplitView.enabled = true
	state.enabled = true

	-- Navigate to pending paths if set
	if state.pending_src then
		ya.dbg("sisyphus: navigating tab 1 to " .. state.pending_src)
		ya.emit("tab_switch", { 0 })
		ya.emit("cd", { state.pending_src })
		state.pending_src = nil
	end
	if state.pending_dest then
		ya.dbg("sisyphus: navigating tab 2 to " .. state.pending_dest)
		ya.emit("tab_switch", { 1 })
		ya.emit("cd", { state.pending_dest })
		state.pending_dest = nil
	end

	ya.emit("tab_switch", { 0 })
	ui.render()
end)

-- Toggle split view with optional src/dest paths
-- src: path for left pane (nil = stay at cwd)
-- dest: path for right pane (nil = stay at cwd)
local do_toggle = ya.sync(function(state, src, dest)
	ya.dbg("sisyphus: toggle called, enabled=" .. tostring(SplitView.enabled))
	ya.dbg("sisyphus: src=" .. tostring(src) .. ", dest=" .. tostring(dest))

	if SplitView.enabled then
		SplitView:_remove_overrides()
		SplitView.enabled = false
		state.enabled = false
		ui.render()
	else
		SplitView.active_pane = 1
		ya.dbg("sisyphus: #cx.tabs=" .. tostring(#cx.tabs))

		-- Store pending paths for navigation
		state.pending_src = src
		state.pending_dest = dest

		if #cx.tabs > 1 then
			SplitView.tabs[1] = cx.tabs.idx
			SplitView.tabs[2] = cx.tabs.idx % #cx.tabs + 1
			SplitView:_install_overrides()
			SplitView.enabled = true
			state.enabled = true

			-- Navigate to paths if specified
			if state.pending_src then
				ya.emit("tab_switch", { SplitView.tabs[1] - 1 })
				ya.emit("cd", { state.pending_src })
				state.pending_src = nil
			end
			if state.pending_dest then
				ya.emit("tab_switch", { SplitView.tabs[2] - 1 })
				ya.emit("cd", { state.pending_dest })
				state.pending_dest = nil
			end
			ya.emit("tab_switch", { SplitView.tabs[1] - 1 })
			ui.render()
		else
			-- Create second tab for independent navigation
			local cwd = tostring(cx.active.current.cwd)
			ya.dbg("sisyphus: creating second tab at " .. cwd)
			ya.emit("tab_create", { cwd })
			-- Chain plugin call - will execute after tab_create completes
			ya.emit("plugin", { "sisyphus", "complete_enable" })
		end
	end
end)

local do_next_pane = ya.sync(function(_)
	if not SplitView.enabled then
		return
	end
	SplitView.active_pane = SplitView.active_pane % 2 + 1
	local tab = SplitView.tabs[SplitView.active_pane]
	ya.emit("tab_switch", { tab - 1 })
	ui.render()
end)


function SplitView:get_dest_cwd()
	if not self.enabled then
		return nil
	end
	local other_pane = self.active_pane % 2 + 1
	local other_tab = cx.tabs[self.tabs[other_pane]]
	if other_tab then
		return tostring(other_tab.current.cwd)
	end
	return nil
end

-- Switch to a tab using ya CLI (blocks until complete)
local function switch_to_tab(tab_idx)
	Command("ya")
		:arg({ "emit", "tab_switch", tostring(tab_idx - 1) })
		:stdout(Command.NULL)
		:stderr(Command.NULL)
		:output()
end

-- Trigger refresh on a specific tab using ya CLI
local function refresh_tab(tab_idx, cwd)
	-- Switch to the tab first, then cd to refresh
	switch_to_tab(tab_idx)
	Command("ya")
		:arg({ "emit", "cd", cwd })
		:stdout(Command.NULL)
		:stderr(Command.NULL)
		:output()
end

-- Parse rsync --progress output segment
-- Format: "  1,234,567  50%  123.45MB/s    0:00:10"
local function parse_rsync_progress(line)
	if not line then
		return nil
	end
	local percent = line:match("(%d+)%%")
	local speed = line:match("([%d%.]+[KMG]?B/s)")
	local eta = line:match("(%d+:%d+:%d+)")
	if percent then
		return {
			percent = tonumber(percent),
			speed = speed or "",
			eta = eta or "",
		}
	end
	return nil
end

-- Process a chunk of rsync output, parsing each segment separated by \r or \n
-- Returns the last valid progress found (if any) and updates via callback
local function process_rsync_chunk(chunk, last_percent, on_progress)
	if not chunk then
		return last_percent
	end
	for segment in chunk:gmatch("[^\r\n]+") do
		local progress = parse_rsync_progress(segment)
		if progress and progress.percent ~= last_percent then
			last_percent = progress.percent
			on_progress(progress)
		end
	end
	return last_percent
end

-- Run rsync with progress streaming
-- extra_flags: optional table of additional rsync flags (e.g., {"--remove-source-files"})
local function run_rsync_with_progress(args, title, _, extra_flags)
	-- Use --progress (not --info=progress2) to get newline-separated output
	local cmd = Command("rsync"):arg({ "-ah", "--progress" })
	if extra_flags then
		cmd = cmd:arg(extra_flags)
	end
	local child, err = cmd
		:arg(args)
		:stdout(Command.PIPED)
		:stderr(Command.PIPED)
		:spawn()

	if not child then
		return false, "Failed to spawn rsync: " .. tostring(err)
	end

	-- Show initial status in statusline
	update_progress({ status = "starting...", title = title })

	local last_percent = nil

	-- Read output line by line - --progress outputs newlines
	while true do
		local line, event = child:read_line()
		if event == 0 and line then
			-- stdout - parse progress
			local progress = parse_rsync_progress(line)
			if progress and progress.percent ~= last_percent then
				last_percent = progress.percent
				update_progress({
					percent = progress.percent,
					speed = progress.speed,
					eta = progress.eta,
					title = title,
				})
			end
		elseif event ~= 0 and event ~= 1 then
			-- EOF or error
			break
		end
		-- event 1 = stderr, ignore
	end

	-- Wait for process to finish and clear progress
	local status = child:wait()
	clear_progress()

	if status and status.success then
		return true, nil
	else
		return false, "rsync failed"
	end
end

-- Get copy/move context: enabled state, selected files, destination, and tab info
local get_copy_context = ya.sync(function()
	local tab = cx.active
	local files = {}

	if #tab.selected > 0 then
		for _, url in ipairs(tab.selected) do
			table.insert(files, tostring(url))
		end
	elseif tab.current.hovered then
		files = { tostring(tab.current.hovered.url) }
	end

	local dest = nil
	local source_cwd = tostring(tab.current.cwd)
	local current_tab = nil
	local dest_tab = nil

	if SplitView.enabled then
		current_tab = SplitView.tabs[SplitView.active_pane]
		local other_pane = SplitView.active_pane % 2 + 1
		dest_tab = SplitView.tabs[other_pane]
		local other_tab = cx.tabs[dest_tab]
		if other_tab then
			dest = tostring(other_tab.current.cwd)
		end
	end

	return {
		enabled = SplitView.enabled,
		files = files,
		dest = dest,
		source_cwd = source_cwd,
		current_tab = current_tab,
		dest_tab = dest_tab,
	}
end)

---------------------------------------------------------------------------
-- Entry points
---------------------------------------------------------------------------

local function entry(_, job)
	local action = job.args[1]
	ya.dbg("sisyphus: entry, action=" .. tostring(action))

	if action == "toggle" then
		-- Usage: toggle [src] [dest]
		local src = job.args[2]
		local dest = job.args[3]
		do_toggle(src, dest)
	elseif action == "complete_enable" then
		do_complete_enable()
	elseif action == "next_pane" or action == "switch" then
		do_next_pane()
	elseif action == "copy" or action == "cp" then
		local ctx = get_copy_context()
		if not ctx.enabled then
			ya.emit("yank", {})
			return
		end
		if #ctx.files == 0 then
			ya.notify({ title = "sisyphus", content = "No files selected", timeout = 3, level = "warn" })
			return
		end

		local title = "Copy"

		-- Build args: source files + destination
		local args = {}
		for _, f in ipairs(ctx.files) do
			table.insert(args, f)
		end
		table.insert(args, ctx.dest .. "/")

		local success, err = run_rsync_with_progress(args, title, #ctx.files)
		if success then
			ya.notify({ title = "sisyphus", content = "Copy complete", timeout = 2, level = "info" })
			-- Refresh destination pane only, then switch back to source
			refresh_tab(ctx.dest_tab, ctx.dest)
			switch_to_tab(ctx.current_tab)
		else
			ya.notify({ title = "sisyphus", content = "Copy failed: " .. tostring(err), timeout = 5, level = "error" })
		end
	elseif action == "move" or action == "mv" then
		local ctx = get_copy_context()
		if not ctx.enabled then
			ya.emit("yank", { cut = true })
			return
		end
		if #ctx.files == 0 then
			ya.notify({ title = "sisyphus", content = "No files selected", timeout = 3, level = "warn" })
			return
		end

		local title = "Move"

		-- Build args: source files + destination
		local args = {}
		for _, f in ipairs(ctx.files) do
			table.insert(args, f)
		end
		table.insert(args, ctx.dest .. "/")

		local success, err = run_rsync_with_progress(args, title, #ctx.files, { "--remove-source-files" })
		if success then
			ya.notify({ title = "sisyphus", content = "Move complete", timeout = 2, level = "info" })
			-- Refresh both panes (source file removed, dest file added)
			refresh_tab(ctx.dest_tab, ctx.dest)
			refresh_tab(ctx.current_tab, ctx.source_cwd)
		else
			ya.notify({ title = "sisyphus", content = "Move failed: " .. tostring(err), timeout = 5, level = "error" })
		end
	else
		ya.notify({
			title = "sisyphus",
			content = "Commands: toggle [src] [dest], switch, copy, move",
			timeout = 5,
			level = "info",
		})
	end
end

-- Status badge for rsync progress
-- This is called during Status:children_redraw in sync context
local function rsync_status_badge()
	-- Access state in sync context - state is available as SISYPHUS_STATE global set in setup
	local progress = SISYPHUS_STATE and SISYPHUS_STATE.rsync_progress
	if not progress then
		return ""
	end

	local label
	if progress.percent then
		label = string.format("[rsync] %d%%", progress.percent)
		if progress.speed and progress.speed ~= "" then
			label = label .. " " .. progress.speed
		end
	else
		label = "[rsync] " .. (progress.status or "...")
	end

	-- Use theme separators like yazi's status components
	-- sep_left.open for left edge, sep_left.close for right edge
	return ui.Line {
		ui.Span(" " .. th.status.sep_left.open):fg("green"):bg("reset"),
		ui.Span(" " .. label .. " "):fg("black"):bg("green"):bold(),
		ui.Span(th.status.sep_left.close):fg("green"):bg("reset"),
		ui.Span(" "),
	}
end

local function setup(state, opts)
	ya.dbg("sisyphus: plugin loaded")
	state.bookmarks = opts and opts.bookmarks or {}

	-- Store state reference globally for status badge access
	SISYPHUS_STATE = state

	-- Register rsync progress badge in status bar (left side, after name)
	Status:children_add(rsync_status_badge, 4000, Status.LEFT)
end

return { entry = entry, setup = setup }
