require("support.probe")
local fake_host = require("support.fake_host")
local api = require("gin.api")
local view = require("gin.view")
local block = require("gin.view.block")

local function ok(stdout)
  return { code = 0, stdout = stdout, stderr = "" }
end

local function setup()
  local host = fake_host.new({ cwd = "/repo", dirs = { "/repo", "/repo/.git" } })
  local gin = api.new(function()
    return host
  end)
  return host, gin
end

local function read(host, gin, name, stdout)
  local bufnr = host.load(name)
  view.read(gin, host, bufnr, name)
  host.finish(ok(stdout))
  return bufnr
end

---The first lines of the blocks of the buffer `name` reads as `stdout`.
local function starts(name, stdout)
  local host, gin = setup()
  local bufnr = read(host, gin, name, stdout)
  local meta = assert(view.meta(host, bufnr))
  return view.get(meta.view).blocks(meta)
end

describe("the blocks of a view", function()
  it("are the runs of lines one commit wrote, in an annotation", function()
    local output = "kkk 1) a\nkkk 2) b\nzzz 3) c\nkkk 4) d\n"
    assert.same({ 1, 3, 4 }, starts("gin:///repo;view=lines#a.lua", output))
  end)

  it("are the entries, each over its lines, in a view listing them", function()
    assert.same({ 1, 3 }, starts("gin:///repo;view=probe#", "aaa\tx\n=\ta\nbbb\ty\n=\tb\n"))
  end)

  it("start at no line that belongs to no entry", function()
    assert.same({ 2, 4 }, starts("gin:///repo;view=probe#", "-\tnote\naaa\tx\n=\t|\nbbb\ty\n"))
  end)

  it("are those of every kind given, together", function()
    local function kind(lnums)
      return function()
        return lnums
      end
    end
    ---@type gin.ViewMeta
    local meta = {} ---@diagnostic disable-line: missing-fields
    assert.same({ 1, 2, 4 }, block.together(kind({ 1, 4 }), kind({ 2, 4 }))(meta))
  end)
end)

describe("gin.view.block.target", function()
  local STARTS = { 2, 5, 9 }

  it("is the first line of the next block", function()
    assert.equal(5, block.target(STARTS, 2, 1, true))
    assert.equal(5, block.target(STARTS, 3, 1, true))
    assert.equal(2, block.target(STARTS, 1, 1, true))
  end)

  it("is the first line of the block before the cursor's, or of its own from inside it", function()
    assert.equal(2, block.target(STARTS, 5, 1, false))
    assert.equal(5, block.target(STARTS, 7, 1, false))
  end)

  it("goes as many blocks as the count", function()
    assert.equal(9, block.target(STARTS, 2, 2, true))
    assert.equal(2, block.target(STARTS, 10, 3, false))
  end)

  it("stops at the last block a count goes past, as Vim's own motions stop", function()
    assert.equal(9, block.target(STARTS, 2, 5, true))
    assert.equal(2, block.target(STARTS, 9, 5, false))
  end)

  it("is none with no block that way", function()
    assert.is_nil(block.target(STARTS, 9, 1, true))
    assert.is_nil(block.target(STARTS, 12, 1, true))
    assert.is_nil(block.target(STARTS, 2, 1, false))
    assert.is_nil(block.target({}, 1, 1, true))
  end)
end)

describe("gin.view.move_block", function()
  local OUTPUT = "aaa\tx\n=\ta\nbbb\ty\n=\tb\nccc\tz\n"

  it("jumps to the first line of the block the count leads to", function()
    local host, gin = setup()
    local bufnr = read(host, gin, "gin:///repo;view=probe#", OUTPUT)
    host.cursors[bufnr] = 2
    view.move_block(host, bufnr, true, 2)
    assert.same({ { bufnr = bufnr, lnum = 5 } }, host.jumps)
  end)

  it("jumps back as well", function()
    local host, gin = setup()
    local bufnr = read(host, gin, "gin:///repo;view=probe#", OUTPUT)
    host.cursors[bufnr] = 4
    view.move_block(host, bufnr, false, 1)
    assert.same({ { bufnr = bufnr, lnum = 3 } }, host.jumps)
  end)

  it("stays, leaving the jumplist alone, with no block that way", function()
    local host, gin = setup()
    local bufnr = read(host, gin, "gin:///repo;view=probe#", OUTPUT)
    host.cursors[bufnr] = 5
    view.move_block(host, bufnr, true, 1)
    assert.same({}, host.jumps)
  end)

  it("stays in a view of no blocks, and before the buffer has been read", function()
    local host, gin = setup()
    local bufnr = read(host, gin, "gin:///repo#log", "x\n")
    view.move_block(host, bufnr, true, 1)
    local unread = host.load("gin:///repo;view=probe#--all")
    view.move_block(host, unread, true, 1)
    assert.same({}, host.jumps)
  end)
end)

describe("gin.view.block.keys", function()
  it("maps ]] and [[ in normal, visual and operator-pending mode in a view of blocks", function()
    local keys = {}
    for _, key in ipairs(block.keys(view.get("probe"))) do
      keys[#keys + 1] = table.concat(key, " ")
    end
    table.sort(keys)
    assert.same({
      "[[ prev-block n",
      "[[ prev-block o",
      "[[ prev-block x",
      "]] next-block n",
      "]] next-block o",
      "]] next-block x",
    }, keys)
  end)

  it("maps none in a view of no blocks", function()
    assert.same({}, block.keys(view.get("buffer")))
  end)
end)
