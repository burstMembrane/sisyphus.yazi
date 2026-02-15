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

-- Demo progress state management (sync context)
local update_demo_progress = ya.sync(function(state, progress)
	state.demo_progress = progress
	ui.render()
end)

local get_demo_progress = ya.sync(function(state)
	return state.demo_progress
end)

-- Run animated demo progress (async)
local function run_progress_demo()
	-- Check if already running - toggle off
	local current = get_demo_progress()
	if current and current.visible then
		update_demo_progress({ visible = false })
		return
	end

	-- Simulated file names
	local files = {
		"documents.tar.gz",
		"photos_backup.zip",
		"project_src.tar",
		"database.sql",
		"videos_2024.mp4",
	}

	-- Animate from 0 to 100%
	for percent = 0, 100, 2 do
		-- Check if cancelled
		local state = get_demo_progress()
		if state and state.visible == false then
			return
		end

		local speed = string.format("%.1f MB/s", 8.0 + math.random() * 20)
		local eta = string.format("0:%02d:%02d", math.floor((100 - percent) / 10), math.random(0, 59))
		local file = files[(math.floor(percent / 20) % #files) + 1]

		update_demo_progress({
			visible = true,
			title = "Syncing: " .. file,
			percent = percent,
			detail = speed .. "  ETA " .. eta,
		})

		ya.sleep(0.1)
	end

	-- Show complete briefly
	update_demo_progress({
		visible = true,
		title = "Complete!",
		percent = 100,
		detail = "5 files transferred",
	})
	ya.sleep(1.5)
	update_demo_progress({ visible = false })
end

---------------------------------------------------------------------------
-- Progress Overlay Component (floating window)
---------------------------------------------------------------------------

local ProgressOverlay = { _id = "sisyphus_progress" }

function ProgressOverlay:new(area)
	local me = setmetatable({ _area = area }, { __index = self })
	me:layout()
	return me
end

function ProgressOverlay:layout()
	-- Center a 60x12 box (wider and taller for header + ETA)
	local w, h = 60, 12
	self._box = ui.Rect {
		x = math.floor((self._area.w - w) / 2),
		y = math.floor((self._area.h - h) / 2),
		w = w,
		h = h,
	}
end

function ProgressOverlay:reflow()
	return { self }
end

function ProgressOverlay:redraw()
	local progress = SISYPHUS_STATE and SISYPHUS_STATE.demo_progress
	if not progress or not progress.visible then
		return {}
	end

	local inner = self._box:pad(ui.Pad(1, 2, 1, 2))
	return {
		ui.Clear(self._box),
		ui.Border(ui.Edge.ALL):area(self._box):type(ui.Border.ROUNDED),
		-- Header (bold) - operation and src -> dest
		ui.Text(ui.Line { ui.Span(progress.header or ""):bold() }):area(ui.Rect {
			x = inner.x, y = inner.y, w = inner.w, h = 1,
		}):align(ui.Align.CENTER),
		-- Current file being transferred
		ui.Text(progress.title or ""):area(ui.Rect {
			x = inner.x, y = inner.y + 2, w = inner.w, h = 1,
		}):align(ui.Align.CENTER),
		-- Progress bar
		ui.Gauge()
			:area(ui.Rect { x = inner.x, y = inner.y + 4, w = inner.w, h = 1 })
			:percent(math.min(progress.percent or 0, 100))
			:label(string.format("%d%%", progress.percent or 0)),
		-- Detail line (file count, bytes)
		ui.Text(progress.detail or ""):area(ui.Rect {
			x = inner.x, y = inner.y + 6, w = inner.w, h = 1,
		}):align(ui.Align.CENTER),
		-- ETA line
		ui.Text(progress.eta or ""):area(ui.Rect {
			x = inner.x, y = inner.y + 8, w = inner.w, h = 1,
		}):align(ui.Align.CENTER),
	}
end

---------------------------------------------------------------------------
-- Pane Components
---------------------------------------------------------------------------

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

-- Parse rsync --info=progress2 output segment
-- Format: "  1,234,567,890  45%   12.34MB/s    0:01:23 (xfr#5, to-chk=10/20)"
-- Returns: { bytes, percent, speed, eta, files_done, files_remaining, files_total }
local function parse_rsync_progress2(line)
	if not line then
		return nil
	end

	local percent = line:match("(%d+)%%")
	if not percent then
		return nil
	end

	local speed = line:match("([%d%.]+[KMG]?B/s)")
	local eta = line:match("(%d+:%d+:%d+)")

	-- Parse bytes (with commas): "  1,234,567,890  45%"
	local bytes_str = line:match("^%s*([%d,]+)%s+%d+%%")
	local bytes = bytes_str and tonumber(bytes_str:gsub(",", "")) or nil

	-- Parse file counts: "(xfr#5, to-chk=10/20)" or "(xfr#5, ir-chk=10/20)"
	local files_done = line:match("xfr#(%d+)")
	local files_remaining, files_total = line:match("to%-chk=(%d+)/(%d+)")
	if not files_remaining then
		files_remaining, files_total = line:match("ir%-chk=(%d+)/(%d+)")
	end

	return {
		percent = tonumber(percent),
		speed = speed or "",
		eta = eta or "",
		bytes = bytes,
		files_done = tonumber(files_done) or 0,
		files_remaining = tonumber(files_remaining),
		files_total = tonumber(files_total),
	}
end

-- Format seconds as MM:SS or HH:MM:SS
local function format_eta(seconds)
	if not seconds or seconds < 0 then
		return "--:--"
	end
	seconds = math.floor(seconds)
	if seconds < 3600 then
		return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
	else
		local hours = math.floor(seconds / 3600)
		local mins = math.floor((seconds % 3600) / 60)
		local secs = seconds % 60
		return string.format("%d:%02d:%02d", hours, mins, secs)
	end
end

-- Format bytes as human-readable string
local function format_bytes(bytes)
	if not bytes then
		return "?"
	end
	if bytes < 1024 then
		return string.format("%d B", bytes)
	elseif bytes < 1024 * 1024 then
		return string.format("%.1f KB", bytes / 1024)
	elseif bytes < 1024 * 1024 * 1024 then
		return string.format("%.1f MB", bytes / (1024 * 1024))
	else
		return string.format("%.2f GB", bytes / (1024 * 1024 * 1024))
	end
end

-- Run rsync with progress streaming using --out-format
-- Follows the same sync/async pattern as run_progress_demo()
-- extra_flags: optional table of additional rsync flags (e.g., {"--remove-source-files"})
-- src_name: source file/folder name for display
-- dest_path: destination path for display
local function run_rsync_with_progress(args, title, src_name, dest_path, extra_flags)
	ya.dbg("sisyphus: run_rsync_with_progress called")

	-- Show initial overlay
	update_demo_progress({
		visible = true,
		header = title .. ": " .. (src_name or "files") .. " -> " .. (dest_path or "dest"),
		title = "Calculating...",
		percent = 0,
		detail = "Scanning files",
	})

	-- Dry-run first to get total file count and bytes
	local dry_args = { "-ah", "--dry-run", "--out-format=%l" }
	for _, arg in ipairs(args) do
		table.insert(dry_args, arg)
	end

	ya.dbg("sisyphus: dry-run to count files")
	local dry_output, dry_err = Command("rsync"):arg(dry_args):stdout(Command.PIPED):stderr(Command.NULL):output()

	local total_files = 0
	local total_bytes = 0
	if dry_output and dry_output.stdout then
		for line in dry_output.stdout:gmatch("[^\r\n]+") do
			local bytes = tonumber(line)
			if bytes then
				total_files = total_files + 1
				total_bytes = total_bytes + bytes
			end
		end
	end
	ya.dbg("sisyphus: dry-run found " .. total_files .. " files, " .. total_bytes .. " bytes")

	-- Build rsync command args
	-- Use --out-format for structured file events (newline-based)
	-- Format: %i|%l|%f = itemize|length|filename
	local rsync_args = { "-ah", "--out-format=%i|%l|%f" }
	if extra_flags then
		for _, flag in ipairs(extra_flags) do
			table.insert(rsync_args, flag)
		end
	end
	for _, arg in ipairs(args) do
		table.insert(rsync_args, arg)
	end

	ya.dbg("sisyphus: spawning rsync with args: " .. table.concat(rsync_args, " "))

	local child, err = Command("rsync"):arg(rsync_args):stdout(Command.PIPED):stderr(Command.PIPED):spawn()
	ya.dbg("sisyphus: spawn() returned, child=" .. tostring(child) .. " err=" .. tostring(err))

	if not child then
		ya.dbg("sisyphus: failed to spawn rsync: " .. tostring(err))
		return false, "Failed to spawn rsync: " .. tostring(err)
	end

	ya.dbg("sisyphus: rsync spawned successfully, showing overlay")

	-- Update overlay for transfer start
	update_demo_progress({
		visible = true,
		header = title .. ": " .. (src_name or "files") .. " -> " .. (dest_path or "dest"),
		title = "Starting transfer...",
		percent = 0,
		detail = total_files .. " files, " .. format_bytes(total_bytes) .. " total",
	})

	local read_count = 0
	local files_done = 0
	local bytes_done = 0
	local current_file = ""
	local header = title .. ": " .. (src_name or "files") .. " -> " .. (dest_path or "dest")
	local start_time = ya.time()

	-- Read lines - --out-format output goes to stdout (event=0)
	-- Format: "%i|%l|%f" = itemize|length|filename
	while true do
		local line, event = child:read_line()
		read_count = read_count + 1

		if read_count <= 10 or read_count % 50 == 0 then
			ya.dbg("sisyphus: read #" .. read_count .. " event=" .. tostring(event) .. " line=" .. tostring(line and line:sub(1, 60) or "nil"))
		end

		if event == 2 then
			-- EOF
			ya.dbg("sisyphus: EOF after " .. read_count .. " reads, files_done=" .. files_done)
			break
		elseif event == 0 and line then
			-- stdout: --out-format output
			-- Parse: ">f++++++++++|21049|path/to/file"
			local itemize, length, filepath = line:match("^([^|]+)|(%d+)|(.+)$")

			if itemize and length and filepath then
				files_done = files_done + 1
				bytes_done = bytes_done + tonumber(length)
				current_file = filepath:match("([^/]+)$") or filepath

				-- Calculate percentage based on bytes (more accurate) or files
				local percent = 0
				if total_bytes > 0 then
					percent = math.floor((bytes_done / total_bytes) * 100)
				elseif total_files > 0 then
					percent = math.floor((files_done / total_files) * 100)
				end

				-- Calculate ETA, speed, and elapsed based on transfer rate
				local elapsed = ya.time() - start_time
				local eta_str = ""
				local speed_str = ""
				local elapsed_str = format_eta(elapsed)
				if elapsed > 0.5 and bytes_done > 0 then
					local rate = bytes_done / elapsed
					speed_str = string.format("%.1f MB/s", rate / (1024 * 1024))
					if total_bytes > bytes_done then
						local remaining = (total_bytes - bytes_done) / rate
						eta_str = "ETA " .. format_eta(remaining)
					end
				end

				update_demo_progress({
					visible = true,
					header = header,
					title = current_file:sub(1, 40),
					percent = percent,
					detail = string.format("%d/%d files, %s/%s",
						files_done, total_files,
						format_bytes(bytes_done), format_bytes(total_bytes)),
					eta = speed_str .. "  " .. elapsed_str .. " elapsed" .. (eta_str ~= "" and "  " .. eta_str or ""),
				})
			end
		end
		-- event == 1 is stderr (stats), ignore
	end

	-- Wait for process to finish
	ya.dbg("sisyphus: waiting for rsync to finish")
	local status = child:wait()
	ya.dbg("sisyphus: rsync finished, success=" .. tostring(status and status.success))

	-- Show completion briefly (sync call + async sleep)
	if status and status.success then
		update_demo_progress({
			visible = true,
			title = "Complete!",
			percent = 100,
			detail = "",
		})
		ya.sleep(1.0)
	end

	-- Hide overlay (sync call)
	update_demo_progress({ visible = false })

	return status and status.success, status and not status.success and "rsync failed" or nil
end

-- Get copy/move context: enabled state, selected files, destination, and tab info
local get_copy_context = ya.sync(function()
	local tab = cx.active
	local files = {}

	-- tab.selected is an iterator in yazi 0.4+, use pairs() not ipairs()
	for url in pairs(tab.selected) do
		table.insert(files, tostring(url))
	end

	-- If no selection, use hovered file
	if #files == 0 and tab.current.hovered then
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

		-- Get display names
		local src_name = #ctx.files == 1
			and (ctx.files[1]:match("([^/]+)$") or ctx.files[1])
			or (#ctx.files .. " items")
		local dest_name = ctx.dest:match("([^/]+)$") or ctx.dest

		local success, err = run_rsync_with_progress(args, title, src_name, dest_name, nil)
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

		-- Get display names
		local src_name = #ctx.files == 1
			and (ctx.files[1]:match("([^/]+)$") or ctx.files[1])
			or (#ctx.files .. " items")
		local dest_name = ctx.dest:match("([^/]+)$") or ctx.dest

		local success, err = run_rsync_with_progress(args, title, src_name, dest_name, { "--remove-source-files" })
		if success then
			ya.notify({ title = "sisyphus", content = "Move complete", timeout = 2, level = "info" })
			-- Refresh both panes (source file removed, dest file added)
			refresh_tab(ctx.dest_tab, ctx.dest)
			refresh_tab(ctx.current_tab, ctx.source_cwd)
		else
			ya.notify({ title = "sisyphus", content = "Move failed: " .. tostring(err), timeout = 5, level = "error" })
		end
	elseif action == "progress_demo" then
		run_progress_demo()
	else
		ya.notify({
			title = "sisyphus",
			content = "Commands: toggle, switch, copy, move, progress_demo",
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

	-- Store state reference globally for status badge and overlay access
	SISYPHUS_STATE = state

	-- Register rsync progress badge in status bar (left side, after name)
	Status:children_add(rsync_status_badge, 4000, Status.LEFT)

	-- Register progress overlay as Modal child (renders on top)
	Modal:children_add(ProgressOverlay, 500)
end

return { entry = entry, setup = setup }
