local h = dofile("test/host/helper.lua")
local host = require("gin.host")

local function run(argv, opts)
  local result
  host.run(argv, opts or {}, function(r)
    result = r
  end)
  h.truthy(
    host.wait(5000, function()
      return result ~= nil
    end),
    "the process did not finish"
  )
  return result
end

return {
  {
    "selects the implementation for the running editor",
    function()
      h.eq(vim.api and "nvim" or "vim", host.name)
    end,
  },
  {
    "run reports stdout, stderr and the exit code separately",
    function()
      local r = run({ "sh", "-c", "printf out; printf err >&2; exit 3" })
      h.eq({ code = 3, stdout = "out", stderr = "err" }, r)
    end,
  },
  {
    "run keeps output that spans several lines and chunks",
    function()
      local r = run({ "sh", "-c", "seq 1 20000" })
      h.eq(0, r.code)
      local lines = 0
      for _ in r.stdout:gmatch("[^\n]+\n") do
        lines = lines + 1
      end
      h.eq(20000, lines)
    end,
  },
  {
    "run starts the process in the given directory",
    function()
      local dir = h.tempdir()
      local r = run({ "pwd", "-P" }, { cwd = dir })
      h.eq(dir .. "\n", r.stdout)
    end,
  },
  {
    "run adds env to the environment the process inherits",
    function()
      vim.fn.setenv("GIN_INHERITED", "kept")
      local r = run({ "sh", "-c", 'printf \'%s %s\' "$GIN_ADDED" "$GIN_INHERITED"' }, {
        env = { GIN_ADDED = "added" },
      })
      h.eq("added kept", r.stdout)
    end,
  },
  {
    "run hands stdin to the process, however long",
    function()
      local text = ("line of input\n"):rep(20000)
      local r = run({ "sh", "-c", "wc -c" }, { stdin = text })
      h.eq(0, r.code)
      h.eq(#text, tonumber((r.stdout:gsub("%s", ""))))
      h.eq({ code = 0, stdout = "a\nb", stderr = "" }, run({ "cat" }, { stdin = "a\nb" }))
    end,
  },
  {
    "run hands each line of stderr over as it is printed, before the process ends",
    function()
      local lines = {}
      local result
      host.run({ "sh", "-c", "printf 'one\\ntw' >&2; sleep 0.2; printf 'o\\nthree' >&2; read _" }, {
        stdin = "go\n",
        on_stderr = function(line)
          lines[#lines + 1] = line
        end,
      }, function(r)
        result = r
      end)
      h.truthy(
        host.wait(5000, function()
          return #lines >= 1
        end),
        "no line before the end"
      )
      h.eq({ "one" }, lines)
      h.truthy(
        host.wait(5000, function()
          return result ~= nil
        end),
        "the process did not finish"
      )
      h.eq({ "one", "two", "three" }, lines)
      h.eq("one\ntwo\nthree", result.stderr)
    end,
  },
  {
    "run gives a process no stdin unless asked, so that reading it ends at once",
    function()
      h.eq({ code = 0, stdout = "", stderr = "" }, run({ "cat" }))
    end,
  },
  {
    "run reports a command that cannot start as a failure",
    function()
      local r = run({ "gin-no-such-command" })
      h.truthy(r.code ~= 0, "expected a non-zero code, got " .. tostring(r.code))
      h.truthy(r.stderr ~= "", "expected an error message")
    end,
  },
  {
    "run reports a directory that does not exist as a failure",
    function()
      local r = run({ "pwd" }, { cwd = h.tempdir() .. "/missing" })
      h.truthy(r.code ~= 0, "expected a non-zero code, got " .. tostring(r.code))
      h.truthy(r.stderr ~= "", "expected an error message")
    end,
  },
  {
    "run calls back where the editor can be used",
    function()
      local cwd
      run({ "true" })
      host.run({ "true" }, {}, function()
        cwd = vim.fn.getcwd()
      end)
      host.wait(5000, function()
        return cwd ~= nil
      end)
      h.eq(vim.fn.getcwd(), cwd)
    end,
  },
  {
    "wait gives up after the timeout",
    function()
      h.eq(
        false,
        host.wait(50, function()
          return false
        end)
      )
      h.eq(
        true,
        host.wait(50, function()
          return true
        end)
      )
    end,
  },
  {
    "is_dir and is_file tell directories and files apart",
    function()
      local dir = h.tempdir()
      local file = dir .. "/file"
      local f = assert(io.open(file, "w"))
      f:close()
      h.eq(true, host.is_dir(dir))
      h.eq(false, host.is_dir(file))
      h.eq(false, host.is_dir(dir .. "/missing"))
      h.eq(true, host.is_file(file))
      h.eq(false, host.is_file(dir))
      h.eq(false, host.is_file(dir .. "/missing"))
    end,
  },
  {
    "bufname and cwd report absolute paths",
    function()
      local dir = h.tempdir()
      h.ex("cd " .. vim.fn.fnameescape(dir))
      h.ex("edit file.txt")
      h.eq(dir, host.realpath(host.cwd()))
      h.eq(dir .. "/file.txt", host.realpath(host.bufname()))
      h.ex("enew!")
      h.eq("", host.bufname())
    end,
  },
  {
    "echo records every line in the message history",
    function()
      host.echo("gin-echo-first\ngin-echo-second", "ErrorMsg")
      local messages = vim.fn.execute("messages")
      h.truthy(messages:find("gin-echo-first", 1, true), messages)
      h.truthy(messages:find("gin-echo-second", 1, true), messages)
    end,
  },
  {
    "doautocmd fires a defined User event and ignores an undefined one",
    function()
      h.ex("let g:gin_probe = 0")
      h.ex("autocmd User GinProbe let g:gin_probe += 1")
      host.doautocmd("GinProbe")
      host.doautocmd("GinUndefinedProbe")
      h.eq(1, vim.fn.eval("g:gin_probe"))
    end,
  },
  {
    "now measures the time that passes in milliseconds",
    function()
      local start = host.now()
      host.wait(100, function()
        return false
      end)
      local elapsed = host.now() - start
      h.truthy(elapsed >= 90 and elapsed < 2000, "elapsed " .. tostring(elapsed))
    end,
  },
  {
    "defer runs the function later unless cancelled",
    function()
      local fired, cancelled = false, false
      host.defer(10, function()
        fired = true
      end)
      local timer = host.defer(10, function()
        cancelled = true
      end)
      host.cancel(timer)
      host.wait(500, function()
        return fired
      end)
      host.wait(50, function()
        return false
      end)
      h.eq(true, fired)
      h.eq(false, cancelled)
    end,
  },
  {
    "write_file and read_file keep every byte of a binary file",
    function()
      local path = h.tempdir() .. "/sub/bin"
      local bytes = "a\0b\nc\0\n\0"
      host.write_file(path, bytes)
      local f = assert(io.open(path, "rb"))
      h.eq(bytes, f:read("*a"))
      f:close()
      h.eq(bytes, host.read_file(path))
    end,
  },
  {
    "set_executable sets and clears the executable bit",
    function()
      local path = h.tempdir() .. "/run.sh"
      host.write_file(path, "x\n")
      h.eq(0, vim.fn.executable(path))
      host.set_executable(path, true)
      h.eq(1, vim.fn.executable(path))
      host.set_executable(path, false)
      h.eq(0, vim.fn.executable(path))
    end,
  },
  {
    "replace_lines puts lines in place of a range, fewer, as many or more",
    function()
      for _, case in ipairs({
        { {}, { "a", "e" } },
        { { "x" }, { "a", "x", "e" } },
        { { "x", "y", "z" }, { "a", "x", "y", "z", "e" } },
        { { "x", "y", "z", "w" }, { "a", "x", "y", "z", "w", "e" } },
      }) do
        h.ex("enew!")
        local bufnr = vim.fn.bufnr()
        vim.fn.setline(1, host.to_list({ "a", "b", "c", "d", "e" }))
        host.replace_lines(bufnr, 2, 4, case[1])
        h.eq(case[2], host.lines(bufnr))
      end
    end,
  },
  {
    "lines tells an empty buffer from one holding an empty line",
    function()
      h.ex("enew!")
      local bufnr = vim.fn.bufnr()
      h.eq({}, host.lines(bufnr))
      vim.fn.setline(1, host.to_list({ "a", "b" }))
      host.replace_lines(bufnr, 1, 2, {})
      h.eq({}, host.lines(bufnr))
      vim.fn.setline(1, host.to_list({ "" }))
      host.replace_lines(bufnr, 1, 1, { "" })
      h.eq({ "" }, host.lines(bufnr))
    end,
  },
  {
    "lines tells an empty buffer that no window shows, as :wall writes it",
    function()
      h.ex("enew!")
      local bufnr = vim.fn.bufnr()
      h.ex("setlocal buftype=acwrite bufhidden=hide")
      h.ex("file gin-test-empty")
      vim.fn.setline(1, host.to_list({ "a" }))
      host.replace_lines(bufnr, 1, 1, {})
      vim.g.gin_written = vim.NIL
      h.ex(
        "autocmd BufWriteCmd gin-test-empty lua vim.g.gin_written = #require('gin.host').lines("
          .. bufnr
          .. ")"
      )
      h.ex("enew!")
      h.ex("silent! wall")
      h.ex("autocmd! BufWriteCmd gin-test-empty")
      h.eq(0, vim.g.gin_written)
    end,
  },
  {
    "keymaps leaves out a mapping to a Lua function, which has no right-hand side",
    function()
      h.ex("enew!")
      h.ex("nnoremap <buffer> zq <Plug>(gin-action-help)")
      if vim.api then
        vim.keymap.set("n", "zw", function() end, { buffer = true })
      end
      local found = {}
      for _, map in ipairs(host.keymaps()) do
        h.truthy(map.rhs, "a mapping without a right-hand side: " .. tostring(map.lhs))
        found[map.lhs] = map.rhs
      end
      h.eq("<Plug>(gin-action-help)", found.zq)
    end,
  },
  {
    "list turns an editor list into a Lua table",
    function()
      h.eq({ "a", "b" }, host.list(vim.fn.split("a b")))
    end,
  },
  {
    "to_list hands a Lua table back as an editor list",
    function()
      h.eq(2, vim.fn.len(host.to_list({ "a", "b" })))
      h.eq({ "a", "b" }, host.list(host.to_list({ "a", "b" })))
    end,
  },
  {
    "run hands over every byte of what a program prints and reads",
    function()
      local result
      host.run({ "cat" }, { stdin = "a\0b\n\0" }, function(r)
        result = r
      end)
      h.eventually(function()
        return result ~= nil
      end)
      h.eq("a\0b\n\0", result.stdout)
    end,
  },
  {
    "the entry under the cursor is highlighted in whichever window the cursor is",
    function()
      if vim.api then
        return
      end
      h.ex("silent! only")
      h.ex("enew!")
      vim.fn.setline(1, vim.fn.range(1, 3000))
      h.ex("split")
      h.ex("wincmd j")
      h.ex("normal! 2500G")
      for _, window in ipairs({ "j", "k" }) do
        h.ex("wincmd " .. window)
        h.ex("normal! 2500G")
        h.ex("wincmd " .. (window == "j" and "k" or "j"))
        h.ex("normal! 1G")
        h.ex("wincmd " .. window)
        host.highlight_lines(vim.fn.bufnr(), 2500, 2500)
        h.eq(
          1,
          vim.fn.eval(
            "len(sign_getplaced(bufnr(), #{group: 'GinCursorEntry', lnum: 2500})[0].signs)"
          )
        )
        host.highlight_lines(vim.fn.bufnr(), 1, 1)
      end
      h.ex("silent! only")
      h.ex("enew!")
    end,
  },
  {
    "run still answers once the system cleaned the temporary files up",
    function()
      if vim.api then
        return
      end
      local dir = h.repository()
      h.editor("let g:dir = fnamemodify(tempname(), ':h')", {
        "call delete(g:dir, 'rf')",
        "lua require('gin.host').run({ 'echo', 'a' }, {}, function(r) printed = r.stdout end)",
        "lua require('gin.host').wait(3000, function() return printed ~= nil end)",
        "call writefile([trim(luaeval('tostring(printed)')), getfperm(fnamemodify(tempname(), ':h'))], 'told')",
        "qall!",
      })
      h.eq("a\nrwx------\n", require("gin.host").read_file(dir .. "/told"))
    end,
  },
  {
    "run tells of a failure when what the program printed is lost",
    function()
      if vim.api then
        return
      end
      local dir = h.repository()
      h.editor("let g:dir = fnamemodify(tempname(), ':h')", {
        "lua require('gin.host').run({ 'rm', '-rf', vim.eval('g:dir') }, {}, function(r) code = r.code end)",
        "lua require('gin.host').wait(3000, function() return code ~= nil end)",
        "call writefile([luaeval('tostring(code ~= 0 and code ~= nil)')], 'told')",
        "qall!",
      })
      h.eq("true\n", require("gin.host").read_file(dir .. "/told"))
    end,
  },
}
