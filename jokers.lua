-- jokers.lua
-- Sprites come from the "jokers" atlas (see atlas.lua), all on row y = 0:
--   0 Jr, 1 Jeremiahdude09, 2 Baguette, 3 Zim, 4 Zimroy, 5 ThatOneGuy

local ATLAS = "jokers"

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------

local function num(x)
    -- Talisman-safe conversion; harmless without Talisman
    if to_number then return to_number(x) end
    return x
end

local function round2(x)
    return math.floor(x * 100 + 0.5) / 100
end

-- Picks a random entry of `pool`, avoiding `current` when there is a choice.
local function pick_different(pool, current, seed)
    if #pool == 0 then return nil end
    table.sort(pool)
    local choices = {}
    for _, v in ipairs(pool) do
        if v ~= current then choices[#choices + 1] = v end
    end
    if #choices == 0 then choices = pool end
    return (pseudorandom_element(choices, pseudoseed(seed)))
end

-- Poker hands the player has discovered
local function discovered_hands()
    local pool = {}
    if G.GAME and G.GAME.hands then
        for name, hand in pairs(G.GAME.hands) do
            if hand.visible then pool[#pool + 1] = name end
        end
    end
    return pool
end

-- Suits that currently exist in the player's deck
local function deck_suits()
    local seen, pool = {}, {}
    for _, c in ipairs((G.playing_cards) or {}) do
        local suit = c.base and c.base.suit
        local suitless = SMODS.has_no_suit and SMODS.has_no_suit(c)
        if suit and not suitless and not seen[suit] then
            seen[suit] = true
            pool[#pool + 1] = suit
        end
    end
    return pool
end

local function rank_neighbour(rank_key, direction)
    local rank = SMODS.Ranks[rank_key]
    local list = rank and rank[direction]
    return list and list[1]
end

------------------------------------------------------------------------
-- Jr  ($12, Rare)
-- Earn $1 at end of round for every X chips of overkill, where X starts at
-- 500 and is multiplied by 5/3 each ante (rounded to the nearest hundred):
--   ante 1: 500   ante 2: 800   ante 3: 1400   ante 4: 2300 ...
------------------------------------------------------------------------

local function round_to_hundred(x)
    return math.max(100, math.floor(x / 100 + 0.5) * 100)
end

local function jr_threshold(extra, ante)
    ante = ante or (G.GAME and G.GAME.round_resets and G.GAME.round_resets.ante) or 1
    return round_to_hundred(extra.base_chips * (extra.growth ^ (ante - 1)))
end

SMODS.Joker({
    key = "jr",
    atlas = ATLAS,
    pos = { x = 0, y = 0 },
    rarity = 3,
    cost = 12,
    blueprint_compat = false,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = { dollars = 1, base_chips = 500, growth = 5 / 3 } },
    loc_txt = {
        name = "Jr",
        text = {
            "At the end of the round, earn",
            "{C:money}$#1#{} for every {C:chips}#2#{} chips",
            "of {C:attention}overkill",
            "{C:inactive}(Chips needed scale with ante)",
        },
    },
    loc_vars = function(self, info_queue, card)
        return { vars = { card.ability.extra.dollars, jr_threshold(card.ability.extra) } }
    end,
    calc_dollar_bonus = function(self, card)
        local overkill = num(G.GAME.chips) - num(G.GAME.blind.chips)
        if overkill <= 0 then return end
        -- use the ante of the blind that was just beaten
        local ante = (G.GAME.round_resets and (G.GAME.round_resets.blind_ante or G.GAME.round_resets.ante)) or 1
        local per = jr_threshold(card.ability.extra, ante)
        local payout = math.floor(overkill / per) * card.ability.extra.dollars
        if payout > 0 then return payout end
    end,
})

------------------------------------------------------------------------
-- Jeremiahdude09  ($9, Uncommon)
-- Gains +2 Mult when the played hand matches a (discovered) hand type
-- that changes every round.
------------------------------------------------------------------------

local function jeremiah_ensure_hand(card)
    local extra = card.ability.extra
    if extra.hand_set then return end
    local hand = pick_different(discovered_hands(), nil, "jeremiah_init")
    if hand then
        extra.hand = hand
        extra.hand_set = true
    end
end

SMODS.Joker({
    key = "jeremiahdude09",
    atlas = ATLAS,
    pos = { x = 1, y = 0 },
    rarity = 2,
    cost = 9,
    blueprint_compat = true,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = { mult = 0, gain = 2, hand = "High Card", hand_set = false } },
    loc_txt = {
        name = "Jeremiahdude09",
        text = {
            "If {C:attention}hand played{} is a",
            "{C:attention}#2#{}, this card gains {C:mult}+#1#{} Mult",
            "{C:inactive}Hand changes every round",
            "{C:inactive}(Currently {C:mult}+#3#{C:inactive} Mult)",
        },
    },
    loc_vars = function(self, info_queue, card)
        local extra = card.ability.extra
        return { vars = { extra.gain, localize(extra.hand, "poker_hands"), extra.mult } }
    end,
    set_ability = function(self, card, initial, delay_sprites)
        if G.GAME and G.GAME.hands then jeremiah_ensure_hand(card) end
    end,
    add_to_deck = function(self, card, from_debuff)
        jeremiah_ensure_hand(card)
    end,
    calculate = function(self, card, context)
        local extra = card.ability.extra
        if context.before and context.cardarea == G.jokers and not context.blueprint
            and context.scoring_name == extra.hand then
            extra.mult = extra.mult + extra.gain
            return { message = localize("k_upgrade_ex"), colour = G.C.MULT }
        end
        if context.joker_main and extra.mult > 0 then
            return { mult = extra.mult }
        end
        if context.end_of_round and not context.individual and not context.repetition
            and not context.blueprint and not context.game_over then
            local new_hand = pick_different(discovered_hands(), extra.hand, "jeremiah_round")
            if new_hand then
                extra.hand = new_hand
                extra.hand_set = true
                return { message = localize(new_hand, "poker_hands") }
            end
        end
    end,
})

------------------------------------------------------------------------
-- Zim + Zimroy  ($11, Rare)
-- Alternates every round.
--   Zim:    scored Spades / Clubs    -> X1.2 Mult   (sprite x = 3)
--   Zimroy: scored Hearts / Diamonds -> X1.2 Chips  (sprite x = 4)
-- The sprite swaps with the mode; the active mode's label is also
-- highlighted on the card, and a message pops up when it switches.
------------------------------------------------------------------------

local ZIM_SPRITE_X = { zim = 3, zimroy = 4 }

SMODS.Joker({
    key = "zim_zimroy",
    atlas = ATLAS,
    pos = { x = ZIM_SPRITE_X.zim, y = 0 },
    rarity = 3,
    cost = 11,
    blueprint_compat = true,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = { x = 1.2, mode = "zim" } },
    loc_txt = {
        name = "Zim + Zimroy",
        text = {
            "{V:1}Zim:{} Every time a {C:spades}Spades{} or",
            "{C:clubs}Clubs{} is scored, {X:mult,C:white} X#1# {} Mult",
            "{V:2}Zimroy:{} Every time a {C:hearts}Hearts{} or",
            "{C:diamonds}Diamonds{} is scored, {X:chips,C:white} X#1# {} Chips",
        },
    },
    loc_vars = function(self, info_queue, card)
        local zim = card.ability.extra.mode == "zim"
        return {
            vars = {
                card.ability.extra.x,
                colours = {
                    zim and G.C.FILTER or G.C.UI.TEXT_INACTIVE,
                    zim and G.C.UI.TEXT_INACTIVE or G.C.FILTER,
                },
            },
        }
    end,
    -- Keeps the sprite matching the current mode (also covers loading a save).
    update = function(self, card, dt)
        local sprite = card.children and card.children.center
        local want = ZIM_SPRITE_X[card.ability.extra.mode]
        if sprite and want and sprite.sprite_pos and sprite.sprite_pos.x ~= want then
            sprite:set_sprite_pos({ x = want, y = 0 })
        end
    end,
    calculate = function(self, card, context)
        local extra = card.ability.extra
        if context.cardarea == G.play and context.individual and context.other_card then
            local other = context.other_card
            if extra.mode == "zim" and (other:is_suit("Spades") or other:is_suit("Clubs")) then
                return { x_mult = extra.x }
            elseif extra.mode == "zimroy" and (other:is_suit("Hearts") or other:is_suit("Diamonds")) then
                return { x_chips = extra.x }
            end
        end
        if context.end_of_round and not context.individual and not context.repetition
            and not context.blueprint and not context.game_over then
            extra.mode = (extra.mode == "zim") and "zimroy" or "zim"
            if card.children and card.children.center then
                card.children.center:set_sprite_pos({ x = ZIM_SPRITE_X[extra.mode], y = 0 })
            end
            return {
                message = (extra.mode == "zim") and "Zim!" or "Zimroy!",
                colour = (extra.mode == "zim") and G.C.MULT or G.C.CHIPS,
            }
        end
    end,
})

------------------------------------------------------------------------
-- Baguette  ($5, Common)
-- Gains +10 Chips whenever the chosen suit is scored. Suit (which must
-- exist in the deck) changes every round.
------------------------------------------------------------------------

local function baguette_ensure_suit(card)
    local extra = card.ability.extra
    if extra.suit_set then return end
    local suit = pick_different(deck_suits(), nil, "baguette_init")
    if suit then
        extra.suit = suit
        extra.suit_set = true
    end
end

