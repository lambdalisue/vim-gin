-- Answers the git commands vim-gin runs when they ask for an editor or a
-- password in the middle (docs/adr/20261226-answer-gits-editor-and-password-
-- prompts-from-the-running-editor.md).

local draft = require("gin.draft")
local git = require("gin.git")
local tool = require("gin.tool")

local M = {}

-- How long an exiting editor lets git finish once it was answered.
local LEAVE_TIMEOUT = 5000

---One file git waits for to be edited.
---@class gin.Edit
---@field id string
---@field session gin.BridgeSession
---@field pipe string
---@field path string
---@field content string what the buffer shows first
---@field offered string what git wrote in the file
---@field mark? string what starts a comment in the file, for a commit message
---@field cleanup? string commit.cleanup, for a commit message
---@field written? string what was handed back
---@field answered? boolean
---@field bufnr? integer the buffer it is edited in

---One git command running.
---@class gin.BridgeSession
---@field argv string[]
---@field root string
---@field edits gin.Edit[]
---@field asked boolean whether it asked for an editor
---@field aborted boolean whether the user gave up an edit
---@field edit? fun(path: string, text: string): string? edits a file without the user

---@class gin.BridgeState
---@field prefix? string where the helpers make their pipes
---@field count integer the edits asked so far
---@field edits table<string, gin.Edit> those git waits for, by ID
---@field sessions table<gin.BridgeSession, true> the commands running
---@field drafts table<string, { offered: string, message: string }> by worktree root
---@field leaving? boolean the editor is exiting
---@field ended (fun())[] what is to be done after the commands that ended since

---@type table<gin.Host, gin.BridgeState>
local states = setmetatable({}, { __mode = "k" })

---@param host gin.Host
---@return gin.BridgeState
local function state(host)
  if not states[host] then
    states[host] = { count = 0, edits = {}, sessions = {}, drafts = {}, ended = {} }
  end
  return states[host]
end

---Answer `edit`, only once: the pipe is gone after that.
---@param host gin.Host
---@param edit gin.Edit
---@param accept boolean
local function settle(host, edit, accept)
  if edit.answered then
    return
  end
  edit.answered = true
  state(host).edits[edit.id] = nil
  edit.session.aborted = edit.session.aborted or not accept
  host.answer(edit.pipe, accept and "done\n" or "abort\n")
end

---@param gin gin.Api
---@param host gin.Host
---@param edit gin.Edit
local function open(gin, host, edit)
  if edit.answered then
    return
  end
  local ok, opened = pcall(gin.view, "editor", { edit.path }, {
    cwd = edit.session.root,
    opener = "split",
    mods = "botright",
    params = { edit = edit.id },
  })
  if ok then
    edit.session.asked = true
    edit.bufnr = opened
  else
    settle(host, edit, false)
    host.echo(tostring(opened), "ErrorMsg")
  end
end

