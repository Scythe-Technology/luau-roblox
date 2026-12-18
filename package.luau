--!strict
local pkg = require("@zune/package")

return {
    name = "luau-roblox",
    version = "0.0.0",
    paths = { "src", "README.md", "LICENSE" },
    build = function(b: pkg.Build)
        b.bind({
            luau = {
                aliases = {
                    zune = b.std(),
                    roblox = b.self():path("src"),
                },
            },
        })
    end,
}
