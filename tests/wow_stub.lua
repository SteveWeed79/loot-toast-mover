-- Minimal emulation of the World of Warcraft API, enough to execute LootToastMover
-- outside the game.
--
-- This is deliberately small: it models only what the addon actually touches. It is also
-- STRICT. Calling a widget method it does not know about raises, rather than quietly doing
-- nothing, because a stub that accepts anything cannot tell a real method from a typo --
-- and a misspelled widget call is exactly the kind of bug that only shows up on login.
--
-- Adding a method is meant to be a deliberate act: model it below if the behaviour matters
-- to a test, or list it in UNMODELLED_BUT_REAL if it does not.

local M = {}

local noop = function() end

-- reset() replaces the global print so the addon's chat output can be asserted on.
-- Test code must write to stdout through this instead.
M.stdout = print

----------------------------------------------------------------------- Frames ----------
local Frame = {}

-- Genuine widget methods the addon calls whose behaviour no test depends on. They do
-- nothing here, but they have to be named so that anything NOT on this list is an error.
-- Keep it to methods the addon actually uses; padding it out rebuilds the blind spot.
local UNMODELLED_BUT_REAL = {
    -- Frame setup
    SetClampedToScreen = true,
    SetMovable = true,
    EnableMouse = true,
    RegisterForDrag = true,
    SetFrameStrata = true,
    -- Button
    RegisterForClicks = true,
    SetHighlightTexture = true,
    -- Backdrop
    SetBackdrop = true,
    SetBackdropColor = true,
    SetBackdropBorderColor = true,
    -- FontString
    SetJustifyH = true,
    SetJustifyV = true,
    -- Texture
    SetTexture = true,
}

Frame.__index = function(t, k)
    local v = rawget(Frame, k)
    if v ~= nil then return v end
    -- Underscore keys are this stub's own bookkeeping and must read as nil when unset.
    if type(k) == "string" and k:sub(1, 1) == "_" then return nil end
    if UNMODELLED_BUT_REAL[k] then return noop end
    error(("wow_stub: %s:%s() is not a modelled widget method.\n"
        .. "  If it is real, model it in tests/wow_stub.lua or add it to "
        .. "UNMODELLED_BUT_REAL.\n"
        .. "  If it is a typo or a method Blizzard removed, fix the addon."):format(
        tostring(rawget(t, "_name") or "frame"), tostring(k)), 2)
end

-- The nine anchor points. The client raises on anything else, and on an offset that is not
-- a number, which is what a damaged saved position turns into if nothing checks it first.
local ANCHOR_POINTS = {
    TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
    BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}

-- A frame can carry several points at once, one per anchor point: setting a point it
-- already has replaces that one, and setting a different one adds to them. Blizzard's alert
-- queue relies on exactly that, re-setting BOTTOM on every pass without clearing first.
function Frame:SetPoint(p, rel, rp, x, y)
    -- Both SetPoint("CENTER") and SetPoint("CENTER", rel, "CENTER", x, y) are legal.
    -- So is SetPoint("TOP", 0, -10): a point and offsets, relative to the parent.
    if type(rel) == "number" then
        p, rel, rp, x, y = p, nil, nil, rel, rp
    elseif type(rel) == "string" then
        p, rel, rp, x, y = p, nil, rel, rp, x
    end
    rp = rp or p
    if not (ANCHOR_POINTS[p] and ANCHOR_POINTS[rp]) then
        error(("bad argument to 'SetPoint': %s / %s is not an anchor point"):format(
            tostring(p), tostring(rp)), 2)
    end
    if (x ~= nil and (type(x) ~= "number" or x ~= x)) or (y ~= nil and (type(y) ~= "number" or y ~= y)) then
        error("bad argument to 'SetPoint': offsets must be numbers", 2)
    end
    local point = { p, rel, rp, x or 0, y or 0 }
    self._points = self._points or {}
    for i, existing in ipairs(self._points) do
        if existing[1] == p then
            self._points[i] = point
            return
        end
    end
    table.insert(self._points, point)
end
function Frame:GetNumPoints() return self._points and #self._points or 0 end
function Frame:GetPoint(index)
    local pt = self._points and self._points[index or 1]
    if not pt then return nil end
    return pt[1], pt[2], pt[3], pt[4], pt[5]
