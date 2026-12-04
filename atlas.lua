-- atlas.lua
-- Registers every atlas the mod uses. Each needs both resolutions:
--   assets/1x/<file>   and   assets/2x/<file>  (2x is double the size)

-- Placeholder card (Fusion Deck): 71 x 95
SMODS.Atlas({
    key = "placeholder",
    path = "Placeholder.png",
    px = 71,
    py = 95,
})

-- Decks (71 x 95 per card, one row), used by decks.lua and mathy.lua:
--   x=0 Fusion, 1 Mathy, 2 2 Deck
SMODS.Atlas({
    key = "decks",
    path = "Decks.png",
    px = 71,
    py = 95,
})

-- Jokers (71 x 95 per card, one row):
--   x=0 Jr, 1 Jeremiahdude09, 2 Baguette, 3 Zim, 4 Zimroy, 5 ThatOneGuy
SMODS.Atlas({
    key = "jokers",
    path = "Jokers.png",
    px = 71,
    py = 95,
})

-- Stake chips (29 x 29, one row of 6), used by stakes.lua:
--   x=0 Aqua, 1 Unpleasant, 2 Maroon, 3 Pantone 448 C, 4 Violet Vessel, 5 Boss
SMODS.Atlas({
    key = "stakes",
    path = "Stakes.png",
    px = 29,
    py = 29,
})
