-- Describe: actual namespace and configuration load without the removed registry.
C_AddOns = { GetAddOnMetadata = function() return "12.029" end }
GetBuildInfo = function() return "12.0", "1", "date", 120100 end
WOW_PROJECT_ID = 1
WOW_PROJECT_MAINLINE = 1
WOW_PROJECT_CLASSIC = 2
WOW_PROJECT_CATACLYSM_CLASSIC = 5

local function LoadFile(path)
	local file = assert(io.open(path, "rb"))
	local source = file:read("*a"):gsub("^\239\187\191", "")
	file:close()
	return assert(loadstring(source, "@" .. path))()
end

-- Given namespace initialization with no pre-created test namespaces.
LoadFile("MikSBT.lua")
LoadFile("Compatibility/Client.lua")

-- When configuration and the supported API facade load in manifest order.
for _, path in ipairs({
	"Configuration/ProfileStore.lua", "Configuration/MediaRegistry.lua",
	"Configuration/RuntimeController.lua", "Configuration/ProfileTransfer.lua",
	"API/RestrictedValue.lua", "API/Sounds.lua", "API/Spells.lua",
	"API/Units.lua", "API/Cooldowns.lua", "Compatibility/LegacyAPI.lua",
	"Services/Formatter.lua", "Services/EventRouter.lua",
	"Components/IncomingCombat.lua", "Display/ScrollAreas.lua",
}) do LoadFile(path) end

-- Then all active namespaces exist and compatibility exports are callable.
assert(MikSBT.Configuration.ProfileStore)
assert(MikSBT.Configuration.ProfileTransfer)
assert(MikSBT.Services.Formatter)
assert(MikSBT.Components.IncomingCombat)
assert(MikSBT.Display.ScrollAreas)
assert(type(MikSBT.GetSpellInfo) == "function")
assert(type(MikSBT.HasAura) == "function")
assert(MikSBT.RegisterComponent == nil)

-- Given a clean media registry with no font-loading UI or saved media.
local pepsiPath = "Interface\\AddOns\\MikScrollingBattleText\\Fonts\\pepsi.otf"
local previousPepsiPath = pepsiPath:lower():gsub("\\", "/")
local hasPepsiFile = false
local sharedFonts = {}
C_UIFileAsset = {
	IsKnownFile = function(path)
		if path:lower():gsub("\\", "/") == previousPepsiPath then
			return hasPepsiFile
		end
		return true
	end,
}
MikSBT.translations = { FONT_FILES = { Default = "Fonts\\Default.ttf" } }
LibStub = function()
	return {
		Register = function(_, kind, name, path)
			if kind == "font" then
				assert(C_UIFileAsset.IsKnownFile(path),
					"LibSharedMedia rejected a missing font: " .. path)
				sharedFonts[name] = path
			end
			return true
		end,
		List = function() return {} end,
		RegisterCallback = function() end,
	}
end

-- When media initializes on Forever.
GetBuildInfo = function() return "1.60.1", "1", "date", 16001 end
LoadFile("Compatibility/Client.lua")
LoadFile("MSBTMedia.lua")

-- Then the optional font is listed without an install check.
assert(MikSBT.Media.fonts["MSBT Pepsi"] == pepsiPath,
	"Forever did not register the default Pepsi font path")
assert(MikSBT.Media.fonts.Default == "Fonts\\Default.ttf")
assert(sharedFonts.Default == "Fonts\\Default.ttf")
assert(sharedFonts["MSBT Pepsi"] == nil)

-- A saved alias for the same missing font also stays local.
MikSBT.Profiles = { savedMedia = { fonts = { pepsi = previousPepsiPath } } }
MikSBT.Media.OnVariablesInitialized()
assert(MikSBT.Media.fonts.pepsi == previousPepsiPath)
assert(sharedFonts.pepsi == nil)

-- Once the client recognizes the file, the normal shared registration works.
hasPepsiFile = true
LoadFile("MSBTMedia.lua")
assert(MikSBT.Media.fonts["MSBT Pepsi"] == pepsiPath)
assert(sharedFonts["MSBT Pepsi"] == pepsiPath)

-- The same media bootstrap on Retail retains its stock list.
GetBuildInfo = function() return "12.0", "1", "date", 120100 end
LoadFile("Compatibility/Client.lua")
LoadFile("MSBTMedia.lua")
assert(MikSBT.Media.fonts["MSBT Pepsi"] == nil)
assert(MikSBT.Media.fonts.Default == "Fonts\\Default.ttf")

print("Runtime bootstrap tests passed")