---@param gin gin.Api
---@param host gin.Host
---@param session gin.BridgeSession
---@param request gin.ToolRequest
local function ask_edit(gin, host, session, request)
  local s = state(host)
  s.count = s.count + 1
  local content = host.read_file(request.text) or ""
  ---@type gin.Edit
  local edit = {
    id = tostring(s.count),
    session = session,
    pipe = request.pipe,
    path = request.text,
    content = content,
    offered = content,
  }
  local edited, text = true, nil
  if session.edit then
    edited, text = pcall(session.edit, edit.path, content)
  end
  if not edited then
    host.echo(tostring(text), "ErrorMsg")
    settle(host, edit, false)
    return
  elseif text then
    local written, err = pcall(host.write_file, edit.path, text)
    if not written then
      host.echo(tostring(err), "ErrorMsg")
    end
    settle(host, edit, written)
    return
  end
  s.edits[edit.id] = edit
  session.edits[#session.edits + 1] = edit
  if not edit.path:find("/COMMIT_EDITMSG$") then
    open(gin, host, edit)
    return
  end
  local argv = { "config", "--get-regexp", "^(core\\.comment(char|string)|commit\\.cleanup)$" }
  gin.git(argv, { cwd = session.root }, function(result)
    edit.mark = "#"
    for name, value in result.stdout:gmatch("([^\n ]+) ([^\n]+)") do
      if name == "commit.cleanup" then
        edit.cleanup = value
      else
        edit.mark = value
      end
    end
    edit.mark = draft.comment_mark(content, edit.mark)
    -- Offered in a comment, which any other cleanup would leave in.
    local whole = not draft.keeps_comments(edit.cleanup)
      and require("gin.view.rewrite").split_message(host, session.root)
    if whole then
      edit.content =
        draft.quote(content, "The message of the commit being split:", whole, edit.mark)
    end
    local kept = s.drafts[session.root]
    if kept and draft.message(content, edit.mark, edit.cleanup) == kept.offered then
      edit.content = draft.restore(edit.content, kept.message, edit.mark, edit.cleanup)
    end
    open(gin, host, edit)
  end)
end

---@param host gin.Host
---@param request gin.ToolRequest
local function ask_password(host, request)
  -- Raised by CTRL-C at the prompt, which gives up as well.
  local ok, value
  if request.text:find("^Username") then
    ok, value = pcall(host.input, request.text, "")
  else
    ok, value = pcall(host.secret, request.text)
  end
  host.answer(request.pipe, ok and value and ("done " .. value .. "\n") or "abort\n")
end

---Keep the message of a commit that failed for the next one, or forget the
---one kept once a commit went through.
---@param host gin.Host
---@param session gin.BridgeSession
---@param code integer
local function keep_draft(host, session, code)
  local drafts = state(host).drafts
  local edit = session.edits[1]
  if not edit or #session.edits > 1 or not edit.mark then
    return
  end
  if code == 0 then
    drafts[session.root] = nil
  elseif edit.written then
    drafts[session.root] = {
      offered = draft.message(edit.offered, edit.mark, edit.cleanup),
      message = draft.message(edit.written, edit.mark, edit.cleanup),
    }
  end
end

---The environment of a git that asks vim-gin; nil where it cannot.
---@param host gin.Host
---@return table<string, string>?
local function environment(host)
  local s = state(host)
  s.prefix = s.prefix or host.tempname()
  if not s.prefix then
    return nil
  end
  local askpass = s.prefix .. ".askpass"
  -- Asked each time: a system may clean its temporary files up under a
  -- long-running editor. Writing it makes the directory of the pipes too.
  if not host.is_file(askpass) then
    host.write_file(askpass, tool.askpass(s.prefix, host.pid()))
    host.set_executable(askpass, true)
  end
  local editor = tool.editor(s.prefix, host.pid())
  return { GIT_EDITOR = editor, GIT_SEQUENCE_EDITOR = editor, GIT_ASKPASS = askpass }
end

---Start git with `argv` as `git.start` does, answering what it asks. Returns
---a function telling whether it asked for an editor, which it ends only
---after.
---@param host gin.Host
---@param argv string[]
---@param opts gin.GitOptions|{ edit?: fun(path: string, text: string): string? }
---@param on_exit fun(result: gin.RunResult, aborted: boolean) `aborted` when the user gave up what git asked for
---@return fun(): boolean asked
function M.start(host, argv, opts, on_exit)
  local gin = require("gin.api").new(function()
    return host
  end)
  local s = state(host)
  ---@type gin.BridgeSession
  local session = {
    argv = argv,
    root = git.cwd(host, opts.cwd),
    edits = {},
    asked = false,
    aborted = false,
    edit = opts.edit,
  }
  local env = environment(host) or {}
  for name, value in pairs(opts.env or {}) do
    env[name] = value
  end
  s.sessions[session] = true
  git.start(host, {}, argv, {
    cwd = opts.cwd,
    color = opts.color,
    stdin = opts.stdin,
    env = env,
    on_stderr = function(line)
      local request, before = tool.parse(line)
      local rest = request and before or line
      if opts.on_stderr and not (request and rest == "") then
        opts.on_stderr(rest)
      end
      if not request then
        return
      end
      if s.leaving then
        host.answer(request.pipe, "abort\n")
      elseif request.kind == "editor" then
        ask_edit(gin, host, session, request)
      else
        ask_password(host, request)
      end
    end,
  }, function(result)
    s.sessions[session] = nil
    for _, edit in ipairs(session.edits) do
      edit.answered = true
      s.edits[edit.id] = nil
    end
    keep_draft(host, session, result.code)
    local stderr = tool.strip(result.stderr)
    if session.aborted then
      stderr = tool.strip_abort(stderr)
    end
    local function finish()
      on_exit({ code = result.code, stdout = result.stdout, stderr = stderr }, session.aborted)
    end
    -- An exiting Vim tells of no other process in here, and a git run and
    -- waited for would hang it.
    if s.leaving then
      s.ended[#s.ended + 1] = finish
    else
      finish()
    end
  end)
  return function()
    return session.asked
  end
end

---The git commands running, as the keys.
---@param host gin.Host
---@return table<gin.BridgeSession, true>
function M.running(host)
  return state(host).sessions
end

---What the git running `command` in the worktree at `root` is at: "work", or
---"edit" while it waits for the user to edit a file; nil when there is none.
---@param host gin.Host
---@param root string
---@param command string such as "rebase"
---@return "work"|"edit"|nil
---@return gin.Edit[] edits those it waits for
function M.at(host, root, command)
  local found, edits = nil, {}
  for session in pairs(M.running(host)) do
    local at_it = false
    for _, word in ipairs(session.argv) do
      -- A pull may be either of what it ends with.
      at_it = at_it or word == command or word == "pull"
    end
    if session.root == root and at_it then
      found = found or "work"
      for _, edit in ipairs(session.edits) do
        if not edit.answered then
          found, edits[#edits + 1] = "edit", edit
        end
      end
    end
  end
  return found, edits
end

---Make git give `edits` up, and close their buffers.
---@param host gin.Host
---@param edits gin.Edit[]
function M.give_up(host, edits)
  for _, edit in ipairs(edits) do
    settle(host, edit, false)
    if edit.bufnr and host.buffer_name(edit.bufnr) then
      host.wipe(edit.bufnr)
    end
  end
end

---What the buffer of the edit `id` shows first.
---@param host gin.Host
---@param id string
---@return string
function M.content(host, id)
  local edit = state(host).edits[id]
  if not edit then
    error("gin: git no longer waits for this buffer", 0)
  end
  return edit.content
end

---Hand `text` back to git as the file of the edit `id`.
---@param host gin.Host
---@param id string
---@param text string
function M.accept(host, id, text)
  local edit = state(host).edits[id]
  if not edit then
    error("gin: git no longer waits for this buffer", 0)
  end
  host.write_file(edit.path, text)
  edit.written = text
  settle(host, edit, true)
  -- git gives the commit up for an empty message, as the user meant it to.
  if edit.mark and draft.message(text, edit.mark, edit.cleanup) == "" then
    edit.session.aborted = true
  end
end

---Make git give the edit `id` up, unless it was accepted.
---@param host gin.Host
---@param id string
function M.abort(host, id)
  local edit = state(host).edits[id]
  if edit then
    settle(host, edit, false)
  end
end

---Tell of a git that ended while the editor exits, and whether there was one.
---@param host gin.Host
---@return boolean
function M.tell(host)
  local finish = table.remove(state(host).ended, 1)
  if finish then
    finish()
  end
  return finish ~= nil
end

---Whether there is one to tell of.
---@param host gin.Host
---@return boolean
function M.has_ended(host)
  return state(host).ended[1] ~= nil
end

---Give up everything git waits for, as the editor exits, and let the git
---commands answered finish: some editors end them as they exit.
---@param host gin.Host
function M.leave(host)
  local s = state(host)
  s.leaving = true
  local asked = {}
  for _, edit in pairs(s.edits) do
    asked[#asked + 1] = edit
  end
  for _, edit in ipairs(asked) do
    settle(host, edit, false)
  end
  while next(M.running(host)) or M.has_ended(host) do
    host.wait(LEAVE_TIMEOUT, function()
      return M.has_ended(host)
    end)
    local ok, told = pcall(M.tell, host)
    if ok and not told then
      return
    end
  end
end

return M
