-- decks.lua
-- Fusion Deck: pick up to 3 decks (duplicates allowed) in a popup that opens
-- on the first blind select screen of the run (like the Mathy Deck's menu),
-- and the run gets all of their abilities combined.
-- Also holds the 2 Deck (at the bottom). The Mathy Deck lives in mathy.lua.

local FUSION = {
    MAX_PICKS  = 3,
    PER_PAGE   = 8,   -- 4 x 2 grid per tab
    COLUMNS    = 4,
    TILE_SCALE = 0.55,
    SLOT_SCALE = 0.4,

    deck_key = nil,   -- set below from the registered deck's own key

    picked  = {},     -- working selection while the popup is open
    hovered = nil,    -- key of the deck currently shown in the description panel
    version = 0,      -- bumps whenever the selection changes (forces UI rebuild)
    ui      = { hover_name = "Hover a deck", count_text = "" },
}
FusionDecks = FUSION -- global handle, handy for debugging

local function copy_list(t)
    local r = {}
    for i, v in ipairs(t or {}) do r[i] = v end
    return r
end

------------------------------------------------------------------------
-- The deck itself
------------------------------------------------------------------------

local fusion_deck = SMODS.Back({
    key = "fusion",
    atlas = "decks",
    pos = { x = 0, y = 0 },
    config = {},
    loc_txt = {
        name = "Fusion Deck",
        text = {
            "Choose up to {C:attention}3{} decks",
            "when you start the run and",
            "combine their {C:attention}abilities",
            "{C:inactive}(Duplicates allowed)",
        },
    },
    apply = function(self, back)
        -- nothing is chosen yet: the popup opens on the first blind select
        -- screen, and FUSION.fuse() applies the picks then
        G.GAME.fusion_decks = {}
        G.GAME.fusion_prompt = true
    end,
})

-- The registered key already includes the card type and mod prefixes
FUSION.deck_key = fusion_deck.key

------------------------------------------------------------------------
-- Combining abilities
------------------------------------------------------------------------

local function to_plain(x)
    if to_number then return to_number(x) end
    return x
end

local function is_face_card(card)
    local rank = SMODS.Ranks and card.base and SMODS.Ranks[card.base.value]
    if rank then return rank.face and true or false end
    local id = card:get_id()
    return id >= 11 and id <= 13
end

-- Applies the chosen decks to the run that is already going.
-- Vanilla decks only write their numbers into G.GAME.starting_params (which
-- the game copies into the real values while it sets the run up), so after
-- applying them we push whatever changed into the live run ourselves.
function FUSION.fuse(picks)
    local g = G.GAME
    g.fusion_decks = picks -- stored in G.GAME so it is saved with the run
    g.fusion_prompt = false

    local function read()
        local sp = g.starting_params
        return {
            sp = {
                hands = sp.hands, discards = sp.discards, hand_size = sp.hand_size,
                joker_slots = sp.joker_slots, consumable_slots = sp.consumable_slots,
                dollars = sp.dollars, reroll_cost = sp.reroll_cost,
            },
            live = {
                hands = g.round_resets.hands, discards = g.round_resets.discards,
                hand_size = G.hand and G.hand.config.card_limit,
                joker_slots = G.jokers and G.jokers.config.card_limit,
                consumable_slots = G.consumeables and G.consumeables.config.card_limit,
                dollars = to_plain(g.dollars), reroll_cost = g.round_resets.reroll_cost,
            },
        }
    end
    local before = read()
    local had_no_faces = g.starting_params.no_faces
    local had_erratic = g.starting_params.erratic_suits_and_ranks

    -- Deck-building effects (Abandoned / Erratic / Checkered). Queued BEFORE the
    -- decks' own events so later ones (like the 2 Deck) get the last word.
    local needs_checkered = false
    for _, key in ipairs(picks) do
        if key == "b_checkered" then needs_checkered = true end
    end
    G.E_MANAGER:add_event(Event({
        func = function()
            local sp = g.starting_params
            if sp.no_faces and not had_no_faces then
                for i = #G.playing_cards, 1, -1 do
                    local card = G.playing_cards[i]
                    if is_face_card(card) then card:remove() end
                end
            end
            if sp.erratic_suits_and_ranks and not had_erratic then
                local suits, ranks = {}, {}
                for k in pairs(SMODS.Suits) do suits[#suits + 1] = k end
                for k in pairs(SMODS.Ranks) do ranks[#ranks + 1] = k end
                table.sort(suits)
                table.sort(ranks)
                for _, card in ipairs(G.playing_cards or {}) do
                    local suit = pseudorandom_element(suits, pseudoseed("jfs2_erratic"))
                    local rank = pseudorandom_element(ranks, pseudoseed("jfs2_erratic"))
                    SMODS.change_base(card, suit, rank)
                end
            end
            if needs_checkered then
                for _, card in ipairs(G.playing_cards or {}) do
                    local suit = card.base and card.base.suit
                    local new_suit = (suit == "Clubs" and "Spades") or (suit == "Diamonds" and "Hearts") or nil
                    if new_suit then SMODS.change_base(card, new_suit) end
                end
            end
            return true
        end,
    }))

    for _, key in ipairs(picks) do
        local center = G.P_CENTERS[key]
        if center then Back(center):apply_to_run() end
    end

    -- Push the starting_params changes into the live run. If a deck already
    -- changed the live value itself, only the part it missed is added.
    local after = read()
    local function missing(k)
        local d_start = (after.sp[k] or 0) - (before.sp[k] or 0)
        if d_start == 0 then return 0 end
        local d_live = (after.live[k] or 0) - (before.live[k] or 0)
        return d_start - d_live
    end

    local n = missing("hands")
    if n ~= 0 then
        g.round_resets.hands = g.round_resets.hands + n
        g.current_round.hands_left = g.current_round.hands_left + n
    end
    n = missing("discards")
    if n ~= 0 then
        g.round_resets.discards = g.round_resets.discards + n
        g.current_round.discards_left = g.current_round.discards_left + n
    end
    n = missing("hand_size")
    if n ~= 0 and G.hand then G.hand:change_size(n) end
    n = missing("joker_slots")
    if n ~= 0 and G.jokers then G.jokers.config.card_limit = G.jokers.config.card_limit + n end
    n = missing("consumable_slots")
    if n ~= 0 and G.consumeables then G.consumeables.config.card_limit = G.consumeables.config.card_limit + n end
    n = missing("reroll_cost")
    if n ~= 0 then
        g.round_resets.reroll_cost = g.round_resets.reroll_cost + n
        g.current_round.reroll_cost = g.current_round.reroll_cost + n
    end
    n = missing("dollars")
    if n ~= 0 then ease_dollars(n, true) end
end

-- Virtual Back objects for the chosen decks (used for in-run triggers
-- such as Plasma's chip/mult balancing and Anaglyph's double tag).
function FUSION.get_virtual_backs()
    local keys = G.GAME and G.GAME.fusion_decks
    if not keys then return {} end
    if FUSION._cache_src ~= keys then
        FUSION._cache_src = keys
        FUSION._cache = {}
        for _, key in ipairs(keys) do
            local center = G.P_CENTERS[key]
            if center then FUSION._cache[#FUSION._cache + 1] = Back(center) end
        end
    end
    return FUSION._cache
end

local trigger_effect_ref = Back.trigger_effect
function Back:trigger_effect(args)
    if self.effect and self.effect.center and self.effect.center.key == FUSION.deck_key then
        local r1, r2
        for _, vb in ipairs(FUSION.get_virtual_backs()) do
            local a, b = vb:trigger_effect(args)
            if a ~= nil then r1 = a end
            if b ~= nil then r2 = b end
        end
        return r1, r2
    end
    return trigger_effect_ref(self, args)
end

------------------------------------------------------------------------
-- Opening the popup at the start of the run
-- (Driven by a flag in G.GAME instead of an event, so it also survives
-- saving and quitting before a choice was made.)
------------------------------------------------------------------------

function FUSION.can_open_now()
    return G.GAME and G.GAME.fusion_prompt and G.HUD and not G.OVERLAY_MENU
        and G.STATE == G.STATES.BLIND_SELECT and G.STATE_COMPLETE
        and not G.screenwipe and not (G.CONTROLLER and G.CONTROLLER.locked)
end

function FUSION.open_popup()
    if G.OVERLAY_MENU then return end
    FUSION.picked = {}
    FUSION.hovered = nil
    FUSION.ui.hover_name = "Hover a deck"
    FUSION.refresh()

    G.SETTINGS.paused = true
    G.FUNCS.overlay_menu({ definition = FUSION.create_popup() })
end

-- Opens by itself once per run (or once per loaded save). If it gets closed
-- with Esc without choosing, Ctrl+G opens it again.
local game_update_ref = Game.update
function Game:update(dt)
    game_update_ref(self, dt)
    if G.GAME ~= FUSION.watched_game then
        FUSION.watched_game = G.GAME
        FUSION.auto_tried = false
    end
    if not FUSION.auto_tried and FUSION.can_open_now() then
        FUSION.auto_tried = true
        FUSION.open_popup()
    end
end

for _, side in ipairs({ "l", "r" }) do
    SMODS.Keybind({
        key = "fusion_menu_" .. side,
        key_pressed = "g",
        held_keys = { side .. "ctrl" },
        action = function(self)
            if FUSION.can_open_now() then FUSION.open_popup() end
        end,
    })
end

------------------------------------------------------------------------
-- Popup UI
------------------------------------------------------------------------

function FUSION.refresh()
    FUSION.version = FUSION.version + 1
    FUSION.ui.count_text = string.format("Selected: %d / %d", #FUSION.picked, FUSION.MAX_PICKS)
end

-- Collects every Back that exists right now. This is called each time the popup
-- opens / a tab is drawn, so decks from mods that load after this one are included.
function FUSION.get_deck_list()
    local list, seen = {}, {}
    local function add(center)
        if type(center) == "table" and center.set == "Back" and center.key
            and center.key ~= FUSION.deck_key and not center.omit and center.unlocked ~= false
            and not seen[center.key] then
            seen[center.key] = true
            list[#list + 1] = center
        end
    end
    for _, center in ipairs(G.P_CENTER_POOLS.Back or {}) do add(center) end
    for _, center in pairs(G.P_CENTERS) do add(center) end
    table.sort(list, function(x, y)
        local ox, oy = x.order or 1e9, y.order or 1e9
        if ox ~= oy then return ox < oy end
        return x.key < y.key
    end)
    return list
end

local function deck_sprite(center, scale)
    local atlas = G.ASSET_ATLAS[center.atlas or "centers"] or G.ASSET_ATLAS["centers"]
    local sprite = Sprite(0, 0, G.CARD_W * scale, G.CARD_H * scale, atlas, center.pos or { x = 0, y = 0 })
    -- let the button container around the sprite receive hover/click
    sprite.states.hover.can = false
    sprite.states.drag.can = false
    sprite.states.collide.can = false
    return sprite
end

function FUSION.deck_tile(center)
    return {
        n = G.UIT.C,
        config = {
            align = "cm",
            padding = 0.06,
            r = 0.08,
            colour = G.C.UI.TRANSPARENT_DARK,
            hover = true,
            shadow = true,
            button = "fusion_pick",
            func = "fusion_tile_hover",
            ref_table = { key = center.key },
        },
        nodes = { { n = G.UIT.O, config = { object = deck_sprite(center, FUSION.TILE_SCALE) } } },
    }
end

function FUSION.page_definition(_, page)
    local list = FUSION.get_deck_list() -- re-query so late-loading mods' decks show up
    local tile_w = G.CARD_W * FUSION.TILE_SCALE
    local tile_h = G.CARD_H * FUSION.TILE_SCALE
    local rows = {}
    for r = 1, FUSION.PER_PAGE / FUSION.COLUMNS do
        local row = {}
        for c = 1, FUSION.COLUMNS do
            local center = list[(page - 1) * FUSION.PER_PAGE + (r - 1) * FUSION.COLUMNS + c]
            if center then
                row[#row + 1] = FUSION.deck_tile(center)
            else
                row[#row + 1] = { n = G.UIT.B, config = { w = tile_w + 0.12, h = tile_h + 0.12 } }
            end
        end
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.06 }, nodes = row }
    end
    return { n = G.UIT.ROOT, config = { align = "cm", padding = 0.05, colour = G.C.CLEAR }, nodes = rows }
end

function FUSION.slots_definition()
    local w = G.CARD_W * FUSION.SLOT_SCALE
    local h = G.CARD_H * FUSION.SLOT_SCALE
    local nodes = {}
    for i = 1, FUSION.MAX_PICKS do
        local key = FUSION.picked[i]
        local center = key and G.P_CENTERS[key]
        if center then
            nodes[#nodes + 1] = {
                n = G.UIT.C,
                config = {
                    align = "cm", padding = 0.05, r = 0.08, hover = true, shadow = true,
                    colour = G.C.UI.TRANSPARENT_DARK,
                    button = "fusion_unpick",
                    ref_table = { index = i },
                },
                nodes = { { n = G.UIT.O, config = { object = deck_sprite(center, FUSION.SLOT_SCALE) } } },
            }
        else
            nodes[#nodes + 1] = {
                n = G.UIT.C,
                config = { align = "cm", padding = 0.05, r = 0.08, colour = G.C.UI.TRANSPARENT_DARK },
                nodes = { { n = G.UIT.B, config = { w = w, h = h } } },
            }
        end
    end
    return { n = G.UIT.ROOT, config = { align = "cm", padding = 0.05, colour = G.C.CLEAR }, nodes = nodes }
end

function FUSION.description_definition(key)
    local center = key and G.P_CENTERS[key]
    if center then
        local ok, def = pcall(function() return Back(center):generate_UI() end)
        if ok and def then return def end
    end
    return {
        n = G.UIT.ROOT,
        config = { align = "cm", colour = G.C.CLEAR },
        nodes = { { n = G.UIT.T, config = { text = "No description", scale = 0.35, colour = G.C.WHITE } } },
    }
end

function FUSION.create_popup()
    local list = FUSION.get_deck_list()
    local page_count = math.max(1, math.ceil(#list / FUSION.PER_PAGE))

    local tabs = {}
    for p = 1, page_count do
        tabs[#tabs + 1] = {
            label = "Page " .. p,
            chosen = (p == 1),
            tab_definition_function = function() return FUSION.page_definition(list, p) end,
        }
    end

    local grid = create_tabs({
        tabs = tabs,
        tab_h = 4.2,
        tab_w = 6,
        tab_alignment = "tm",
        snap_to_nav = true,
        no_shoulders = true,
        colour = G.C.RED,
        scale = 0.8,
        text_scale = 0.4,
    })

    local info_panel = {
        n = G.UIT.C,
        config = { align = "tm", padding = 0.1, minw = 5.8 },
        nodes = {
            { n = G.UIT.R, config = { align = "cm", minh = 0.6 }, nodes = {
                { n = G.UIT.T, config = { ref_table = FUSION.ui, ref_value = "hover_name", scale = 0.5, colour = G.C.WHITE, shadow = true } },
            } },
            { n = G.UIT.R, config = { align = "cm", padding = 0.05, r = 0.1, colour = G.C.WHITE, emboss = 0.05, minw = 5.6, minh = 1.9 }, nodes = {
                { n = G.UIT.O, config = { id = "fusion_desc", func = "fusion_desc_check", object = Moveable() } },
            } },
            { n = G.UIT.R, config = { align = "cm", padding = 0.05, minh = 0.5 }, nodes = {
                { n = G.UIT.T, config = { ref_table = FUSION.ui, ref_value = "count_text", scale = 0.4, colour = G.C.UI.TEXT_LIGHT } },
            } },
            { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
                { n = G.UIT.O, config = { id = "fusion_slots", func = "fusion_slots_check", object = Moveable() } },
            } },
            { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
                { n = G.UIT.T, config = { text = "Click a slot to remove it", scale = 0.3, colour = G.C.UI.TEXT_INACTIVE } },
            } },
            UIBox_button({
                id = "fusion_confirm_button",
                button = "fusion_confirm",
                func = "fusion_can_confirm",
                label = { "Fuse" },
                colour = G.C.GREEN,
                minw = 3.4,
                minh = 0.7,
                scale = 0.5,
            }),
            UIBox_button({
                id = "fusion_clear_button",
                button = "fusion_clear",
                label = { "Clear" },
                colour = G.C.ORANGE,
                minw = 3.4,
                minh = 0.55,
                scale = 0.4,
            }),
        },
    }

    return create_UIBox_generic_options({
        back_func = "fusion_cancel",
        back_label = "Skip",
        contents = {
            { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
                { n = G.UIT.T, config = { text = "Fusion Deck: choose up to 3 decks", scale = 0.6, colour = G.C.WHITE, shadow = true } },
            } },
            { n = G.UIT.R, config = { align = "tm", padding = 0.1 }, nodes = {
                { n = G.UIT.C, config = { align = "tm", padding = 0.1 }, nodes = { grid } },
                info_panel,
            } },
        },
    })
end

------------------------------------------------------------------------
-- UI callbacks
------------------------------------------------------------------------

-- Runs every frame on each deck tile; remembers the last tile hovered.
G.FUNCS.fusion_tile_hover = function(e)
    if e.states.hover.is then
        local key = e.config.ref_table.key
        if FUSION.hovered ~= key then
            FUSION.hovered = key
            local name = localize({ type = "name_text", key = key, set = "Back" })
            if not name or name == "ERROR" then name = (G.P_CENTERS[key] and G.P_CENTERS[key].name) or key end
            FUSION.ui.hover_name = name
        end
    end
end

-- Rebuilds the description panel when the hovered deck changes.
G.FUNCS.fusion_desc_check = function(e)
    if e.config.fusion_shown ~= FUSION.hovered then
        e.config.fusion_shown = FUSION.hovered
        if e.config.object then e.config.object:remove() end
        e.config.object = UIBox({
            definition = FUSION.description_definition(FUSION.hovered),
            config = { offset = { x = 0, y = 0 }, align = "cm", parent = e },
        })
    end
end

-- Rebuilds the selected-deck slots when the selection changes.
G.FUNCS.fusion_slots_check = function(e)
    if e.config.fusion_version ~= FUSION.version then
        e.config.fusion_version = FUSION.version
        if e.config.object then e.config.object:remove() end
        e.config.object = UIBox({
            definition = FUSION.slots_definition(),
            config = { offset = { x = 0, y = 0 }, align = "cm", parent = e },
        })
    end
end

G.FUNCS.fusion_pick = function(e)
    if #FUSION.picked >= FUSION.MAX_PICKS then
        play_sound("cancel", 1, 0.5)
        return
    end
    FUSION.picked[#FUSION.picked + 1] = e.config.ref_table.key
    play_sound("card1", 1, 0.6)
    FUSION.refresh()
end

G.FUNCS.fusion_unpick = function(e)
    table.remove(FUSION.picked, e.config.ref_table.index)
    play_sound("cardSlide1", 1, 0.6)
    FUSION.refresh()
end

G.FUNCS.fusion_clear = function(e)
    FUSION.picked = {}
    FUSION.refresh()
end

G.FUNCS.fusion_can_confirm = function(e)
    if #FUSION.picked > 0 then
        e.config.colour = G.C.GREEN
        e.config.button = "fusion_confirm"
    else
        e.config.colour = G.C.UI.BACKGROUND_INACTIVE
        e.config.button = nil
    end
end

G.FUNCS.fusion_confirm = function(e)
    if #FUSION.picked == 0 then return end
    local picks = copy_list(FUSION.picked)
    G.FUNCS.exit_overlay_menu()
    FUSION.fuse(picks)
end

-- "Skip": play the run as a plain deck.
G.FUNCS.fusion_cancel = function(e)
    if G.GAME then G.GAME.fusion_prompt = false end
    G.FUNCS.exit_overlay_menu()
end

-- True when the run uses this deck, either directly or inside a Fusion Deck.
local function deck_active(key)
    if not G.GAME then return false end
    local selected = G.GAME.selected_back and G.GAME.selected_back.effect and G.GAME.selected_back.effect.center
    if selected and selected.key == key then return true end
    for _, k in ipairs(G.GAME.fusion_decks or {}) do
        if k == key then return true end
    end
    return false
end

------------------------------------------------------------------------
-- 2 Deck
-- Start with 52 2s. Every round each card has a 1 in (its rank) chance to
-- rank up. Face cards count as 10, and Aces never upgrade.
------------------------------------------------------------------------

local two_deck = SMODS.Back({
    key = "two_deck",
    atlas = "decks",
    pos = { x = 2, y = 0 },
    config = {},
    loc_txt = {
        name = "2 Deck",
        text = {
            "Start the run with {C:attention}52 2s{}",
            "Every round, each card has a",
            "{C:green}1 in its rank{} chance to rank up",
            "Face cards count as {C:attention}10{}",
            "Aces do not upgrade",
        },
    },
    apply = function(self, back)
        -- The deck is built after apply runs, so turn every card into a 2 afterwards.
        G.E_MANAGER:add_event(Event({
            func = function()
                for _, card in ipairs(G.playing_cards or {}) do
                    SMODS.change_base(card, nil, "2")
                end
                return true
            end,
        }))
    end,
})

-- One roll per card. Goes through SMODS' probability system when it is there,
-- so things like Oops! All 6s improve the odds.
local function rolls_rank_up(card, odds)
    if SMODS.pseudorandom_probability then
        return SMODS.pseudorandom_probability(card, "two_deck", 1, odds, "two_deck")
    end
    return pseudorandom("two_deck") < 1 / odds
end

local function rank_up_deck()
    for _, card in ipairs(G.playing_cards or {}) do
        if not SMODS.has_no_rank(card) and card.base.value ~= "Ace" then
            local odds = math.max(1, math.min(card:get_id(), 10)) -- face cards count as 10
            if rolls_rank_up(card, odds) then
                SMODS.modify_rank(card, 1) -- 10 -> J -> Q -> K -> A
            end
        end
    end
end

-- Steamodded calls this at the end of every round (and once at run start).
-- A mod only gets one, so chain onto any existing one.
local previous_reset = SMODS.current_mod.reset_game_globals
function SMODS.current_mod.reset_game_globals(run_start)
    if previous_reset then previous_reset(run_start) end
    if not run_start and deck_active(two_deck.key) then
        rank_up_deck()
    end
end