SMODS.Joker({
    key = "baguette",
    atlas = ATLAS,
    pos = { x = 2, y = 0 },
    rarity = 1,
    cost = 5,
    blueprint_compat = true,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = { chips = 0, gain = 10, suit = "Spades", suit_set = false } },
    loc_txt = {
        name = "Baguette",
        text = {
            "Every time a {V:1}#2#{} is scored,",
            "this Joker gains {C:chips}+#1#{} Chips",
            "{C:inactive}Suit changes every round",
            "{C:inactive}(Currently {C:chips}+#3#{C:inactive} Chips)",
        },
    },
    loc_vars = function(self, info_queue, card)
        local extra = card.ability.extra
        return {
            vars = {
                extra.gain,
                localize(extra.suit, "suits_singular"),
                extra.chips,
                colours = { G.C.SUITS[extra.suit] or G.C.FILTER },
            },
        }
    end,
    set_ability = function(self, card, initial, delay_sprites)
        if G.playing_cards and #G.playing_cards > 0 then baguette_ensure_suit(card) end
    end,
    add_to_deck = function(self, card, from_debuff)
        baguette_ensure_suit(card)
    end,
    calculate = function(self, card, context)
        local extra = card.ability.extra
        if context.cardarea == G.play and context.individual and context.other_card
            and not context.blueprint and context.other_card:is_suit(extra.suit) then
            extra.chips = extra.chips + extra.gain
            return {
                message = localize("k_upgrade_ex"),
                colour = G.C.CHIPS,
                message_card = card,
            }
        end
        if context.joker_main and extra.chips > 0 then
            return { chips = extra.chips }
        end
        if context.end_of_round and not context.individual and not context.repetition
            and not context.blueprint and not context.game_over then
            local new_suit = pick_different(deck_suits(), extra.suit, "baguette_round")
            if new_suit then
                extra.suit = new_suit
                extra.suit_set = true
                return { message = localize(new_suit, "suits_plural"), colour = G.C.SUITS[new_suit] }
            end
        end
    end,
})

------------------------------------------------------------------------
-- ThatOneGuy  ($9, Uncommon)
-- First hand of the round with exactly two cards: the left card loses one
-- rank and the right card gains one, unless either card is a 2.
------------------------------------------------------------------------

SMODS.Joker({
    key = "thatoneguy",
    atlas = ATLAS,
    pos = { x = 5, y = 0 },
    rarity = 2,
    cost = 9,
    blueprint_compat = false,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = {} },
    loc_txt = {
        name = "ThatOneGuy",
        text = {
            "If the {C:attention}first hand{} of the round",
            "contains {C:attention}2{} cards, one {C:attention}rank{} of",
            "the {C:attention}left{} card is transferred to the",
            "{C:attention}right{} card, unless either is a {C:attention}2",
        },
    },
    calculate = function(self, card, context)
        if context.before and context.cardarea == G.jokers and not context.blueprint
            and G.GAME.current_round.hands_played == 0
            and context.full_hand and #context.full_hand == 2 then
            local left, right = context.full_hand[1], context.full_hand[2]

            if left:get_id() == 2 or right:get_id() == 2 then return end
            if (SMODS.has_no_rank and (SMODS.has_no_rank(left) or SMODS.has_no_rank(right))) then return end

            local lower = rank_neighbour(left.base.value, "prev")
            local higher = rank_neighbour(right.base.value, "next")
            if not lower or not higher then return end

            SMODS.change_base(left, nil, lower)
            SMODS.change_base(right, nil, higher)

            G.E_MANAGER:add_event(Event({
                trigger = "after",
                delay = 0.1,
                func = function()
                    left:juice_up(0.3, 0.3)
                    right:juice_up(0.3, 0.3)
                    play_sound("card1", 1, 0.6)
                    return true
                end,
            }))
            return { message = "Transfer!", colour = G.C.FILTER }
        end
    end,
})

------------------------------------------------------------------------
-- BATCH 2
--
-- Batch 2 lives on row y = 1 of the "jokers" atlas:
--   0 Woomy, 1 Jax, 2 Evil Jax (a Jax anomaly), 3 C0PYC4T, 4 Yell0w, 5 Andrew
------------------------------------------------------------------------

local BATCH2_SPRITE = { woomy = 0, jax = 1, evil_jax = 2, c0pyc4t = 3, yellow = 5, andrew = 4 }
local BATCH2_ROW = 1

------------------------------------------------------------------------
-- Value scaling (used by Woomy and C0PYC4T)
--
-- Temporarily multiplies a joker's numbers while it calculates, then puts
-- them back. Anything the joker gained or lost during the calculation is kept.
------------------------------------------------------------------------

local SCALE_TOP_KEYS = {
    "mult", "h_mult", "x_mult", "h_x_mult", "t_mult", "t_chips",
    "chips", "h_chips", "x_chips", "p_dollars", "h_dollars", "extra",
}
local SCALE_SKIP = { odds = true, chance = true, rounds = true, round = true }

-- X-style values where 1 means "no effect" and must not be scaled
local function is_multiplicative(key)
    local k = tostring(key):lower()
    return k:sub(1, 1) == "x" or k:sub(1, 3) == "h_x"
        or k:find("xmult", 1, true) ~= nil or k:find("xchips", 1, true) ~= nil
end