end
function Frame:ClearAllPoints() self._points = nil end
function Frame:SetSize(w, h) self._w, self._h = w, h end
function Frame:SetWidth(w) self._w = w end
function Frame:GetSize() return self._w or 0, self._h or 0 end
function Frame:GetWidth() return self._w or 0 end
function Frame:GetHeight() return self._h or 0 end
function Frame:IsShown() return self._shown and true or false end
function Frame:Show() self._shown = true end
-- Hiding a shown frame runs its OnHide script, as the client does.
function Frame:Hide()
    local wasShown = self._shown
    self._shown = false
    local onHide = self._scripts and self._scripts.OnHide
    if wasShown and onHide then onHide(self) end
end
function Frame:SetShown(s)
    if s then self:Show() else self:Hide() end
end
function Frame:SetScript(k, fn) self._scripts = self._scripts or {}; self._scripts[k] = fn end
function Frame:GetScript(k) return self._scripts and self._scripts[k] end
function Frame:RegisterEvent(e) self._events = self._events or {}; self._events[e] = true end
function Frame:UnregisterEvent(e) if self._events then self._events[e] = nil end end
function Frame:IsEventRegistered(e) return (self._events and self._events[e]) and true or false end
-- Moving a frame by hand marks it "user placed", and the client then saves its position in
-- the character's layout-local.txt and restores it at login, unless told not to.
function Frame:StartMoving() self._moving = true; self._userPlaced = true end
function Frame:StopMovingOrSizing() self._moving = false end
function Frame:SetUserPlaced(v) self._userPlaced = v and true or false end
function Frame:IsUserPlaced() return self._userPlaced and true or false end
function Frame:SetDontSavePosition(v) self._dontSavePosition = v and true or false end
function Frame:SetChecked(v) self._checked = v and true or false end
function Frame:GetChecked() return self._checked and true or false end
function Frame:GetFrameLevel() return self._level or 0 end
function Frame:SetFrameLevel(l) self._level = l end
function Frame:GetEffectiveScale() return self._scale or 1 end
--- Centre of the frame in UI coordinates. Unplaced frames return nil, as in the real API.
function Frame:GetCenter() return self._cx, self._cy end
-- Text is kept, so tests can read back what a player would see in each language.
function Frame:SetText(text) self._text = text end
function Frame:GetText() return self._text end
--- Width of the text in pixels. A real client measures the font; this charges a flat 7
--- pixels per character, which is enough to tell a long label from a short one. Characters
--- are counted rather than bytes, so Chinese or Korean is not charged three times over.
function Frame:GetTextWidth()
    local _, characters = (self._text or ""):gsub("[^\128-\191]", "")
    return characters * 7
end
-- Font strings and textures belong to the frame that created them, so tests can walk a frame
-- for everything it shows.
function Frame:CreateFontString()
    local region = setmetatable({}, Frame)
    self._regions = self._regions or {}
    table.insert(self._regions, region)
    return region
end
-- Assigned rather than declared with `:` so the unused self argument stays implicit.
Frame.CreateTexture = function() return setmetatable({}, Frame) end

--- Every piece of text a frame shows, its own and its font strings' and child frames', in
--- the order it was created.
function M.texts(frame, out)
    out = out or {}
    if frame._text then table.insert(out, frame._text) end
    for _, region in ipairs(frame._regions or {}) do M.texts(region, out) end
    for _, child in ipairs(frame._children or {}) do M.texts(child, out) end
    return out
end

--- A frame's child frames of one kind ("Button", "CheckButton", …), in creation order.
function M.children(frame, kind)
    local found = {}
    for _, child in ipairs(frame._children or {}) do
        if child._kind == kind then table.insert(found, child) end
    end
    return found
end

