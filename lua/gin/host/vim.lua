local common = require("gin.host.common")

---@class gin.VimHost: gin.Host
local M = {
  name = "vim",
  detail_footer = false,
  cwd = common.cwd,
  bufname = common.bufname,
  realpath = common.realpath,
  is_dir = common.is_dir,
  is_file = common.is_file,
  buffers = common.buffers,
  buffer_name = common.buffer_name,
  confirm = common.confirm,
  yank = common.yank,
  browser = common.browser,
  cd = common.cd,
  mark_saved = common.mark_saved,
  secret = common.secret,
  tempname = common.tempname,
  pid = common.pid,
  answer = common.answer,
  read_file = common.read_file,
  write_file = common.write_file,
  set_executable = common.set_executable,
  delete_file = common.delete_file,
  executable = common.executable,
  is_link = common.is_link,
  misread = common.misread,
  iconv = common.iconv,
  wipe = common.wipe,
  vertical = common.vertical,
  width = common.width,
  setting = common.setting,
}

function M.input(prompt, completion, text)
  return common.input(prompt, completion, M.to_list, text)
end

function M.leave(bufnr, previous)
  common.leave(bufnr, previous, M.list)
end

function M.open_panes(left, middle, right, mappings)
  return common.open_panes(left, middle, right, mappings, vim.dict)
end

function M.close_tab(bufnr, back)
  common.close_tab(bufnr, back, M.list)
end

function M.update_diff(bufnr)
  common.update_diff(bufnr, M.list)
end

function M.setting_list(name)
  return common.setting_list(name, M.list)
end

function M.setting_dict(name)
  return common.setting_dict(name, M.list)
end

-- The text property type of an uncolored part of an annotation.
local ANNOTATION = "GinAnnotation"

---@param index integer
---@return string?
local function terminal_color(index)
  local colors = M.list(vim.eval("get(g:, 'terminal_ansi_colors', [])"))
  return colors[index + 1]
end

