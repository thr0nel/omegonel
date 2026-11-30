-- Плавающее окно с cava (аудио-визуализатор) в правом нижнем углу.
-- Открывается автоматически при старте Neovim.
local M = {}

local state = { win = nil, buf = nil, job = nil }

local function win_ok(w)
  return w ~= nil and vim.api.nvim_win_is_valid(w)
end

-- Размер редактора без командной строки и таблайна (система координат relative = "editor").
local function editor_size()
  local cols = vim.o.columns
  local lines = vim.o.lines - vim.o.cmdheight
  local show = vim.o.showtabline
  if show == 2 or (show == 1 and #vim.api.nvim_list_tabpages() > 1) then
    lines = lines - 1
  end
  return cols, lines
end

local function geometry()
  local cols, lines = editor_size()
  local width = math.max(24, math.min(math.floor(cols * 0.28), 60))
  local height = math.max(6, math.min(math.floor(lines * 0.25), 16))
  return {
    width = width,
    height = height,
    -- 2 — рамка вокруг окна
    row = math.max(0, lines - height - 2),
    col = math.max(0, cols - width - 2),
  }
end

function M.close()
  if win_ok(state.win) then
    pcall(vim.api.nvim_win_close, state.win, true)
  end
  state.win, state.buf, state.job = nil, nil, nil
end

function M.open()
  if win_ok(state.win) then
    return state.win
  end

  local g = geometry()
  local buf = vim.api.nvim_create_buf(false, true)
  local prev_win = vim.api.nvim_get_current_win()

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    row = g.row,
    col = g.col,
    width = g.width,
    height = g.height,
    style = "minimal",
    border = "rounded",
    title = " cava ",
    title_pos = "center",
  })

  -- Курсор в терминале не нужен, а фон пусть будет как у плавающих окон.
  vim.wo[win].winhighlight = "Normal:NormalFloat,TermCursor:Normal,TermCursorNC:Normal"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false

  state.win, state.buf = win, buf

  state.job = vim.fn.jobstart({ "cava" }, {
    term = true,
    width = g.width,
    height = g.height,
    on_exit = function()
      vim.schedule(function()
        -- Если окно уже закрыли (или открыли новое), ничего не трогаем.
        if state.buf ~= buf then
          return
        end
        state.job = nil
        if win_ok(state.win) then
          pcall(vim.api.nvim_win_close, state.win, true)
        end
        state.win, state.buf = nil, nil
      end)
    end,
  })

  if not state.job or state.job <= 0 then
    state.job = nil
    pcall(vim.api.nvim_win_close, win, true)
    state.win, state.buf = nil, nil
    vim.notify("cava: не удалось запустить процесс", vim.log.levels.WARN)
    return
  end

  -- Возвращаем фокус туда, где он был до открытия окна cava.
  if win_ok(prev_win) and vim.api.nvim_get_current_win() ~= prev_win then
    vim.api.nvim_set_current_win(prev_win)
  end

  return win
end

function M.toggle()
  if win_ok(state.win) then
    M.close()
  else
    M.open()
  end
end

function M.resize()
  if not win_ok(state.win) then
    return
  end
  local g = geometry()
  pcall(vim.api.nvim_win_set_config, state.win, {
    relative = "editor",
    row = g.row,
    col = g.col,
    width = g.width,
    height = g.height,
  })
  if state.job then
    pcall(vim.fn.jobresize, state.job, g.width, g.height)
  end
end

function M.setup()
  local function start()
    -- Клавишу вешаем здесь: на момент require("config.cava") <leader> ещё не задан.
    vim.keymap.set("n", "<leader>uv", M.toggle, { desc = "Cava (toggle)" })

    -- В headless-режиме (скрипты, плагины) окно не нужно.
    if #vim.api.nvim_list_uis() == 0 then
      return
    end

    -- Даём интерфейсу (дашборду, статуслайну) отрисоваться первым.
    vim.schedule(function()
      M.open()
    end)
  end

  if vim.v.vim_did_enter == 1 then
    start()
  else
    vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = start })
  end

  vim.api.nvim_create_autocmd("VimResized", {
    callback = function()
      M.resize()
    end,
  })

  -- Плагины (например, noice) могут менять высоту командной строки уже после
  -- старта — тогда окно cava нужно пересчитать, чтобы оно осталось в углу.
  vim.api.nvim_create_autocmd("OptionSet", {
    pattern = { "cmdheight", "showtabline" },
    callback = function()
      M.resize()
    end,
  })
end

return M
