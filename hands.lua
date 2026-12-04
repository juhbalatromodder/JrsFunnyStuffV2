-- hands.lua
-- Six-card poker hands salvaged from the old mod. Every one of them only
-- exists while an Andrew joker is active.

-- Built once at load time (SMODS.current_mod is not available later on)
local ANDREW_KEY = "j_" .. SMODS.current_mod.prefix .. "_andrew"

local function has_andrew()
    return next(SMODS.find_card(ANDREW_KEY)) ~= nil
end

local function all_same_suit(hand)
    for suit in pairs(SMODS.Suits) do
        local all = true
        for _, card in ipairs(hand) do
            if not card:is_suit(suit, nil, true) then
                all = false
                break
            end
        end
        if all then return true end
    end
    return false
end

local function all_same_rank(hand)
    local id = hand[1]:get_id()
    for _, card in ipairs(hand) do
        if SMODS.has_no_rank(card) or card:get_id() ~= id then return false end
    end
    return true
end

local function copy_cards(hand)
    local cards = {}
    for i, card in ipairs(hand) do cards[i] = card end
    return cards
end

-- A Four of a Kind plus a Pair of a different rank, as one list of 6 cards
local function four_and_pair(parts)
    local fours = parts._4 or {}
    local pair_groups = parts._2 or {}
    if #fours < 1 or #pair_groups < 1 then return nil end
    local four = fours[1]
    for _, pair in ipairs(pair_groups) do
        if pair[1].base.value ~= four[1].base.value then
            local cards = {}
            for _, card in ipairs(four) do cards[#cards + 1] = card end
            for _, card in ipairs(pair) do cards[#cards + 1] = card end
            return cards
        end
    end
    return nil
end

------------------------------------------------------------------------
-- Two Three: two sets of Three of a Kind
------------------------------------------------------------------------

SMODS.PokerHand({
    key = "twothree",
    chips = 50,
    mult = 6,
    l_chips = 20,
    l_mult = 3,
    visible = false,
    example = {
        { "S_3", true },
        { "H_3", true },
        { "C_3", true },
        { "D_2", true },
        { "S_2", true },
        { "H_2", true },
    },
    loc_txt = {
        name = "Two Three",
        description = {
            "Two sets of Three of a kind",
            "Like two pair, but better!",
        },
    },
    evaluate = function(parts, hand)
        local threes = parts._3 or {}
        if #threes >= 2 and has_andrew() then
            return { SMODS.merge_lists(threes) }
        end
        return {}
    end,
})

------------------------------------------------------------------------
-- Three Pair
------------------------------------------------------------------------

SMODS.PokerHand({
    key = "threepair",
    chips = 40,
    mult = 2,
    l_chips = 25,
    l_mult = 1,
    visible = false,
    example = {
        { "S_9", true },
        { "H_9", true },
        { "D_4", true },
        { "C_4", true },
        { "S_7", true },
        { "H_7", true },
    },
    loc_txt = {
        name = "Three Pair",
        description = {
            "Three separate pairs of cards",
            "Like a party, but everyone's got a plus one!",
        },
    },
    evaluate = function(parts, hand)
        local pair_groups = parts._2 or {}
        if #pair_groups >= 3 and has_andrew() then
            local result = {}
            for i = 1, 3 do
                for _, card in ipairs(pair_groups[i]) do
                    result[#result + 1] = card
                end
            end
            return { result }
        end
        return {}
    end,
})

------------------------------------------------------------------------
-- Fuller House: Four of a Kind + Pair
------------------------------------------------------------------------

SMODS.PokerHand({
    key = "fullerhouse",
    chips = 80,
    mult = 8,
    l_chips = 50,
    l_mult = 2,
    visible = false,
    example = {
        { "S_K", true },
        { "H_K", true },
        { "D_K", true },
        { "C_K", true },
        { "S_9", true },
        { "D_9", true },
    },
    loc_txt = {
        name = "Fuller House",
        description = {
            "A Four of a Kind and a Pair",
            "Like a Full House, but fuller!",
        },
    },
    evaluate = function(parts, hand)
        if not has_andrew() then return {} end
        local cards = four_and_pair(parts)
        if cards then return { cards } end
        return {}
    end,
})

------------------------------------------------------------------------
-- Flush Full: Fuller House, all one suit
------------------------------------------------------------------------

SMODS.PokerHand({
    key = "flushfull",
    chips = 160,
    mult = 16,
    l_chips = 100,
    l_mult = 4,
    visible = false,
    example = {
        { "S_K", true },
        { "S_K", true },
        { "S_K", true },
        { "S_K", true },
        { "S_9", true },
        { "S_9", true },
    },
    loc_txt = {
        name = "Flush Full",
        description = {
            "A Four of a Kind and a Pair, all the same suit.",
            "Like a Full House, but fuller, and uniform!",
        },
    },
    evaluate = function(parts, hand)
        if #hand < 6 or not has_andrew() or not all_same_suit(hand) then return {} end
        local cards = four_and_pair(parts)
        if cards then return { cards } end
        return {}
    end,
})

------------------------------------------------------------------------
-- Six of a Kind
------------------------------------------------------------------------

SMODS.PokerHand({
    key = "sixofakind",
    chips = 250,
    mult = 16,
    l_chips = 50,
    l_mult = 4,
    visible = false,
    example = {
        { "S_3", true },
        { "H_3", true },
        { "C_3", true },
        { "D_3", true },
        { "S_3", true },
        { "H_3", true },
    },
    loc_txt = {
        name = "Six of a Kind",
        description = {
            "6 Cards of the same rank.",
            "Why have 5, when you can have 6?",
            "Andrew sold separately.",
        },
    },
    evaluate = function(parts, hand)
        if #hand >= 6 and has_andrew() and all_same_rank(hand) then
            return { copy_cards(hand) }
        end
        return {}
    end,
})

------------------------------------------------------------------------
-- Flush Six: Six of a Kind, all one suit
------------------------------------------------------------------------

SMODS.PokerHand({
    key = "flushsix",
    chips = 500,
    mult = 32,
    l_chips = 100,
    l_mult = 8,
    visible = false,
    example = {
        { "S_3", true },
        { "S_3", true },
        { "S_3", true },
        { "S_3", true },
        { "S_3", true },
        { "S_3", true },
    },
    loc_txt = {
        name = "Flush Six",
        description = {
            "6 Cards of the same rank, and suit.",
            "The holy grail.",
        },
    },
    evaluate = function(parts, hand)
        if #hand >= 6 and has_andrew() and all_same_rank(hand) and all_same_suit(hand) then
            return { copy_cards(hand) }
        end
        return {}
    end,
})
