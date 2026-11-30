-- Цветовая схема под текущие обои.
-- Палитру генерирует ~/.config/waybar/scripts/theme.py в
-- ~/.config/nvim/lua/config/wallpaper.lua (в том же режиме «под обои»,
-- что и Waybar/foot/kitty/starship). Здесь она накладывается на
-- tokyonight: фон, текст, акценты и terminal-цвета.
local function palette()
  local ok, mod = pcall(require, "config.wallpaper")
  if ok and type(mod) == "table" and type(mod.colors) == "table" then
    return mod.colors
  end
end

-- Статуслайн в тех же цветах, что и редактор: стандартная тема lualine
-- для tokyonight захардкожена и не знает про обои.
local function lualine_theme()
  local c = palette()
  if not c then
    return "auto"
  end
  local function part(fg, bg)
    return { fg = fg, bg = bg }
  end
  local function mode(accent)
    return {
      a = { fg = c.bg, bg = accent, gui = "bold" },
      b = part(c.fg, c.bg_highlight),
      c = part(c.fg, c.bg),
    }
  end
  return {
    normal = mode(c.blue),
    insert = mode(c.green),
    visual = mode(c.magenta),
    replace = mode(c.red),
    command = mode(c.yellow),
    terminal = mode(c.cyan),
    inactive = {
      a = part(c.fg_gutter, c.bg_dark),
      b = part(c.fg_gutter, c.bg_dark),
      c = part(c.fg_gutter, c.bg_dark),
    },
  }
end

return {
  {
    "nvim-lualine/lualine.nvim",
    opts = function(_, opts)
      opts.options = opts.options or {}
      opts.options.theme = lualine_theme()
    end,
  },
  {
    "folke/tokyonight.nvim",
    opts = function(_, opts)
      opts.on_colors = function(colors)
        local p = palette()
        if not p then
          return
        end
        for key, value in pairs(p) do
          if type(value) == "table" and type(colors[key]) == "table" then
            colors[key] = vim.tbl_deep_extend("force", colors[key], value)
          else
            colors[key] = value
          end
        end
      end
    end,

    config = function(_, opts)
      require("tokyonight").setup(opts)

      -- Если theme.py --reload перегенерировал палитру, обновляем цвета
      -- при следующем возвращении в терминал, не перезапуская Neovim.
      local file = vim.fs.joinpath(vim.fn.stdpath("config"), "lua/config/wallpaper.lua")
      local mtime = vim.fn.getftime(file)
      vim.api.nvim_create_autocmd("FocusGained", {
        group = vim.api.nvim_create_augroup("wallpaper-theme", { clear = true }),
        callback = function()
          local now = vim.fn.getftime(file)
          if now == mtime or now == -1 then
            return
          end
          mtime = now
          package.loaded["config.wallpaper"] = nil
          vim.cmd.colorscheme("tokyonight")
          if package.loaded["lualine"] then
            pcall(function()
              local lualine = require("lualine")
              local cfg = lualine.get_config()
              cfg.options.theme = lualine_theme()
              lualine.setup(cfg)
            end)
          end
        end,
      })
    end,
  },
}
