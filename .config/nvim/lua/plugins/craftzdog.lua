-- Idées reprises de github.com/craftzdog/dotfiles (adaptées à LazyVim)
return {
  -- Couleurs (#ff8800, rgb(), hsl()…) affichées en fond directement dans le code : wallust, QML, CSS
  {
    "brenoprata10/nvim-highlight-colors",
    event = { "BufReadPre", "BufNewFile" },
    opts = {
      render = "background",
      enable_named_colors = false, -- pas de « red », « blue »… colorés au milieu du texte
      enable_tailwind = false,
    },
  },

  -- Nom du fichier en haut à droite de chaque fenêtre (lisible avec plusieurs splits) ; ● si non enregistré
  {
    "b0o/incline.nvim",
    event = "BufReadPre",
    opts = {
      window = { margin = { vertical = 0, horizontal = 1 } },
      hide = { cursorline = true },
      render = function(props)
        local name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(props.buf), ":t")
        if name == "" then name = "[sans nom]" end
        local icon, hl = require("mini.icons").get("file", name)
        local modified = vim.bo[props.buf].modified
        return {
          { icon .. " ", group = hl },
          { name, gui = modified and "bold,italic" or "bold" },
          modified and { " ●", group = "DiagnosticWarn" } or "",
        }
      end,
    },
  },

  -- Un dossier s'ouvre comme un texte : renommer / déplacer / supprimer en éditant les lignes, puis :w
  {
    "stevearc/oil.nvim",
    cmd = "Oil",
    keys = {
      { "<leader>-", function() require("oil").open_float() end, desc = "Oil (dossier du fichier)" },
    },
    opts = {
      view_options = { show_hidden = true },
      float = { border = "rounded", max_width = 0.6, max_height = 0.7 },
      delete_to_trash = true, -- une suppression part à la corbeille, pas définitivement
    },
  },

  -- Lazygit en fenêtre flottante, aux couleurs du thème (snacks règle lui-même lazygit)
  {
    "folke/snacks.nvim",
    opts = { lazygit = { configure = true, win = { border = "none" } } },
  },
}