local function collect_scalable(tbl, records, seen, depth)
    if seen[tbl] or depth > 4 then return end
    seen[tbl] = true
    for key, value in pairs(tbl) do
        if type(value) == "number" then
            if not SCALE_SKIP[key] and not (is_multiplicative(key) and value == 1) then
                records[#records + 1] = { tbl = tbl, key = key, old = value }
            end
        elseif type(value) == "table" and getmetatable(value) == nil then
            collect_scalable(value, records, seen, depth + 1) -- plain tables only, never Card objects
        end
    end
end

local function with_scaled_values(target, factor, fn)
    local ability = target and target.ability
    if not ability or factor == 1 then return fn() end

    local records, seen = {}, {}
    for _, key in ipairs(SCALE_TOP_KEYS) do
        local value = ability[key]
        if type(value) == "number" then
            if not (is_multiplicative(key) and value == 1) then
                records[#records + 1] = { tbl = ability, key = key, old = value }
            end
        elseif type(value) == "table" and getmetatable(value) == nil then
            collect_scalable(value, records, seen, 1)
        end
    end
    for _, r in ipairs(records) do
        r.scaled = r.old * factor
        r.tbl[r.key] = r.scaled
    end

    local ok, a, b, c = pcall(fn)

    for i = #records, 1, -1 do
        local r = records[i]
        local current = r.tbl[r.key]
        if type(current) == "number" then
            if current == r.scaled then
                r.tbl[r.key] = r.old                       -- untouched: exact restore
            elseif current == 0 or (is_multiplicative(r.key) and current == 1) then
                -- the joker reset this value: leave it reset
            else
                r.tbl[r.key] = r.old + (current - r.scaled) -- keep what it gained or lost
            end
        end
    end

    if not ok then error(a, 0) end
    return a, b, c
end

------------------------------------------------------------------------
-- Woomy  ($13, Rare)
-- Multiplies adjacent Jokers' values by 1.5
------------------------------------------------------------------------

local WOOMY_KEY

local woomy = SMODS.Joker({
    key = "woomy",
    atlas = ATLAS,
    pos = { x = BATCH2_SPRITE.woomy, y = BATCH2_ROW },
    rarity = 3,
    cost = 13,
    blueprint_compat = false,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = { factor = 1.5 } },
    loc_txt = {
        name = "Woomy",
        text = {
            "Multiplies adjacent Jokers'",
            "values by {C:attention}#1#{}",
        },
    },
    loc_vars = function(self, info_queue, card)
        return { vars = { card.ability.extra.factor } }
    end,
})
WOOMY_KEY = woomy.key

local function woomy_factor_for(card)
    if not G.jokers or not card.config or not card.config.center then return 1 end
    if card.config.center.key == WOOMY_KEY then return 1 end -- Woomys don't boost each other
    local cards = G.jokers.cards
    local factor = 1
    for i, c in ipairs(cards) do
        if c == card then
            for _, j in ipairs({ i - 1, i + 1 }) do
                local neighbour = cards[j]
                if neighbour and neighbour.config.center.key == WOOMY_KEY and not neighbour.debuff then
                    factor = factor * neighbour.ability.extra.factor
                end
            end
            break
        end
    end
    return factor
end

local calculate_joker_ref = Card.calculate_joker
function Card:calculate_joker(context)
    local factor = woomy_factor_for(self)
    if factor == 1 then return calculate_joker_ref(self, context) end
    return with_scaled_values(self, factor, function()
        return calculate_joker_ref(self, context)
    end)
end

------------------------------------------------------------------------
-- Jax
-- Each round there is a chance of an anomaly. It is either a typo in the
-- blind's name in the HUD, or Jax turning into Evil Jax. Press the right
-- arrow key if you spot one.
-- A correct call gains +8 Mult, and so does correctly calling none.
------------------------------------------------------------------------

local function utf8_chars(s)
    local t = {}
    for _, code in utf8.codes(s) do t[#t + 1] = utf8.char(code) end
    return t
end

-- Gives a name a visible typo: swapped, dropped, doubled or replaced letter.
local function corrupt_text(text, seed)
    local ok, chars = pcall(utf8_chars, text or "")
    if not ok or #chars < 3 then return (text or "") .. "!" end

    local function is_letter(c) return c:match("^%a$") ~= nil end
    local letters = {}
    for i, c in ipairs(chars) do
        if is_letter(c) then letters[#letters + 1] = i end
    end
    if #letters < 3 then return text .. "!" end

    local pos = letters[math.floor(pseudorandom(seed .. "_pos") * #letters) + 1]
    local method = math.floor(pseudorandom(seed .. "_method") * 4) + 1
    local out = {}
    for i, c in ipairs(chars) do out[i] = c end

    if method == 1 and out[pos + 1] and is_letter(out[pos + 1]) and out[pos + 1] ~= out[pos] then
        out[pos], out[pos + 1] = out[pos + 1], out[pos]
    elseif method == 3 then
        table.insert(out, pos, out[pos])
    elseif method == 4 then
        local idx = math.floor(pseudorandom(seed .. "_letter") * 26) + 1
        local letter = ("abcdefghijklmnopqrstuvwxyz"):sub(idx, idx)
        if out[pos]:match("%u") then letter = letter:upper() end
        if letter == out[pos] then letter = (letter:lower() == "e") and "a" or "e" end
        out[pos] = letter
    else
        table.remove(out, pos)
    end

    local result = table.concat(out)
    if result == text then result = text .. "." end
    return result
end

local function jax_restore_name()
    if G.GAME and G.GAME.jax_original_name and G.GAME.blind then
        G.GAME.blind.loc_name = G.GAME.jax_original_name
    end
    if G.GAME then G.GAME.jax_original_name = nil end
end

local jax = SMODS.Joker({
    key = "jax",
    atlas = ATLAS,
    pos = { x = BATCH2_SPRITE.jax, y = BATCH2_ROW },
    rarity = 1,
    cost = 4,
    blueprint_compat = true,
    eternal_compat = true,
    perishable_compat = false,
    unlocked = true,
    discovered = true,
    config = { extra = { mult = 0, gain = 8, chance = 0.5 } },
    loc_txt = {
        name = "Jax",
        text = {
            "Each round, an {C:attention}anomaly{} may appear in",
            "the blind or on this Joker. If you",
            "spot one, press the {C:attention}right arrow{} key",
            "This Joker gains {C:mult}+#1#{} Mult",
            "for each correct call",
            "{C:inactive}(Currently {C:mult}+#2#{C:inactive} Mult)",
        },
    },
    loc_vars = function(self, info_queue, card)
        return { vars = { card.ability.extra.gain, card.ability.extra.mult } }
    end,
    -- Evil Jax only shows while an "evil" anomaly is active this round.
    update = function(self, card, dt)
        local sprite = card.children and card.children.center
        if not sprite or not sprite.sprite_pos then return end
        local evil = G.GAME and G.GAME.jax_pending and G.GAME.jax_present and G.GAME.jax_kind == "evil"
        local want = evil and BATCH2_SPRITE.evil_jax or BATCH2_SPRITE.jax
        if sprite.sprite_pos.x ~= want or sprite.sprite_pos.y ~= BATCH2_ROW then
            sprite:set_sprite_pos({ x = want, y = BATCH2_ROW })
        end
    end,
    remove_from_deck = function(self, card, from_debuff)
        if from_debuff or not G.GAME or not G.jokers then return end
        for _, other in ipairs(G.jokers.cards) do
            if other ~= card and other.config.center.key == card.config.center.key then return end
        end
        jax_restore_name()
        G.GAME.jax_pending = false
    end,
    calculate = function(self, card, context)
        local extra = card.ability.extra

        -- A new round: roll for an anomaly (shared by every Jax)
        if context.setting_blind and not context.blueprint then
            local round_key = tostring(G.GAME.round) .. ":" .. tostring(G.GAME.blind and G.GAME.blind.name)
            if G.GAME.jax_round ~= round_key then
                jax_restore_name()
                G.GAME.jax_round = round_key
                G.GAME.jax_present = pseudorandom("jax_anomaly") < extra.chance
                G.GAME.jax_called = false
                G.GAME.jax_pending = true
                G.GAME.jax_kind = nil
                if G.GAME.jax_present then
                    G.GAME.jax_kind = (pseudorandom("jax_kind") < 0.5) and "evil" or "typo"
                    if G.GAME.jax_kind == "typo" and G.GAME.blind then
                        local original = G.GAME.blind.loc_name or G.GAME.blind.name
                        G.GAME.jax_original_name = original
                        G.GAME.blind.loc_name = corrupt_text(original, "jax_corrupt")
                    end
                end
            end
        end

        -- Round over: check the player's call
        if context.end_of_round and not context.individual and not context.repetition
            and not context.blueprint and not context.game_over
            and G.GAME.jax_round and extra.resolved_round ~= G.GAME.jax_round then
            extra.resolved_round = G.GAME.jax_round
            jax_restore_name()
            G.GAME.jax_pending = false

            local present, called = G.GAME.jax_present, G.GAME.jax_called
            if present == called then
                extra.mult = extra.mult + extra.gain
                return {
                    message = present and "Spotted!" or "All clear!",
                    colour = G.C.MULT,
                }
            end
            extra.mult = 0
            return {
                message = present and "Missed it!" or "False alarm!",
                colour = G.C.RED,
            }
        end

        if context.joker_main and extra.mult > 0 then
            return { mult = extra.mult }
        end
    end,
})

SMODS.Keybind({
    key = "jax_call",
    key_pressed = "right",
    action = function(self)
        if G.GAME and G.GAME.jax_pending then
            G.GAME.jax_called = true
            play_sound("button", 1.1, 0.4)
        end
    end,
})

------------------------------------------------------------------------
-- C0PYC4T  ($11, Rare)
-- Copies the Joker to the left, with all of its values multiplied by 1.2
------------------------------------------------------------------------

SMODS.Joker({
    key = "c0pyc4t",
    atlas = ATLAS,
    pos = { x = BATCH2_SPRITE.c0pyc4t, y = BATCH2_ROW },
    rarity = 3,
    cost = 11,
    blueprint_compat = false,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = { factor = 1.2 } },
    loc_txt = {
        name = "C0PYC4T",
        text = {
            "Copies the {C:attention}Joker{} to the left,",
            "but all of its values are",
            "multiplied by {C:attention}#1#{}",
        },
    },
    loc_vars = function(self, info_queue, card)
        return { vars = { card.ability.extra.factor } }
    end,
    calculate = function(self, card, context)
        if not G.jokers then return end
        local left
        for i, c in ipairs(G.jokers.cards) do
            if c == card then left = G.jokers.cards[i - 1] break end
        end
        if not left or left == card or not left.config.center.blueprint_compat then return end

        return with_scaled_values(left, card.ability.extra.factor, function()
            return SMODS.blueprint_effect(card, left, context)
        end)
    end,
})

------------------------------------------------------------------------
-- Yell0w
-- Every scored face card gives X1.2 Mult
------------------------------------------------------------------------

SMODS.Joker({
    key = "yellow",
    atlas = ATLAS,
    pos = { x = BATCH2_SPRITE.yellow, y = BATCH2_ROW },
    rarity = 2,
    cost = 8,
    blueprint_compat = true,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = { x = 1.2 } },
    loc_txt = {
        name = "Yell0w",
        text = {
            "Every scored {C:attention}face{} card",
            "gives {X:mult,C:white} X#1# {} Mult",
        },
    },
    loc_vars = function(self, info_queue, card)
        return { vars = { card.ability.extra.x } }
    end,
    calculate = function(self, card, context)
        if context.cardarea == G.play and context.individual and context.other_card
            and not context.other_card.debuff and context.other_card:is_face() then
            return { x_mult = card.ability.extra.x }
        end
    end,
})

------------------------------------------------------------------------
-- Andrew
-- +1 card selection. Six-card poker hands (see hands.lua) need him.
------------------------------------------------------------------------

SMODS.Joker({
    key = "andrew",
    atlas = ATLAS,
    pos = { x = BATCH2_SPRITE.andrew, y = BATCH2_ROW },
    rarity = 3,
    cost = 20,
    blueprint_compat = false,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = { extra_cards = 1 } },
    loc_txt = {
        name = "Andrew",
        text = {
            "{C:purple}+#1#{} Card Selection",
            "{C:inactive}(Unlocks {C:attention}six-card{C:inactive} hands)",
        },
    },
    loc_vars = function(self, info_queue, card)
        return { vars = { card.ability.extra.extra_cards } }
    end,
    add_to_deck = function(self, card, from_debuff)
        SMODS.change_play_limit(card.ability.extra.extra_cards)
        SMODS.change_discard_limit(card.ability.extra.extra_cards)
    end,
    remove_from_deck = function(self, card, from_debuff)
        SMODS.change_play_limit(-card.ability.extra.extra_cards)
        SMODS.change_discard_limit(-card.ability.extra.extra_cards)
    end,
})
------------------------------------------------------------------------
-- BATCH 3 (atlas row y = 2)
--   0 Sine, 1 Cosine, 2 Tangent, 3 Rachel, 4 Astra
------------------------------------------------------------------------

local BATCH3_SPRITE = { sine = 0, cosine = 1, tangent = 2, rachel = 3, astra = 4 }
local BATCH3_ROW = 2

JFS2 = JFS2 or {}

------------------------------------------------------------------------
-- Sine / Cosine / Tangent
--
-- All three read one shared angle that goes up 30 degrees every hand you play:
--   Sine    +Mult    = 10 x (1 + sin angle)        0 to 20
--   Cosine  money    = 4  x (1 + cos angle)        $0 to $8 at end of round
--   Tangent +Chips   = 40 x |tan angle|, max 300   spikes near 90 and 270
-- Own 2 of the 3 and the missing one is added to your next shop (once per run).
-- Own all 3 to unlock the Mathy Deck, and to switch on a different trio ability
-- for each one (they lean on sin^2 + cos^2 = 1, so when one is up the other is down):
--   Sine    also gives X(1 + 0.5 sin^2) Mult          X1 to X1.5
--   Cosine  also earns $ each hand = 2 cos^2, rounded  $0 to $2
--   Tangent also gives X(1 + 0.5 min(1, |tan|)) Chips  X1 to X1.5
------------------------------------------------------------------------

local ANGLE_STEP = 30
local TRIO_FACTOR = 0.5 -- strength of the trio abilities (see header)
local TRIG_KEYS = {} -- filled in below, once the jokers exist

local function trig_angle()
    return ((G.GAME and G.GAME.jfs2_angle) or 0) % 360
end

local function trig_radians()
    return math.rad(trig_angle())
end

local function sine_mult()
    return round2(10 * (1 + math.sin(trig_radians())))
end

local function cosine_dollars()
    return math.floor(4 * (1 + math.cos(trig_radians())) + 0.5)
end

local function tangent_chips()
    return math.floor(math.min(300, 40 * math.abs(math.tan(trig_radians()))) + 0.5)
end

-- Trio abilities (only used while all three are owned)
local function sine_trio_x()
    return round2(1 + TRIO_FACTOR * math.sin(trig_radians()) ^ 2)
end

local function cosine_trio_dollars()
    return math.floor(2 * math.cos(trig_radians()) ^ 2 + 0.5)
end

local function tangent_trio_x()
    return round2(1 + TRIO_FACTOR * math.min(1, math.abs(math.tan(trig_radians()))))
end

-- Every trig joker calls this after a hand; only the first call per hand counts.
local function advance_angle()
    local stamp = tostring(G.GAME.round) .. ":" .. tostring(G.GAME.current_round.hands_played)
    if G.GAME.jfs2_angle_stamp == stamp then return end
    G.GAME.jfs2_angle_stamp = stamp
    G.GAME.jfs2_angle = ((G.GAME.jfs2_angle or 0) + ANGLE_STEP) % 360
end

-- How many of the three you own, and which one is missing (if any).
local function trig_owned()
    local count, missing = 0, nil
    for _, key in ipairs(TRIG_KEYS) do
        if next(SMODS.find_card(key)) then count = count + 1 else missing = key end
    end
    return count, missing
end

function JFS2.owns_all_trig()
    return #TRIG_KEYS == 3 and (trig_owned()) == 3
end

local function trio_active()
    return G.jokers ~= nil and G.jokers.cards ~= nil and JFS2.owns_all_trig()
end

-- Colour for the "all three together" line on the cards: lit up once it's active.
local function trio_colour()
    return trio_active() and G.C.GREEN or G.C.UI.TEXT_INACTIVE
end

-- With 2 of the 3, the third replaces the last Joker in the shop. Only ever once.
local function offer_missing_trig()
    if not G.GAME or G.GAME.jfs2_trig_offered or G.GAME.jfs2_trig_pending then return end
    local count, missing = trig_owned()
    if count ~= 2 or not missing then return end
    G.GAME.jfs2_trig_pending = true

    G.E_MANAGER:add_event(Event({
        trigger = "after",
        delay = 0.4,
        func = function()
            G.GAME.jfs2_trig_pending = false
            if not G.shop_jokers then return true end -- no shop yet: try again next time

            for _, shop_card in ipairs(G.shop_jokers.cards) do
                if shop_card.config.center.key == missing then
                    G.GAME.jfs2_trig_offered = true -- it already turned up on its own
                    return true
                end
            end

            local last = G.shop_jokers.cards[#G.shop_jokers.cards]
            if last and #G.shop_jokers.cards >= G.shop_jokers.config.card_limit then
                G.shop_jokers:remove_card(last)
                last:remove()
            end
            local card = create_card("Joker", G.shop_jokers, nil, nil, nil, nil, missing, "jfs2_trig_offer")
            create_shop_card_ui(card, "Joker", G.shop_jokers)
            G.shop_jokers:emplace(card)
            card:start_materialize()
            G.GAME.jfs2_trig_offered = true
            return true
        end,
    }))
end

-- Checked right after a trig joker is bought or otherwise added.
local function check_trig_trio()
    G.E_MANAGER:add_event(Event({
        func = function()
            if JFS2.owns_all_trig() then
                check_for_unlock({ type = "jfs2_trig_trio" }) -- unlocks the Mathy Deck
            end
            return true
        end,
    }))
end

local function trig_calculate(card, context)
    if context.after and not context.blueprint then
        advance_angle()
    end
    if context.starting_shop and not context.blueprint then
        offer_missing_trig()
    end
end

local sine = SMODS.Joker({
    key = "sine",
    atlas = ATLAS,
    pos = { x = BATCH3_SPRITE.sine, y = BATCH3_ROW },
    rarity = 2,
    cost = 6,
    blueprint_compat = true,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = {} },
    loc_txt = {
        name = "Sine",
        text = {
            "{C:mult}+#1#{} Mult",
            "{C:inactive}10 x (1 + sin of the angle){}",
            "The shared angle goes up {C:attention}30{}",
            "degrees every hand played",
            "{V:1}All three together:{} {X:mult,C:white} X#3# {} Mult",
            "{C:inactive}Angle: #2# degrees{}",
        },
    },
    loc_vars = function(self, info_queue, card)
        return { vars = { sine_mult(), trig_angle(), sine_trio_x(), colours = { trio_colour() } } }
    end,
    add_to_deck = function(self, card, from_debuff) check_trig_trio() end,
    calculate = function(self, card, context)
        trig_calculate(card, context)
        if context.joker_main then
            local effect = { mult = sine_mult() }
            if trio_active() then
                local x = sine_trio_x()
                if x > 1 then effect.x_mult = x end -- trio ability
            end
            return effect
        end
    end,
})

local cosine = SMODS.Joker({
    key = "cosine",
    atlas = ATLAS,
    pos = { x = BATCH3_SPRITE.cosine, y = BATCH3_ROW },
    rarity = 2,
    cost = 6,
    blueprint_compat = true,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = {} },
    loc_txt = {
        name = "Cosine",
        text = {
            "Earn {C:money}$#1#{} at end of round",
            "{C:inactive}4 x (1 + cos of the angle), rounded{}",
            "The shared angle goes up {C:attention}30{}",
            "degrees every hand played",
            "{V:1}All three together:{} earn {C:money}$#3#{} each hand",
            "{C:inactive}Angle: #2# degrees{}",
        },
    },
    loc_vars = function(self, info_queue, card)
        return { vars = { cosine_dollars(), trig_angle(), cosine_trio_dollars(), colours = { trio_colour() } } }
    end,
    add_to_deck = function(self, card, from_debuff) check_trig_trio() end,
    calc_dollar_bonus = function(self, card)
        local dollars = cosine_dollars()
        if dollars > 0 then return dollars end
    end,
    calculate = function(self, card, context)
        trig_calculate(card, context)
        if context.joker_main and trio_active() then
            local dollars = cosine_trio_dollars() -- trio ability
            if dollars > 0 then return { dollars = dollars } end
        end
    end,
})

local tangent = SMODS.Joker({
    key = "tangent",
    atlas = ATLAS,
    pos = { x = BATCH3_SPRITE.tangent, y = BATCH3_ROW },
    rarity = 3,
    cost = 8,
    blueprint_compat = true,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = {} },
    loc_txt = {
        name = "Tangent",
        text = {
            "{C:chips}+#1#{} Chips",
            "{C:inactive}40 x |tan of the angle|, max 300{}",
            "The shared angle goes up {C:attention}30{}",
            "degrees every hand played",
            "{V:1}All three together:{} {X:chips,C:white} X#3# {} Chips",
            "{C:inactive}Angle: #2# degrees{}",
        },
    },
    loc_vars = function(self, info_queue, card)
        return { vars = { tangent_chips(), trig_angle(), tangent_trio_x(), colours = { trio_colour() } } }
    end,
    add_to_deck = function(self, card, from_debuff) check_trig_trio() end,
    calculate = function(self, card, context)
        trig_calculate(card, context)
        if context.joker_main then
            local effect = {}
            local chips = tangent_chips()
            if chips > 0 then effect.chips = chips end
            if trio_active() then
                local x = tangent_trio_x()
                if x > 1 then effect.x_chips = x end -- trio ability
            end
            if next(effect) then return effect end
        end
    end,
})

