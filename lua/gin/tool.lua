-- The helpers git runs in place of an editor and a password prompt. Each
-- makes a named pipe, asks by a line on standard error, which it shares with
-- git, and waits on the pipe for the answer: `done`, followed by the value
-- for the password prompt, or anything else to give up.

local M = {}

---@class gin.ToolRequest
---@field kind "editor"|"askpass"
---@field pipe string the named pipe to answer on
---@field text string the path of the file to edit, or the prompt to show

-- The pipe is opened for reading and writing at once, so that neither side
-- waits for the other to open it. Nothing would end the wait of a helper
-- whose editor was killed, so it looks after the editor itself.
local WAIT = 'f="%s.$$"; mkfifo -m 600 "$f" && exec 3<>"$f" || exit 1; '
  .. "(while kill -0 %d; do sleep 1; done; echo abort >&3) >/dev/null 2>&1 & w=$!; "
  .. 'printf "\\036gin-%s\\037%%s\\037%%s\\n" "$f" "$t" >&2; exec 2>/dev/null; '
  .. 'IFS= read -r a <&3; rm -f "$f"; kill $w; '

---The value of GIT_EDITOR, a command git hands to a shell with the path of
---the file after it. The pipes are made at `prefix`, for the editor whose
---process is `pid`.
---@param prefix string
---@param pid integer
---@return string
function M.editor(prefix, pid)
  return "sh -c 'case $1 in /*) t=$1;; *) t=$PWD/$1;; esac; "
    .. WAIT:format(prefix, pid, "editor")
    .. '[ "$a" = done ]\' gin-editor'
end

---The script GIT_ASKPASS names. Unlike an editor, git runs it as a file,
---with the prompt as its argument.
---@param prefix string
---@param pid integer
---@return string
function M.askpass(prefix, pid)
  return '#!/bin/sh\nt=$(printf %s "$1" | tr "\\n" " "; echo .); t=${t%.}\n'
    .. WAIT:format(prefix, pid, "askpass")
    .. '\ncase $a in "done "*) printf "%s\\n" "${a#done }";; *) exit 1;; esac\n'
end

-- What the helpers print, which nothing else git prints looks like.
local REQUEST = "\30gin%-(%l+)\31([^\31\n]*)\31([^\n]*)"

---What a helper asks with `line` of git's standard error, and what git had
---printed on that line before; nil for a line of git's own.
---@param line string
---@return gin.ToolRequest?
---@return string? before
function M.parse(line)
  local kind, pipe, text = line:match(REQUEST)
  if not kind then
    return nil
  end
  return { kind = kind, pipe = pipe, text = text }, (line:gsub(REQUEST .. ".*$", ""))
end

---`text`, printed by git, without the lines of the helpers.
---@param text string
---@return string
function M.strip(text)
  return (text:gsub(REQUEST .. "\n?", ""))
end

---`text`, printed by a git whose editor the user made give up, without the
---lines telling them so.
---@param text string
---@return string
function M.strip_abort(text)
  local kept = {}
  for line in text:gmatch("[^\n]+") do
    if
      not line:find("' gin-editor", 1, true)
      and line ~= "Please supply the message using either -m or -F option."
    then
      kept[#kept + 1] = line .. "\n"
    end
  end
  return table.concat(kept)
end

return M
