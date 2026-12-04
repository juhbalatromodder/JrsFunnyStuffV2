-- core.lua
-- Main file of the mod. Loads the other files in order.
-- Atlases must be registered before the files that use them.

local files = {
    "atlas",
    "decks",
    "mathy",       -- Mathy Deck
    "hands",
    "jokers",
    -- "blinds", -- temporarily disabled (Fusion Fiasco); uncomment to re-enable
    "stakes",      -- Aqua / Unpleasant / Maroon / Pantone 448 C / Violet Vessel / Boss
}

for _, file in ipairs(files) do
    local chunk, err = SMODS.load_file(file .. ".lua")
    if chunk then
        chunk()
    else
        error("Failed to load " .. file .. ".lua: " .. tostring(err))
    end
end
