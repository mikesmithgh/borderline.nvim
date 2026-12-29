-- run from the repository root: nvim --clean -l tests/regression.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd())

local real_get_config = vim.api.nvim_win_get_config
local notifications = {}
vim.notify = function(msg)
  table.insert(notifications, msg)
end

local failures = 0

---Run a test with freshly loaded borderline modules
local function test(name, fn)
  if package.loaded['borderline.standard'] then
    require('borderline.standard').deregister()
  end
  for mod in pairs(package.loaded) do
    if mod:match('^borderline') or mod:match('^fzf%-lua') then
      package.loaded[mod] = nil
    end
  end
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if real_get_config(win).relative ~= '' then
      vim.api.nvim_win_close(win, true)
    end
  end
  notifications = {}
  local ok, err = xpcall(fn, debug.traceback)
  failures = failures + (ok and 0 or 1)
  print((ok and 'ok   ' or 'FAIL ') .. name .. (ok and '' or '\n' .. err))
end

local function eq(expected, actual)
  assert(
    vim.deep_equal(expected, actual),
    ('expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual))
  )
end

local function open(border)
  return vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, {
    relative = 'editor',
    row = 1,
    col = 1,
    width = 5,
    height = 2,
    border = border,
  })
end

-- first border character, nil when there is no border
local function corner(win)
  local border = real_get_config(win).border
  local char = type(border) == 'table' and border[1] or nil
  char = type(char) == 'table' and char[1] or char
  return char ~= '' and char or nil
end

local function move(win)
  local config = { relative = 'editor', row = 3, col = 3 }
  vim.api.nvim_win_set_config(win, config)
  eq({ relative = 'editor', row = 3, col = 3 }, config)
end

test('moving a float keeps its border', function()
  require('borderline').setup()
  local win = open('single')
  move(win)
  eq('╭', corner(win))
end)

test('moving a float keeps its border when disabled', function()
  require('borderline').setup({ enabled = false })
  local win = open('single')
  move(win)
  eq('┌', corner(win))
end)

test('moving a float opened before setup keeps its border', function()
  local win = open('single')
  require('borderline.standard').register()
  require('borderline.util').setup({ enabled = true, border = 'rounded', border_styles = {} })
  move(win)
  eq('╭', corner(win))
end)

test('moving a borderless float does not add a border', function()
  require('borderline').setup()
  local win = open(nil)
  move(win)
  vim.cmd('Borderline double')
  eq(nil, corner(win))
end)

test('a float opened while the style is none gains later styles', function()
  require('borderline').setup({ border = 'none' })
  local win = open('single')
  move(win)
  eq(nil, corner(win))
  vim.cmd('Borderline double')
  eq('╔', corner(win))
end)

test('next and previous work from every border', function()
  for name in pairs(require('borderline.borders')) do
    for _, command in ipairs({ 'BorderlineNext', 'BorderlinePrevious' }) do
      package.loaded['borderline.util'] = nil
      local util = require('borderline.util')
      util.setup({ border = name, border_styles = {} })
      local cycle = command == 'BorderlineNext' and util.border_next or util.border_previous
      assert(cycle(), command .. ' from ' .. name)
    end
  end
  require('borderline').setup({ border = 'diff' })
  vim.cmd('BorderlinePrevious')
end)

test('unknown border name keeps the current border', function()
  require('borderline').setup()
  vim.cmd('Borderline double')
  local win = open('single')
  vim.cmd('Borderline duoble')
  eq('╔', corner(win))
  eq('double', require('borderline.util').current_border_name)
  eq({ 'borderline.nvim: unknown border name duoble' }, notifications)
end)

test('unknown border name in setup uses the default', function()
  require('borderline').setup({ border = 'ronded' })
  eq('╭', corner(open('single')))
  eq(1, #notifications)
end)

test('missing fzf-lua is silent', function()
  require('borderline').setup()
  eq({}, notifications)
end)

test('broken fzf-lua is reported', function()
  package.preload['fzf-lua.init'] = function()
    error('broken')
  end
  local ok, err = pcall(require('borderline').setup)
  package.preload['fzf-lua.init'] = nil
  assert(ok, err)
  eq({ 'borderline.nvim: cannot load fzf-lua.init' }, notifications)
end)

test('fzf-lua winopts functions return overridden winopts', function()
  local calls = 0
  local function winopts()
    calls = calls + 1
    return { border = 'single', width = 7 }
  end
  package.preload['fzf-lua.init'] = function()
    return {}
  end
  package.preload['fzf-lua.win'] = function()
    return {
      new = function()
        return {
          _o = {},
          winopts = { border = 'single' },
          winopts_fn = winopts,
          winopts_raw = winopts,
          redraw = function() end,
        }
      end,
    }
  end
  local ok, err = pcall(function()
    require('borderline').setup()
    local win = require('fzf-lua.win').new({}, {})
    require('borderline.fzf-lua').update_borders()
    for _, key in ipairs({ 'winopts_fn', 'winopts_raw' }) do
      calls = 0
      local result = win._o[key]()
      eq(7, result.width)
      eq('╭', result.border[1])
      eq(1, calls)
    end
  end)
  package.preload['fzf-lua.init'] = nil
  package.preload['fzf-lua.win'] = nil
  assert(ok, err)
end)

test('border characters without a leading string are handled', function()
  local util = require('borderline.util')
  util.setup({ border = 'rounded', border_styles = {} })
  eq({ 'a', 'b' }, util.strip_border_hl({ 'a', { 'b', 'Normal' }, { _content = 'c' } }))
  util.strip_border_hl({ 1 })
  eq({ 'borderline.nvim: cannot strip border character 1' }, notifications)
end)

if failures > 0 then
  print(failures .. ' failed')
  os.exit(1)
end
