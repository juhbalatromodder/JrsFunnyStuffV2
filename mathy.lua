-- mathy.lua
-- Mathy Deck: you define the formula that turns Chips and Mult into your score.
--
--  * A menu opens at the start of the run (free). Afterwards, click the "f"
--    between Chips and Mult in the HUD (or press Ctrl+F) to redefine it for $30.
--  * The formula is typed (or built with the buttons) using Mult and Chips as
--    many times as you like, e.g.  Mult*sin(Chips)^Chips
--  * Every operator and every function call counts as one operation, and the
--    formula may not use more than the Operation Limit. The limit starts at 3
--    and goes up by 1 for every 2 antes beaten.
--  * Only + - * /, roots (sqrt, cbrt) and the basic trig functions (sin, cos, tan)
--    are available at first. Every other function or operator has to be unlocked
--    once per run by clicking its button in the editor, and the more powerful it
--    is the more it costs (see MATHY.UNLOCK_COSTS).
--  * Numbers typed into a formula may only have a few digits (Max Constant
--    Length, 1 at first). Buy more length with the button in the editor; each
--    extra digit costs more than the last. pi, tau and e are not limited.
--  * Needs a Steamodded version with SMODS.Scoring_Calculation.

local MATHY = {
    COST = 30,
    DEFAULT = "Mult*Chips",
    MAX_LENGTH = 80,
    SHOWN_CHARS = 30, -- how much of the formula the text box shows at once

    -- HUD formula fitting (see replace_ui). Tweak these if it is still too wide / too small.
    HUD_MAX_WIDTH = 4.8,   -- widest the formula may get (UI units) before it shrinks / wraps
    HUD_MIN_SHRINK = 0.6,  -- don't shrink below this fraction; wrap onto more rows instead
    HUD_CHAR_WIDTH = 0.5,  -- estimated width of one character at scale 1

    open = false,     -- is the menu showing?
    text = "",        -- what is typed in the menu
    analysis = nil,   -- result of analysing `text`
    cache = {},       -- compiled formulas by source text
    ui = { display = "", limit_text = "", status = "", preview = "", info = "", confirm_text = "", const_text = "", imagi_c = "1i", imagi_m = "1i" },

    -- Max Constant Length: how many digits a number in a formula may have.
    CONST_START = 1,
    CONST_MAX = 12,
    CONST_COST_STEP = 10, -- going from length L to L+1 costs STEP * L: $10, $20, $30, ...

    -- One-time price to unlock, per run. The stronger it is, the more it costs.
    -- Anything NOT listed here (+ - * /, sqrt, cbrt, sin, cos, tan, pi, e, tau) is free from the start.
    UNLOCK_COSTS = {
        abs = 3, floor = 3, ceil = 3, round = 3,        -- tidying up
        ["%"] = 4,                                      -- modulo
        min = 5, max = 5,
        asin = 6, acos = 6, atan = 6,                   -- inverse trig
        sec = 7, csc = 7, cot = 7,                      -- reciprocal trig (huge near their poles)
        log2 = 8, ln = 9, log = 9,                      -- logarithms
        tanh = 10, asinh = 10, acosh = 12, atanh = 12,  -- tamer hyperbolics
        sinh = 18, cosh = 18,                           -- these grow exponentially
        -- the two exponential ones cost more than redefining the formula itself (COST = $30)
        exp = 40,                                       -- e^x
        ["^"] = 50,                                     -- powers: the strongest of all
    },
}
MathyDeck = MATHY -- global handle, handy for debugging

if not SMODS.Scoring_Calculation then
    local msg = "Mathy Deck needs a newer Steamodded (SMODS.Scoring_Calculation). Deck not loaded."
    if sendWarnMessage then sendWarnMessage(msg, "Mathy") else print(msg) end
    return
end

local function tonum(x)
    if to_number then return to_number(x) end
    return x
end

-- Balatro's normal font has no pi / tau glyphs, but its CJK fonts do. Anything
-- outside plain ASCII (the symbols) is drawn with one of those fonts.
local function lang_for(text)
    local langs = G.LANGUAGES or {}
    if text:find("[\128-\255]") then
        return langs["ja"] or langs["zh_CN"] or langs["zh_TW"] or langs["ko"] or langs["en-us"]
    end
    return langs["en-us"]
end

------------------------------------------------------------------------
-- Operation limit: 3, plus 1 for every 2 antes beaten
-- (ante 1-2: 3, ante 3-4: 4, ante 5-6: 5, ...)
------------------------------------------------------------------------

function MATHY.limit()
    local ante = (G.GAME and G.GAME.round_resets and G.GAME.round_resets.ante) or 1
    return 3 + math.floor(math.max(0, ante - 1) / 2)
end

------------------------------------------------------------------------
-- Unlocks. State lives in G.GAME.mathy.unlocked (name -> true) so it is saved
-- with the run. Names are the function / operator as typed: "sinh", "^", "%".
------------------------------------------------------------------------

function MATHY.is_unlocked(name)
    if not MATHY.UNLOCK_COSTS[name] then return true end
    local state = G.GAME and G.GAME.mathy
    return (state and state.unlocked and state.unlocked[name]) and true or false
end

-- Pays for and unlocks `name`. Returns true if it is (now) unlocked.
function MATHY.unlock(name)
    local price = MATHY.UNLOCK_COSTS[name]
    if not price or MATHY.is_unlocked(name) then return true end
    local state = G.GAME and G.GAME.mathy
    if not state then return false end
    if tonum(G.GAME.dollars) - (G.GAME.bankrupt_at or 0) < price then
        MATHY.ui.status = string.format("Not enough money: %s costs $%d to unlock", name, price)
        play_sound("cancel", 1, 0.5)
        return false
    end
    ease_dollars(-price)
    state.unlocked = state.unlocked or {}
    state.unlocked[name] = true
    play_sound("coin1", 1, 0.7)
    MATHY.refresh()
    return true
end

-- Max Constant Length (saved in G.GAME.mathy.const_len)
function MATHY.const_length()
    local state = G.GAME and G.GAME.mathy
    return (state and state.const_len) or MATHY.CONST_START
end

-- Price of the next +1, or nil when already at the maximum.
function MATHY.const_cost()
    local len = MATHY.const_length()
    if len >= MATHY.CONST_MAX then return nil end
    return MATHY.CONST_COST_STEP * len
end

