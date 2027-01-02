return {
  "folke/snacks.nvim",
  keys = {
    {
      "<F1>",
      mode = { "n", "x", "i", "t" },
      function()
        require("util.code").toggle_output()
      end,
      desc = "Test: Toggle last output",
    },
    {
      "<F2>",
      mode = { "n", "x", "i", "t" },
      function()
        require("snacks").terminal.toggle(nil, { win = { style = "split" } })
      end,
      desc = "Term: Toggle bottom terminal",
    },
  },
}
