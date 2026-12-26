local h = dofile("test/host/helper.lua")
local host = require("gin.host")
local gin = require("gin")

local lines = h.lines

return {
  {
    "opens git's output in a read-only buffer named after it",
    function()
      local dir = h.repository()
      h.commit(dir, "first")
      h.ex("GinBuffer log --format=%s")
      h.eq("gin://" .. dir .. "#log --format=%s", vim.fn.bufname())
      h.eventually(function()
        return lines()[1] == "first"
      end, function()
        return "not the subject: " .. lines()[1]
      end)
      h.eq("gin-buffer", vim.fn.getbufvar(vim.fn.bufnr(), "&filetype"))
      h.eq(0, vim.fn.getbufvar(vim.fn.bufnr(), "&modifiable"))
    end,
  },
  {
    "is no file buffer even to the autocommands of its first reading",
    function()
      h.repository()
      h.ex("let g:gin_test_buftype = 'never entered'")
      h.ex("autocmd BufEnter gin://* ++once let g:gin_test_buftype = &buftype")
      h.ex("GinBuffer log")
      h.eq("nofile", vim.fn.eval("g:gin_test_buftype"))
    end,
  },
  {
    "shows git's colors as highlights, and none with ++monochrome",
    function()
      h.commit(h.repository(), "first")
      h.ex("GinBuffer log")
      h.eventually(function()
        return #h.highlights(vim.fn.bufnr()) > 0
      end, "no highlights")
      h.truthy(not lines()[1]:find("\27", 1, true), "escape left in the text")
      h.ex("GinBuffer ++monochrome log")
      h.eventually(function()
        return lines()[1] ~= ""
      end, "nothing shown")
      h.eq({}, h.highlights(vim.fn.bufnr()))
    end,
  },
  {
    "shows what the ++processor makes of git's output",
    function()
      h.commit(h.repository(), "first")
      h.ex([[GinBuffer ++processor="tr a-z A-Z" log --format=%s]])
      h.eventually(function()
        return lines()[1] == "FIRST"
      end, function()
        return "not processed: " .. lines()[1]
      end)
    end,
  },
  {
    "reads git again on :edit and with a bang",
    function()
      local dir = h.repository()
      h.commit(dir, "first")
      h.ex("GinBuffer log --format=%s")
      for subject, command in pairs({ second = "edit", third = "GinBuffer! log --format=%s" }) do
        h.commit(dir, subject)
        h.ex(command)
        h.eventually(function()
          return lines()[1] == subject
        end, function()
          return "not read again: " .. lines()[1]
        end)
      end
    end,
  },
  {
    "refreshes after :Gin changes the repository",
    function()
      h.commit(h.repository(), "first")
      h.ex("GinBuffer log --format=%s")
      local bufnr = vim.fn.bufnr()
      h.ex([[Gin ++wait commit --allow-empty -m "refreshed by gin"]])
      h.eventually(function()
        return host.list(vim.fn.getbufline(bufnr, 1))[1] == "refreshed by gin"
      end, "not refreshed")
    end,
  },
  {
    "makes :Gin run in the worktree the buffer shows, wherever the current directory is",
    function()
      local shown = h.repository()
      h.ex("GinBuffer log")
      h.repository()
      h.ex("messages clear")
      h.ex("Gin ++wait rev-parse --show-toplevel")
      h.truthy(vim.fn.execute("messages"):find(shown, 1, true), vim.fn.execute("messages"))
    end,
  },
  {
    "shows what git reported when it fails",
    function()
      h.repository()
      h.ex("GinBuffer log no_such_revision")
      h.eventually(function()
        return table.concat(lines(), "\n"):find("no_such_revision", 1, true) ~= nil
      end, "no error shown")
    end,
  },
  {
    "opens from Lua with gin.buffer",
    function()
      local dir = h.repository()
      h.ex("only")
      local bufnr = gin.buffer({ "rev-parse", "--show-toplevel" }, { opener = "split" })
      h.eq(2, vim.fn.winnr("$"))
      h.eq(bufnr, vim.fn.bufnr())
      h.eventually(function()
        return lines()[1] == dir
      end, function()
        return "not the root: " .. lines()[1]
      end)
      h.ex("only")
    end,
  },
  {
    "maps the actions on the buffer once it has been read",
    function()
      h.repository()
      h.ex("GinBuffer version")
      h.eventually(function()
        return vim.fn.maparg("<Plug>(gin-action-help)", "n") ~= ""
      end, "help is not mapped")
      h.truthy(
        vim.fn.maparg("<Plug>(gin-action-help)", "x") ~= "",
        "help is not mapped in visual mode"
      )
      h.ex("messages clear")
      h.ex([[execute "normal \<Plug>(gin-action-help)"]])
      h.truthy(
        vim.fn.execute("messages"):find("choose an action by name", 1, true),
        vim.fn.execute("messages")
      )
    end,
  },
  {
    "completes its own ++ options",
    function()
      h.eq({
        "++enc=",
        "++encoding=",
        "++ff=",
        "++fileformat=",
        "++filetype=",
        "++monochrome",
        "++opener=",
        "++processor=",
        "++worktree=",
      }, host.list(vim.fn.getcompletion("GinBuffer ++", "cmdline")))
    end,
  },
  {
    "arguments of any length are shown, or refused where the editor cannot",
    function()
      h.repository()
      h.ex("silent! only")
      h.ex("messages clear")
      local long = ("x"):rep(4200)
      h.ex("GinBuffer rev-parse --sq-quote " .. long)
      h.eventually(function()
        return h.lines()[1] == " '" .. long .. "'"
          or h.messages():find("too long for the name of a buffer", 1, true) ~= nil
      end)
    end,
  },
  {
    "a NUL cuts no line short",
    function()
      local dir = h.repository()
      h.commit(dir, "one")
      h.commit(dir, "two")
      h.ex("enew!")
      h.ex("GinBuffer log -z --format=%s")
      h.eventually(function()
        return vim.fn.eval("len(getline(1))") == 8 or #h.lines() > 1
      end, function()
        return vim.fn.eval("string(getline(1, '$'))")
      end)
    end,
  },
}