function MATHY.upgrade_const()
    local state = G.GAME and G.GAME.mathy
    if not state then return false end
    local cost = MATHY.const_cost()
    if not cost then
        MATHY.ui.status = "Max Constant Length is already at its maximum"
        return false
    end
    if tonum(G.GAME.dollars) - (G.GAME.bankrupt_at or 0) < cost then
        MATHY.ui.status = string.format("Not enough money: longer constants cost $%d", cost)
        play_sound("cancel", 1, 0.5)
        return false
    end
    ease_dollars(-cost)
    state.const_len = MATHY.const_length() + 1
    play_sound("coin1", 1, 0.7)
    MATHY.refresh()
    return true
end

------------------------------------------------------------------------
-- Expression parser
------------------------------------------------------------------------

local function cbrt(x)
    if x < 0 then return -((-x) ^ (1 / 3)) end
    return x ^ (1 / 3)
end

local FUNCTIONS = {
    sqrt = { 1, math.sqrt },
    cbrt = { 1, cbrt },
    abs = { 1, math.abs },
    floor = { 1, math.floor },
    ceil = { 1, math.ceil },
    round = { 1, function(x) return math.floor(x + 0.5) end },
    exp = { 1, math.exp },
    log = { 1, math.log10 or function(x) return math.log(x) / math.log(10) end },
    ln = { 1, math.log },
    log2 = { 1, function(x) return math.log(x) / math.log(2) end },
    sin = { 1, math.sin },
    cos = { 1, math.cos },
    tan = { 1, math.tan },
    sec = { 1, function(x) return 1 / math.cos(x) end },
    csc = { 1, function(x) return 1 / math.sin(x) end },
    cot = { 1, function(x) return 1 / math.tan(x) end },
    asin = { 1, math.asin },
    acos = { 1, math.acos },
    atan = { 1, math.atan },
    sinh = { 1, math.sinh or function(x) return (math.exp(x) - math.exp(-x)) / 2 end },
    cosh = { 1, math.cosh or function(x) return (math.exp(x) + math.exp(-x)) / 2 end },
    tanh = { 1, math.tanh or function(x) return (math.exp(x) - math.exp(-x)) / (math.exp(x) + math.exp(-x)) end },
    asinh = { 1, function(x) return math.log(x + math.sqrt(x * x + 1)) end },
    acosh = { 1, function(x) return math.log(x + math.sqrt(x * x - 1)) end },
    atanh = { 1, function(x) return 0.5 * math.log((1 + x) / (1 - x)) end },
    min = { 2, math.min },
    max = { 2, math.max },
}

