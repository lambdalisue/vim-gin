local fake_host = require("support.fake_host")
local api = require("gin.api")
local view = require("gin.view")
local action = require("gin.action")

local calls = {}

package.preload["gin.view.acting"] = function()
  local actions = {
    record = {
      desc = "record what was acted on",
      fn = function(ctx)
        calls[#calls + 1] = { entries = ctx.entries, first = ctx.first, last = ctx.last }
      end,
    },
  }
  action.openers(actions, "open", "open the entry", function(ctx, opener)
    calls[#calls + 1] = { opener = opener, entry = action.entry(ctx) }
  end)
  return {
    command = { "log" },
    filetype = "gin-acting",
    decorate = function(meta)
      local a, b = { "a" }, { "b" }
      meta.entries = { a, a, b, false }
    end,
    actions = actions,
  }
end
view.register("acting")

local NAME = "gin:///repo;view=acting#"

---A loaded buffer of the acting view showing entries a (2 lines), b, and a
---line that belongs to none.
local function setup()
  calls = {}
  local host = fake_host.new({ cwd = "/repo", dirs = { "/repo", "/repo/.git" } })
  local gin = api.new(function()
    return host
  end)
  local bufnr = host.load(NAME)
  view.read(gin, host, bufnr, NAME)
  host.finish({ code = 0, stdout = "a1\na2\nb1\nx\n", stderr = "" })
  return host, gin, bufnr
end

describe("gin.action.run", function()
  it("hands the action the entries of the lines, once each, in order", function()
    local host, gin, bufnr = setup()
    action.run(gin, host, bufnr, "record", 1, 3)
    assert.same({ { entries = { { "a" }, { "b" } }, first = 1, last = 3 } }, calls)
  end)

  it("accepts a range given bottom up", function()
    local host, gin, bufnr = setup()
    action.run(gin, host, bufnr, "record", 3, 2)
    assert.same({ first = 2, last = 3 }, { first = calls[1].first, last = calls[1].last })
  end)

  it("leaves out lines that belong to no entry", function()
    local host, gin, bufnr = setup()
    action.run(gin, host, bufnr, "record", 4, 4)
    assert.same({}, calls[1].entries)
  end)

  it("makes edit, split, vsplit and tab variants of an action that opens", function()
    local host, gin, bufnr = setup()
    for _, name in ipairs({ "open", "open:split", "open:vsplit", "open:tab" }) do
      action.run(gin, host, bufnr, name, 3, 3)
    end
    local openers = {}
    for i, call in ipairs(calls) do
      openers[i] = call.opener
      assert.same({ "b" }, call.entry)
    end
    assert.same({ "edit", "split", "vsplit", "tabedit" }, openers)
  end)

  it("tells why when a single entry is needed but the line has none", function()
    local host, gin, bufnr = setup()
    assert.has_error(function()
      action.run(gin, host, bufnr, "open", 4, 4)
    end, "gin: nothing to act on in this line")
  end)

  it("does nothing, quietly, when a key asks it of a line that names nothing", function()
    local host, gin, bufnr = setup()
    action.run(gin, host, bufnr, "open", 4, 4, { key = true })
    assert.same({}, calls)
  end)

  it("still tells other mistakes when a key asks", function()
    local host, gin, bufnr = setup()
    assert.has_error(function()
      action.run(gin, host, bufnr, "nope", 1, 1, { key = true })
    end, "gin: no action named nope here")
  end)

  it("tells why when an action chosen by name has nothing to act on", function()
    local host, gin, bufnr = setup()
    host.answers = { "open" }
    assert.has_error(function()
      action.run(gin, host, bufnr, "choice", 4, 4, { key = true })
    end, "gin: nothing to act on in this line")
  end)

  it("rejects an action the view does not have", function()
    local host, gin, bufnr = setup()
    assert.has_error(function()
      action.run(gin, host, bufnr, "nope", 1, 1)
    end, "gin: no action named nope here")
  end)

  it("refuses to act before the buffer has been read", function()
    local host = fake_host.new()
    local gin = api.new(function()
      return host
    end)
    local bufnr = host.load(NAME)
    assert.has_error(function()
      action.run(gin, host, bufnr, "record", 1, 1)
    end, "gin: the buffer is still being read")
  end)
end)

describe("the actions every view has", function()
  it("are mapped on the buffer once it has been read", function()
    local host, _, bufnr = setup()
    assert.same({
      "choice",
      "help",
      "open",
      "open:split",
      "open:tab",
      "open:vsplit",
      "record",
      "repeat",
    }, host.defined[bufnr])
  end)

  it("choice runs the action named, and repeat runs it again", function()
    local host, gin, bufnr = setup()
    host.answers = { "record" }
    action.run(gin, host, bufnr, "choice", 1, 1)
    action.run(gin, host, bufnr, "repeat", 3, 3)
    assert.same({ { "a" } }, calls[1].entries)
    assert.same({ { "b" } }, calls[2].entries)
  end)

  it("choice of repeat repeats what was chosen before, and is not remembered itself", function()
    local host, gin, bufnr = setup()
    host.answers = { "record", "repeat" }
    action.run(gin, host, bufnr, "choice", 1, 1)
    action.run(gin, host, bufnr, "choice", 3, 3)
    action.run(gin, host, bufnr, "repeat", 1, 1)
    assert.equal(3, #calls)
    assert.same({ { "b" } }, calls[2].entries)
  end)

  it("choice does nothing when no name is given", function()
    local host, gin, bufnr = setup()
    action.run(gin, host, bufnr, "choice", 1, 1)
    assert.same({}, calls)
  end)

  it("repeat says so when nothing was chosen yet", function()
    local host, gin, bufnr = setup()
    action.run(gin, host, bufnr, "repeat", 1, 1)
    assert.same({ { text = "gin: no action to repeat", hl = "WarningMsg" } }, host.messages)
  end)

  it("help lists the actions with the keys mapped to them", function()
    local host, gin, bufnr = setup()
    host.maps = {
      { lhs = "<CR>", rhs = "<Plug>(gin-action-open)", mode = "n" },
      { lhs = "<Plug>(gin-action-open)", rhs = "<Cmd>...", mode = "n" },
      { lhs = "?", rhs = "<Plug>(gin-action-help)", mode = "n" },
    }
    action.run(gin, host, bufnr, "help", 1, 1)
    local text = host.messages[1].text
    assert(text:find("<CR>  open    open the entry (also :split, :vsplit, :tab)\n", 1, true), text)
    assert(text:find("?     help ", 1, true), text)
    assert(text:find("      record ", 1, true), text)
  end)

  it("help lists the variants of an action on its line, with their keys", function()
    local host, gin, bufnr = setup()
    host.maps = {
      { lhs = "<CR>", rhs = "<Plug>(gin-action-open)", mode = "n" },
      { lhs = "<C-w><CR>", rhs = "<Plug>(gin-action-open:split)", mode = "n" },
    }
    action.run(gin, host, bufnr, "help", 1, 1)
    local text = host.messages[1].text
    assert(text:find("<CR> <C-w><CR>  open  ", 1, true), text)
    assert(not text:find("open:split", 1, true), text)
  end)
end)

describe("gin.action.keys", function()
  local function noop() end

  ---A view with the actions named, `more` over it.
  local function with(names, more)
    local def = { filetype = "gin-x", actions = {} }
    for _, name in ipairs(names) do
      def.actions[name] = { desc = name, fn = noop }
    end
    for key, value in pairs(more or {}) do
      def[key] = value
    end
    return def
  end

  ---The keys of `def` by mode and lhs, such as "n<CR>".
  local function keys_of(def, vertical)
    local keys = {}
    for _, key in ipairs(action.keys(def, vertical or false)) do
      local id = (key[3] or "n") .. key[1]
      assert(not keys[id], id .. " is mapped twice")
      keys[id] = key[2]
    end
    return keys
  end

  it("maps choice, repeat and help in every view", function()
    assert.same({ na = "choice", ["n."] = "repeat", ["n?"] = "help" }, keys_of(view.get("buffer")))
  end)

  it("maps <CR> to what the line is most likely there for, and <S-CR> to the next", function()
    local keys = keys_of(with({ "show", "diff" }, { primary = "show", secondary = "diff" }))
    assert.same({ "show", "diff", "diff" }, { keys["n<CR>"], keys["n<S-CR>"], keys["n<C-CR>"] })
  end)

  it(
    "opens what <CR> opens in a new window with <C-w><CR>, split as the user splits diffs",
    function()
      local def = with({ "show", "show:split", "show:vsplit" }, { primary = "show" })
      assert.equal("show:split", keys_of(def, false)["n<C-w><CR>"])
      assert.equal("show:vsplit", keys_of(def, true)["n<C-w><CR>"])
      assert.is_nil(keys_of(with({ "cd" }, { primary = "cd" }))["n<C-w><CR>"])
    end
  )

  it(
    "goes to the file with gf, the diff with gd, the parent with gp and the child with gc",
    function()
      local keys = keys_of(with({ "file", "diff", "parent", "child" }))
      assert.same({ "file", "diff", "parent", "child" }, { keys.ngf, keys.ngd, keys.ngp, keys.ngc })
    end
  )

  it("yanks with yy and YY, and the lines selected with y and Y in visual mode", function()
    local keys = keys_of(with({ "yank:path", "yank:commit" }, { yank = "yank:path" }))
    assert.same({ "yank:path", "yank:path" }, { keys.nyy, keys.xy })
    assert.same({ "yank:commit", "yank:commit" }, { keys.nYY, keys.xY })
  end)

  it("leaves an action without a key to a, which asks for its name", function()
    for _, name in pairs(keys_of(with({ "rebase" }))) do
      assert.are_not.equal("rebase", name)
    end
  end)
end)
