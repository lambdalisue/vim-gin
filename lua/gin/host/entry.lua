-- What plugin/gin.vim calls: hand the running editor's host and the public
-- API to the core, and show a failure as an error message rather than a
-- traceback.

local host = require("gin.host")
local gin = require("gin")

local M = {}

---@param fn function
local function report(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    host.echo(tostring(err), "ErrorMsg")
  end
end

---@param line string the arguments of :Gin as typed
function M.gin(line)
  report(require("gin.command.bare").command, host, line)
end

---@param line string the arguments of :GinBuffer as typed
---@param bang integer
---@param mods string
function M.gin_buffer(line, bang, mods)
  report(require("gin.command.buffer").command, gin, host, line, { bang = bang == 1, mods = mods })
end

---Open the view of a view command such as :GinStatus.
---@param name string the Ex command
---@param line string its arguments as typed
---@param bang integer
---@param mods string
---@param first integer the first line of the range, 0 without one
---@param last integer
function M.view(name, line, bang, mods, first, last)
  report(require("gin.command.views").run, gin, host, name, line, {
    bang = bang == 1,
    mods = mods,
    first = first > 0 and first or nil,
    last = first > 0 and last or nil,
  })
end

---Change the current directory to the root of the worktree.
---@param scope "cd"|"lcd"|"tcd"
function M.cd(scope)
  report(require("gin.command.cd").run, gin, host, scope)
end

---Fill a gin:// buffer the editor is reading (BufReadCmd).
---@param bufnr integer
---@param name string
function M.read_buffer(bufnr, name)
  report(require("gin.view").read, gin, host, bufnr, name)
end

---Run the action `name` of `bufnr` on its lines `first`..`last`, as a key
---mapped to it asks.
---@param bufnr integer
---@param name string
---@param first integer
---@param last integer
function M.action(bufnr, name, first, last)
  report(require("gin.action").run, gin, host, bufnr, name, first, last, { key = true })
end

---Jump `count` blocks forward or back from the cursor of `bufnr`, as ]] and
---[[ do.
---@param bufnr integer
---@param forward integer 1 for forward, 0 for back
---@param count integer
function M.block(bufnr, forward, count)
  report(require("gin.view").move_block, host, bufnr, forward == 1, count)
end

---The file the vim-gin buffer named `name` shows, or `name` itself when it is
---another buffer or shows no single file.
---@param name string
---@return string
function M.shown_file(name)
  local parsed = name:find("^gin://") and require("gin.bufname").parse(name) or nil
  local path = require("gin.expand").shown(parsed)
  return parsed and path and parsed.root .. "/" .. path or name
end

---The root of the worktree holding `path`, or of the current buffer or
---directory when it is ""; "" outside any worktree.
---@param path string
---@return string
function M.root(path)
  local ok, root = pcall(gin.root, path ~= "" and path or nil)
  return ok and root or ""
end

---Free what is kept for a gin:// buffer being unloaded (BufUnload).
---@param bufnr integer
function M.forget_buffer(bufnr)
  require("gin.view").forget(host, bufnr)
end

---A statusline component. It never fails: any error gives "".
---@param name string
---@return string
function M.component(name)
  local ok, value = pcall(gin.component, name)
  return ok and value or ""
end

---Refresh the components of the current worktree; with `force`, even when
---they were just refreshed.
---@param force integer
function M.touch_components(force)
  pcall(require("gin.component").touch, gin, host, force == 1)
end

---The statusline of the view in the window `winid` as a 'statusline' format, highlighted
---and told the worktree of when `active`, the window of the current
---buffer. It never fails: anything wrong gives the plain one.
---@param winid integer the window drawn
---@param active boolean
---@return string
function M.statusline(winid, active)
  local bufnr = vim.fn.winbufnr(winid)
  local ok, parts = pcall(
    require("gin.statusline").parts,
    host,
    bufnr,
    active and gin or nil,
    vim.fn.line(".", winid)
  )
  local glyph = require("gin.glyph")
  local glyphs_ok, glyphs = pcall(glyph.resolve, host)
  return require("gin.host.common").statusline(
    ok and parts or nil,
    active,
    glyphs_ok and glyphs or glyph.PRESETS[glyph.DEFAULT_PRESET]
  )
end

---Follow the cursor of a gin:// buffer (CursorMoved).
---@param bufnr integer
function M.cursor_moved(bufnr)
  report(require("gin.view").cursor_moved, host, bufnr)
  report(require("gin.view.detail").cursor_moved, gin, host, bufnr)
end

---Make the lines of a gin:// buffer shown in a window wrap after its
---annotation there, as wide as it was last read, and its banner show
---(BufWinEnter).
---@param bufnr integer
function M.buffer_shown(bufnr)
  report(require("gin.host.common").wrap_after_annotation, bufnr, host.list)
  report(require("gin.host.common").show_banner, bufnr, host.list)
end

---Show the detail panel again in a gin:// buffer's window entered
---(BufEnter, WinEnter).
---@param bufnr integer
function M.detail_entered(bufnr)
  report(require("gin.view.detail").entered, gin, host, bufnr)
end

---Close the detail panel of a gin:// buffer whose window or buffer is left
---(WinLeave, BufLeave).
---@param bufnr integer
function M.detail_left(bufnr)
  report(require("gin.view.detail").close, host, bufnr)
end

---Forget whether the detail panel shows in the window `winid`, closed
---(WinClosed).
---@param winid integer
function M.window_closed(winid)
  report(require("gin.view.detail").window_closed, host, winid)
end

---Put the detail panels shown back in place (WinScrolled, VimResized).
function M.windows_scrolled()
  report(require("gin.view.detail").scrolled, gin, host)
end

---Hand what a gin:// buffer to edit holds back to git (BufWriteCmd).
---@param bufnr integer
function M.write_buffer(bufnr)
  report(require("gin.view").write, gin, host, bufnr)
end

---Give up what git still waits for (VimLeavePre): nobody is left to answer.
function M.leave()
  pcall(require("gin.bridge").leave, host)
end

---Put the hunk at line `lnum` of the side pane `side` into the middle pane
---`bufnr` (dp in a side pane).
---@param bufnr integer
---@param side "left"|"right"
---@param lnum integer
function M.diffput(bufnr, side, lnum)
  report(require("gin.view.panes").put, host, bufnr, side, lnum)
end

---The statusline of a pane (w:gin_pane) as a 'statusline' format, highlighted
---when `active`. It never fails.
---@param pane { title: string, about: string, editable: boolean }
---@param active boolean
---@return string
function M.pane_statusline(pane, active)
  local glyph = require("gin.glyph")
  local glyphs_ok, glyphs = pcall(glyph.resolve, host)
  local ok, line = pcall(require("gin.host.common").pane_statusline, {
    title = tostring(pane.title),
    about = tostring(pane.about),
    editable = pane.editable == true or pane.editable == 1,
  }, active, glyphs_ok and glyphs or glyph.PRESETS[glyph.DEFAULT_PRESET])
  return ok and line or " %f%=%l/%L "
end

---Read views again when git changed the repository outside the editor: those
---of the worktree of `bufnr` (BufEnter of a gin:// buffer), or every one when
---`bufnr` is 0 (FocusGained). It runs unasked, so it never reports a failure.
---@param bufnr integer
function M.refresh_buffers(bufnr)
  pcall(require("gin.view").refresh, gin, host, bufnr ~= 0 and bufnr or nil)
end

---Refresh every loaded gin:// buffer (User GinCommandPost).
function M.reload_buffers()
  report(require("gin.view").reload, gin, host)
end

---A failure offers nothing rather than interrupting the command line.
---@param command? gin.CompletedCommand
local function complete(cmdline, cursorpos, command)
  local ok, candidates = pcall(require("gin.command.bare").complete, cmdline, cursorpos, command)
  return host.to_list(ok and candidates or {})
end

function M.complete(_, cmdline, cursorpos)
  return complete(cmdline, cursorpos)
end

function M.complete_buffer(_, cmdline, cursorpos)
  return complete(cmdline, cursorpos, require("gin.command.buffer").COMMAND)
end

function M.complete_view(_, cmdline, cursorpos)
  local command = require("gin.command.views").find(cmdline)
  return command and complete(cmdline, cursorpos, command) or host.to_list({})
end

return M