-- Every word the lexer knows, longest first so "cosh" beats "cos" beats "c".
local WORDS = { "mult", "chips", "pi", "tau", "e", "m", "c" }
for name in pairs(FUNCTIONS) do WORDS[#WORDS + 1] = name end
table.sort(WORDS, function(a, b)
    if #a ~= #b then return #a > #b end
    return a < b
end)

local function tokenize(src)
    local s = src:lower()
    local tokens, i = {}, 1
    while i <= #s do
        local ch = s:sub(i, i)
        if ch:match("%s") then
            i = i + 1
        elseif ch:match("[%d%.]") then
            local num = s:match("^%d+%.?%d*", i) or s:match("^%.%d+", i)
            if not num then error("Bad number near '" .. ch .. "'", 0) end
            local _, digits = num:gsub("%d", "")
            tokens[#tokens + 1] = { type = "num", value = tonumber(num), digits = digits }
            i = i + #num
        elseif ch:match("[%+%-%*/%^%%%(%),]") then
            tokens[#tokens + 1] = { type = "op", value = ch }
            i = i + 1
        elseif ch == "x" then -- "MxC" means Mult times Chips
            tokens[#tokens + 1] = { type = "op", value = "*" }
            i = i + 1
        else
            local matched
            for _, word in ipairs(WORDS) do
                if s:sub(i, i + #word - 1) == word then
                    matched = word
                    break
                end
            end
            if not matched then error("Unknown symbol '" .. ch .. "'", 0) end
            if FUNCTIONS[matched] then
                tokens[#tokens + 1] = { type = "fn", name = matched }
            elseif matched == "mult" or matched == "m" then
                tokens[#tokens + 1] = { type = "var", name = "M" }
            elseif matched == "chips" or matched == "c" then
                tokens[#tokens + 1] = { type = "var", name = "C" }
            elseif matched == "pi" then
                tokens[#tokens + 1] = { type = "num", value = math.pi, label = "π" }
            elseif matched == "tau" then
                tokens[#tokens + 1] = { type = "num", value = 2 * math.pi, label = "τ" }
            elseif matched == "e" then
                tokens[#tokens + 1] = { type = "num", value = math.exp(1), label = "e" }
            end
            i = i + #matched
        end
    end
    return tokens
end

-- Grammar:  expr  := term (('+'|'-') term)*
--           term  := unary (('*'|'/'|'%') unary)*
--           unary := ('-'|'+') unary | power
--           power := primary ('^' unary)?
--           primary := number | Mult | Chips | fn '(' expr (',' expr)* ')' | '(' expr ')'
local function parse(src)
    local tokens = tokenize(src)
    if #tokens == 0 then error("Type a formula using Mult and Chips", 0) end

    local pos = 1
    local function peek() return tokens[pos] end
    local function take()
        local t = tokens[pos]
        pos = pos + 1
        return t
    end
    local function is_op(t, v) return t ~= nil and t.type == "op" and t.value == v end

    local parse_expr, parse_unary

    local function parse_primary()
        local t = take()
        if not t then error("The formula ends too early", 0) end
        if t.type == "num" then
            return { k = "num", v = t.value, digits = t.digits }
        elseif t.type == "var" then
            return { k = "var", name = t.name }
        elseif t.type == "fn" then
            if not is_op(take(), "(") then error("Put a ( after " .. t.name, 0) end
            local args = { parse_expr() }
            while is_op(peek(), ",") do
                take()
                args[#args + 1] = parse_expr()
            end
            if not is_op(take(), ")") then error("Missing a ) after " .. t.name, 0) end
            local wanted = FUNCTIONS[t.name][1]
            if #args ~= wanted then error(t.name .. " needs " .. wanted .. " value(s)", 0) end
            return { k = "fn", name = t.name, args = args }
        elseif is_op(t, "(") then
            local inner = parse_expr()
            if not is_op(take(), ")") then error("Missing a )", 0) end
            return inner
        end
        error("Unexpected '" .. tostring(t.value or t.name) .. "'", 0)
    end

    local function parse_power()
        local base = parse_primary()
        if is_op(peek(), "^") then
            take()
            return { k = "bin", op = "^", a = base, b = parse_unary() }
        end
        return base
    end

    function parse_unary()
        local t = peek()
        if is_op(t, "-") then
            take()
            local operand = parse_unary()
            if operand.k == "num" then return { k = "num", v = -operand.v, digits = operand.digits } end -- "-5" is just a number
            return { k = "neg", a = operand }
        elseif is_op(t, "+") then
            take()
            return parse_unary()
        end
        return parse_power()
    end

    local function parse_term()
        local left = parse_unary()
        while is_op(peek(), "*") or is_op(peek(), "/") or is_op(peek(), "%") do
            local op = take().value
            left = { k = "bin", op = op, a = left, b = parse_unary() }
        end
        return left
    end

    function parse_expr()
        local left = parse_term()
        while is_op(peek(), "+") or is_op(peek(), "-") do
            local op = take().value
            left = { k = "bin", op = op, a = left, b = parse_term() }
        end
        return left
    end

    local tree = parse_expr()
    if pos <= #tokens then
        local t = tokens[pos]
        error("Unexpected '" .. tostring(t.value or t.name) .. "' (missing an operator?)", 0)
    end
    return tree
end

-- Each binary operator, each unary minus (on anything but a plain number) and
-- each function call is one operation. Parentheses and numbers are free.
local function count_ops(node)
    if node.k == "num" or node.k == "var" then return 0 end
    if node.k == "neg" then return 1 + count_ops(node.a) end
    if node.k == "bin" then return 1 + count_ops(node.a) + count_ops(node.b) end
    local n = 1
    for _, arg in ipairs(node.args) do n = n + count_ops(arg) end
    return n
end

-- Every operator / function a formula uses (as a set), e.g. { ["^"] = true, sin = true }
local function collect_used(node, used)
    if node.k == "neg" then
        collect_used(node.a, used)
    elseif node.k == "bin" then
        used[node.op] = true
        collect_used(node.a, used)
        collect_used(node.b, used)
    elseif node.k == "fn" then
        used[node.name] = true
        for _, arg in ipairs(node.args) do collect_used(arg, used) end
    end
    return used
end

-- How many digits the longest typed number in the formula has (pi, e, tau don't count)
local function longest_constant(node)
    if node.k == "num" then return node.digits or 0 end
    if node.k == "var" then return 0 end
    if node.k == "neg" then return longest_constant(node.a) end
    if node.k == "bin" then return math.max(longest_constant(node.a), longest_constant(node.b)) end
    local m = 0
    for _, arg in ipairs(node.args) do m = math.max(m, longest_constant(arg)) end
    return m
end

local BIN = {
    ["+"] = function(a, b) return a + b end,
    ["-"] = function(a, b) return a - b end,
    ["*"] = function(a, b) return a * b end,
    ["/"] = function(a, b) return a / b end,
    ["%"] = function(a, b) return a % b end,
    ["^"] = function(a, b) return a ^ b end,
}

-- A sub-result that is undefined (0/0, 5 % 0 ...) counts as 0 for that term only,
-- so it can't wipe out the rest of the formula.
local function defined(v)
    if v ~= v then return 0 end
    return v
end

------------------------------------------------------------------------
-- Imaginary results
-- When a function / operator has no real answer (acos(100), sqrt(-4), ln(-2),
-- (-8)^0.5 ...) the formula keeps the REAL part of the true complex answer, and
-- the size of the IMAGINARY part is collected here. Imaginary parts that came
-- from a term using only Chips go to ImagiChips, from a term using only Mult
-- go to ImagiMult, and from a term using both go to both.
------------------------------------------------------------------------

local PI = math.pi
local IMAG = { c = 0, m = 0 } -- filled while a formula runs, see MATHY.run

local function record_imag(im, uses_m, uses_c)
    if not im or im ~= im then return end
    im = math.abs(im)
    if im == 0 then return end
    if im > 1e300 then im = 1e300 end
    if uses_c then IMAG.c = IMAG.c + im end
    if uses_m then IMAG.m = IMAG.m + im end
end

local function acosh_size(x) return math.log(x + math.sqrt(x * x - 1)) end -- x >= 1

-- Only called when the real answer is NaN. Returns real part, imaginary part.
local COMPLEX = {
    sqrt = function(x) return 0, math.sqrt(-x) end,
    ln = function(x) return math.log(-x), PI end,
    log = function(x) return math.log(-x) / math.log(10), PI / math.log(10) end,
    log2 = function(x) return math.log(-x) / math.log(2), PI / math.log(2) end,
    asin = function(x)
        if x > 1 then return PI / 2, acosh_size(x) end
        return -PI / 2, acosh_size(-x)
    end,
    acos = function(x)
        if x > 1 then return 0, acosh_size(x) end
        return PI, acosh_size(-x)
    end,
    acosh = function(x)
        if x < -1 then return math.log(-x + math.sqrt(x * x - 1)), PI end
        return 0, math.acos(x)
    end,
    atanh = function(x) return 0.5 * math.log(math.abs((1 + x) / (1 - x))), PI / 2 end,
    ["^"] = function(a, b) -- negative base, fractional power
        local r = math.abs(a) ^ b
        return r * math.cos(PI * b), r * math.sin(PI * b)
    end,
}

-- Returns the compiled function, plus whether it uses Mult and whether it uses Chips.
local function compile(node)
    if node.k == "num" then
        local v = node.v
        return function() return v end, false, false
    elseif node.k == "var" then
        if node.name == "M" then return function(m, c) return m end, true, false end
        return function(m, c) return c end, false, true
    elseif node.k == "neg" then
        local a, uses_m, uses_c = compile(node.a)
        return function(m, c) return -a(m, c) end, uses_m, uses_c
    elseif node.k == "bin" then
        local a, am, ac = compile(node.a)
        local b, bm, bc = compile(node.b)
        local op, cplx = BIN[node.op], COMPLEX[node.op]
        local uses_m, uses_c = am or bm, ac or bc
        return function(m, c)
            local x, y = a(m, c), b(m, c)
            local v = op(x, y)
            if v ~= v then
                if cplx then
                    local re, im = cplx(x, y)
                    record_imag(im, uses_m, uses_c)
                    return defined(re)
                end
                return 0
            end
            return v
        end, uses_m, uses_c
    end

    local f, cplx = FUNCTIONS[node.name][2], COMPLEX[node.name]
    local args, uses_m, uses_c = {}, false, false
    for i, arg in ipairs(node.args) do
        local fa, am, ac = compile(arg)
        args[i] = fa
        uses_m, uses_c = uses_m or am, uses_c or ac
    end
    if #args == 1 then
        local a = args[1]
        return function(m, c)
            local x = a(m, c)
            local v = f(x)
            if v ~= v then
                if cplx then
                    local re, im = cplx(x)
                    record_imag(im, uses_m, uses_c)
                    return defined(re)
                end
                return 0
            end
            return v
        end, uses_m, uses_c
    end
    local a, b = args[1], args[2]
    return function(m, c) return defined(f(a(m, c), b(m, c))) end, uses_m, uses_c
end

-- Scores are kept finite and never negative.
local function sanitize(v)
    if type(v) ~= "number" or v ~= v then return 0 end
    if v > 1e300 then return 1e300 end
    if v < 0 then return 0 end
    return v
end

-- Returns { ok, err, ops, fn }. Ignores the operation limit.
local function build(src)
    local ok, tree = pcall(parse, src)
    if not ok then return { ok = false, err = tostring(tree) } end
    return { ok = true, ops = count_ops(tree), fn = compile(tree), used = collect_used(tree, {}), digits = longest_constant(tree) }
end

-- Returns { ok, err, ops, fn }, enforcing the operation limit.
function MATHY.analyse(src)
    local result = build(src)
    if result.ok then
        local limit = MATHY.limit()
        local locked = {}
        for name in pairs(result.used) do
            if not MATHY.is_unlocked(name) then locked[#locked + 1] = name end
        end
        table.sort(locked, function(a, b)
            local pa, pb = MATHY.UNLOCK_COSTS[a], MATHY.UNLOCK_COSTS[b]
            if pa ~= pb then return pa < pb end
            return a < b
        end)
        if #locked > 0 then
            local shown = {}
            for i = 1, math.min(#locked, 3) do
                shown[i] = string.format("%s $%d", locked[i], MATHY.UNLOCK_COSTS[locked[i]])
            end
            result.ok = false
            result.locked = locked
            result.err = "Locked: " .. table.concat(shown, ", ") .. ((#locked > 3) and (" +" .. (#locked - 3) .. " more") or "")
        elseif result.digits > MATHY.const_length() then
            result.ok = false
            result.too_long = true
            result.err = string.format("Numbers can have at most %d digit%s (you used %d)",
                MATHY.const_length(), MATHY.const_length() == 1 and "" or "s", result.digits)
        elseif result.ops > limit then
            result.ok = false
            result.err = string.format("That uses %d operations and the limit is %d", result.ops, limit)
        end
    end
    return result
end

------------------------------------------------------------------------
-- The scoring calculation
------------------------------------------------------------------------

function MATHY.get_expr()
    return (G.GAME and G.GAME.mathy and G.GAME.mathy.expr) or MATHY.DEFAULT
end

-- Runs a compiled formula. Returns the score and the ImagiChips / ImagiMult
-- values (0 when nothing went imaginary). When there are any, iC * iM is
-- added to the end of the score; a box that wasn't used counts as 1.
function MATHY.run(fn, m, c)
    IMAG.c, IMAG.m = 0, 0
    local ok, value = pcall(fn, m, c)
    if not ok then
        IMAG.c, IMAG.m = 0, 0
        value = m * c
    end
    local ic, im = IMAG.c, IMAG.m
    value = sanitize(value)
    if ic > 0 or im > 0 then
        value = sanitize(value + (ic > 0 and ic or 1) * (im > 0 and im or 1))
    end
    return value, ic, im
end

-- Keeps the two imaginary boxes on the HUD up to date. They are added to the
-- layout the first time something goes imaginary (see replace_ui) and removed
-- again at the end of the round.
local function imag_text(x)
    if x <= 0 then return "1i" end
    return string.format("%.3gi", x)
end

function MATHY.note_imaginary(ic, im)
    local ui = MATHY.ui
    local tc, tm = imag_text(ic), imag_text(im)
    if ui.imagi_c ~= tc then ui.imagi_c = tc end
    if ui.imagi_m ~= tm then ui.imagi_m = tm end
    if (ic > 0 or im > 0) and not MATHY.imag_layout and not MATHY.imag_queued then
        MATHY.imag_layout = true
        MATHY.queue_rebuild()
    end
end

-- Rebuilds the HUD formula from an event (never in the middle of scoring code).
function MATHY.queue_rebuild()
    if MATHY.imag_queued then return end
    MATHY.imag_queued = true
    G.E_MANAGER:add_event(Event({
        func = function()
            MATHY.imag_queued = false
            MATHY.rebuild_score_ui()
            return true
        end,
    }))
end

function MATHY.hide_imaginary()
    if MATHY.imag_layout then
        MATHY.imag_layout = false
        MATHY.queue_rebuild()
    end
end

-- Called every time a hand is scored (and every frame while the score
-- animates), so formulas are compiled once and cached by their text.
function MATHY.evaluate(mult, chips)
    local m, c = tonum(mult), tonum(chips)
    local expr = MATHY.get_expr()
    local compiled = MATHY.cache[expr]
    if not compiled then
        compiled = build(expr)
        if not compiled.ok then compiled = build(MATHY.DEFAULT) end
        MATHY.cache[expr] = compiled
    end
    local value, ic, im = MATHY.run(compiled.fn, m, c)
    MATHY.note_imaginary(ic, im)
    if to_big then return to_big(value) end
    return value
end

local calculation = SMODS.Scoring_Calculation({
    key = "mathy",
    text = "f", -- replaces the "X" between Chips and Mult
    func = function(self, chips, mult, flames)
        return MATHY.evaluate(mult, chips)
    end,
    -- Lays the formula out like maths on the HUD: numbers, operators and brackets
    -- are plain text, and every Mult / Chips in the formula is a live coloured
    -- score box, e.g.   19 * [Mult] ^ ( [Chips] + [Mult] )
    -- The whole row is the button that opens the editor.
    replace_ui = function(self)
        local ok, tokens = pcall(tokenize, MATHY.get_expr())
        if not ok or not tokens or #tokens == 0 then
            tokens = tokenize(MATHY.DEFAULT)
        end

        local vars = 0
        for _, token in ipairs(tokens) do
            if token.type == "var" then vars = vars + 1 end
        end

        -- base sizes: longer formulas get smaller pieces
        local imag = MATHY.imag_layout -- ImagiChips / ImagiMult boxes are shown
        if imag then vars = vars + 2 end
        local count = #tokens + (imag and 4 or 0)
        local text_scale = (count <= 5 and 0.8) or (count <= 9 and 0.62) or (count <= 14 and 0.5) or 0.4
        local box_w = (vars <= 1 and 2) or (vars == 2 and 1.5) or (vars == 3 and 1) or 0.85
        local box_h = (count <= 9) and 1 or 0.8
        local box_scale = (vars <= 1 and 0.4) or (vars == 2 and 0.34) or 0.28

        -- 1) describe every piece and estimate its width at the base sizes
        local function char_count(s) return select(2, s:gsub("[^\128-\191]", "")) end
        local function text_width(s, size) return char_count(s) * size * MATHY.HUD_CHAR_WIDTH + 0.08 end

        local pieces, total = {}, 0
        for _, token in ipairs(tokens) do
            local piece
            if token.type == "var" then
                piece = { kind = "var", name = token.name, w = box_w + 0.2 }
            elseif token.type == "num" then
                local value = token.value
                local label = token.label
                    or ((value == math.floor(value)) and string.format("%.0f", value) or string.format("%.4g", value))
                piece = { kind = "text", text = label, colour = G.C.UI.TEXT_LIGHT, size = text_scale }
            elseif token.type == "fn" then
                piece = { kind = "text", text = token.name, colour = HEX("bca4ff"), size = text_scale * 0.8 }
            elseif token.type == "op" then
                local bracket = token.value == "(" or token.value == ")"
                piece = { kind = "text", text = token.value, colour = G.C.UI.TEXT_LIGHT, size = bracket and text_scale * 1.25 or text_scale }
            end
            if piece then
                if piece.kind == "text" then piece.w = text_width(piece.text, piece.size) end
                pieces[#pieces + 1] = piece
                total = total + piece.w
            end
        end

        if imag then
            local function add(piece)
                pieces[#pieces + 1] = piece
                total = total + piece.w
            end
            local function add_text(text)
                add({ kind = "text", text = text, colour = G.C.UI.TEXT_LIGHT, size = text_scale, w = text_width(text, text_scale) })
            end
            add_text("+")
            add({ kind = "imagi", ref = "imagi_m", colour = G.C.GREEN, w = box_w + 0.2 })
            add_text("*")
            add({ kind = "imagi", ref = "imagi_c", colour = G.C.PURPLE, w = box_w + 0.2 })
        end

        -- 2) fit it into the HUD: shrink everything first; if that would make it
        --    too small to read, split the formula over 2 or 3 rows instead
        local max_w = MATHY.HUD_MAX_WIDTH
        local rows, shrink = 1, 1
        if total > max_w then
            for r = 1, 3 do
                rows = r
                -- (rows after the first get a little slack, wrapping is never perfectly even)
                shrink = math.min(1, max_w / (total / r * (r > 1 and 1.15 or 1)))
                if shrink >= MATHY.HUD_MIN_SHRINK then break end
            end
            shrink = math.max(shrink, 0.4)
        end
        local row_limit = max_w / shrink -- row width in base units

        box_w = box_w * shrink
        box_scale = box_scale * shrink
        box_h = math.max(0.45, box_h * shrink)

        local seen = {}
        local function score_box(kind)
            local primary = not seen[kind]
            seen[kind] = true
            -- "cm" centres the number inside the box (the defaults are right / left aligned)
            local args = { scale = box_scale, w = box_w, h = box_h, align = "cm" }
            local id
            if kind == "C" then
                args.type, args.text, id = "chips", "chip_text", "hand_chips_container"
            else
                args.type, id = "mult", "hand_mult_container"
            end
            -- Steamodded's own updater only refreshes the first box of each kind;
            -- the extra copies mirror it.
            if not primary then args.func = "mathy_mirror_UI_set" end
            local box = SMODS.GUI.score_container(args)
            -- score_container pads one side with a small spacer; drop it so the
            -- number sits exactly in the middle
            for key, node in pairs(box.nodes) do
                if node.n == G.UIT.B then box.nodes[key] = nil end
            end
            return {
                n = G.UIT.C,
                config = { align = "cm", id = primary and id or nil, padding = 0.02 },
                nodes = { box },
            }
        end

        local function text_piece(text, colour, size)
            return {
                n = G.UIT.C,
                config = { align = "cm", padding = 0.02 },
                nodes = { {
                    n = G.UIT.T,
                    config = { text = text, lang = lang_for(text), scale = size, colour = colour, shadow = true },
                } },
            }
        end

        -- ImagiChips (purple) / ImagiMult (green): plain coloured boxes showing a value from MATHY.ui
        local function imagi_box(ref_value, colour)
            return {
                n = G.UIT.C,
                config = { align = "cm", padding = 0.02 },
                nodes = { {
                    n = G.UIT.C,
                    config = { align = "cm", minw = box_w, minh = box_h, r = 0.1, colour = colour, emboss = 0.05 },
                    nodes = { {
                        n = G.UIT.T,
                        config = { ref_table = MATHY.ui, ref_value = ref_value, scale = box_scale * 1.2, colour = G.C.UI.TEXT_LIGHT, shadow = true },
                    } },
                } },
            }
        end

        -- 3) pack the pieces into rows (in order, wrapping when a row is full)
        local row_nodes, current, current_w = {}, {}, 0
        for _, piece in ipairs(pieces) do
            if #current > 0 and current_w + piece.w > row_limit and #row_nodes < rows - 1 then
                row_nodes[#row_nodes + 1] = current
                current, current_w = {}, 0
            end
            if piece.kind == "var" then
                current[#current + 1] = score_box(piece.name)
            elseif piece.kind == "imagi" then
                current[#current + 1] = imagi_box(piece.ref, piece.colour)
            else
                current[#current + 1] = text_piece(piece.text, piece.colour, piece.size * shrink)
            end
            current_w = current_w + piece.w
        end
        row_nodes[#row_nodes + 1] = current

        local nodes
        if #row_nodes == 1 then
            nodes = row_nodes[1]
        else
            -- several rows: one column holding a row per line
            local stacked = {}
            for _, r in ipairs(row_nodes) do
                stacked[#stacked + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.02 }, nodes = r }
            end
            nodes = { { n = G.UIT.C, config = { align = "cm" }, nodes = stacked } }
        end

        return {
            n = G.UIT.R,
            config = {
                id = "hand_operator_container", -- Steamodded looks this up by id
                align = "cm", minh = box_h, padding = 0.05,
                colour = G.C.CLEAR, hover = true, button = "mathy_open",
            },
            nodes = nodes,
        }
    end,
    -- Replaces Steamodded's default operator-text handling (which would write
    -- the "f" into our first piece). Runs every frame, so only do work once.
    update_ui = function(self, container, chip_display, mult_display, operator)
        if container and container.config and not container.config.mathy_laid_out then
            container.config.mathy_laid_out = true
            if container.UIBox then container.UIBox:recalculate() end
            if SMODS.refresh_score_UI_list then SMODS.refresh_score_UI_list() end
        end
    end,
})
MATHY.calc_key = calculation.key

-- Extra Mult / Chips boxes copy the first box of their kind.
G.FUNCS.mathy_mirror_UI_set = function(e)
    local hand = G.GAME.current_round.current_hand
    local shown = hand[e.config.text]
    if e.config.mathy_last ~= shown then
        e.config.mathy_last = shown
        e.config.object.scale = scale_number(hand[e.config.type] or 0, e.config.scale, 1000)
        e.config.object:update_text()
    end
end

-- Steamodded only rebuilds the score area when the calculation's *key* changes,
-- so after the formula changes we clear what it remembers and let it lay the new
-- formula out again.
function MATHY.rebuild_score_ui()
    local calc = G.GAME and G.GAME.current_scoring_calculation
    if not (G.HUD and calc and calc.key == MATHY.calc_key) then return end
    local area = G.HUD:get_UIE_by_ID("hand_text_area")
    if not area then return end
    area.config.current_scoring_calculation = nil
    G.FUNCS.SMODS_scoring_calculation_function(area)
end

------------------------------------------------------------------------
-- Menu state
------------------------------------------------------------------------

function MATHY.can_afford()
    local state = G.GAME and G.GAME.mathy
    if not state then return false end
    if state.free then return true end
    return tonum(G.GAME.dollars) - (G.GAME.bankrupt_at or 0) >= MATHY.COST
end

function MATHY.can_confirm()
    return MATHY.analysis and MATHY.analysis.ok and MATHY.can_afford()
end

function MATHY.refresh()
    local a = MATHY.analyse(MATHY.text)
    MATHY.analysis = a
    local ui = MATHY.ui

    ui.limit_text = string.format("Operation Limit: %d   Used: %s",
        MATHY.limit(), a.ops and tostring(a.ops) or "-")
    local cost = MATHY.const_cost()
    ui.const_text = cost and string.format("Max Constant Length: %d  (+1 for $%d)", MATHY.const_length(), cost)
        or string.format("Max Constant Length: %d  (maxed)", MATHY.const_length())

    if a.ok then
        local value, ic, im = MATHY.run(a.fn, 10, 100)
        ui.preview = string.format("With Mult 10 and Chips 100 the score is %.6g", value)
            .. ((ic > 0 or im > 0) and " (incl. imaginary)" or "")
        ui.status = MATHY.can_afford() and "Looks good" or ("Not enough money, this costs $" .. MATHY.COST)
    else
        if a.locked then
            ui.preview = "Click a dark (locked) button to unlock it"
            ui.status = a.err
        elseif a.too_long then
            ui.preview = "Buy Max Constant Length to type longer numbers"
            ui.status = a.err
        else
            ui.preview = ""
            ui.status = "Error: " .. a.err
        end
    end

    local state = G.GAME and G.GAME.mathy
    ui.confirm_text = (state and state.free) and "Confirm  Free" or ("Confirm  $" .. MATHY.COST)
end

-- Adds typed or pasted text to the formula (plain ASCII only, length-limited).
function MATHY.type(text)
    if not MATHY.open then return end
    text = text:gsub("\195\151", "*"):gsub("\195\183", "/") -- x and division signs
    text = text:gsub("\207\128", "pi"):gsub("\207\132", "tau") -- the symbols for pi and tau
    text = text:gsub("[^\32-\126]", "")                     -- plain ASCII only
    text = text:sub(1, MATHY.MAX_LENGTH - #MATHY.text)
    if #text == 0 then return end
    MATHY.text = MATHY.text .. text
    MATHY.refresh()
end

function MATHY.backspace()
    MATHY.text = MATHY.text:sub(1, -2)
    MATHY.refresh()
end

-- The menu can only be opened when nothing is being scored or animated.
function MATHY.can_open_now()
    if not G.GAME or not G.GAME.mathy or MATHY.open or G.OVERLAY_MENU then return false end
    local calc = G.GAME.current_scoring_calculation
    if not calc or calc.key ~= MATHY.calc_key then return false end
    if G.CONTROLLER and G.CONTROLLER.locked then return false end
    local s = G.STATES
    return G.STATE == s.SELECTING_HAND or G.STATE == s.SHOP or G.STATE == s.BLIND_SELECT
end

function MATHY.open_menu()
    if MATHY.open or G.OVERLAY_MENU then return end
    MATHY.text = MATHY.get_expr()
    MATHY.open = true
    MATHY.prev_key_repeat = love.keyboard.hasKeyRepeat()
    love.keyboard.setKeyRepeat(true)
    if love.keyboard.setTextInput then love.keyboard.setTextInput(true) end
    MATHY.refresh()
    G.SETTINGS.paused = true
    G.FUNCS.overlay_menu({ definition = MATHY.create_menu() })
end

function MATHY.close_menu()
    if MATHY.open then
        MATHY.open = false
        love.keyboard.setKeyRepeat(MATHY.prev_key_repeat or false)
    end
    if G.OVERLAY_MENU then G.FUNCS.exit_overlay_menu() end
end

-- True while our menu is the active overlay (self-heals if it was closed some other way).
local function menu_is_open()
    if MATHY.open and not G.OVERLAY_MENU then
        MATHY.open = false
        love.keyboard.setKeyRepeat(MATHY.prev_key_repeat or false)
    end
    return MATHY.open
end

------------------------------------------------------------------------
-- Keyboard: the menu behaves like a text box
------------------------------------------------------------------------

local textinput_ref = love.textinput
function love.textinput(text, ...)
    if menu_is_open() then
        MATHY.type(text)
        return
    end
    if textinput_ref then return textinput_ref(text, ...) end
end

local keypressed_ref = love.keypressed
function love.keypressed(key, ...)
    if menu_is_open() then
        if key == "backspace" then
            MATHY.backspace()
        elseif key == "return" or key == "kpenter" then
            if MATHY.can_confirm() then G.FUNCS.mathy_confirm({ config = {} }) end
        elseif key == "escape" then
            MATHY.close_menu()
        elseif key == "v" and love.keyboard.isDown("lctrl", "rctrl") then
            local ok, clip = pcall(love.system.getClipboardText)
            if ok and type(clip) == "string" then MATHY.type((clip:gsub("[\r\n]", " "))) end
        end
        return -- the menu swallows every key so the game doesn't react to typing
    end
    if keypressed_ref then return keypressed_ref(key, ...) end
end

------------------------------------------------------------------------
-- Menu UI
------------------------------------------------------------------------

local function token_button(label, insert, colour)
    return {
        n = G.UIT.C,
        config = { align = "cm", padding = 0.025 },
        nodes = {
            {
                n = G.UIT.C,
                config = {
                    align = "cm", minw = 0.9, minh = 0.44, r = 0.08, hover = true, shadow = true,
                    colour = colour, button = "mathy_insert", func = "mathy_token_update",
                    -- name is what gets unlocked (the button label: "sinh", "^", ...)
                    ref_table = { text = insert, name = label, colour = colour },
                },
                nodes = { { n = G.UIT.T, config = { text = label, lang = label:find("[\128-\255]") and lang_for(label) or nil, scale = 0.34, colour = G.C.UI.TEXT_LIGHT, shadow = true } } },
            },
        },
    }
end

local function token_row(defs, colour)
    local nodes = {}
    for _, def in ipairs(defs) do
        nodes[#nodes + 1] = token_button(def[1], def[2] or def[1], def[3] or colour)
    end
    return { n = G.UIT.R, config = { align = "cm" }, nodes = nodes }
end

local function text_row(ref_value, scale, colour)
    return {
        n = G.UIT.R,
        config = { align = "cm", padding = 0.015 },
        nodes = { { n = G.UIT.T, config = { ref_table = MATHY.ui, ref_value = ref_value, scale = scale, colour = colour } } },
    }
end

function MATHY.create_menu()
    local ops = G.C.ORANGE
    local funcs = HEX("7b5fd6")
    local digits = G.C.JOKER_GREY

    local keypad = {
        token_row({ { "Mult", "Mult", G.C.MULT }, { "Chips", "Chips", G.C.CHIPS },
            { "+" }, { "-" }, { "*" }, { "/" }, { "^" }, { "%" }, { "(" }, { ")" }, { "," } }, ops),
        token_row({ { "sqrt", "sqrt(" }, { "cbrt", "cbrt(" }, { "abs", "abs(" }, { "exp", "exp(" },
            { "log", "log(" }, { "ln", "ln(" }, { "log2", "log2(" }, { "floor", "floor(" }, { "ceil", "ceil(" },
            { "round", "round(" } }, funcs),
        token_row({ { "sin", "sin(" }, { "cos", "cos(" }, { "tan", "tan(" }, { "sec", "sec(" }, { "csc", "csc(" },
            { "cot", "cot(" }, { "asin", "asin(" }, { "acos", "acos(" }, { "atan", "atan(" } }, funcs),
        token_row({ { "sinh", "sinh(" }, { "cosh", "cosh(" }, { "tanh", "tanh(" }, { "asinh", "asinh(" },
            { "acosh", "acosh(" }, { "atanh", "atanh(" }, { "min", "min(" }, { "max", "max(" } }, funcs),
        token_row({ { "0" }, { "1" }, { "2" }, { "3" }, { "4" }, { "5" }, { "6" }, { "7" }, { "8" }, { "9" },
            { "." }, { "π", "pi" }, { "e" } }, digits),
    }

    local function action_button(label_node, button, colour, minw, func)
        return {
            n = G.UIT.C,
            config = { align = "cm", padding = 0.05 },
            nodes = {
                {
                    n = G.UIT.C,
                    config = {
                        align = "cm", minw = minw, minh = 0.55, r = 0.1, hover = true, shadow = true,
                        colour = colour, button = button, func = func,
                    },
                    nodes = { label_node },
                },
            },
        }
    end

    local function label(text)
        return { n = G.UIT.T, config = { text = text, scale = 0.4, colour = G.C.UI.TEXT_LIGHT, shadow = true } }
    end

    local actions = {
        n = G.UIT.R,
        config = { align = "cm", padding = 0.03 },
        nodes = {
            action_button(label("Backspace"), "mathy_backspace", G.C.ORANGE, 2.4),
            action_button(label("Clear"), "mathy_clear", G.C.RED, 1.8),
            action_button(
                { n = G.UIT.T, config = { ref_table = MATHY.ui, ref_value = "confirm_text", scale = 0.4, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
                "mathy_confirm", G.C.GREEN, 3.2, "mathy_confirm_check"),
        },
    }

    local textbox = {
        n = G.UIT.R,
        config = { align = "cm", padding = 0.05 },
        nodes = {
            {
                n = G.UIT.C,
                config = { align = "cm", padding = 0.1, r = 0.1, colour = G.C.BLACK, minw = 10, minh = 0.7, emboss = 0.05, func = "mathy_text_update" },
                nodes = { { n = G.UIT.T, config = { ref_table = MATHY.ui, ref_value = "display", scale = 0.5, colour = G.C.WHITE } } },
            },
        },
    }

    local contents = {
        { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = {
            { n = G.UIT.T, config = { text = "Define your scoring operation", scale = 0.55, colour = G.C.WHITE, shadow = true } } } },
        {
            n = G.UIT.R, config = { align = "cm", padding = 0.02 }, nodes = {
                { n = G.UIT.C, config = { align = "cm", padding = 0.1 }, nodes = {
                    { n = G.UIT.T, config = { ref_table = MATHY.ui, ref_value = "limit_text", scale = 0.36, colour = G.C.UI.TEXT_LIGHT } } } },
                { n = G.UIT.C, config = { align = "cm", padding = 0.03 }, nodes = {
                    { n = G.UIT.C, config = {
                        align = "cm", minh = 0.42, padding = 0.06, r = 0.08, hover = true, shadow = true,
                        colour = G.C.GOLD, button = "mathy_buy_length", func = "mathy_length_update" }, nodes = {
                        { n = G.UIT.T, config = { ref_table = MATHY.ui, ref_value = "const_text", scale = 0.3, colour = G.C.UI.TEXT_LIGHT, shadow = true } } } } } },
            },
        },
        textbox,
        text_row("status", 0.36, G.C.UI.TEXT_LIGHT),
        text_row("info", 0.3, G.C.UI.TEXT_LIGHT), -- the preview, or the price of a hovered locked button
    }
    for _, row in ipairs(keypad) do contents[#contents + 1] = row end
    contents[#contents + 1] = actions

    return create_UIBox_generic_options({
        back_func = "mathy_close",
        back_label = "Cancel",
        contents = contents,
    })
end

------------------------------------------------------------------------
-- Menu callbacks
------------------------------------------------------------------------

-- Runs every frame on the text box: shows the end of the text with a blinking caret.
G.FUNCS.mathy_text_update = function(e)
    -- the info line shows the price of a locked button while hovering it, else the preview
    local info = MATHY.ui.preview
    if MATHY.hover_name and love.timer.getTime() - (MATHY.hover_time or 0) < 0.15 then
        info = string.format("%s is locked: click to unlock it for $%d", MATHY.hover_name, MATHY.UNLOCK_COSTS[MATHY.hover_name] or 0)
    end
    if MATHY.ui.info ~= info then MATHY.ui.info = info end

    local text = MATHY.text
    if #text > MATHY.SHOWN_CHARS then text = ".." .. text:sub(-(MATHY.SHOWN_CHARS - 2)) end
    local caret = (math.floor(love.timer.getTime() * 2) % 2 == 0) and "|" or " "
    local shown = text .. caret
    if MATHY.ui.display ~= shown then MATHY.ui.display = shown end
end

G.FUNCS.mathy_insert = function(e)
    local info = e.config.ref_table
    -- clicking a locked button buys it first
    if not MATHY.is_unlocked(info.name) and not MATHY.unlock(info.name) then return end
    MATHY.type(info.text)
end

G.FUNCS.mathy_buy_length = function(e) MATHY.upgrade_const() end

-- Dark when it can't be bought right now.
G.FUNCS.mathy_length_update = function(e)
    local cost = MATHY.const_cost()
    local can = cost and (tonum(G.GAME.dollars) - (G.GAME.bankrupt_at or 0) >= cost)
    e.config.colour = can and G.C.GOLD or G.C.UI.BACKGROUND_INACTIVE
end

-- Runs every frame on each keypad button: dark when locked, and reports hovering.
G.FUNCS.mathy_token_update = function(e)
    local info = e.config.ref_table
    local locked = not MATHY.is_unlocked(info.name)
    if info.shown_locked ~= locked then
        info.shown_locked = locked
        e.config.colour = locked and G.C.UI.BACKGROUND_INACTIVE or info.colour
        local label = e.children and e.children[1]
        if label and label.config then label.config.colour = locked and G.C.UI.TEXT_INACTIVE or G.C.UI.TEXT_LIGHT end
    end
    if locked and e.states and e.states.hover and e.states.hover.is then
        MATHY.hover_name = info.name
        MATHY.hover_time = love.timer.getTime()
    end
end

G.FUNCS.mathy_backspace = function(e) MATHY.backspace() end

G.FUNCS.mathy_clear = function(e)
    MATHY.text = ""
    MATHY.refresh()
end

G.FUNCS.mathy_close = function(e) MATHY.close_menu() end

G.FUNCS.mathy_confirm_check = function(e)
    if MATHY.can_confirm() then
        e.config.colour = G.C.GREEN
        e.config.button = "mathy_confirm"
    else
        e.config.colour = G.C.UI.BACKGROUND_INACTIVE
        e.config.button = nil
    end
end

G.FUNCS.mathy_confirm = function(e)
    if not MATHY.can_confirm() then return end
    local state = G.GAME.mathy
    if not state.free then ease_dollars(-MATHY.COST) end
    state.free = false
    state.prompt = false
    state.expr = MATHY.text

    MATHY.imag_layout = false -- the new formula decides again whether the imaginary boxes are needed
    MATHY.rebuild_score_ui()

    MATHY.close_menu()
end

-- Opens the menu (HUD click or Ctrl+F). Opening is free, only confirming costs money.
G.FUNCS.mathy_open = function(e)
    if MATHY.can_open_now() then
        MATHY.open_menu()
    elseif G.GAME and G.GAME.mathy and not MATHY.open and not G.OVERLAY_MENU then
        play_sound("cancel", 1, 0.5) -- e.g. clicked in the middle of scoring
    end
end

for _, side in ipairs({ "l", "r" }) do
    SMODS.Keybind({
        key = "mathy_menu_" .. side,
        key_pressed = "f",
        held_keys = { side .. "ctrl" },
        action = function(self)
            G.FUNCS.mathy_open({ config = {} })
        end,
    })
end

-- The imaginary boxes go away again at the end of every round (and at run start).
-- A mod only gets one reset_game_globals, so chain onto any existing one.
local previous_reset = SMODS.current_mod.reset_game_globals
function SMODS.current_mod.reset_game_globals(run_start)
    if previous_reset then previous_reset(run_start) end
    MATHY.hide_imaginary()
end

------------------------------------------------------------------------
-- Opens the menu once, as soon as the first blind select screen is ready.
-- (Driven by a flag in G.GAME instead of an event, so it also survives
-- saving and quitting before the menu was dismissed.)
------------------------------------------------------------------------

local game_update_ref = Game.update
function Game:update(dt)
    game_update_ref(self, dt)
    local state = G.GAME and G.GAME.mathy
    if state and state.prompt and G.HUD and G.STATE == G.STATES.BLIND_SELECT and G.STATE_COMPLETE
        and not G.OVERLAY_MENU and not G.screenwipe and not (G.CONTROLLER and G.CONTROLLER.locked) then
        state.prompt = false
        MATHY.open_menu()
    end
end

------------------------------------------------------------------------
-- Run setup. Used by the Mathy Deck itself and by the Fusion Deck (decks.lua),
-- so it is safe to call twice: the second call does nothing.
------------------------------------------------------------------------

function MATHY.init_run()
    if not G.GAME or G.GAME.mathy then return end
    MATHY.imag_layout = false
    -- expr: the formula, free: the next definition costs nothing,
    -- prompt: the menu still has to open at the start of the run
    -- unlocked: functions bought so far (name -> true)
    G.GAME.mathy = { expr = MATHY.DEFAULT, free = true, prompt = true, unlocked = {}, const_len = MATHY.CONST_START }
    -- Steamodded keeps the active calculation in G.GAME as an object; the
    -- HUD swaps to our display (and the clickable "f") by itself.
    G.GAME.current_scoring_calculation = SMODS.Scoring_Calculations[MATHY.calc_key]:new()
end

------------------------------------------------------------------------
-- The deck
------------------------------------------------------------------------

SMODS.Back({
    key = "mathy",
    atlas = "decks",
    pos = { x = 1, y = 0 },
    config = {},
    unlocked = false,
    -- unlocked by owning Sine, Cosine and Tangent at the same time (see jokers.lua)
    check_for_unlock = function(self, args)
        return JFS2 ~= nil and JFS2.owns_all_trig ~= nil and JFS2.owns_all_trig()
    end,
    loc_txt = {
        name = "Mathy Deck",
        unlock = {
            "Own {C:attention}Sine{}, {C:attention}Cosine{} and",
            "{C:attention}Tangent{} at the same time",
        },
        text = {
            "Define your own {C:attention}scoring operation{}",
            "at the start of the run, and for {C:money}$30{}",
            "by clicking the {C:attention}score formula{}",
            "{C:attention}Operation Limit{} starts at {C:attention}3{}",
            "and goes up by {C:attention}1{} every 2 antes beaten",
            "Only {C:attention}+ - * /{}, roots and basic trig start",
            "unlocked. Buy stronger functions in the editor",
            "Numbers are limited to {C:attention}1 digit{}, buy more",
        },
    },
    apply = function(self, back)
        MATHY.init_run()
    end,
})