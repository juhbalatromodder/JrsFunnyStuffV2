-- stakes.lua
-- The six "normal" stakes stacked on top of Gold, in order:
--   Aqua -> Unpleasant -> Maroon -> Pantone 448 C -> Violet Vessel -> Boss
-- (The standalone joke stake is intentionally not included.)
--
-- Needs:  atlas "stakes" (atlas.lua)   and   lovely/stakes.toml

JFS2 = JFS2 or {}

------------------------------------------------------------------------
-- Tuning knobs
------------------------------------------------------------------------

local AQUA_MARKUP            = 25   -- shop prices are this % higher
local UNPLEASANT_SCALING_ADD = 2    -- added to the vanilla scaling level (Gold = 3, so this makes 5)
local MAROON_EXTRA_ANTES     = 1    -- added to the winning ante
local VV_ANTE_SCALING_ADD    = 1    -- added to the blind size multiplier (1 + 2 = X3)
local BOSS_ANTE_MULT         = 3    -- winning ante is multiplied by this
local BOSS_SIZE_DIVISOR      = 3    -- blind size is divided by this

-- Vanilla only defines blind scaling levels 1-3. For anything higher we
-- take the level-3 value and grow it: every level past 3 doubles the
-- blind size by ante 8, ramping up smoothly from ante 1 (which stays 300).
local EXTRA_LEVEL_DOUBLES_BY_ANTE = 7

------------------------------------------------------------------------
-- Aqua Stake: everything in the shop costs 25% more
------------------------------------------------------------------------

local function refresh_all_costs()
    for _, card in pairs(G.I.CARD) do
        if card.set_cost then card:set_cost() end
    end
end

SMODS.Stake({
    key = "aqua",
    applied_stakes = { "gold" },
    above_stake = "gold",
    prefix_config = { applied_stakes = { mod = false }, above_stake = { mod = false } },
    atlas = "stakes",
    pos = { x = 0, y = 0 },
    sticker_atlas = "stakes",
    sticker_pos = { x = 0, y = 0 },
    unlocked = false,
    colour = HEX("34EBE8"),
    loc_txt = {
        name = "Aqua Stake",
        text = {
            "Everything in the shop",
            "costs {C:attention}25% more{}.",
        },
    },
    modifiers = function()
        G.GAME.modifiers.jfs2_aqua = true
        G.E_MANAGER:add_event(Event({
            func = function()
                G.GAME.discount_percent = -AQUA_MARKUP
                refresh_all_costs()
                return true
            end,
        }))
    end,
})

-- Clearance Sale / Liquidation overwrite discount_percent with their own
-- value, which would silently delete the Aqua markup. After they apply,
-- take the markup off their discount again.
-- (Keyed on a run flag, not on the stake's index, so it only affects Aqua
--  and above, and keeps working if other mods add stakes.)
local apply_to_run_ref = Card.apply_to_run
function Card:apply_to_run(center)
    local ret = apply_to_run_ref(self, center)
    local key = (center and center.key) or (self.config and self.config.center and self.config.center.key)
    if G.GAME.modifiers.jfs2_aqua and (key == "v_clearance_sale" or key == "v_liquidation") then
        -- queued after the voucher's own event, so it runs after the discount is set
        G.E_MANAGER:add_event(Event({
            func = function()
                G.GAME.discount_percent = (G.GAME.discount_percent or 0) - AQUA_MARKUP
                refresh_all_costs()
                return true
            end,
        }))
    end
    return ret
end

------------------------------------------------------------------------
-- 'Unpleasant' Stake: scaling ramped up even further
------------------------------------------------------------------------

SMODS.Stake({
    key = "unpleasant",
    applied_stakes = { "aqua" },
    above_stake = "aqua",
    atlas = "stakes",
    pos = { x = 1, y = 0 },
    sticker_atlas = "stakes",
    sticker_pos = { x = 1, y = 0 },
    unlocked = false,
    colour = HEX("4A412A"),
    loc_txt = {
        name = "'Unpleasant' Stake",
        text = {
            "Scaling is ramped up",
            "{C:attention}even further{}.",
        },
    },
    modifiers = function()
        G.GAME.modifiers.scaling = (G.GAME.modifiers.scaling or 1) + UNPLEASANT_SCALING_ADD
        G.GAME.modifiers.jfs2_unpleasant = true
    end,
})

-- Support for scaling levels above 3 (see tuning knobs above).
local get_blind_amount_ref = get_blind_amount
function get_blind_amount(ante)
    local mods = G.GAME and G.GAME.modifiers
    local scaling = mods and mods.scaling
    if mods and mods.jfs2_unpleasant and scaling and scaling > 3 and ante >= 1 then
        local extra = scaling - 3
        mods.scaling = 3 -- let the original function use a level it knows
        local ok, amount = pcall(get_blind_amount_ref, ante)
        mods.scaling = scaling
        if not ok then error(amount) end

        amount = amount * (2 ^ (extra * (ante - 1) / EXTRA_LEVEL_DOUBLES_BY_ANTE))

        -- tidy plain numbers to two significant digits, like vanilla does
        if type(amount) == "number" and amount >= 100 then
            local step = 10 ^ (math.floor(math.log(amount, 10)) - 1)
            amount = math.floor(amount / step) * step
        end
        return amount
    end
    return get_blind_amount_ref(ante)
end

------------------------------------------------------------------------
-- Maroon Stake: +1 winning ante
------------------------------------------------------------------------