TRIG_KEYS[1], TRIG_KEYS[2], TRIG_KEYS[3] = sine.key, cosine.key, tangent.key

------------------------------------------------------------------------
-- Rachel  ($7, Uncommon)
-- Gains +5 Mult for each new music track heard
------------------------------------------------------------------------

-- Steamodded records the track the game is playing in SMODS.previous_track on
-- every sound update, vanilla and modded tracks alike. (SMODS.Sound:get_current_music
-- only knows about modded tracks, so it never sees the vanilla ones.)
local function current_music_track()
    local track = SMODS.previous_track
    if type(track) == "string" and track ~= "" then return track end
end

SMODS.Joker({
    key = "rachel",
    atlas = ATLAS,
    pos = { x = BATCH3_SPRITE.rachel, y = BATCH3_ROW },
    rarity = 2,
    cost = 7,
    blueprint_compat = true,
    eternal_compat = true,
    perishable_compat = false,
    unlocked = true,
    discovered = true,
    config = { extra = { mult = 0, gain = 5, heard = {} } },
    loc_txt = {
        name = "Rachel",
        text = {
            "This Joker gains {C:mult}+#1#{} Mult",
            "for each new music track heard",
            "{C:inactive}(Currently {C:mult}+#2#{C:inactive} Mult){}",
        },
    },
    loc_vars = function(self, info_queue, card)
        return { vars = { card.ability.extra.gain, card.ability.extra.mult } }
    end,
    -- whatever is playing when she joins is the starting point, not a new track
    add_to_deck = function(self, card, from_debuff)
        local track = current_music_track()
        if track then card.ability.extra.heard[track] = true end
    end,
    update = function(self, card, dt)
        if card.area ~= G.jokers or not card.added_to_deck then return end
        local track = current_music_track()
        local extra = card.ability.extra
        if track and not extra.heard[track] then
            extra.heard[track] = true
            extra.mult = extra.mult + extra.gain
            card_eval_status_text(card, "extra", nil, nil, nil, {
                message = localize({ type = "variable", key = "a_mult", vars = { extra.gain } }),
                colour = G.C.MULT,
            })
        end
    end,
    calculate = function(self, card, context)
        if context.joker_main and card.ability.extra.mult > 0 then
            return { mult = card.ability.extra.mult }
        end
    end,
})

