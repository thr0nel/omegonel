-- Подсказки blink.cmp:
--   * ничего не всплывает само — меню открывается только по <Tab>;
--   * источники только осмысленные: LSP (pyright/ruff и т.д.), пути и сниппеты,
--     без buffer (он и давал «случайные» слова из текста);
--   * <Tab> — открыть меню / следующее совпадение, <S-Tab> — назад,
--     <CR> — принять, <C-e> — закрыть.
return {
  {
    "saghen/blink.cmp",
    opts = {
      completion = {
        trigger = {
          show_on_insert = false,
          show_on_keyword = false,
          show_on_trigger_character = false,
          show_on_insert_on_trigger_character = false,
          show_on_accept_on_trigger_character = false,
        },
        menu = {
          auto_show = false,
        },
        list = {
          selection = {
            preselect = false,
            auto_insert = false,
          },
        },
        documentation = {
          auto_show = true,
          auto_show_delay_ms = 300,
        },
      },

      sources = {
        default = { "lsp", "path", "snippets" },
      },

      keymap = {
        preset = "none",
        ["<Tab>"] = {
          function(cmp)
            if cmp.snippet_active({ direction = 1 }) then
              return cmp.snippet_forward()
            end
            if cmp.is_menu_visible() then
              return cmp.select_next()
            end
            -- В начале строки (только отступ) Tab остаётся отступом,
            -- а после любого кода открывает подсказки.
            local col = vim.api.nvim_win_get_cursor(0)[2]
            local before = vim.api.nvim_get_current_line():sub(1, col)
            if before:match("%S") then
              cmp.show({ initial_selected_item_idx = 1 })
              return true
            end
            return false
          end,
          "fallback",
        },
        ["<S-Tab>"] = {
          function(cmp)
            if cmp.snippet_active({ direction = -1 }) then
              return cmp.snippet_backward()
            end
            if cmp.is_menu_visible() then
              return cmp.select_prev()
            end
            return false
          end,
          "fallback",
        },
        ["<CR>"] = { "accept", "fallback" },
        ["<C-Space>"] = { "show", "hide" },
        ["<C-e>"] = { "hide", "fallback" },
        ["<C-n>"] = { "select_next", "fallback" },
        ["<C-p>"] = { "select_prev", "fallback" },
      },
    },
  },
  {
    "saghen/blink.cmp",
    -- LazyVim дописывает свои источники через opts_extend, поэтому
    -- итоговый список фиксируем отдельно: без buffer (он и давал
    -- «случайные» слова из текста).
    opts = function(_, opts)
      opts.sources.default = { "lsp", "path", "snippets" }
    end,
  },
}