SMODS.Stake({
    key = "maroon",
    applied_stakes = { "unpleasant" },
    above_stake = "unpleasant",
    atlas = "stakes",
    pos = { x = 2, y = 0 },
    sticker_atlas = "stakes",
    sticker_pos = { x = 2, y = 0 },
    unlocked = false,
    colour = HEX("800000"),
    loc_txt = {
        name = "Maroon Stake",
        text = {
            "{C:red}+1{} Winning Ante",
            "Requirement.",
        },
    },
    modifiers = function()
        G.GAME.win_ante = G.GAME.win_ante + MAROON_EXTRA_ANTES
    end,
})

------------------------------------------------------------------------
-- Pantone 448 C Stake: blinds cannot be skipped
------------------------------------------------------------------------

-- Hide the skip button / tag on Small and Big blinds.
-- Returning nil is what the game already does for the Boss blind.
local create_UIBox_blind_tag_ref = create_UIBox_blind_tag
function create_UIBox_blind_tag(blind_choice, run_info)
    if G.GAME and G.GAME.modifiers and G.GAME.modifiers.jfs2_noskip and not run_info then
        return nil
    end
    return create_UIBox_blind_tag_ref(blind_choice, run_info)
end

-- Safety net: even if some other mod or UI still shows a skip button,
-- the skip itself does nothing on this stake.
local skip_blind_ref = G.FUNCS.skip_blind
G.FUNCS.skip_blind = function(e)
    if G.GAME and G.GAME.modifiers and G.GAME.modifiers.jfs2_noskip then
        play_sound("cancel", 1, 0.5)
        return
    end
    return skip_blind_ref(e)
end
SMODS.Stake({
    key = "pantone",
    applied_stakes = { "maroon" },
    above_stake = "maroon",
    atlas = "stakes",
    pos = { x = 3, y = 0 },
    sticker_atlas = "stakes",
    sticker_pos = { x = 3, y = 0 },
    unlocked = false,
    colour = HEX("4A412A"),
    loc_txt = {
        name = "Pantone 448 C Stake",
        text = {
            "Blinds {C:attention}cannot{}",
            "be skipped.",
        },
    },
    modifiers = function()
        G.GAME.modifiers.jfs2_noskip = true
    end,
})

------------------------------------------------------------------------
-- Violet Vessel Stake: bigger blinds
------------------------------------------------------------------------

SMODS.Stake({
    key = "vv",
    applied_stakes = { "pantone" },
    above_stake = "pantone",
    atlas = "stakes",
    pos = { x = 4, y = 0 },
    sticker_atlas = "stakes",
    sticker_pos = { x = 4, y = 0 },
    unlocked = false,
    colour = HEX("8A71E1"),
    loc_txt = {
        name = "Violet Vessel Stake",
        text = {
            "{X:mult,C:white}X2{} Blind Size.",
        },
    },
    modifiers = function()
        G.GAME.starting_params.ante_scaling = G.GAME.starting_params.ante_scaling + VV_ANTE_SCALING_ADD
    end,
})

------------------------------------------------------------------------
-- Boss Stake: every blind is a boss blind
------------------------------------------------------------------------

-- Small and Big blinds are swapped for boss blinds.
-- Showdown (finisher) bosses are switched off for the swapped ones, so
-- only the real Boss slot can ever roll a showdown blind.
local function jfs2_roll_boss_key()
    local showdown_ref = SMODS.is_showdown_ante
    SMODS.is_showdown_ante = function() return false end
    local ok, key = pcall(get_new_boss)
    SMODS.is_showdown_ante = showdown_ref
    if not ok then error(key) end
    return key
end

local function jfs2_swap_small_big()
    local g = G.GAME
    if not (g and g.modifiers and g.modifiers.jfs2_bossrush) then return end
    local choices = g.round_resets.blind_choices
    -- only swap slots that still hold the plain blinds, so a bought/rerolled
    -- or already-swapped boss isn't overwritten
    if choices.Small == 'bl_small' then choices.Small = jfs2_roll_boss_key() end
    if choices.Big == 'bl_big' then choices.Big = jfs2_roll_boss_key() end
end

-- after every blind reset (new ante)
local reset_blinds_ref = reset_blinds
function reset_blinds()
    reset_blinds_ref()
    jfs2_swap_small_big()
end

-- start of a run (first ante)
local start_run_ref = Game.start_run
function Game:start_run(args)
    start_run_ref(self, args)
    if not (args and args.savetext) then jfs2_swap_small_big() end
end
SMODS.Stake({
    key = "bs",
    applied_stakes = { "vv" },
    above_stake = "vv",
    atlas = "stakes",
    pos = { x = 5, y = 0 },
    sticker_atlas = "stakes",
    sticker_pos = { x = 5, y = 0 },
    unlocked = false,
    colour = HEX("C77769"),
    loc_txt = {
        name = "Boss Stake",
        text = {
            "{C:attention}All{} blinds are {C:red}boss blinds{}.",
            "{X:red,C:white}X3{} Ante Requirement",
            "{X:green,C:white}/3{} Blind Size",
        },
    },
    modifiers = function()
        G.GAME.modifiers.jfs2_bossrush = true
        G.GAME.win_ante = G.GAME.win_ante * BOSS_ANTE_MULT
        G.GAME.starting_params.ante_scaling = G.GAME.starting_params.ante_scaling / BOSS_SIZE_DIVISOR
    end,
})