------------------------------------------------------------------------
-- Astra  ($8, Uncommon, same as Yell0w)
-- Every scored face card gives X1.1 Chips
------------------------------------------------------------------------

SMODS.Joker({
    key = "astra",
    atlas = ATLAS,
    pos = { x = BATCH3_SPRITE.astra, y = BATCH3_ROW },
    rarity = 2,
    cost = 8,
    blueprint_compat = true,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = { x = 1.1 } },
    loc_txt = {
        name = "Astra",
        text = {
            "Every scored {C:attention}face{} card",
            "gives {X:chips,C:white} X#1# {} Chips",
        },
    },
    loc_vars = function(self, info_queue, card)
        return { vars = { card.ability.extra.x } }
    end,
    calculate = function(self, card, context)
        if context.cardarea == G.play and context.individual and context.other_card
            and not context.other_card.debuff and context.other_card:is_face() then
            return { x_chips = card.ability.extra.x }
        end
    end,
})

------------------------------------------------------------------------
-- A-90 (Uncommon)
-- Can appear at any time during a run, on any screen. Randomly appears at a random screen position. After 0.5 seconds, movement
-- during the following 1 second triggers the wiki jumpscare and destroys a
-- random non-eternal Joker. Staying still lets A-90 disappear harmlessly.
-- Once A-90 reaches the center a stop sign is shown over him; it goes away 0.25s before
-- the attack ends, or as soon as the jumpscare happens.
-- Wiki assets go in assets/a90/face.png, assets/a90/jumpscare.png and
-- assets/a90/stopsign.png, and assets/sounds/a90_warning.ogg +
-- assets/sounds/a90_jumpscare.ogg.
------------------------------------------------------------------------

local A90_KEY = "j_" .. SMODS.current_mod.prefix .. "_a90"
local A90_MOD_PATH = SMODS.current_mod.path
local A90 = {
    MIN_WAIT = 5, MAX_WAIT = 10,
    GRACE = 0.5, WINDOW = 1.0,
    SIGN_HIDE_BEFORE_END = 0.25, -- the stop sign disappears this long before the attack ends
    SIGN_SIZE = 0.3,             -- stop sign size, as a fraction of the screen height
    phase = "idle", t = 0, armed = false, moved = false,
    count = 0, clock = 0, next_at = nil, flash = 0,
    x = 0.5, y = 0.5,
}

local function a90_register_sound(name)
    for _, ext in ipairs({ ".ogg", ".wav", ".mp3" }) do
        if NFS.getInfo(A90_MOD_PATH .. "assets/sounds/" .. name .. ext) then
            return SMODS.Sound({ key = name, path = name .. ext }).key
        end
    end
end
A90.sound_warning = a90_register_sound("a90_warning")
A90.sound_jumpscare = a90_register_sound("a90_jumpscare")
local function a90_play(key) if key then play_sound(key, 1, 1) end end

