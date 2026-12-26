-- gin:// buffers. A view (the `view=` parameter of the buffer name, `buffer`
-- when absent) decides which git command fills the buffer, and what each
-- line stands for.

local ansi = require("gin.ansi")
local args = require("gin.args")
local bufname = require("gin.bufname")
local texts = require("gin.text")
local title = require("gin.view.title")
local worktree = require("gin.worktree")

local M = {}

M.SCHEME = "gin"

-- The views a buffer name may ask for, so that a name never loads an
-- arbitrary module.
local VIEWS = {
  blame = true,
  branch = true,
  buffer = true,
  chaperon = true,
  diff = true,
  edit = true,
  editor = true,
  file = true,
  log = true,
  patch = true,
  reflog = true,
  show = true,
  stash = true,
  status = true,
  tag = true,
  worktree = true,
}

---How a view reads git and makes sense of what it prints.
---@class gin.View
---@field command? string[] git words that precede the user's arguments, such as { "log" }; none for a view with a `source`
---@field filetype string
---@field flags? string[] flags placed after `command`, such as "--color-words"
---@field commits? boolean its entries stand for commits, each naming the commit first, by its full ID
---@field prepare? fun(argv: string[]): string[] the git arguments the user's arguments stand for, by default themselves
---@field fetch? fun(gin: gin.Api, parsed: gin.Bufname, opts: gin.GitOptions, on_exit: fun(result: gin.RunResult, data?: table), host: gin.Host) find out the text by itself, in place of running `command`, with what the view needs to know of it, as the `data` of the read
---@field content? boolean the text is the content of a file, shown as it is, whose line ends are kept in the `data` of the read, as gin.TextEnds
---@field live? boolean it shows the files of the worktree, which change without a trace in the repository, and so is read again whenever it is come back to
---@field tally? fun(meta: gin.ViewMeta, glyphs: gin.Glyphs): string? what the lines read come to, for the statusline
---@field decorate? fun(meta: gin.ViewMeta, host: gin.Host) tell what the lines read stand for, in `entries`, and compute view-specific data from them
---@field actions? table<string, gin.Action> what can be done on its lines, beyond the actions every view has
---@field primary? string the action of <CR>: what a line of the view is most likely there for
---@field secondary? string the action of <S-CR> and <C-CR>: what a line is there for next most often
---@field yank? string the action of yy, and of y in visual mode
---@field detect? fun(meta: gin.ViewMeta): string? a path to take the filetype from, in place of `filetype`
---@field source? fun(host: gin.Host, parsed: gin.Bufname): string the text of the buffer, made by vim-gin rather than by running git
---@field forget? fun(host: gin.Host, parsed: gin.Bufname, bufnr: integer) called when the buffer is unloaded or read no more
---@field modified? fun(host: gin.Host, parsed: gin.Bufname): boolean whether the buffer stands for an edit not handed back yet, after its `source` was read, so that leaving it asks first as for a buffer edited
---@field editable? boolean a buffer to edit and hand back with `write`: read without colors, mapping no keys but `keys`, and never read again by itself, which would lose what is being written
---@field keys? { [1]: string, [2]: string }[] the default keys of an editable buffer, as { lhs, action }, which editing must leave alone
---@field write? fun(gin: gin.Api, host: gin.Host, bufnr: integer, parsed: gin.Bufname) hand what the buffer holds back to git on :w, which a buffer not `editable` holds as read
---@field title? string[] the git words its title names in place of `command`
---@field line_items? boolean each line stands for one thing, so the line under the cursor is highlighted as an entry would be
---@field entries_span_lines? boolean an entry, such as a commit of the log, takes several lines, all highlighted while the cursor is on one
---@field scattered_commits? boolean the lines a commit wrote lie apart, as in an annotation, and are all highlighted while the cursor is on one
---@field marks_heads? boolean a selected commit is highlighted on the first line of its entry alone, as its lines fill the buffer
---@field blocks? fun(meta: gin.ViewMeta): integer[] the first lines of the blocks ]] and [[ move between, in order, as gin.view.block finds them
---@field detail? gin.ViewDetail what the detail panel tells of the entry under the cursor, as gin.view.detail shows it

---What a read left behind for actions to use.
---@class gin.ViewMeta
---@field name string
---@field parsed gin.Bufname
---@field view string
---@field lines string[] the text shown
---@field spans gin.AnsiSpan[] the colors git gave `lines`; a `decorate` that replaces the lines replaces them too
---@field entries (string[]|false)[] per line, the entry it belongs to, the same table on every line of one, as `decorate` set them
---@field data table view-specific data set by `decorate`; its `folds` and `annotations` (per line, { text, style? } chunks shown before it) are shown as gin.Content says, and so is its `banner`, lines of such chunks

---@alias gin.ViewLine integer|string|fun(meta: gin.ViewMeta): integer?

---@class gin.ViewOptions
---@field cwd? string a directory in the worktree to show; by default the current buffer's or directory's
---@field opener? string the command that opens the buffer, `edit` by default
---@field mods? string modifiers for the opener, such as `botright` or `tab`
---@field monochrome? boolean show git's output without colors
---@field filetype? string the filetype of the buffer, the view's own by default
---@field processor? string a command, quoted as for a shell, to show what it makes of git's output instead, such as `delta`
---@field reload? boolean read git again when the buffer is already open
---@field params? table<string, string|true> further view-specific parameters
---@field line? gin.ViewLine the line to put the cursor on once the buffer shows: its number, a Lua pattern the line matches first, or a function finding it in what was read

---The number of the line `line` stands for in `lines`: itself, or the first
---line matching it as a Lua pattern. Nil when no line matches.
---@param lines string[]
---@param line integer|string
---@return integer?
function M.line_of(lines, line)
  if type(line) == "number" then
    return line
  end
  for lnum, text in ipairs(lines) do
    if text:find(line) then
      return lnum
    end
  end
  return nil
end

---The number of the line `line` stands for in the buffer read as `meta`.
---@param meta gin.ViewMeta
---@param line gin.ViewLine
---@return integer?
local function cursor_line(meta, line)
  if type(line) == "function" then
    return line(meta)
  end
  return M.line_of(meta.lines, line)
end

---Per host, per buffer: the generation of the latest read and its result,
---and what it shows highlighted.
---@type table<gin.Host, table<integer, { generation: integer, meta?: gin.ViewMeta, line?: gin.ViewLine, selected?: boolean, commit?: { meta: gin.ViewMeta, id: string } }>>
local states = setmetatable({}, { __mode = "k" })

---@param host gin.Host
---@param bufnr integer
local function state(host, bufnr)
  local per_host = states[host]
  if not per_host then
    per_host = {}
    states[host] = per_host
  end
  local s = per_host[bufnr]
  if not s then
    s = { generation = 0 }
    per_host[bufnr] = s
  end
  return s
end

---@param name string
---@return gin.View
function M.get(name)
  if not VIEWS[name] then
    error("gin: unknown view: " .. tostring(name), 0)
  end
  return require("gin.view." .. name)
end

---The view a parsed vim-gin buffer name asks for.
---@param parsed gin.Bufname
---@return gin.View
local function view_of(parsed)
  local name = parsed.params.view
  return M.get(type(name) == "string" and name or "buffer")
end

---Register a view module `gin.view.{name}`.
---@param name string
function M.register(name)
  VIEWS[name] = true
end

---@param host gin.Host
---@param name string
---@return integer?
local function loaded(host, name)
  for _, buf in ipairs(host.buffers()) do
    if buf.name == name then
      return buf.bufnr
    end
  end
  return nil
end

---The buffer name of `view` showing `argv` with `opts`.
---@param gin gin.Api
---@param host gin.Host
---@param view string
---@param argv string[]
---@param opts gin.ViewOptions
---@return string
function M.name(gin, host, view, argv, opts)
  M.get(view)
  local root = gin.root(opts.cwd)
    or worktree.absolute(opts.cwd or host.cwd(), host.cwd(), host.realpath)
  local params = {}
  for k, v in pairs(opts.params or {}) do
    params[k] = v
  end
  if view ~= "buffer" then
    params.view = view
  end
  if opts.monochrome then
    params.monochrome = true
  end
  if opts.filetype then
    params.filetype = opts.filetype
  end
  if opts.processor then
    params.processor = opts.processor
  end
  return bufname.format({ scheme = M.SCHEME, root = root, params = params, argv = argv })
end

---Open the buffer of `view` showing `argv`. Reading it is left to the editor
---(BufReadCmd), which calls `read`; an open buffer is read again only with
---`opts.reload`, or when what it shows changes without a trace.
---@param gin gin.Api
---@param host gin.Host
---@param view string
---@param argv string[]
---@param opts gin.ViewOptions
---@return integer bufnr
function M.open(gin, host, view, argv, opts)
  local name = M.name(gin, host, view, argv, opts)
  local was_loaded = loaded(host, name) ~= nil
  local bufnr = host.open(name, { opener = opts.opener, mods = opts.mods })
  local again = was_loaded and (opts.reload or M.get(view).live)
  local reading = again or not was_loaded
  if opts.line then
    if reading then
      state(host, bufnr).line = opts.line
    else
      local meta = M.meta(host, bufnr)
      local lnum = meta and cursor_line(meta, opts.line)
      if lnum then
        host.cursor(bufnr, lnum)
      end
    end
  end
  if again then
    M.read(gin, host, bufnr, name)
  end
  return bufnr
end

---The git arguments that fill a buffer of `view`.
---@param view gin.View
---@param user_argv string[]
---@return string[]
local function command_line(view, user_argv)
  local argv = {}
  user_argv = view.prepare and view.prepare(user_argv) or user_argv
  for _, list in ipairs({ view.command or {}, view.flags or {}, user_argv }) do
    for _, word in ipairs(list) do
      argv[#argv + 1] = word
    end
  end
  return argv
end

---The lines of the file git printed as `result` for `view`, with what it
---takes to write them kept in `data`; what is wrong with it instead when
---they are to be edited but would not be written back as they were.
---@param host gin.Host
---@param view gin.View
---@param params table<string, string|true>
---@param text string
---@param data table
---@return string[]? lines
---@return string? wrong
local function file_lines(host, view, params, text, data)
  local read, lines, ends =
    pcall(view.editable and texts.read_whole or texts.read, host, text, params)
  if not read then
    return nil, tostring(lines)
  end
  for key, value in pairs(ends) do
    data[key] = value
  end
  return lines
end

---Run git, and hand what it prints on success through `processor`.
---@param gin gin.Api
---@param host gin.Host
---@param processor string
---@param enc string|true|nil
---@return fun(argv: string[], opts: gin.GitOptions, on_exit: fun(result: gin.RunResult))
local function processed(gin, host, processor, enc)
  local command = args.split(processor)
  return function(argv, opts, on_exit)
    gin.git(argv, opts, function(result)
      if result.code ~= 0 then
        on_exit(result)
        return
      end
      local text = texts.readable(host, result.stdout, enc)
      host.run(command, { cwd = opts.cwd, stdin = text }, on_exit)
    end)
  end
end

---Fill the buffer `bufnr` named `name` with what git prints for it. The read
---is asynchronous; a result is dropped when a newer read started meanwhile,
---or when the buffer no longer holds `name`.
---@param gin gin.Api
---@param host gin.Host
---@param bufnr integer
---@param name string
function M.read(gin, host, bufnr, name)
  local parsed = bufname.parse(name)
  if not parsed or parsed.scheme ~= M.SCHEME then
    error("gin: not a vim-gin buffer: " .. name, 0)
  end
  local view_name = parsed.params.view
  view_name = type(view_name) == "string" and view_name or "buffer"
  local view = M.get(view_name)
  local s = state(host, bufnr)
  s.generation = s.generation + 1
  local generation = s.generation

  local function current()
    return s.generation == generation and host.buffer_name(bufnr) == name
  end

  local color = not parsed.params.monochrome and not view.editable
  local processor = parsed.params.processor
  local run = view.source
      and function(_, _, on_exit)
        on_exit({ code = 0, stdout = view.source(host, parsed), stderr = "" })
      end
    or view.fetch and function(_, opts, on_exit)
      view.fetch(gin, parsed, opts, on_exit, host)
    end
    or type(processor) == "string" and processed(gin, host, processor, parsed.params.enc)
    or gin.git
  ---@cast run fun(argv: string[], opts: gin.GitOptions, on_exit: fun(result: gin.RunResult, data?: table))
  run(command_line(view, parsed.argv), { cwd = parsed.root, color = color }, function(result, data)
    if not current() then
      return
    end
    data = data or {}
    local failed, raw = result.code ~= 0, nil
    if view.content and not failed then
      local wrong
      raw, wrong = file_lines(host, view, parsed.params, result.stdout, data)
      if not raw then
        failed, raw = true, { wrong }
      end
    else
      local text = result.stdout .. (failed and result.stderr or "")
      raw = texts.split(texts.with_newlines(text, parsed.params.ff))
    end
    -- What git says went wrong is not to be edited and handed back.
    local editable = view.editable and not failed
    local lines, spans = raw, {}
    -- An editable buffer holds text to hand back as it is, which git does
    -- not color: what looks like an escape sequence there is the text's.
    if not view.editable and not view.content then
      lines, spans = ansi.parse(raw)
    end
    ---@type gin.ViewMeta
    local meta = {
      name = name,
      parsed = parsed,
      view = view_name,
      lines = lines,
      spans = spans,
      entries = {},
      data = data,
    }
    if view.decorate then
      view.decorate(meta, host)
    end
    -- After it, as the names of files are to be handed back to git.
    if not view.content and not processor then
      local of_diff = meta.data.diff and meta.data.diff.lines
      texts.make_readable(host, meta.lines, meta.spans, parsed.params.enc, function(lnum)
        local line = of_diff and of_diff[lnum]
        if of_diff then
          return line ~= nil and (line.old or line.new) ~= nil
        end
        return meta.data.blame ~= nil or meta.lines[lnum]:find("^[+-]") ~= nil
      end)
    end
    local groups = {}
    local function group_of(style)
      local group = ansi.group(style)
      groups[group] = style
      return group
    end
    local highlights = {}
    for _, span in ipairs(meta.spans) do
      highlights[#highlights + 1] =
        { line = span.line, col = span.col, end_col = span.end_col, group = group_of(span.style) }
    end
    local function grouped(lines_of_chunks)
      local out = {}
      for n, chunks in ipairs(lines_of_chunks) do
        out[n] = {}
        for i, chunk in ipairs(chunks) do
          out[n][i] = { text = chunk.text, group = chunk.style and group_of(chunk.style) or nil }
        end
      end
      return out
    end
    local previous = s.meta
    s.meta = meta
    local filetype = parsed.params.filetype
    local detect = view.detect and view.detect(meta)
    host.render(bufnr, {
      lines = meta.lines,
      title = title.format(view.title or view.command or {}, parsed.argv),
      highlights = highlights,
      groups = groups,
      filetype = type(filetype) == "string" and filetype or (not detect and view.filetype or nil),
      detect = detect or nil,
      folds = meta.data.folds,
      annotations = meta.data.annotations and grouped(meta.data.annotations),
      banner = meta.data.banner and grouped(meta.data.banner),
      editable = editable,
      writable = view.write ~= nil and not view.editable or nil,
      modified = view.modified and view.modified(host, parsed) or nil,
      fresh = not previous,
    })
    -- The mappings stay while the buffer is loaded; an unload forgets the
    -- previous read, so they are made again after it.
    -- An editable buffer maps only the keys it names, as its text is there
    -- to be edited, but all its actions are there for the user to map.
    if not previous then
      local keys = view.editable and (view.keys or {})
        or require("gin.action").keys(view, host.vertical())
      host.define_actions(bufnr, require("gin.action").names(view), {
        view = view_name,
        keys = keys,
        motions = require("gin.view.block").keys(view),
      })
    end
    host.action_names(bufnr, require("gin.action").names(view, meta))
    -- What it told of may be gone from what was read. After the mappings,
    -- as it names the key that hides it.
    require("gin.view.detail").reread(gin, host, bufnr)
    if s.line then
      local lnum = cursor_line(meta, s.line)
      if lnum then
        host.cursor(bufnr, lnum)
      end
      s.line = nil
    end
    if view.content then
      host.update_diff(bufnr)
    end
    M.cursor_moved(host, bufnr)
    M.show_selected(host, bufnr)
  end)
end

-- What git draws the graph of the log with, apart from the nodes.
local GRAPH = { "|", "/", "\\", "_" }

---Whether `line` holds nothing but the graph.
---@param line string
---@return boolean
local function graph_only(line)
  for _, symbol in ipairs(GRAPH) do
    line = line:gsub("%" .. symbol, "")
  end
  return not line:find("%S")
end

---The commit `entry` of `view` stands for, or nil.
---@param view gin.View
---@param entry string[]|false|nil
---@return string?
local function commit_of(view, entry)
  return view.commits and entry and entry[1] or nil
end

---Show which lines of `bufnr` stand for a selected commit, the lines of the
---graph alone aside, and, in a view that can select, put the selected glyph in
---the column before the first line of each.
---@param host gin.Host
---@param bufnr integer
function M.show_selected(host, bufnr)
  local meta = M.meta(host, bufnr)
  if not meta then
    return
  end
  local view = view_of(meta.parsed)
  if view.editable then
    return
  end
  local selected = {}
  for _, id in ipairs(require("gin.selection").list(host, meta.parsed.root)) do
    selected[id] = true
  end
  local lnums, firsts, last = {}, {}, nil
  for lnum, entry in ipairs(meta.entries) do
    local id = commit_of(view, entry)
    if id and selected[id] and not graph_only(meta.lines[lnum]) then
      if entry ~= last then
        firsts[#firsts + 1] = lnum
      end
      if entry ~= last or not view.marks_heads then
        lnums[#lnums + 1] = lnum
      end
      last = entry
    end
  end
  local text = require("gin.glyph").resolve(host).selected
  -- The column is there with nothing selected too, so that selecting moves
  -- no text.
  local column = view.actions
      and view.actions.select
      and text ~= ""
      and { lnums = firsts, text = text }
    or nil
  local s = state(host, bufnr)
  -- A view that never showed a selection need not be told there is none.
  if #lnums > 0 or column or s.selected then
    host.highlight_selected(bufnr, lnums, column)
  end
  s.selected = #lnums > 0 or column ~= nil
end

---Show the selection again in every loaded view of the worktree at `root`.
---@param host gin.Host
---@param root string
function M.show_selected_of(host, root)
  for _, buf in ipairs(host.buffers()) do
    local meta = M.meta(host, buf.bufnr)
    if meta and meta.parsed.root == root then
      M.show_selected(host, buf.bufnr)
    end
  end
end

---Highlight every line written by the commit of the line under the cursor
---of `bufnr`, in a view where those lines lie apart.
---@param host gin.Host
---@param bufnr integer
---@param meta gin.ViewMeta
local function highlight_commit(host, bufnr, meta)
  local lnum = host.line(bufnr)
  local view = view_of(meta.parsed)
  local id = lnum and commit_of(view, meta.entries[lnum])
  local s = state(host, bufnr)
  local shown = s.commit
  -- Moving within the lines of one commit is the common case: go through
  -- the whole buffer again only when the commit, or the read, is another.
  if shown and shown.meta == meta and shown.id == id then
    return
  end
  if not id and not shown then
    return
  end
  local lnums = {}
  if id then
    for l, e in ipairs(meta.entries) do
      if commit_of(view, e) == id then
        lnums[#lnums + 1] = l
      end
    end
  end
  host.highlight_commit(bufnr, lnums)
  s.commit = id and { meta = meta, id = id } or nil
end

---Highlight the lines of the entry under the cursor of `bufnr`, in a view
---whose entries span lines.
---@param host gin.Host
---@param bufnr integer
function M.cursor_moved(host, bufnr)
  local meta = M.meta(host, bufnr)
  if meta and M.get(meta.view).scattered_commits then
    highlight_commit(host, bufnr, meta)
    return
  end
  if meta and M.get(meta.view).line_items then
    local lnum = host.line(bufnr)
    if lnum then
      host.highlight_lines(bufnr, lnum, lnum)
    end
    return
  end
  if not meta or not M.get(meta.view).entries_span_lines then
    return
  end
  local entries = meta.entries
  local lnum = host.line(bufnr)
  local entry = lnum and entries[lnum]
  if not entry then
    host.highlight_lines(bufnr)
    return
  end
  local first, last = lnum, lnum
  while first > 1 and entries[first - 1] == entry do
    first = first - 1
  end
  while entries[last + 1] == entry do
    last = last + 1
  end
  -- The graph may go on below an entry, before the next one starts.
  while last > first and graph_only(meta.lines[last]) do
    last = last - 1
  end
  if lnum > last then
    host.highlight_lines(bufnr)
    return
  end
  host.highlight_lines(bufnr, first, last)
end

---Jump to the first line of the block `count` blocks from the cursor of
---`bufnr`, forward or back, as ]] and [[ do; with no block that way, or in
---a view of none, the cursor stays.
---@param host gin.Host
---@param bufnr integer
---@param forward boolean
---@param count integer
function M.move_block(host, bufnr, forward, count)
  local meta = M.meta(host, bufnr)
  if not meta then
    return
  end
  local blocks = M.get(meta.view).blocks
  local lnum = blocks and host.line(bufnr)
  if not blocks or not lnum then
    return
  end
  local target = require("gin.view.block").target(blocks(meta), lnum, count, forward)
  if target then
    host.jump(bufnr, target)
  end
end

---What the latest read of `bufnr` left behind, or nil before it finished.
---@param host gin.Host
---@param bufnr integer
---@return gin.ViewMeta?
function M.meta(host, bufnr)
  local per_host = states[host]
  local s = per_host and per_host[bufnr]
  if not s or not s.meta or host.buffer_name(bufnr) ~= s.meta.name then
    return nil
  end
  return s.meta
end

---Drop what is kept for `bufnr`, as when the buffer is unloaded: its text
---and line metadata are freed, and a read still running for it is ignored.
---@param host gin.Host
---@param bufnr integer
function M.forget(host, bufnr)
  local per_host = states[host]
  local s = per_host and per_host[bufnr]
  if s then
    local parsed = s.meta and s.meta.parsed
    s.generation = s.generation + 1
    per_host[bufnr] = nil
    local view = parsed and view_of(parsed)
    if parsed and view and view.forget then
      view.forget(host, parsed, bufnr)
    end
  end
  if per_host then
    require("gin.view.detail").forget(host, bufnr)
  end
end

---Read every loaded vim-gin buffer again, as a git command may have changed
---what they show.
---@param gin gin.Api
---@param host gin.Host
function M.reload(gin, host)
  for _, buf in ipairs(host.buffers()) do
    local parsed = bufname.parse(buf.name)
    if parsed and parsed.scheme == M.SCHEME and not view_of(parsed).editable then
      M.read(gin, host, buf.bufnr, buf.name)
    end
  end
end

---Hand what `bufnr` holds back to git, as :w does in a buffer to edit.
---@param gin gin.Api
---@param host gin.Host
---@param bufnr integer
function M.write(gin, host, bufnr)
  local name = host.buffer_name(bufnr)
  local parsed = name and bufname.parse(name)
  if not parsed or parsed.scheme ~= M.SCHEME or not view_of(parsed).write then
    error("gin: this buffer is not to be written", 0)
  end
  view_of(parsed).write(gin, host, bufnr, parsed)
end

---Per host, per worktree root: what `refresh` last saw of the repository.
---@type table<gin.Host, table<string, string>>
local seen = setmetatable({}, { __mode = "k" })

---Read the views of the worktree of `bufnr`, or of every worktree, again when
---git ran outside the editor meanwhile, as in a terminal: those showing the
---repository when a ref or the index moved, and those showing the files of
---the worktree in any case. A raw buffer is left alone, as its command may do
---anything when run again.
---@param gin gin.Api
---@param host gin.Host
---@param bufnr? integer
function M.refresh(gin, host, bufnr)
  local only
  if bufnr then
    local parsed = bufname.parse(host.buffer_name(bufnr) or "")
    if not parsed then
      return
    end
    only = parsed.root
  end
  local settled = {}
  for _, buf in ipairs(host.buffers()) do
    local parsed = bufname.parse(buf.name)
    -- One still being read shows what there is now as it is.
    if parsed and M.meta(host, buf.bufnr) and (not only or parsed.root == only) then
      local view = view_of(parsed)
      if view.live then
        M.read(gin, host, buf.bufnr, buf.name)
      elseif not view.editable and (parsed.params.view or "buffer") ~= "buffer" then
        settled[parsed.root] = settled[parsed.root] or {}
        table.insert(settled[parsed.root], buf)
      end
    end
  end
  seen[host] = seen[host] or {}
  for root, bufs in pairs(settled) do
    local told, waiting = {}, 2
    local function ask(i, argv)
      gin.git(argv, { cwd = root }, function(result)
        told[i] = result.code == 0 and result.stdout or ""
        waiting = waiting - 1
        if waiting > 0 then
          return
        end
        local now = table.concat(told, "\0")
        local before = seen[host][root]
        seen[host][root] = now
        if before == now then
          return
        end
        for _, buf in ipairs(bufs) do
          if host.buffer_name(buf.bufnr) == buf.name then
            M.read(gin, host, buf.bufnr, buf.name)
          end
        end
      end)
    end
    ask(1, { "status", "--porcelain=v2", "--branch", "--untracked-files=no" })
    ask(2, { "for-each-ref", "--format=%(objectname) %(refname)" })
  end
end

M.OPTIONS = {
  opener = "value",
  monochrome = "flag",
  filetype = "value",
  processor = "value",
  worktree = "value",
  enc = "value",
  encoding = "value",
  ff = "value",
  fileformat = "value",
}

---Open `view` for the arguments of its Ex command as typed.
---@param gin gin.Api
---@param host gin.Host
---@param view string
---@param words string[]
---@param opts { bang?: boolean, mods?: string, options?: table<string, "flag"|"value"> }
---@return integer bufnr
function M.command(gin, host, view, words, opts)
  local options, rest = args.parse(words)
  args.validate(options, opts.options or M.OPTIONS)
  local opener = options.opener
  local filetype = options.filetype
  local processor = options.processor
  local dir = options.worktree
  return M.open(gin, host, view, rest, {
    opener = type(opener) == "string" and opener or nil,
    filetype = type(filetype) == "string" and filetype or nil,
    processor = type(processor) == "string" and processor or nil,
    monochrome = options.monochrome ~= nil,
    cwd = type(dir) == "string" and dir or nil,
    params = texts.params(host, options),
    mods = opts.mods,
    reload = opts.bang,
  })
end

return M