--- Reset every global this stub owns, so each test starts from a clean client.
function M.reset()
    local frames = {}

    _G.CreateFrame = function(kind, name, parent)
        local f = setmetatable({ _name = name, _kind = kind }, Frame)
        if name then _G[name] = f end
        if type(parent) == "table" then
            parent._children = parent._children or {}
            table.insert(parent._children, f)
        end
        table.insert(frames, f)
        return f
    end

    -- The client's text language. Set M.locale before loading the addon to play it in
    -- another language.
    M.locale = "enUS"
    _G.GetLocale = function() return M.locale end

    --- Dispatch an event to every frame registered for it.
    _G.FireEvent = function(event, ...)
        for _, f in ipairs(frames) do
            if f._events and f._events[event] and f._scripts and f._scripts.OnEvent then
                f._scripts.OnEvent(f, event, ...)
            end
        end
    end

    _G.UIParent   = setmetatable({ _name = "UIParent", _scale = 1 }, Frame)
    _G.AlertFrame = setmetatable({ _name = "AlertFrame" }, Frame)

    -- A default-sized round minimap sitting in the top right of a 1920x1080 UI, which is
    -- all the minimap button needs to work out where on the ring to place itself.
    _G.Minimap = setmetatable({ _name = "Minimap", _w = 140, _h = 140,
                                _cx = 1800, _cy = 940, _level = 0 }, Frame)

    -- Cursor position in screen (pre-scale) coordinates, as GetCursorPosition reports it.
    _G.CURSOR_X, _G.CURSOR_Y = 0, 0
    _G.GetCursorPosition = function() return _G.CURSOR_X, _G.CURSOR_Y end
    --- Put the cursor at a position in `frame`'s coordinates (UIParent's if not given),
    --- converting for that frame's effective scale.
    _G.MoveCursorTo = function(x, y, frame)
        local scale = (frame or UIParent):GetEffectiveScale()
        _G.CURSOR_X, _G.CURSOR_Y = x * scale, y * scale
    end

    -- The 10.0+ options system. Categories are captured so tests can assert that the addon
    -- panel is really registered and that opening it targets that category.
    --
    -- Two details here are modelled from the live client rather than simplified, because
    -- skipping them is what let a crash ship: the game assigns each category a NUMERIC id,
    -- and OpenToCategory forwards that id to C_SettingsUtil.OpenSettingsPanel, which is a C
    -- function that rejects anything but an integer. The widely copied `category.ID = name`
    -- idiom therefore breaks every attempt to open the panel.
    local nextCategoryID = 100
    _G.Settings = {
        categories = {},
        opened = {},
        RegisterCanvasLayoutCategory = function(frame, name)
            local category = { name = name, frame = frame, ID = nextCategoryID }
            nextCategoryID = nextCategoryID + 1
            category.GetID = function(self) return self.ID end
            return category
        end,
        RegisterAddOnCategory = function(category)
            table.insert(_G.Settings.categories, category)
        end,
        OpenToCategory = function(id)
            if type(id) ~= "number" then
                error(("bad argument #1 to 'OpenSettingsPanel' (outside of expected range "
                    .. "-2147483648 to 2147483647) - got %s (%s)")
                    :format(tostring(id), type(id)), 2)
            end
            table.insert(_G.Settings.opened, id)
        end,
    }
    -- Blizzard's alert layout, ported from AlertFrames.lua (the same in retail and the
    -- Classic games): UpdateAnchors walks the subsystems, each anchors its frames to the
    -- one before, and the last frame is what the next subsystem anchors to. The queue sets
    -- BOTTOM-to-TOP, 10 apart, WITHOUT clearing the frame's other points; a frame that
    -- places itself clears first and takes its points from the container's justification.
    -- A frame the system only passes through is returned untouched.
    _G.AlertFrame.alertFrameSubSystems = {}
    function _G.AlertFrame:UpdateAnchors()
        self._updateAnchorsCalls = (self._updateAnchorsCalls or 0) + 1
        local relativeFrame = self
        for _, system in ipairs(self.alertFrameSubSystems) do
            relativeFrame = system:AdjustAnchors(relativeFrame)
        end
    end
    function _G.AlertFrame:GetPointsForJustification(relativeFrame)
        if relativeFrame == self then return "BOTTOM", "BOTTOM" end
        return "BOTTOM", "TOP"
    end

    _G.AlertFrameAutoAnchoredMixin = {}
    function _G.AlertFrameAutoAnchoredMixin:AdjustAnchors(relativeAlert)
        local frame = self.anchorFrame
        if frame:IsShown() then
            local point, relativePoint = _G.AlertFrame:GetPointsForJustification(relativeAlert)
            frame:ClearAllPoints()
            frame:SetPoint(point, relativeAlert, relativePoint, 0, 0)
            return frame
        end
        return relativeAlert
    end
    _G.AlertFrameExternallyAnchoredMixin = {}
    function _G.AlertFrameExternallyAnchoredMixin:AdjustAnchors(relativeAlert)
        if self.anchorFrame:IsShown() then return self.anchorFrame end
        return relativeAlert
    end

    --- A queued alert subsystem, like the one loot toasts go through. `frames` are its
    --- active alerts, oldest first.
    _G.AddAlertQueue = function()
        local system = { frames = {} }
        system.alertFramePool = {
            EnumerateActive = function()
                local i = 0
                return function()
                    i = i + 1
                    return system.frames[i]
                end
            end,
        }
        function system:AdjustAnchors(relativeAlert)
            for frame in self.alertFramePool:EnumerateActive() do
                frame:SetPoint("BOTTOM", relativeAlert, "TOP", 0, 10)
                relativeAlert = frame
            end
            return relativeAlert
        end
        --- Show one more alert, the way AddAlertFrame does: lay out, then show.
        function system:Add(name)
            local frame = setmetatable({ _name = name, _shown = true }, Frame)
            table.insert(self.frames, frame)
            _G.AlertFrame:UpdateAnchors()
            return frame
        end
        --- An alert finished: the pool hides it and clears its anchors, then re-lays out.
        function system:Release(frame)
            for i, active in ipairs(self.frames) do
                if active == frame then table.remove(self.frames, i) break end
            end
            frame:Hide()
            frame:ClearAllPoints()
            _G.AlertFrame:UpdateAnchors()
        end
        table.insert(_G.AlertFrame.alertFrameSubSystems, system)
        return system
    end
    --- A single frame in the chain: "auto" places itself, "external" is placed elsewhere.
    _G.AddAlertAnchorFrame = function(kind, name)
        local frame = setmetatable({ _name = name, _shown = true }, Frame)
        local mixin = kind == "auto" and _G.AlertFrameAutoAnchoredMixin
            or _G.AlertFrameExternallyAnchoredMixin
        local system = { anchorFrame = frame, AdjustAnchors = mixin.AdjustAnchors }
        table.insert(_G.AlertFrame.alertFrameSubSystems, system)
        return frame
    end

    -- Escape hides every shown frame named in this list (CloseSpecialWindows).
    _G.UISpecialFrames = {}
    _G.PressEscape = function()
        for _, name in pairs(_G.UISpecialFrames) do
            local frame = _G[name]
            if frame and frame:IsShown() then frame:Hide() end
        end
    end

    -- EventRegistry, as far as Edit Mode's two events: callbacks registered with an owner
    -- are called with it first, as CallbackRegistryMixin does.
    local callbacks = {}
    _G.EventRegistry = {
        RegisterCallback = function(_, event, fn, owner)
            callbacks[event] = callbacks[event] or {}
            table.insert(callbacks[event], { fn = fn, owner = owner })
        end,
        TriggerEvent = function(_, event, ...)
            for _, callback in ipairs(callbacks[event] or {}) do
                callback.fn(callback.owner, ...)
            end
        end,
    }

    -- The client's error handler, which BugSack and the like replace. Errors the addon
    -- catches are handed here, so a test can see them.
    _G.ERRORS = {}
    _G.geterrorhandler = function()
        return function(err) table.insert(_G.ERRORS, tostring(err)) end
    end

    -- Only retail and Forever have an Addon Compartment. Absent unless a test adds one.
    _G.AddonCompartmentFrame = nil

    -- GameTooltip, as much of it as the Addon Compartment tooltip uses. Lines are captured
    -- so tests can assert on what the tooltip actually says.
    -- owner and lines are seeded so that reading them before SetOwner finds a real value
    -- rather than falling through to the strict __index.
    _G.GameTooltip = setmetatable({ _name = "GameTooltip", owner = false, lines = {} }, Frame)
    function _G.GameTooltip:SetOwner(owner) self.owner = owner; self.lines = {} end
    function _G.GameTooltip:AddLine(text) table.insert(self.lines, text) end
    function _G.GameTooltip:Show() self._shown = true end
    function _G.GameTooltip:Hide() self._shown = false end

    _G.hooksecurefunc = function(tbl, name, post)
        if type(tbl) == "string" then tbl, name, post = _G, tbl, name end
        local orig = tbl[name]
        tbl[name] = function(...)
            local r = { orig(...) }
            post(...)
            return unpack(r)
        end
    end

    -- Midnight-era client: the AddOn query functions live in C_AddOns and the old bare
    -- globals are gone. Leaving IsAddOnLoaded undefined is deliberate.
    _G.loadedAddOns = {}
    _G.C_AddOns = { IsAddOnLoaded = function(n) return _G.loadedAddOns[n] or false end }
    _G.IsAddOnLoaded = nil

    _G.C_Timer = { _tickers = {} }
    _G.C_Timer.NewTicker = function(_, fn, iters)
        local t = { fn = fn, iters = iters, fired = 0, cancelled = false }
        t.Cancel = function(self) self.cancelled = true end
        table.insert(_G.C_Timer._tickers, t)
        return t
    end
    _G.TickAll = function(n)
        for _ = 1, (n or 1) do
            for _, t in ipairs(_G.C_Timer._tickers) do
                if not t.cancelled and (not t.iters or t.fired < t.iters) then
                    t.fired = t.fired + 1
                    t.fn()
                end
            end
        end
    end
    --- Tickers still firing with no iteration cap, i.e. leaked for the whole session.
    _G.UnboundedTickers = function()
        local n = 0
        for _, t in ipairs(_G.C_Timer._tickers) do
            if not t.cancelled and not t.iters then n = n + 1 end
        end
        return n
    end

    -- Blizzard's loot alert system. AddAlert calls are captured so tests can assert that a
    -- sample toast was fired and with what.
    _G.LootAlertSystem = {
        alerts = {},
        AddAlert = function(self, link, quantity)
            table.insert(self.alerts, { link = link, quantity = quantity })
            return true
        end,
    }

    -- ItemMixin. Item data is deliberately NOT available synchronously, mirroring an uncached
    -- item on a real client: the callback only runs once FlushItemLoads() is called.
    _G.PENDING_ITEM_LOADS = {}
    _G.Item = {
        CreateFromItemID = function(_, itemID)
            return {
                itemID = itemID,
                ContinueOnItemLoad = function(_, callback)
                    table.insert(_G.PENDING_ITEM_LOADS, callback)
                end,
                GetItemLink = function(self)
                    return ("|cffffffff|Hitem:%d::::::::80:::::|h[Sample Item]|h|r"):format(self.itemID)
                end,
            }
        end,
    }
    _G.FlushItemLoads = function()
        local queued = _G.PENDING_ITEM_LOADS
        _G.PENDING_ITEM_LOADS = {}
        for _, callback in ipairs(queued) do callback() end
        return #queued
    end

    _G.IsLoggedIn = function() return true end
    _G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    _G.SlashCmdList = {}
    _G.SLASH_LOOTTOASTPOS1, _G.SLASH_LOOTTOASTPOS2 = nil, nil
    _G.LootToastMoverDB = nil
    _G.LootToastMoverAnchor = nil
    _G.LootToastMoverMinimapButton = nil
    _G.LootToastMoverOptionsPanel = nil
    _G.LootToastMover_OnCompartmentClick = nil
    _G.LootToastMover_OnCompartmentEnter = nil
    _G.LootToastMover_OnCompartmentLeave = nil

    -- No library stack by default: the addon bundles none and has to load without one.
    _G.LibStub = nil

    -- WoW also exposes the Lua string/table/math libraries as bare globals.
    _G.strmatch, _G.strfind, _G.strsub = string.match, string.find, string.sub
    _G.strupper, _G.strlower, _G.strrep = string.upper, string.lower, string.rep
    _G.strbyte, _G.strchar, _G.format = string.byte, string.char, string.format
    _G.gsub, _G.gmatch = string.gsub, string.gmatch
    _G.tinsert, _G.tremove, _G.sort = table.insert, table.remove, table.sort
    _G.max, _G.min, _G.abs = math.max, math.min, math.abs
    _G.floor, _G.ceil, _G.sqrt = math.floor, math.ceil, math.sqrt
    _G.strtrim = function(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
    _G.strjoin = function(sep, ...) return table.concat({ ... }, sep) end

    --- Install the slice of LibStub and LibDataBroker-1.1 that the addon looks up, standing
    --- in for the copy a broker display (Titan Panel, Bazooka, ChocolateBar, …) embeds.
    --- Not installed by default: no broker bar means no LibStub, which is the common case.
    _G.InstallBrokerLibs = function()
        local objects = {}
        local ldb = {
            objects = objects,
            NewDataObject = function(_, name, dataobj)
                objects[name] = dataobj
                return dataobj
            end,
        }
        _G.LibStub = {
            GetLibrary = function(_, major)
                if major == "LibDataBroker-1.1" then return ldb end
                return nil
            end,
        }
        return ldb
    end

    -- Capture chat output so tests can assert on it.
    _G.CHAT = {}
    _G.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
        table.insert(_G.CHAT, table.concat(parts, " "))
    end
end

return M