local function a90_attackers()
    local list = {}
    if G.jokers then
        for _, card in ipairs(SMODS.find_card(A90_KEY)) do
            if not card.debuff then list[#list + 1] = card end
        end
    end
    return list
end
local function a90_schedule()
    A90.clock = 0
    A90.next_at = A90.MIN_WAIT + pseudorandom("a90_when") * (A90.MAX_WAIT - A90.MIN_WAIT)
end
local function a90_start(attackers)
    A90.phase, A90.t, A90.armed, A90.moved = "attack", 0, false, false
    A90.count = #attackers
    -- Keep the face away from the edges and randomize its position each time.
    A90.x = 0.12 + love.math.random() * 0.76
    A90.y = 0.12 + love.math.random() * 0.76
    a90_play(A90.sound_warning)
end
local function a90_punish(count)
    if not G.jokers then return end
    for _ = 1, count do
        local candidates = {}
        for _, joker in ipairs(G.jokers.cards) do
            if not joker.getting_sliced and not SMODS.is_eternal(joker, { destroy_cards = true }) then
                candidates[#candidates + 1] = joker
            end
        end
        if #candidates == 0 then break end
        local victim = pseudorandom_element(candidates, pseudoseed("a90_victim"))
        card_eval_status_text(victim, "extra", nil, nil, nil, { message = "A-90!", colour = G.C.RED })
        SMODS.destroy_cards(victim)
    end
end
local function a90_finish(caught)
    local attackers = a90_attackers()
    A90.phase, A90.armed = "idle", false
    if caught then
        A90.flash = 0.25
        a90_play(A90.sound_jumpscare)
        if G.ROOM then G.ROOM.jiggle = (G.ROOM.jiggle or 0) + 6 end
        a90_punish(math.max(A90.count, 1))
    elseif attackers[1] then
        card_eval_status_text(attackers[1], "extra", nil, nil, nil, { message = "Safe", colour = G.C.GREEN })
    end
    a90_schedule()
end
local function a90_step(dt)
    if A90.flash > 0 then A90.flash = math.max(0, A90.flash - dt) end
    if A90.phase == "attack" then
        A90.t = A90.t + dt
        if not A90.armed and A90.t >= A90.GRACE then
            -- After the reaction grace period, A-90 snaps to the screen center.
            A90.armed = true
            A90.x, A90.y = 0.5, 0.5
        end
        if A90.armed and A90.moved then
            A90.phase = "jumpscare"
            A90.t = 0
            A90.armed = false
            a90_play(A90.sound_jumpscare)
            if G.ROOM then G.ROOM.jiggle = (G.ROOM.jiggle or 0) + 6 end
            a90_punish(math.max(A90.count, 1))
        elseif A90.t >= A90.GRACE + A90.WINDOW then
            a90_finish(false)
        end
        return
    elseif A90.phase == "jumpscare" then
        A90.t = A90.t + dt
        if A90.t >= 0.65 then a90_schedule(); A90.phase = "idle" end
        return
    end
    local attackers = a90_attackers()
    if #attackers == 0 then A90.next_at = nil; return end
    -- A-90 can attack anywhere (shop, blind select, packs, scoring, menus...),
    -- as long as a run is going. Not on the game over screen.
    if G.STATE == G.STATES.GAME_OVER then return end
    if not A90.next_at then a90_schedule() end
    A90.clock = A90.clock + dt
    if A90.clock >= A90.next_at then a90_start(attackers) end
end

local a90_update_ref = Game.update
function Game:update(dt) a90_update_ref(self, dt); a90_step(dt) end

local function a90_input()
    if A90.phase == "attack" and A90.armed then A90.moved = true end
end
local function a90_wrap(name, check)
    local ref = love[name]
    love[name] = function(...)
        if not check or check(...) then a90_input() end
        if ref then return ref(...) end
    end
end
for _, name in ipairs({ "keypressed", "keyreleased", "textinput", "mousepressed", "mousereleased",
    "wheelmoved", "gamepadpressed", "gamepadreleased", "touchpressed" }) do a90_wrap(name) end
a90_wrap("mousemoved", function(x, y, dx, dy) return (dx or 0) ~= 0 or (dy or 0) ~= 0 end)

local function a90_image(which)
    A90.images = A90.images or {}
    if A90.images[which] == nil then
        A90.images[which] = false
        local path = A90_MOD_PATH .. "assets/a90/" .. which .. ".png"
        if NFS.getInfo(path) then
            local ok, img = pcall(function() return love.graphics.newImage(love.image.newImageData(NFS.newFileData(path))) end)
            if ok then img:setFilter("nearest", "nearest"); A90.images[which] = img end
        end
    end
    return A90.images[which] or nil
end
-- Draw a procedural red/black static field behind A-90. This avoids needing
-- a separate static texture and keeps the effect working at any resolution.
local function a90_draw_static(w, h)
    love.graphics.setColor(0.35, 0.015, 0.025, 1)
    love.graphics.rectangle("fill", 0, 0, w, h)
    local t = love.timer and love.timer.getTime and love.timer.getTime() or 0
    local bands = math.max(45, math.floor(h / 5))
    for i = 0, bands do
        local v = math.abs(math.sin(i * 127.1 + t * 31.7) * math.cos(i * 19.19 + t * 17.3))
        local y = (i / bands) * h
        local hh = 1 + math.floor(v * 5)
        if v > 0.43 then
            love.graphics.setColor(0.8 + v * 0.2, 0.015, 0.025, 0.22 + v * 0.55)
        else
            love.graphics.setColor(0.025, 0.005, 0.01, 0.3 + v * 0.5)
        end
        love.graphics.rectangle("fill", 0, y, w, hh)
    end
    -- Fine speckle noise, with deterministic positions that shift over time.
    local speckles = math.min(1400, math.floor(w * h / 900))
    for i = 1, speckles do
        local sx = (math.abs(math.sin(i * 12.9898 + t * 9.1)) % 1) * w
        local sy = (math.abs(math.sin(i * 78.233 + t * 13.7)) % 1) * h
        local v = math.abs(math.sin(i * 4.123 + t * 27.1))
        if v > 0.48 then
            love.graphics.setColor(1, 0.04 + v * 0.08, 0.05, 0.45 + v * 0.45)
        else
            love.graphics.setColor(0.01, 0, 0.005, 0.55)
        end
        love.graphics.rectangle("fill", sx, sy, 1 + v * 2, 1 + v * 2)
    end
end

-- The stop sign is drawn right on top of A-90 (same spot, drawn after the face).
-- Uses assets/a90/stopsign.png when it exists, otherwise draws a plain red one.
local function a90_draw_stop_sign(w, h)
    local cx, cy, size = w * A90.x, h * A90.y, h * A90.SIGN_SIZE
    local sign = a90_image("stopsign")
    love.graphics.setColor(1, 1, 1, 1)
    if sign then
        local scale = math.min(size / sign:getWidth(), size / sign:getHeight())
        love.graphics.draw(sign, cx, cy, 0, scale, scale, sign:getWidth() / 2, sign:getHeight() / 2)
        return
    end
    local function octagon(radius)
        local points = {}
        for i = 0, 7 do
            local angle = math.pi / 8 + i * math.pi / 4
            points[#points + 1] = cx + math.cos(angle) * radius
            points[#points + 1] = cy + math.sin(angle) * radius
        end
        return points
    end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.polygon("fill", octagon(size * 0.5))
    love.graphics.setColor(0.8, 0.05, 0.05, 1)
    love.graphics.polygon("fill", octagon(size * 0.45))
    A90.sign_fonts = A90.sign_fonts or {}
    local font_size = math.max(12, math.floor(size * 0.3))
    A90.sign_fonts[font_size] = A90.sign_fonts[font_size] or love.graphics.newFont(font_size)
    love.graphics.setFont(A90.sign_fonts[font_size])
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf("STOP", cx - size / 2, cy - font_size / 2, size, "center")
end

local function a90_draw()
    if A90.phase == "idle" and A90.flash <= 0 then return end
    local w, h = love.graphics.getDimensions()
    love.graphics.push("all"); love.graphics.origin()
    if A90.phase == "attack" then
        -- Static appears while A-90 is on screen; after 0.5s the face is centered.
        a90_draw_static(w, h)
        local face = a90_image("face")
        -- The warning face stays the same size before and after it moves
        -- to the center. Only the actual jumpscare below enlarges it.
        local fw, fh = w * 0.18, h * 0.24
        if face then
            local scale = math.min(fw / face:getWidth(), fh / face:getHeight())
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(face, w * A90.x, h * A90.y, 0, scale, scale, face:getWidth()/2, face:getHeight()/2)
        else
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.circle("fill", w * A90.x, h * A90.y, math.min(fw, fh) * 0.45)
            love.graphics.setColor(0, 0, 0, 1)
            love.graphics.printf("A-90", w * A90.x - 60, h * A90.y - 15, 120, "center")
        end
        -- Stop sign: only once A-90 is in the middle, and not during the last
        -- moments before it disappears. (A jumpscare leaves this phase, so it vanishes then too.)
        if A90.armed and A90.t < A90.GRACE + A90.WINDOW - A90.SIGN_HIDE_BEFORE_END then
            a90_draw_stop_sign(w, h)
        end
    elseif A90.phase == "jumpscare" then
        a90_draw_static(w, h)
        local face = a90_image("jumpscare") or a90_image("face")
        if face then
            -- Keep the jumpscare prominent, but leave some red static visible around it.
            -- Fit it inside 78% of the screen width and height without cropping.
            local scale = math.min((w * 0.78) / face:getWidth(), (h * 0.78) / face:getHeight())
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(face, w/2, h/2, 0, scale, scale, face:getWidth()/2, face:getHeight()/2)
        else
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.printf("A-90", 0, h*0.30, w, "center")
        end
    else
        a90_draw_static(w, h)
        love.graphics.setColor(1, 0, 0, 0.55 * (A90.flash / 0.25)); love.graphics.rectangle("fill", 0, 0, w, h)
    end
    love.graphics.pop()
end
local a90_draw_ref = love.draw
function love.draw(...) if a90_draw_ref then a90_draw_ref(...) end; a90_draw() end

SMODS.Joker({
    key = "a90", atlas = "placeholder", pos = { x = 0, y = 0 },
    rarity = 2, cost = 7, blueprint_compat = true, eternal_compat = true,
    unlocked = true, discovered = true,
    config = { extra = { chips = 90 } },
    loc_txt = { name = "A-90", text = {
        "{C:chips}+#1#{} Chips",
        "A-90 appears at a random screen position.",
        "After {C:attention}0.5 seconds{}, movement",
        "triggers a {C:red}jumpscare{} and destroys a Joker.",
    } },
    loc_vars = function(self, info_queue, card) return { vars = { card.ability.extra.chips } } end,
    calculate = function(self, card, context)
        if context.joker_main then return { chips = card.ability.extra.chips } end
    end,
})

------------------------------------------------------------------------
-- BATCH 4
-- Placeholder art for now. Suggested slots when the art exists:
--   Stef: Jokers.png x = 5, y = 2     XFuture: x = 0, y = 3
-- (then switch to  atlas = ATLAS,  pos = { x = .., y = .. })
------------------------------------------------------------------------

JFS2 = JFS2 or {}

------------------------------------------------------------------------
-- Stef  ($3, Common)
-- Each round, go through 1 digit of pi. The digit decides the effect:
--   0 +50 Chips                    5 every 2 and 7 permanently gain +10 Chips
--   1 +5 Mult                      6 X1.1 Chips
--   2 X1.2 Mult                    7 all probabilities are guaranteed
--   3 Face Cards permanently gain +1 Mult   8 +1 Discard this round
--   4 +$4 at end of round          9 +1 Hand this round
--
-- The active digit's effect is shown on the card (it swaps the card's
-- description). The other nine effects are shown as tooltips on the side.
-- The digit advances when a round is won, so the shop already shows the
-- digit that will be used for the next blind.
------------------------------------------------------------------------

-- Digits of pi come from pi_digits.txt in the mod folder (starts at the 3,
-- no decimal point, wraps around after the last digit). If the file is
-- missing or unreadable, the built-in digits below are used instead.
local PI_FALLBACK = "3141592653589793238462643383279502884197169399375105820974944592307816406286208998628034825342117067982148086513282306647093844609550582231725359408128481117450284102701938521105559644622948954930381964"

local PI_DIGITS = (function()
    local ok, text = pcall(function()
        return NFS.read(SMODS.current_mod.path .. "pi_digits.txt")
    end)
    if ok and type(text) == "string" then
        local digits = text:gsub("%D", "") -- keep digits only
        if #digits > 0 then return digits end
    end
    return PI_FALLBACK
end)()

-- Effect text for each digit (lines use the usual Balatro text tags)
local STEF_EFFECTS = {
    [0] = { "{C:chips}+50{} Chips" },
    [1] = { "{C:mult}+5{} Mult" },
    [2] = { "{X:mult,C:white}X1.2{} Mult" },
    [3] = { "Scored {C:attention}Face Cards{} permanently", "gain {C:mult}+1{} Mult" },
    [4] = { "{C:money}+$4{} at end of round" },
    [5] = { "Scored {C:attention}2s{} and {C:attention}7s{} permanently", "gain {C:chips}+10{} Chips" },
    [6] = { "{X:chips,C:white}X1.1{} Chips" },
    [7] = { "All {C:green}probabilities{} are", "{C:attention}guaranteed{} to hit" },
    [8] = { "{C:red}+1{} Discard this round" },
    [9] = { "{C:blue}+1{} Hand this round" },
}

local function stef_wrap(index)
    return ((index - 1) % #PI_DIGITS) + 1
end

local function stef_digit_at(index)
    index = stef_wrap(index)
    return tonumber(PI_DIGITS:sub(index, index))
end

local function stef_digit(card)
    return stef_digit_at(card.ability.extra.index)
end

local function stef_next_text(card, count)
    local out = {}
    for i = 1, count do
        out[#out + 1] = tostring(stef_digit_at(card.ability.extra.index + i))
    end
    return table.concat(out, " ")
end

-- Localization entries are added through G.localization so the description
-- can swap per digit and the tooltips can exist. This is re-applied whenever
-- the game rebuilds its localization (e.g. when the language is changed).
local function stef_inject_localization()
    if not (G and G.localization and G.localization.descriptions) then return end
    local other = G.localization.descriptions.Other
    if not other then return end

    local function add(key, name, lines)
        local entry = { name = name, text = lines, text_parsed = {}, name_parsed = {} }
        for _, line in ipairs(lines) do
            entry.text_parsed[#entry.text_parsed + 1] = loc_parse_string(line)
        end
        entry.name_parsed[1] = loc_parse_string(name)
        other[key] = entry
    end

    for d = 0, 9 do
        -- what the card itself says while this digit is active
        local lines = {
            "Each round, go through",
            "{C:attention}1 digit{} of {C:attention}pi{}",
            "{C:inactive}(Currently: {C:attention}#1#{C:inactive})",
            "{C:inactive}(Next 5: #2#)",
        }
        for _, line in ipairs(STEF_EFFECTS[d]) do lines[#lines + 1] = line end
        add("jfs2_stef_active_" .. d, "Stef", lines)

        -- what the side tooltip says for this digit
        add("jfs2_stef_tip_" .. d, "Digit " .. d, STEF_EFFECTS[d])
    end
end

stef_inject_localization()
if init_localization then
    local init_localization_ref = init_localization
    function init_localization()
        init_localization_ref()
        stef_inject_localization()
    end
end

SMODS.Joker({
    key = "stef",
    atlas = "placeholder",
    pos = { x = 0, y = 0 },
    rarity = 1,
    cost = 3,
    blueprint_compat = true,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    -- index: position in the digits of pi (1 = the 3)
    -- payout: the $ owed for the round that just ended (read at cash out)
    config = { extra = { index = 1, payout = 0 } },
    -- fallback text; the real description is swapped in by loc_vars below
    loc_txt = {
        name = "Stef",
        text = {
            "Each round, go through",
            "{C:attention}1 digit{} of {C:attention}pi{}",
            "{C:inactive}(Currently: {C:attention}#1#{C:inactive})",
            "{C:inactive}(Next 5: #2#)",
        },
    },
    loc_vars = function(self, info_queue, card)
        local active = stef_digit(card)
        for d = 0, 9 do
            if d ~= active then
                info_queue[#info_queue + 1] = { set = "Other", key = "jfs2_stef_tip_" .. d }
            end
        end
        local vars = { active, stef_next_text(card, 5) }
        if G.localization and G.localization.descriptions.Other["jfs2_stef_active_" .. active] then
            return { key = "jfs2_stef_active_" .. active, set = "Other", vars = vars }
        end
        return { vars = vars }
    end,
    calculate = function(self, card, context)
        local extra = card.ability.extra
        local digit = stef_digit(card)

        -- 7: every probability roll is guaranteed
        if context.mod_probability and digit == 7 then
            return { numerator = context.denominator }
        end

        -- 0, 1, 2, 6: whole-hand bonuses
        if context.joker_main then
            if digit == 0 then return { chips = 50 } end
            if digit == 1 then return { mult = 5 } end
            if digit == 2 then return { xmult = 1.2 } end
            if digit == 6 then return { x_chips = 1.1 } end
        end

        -- 3, 5: permanent upgrades stored on the scored card itself
        -- (perma_mult / perma_bonus are scored by the card, like Hiker's bonus)
        if context.individual and context.cardarea == G.play and context.other_card then
            local other = context.other_card
            if digit == 3 and other:is_face() then
                other.ability.perma_mult = (other.ability.perma_mult or 0) + 1
                return { message = localize("k_upgrade_ex"), colour = G.C.MULT, message_card = other }
            end
            if digit == 5 then
                local id = other:get_id()
                if id == 2 or id == 7 then
                    other.ability.perma_bonus = (other.ability.perma_bonus or 0) + 10
                    return { message = localize("k_upgrade_ex"), colour = G.C.CHIPS, message_card = other }
                end
            end
        end

        -- 8, 9: extra discard / hand for this blind
        if context.setting_blind then
            if digit == 8 then
                ease_discard(1)
                return { message = "+1 Discard", colour = G.C.RED }
            end
            if digit == 9 then
                ease_hands_played(1)
                return { message = "+1 Hand", colour = G.C.BLUE }
            end
        end

        -- round won: remember the 4's payout, then move on to the next digit
        if context.end_of_round and not context.individual and not context.repetition
            and not context.blueprint and not context.game_over then
            extra.payout = (digit == 4) and 4 or 0
            extra.index = stef_wrap(extra.index + 1)
            return { message = tostring(stef_digit(card)), colour = G.C.FILTER }
        end
    end,
    -- 4: +$4 at end of round (uses the digit that was active during the round)
    calc_dollar_bonus = function(self, card)
        local payout = card.ability.extra.payout
        if payout and payout > 0 then return payout end
    end,
})

------------------------------------------------------------------------
-- X Future  ($8, Uncommon)  (key stays "xfuture")
-- Every blind is smaller by X% (starts at 5%). X goes up 0.1% each round, to a max of 30%.
--
-- The hidden part (never shown to the player): while XFuture is owned, the
-- "Pain Series" blinds are added to the boss pool. Give each of those blinds
--     in_pool = JFS2.pain_blind_in_pool
-- and they will only show up while an XFuture is owned. The pool is rolled when
-- an ante starts, so a freshly bought XFuture affects the NEXT ante's boss.
------------------------------------------------------------------------

local XFUTURE_KEY = "j_" .. SMODS.current_mod.prefix .. "_xfuture"

function JFS2.xfuture_active()
    if not (G.jokers and G.jokers.cards) then return false end
    for _, card in ipairs(SMODS.find_card(XFUTURE_KEY)) do
        if not card.debuff then return true end
    end
    return false
end

function JFS2.pain_blind_in_pool(self)
    return JFS2.xfuture_active()
end

local function round_tenth(x)
    return math.floor(x * 10 + 0.5) / 10
end

-- 5 -> "5", 5.1 -> "5.1"
local function percent_text(p)
    return (string.format("%.1f", p):gsub("%.0$", ""))
end

-- floor that also works on Talisman big numbers
local function floor_any(x)
    if type(x) == "table" and x.floor then return x:floor() end
    return math.floor(x)
end

SMODS.Joker({
    key = "xfuture",
    atlas = "placeholder",
    pos = { x = 0, y = 0 },
    rarity = 2,
    cost = 8,
    blueprint_compat = false,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = { percent = 5, gain = 0.1, max = 30 } },
    loc_txt = {
        name = "X Future",
        text = {
            "Decrease each blind size by {C:purple}#1#%{}",
            "Increases by {C:purple}#2#%{} each round,",
            "up to a max of {C:purple}#3#%{}",
            "{C:inactive}(Currently {C:purple}#4#%{C:inactive})",
            "{C:inactive}(Does something else...?)",
        },
    },
    loc_vars = function(self, info_queue, card)
        local extra = card.ability.extra
        return { vars = { percent_text(extra.percent), percent_text(extra.gain), percent_text(extra.max), percent_text(extra.percent) } }
    end,
    calculate = function(self, card, context)
        local extra = card.ability.extra

        -- a blind starts: shrink it
        if context.setting_blind and not context.blueprint then
            local blind = G.GAME and G.GAME.blind
            if blind and blind.chips then
                local smaller = floor_any(blind.chips * (1 - extra.percent / 100))
                blind.chips = (smaller > 1) and smaller or 1
                blind.chip_text = number_format(blind.chips)
                if G.HUD_blind then G.HUD_blind:recalculate() end
                return { message = "-" .. percent_text(extra.percent) .. "%", colour = G.C.GREEN }
            end
        end

        -- a round was won: grow, up to the max
        if context.end_of_round and not context.individual and not context.repetition
            and not context.blueprint and not context.game_over then
            if extra.percent < extra.max then
                extra.percent = math.min(extra.max, round_tenth(extra.percent + extra.gain))
                return { message = localize("k_upgrade_ex"), colour = G.C.GREEN }
            end
        end
    end,
})


------------------------------------------------------------------------
-- BATCH 5
-- Placeholder art for now (suggested slots: Shemmie x = 0, y = 3, Dtrp x = 1, y = 3)
------------------------------------------------------------------------

------------------------------------------------------------------------
-- Shemmie  ($3, Common)
-- For each scored card of the chosen rank, every card held in hand gains $1
-- (permanent: it pays out at end of round while held, like a Gold card).
-- The rank changes every round, and is always a rank that is in your deck.
------------------------------------------------------------------------

-- Ranks that currently exist in the player's deck
local function deck_ranks()
    local seen, pool = {}, {}
    for _, c in ipairs(G.playing_cards or {}) do
        local rank = c.base and c.base.value
        if rank and not SMODS.has_no_rank(c) and not seen[rank] then
            seen[rank] = true
            pool[#pool + 1] = rank
        end
    end
    return pool
end

local function shemmie_ensure_rank(card)
    local extra = card.ability.extra
    if extra.rank_set then return end
    local rank = pick_different(deck_ranks(), nil, "shemmie_init")
    if rank then
        extra.rank = rank
        extra.rank_set = true
    end
end

SMODS.Joker({
    key = "shemmie",
    atlas = "placeholder",
    pos = { x = 0, y = 0 },
    rarity = 1,
    cost = 3,
    blueprint_compat = true,
    eternal_compat = true,
    unlocked = true,
    discovered = true,
    config = { extra = { dollars = 1, rank = "Ace", rank_set = false } },
    loc_txt = {
        name = "Shemmie",
        text = {
            "For each {C:attention}#2#{} scored, all held",
            "in-hand cards gain {C:money}$#1#{}",
            "{C:inactive}(Paid if held at end of round)",
            "{C:inactive}Rank changes every round",
        },
    },
    loc_vars = function(self, info_queue, card)
        local extra = card.ability.extra
        return { vars = { extra.dollars, localize(extra.rank, "ranks") } }
    end,
    set_ability = function(self, card, initial, delay_sprites)
        if G.playing_cards and #G.playing_cards > 0 then shemmie_ensure_rank(card) end
    end,
    add_to_deck = function(self, card, from_debuff)
        shemmie_ensure_rank(card)
    end,
    calculate = function(self, card, context)
        local extra = card.ability.extra

        -- a card of the chosen rank scores: everything still in hand gains $1
        if context.cardarea == G.play and context.individual and context.other_card then
            local other = context.other_card
            if not other.debuff and not SMODS.has_no_rank(other) and other.base.value == extra.rank
                and G.hand and #G.hand.cards > 0 then
                for _, held in ipairs(G.hand.cards) do
                    held.ability.perma_h_dollars = (held.ability.perma_h_dollars or 0) + extra.dollars
                end
                return { message = "+$" .. extra.dollars, colour = G.C.MONEY, message_card = card }
            end
        end

        -- a round was won: pick a new rank
        if context.end_of_round and not context.individual and not context.repetition
            and not context.blueprint and not context.game_over then
            local new_rank = pick_different(deck_ranks(), extra.rank, "shemmie_round")
            if new_rank then
                extra.rank = new_rank
                extra.rank_set = true
                return { message = localize(new_rank, "ranks"), colour = G.C.FILTER }
            end
        end
    end,
})

------------------------------------------------------------------------
-- Dtrp  ($6, Uncommon)
-- When sold, choose a Voucher; it appears in the next shop.
--
--  * The choice menu is mandatory (it re-opens if closed) and only lists
--    vouchers that could really show up: not owned, requirements met, not
--    already in the shop or already chosen.
--  * Choices are saved with the run (G.GAME.jfs2_dtrp_*).
--  * "Next shop": sold during a round -> the shop right after it. Sold in a
--    shop or on the blind select screen -> the shop after the next round.
------------------------------------------------------------------------

local DTRP_PER_PAGE = 4
local DTRP_STATE = { page = 1 }

-- Voucher keys that may be offered right now
local function dtrp_eligible()
    local keys = {}
    if not G.GAME then return keys end
    local ok, pool = pcall(get_current_pool, "Voucher")
    if not ok or type(pool) ~= "table" then return keys end
    local taken = {}
    for _, entry in ipairs(G.GAME.jfs2_dtrp_queue or {}) do taken[entry.key] = true end
    local spawned = (G.GAME.current_round and G.GAME.current_round.voucher and G.GAME.current_round.voucher.spawn) or {}
    for _, key in ipairs(pool) do
        if key ~= "UNAVAILABLE" and G.P_CENTERS[key] and not taken[key] and not spawned[key]
            and not (G.GAME.used_vouchers and G.GAME.used_vouchers[key]) then
            keys[#keys + 1] = key
        end
    end
    return keys
end

-- The shop round a choice becomes available (see the note above)
local function dtrp_min_round()
    local s = G.STATES
    local in_round = G.STATE == s.SELECTING_HAND or G.STATE == s.HAND_PLAYED or G.STATE == s.DRAW_TO_HAND
        or G.STATE == s.NEW_ROUND or G.STATE == s.ROUND_EVAL
    return (G.GAME.round or 0) + (in_round and 0 or 1)
end

-- One voucher: its card, with a Choose button underneath.
-- If the card UI can't be built for some reason, falls back to a plain button.
local function dtrp_column(key)
    local choose = {
        n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
            { n = G.UIT.C, config = {
                align = "cm", minw = 1.7, minh = 0.5, r = 0.1, hover = true, shadow = true,
                colour = G.C.GREEN, button = "jfs2_dtrp_choose", ref_table = { key = key } }, nodes = {
                { n = G.UIT.T, config = { text = "Choose", scale = 0.4, colour = G.C.UI.TEXT_LIGHT, shadow = true } } } },
        },
    }
    local ok, column = pcall(function()
        local area = CardArea(G.ROOM.T.x + 0.2 * G.ROOM.T.w / 2, G.ROOM.T.h, G.CARD_W, G.CARD_H,
            { card_limit = 1, type = "title", highlight_limit = 0 })
        local card = Card(area.T.x + area.T.w / 2, area.T.y, G.CARD_W, G.CARD_H, G.P_CARDS.empty, G.P_CENTERS[key],
            { bypass_discovery_center = true, bypass_discovery_ui = true })
        area:emplace(card)
        return { n = G.UIT.C, config = { align = "cm", padding = 0.1 }, nodes = {
            { n = G.UIT.R, config = { align = "cm" }, nodes = { { n = G.UIT.O, config = { object = area } } } },
            choose,
        } }
    end)
    if ok then return column end
    local name = localize({ type = "name_text", set = "Voucher", key = key })
    return { n = G.UIT.C, config = { align = "cm", padding = 0.1 }, nodes = {
        { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
            { n = G.UIT.T, config = { text = tostring(name), scale = 0.35, colour = G.C.UI.TEXT_LIGHT } } } },
        choose,
    } }
end

local function dtrp_open(page)
    local keys = dtrp_eligible()
    if #keys == 0 then
        G.GAME.jfs2_dtrp_pending = {} -- nothing left to choose from
        return
    end
    local pages = math.ceil(#keys / DTRP_PER_PAGE)
    page = math.max(1, math.min(page or DTRP_STATE.page or 1, pages))
    DTRP_STATE.page = page

    -- Must come BEFORE the cards are created: Balatro only updates and draws
    -- objects in a menu if they were created while the game was paused.
    G.SETTINGS.paused = true

    local columns = {}
    for i = (page - 1) * DTRP_PER_PAGE + 1, math.min(#keys, page * DTRP_PER_PAGE) do
        columns[#columns + 1] = dtrp_column(keys[i])
    end

    local function page_button(label, delta, enabled)
        return { n = G.UIT.C, config = { align = "cm", padding = 0.05 }, nodes = {
            { n = G.UIT.C, config = {
                align = "cm", minw = 0.8, minh = 0.5, r = 0.1, hover = enabled, shadow = enabled,
                colour = enabled and G.C.ORANGE or G.C.UI.BACKGROUND_INACTIVE,
                button = enabled and "jfs2_dtrp_page" or nil, ref_table = { delta = delta } }, nodes = {
                { n = G.UIT.T, config = { text = label, scale = 0.4, colour = G.C.UI.TEXT_LIGHT, shadow = true } } } } } }
    end

    local contents = {
        { n = G.UIT.R, config = { align = "cm", padding = 0.1 }, nodes = {
            { n = G.UIT.T, config = { text = "Choose a Voucher for the next shop", scale = 0.55, colour = G.C.WHITE, shadow = true } } } },
        { n = G.UIT.R, config = { align = "cm", padding = 0.1 }, nodes = columns },
    }
    if pages > 1 then
        contents[#contents + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
            page_button("<", -1, page > 1),
            { n = G.UIT.C, config = { align = "cm", padding = 0.15 }, nodes = {
                { n = G.UIT.T, config = { text = page .. " / " .. pages, scale = 0.4, colour = G.C.UI.TEXT_LIGHT } } } },
            page_button(">", 1, page < pages),
        } }
    end

    G.FUNCS.overlay_menu({ definition = create_UIBox_generic_options({ no_back = true, no_esc = true, contents = contents }) })
end

G.FUNCS.jfs2_dtrp_page = function(e)
    dtrp_open((DTRP_STATE.page or 1) + e.config.ref_table.delta)
end

G.FUNCS.jfs2_dtrp_choose = function(e)
    local pending = G.GAME.jfs2_dtrp_pending
    if not pending or #pending == 0 then return end
    local first = table.remove(pending, 1)
    G.GAME.jfs2_dtrp_queue = G.GAME.jfs2_dtrp_queue or {}
    table.insert(G.GAME.jfs2_dtrp_queue, { key = e.config.ref_table.key, min_round = first.min_round })
    DTRP_STATE.page = 1
    play_sound("coin1", 1, 0.8)
    if G.OVERLAY_MENU then G.FUNCS.exit_overlay_menu() end
end

-- Runs every frame: reopens the menu while a choice is still owed, and adds
-- chosen vouchers to the shop when their shop arrives.
local dtrp_update_ref = Game.update
function Game:update(dt)
    dtrp_update_ref(self, dt)
    local g = G.GAME
    if not g then return end

    -- a choice is owed: show the menu once the game is idle (also after reloading a save)
    local s = G.STATES
    if g.jfs2_dtrp_pending and #g.jfs2_dtrp_pending > 0 and not G.OVERLAY_MENU and not G.screenwipe
        and not (G.CONTROLLER and G.CONTROLLER.locked)
        and G.STATE ~= s.HAND_PLAYED and G.STATE ~= s.DRAW_TO_HAND and G.STATE ~= s.NEW_ROUND and G.STATE ~= s.GAME_OVER then
        dtrp_open(1)
    end

    -- a shop is open: add the vouchers that are due
    local queue = g.jfs2_dtrp_queue
    if queue and #queue > 0 and G.STATE == s.SHOP and G.STATE_COMPLETE and G.shop_vouchers
        and g.current_round and g.current_round.voucher and g.current_round.voucher.spawn and SMODS.add_voucher_to_shop then
        for i = #queue, 1, -1 do
            local entry = queue[i]
            if (g.round or 0) >= entry.min_round then
                table.remove(queue, i)
                local spawn = g.current_round.voucher.spawn
                if not spawn[entry.key] and not (g.used_vouchers and g.used_vouchers[entry.key]) then
                    spawn[entry.key] = true -- remembered if the run is saved and reloaded
                    g.current_round.voucher[#g.current_round.voucher + 1] = entry.key
                    SMODS.add_voucher_to_shop(entry.key)
                end
            end
        end
    end
end

SMODS.Joker({
    key = "dtrp",
    atlas = "placeholder",
    pos = { x = 0, y = 0 },
    rarity = 2,
    cost = 6,
    blueprint_compat = false,
    eternal_compat = false, -- an Eternal joker can't be sold, so it would never do anything
    unlocked = true,
    discovered = true,
    config = { extra = {} },
    loc_txt = {
        name = "Dtrp",
        text = {
            "When this Joker is sold,",
            "choose a {C:attention}Voucher{} to appear",
            "in the {C:attention}next shop{}",
        },
    },
    calculate = function(self, card, context)
        if context.selling_self and not context.blueprint then
            G.GAME.jfs2_dtrp_pending = G.GAME.jfs2_dtrp_pending or {}
            table.insert(G.GAME.jfs2_dtrp_pending, { min_round = dtrp_min_round() })
        end
    end,
})
