pack "waiting-for-dev/ergoterm.nvim"

--
-- VARS
--

local ergoterm = require("ergoterm")

--
-- SETUP
--

ergoterm.setup()

--
-- MODULE
--

utils = {
	Term = ergoterm.Terminal,
}