---@param name string
---@param style gin.AnsiStyle
local function define(name, style)
  local hl = common.highlight(style, terminal_color)
  local attrs = #hl.attrs > 0 and table.concat(hl.attrs, ",") or "NONE"
  local parts = { "highlight", name, "cterm=" .. attrs, "gui=" .. attrs }
  if hl.ctermfg then
    parts[#parts + 1] = "ctermfg=" .. hl.ctermfg
  end
  if hl.ctermbg then
    parts[#parts + 1] = "ctermbg=" .. hl.ctermbg
  end
  if hl.guifg then
    parts[#parts + 1] = "guifg=" .. hl.guifg
  end
  if hl.guibg then
    parts[#parts + 1] = "guibg=" .. hl.guibg
  end
  vim.command(table.concat(parts, " "))
  if vim.fn.empty(vim.fn.prop_type_get(name)) == 1 then
    vim.fn.prop_type_add(name, vim.dict({ highlight = name }))
  end
end

---`text` as Vim holds it: it ends a string from Lua at a NUL, and keeps one in
---a line as a newline.
---@param text string
---@return string
local function held(text)
  return (text:gsub("%z", "\n"))
end

function M.render(bufnr, content)
  local restore = common.keep_views(bufnr, M.list, content.fresh)
  local closed = content.folds and common.closed_folds(bufnr, M.list)
  local lines = #content.lines > 0 and content.lines or { "" }
  local old = vim.fn.len(vim.fn.getbufline(bufnr, 1, "$"))
  vim.fn.setbufvar(bufnr, "&modifiable", 1)
  common.without_undo(bufnr, function()
    local texts = {}
    for i, line in ipairs(lines) do
      texts[i] = held(line)
    end
    vim.fn.setbufline(bufnr, 1, vim.list(texts))
    if old > #lines then
      vim.fn.deletebufline(bufnr, #lines + 1, "$")
    end
  end)
  vim.fn.prop_clear(1, #lines, vim.dict({ bufnr = bufnr }))
  for name, style in pairs(content.groups) do
    define(name, style)
  end
  for _, mark in ipairs(content.highlights) do
    vim.fn.prop_add(
      mark.line,
      mark.col,
      vim.dict({ end_col = mark.end_col, type = mark.group, bufnr = bufnr })
    )
  end
  if
    (content.annotations or content.banner)
    and vim.fn.empty(vim.fn.prop_type_get(ANNOTATION)) == 1
  then
    vim.fn.prop_type_add(ANNOTATION, vim.dict({}))
  end
  local padded, width = common.pad_annotations(content.annotations or {})
  for lnum, chunks in ipairs(padded) do
    -- Virtual texts at one column show in the order they were added.
    for _, chunk in ipairs(chunks) do
      if chunk.text ~= "" then
        vim.fn.prop_add(
          lnum,
          1,
          vim.dict({ type = chunk.group or ANNOTATION, text = chunk.text, bufnr = bufnr })
        )
      end
    end
  end
  -- One property makes one line of a single color, so only its first chunk
  -- lends one.
  for _, chunks in ipairs(content.banner or {}) do
    local text = ""
    for _, chunk in ipairs(chunks) do
      text = text .. chunk.text
    end
    vim.fn.prop_add(
      1,
      0,
      vim.dict({
        type = chunks[1].group or ANNOTATION,
        text = text,
        text_align = "above",
        bufnr = bufnr,
      })
    )
  end
  local filetype = content.filetype
    or (content.detect and common.detect_filetype(bufnr, content.detect, M.list))
    or "gin-file"
  common.finish(
    bufnr,
    filetype,
    content.title,
    content.editable,
    content.fresh,
    content.writable,
    content.modified
  )
  if content.folds then
    common.folds(bufnr, content.folds, M.list, closed or nil)
  end
  if #padded > 0 then
    common.wrap_after_annotation(bufnr, M.list, width)
  end
  restore()
end

-- What is told of jobs that ended, until a timer or the exit of Vim does.
---@type table<integer, fun()>
local untold = {}
local last_id = 0

---Call `fn` outside of any callback of a job: Vim may tell nothing of a job
---started and waited for within one.
---@param fn fun()
local function tell_later(fn)
  last_id = last_id + 1
  local id = last_id
  untold[id] = fn
  M.defer(0, function()
    local told = untold[id]
    untold[id] = nil
    if told then
      told()
    end
  end)
end

local function is_exiting()
  return vim.fn.eval("v:exiting is v:null") ~= 1
end

function M.run(argv, opts, on_exit)
  -- Through a file, as a NUL that comes to a callback is a newline there.
  local stdout_file = vim.fn.tempname()
  -- A system may clean the directory up under a long-running editor, and
  -- a job with no file to write to never ends.
  vim.fn.mkdir(vim.fn.fnamemodify(stdout_file, ":h"), "p", 448)
  local stderr = {}
  local code, closed, stdin_file
  local feed, flush
  if opts.on_stderr then
    feed, flush = common.line_splitter(opts.on_stderr)
  end
  local function finish()
    -- exit_cb may come before the last output is read, so the result is
    -- complete only once the channel has closed as well.
    if code ~= nil and closed then
      if flush then
        flush()
      end
      if stdin_file then
        vim.fn.delete(stdin_file)
      end
      local stdout = common.read_file(stdout_file)
      if not stdout and code == 0 then
        code = -1
        stderr[#stderr + 1] =
          "gin: what the program printed was lost with Vim's temporary directory\n"
      end
      vim.fn.delete(stdout_file)
      local result = { code = code, stdout = stdout or "", stderr = table.concat(stderr) }
      if is_exiting() then
        on_exit(result)
      else
        tell_later(function()
          on_exit(result)
        end)
      end
    end
  end
  local job_opts = {
    in_io = "null",
    out_io = "file",
    out_name = stdout_file,
    err_mode = "raw",
    err_cb = function(_, msg)
      stderr[#stderr + 1] = msg
      if feed then
        feed(msg)
      end
    end,
    exit_cb = function(_, status)
      code = status
      finish()
    end,
    close_cb = function()
      closed = true
      finish()
    end,
  }
  if opts.cwd then
    -- job_start rejects a missing directory with E475 and never calls back.
    if vim.fn.isdirectory(opts.cwd) ~= 1 then
      tell_later(function()
        on_exit({ code = -1, stdout = "", stderr = "gin: no such directory: " .. opts.cwd })
      end)
      return
    end
    job_opts.cwd = opts.cwd
  end
  if opts.env then
    job_opts.env = vim.dict(opts.env)
  end
  if opts.stdin then
    -- From a file rather than a pipe: writing to the pipe needs the job,
    -- which cannot cross into Lua.
    stdin_file = vim.fn.tempname()
    common.write_file(stdin_file, opts.stdin)
    job_opts.in_io = "file"
    job_opts.in_name = stdin_file
  end
  -- The returned job cannot cross into Lua (it arrives as nil), so a command
  -- that fails to start is reported through exit_cb like any other failure.
  vim.fn.job_start(vim.list(argv), vim.dict(job_opts))
end

function M.wait(timeout, cond)
  local start = vim.fn.reltime()
  -- Vim runs no timers any more as it exits.
  local id, tell = next(untold)
  while id and tell and is_exiting() do
    untold[id] = nil
    tell()
    id, tell = next(untold)
  end
  while not cond() do
    if vim.fn.reltimefloat(vim.fn.reltime(start)) * 1000 >= timeout then
      return false
    end
    vim.command("sleep 10m")
  end
  return true
end

function M.echo(text, hl)
  vim.command("echohl " .. (hl or "None"))
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    vim.command("echomsg " .. vim.fn.string((line:gsub("%z", "^@"))))
  end
  vim.command("echohl None")
end

function M.doautocmd(event)
  if vim.fn.exists("#User#" .. event) == 1 then
    vim.command("doautocmd <nomodeline> User " .. event)
  end
end

function M.now()
  return vim.fn.reltimefloat(vim.fn.reltime()) * 1000
end

function M.defer(ms, fn)
  return vim.fn.timer_start(ms, function()
    fn()
  end)
end

function M.cancel(timer)
  vim.fn.timer_stop(timer)
end

function M.list(value)
  if type(value) == "table" then
    return value
  end
  local items = {}
  for item in value() do
    items[#items + 1] = item
  end
  return items
end

function M.to_list(items)
  return vim.list(items)
end

function M.action_names(bufnr, names)
  vim.fn.setbufvar(bufnr, "gin_actions", M.to_list(names))
end

-- The longest path the system takes. Vim reads no buffer of a longer name,
-- without a word.
local LONGEST = vim.fn.has("mac") == 1 and 1024 or 4096

function M.open(name, opts)
  if #name >= LONGEST then
    error("gin: the arguments are too long for the name of a buffer in Vim", 0)
  end
  return common.open(name, opts)
end

function M.define_actions(bufnr, names, defaults)
  common.define_actions(bufnr, names, defaults, M.list)
end

function M.keymaps()
  return common.keymaps(M.list)
end

function M.cursor(bufnr, lnum)
  common.cursor(bufnr, lnum, M.list)
end

function M.jump(bufnr, lnum)
  common.jump(bufnr, lnum)
end

function M.window(bufnr)
  return common.window_geometry(bufnr, M.list)
end

function M.line(bufnr)
  return common.line(bufnr, M.list)
end

function M.lines(bufnr)
  return common.lines(bufnr, M.list)
end

M.redraw_statusline = common.redraw_statusline

function M.replace_lines(bufnr, first, last, lines)
  common.replace_lines(bufnr, first, last, lines, M.to_list, M.list)
end

-- Per buffer, the popup of its detail panel.
---@type table<integer, integer>
local details = {}

function M.open_detail(bufnr, panel)
  local lines = {}
  for i, line in ipairs(panel.lines) do
    local parts, props, col = {}, {}, 1
    for j, chunk in ipairs(line) do
      if vim.fn.empty(vim.fn.prop_type_get(chunk.group)) == 1 then
        vim.fn.prop_type_add(chunk.group, vim.dict({ highlight = chunk.group }))
      end
      if chunk.text ~= "" then
        props[#props + 1] = vim.dict({ col = col, length = #chunk.text, type = chunk.group })
      end
      parts[j] = chunk.text
      col = col + #chunk.text
    end
    lines[i] = vim.dict({ text = held(table.concat(parts)), props = vim.list(props) })
  end
  local top = M.list(vim.fn.win_screenpos(panel.window))
  local place = {
    line = top[1] + panel.row,
    col = top[2] + panel.col,
    minwidth = panel.width - 2,
    maxwidth = panel.width - 2,
    minheight = panel.height - 2,
    maxheight = panel.height - 2,
  }
  -- Vim takes the sides first, then the corners, each from the top on.
  local b = panel.border
  local borderchars = vim.list({ b[2], b[4], b[6], b[8], b[1], b[3], b[5], b[7] })
  local id = details[bufnr]
  if id and vim.fn.empty(vim.fn.popup_getpos(id)) == 0 then
    vim.fn.popup_settext(id, vim.list(lines))
    vim.fn.popup_move(id, vim.dict(place))
    vim.fn.popup_setoptions(id, vim.dict({ borderchars = borderchars }))
    return
  end
  place.pos = "topleft"
  place.border = vim.list({ 1, 1, 1, 1 })
  place.padding = vim.list({ 0, 0, 0, 0 })
  place.highlight = "GinDetailBody"
  place.borderhighlight = vim.list({ "GinDetailBorder" })
  place.wrap = false
  place.borderchars = borderchars
  place.scrollbar = false
  place.fixed = true
  place.zindex = 50
  details[bufnr] = vim.fn.popup_create(vim.list(lines), vim.dict(place))
end

function M.close_detail(bufnr)
  local id = details[bufnr]
  details[bufnr] = nil
  if id then
    vim.fn.popup_close(id)
  end
end

-- The text property type of the room made for the detail panel.
local ROOM = "GinDetailRoom"

function M.detail_padding(bufnr, room)
  if vim.fn.empty(vim.fn.prop_type_get(ROOM)) == 1 then
    vim.fn.prop_type_add(ROOM, vim.dict({}))
  end
  vim.fn.prop_remove(vim.dict({ type = ROOM, bufnr = bufnr, all = true }))
  if not room then
    return
  end
  local rows = room.above or room.below
  if rows then
    -- A virtual text of its own for each row, as one never takes more.
    local lnum = room.above and 1 or M.list(vim.fn.getbufinfo(bufnr))[1].linecount
    local align = room.above and "above" or "below"
    for _ = 1, rows do
      vim.fn.prop_add(
        lnum,
        0,
        vim.dict({ type = ROOM, bufnr = bufnr, text = " ", text_align = align })
      )
    end
  elseif room.right then
    local pad = (" "):rep(room.right)
    for i, text in ipairs(M.list(vim.fn.getbufline(bufnr, 1, "$"))) do
      vim.fn.prop_add(i, #text + 1, vim.dict({ type = ROOM, bufnr = bufnr, text = pad }))
    end
  end
end

function M.detail_keep(winid, room)
  common.detail_keep(winid, room, M.list)
end

-- Text properties highlight only the text, while the line highlight of a
-- sign spans the window, as the cursor line does. Each highlight is a sign
-- group, with a sign of the same name.

---Highlight `lnums` of `bufnr` whole as `group`, in place of the lines it
---highlighted before.
---@param bufnr integer
---@param group string
---@param lnums integer[]
---@param priority? integer
local function sign_lines(bufnr, group, lnums, priority)
  vim.fn.sign_unplace(group, vim.dict({ buffer = bufnr }))
  if #lnums == 0 then
    return
  end
  if vim.fn.empty(vim.fn.sign_getdefined(group)) == 1 then
    vim.fn.sign_define(group, vim.dict({ linehl = group }))
  end
  -- A sign shows the sign column even with no text to put there.
  for _, winid in ipairs(M.list(vim.fn.win_findbuf(bufnr))) do
    vim.fn.win_execute(winid, "setlocal signcolumn=no")
  end
  -- From the last, as Vim looks for the place of each from the first sign on.
  for i = #lnums, 1, -1 do
    vim.fn.sign_place(
      0,
      group,
      group,
      bufnr,
      vim.dict({ lnum = lnums[i], priority = priority or 10 })
    )
  end
end

-- How many lines more than a window shows are highlighted at least, as
-- placing a sign takes long enough to feel for the lines of a large diff.
local MARGIN = 200

---Per buffer: the lines highlighted, of which text.
---@type table<integer, string>
local highlighted = {}

function M.highlight_lines(bufnr, first, last)
  local shown = first and M.list(vim.fn.win_findbuf(bufnr)) or {}
  local winid = shown[1]
  for _, other in ipairs(shown) do
    winid = other == vim.fn.win_getid() and other or winid
  end
  if winid then
    local top, bottom = vim.fn.line("w0", winid), vim.fn.line("w$", winid)
    first = math.max(first, (math.floor(top / MARGIN) - 1) * MARGIN)
    last = math.min(last, (math.ceil(bottom / MARGIN) + 1) * MARGIN)
  end
  local key = ("%s:%s:%s"):format(first, last, vim.fn.getbufvar(bufnr, "changedtick"))
  if highlighted[bufnr] == key then
    return
  end
  highlighted[bufnr] = key
  local lnums = {}
  for lnum = first or 1, last or 0 do
    lnums[#lnums + 1] = lnum
  end
  sign_lines(bufnr, "GinCursorEntry", lnums)
end

-- The text property types of the selection column: the glyph, and the blank of
-- the lines with none.
local SELECTED_SIGN, SELECTED_COLUMN = "GinSelectedSign", "GinSelectedColumn"

function M.highlight_selected(bufnr, lnums, column)
  -- Above the cursor entry and the cursor commit, placed with the default,
  -- so that the line under the cursor shows as selected.
  sign_lines(bufnr, "GinSelected", lnums, 11)
  for _, name in ipairs({ SELECTED_SIGN, SELECTED_COLUMN }) do
    if vim.fn.empty(vim.fn.prop_type_get(name)) == 1 then
      -- Virtual texts at one column show the one of the higher priority
      -- first: above the annotations, which have none, so that they come
      -- after the column.
      local props = { priority = 1, highlight = name == SELECTED_SIGN and name or nil }
      vim.fn.prop_type_add(name, vim.dict(props))
    end
    vim.fn.prop_remove(vim.dict({ type = name, bufnr = bufnr, all = true }))
  end
  local count = M.list(vim.fn.getbufinfo(bufnr))[1].linecount
  for lnum, chunk in pairs(common.selected_column(bufnr, count, column, M.list)) do
    local name = chunk.group and SELECTED_SIGN or SELECTED_COLUMN
    vim.fn.prop_add(lnum, 1, vim.dict({ type = name, bufnr = bufnr, text = chunk.text }))
  end
end

function M.highlight_commit(bufnr, lnums)
  sign_lines(bufnr, "GinCursorCommit", lnums)
end

return M
