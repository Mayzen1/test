--[[
    GMod Custom Admin Menu
    File: lua/autorun/admin_menu.lua
    Description: A full-featured, modern admin menu with violet theme.
    Supports: Player Mgmt, Server Mgmt, Economy, Logging, Fun/Utility
    Communication: Uses net messages for client<->server actions.
--]]

-- ============================================================
-- NET MESSAGE REGISTRATION (Shared)
-- ============================================================
if SERVER then
    util.AddNetworkString("AdminMenu_PlayerAction")
    util.AddNetworkString("AdminMenu_ServerAction")
    util.AddNetworkString("AdminMenu_GetPlayerList")
    util.AddNetworkString("AdminMenu_PlayerListData")
    util.AddNetworkString("AdminMenu_GetServerLogs")
    util.AddNetworkString("AdminMenu_ServerLogsData")
    util.AddNetworkString("AdminMenu_Broadcast")
    util.AddNetworkString("AdminMenu_PrivateMessage")
    util.AddNetworkString("AdminMenu_EconomyAction")
    util.AddNetworkString("AdminMenu_FunAction")
end

-- ============================================================
-- SERVER-SIDE LOGIC
-- ============================================================
if SERVER then

    -- Simple server log table (in-memory)
    AdminMenuLogs = AdminMenuLogs or {}
    local function AddLog(admin, action, target)
        table.insert(AdminMenuLogs, {
            time   = os.date("%Y-%m-%d %H:%M:%S"),
            admin  = admin,
            action = action,
            target = target or "N/A",
        })
        if #AdminMenuLogs > 500 then table.remove(AdminMenuLogs, 1) end
    end

    -- Helper: find player by SteamID or partial name
    local function FindPlayer(identifier)
        for _, ply in ipairs(player.GetAll()) do
            if ply:SteamID() == identifier or string.find(ply:Nick():lower(), identifier:lower(), 1, true) then
                return ply
            end
        end
        return nil
    end

    -- Guard: only admins may send these net messages
    local function AdminCheck(ply)
        if not IsValid(ply) then return false end
        if not ply:IsAdmin() then
            ply:ChatPrint("[AdminMenu] Access denied.")
            return false
        end
        return true
    end

    -- --------------------------------------------------------
    -- PLAYER ACTIONS
    -- --------------------------------------------------------
    net.Receive("AdminMenu_PlayerAction", function(len, ply)
        if not AdminCheck(ply) then return end

        local action  = net.ReadString()
        local steamid = net.ReadString()
        local extra1  = net.ReadString()  -- reason / value 1
        local extra2  = net.ReadString()  -- value 2

        local target = FindPlayer(steamid)

        if action == "kick" then
            if IsValid(target) then
                target:Kick(extra1 ~= "" and extra1 or "Kicked by admin")
                AddLog(ply:Nick(), "Kick", steamid)
            end

        elseif action == "ban" then
            -- extra1 = duration in minutes (0 = permanent), extra2 = reason
            local dur = tonumber(extra1) or 0
            local reason = extra2 ~= "" and extra2 or "Banned by admin"
            if IsValid(target) then
                game.ConsoleCommand("banid " .. dur .. " " .. target:SteamID() .. "\n")
                target:Kick(reason)
            else
                -- ban offline by steamid
                game.ConsoleCommand("banid " .. dur .. " " .. steamid .. "\n")
            end
            AddLog(ply:Nick(), "Ban (" .. dur .. "min)", steamid)

        elseif action == "slay" then
            if IsValid(target) then
                target:Kill()
                AddLog(ply:Nick(), "Slay", target:Nick())
            end

        elseif action == "freeze" then
            if IsValid(target) then
                target:Freeze(true)
                AddLog(ply:Nick(), "Freeze", target:Nick())
            end

        elseif action == "unfreeze" then
            if IsValid(target) then
                target:Freeze(false)
                AddLog(ply:Nick(), "Unfreeze", target:Nick())
            end

        elseif action == "teleport_to_admin" then
            if IsValid(target) then
                target:SetPos(ply:GetPos())
                AddLog(ply:Nick(), "Teleport→Admin", target:Nick())
            end

        elseif action == "teleport_to_target" then
            if IsValid(target) then
                ply:SetPos(target:GetPos())
                AddLog(ply:Nick(), "Teleport→Target", target:Nick())
            end

        elseif action == "sethealth" then
            if IsValid(target) then
                local hp = math.Clamp(tonumber(extra1) or 100, 1, 2000)
                target:SetHealth(hp)
                AddLog(ply:Nick(), "SetHealth=" .. hp, target:Nick())
            end

        elseif action == "setarmor" then
            if IsValid(target) then
                local armor = math.Clamp(tonumber(extra1) or 100, 0, 2000)
                target:SetArmor(armor)
                AddLog(ply:Nick(), "SetArmor=" .. armor, target:Nick())
            end

        elseif action == "giveweapon" then
            if IsValid(target) then
                local wep = extra1
                if wep and wep ~= "" then
                    target:Give(wep)
                    AddLog(ply:Nick(), "GiveWeapon=" .. wep, target:Nick())
                end
            end

        elseif action == "giveammo" then
            -- extra1 = ammo type, extra2 = amount
            if IsValid(target) then
                local amt = tonumber(extra2) or 50
                target:GiveAmmo(amt, extra1)
                AddLog(ply:Nick(), "GiveAmmo " .. extra1 .. "x" .. amt, target:Nick())
            end

        elseif action == "stripweapons" then
            if IsValid(target) then
                target:StripWeapons()
                AddLog(ply:Nick(), "StripWeapons", target:Nick())
            end

        elseif action == "god" then
            if IsValid(target) then
                target:GodEnable()
                AddLog(ply:Nick(), "GodMode ON", target:Nick())
            end

        elseif action == "ungod" then
            if IsValid(target) then
                target:GodDisable()
                AddLog(ply:Nick(), "GodMode OFF", target:Nick())
            end

        elseif action == "noclip" then
            if IsValid(target) then
                target:SetMoveType(MOVETYPE_NOCLIP)
                AddLog(ply:Nick(), "Noclip ON", target:Nick())
            end

        elseif action == "unnoclip" then
            if IsValid(target) then
                target:SetMoveType(MOVETYPE_WALK)
                AddLog(ply:Nick(), "Noclip OFF", target:Nick())
            end

        elseif action == "ignite" then
            if IsValid(target) then
                target:Ignite(tonumber(extra1) or 10, 0)
                AddLog(ply:Nick(), "Ignite", target:Nick())
            end

        elseif action == "extinguish" then
            if IsValid(target) then
                target:Extinguish()
                AddLog(ply:Nick(), "Extinguish", target:Nick())
            end

        elseif action == "slap" then
            if IsValid(target) then
                local dmg = tonumber(extra1) or 10
                target:TakeDamage(dmg)
                local vel = Vector(math.random(-300,300), math.random(-300,300), 400)
                target:SetVelocity(vel)
                AddLog(ply:Nick(), "Slap dmg=" .. dmg, target:Nick())
            end

        end
    end)

    -- --------------------------------------------------------
    -- SERVER ACTIONS
    -- --------------------------------------------------------
    net.Receive("AdminMenu_ServerAction", function(len, ply)
        if not AdminCheck(ply) then return end

        local action = net.ReadString()
        local extra1 = net.ReadString()
        local extra2 = net.ReadString()

        if action == "changemap" then
            if extra1 ~= "" then
                AddLog(ply:Nick(), "ChangeMap=" .. extra1, "")
                timer.Simple(1, function()
                    game.ConsoleCommand("changelevel " .. extra1 .. "\n")
                end)
            end

        elseif action == "restartround" then
            AddLog(ply:Nick(), "RestartRound", "")
            game.ConsoleCommand("mp_restartgame 1\n")

        elseif action == "restartserver" then
            AddLog(ply:Nick(), "RestartServer", "")
            timer.Simple(2, function()
                game.ConsoleCommand("_restart\n")
            end)

        elseif action == "settime" then
            -- extra1 = time value string e.g. "morning","noon","night" or numeric sky fraction
            local presets = { morning = 0.3, noon = 0.5, evening = 0.7, night = 0.9 }
            local frac = presets[extra1] or tonumber(extra1) or 0.5
            game.ConsoleCommand("sv_skyname sky_day01_01\n")
            -- Use sky time if Sky/ENVmap entities exist
            local env = ents.FindByClass("env_sun")
            for _, e in ipairs(env) do e:SetKeyValue("pitch", tostring(frac * 180)) end
            AddLog(ply:Nick(), "SetTime=" .. extra1, "")

        elseif action == "cleanprops" then
            for _, ent in ipairs(ents.FindByClass("prop_physics")) do
                if IsValid(ent) and not IsValid(ent:GetOwner()) then ent:Remove() end
            end
            AddLog(ply:Nick(), "CleanProps", "")

        elseif action == "cleanents" then
            for _, ent in ipairs(ents.GetAll()) do
                local cls = ent:GetClass()
                if IsValid(ent) and not ent:IsPlayer() and not ent:IsWorld() and
                   cls ~= "player_manager" and cls ~= "predicted_viewmodel" then
                    ent:Remove()
                end
            end
            AddLog(ply:Nick(), "CleanAllEnts", "")

        elseif action == "spawnent" then
            if extra1 ~= "" then
                local ent = ents.Create(extra1)
                if IsValid(ent) then
                    ent:SetPos(ply:GetEyeTrace().HitPos)
                    ent:Spawn()
                    AddLog(ply:Nick(), "SpawnEnt=" .. extra1, "")
                end
            end

        elseif action == "spawnnpc" then
            if extra1 ~= "" then
                local npc = ents.Create(extra1)
                if IsValid(npc) then
                    npc:SetPos(ply:GetEyeTrace().HitPos)
                    npc:Spawn()
                    AddLog(ply:Nick(), "SpawnNPC=" .. extra1, "")
                end
            end

        elseif action == "spawnprop" then
            if extra1 ~= "" then
                local prop = ents.Create("prop_physics")
                if IsValid(prop) then
                    prop:SetModel(extra1)
                    prop:SetPos(ply:GetEyeTrace().HitPos)
                    prop:Spawn()
                    AddLog(ply:Nick(), "SpawnProp=" .. extra1, "")
                end
            end

        end
    end)

    -- --------------------------------------------------------
    -- ECONOMY ACTIONS (DarkRP-like)
    -- --------------------------------------------------------
    net.Receive("AdminMenu_EconomyAction", function(len, ply)
        if not AdminCheck(ply) then return end

        local action  = net.ReadString()
        local steamid = net.ReadString()
        local extra1  = net.ReadString()

        local target = FindPlayer(steamid)

        if action == "givemoney" then
            if IsValid(target) then
                local amount = tonumber(extra1) or 0
                -- DarkRP compatibility
                if target.addMoney then
                    target:addMoney(amount)
                    AddLog(ply:Nick(), "GiveMoney=" .. amount, target:Nick())
                else
                    ply:ChatPrint("[AdminMenu] DarkRP money system not found.")
                end
            end

        elseif action == "setjob" then
            if IsValid(target) then
                -- DarkRP: set job by name
                if RPExtraTeams then
                    for _, team in ipairs(RPExtraTeams) do
                        if team.name:lower() == extra1:lower() then
                            target:updateJob(team.name)
                            target:SetTeam(team.index)
                            AddLog(ply:Nick(), "SetJob=" .. extra1, target:Nick())
                            break
                        end
                    end
                else
                    -- Fallback: set GMod team
                    local teamId = tonumber(extra1)
                    if teamId then
                        target:SetTeam(teamId)
                        AddLog(ply:Nick(), "SetTeam=" .. teamId, target:Nick())
                    end
                end
            end

        end
    end)

    -- --------------------------------------------------------
    -- LOGGING / INFO ACTIONS
    -- --------------------------------------------------------
    net.Receive("AdminMenu_GetPlayerList", function(len, ply)
        if not AdminCheck(ply) then return end

        local data = {}
        for _, p in ipairs(player.GetAll()) do
            table.insert(data, {
                name    = p:Nick(),
                steamid = p:SteamID(),
                ping    = p:Ping(),
                team    = team.GetName(p:Team()),
                health  = p:Health(),
                armor   = p:Armor(),
                isadmin = p:IsAdmin(),
            })
        end

        net.Start("AdminMenu_PlayerListData")
        net.WriteTable(data)
        net.Send(ply)
    end)

    net.Receive("AdminMenu_GetServerLogs", function(len, ply)
        if not AdminCheck(ply) then return end

        net.Start("AdminMenu_ServerLogsData")
        net.WriteTable(AdminMenuLogs)
        net.Send(ply)
    end)

    net.Receive("AdminMenu_Broadcast", function(len, ply)
        if not AdminCheck(ply) then return end

        local msg = net.ReadString()
        if msg ~= "" then
            for _, p in ipairs(player.GetAll()) do
                p:ChatPrint("[ADMIN BROADCAST] " .. msg)
            end
            AddLog(ply:Nick(), "Broadcast: " .. msg, "Everyone")
        end
    end)

    net.Receive("AdminMenu_PrivateMessage", function(len, ply)
        if not AdminCheck(ply) then return end

        local steamid = net.ReadString()
        local msg     = net.ReadString()
        local target  = FindPlayer(steamid)
        if IsValid(target) and msg ~= "" then
            target:ChatPrint("[ADMIN→YOU] " .. msg)
            ply:ChatPrint("[YOU→" .. target:Nick() .. "] " .. msg)
            AddLog(ply:Nick(), "PM to " .. target:Nick() .. ": " .. msg, target:Nick())
        end
    end)

    -- --------------------------------------------------------
    -- FUN / UTILITY ACTIONS
    -- --------------------------------------------------------
    net.Receive("AdminMenu_FunAction", function(len, ply)
        if not AdminCheck(ply) then return end

        local action  = net.ReadString()
        local steamid = net.ReadString()
        local extra1  = net.ReadString()

        local target = FindPlayer(steamid)

        if action == "ragdoll" then
            if IsValid(target) then
                local rag = ents.Create("prop_ragdoll")
                if IsValid(rag) then
                    rag:SetModel(target:GetModel())
                    rag:SetPos(target:GetPos())
                    rag:SetAngles(target:GetAngles())
                    rag:Spawn()
                    target:Kill()
                    AddLog(ply:Nick(), "Ragdoll", target:Nick())
                end
            end

        elseif action == "explode" then
            if IsValid(target) then
                local exp = ents.Create("env_explosion")
                if IsValid(exp) then
                    exp:SetPos(target:GetPos())
                    exp:SetKeyValue("iMagnitude", extra1 ~= "" and extra1 or "200")
                    exp:Spawn()
                    exp:Fire("Explode", "", 0)
                    AddLog(ply:Nick(), "Explode", target:Nick())
                end
            end

        elseif action == "setmodel" then
            if IsValid(target) and extra1 ~= "" then
                target:SetModel(extra1)
                AddLog(ply:Nick(), "SetModel=" .. extra1, target:Nick())
            end

        elseif action == "changename" then
            if IsValid(target) and extra1 ~= "" then
                -- In GMod there's no built-in rename; notify only
                target:ChatPrint("[AdminMenu] An admin renamed you to: " .. extra1)
                AddLog(ply:Nick(), "RenameTo=" .. extra1, target:Nick())
            end

        elseif action == "respawnall" then
            for _, p in ipairs(player.GetAll()) do
                if IsValid(p) then p:Spawn() end
            end
            AddLog(ply:Nick(), "RespawnAll", "Everyone")

        end
    end)

    -- --------------------------------------------------------
    -- CONSOLE COMMAND (server-side trigger to open menu for client)
    -- --------------------------------------------------------
    concommand.Add("admin_menu", function(ply, cmd, args)
        if not IsValid(ply) then return end
        if not ply:IsAdmin() then
            ply:ChatPrint("[AdminMenu] You do not have permission.")
            return
        end
        -- Signal client to open menu
        net.Start("AdminMenu_GetPlayerList")
        net.Send(ply)
    end)

end -- END SERVER

-- ============================================================
-- CLIENT-SIDE UI
-- ============================================================
if CLIENT then

    -- --------------------------------------------------------
    -- THEME CONSTANTS
    -- --------------------------------------------------------
    local THEME = {
        bg          = Color(20,  10,  40,  245),  -- deep dark violet bg
        sidebar     = Color(35,  15,  70,  255),  -- sidebar panel
        panel       = Color(28,  12,  55,  255),  -- content panel
        accent      = Color(156, 39,  176, 255),  -- #9C27B0 violet accent
        accentDark  = Color(74,  20,  140, 255),  -- #4A148C dark violet
        accentLight = Color(206, 147, 216, 255),  -- light violet hover
        text        = Color(255, 255, 255, 255),
        textDim     = Color(180, 160, 210, 255),
        textDark    = Color(120, 100, 160, 255),
        btnBg       = Color(74,  20,  140, 220),
        btnHover    = Color(123, 31,  162, 255),
        btnDanger   = Color(183, 28,  28,  220),
        btnDangerHv = Color(229, 57,  53,  255),
        btnGood     = Color(27,  94,  32,  220),
        btnGoodHv   = Color(56,  142, 60,  255),
        divider     = Color(100, 50,  180, 80),
        input       = Color(50,  25,  90,  200),
        inputBorder = Color(130, 60,  200, 160),
        rowEven     = Color(35,  15,  70,  200),
        rowOdd      = Color(45,  22,  88,  200),
        rowHover    = Color(100, 40,  160, 200),
        tabActive   = Color(156, 39,  176, 255),
        tabInactive = Color(50,  20,  95,  200),
        shadow      = Color(0,   0,   0,   120),
    }

    local FONT_TITLE  = "AdminMenu_Title"
    local FONT_HEADER = "AdminMenu_Header"
    local FONT_NORMAL = "AdminMenu_Normal"
    local FONT_SMALL  = "AdminMenu_Small"
    local FONT_MONO   = "AdminMenu_Mono"

    surface.CreateFont(FONT_TITLE,  { font="Roboto", size=24, weight=800 })
    surface.CreateFont(FONT_HEADER, { font="Roboto", size=16, weight=700 })
    surface.CreateFont(FONT_NORMAL, { font="Roboto", size=14, weight=400 })
    surface.CreateFont(FONT_SMALL,  { font="Roboto", size=12, weight=400 })
    surface.CreateFont(FONT_MONO,   { font="Courier New", size=12, weight=400 })

    -- --------------------------------------------------------
    -- HELPER UI FUNCTIONS
    -- --------------------------------------------------------

    -- Draw rounded rect helper for Paint hooks
    local function DrawRoundRect(x, y, w, h, r, col)
        draw.RoundedBox(r, x, y, w, h, col)
    end

    -- Create a styled DButton
    local function MakeButton(parent, text, x, y, w, h, bgCol, hoverCol, onClick)
        local btn = vgui.Create("DButton", parent)
        btn:SetPos(x, y)
        btn:SetSize(w, h)
        btn:SetText(text)
        btn:SetFont(FONT_NORMAL)
        btn:SetTextColor(THEME.text)
        local hovered = false
        btn.Paint = function(self, bw, bh)
            local col = hovered and hoverCol or bgCol
            DrawRoundRect(0, 0, bw, bh, 6, col)
        end
        btn.OnCursorEntered = function() hovered = true end
        btn.OnCursorExited  = function() hovered = false end
        btn.DoClick = onClick or function() end
        return btn
    end

    -- Create a styled DTextEntry
    local function MakeInput(parent, placeholder, x, y, w, h)
        local entry = vgui.Create("DTextEntry", parent)
        entry:SetPos(x, y)
        entry:SetSize(w, h)
        entry:SetPlaceholderText(placeholder)
        entry:SetFont(FONT_NORMAL)
        entry:SetTextColor(THEME.text)
        entry:SetPlaceholderColor(THEME.textDark)
        entry.Paint = function(self, ew, eh)
            DrawRoundRect(0, 0, ew, eh, 4, THEME.input)
            surface.SetDrawColor(THEME.inputBorder)
            surface.DrawOutlinedRect(0, 0, ew, eh, 1)
            self:DrawTextEntryText(THEME.text, THEME.accentLight, THEME.text)
        end
        return entry
    end

    -- Label helper
    local function MakeLabel(parent, text, x, y, col, font)
        local lbl = vgui.Create("DLabel", parent)
        lbl:SetPos(x, y)
        lbl:SetText(text)
        lbl:SetFont(font or FONT_NORMAL)
        lbl:SetTextColor(col or THEME.text)
        lbl:SizeToContents()
        return lbl
    end

    -- Section header label
    local function SectionHeader(parent, text, x, y, w)
        local lbl = vgui.Create("DLabel", parent)
        lbl:SetPos(x, y)
        lbl:SetSize(w, 22)
        lbl:SetText(text)
        lbl:SetFont(FONT_HEADER)
        lbl:SetTextColor(THEME.accentLight)
        return lbl
    end

    -- Horizontal divider panel
    local function Divider(parent, x, y, w)
        local pnl = vgui.Create("DPanel", parent)
        pnl:SetPos(x, y)
        pnl:SetSize(w, 1)
        pnl.Paint = function(self, pw, ph)
            surface.SetDrawColor(THEME.divider)
            surface.DrawRect(0, 0, pw, ph)
        end
        return pnl
    end

    -- Notification popup at bottom
    local adminMenuNotif     = nil
    local adminMenuNotifTime = 0
    local function Notify(msg, isError)
        adminMenuNotif     = { text = msg, isError = isError }
        adminMenuNotifTime = CurTime() + 4
    end

    hook.Add("HUDPaint", "AdminMenu_Notif", function()
        if not adminMenuNotif then return end
        if CurTime() > adminMenuNotifTime then
            adminMenuNotif = nil
            return
        end
        local alpha = math.Clamp((adminMenuNotifTime - CurTime()) * 255 / 1, 0, 255)
        local col   = adminMenuNotif.isError and Color(183,28,28,alpha) or Color(74,20,140,alpha)
        local tw, th = ScrW(), 40
        local tx     = (ScrW() - 400) / 2
        local ty     = ScrH() - 80
        DrawRoundRect(tx, ty, 400, th, 8, col)
        draw.SimpleText(adminMenuNotif.text, FONT_NORMAL, tx + 200, ty + 20, Color(255,255,255,alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end)

    -- --------------------------------------------------------
    -- CACHED DATA
    -- --------------------------------------------------------
    local playerListData = {}
    local serverLogsData = {}
    local selectedSteamID = ""
    local selectedName    = ""

    -- --------------------------------------------------------
    -- NET RECEIVE (client side)
    -- --------------------------------------------------------
    net.Receive("AdminMenu_PlayerListData", function()
        playerListData = net.ReadTable()
        -- If the admin menu is open and on player list tab, refresh
        if IsValid(AdminMenuFrame) and AdminMenuFrame._refreshPlayerList then
            AdminMenuFrame._refreshPlayerList()
        end
    end)

    net.Receive("AdminMenu_ServerLogsData", function()
        serverLogsData = net.ReadTable()
        if IsValid(AdminMenuFrame) and AdminMenuFrame._refreshLogs then
            AdminMenuFrame._refreshLogs()
        end
    end)

    -- --------------------------------------------------------
    -- MAIN MENU BUILDER
    -- --------------------------------------------------------
    local MENU_W = 980
    local MENU_H = 680

    local SIDEBAR_W = 180
    local CONTENT_X = SIDEBAR_W + 1
    local CONTENT_W = MENU_W - SIDEBAR_W - 1

    local TABS = {
        { id="players",  label="  Player Mgmt",  icon="◈" },
        { id="server",   label="  Server Mgmt",  icon="◈" },
        { id="economy",  label="  Economy",       icon="◈" },
        { id="logging",  label="  Logging/Info",  icon="◈" },
        { id="fun",      label="  Fun/Utility",   icon="◈" },
    }

    local function BuildMenu()
        -- Close existing
        if IsValid(AdminMenuFrame) then AdminMenuFrame:Close() end

        local frame = vgui.Create("DFrame")
        AdminMenuFrame = frame
        frame:SetSize(MENU_W, MENU_H)
        frame:Center()
        frame:SetTitle("")
        frame:SetDraggable(true)
        frame:SetDeleteOnClose(true)
        frame:MakePopup()

        -- Custom paint: dark violet bg with shadow
        frame.Paint = function(self, fw, fh)
            -- Shadow
            draw.RoundedBox(10, 4, 6, fw, fh, THEME.shadow)
            -- Main bg
            draw.RoundedBox(10, 0, 0, fw, fh, THEME.bg)
            -- Title bar gradient strip
            draw.RoundedBoxEx(10, 0, 0, fw, 48, THEME.accentDark, true, true, false, false)
            -- Title text
            draw.SimpleText("◈  GMod Admin Menu", FONT_TITLE, 20, 24, THEME.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            -- Version / info
            draw.SimpleText("v2.0  |  " .. os.date("%H:%M"), FONT_SMALL, fw - 16, 24, THEME.textDim, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
        end

        -- Close button (override default)
        frame:GetChildren()[1]:SetVisible(false) -- hide default close
        local closeBtn = MakeButton(frame, "✕", MENU_W - 40, 8, 30, 30,
            Color(120,30,30,200), Color(200,50,50,255),
            function() frame:Close() end)

        -- ====================================================
        -- SIDEBAR
        -- ====================================================
        local sidebar = vgui.Create("DPanel", frame)
        sidebar:SetPos(0, 48)
        sidebar:SetSize(SIDEBAR_W, MENU_H - 48)
        sidebar.Paint = function(self, pw, ph)
            -- Rounded bottom-left
            draw.RoundedBoxEx(10, 0, 0, pw, ph, THEME.sidebar, false, false, false, true)
        end

        -- Player count badge
        local badge = vgui.Create("DPanel", sidebar)
        badge:SetPos(10, 12)
        badge:SetSize(SIDEBAR_W - 20, 36)
        badge.Paint = function(self, bw, bh)
            DrawRoundRect(0, 0, bw, bh, 6, Color(156,39,176,50))
            draw.SimpleText("Players Online: " .. #player.GetAll(), FONT_SMALL, bw/2, bh/2, THEME.accentLight, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end

        -- Tab buttons
        local tabPanels = {}
        local activeTab = ""

        local function SwitchTab(tabId)
            if activeTab == tabId then return end
            activeTab = tabId
            for id, pnl in pairs(tabPanels) do
                pnl:SetVisible(id == tabId)
            end
        end

        local tabBtns = {}
        for i, tab in ipairs(TABS) do
            local yPos  = 62 + (i - 1) * 52
            local tbtn  = vgui.Create("DButton", sidebar)
            tbtn:SetPos(8, yPos)
            tbtn:SetSize(SIDEBAR_W - 16, 44)
            tbtn:SetText(tab.icon .. tab.label)
            tbtn:SetFont(FONT_NORMAL)
            tbtn:SetTextColor(THEME.textDim)
            local isHov = false
            tbtn.Paint = function(self, bw, bh)
                local isActive = (activeTab == tab.id)
                if isActive then
                    DrawRoundRect(0, 0, bw, bh, 6, THEME.tabActive)
                    -- left accent bar
                    surface.SetDrawColor(THEME.accentLight)
                    surface.DrawRect(0, 6, 4, bh - 12)
                elseif isHov then
                    DrawRoundRect(0, 0, bw, bh, 6, THEME.tabInactive)
                end
                local textCol = isActive and THEME.text or (isHov and THEME.textDim or THEME.textDark)
                self:SetTextColor(textCol)
            end
            tbtn.OnCursorEntered = function() isHov = true  end
            tbtn.OnCursorExited  = function() isHov = false end
            tbtn.DoClick = function()
                SwitchTab(tab.id)
                -- Refresh data when switching to certain tabs
                if tab.id == "players" or tab.id == "logging" then
                    net.Start("AdminMenu_GetPlayerList") net.SendToServer()
                end
                if tab.id == "logging" then
                    net.Start("AdminMenu_GetServerLogs") net.SendToServer()
                end
            end
            tabBtns[tab.id] = tbtn
        end

        -- Sidebar bottom: logged in as
        local meLabel = vgui.Create("DPanel", sidebar)
        meLabel:SetPos(8, MENU_H - 48 - 50)
        meLabel:SetSize(SIDEBAR_W - 16, 42)
        meLabel.Paint = function(self, mw, mh)
            DrawRoundRect(0, 0, mw, mh, 6, Color(156,39,176,30))
            draw.SimpleText("Logged in as:", FONT_SMALL, mw/2, 8,  THEME.textDark,  TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
            draw.SimpleText(LocalPlayer():Nick(), FONT_SMALL, mw/2, 22, THEME.accentLight, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
        end

        -- ====================================================
        -- CONTENT AREA BASE
        -- ====================================================
        local function MakeContentPanel(tabId)
            local pnl = vgui.Create("DScrollPanel", frame)
            pnl:SetPos(CONTENT_X + 1, 49)
            pnl:SetSize(CONTENT_W - 1, MENU_H - 50)
            pnl:SetVisible(false)
            pnl.Paint = function(self, pw, ph)
                draw.RoundedBoxEx(10, 0, 0, pw, ph, THEME.panel, false, false, true, false)
            end
            -- Style the scrollbar
            local sbar = pnl:GetVBar()
            sbar:SetWide(6)
            sbar.Paint          = function(s,w,h) DrawRoundRect(0,0,w,h,3,Color(30,10,60,200)) end
            sbar.btnUp.Paint    = function() end
            sbar.btnDown.Paint  = function() end
            sbar.btnGrip.Paint  = function(s,w,h) DrawRoundRect(0,0,w,h,3,THEME.accent) end
            tabPanels[tabId] = pnl
            return pnl
        end

        -- Padding helper
        local PAD = 20

        -- ====================================================
        -- TAB: PLAYER MANAGEMENT
        -- ====================================================
        local pPnl = MakeContentPanel("players")
        do
            local inner = vgui.Create("DPanel", pPnl)
            inner:SetSize(CONTENT_W - 14, 1200)
            inner.Paint = function() end

            local cy = PAD

            SectionHeader(inner, "Player Selection", PAD, cy, CONTENT_W - 40)
            cy = cy + 26

            -- Player list view
            local pList = vgui.Create("DListView", inner)
            pList:SetPos(PAD, cy)
            pList:SetSize(CONTENT_W - 40, 160)
            pList:AddColumn("Name"):SetWidth(160)
            pList:AddColumn("SteamID"):SetWidth(140)
            pList:AddColumn("Ping"):SetWidth(55)
            pList:AddColumn("Health"):SetWidth(55)
            pList:AddColumn("Armor"):SetWidth(55)
            pList:AddColumn("Admin"):SetWidth(50)
            pList.Paint = function(self, lw, lh)
                DrawRoundRect(0, 0, lw, lh, 6, THEME.rowEven)
            end

            local function RefreshPlayerList()
                pList:Clear()
                for _, p in ipairs(playerListData) do
                    local line = pList:AddLine(
                        p.name, p.steamid, tostring(p.ping),
                        tostring(p.health), tostring(p.armor),
                        p.isadmin and "Yes" or "No"
                    )
                    line.Paint = function(self, lw, lh)
                        local row = self:GetID() % 2 == 0 and THEME.rowEven or THEME.rowOdd
                        if self:IsSelected() then row = THEME.rowHover end
                        DrawRoundRect(0, 0, lw, lh, 2, row)
                    end
                end
            end

            AdminMenuFrame._refreshPlayerList = RefreshPlayerList

            pList.OnRowSelected = function(self, idx, row)
                local steamid = row:GetColumnText(2)
                local name    = row:GetColumnText(1)
                selectedSteamID = steamid
                selectedName    = name
            end

            cy = cy + 170

            -- Refresh button
            MakeButton(inner, "↻  Refresh Player List", PAD, cy, 200, 32,
                THEME.btnBg, THEME.btnHover, function()
                    net.Start("AdminMenu_GetPlayerList") net.SendToServer()
                end)

            cy = cy + 48

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            SectionHeader(inner, "Basic Actions  (select player above)", PAD, cy, CONTENT_W - 40)
            cy = cy + 30

            -- Row of quick action buttons
            local function ActionBtn(label, bgC, hvC, action, extra1, extra2)
                return { label=label, bgC=bgC, hvC=hvC, action=action, extra1=extra1 or "", extra2=extra2 or "" }
            end

            local quickActions = {
                ActionBtn("Slay",          THEME.btnDanger,  THEME.btnDangerHv, "slay"),
                ActionBtn("Freeze",        THEME.btnBg,      THEME.btnHover,    "freeze"),
                ActionBtn("Unfreeze",      THEME.btnBg,      THEME.btnHover,    "unfreeze"),
                ActionBtn("God Mode",      THEME.btnGood,    THEME.btnGoodHv,   "god"),
                ActionBtn("Un-God",        THEME.btnBg,      THEME.btnHover,    "ungod"),
                ActionBtn("Noclip ON",     THEME.btnBg,      THEME.btnHover,    "noclip"),
                ActionBtn("Noclip OFF",    THEME.btnBg,      THEME.btnHover,    "unnoclip"),
                ActionBtn("Strip Weapons", THEME.btnDanger,  THEME.btnDangerHv, "stripweapons"),
                ActionBtn("Extinguish",    THEME.btnGood,    THEME.btnGoodHv,   "extinguish"),
                ActionBtn("TP → Me",       THEME.btnBg,      THEME.btnHover,    "teleport_to_admin"),
                ActionBtn("TP to Target",  THEME.btnBg,      THEME.btnHover,    "teleport_to_target"),
            }

            local btnW, btnH, btnGap = 140, 34, 8
            local bx, by = PAD, cy
            for i, a in ipairs(quickActions) do
                local lAction = a.action
                MakeButton(inner, a.label, bx, by, btnW, btnH, a.bgC, a.hvC, function()
                    if selectedSteamID == "" then
                        Notify("Select a player first!", true)
                        return
                    end
                    net.Start("AdminMenu_PlayerAction")
                    net.WriteString(lAction)
                    net.WriteString(selectedSteamID)
                    net.WriteString(a.extra1)
                    net.WriteString(a.extra2)
                    net.SendToServer()
                    Notify("Action '" .. lAction .. "' sent to " .. selectedName)
                end)
                bx = bx + btnW + btnGap
                if bx + btnW > CONTENT_W - 20 then
                    bx = PAD
                    by = by + btnH + btnGap
                end
            end

            cy = by + btnH + 24

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Slap
            SectionHeader(inner, "Slap Player", PAD, cy, 200)
            cy = cy + 28
            local slapDmg = MakeInput(inner, "Damage (default 10)", PAD, cy, 200, 32)
            MakeButton(inner, "Slap!", PAD + 208, cy, 100, 32, THEME.btnDanger, THEME.btnDangerHv, function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                net.Start("AdminMenu_PlayerAction")
                net.WriteString("slap")
                net.WriteString(selectedSteamID)
                net.WriteString(slapDmg:GetValue())
                net.WriteString("")
                net.SendToServer()
                Notify("Slapped " .. selectedName)
            end)
            cy = cy + 48

            -- Ignite
            SectionHeader(inner, "Ignite Player", PAD, cy, 200)
            cy = cy + 28
            local igniteDur = MakeInput(inner, "Duration seconds (default 10)", PAD, cy, 200, 32)
            MakeButton(inner, "Ignite!", PAD + 208, cy, 100, 32, THEME.btnDanger, THEME.btnDangerHv, function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                net.Start("AdminMenu_PlayerAction")
                net.WriteString("ignite")
                net.WriteString(selectedSteamID)
                net.WriteString(igniteDur:GetValue())
                net.WriteString("")
                net.SendToServer()
                Notify("Ignited " .. selectedName)
            end)
            cy = cy + 48

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Set Health / Armor
            SectionHeader(inner, "Set Health / Armor", PAD, cy, 300)
            cy = cy + 28

            local hpInput    = MakeInput(inner, "Health (1-2000)",   PAD,       cy, 180, 32)
            local armorInput = MakeInput(inner, "Armor (0-2000)", PAD + 196, cy, 180, 32)
            MakeButton(inner, "Set HP", PAD + 384, cy, 90, 32, THEME.btnBg, THEME.btnHover, function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                net.Start("AdminMenu_PlayerAction")
                net.WriteString("sethealth")
                net.WriteString(selectedSteamID)
                net.WriteString(hpInput:GetValue())
                net.WriteString("")
                net.SendToServer()
                Notify("Set health for " .. selectedName)
            end)
            MakeButton(inner, "Set Armor", PAD + 482, cy, 100, 32, THEME.btnBg, THEME.btnHover, function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                net.Start("AdminMenu_PlayerAction")
                net.WriteString("setarmor")
                net.WriteString(selectedSteamID)
                net.WriteString(armorInput:GetValue())
                net.WriteString("")
                net.SendToServer()
                Notify("Set armor for " .. selectedName)
            end)
            cy = cy + 48

            -- Give Weapon
            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12
            SectionHeader(inner, "Give Weapon", PAD, cy, 200)
            cy = cy + 28
            local wepClass = MakeInput(inner, "Weapon class (e.g. weapon_smg1)", PAD, cy, 280, 32)
            MakeButton(inner, "Give Weapon", PAD + 288, cy, 130, 32, THEME.btnGood, THEME.btnGoodHv, function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                net.Start("AdminMenu_PlayerAction")
                net.WriteString("giveweapon")
                net.WriteString(selectedSteamID)
                net.WriteString(wepClass:GetValue())
                net.WriteString("")
                net.SendToServer()
                Notify("Gave weapon to " .. selectedName)
            end)
            cy = cy + 48

            -- Give Ammo
            SectionHeader(inner, "Give Ammo", PAD, cy, 200)
            cy = cy + 28
            local ammoType = MakeInput(inner, "Ammo type (e.g. SMG1)", PAD,       cy, 180, 32)
            local ammoAmt  = MakeInput(inner, "Amount",            PAD + 188, cy, 100, 32)
            MakeButton(inner, "Give Ammo", PAD + 296, cy, 120, 32, THEME.btnGood, THEME.btnGoodHv, function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                net.Start("AdminMenu_PlayerAction")
                net.WriteString("giveammo")
                net.WriteString(selectedSteamID)
                net.WriteString(ammoType:GetValue())
                net.WriteString(ammoAmt:GetValue())
                net.SendToServer()
                Notify("Gave ammo to " .. selectedName)
            end)
            cy = cy + 48

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Kick
            SectionHeader(inner, "Kick Player", PAD, cy, 200)
            cy = cy + 28
            local kickReason = MakeInput(inner, "Kick reason (optional)", PAD, cy, 300, 32)
            MakeButton(inner, "Kick", PAD + 308, cy, 90, 32, THEME.btnDanger, THEME.btnDangerHv, function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                net.Start("AdminMenu_PlayerAction")
                net.WriteString("kick")
                net.WriteString(selectedSteamID)
                net.WriteString(kickReason:GetValue())
                net.WriteString("")
                net.SendToServer()
                Notify("Kicked " .. selectedName)
            end)
            cy = cy + 48

            -- Ban
            SectionHeader(inner, "Ban Player", PAD, cy, 200)
            cy = cy + 28
            local banDur    = MakeInput(inner, "Duration (min, 0=perm)", PAD,       cy, 180, 32)
            local banReason = MakeInput(inner, "Ban reason",             PAD + 188, cy, 220, 32)
            MakeButton(inner, "Ban", PAD + 416, cy, 90, 32, Color(120,0,0,220), Color(180,0,0,255), function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                net.Start("AdminMenu_PlayerAction")
                net.WriteString("ban")
                net.WriteString(selectedSteamID)
                net.WriteString(banDur:GetValue())
                net.WriteString(banReason:GetValue())
                net.SendToServer()
                Notify("Banned " .. selectedName)
            end)
            cy = cy + 60

            inner:SetTall(cy + PAD)
        end

        -- ====================================================
        -- TAB: SERVER MANAGEMENT
        -- ====================================================
        local sPnl = MakeContentPanel("server")
        do
            local inner = vgui.Create("DPanel", sPnl)
            inner:SetSize(CONTENT_W - 14, 900)
            inner.Paint = function() end

            local cy = PAD

            -- Change Map
            SectionHeader(inner, "Change Map", PAD, cy, 300)
            cy = cy + 28
            local mapInput = MakeInput(inner, "Map name (e.g. gm_flatgrass)", PAD, cy, 300, 32)
            MakeButton(inner, "Change Map", PAD + 308, cy, 130, 32, THEME.btnDanger, THEME.btnDangerHv, function()
                local m = mapInput:GetValue()
                if m == "" then Notify("Enter a map name!", true) return end
                net.Start("AdminMenu_ServerAction")
                net.WriteString("changemap")
                net.WriteString(m)
                net.WriteString("")
                net.SendToServer()
                Notify("Changing map to " .. m .. " in 1s…")
            end)
            cy = cy + 52

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Restart options
            SectionHeader(inner, "Server Controls", PAD, cy, 300)
            cy = cy + 30

            MakeButton(inner, "Restart Round", PAD, cy, 160, 36, THEME.btnBg, THEME.btnHover, function()
                net.Start("AdminMenu_ServerAction")
                net.WriteString("restartround")
                net.WriteString("") net.WriteString("")
                net.SendToServer()
                Notify("Round restarted")
            end)
            MakeButton(inner, "Restart Server", PAD + 168, cy, 160, 36, THEME.btnDanger, THEME.btnDangerHv, function()
                net.Start("AdminMenu_ServerAction")
                net.WriteString("restartserver")
                net.WriteString("") net.WriteString("")
                net.SendToServer()
                Notify("Server restarting in 2s…")
            end)
            cy = cy + 52

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Time of Day
            SectionHeader(inner, "Set Time of Day", PAD, cy, 300)
            cy = cy + 30

            local timePresets = { "morning", "noon", "evening", "night" }
            local tx2 = PAD
            for _, preset in ipairs(timePresets) do
                local lp = preset
                MakeButton(inner, preset:sub(1,1):upper() .. preset:sub(2), tx2, cy, 110, 32, THEME.btnBg, THEME.btnHover, function()
                    net.Start("AdminMenu_ServerAction")
                    net.WriteString("settime")
                    net.WriteString(lp)
                    net.WriteString("")
                    net.SendToServer()
                    Notify("Time set to " .. lp)
                end)
                tx2 = tx2 + 118
            end
            cy = cy + 48

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Clean Up
            SectionHeader(inner, "Clean Up", PAD, cy, 300)
            cy = cy + 30

            MakeButton(inner, "Clean Props", PAD, cy, 150, 36, THEME.btnBg, THEME.btnHover, function()
                net.Start("AdminMenu_ServerAction")
                net.WriteString("cleanprops")
                net.WriteString("") net.WriteString("")
                net.SendToServer()
                Notify("Props cleaned up")
            end)
            MakeButton(inner, "Clean ALL Entities", PAD + 158, cy, 180, 36, THEME.btnDanger, THEME.btnDangerHv, function()
                net.Start("AdminMenu_ServerAction")
                net.WriteString("cleanents")
                net.WriteString("") net.WriteString("")
                net.SendToServer()
                Notify("All entities cleaned")
            end)
            cy = cy + 52

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Spawn Entity
            SectionHeader(inner, "Spawn Entity / NPC / Prop", PAD, cy, 300)
            cy = cy + 30

            local spawnEntClass = MakeInput(inner, "Entity class (e.g. npc_zombie)", PAD, cy, 280, 32)
            MakeButton(inner, "Spawn Entity", PAD + 288, cy, 130, 32, THEME.btnGood, THEME.btnGoodHv, function()
                local cls = spawnEntClass:GetValue()
                if cls == "" then Notify("Enter entity class!", true) return end
                net.Start("AdminMenu_ServerAction")
                net.WriteString("spawnent")
                net.WriteString(cls)
                net.WriteString("")
                net.SendToServer()
                Notify("Spawning entity: " .. cls)
            end)
            cy = cy + 48

            local spawnNPCClass = MakeInput(inner, "NPC class (e.g. npc_combine_s)", PAD, cy, 280, 32)
            MakeButton(inner, "Spawn NPC", PAD + 288, cy, 130, 32, THEME.btnGood, THEME.btnGoodHv, function()
                local cls = spawnNPCClass:GetValue()
                if cls == "" then Notify("Enter NPC class!", true) return end
                net.Start("AdminMenu_ServerAction")
                net.WriteString("spawnnpc")
                net.WriteString(cls)
                net.WriteString("")
                net.SendToServer()
                Notify("Spawning NPC: " .. cls)
            end)
            cy = cy + 48

            local spawnPropModel = MakeInput(inner, "Prop model path (e.g. models/props_c17/oildrum001.mdl)", PAD, cy, 360, 32)
            MakeButton(inner, "Spawn Prop", PAD + 368, cy, 120, 32, THEME.btnGood, THEME.btnGoodHv, function()
                local mdl = spawnPropModel:GetValue()
                if mdl == "" then Notify("Enter model path!", true) return end
                net.Start("AdminMenu_ServerAction")
                net.WriteString("spawnprop")
                net.WriteString(mdl)
                net.WriteString("")
                net.SendToServer()
                Notify("Spawning prop: " .. mdl)
            end)
            cy = cy + 60

            inner:SetTall(cy + PAD)
        end

        -- ====================================================
        -- TAB: ECONOMY
        -- ====================================================
        local ePnl = MakeContentPanel("economy")
        do
            local inner = vgui.Create("DPanel", ePnl)
            inner:SetSize(CONTENT_W - 14, 500)
            inner.Paint = function() end

            local cy = PAD

            -- Player picker (reuse same selectedSteamID)
            SectionHeader(inner, "Economy Actions  (select player in Player Mgmt tab)", PAD, cy, CONTENT_W - 40)
            cy = cy + 28

            local notice = vgui.Create("DLabel", inner)
            notice:SetPos(PAD, cy)
            notice:SetSize(CONTENT_W - 40, 30)
            notice:SetText("Selected: (none) — go to Player Mgmt tab and select a player first")
            notice:SetFont(FONT_SMALL)
            notice:SetTextColor(THEME.textDim)
            notice.Think = function()
                notice:SetText("Selected: " .. (selectedName ~= "" and selectedName or "(none — select from Player Mgmt tab)"))
            end
            cy = cy + 38

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Give Money
            SectionHeader(inner, "Give Money (DarkRP)", PAD, cy, 250)
            cy = cy + 28
            local moneyAmt = MakeInput(inner, "Amount", PAD, cy, 180, 32)
            MakeButton(inner, "Give Money", PAD + 188, cy, 130, 32, THEME.btnGood, THEME.btnGoodHv, function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                net.Start("AdminMenu_EconomyAction")
                net.WriteString("givemoney")
                net.WriteString(selectedSteamID)
                net.WriteString(moneyAmt:GetValue())
                net.SendToServer()
                Notify("Gave money to " .. selectedName)
            end)
            cy = cy + 52

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Set Job
            SectionHeader(inner, "Set Job / Team", PAD, cy, 250)
            cy = cy + 28
            local jobInput = MakeInput(inner, "Job name (DarkRP) or team ID", PAD, cy, 280, 32)
            MakeButton(inner, "Set Job", PAD + 288, cy, 120, 32, THEME.btnBg, THEME.btnHover, function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                net.Start("AdminMenu_EconomyAction")
                net.WriteString("setjob")
                net.WriteString(selectedSteamID)
                net.WriteString(jobInput:GetValue())
                net.SendToServer()
                Notify("Set job for " .. selectedName)
            end)
            cy = cy + 60

            inner:SetTall(cy + PAD)
        end

        -- ====================================================
        -- TAB: LOGGING / INFO
        -- ====================================================
        local lPnl = MakeContentPanel("logging")
        do
            local inner = vgui.Create("DPanel", lPnl)
            inner:SetSize(CONTENT_W - 14, 1000)
            inner.Paint = function() end

            local cy = PAD

            -- Detailed player list
            SectionHeader(inner, "Online Players (Detailed)", PAD, cy, CONTENT_W - 40)
            cy = cy + 28

            local detList = vgui.Create("DListView", inner)
            detList:SetPos(PAD, cy)
            detList:SetSize(CONTENT_W - 40, 200)
            detList:AddColumn("Name"):SetWidth(150)
            detList:AddColumn("SteamID"):SetWidth(130)
            detList:AddColumn("Ping"):SetWidth(50)
            detList:AddColumn("HP"):SetWidth(50)
            detList:AddColumn("Armor"):SetWidth(55)
            detList:AddColumn("Team"):SetWidth(120)
            detList:AddColumn("Admin"):SetWidth(50)
            detList.Paint = function(self, lw, lh)
                DrawRoundRect(0, 0, lw, lh, 6, THEME.rowEven)
            end

            local function RefreshDetailList()
                detList:Clear()
                for _, p in ipairs(playerListData) do
                    local line = detList:AddLine(
                        p.name, p.steamid, tostring(p.ping),
                        tostring(p.health), tostring(p.armor),
                        p.team or "N/A", p.isadmin and "Yes" or "No"
                    )
                    line.Paint = function(self, lw, lh)
                        local row = self:GetID() % 2 == 0 and THEME.rowEven or THEME.rowOdd
                        if self:IsSelected() then row = THEME.rowHover end
                        DrawRoundRect(0, 0, lw, lh, 2, row)
                    end
                end
            end

            AdminMenuFrame._refreshLogs = function()
                RefreshDetailList()
                -- Also refresh log view below
                if IsValid(logView) then
                    logView:Clear()
                    for i = #serverLogsData, math.max(1, #serverLogsData - 99), -1 do
                        local entry = serverLogsData[i]
                        logView:AddLine(entry.time, entry.admin, entry.action, entry.target)
                    end
                end
            end

            cy = cy + 210

            MakeButton(inner, "↻  Refresh", PAD, cy, 120, 30, THEME.btnBg, THEME.btnHover, function()
                net.Start("AdminMenu_GetPlayerList") net.SendToServer()
                net.Start("AdminMenu_GetServerLogs") net.SendToServer()
                Notify("Refreshing data…")
            end)
            cy = cy + 48

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Server Logs
            SectionHeader(inner, "Server Action Log (last 100)", PAD, cy, CONTENT_W - 40)
            cy = cy + 28

            local logView = vgui.Create("DListView", inner)
            logView:SetPos(PAD, cy)
            logView:SetSize(CONTENT_W - 40, 200)
            logView:AddColumn("Time"):SetWidth(140)
            logView:AddColumn("Admin"):SetWidth(110)
            logView:AddColumn("Action"):SetWidth(200)
            logView:AddColumn("Target"):SetWidth(110)
            logView.Paint = function(self, lw, lh)
                DrawRoundRect(0, 0, lw, lh, 6, THEME.rowEven)
            end

            -- Assign logView reference for refresh callback above
            -- (already captured via closure)

            cy = cy + 210

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Chat Broadcast
            SectionHeader(inner, "Broadcast Message to All", PAD, cy, CONTENT_W - 40)
            cy = cy + 28
            local bcastMsg = MakeInput(inner, "Message to broadcast…", PAD, cy, CONTENT_W - 160, 32)
            MakeButton(inner, "Broadcast", CONTENT_W - 130, cy, 110, 32, THEME.btnBg, THEME.btnHover, function()
                local msg = bcastMsg:GetValue()
                if msg == "" then Notify("Enter a message!", true) return end
                net.Start("AdminMenu_Broadcast")
                net.WriteString(msg)
                net.SendToServer()
                bcastMsg:SetValue("")
                Notify("Broadcast sent!")
            end)
            cy = cy + 52

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Private Message
            SectionHeader(inner, "Private Message  (uses selected player from Player Mgmt)", PAD, cy, CONTENT_W - 40)
            cy = cy + 28
            local pmMsg = MakeInput(inner, "Private message…", PAD, cy, CONTENT_W - 160, 32)
            MakeButton(inner, "Send PM", CONTENT_W - 130, cy, 110, 32, THEME.btnBg, THEME.btnHover, function()
                if selectedSteamID == "" then Notify("Select a player first in Player Mgmt!", true) return end
                local msg = pmMsg:GetValue()
                if msg == "" then Notify("Enter a message!", true) return end
                net.Start("AdminMenu_PrivateMessage")
                net.WriteString(selectedSteamID)
                net.WriteString(msg)
                net.SendToServer()
                pmMsg:SetValue("")
                Notify("PM sent to " .. selectedName)
            end)
            cy = cy + 60

            inner:SetTall(cy + PAD)
        end

        -- ====================================================
        -- TAB: FUN / UTILITY
        -- ====================================================
        local fPnl = MakeContentPanel("fun")
        do
            local inner = vgui.Create("DPanel", fPnl)
            inner:SetSize(CONTENT_W - 14, 700)
            inner.Paint = function() end

            local cy = PAD

            SectionHeader(inner, "Fun / Utility  (uses player selected in Player Mgmt tab)", PAD, cy, CONTENT_W - 40)
            cy = cy + 28

            local noticeF = vgui.Create("DLabel", inner)
            noticeF:SetPos(PAD, cy)
            noticeF:SetSize(CONTENT_W - 40, 24)
            noticeF:SetFont(FONT_SMALL)
            noticeF:SetTextColor(THEME.textDim)
            noticeF.Think = function()
                noticeF:SetText("Selected: " .. (selectedName ~= "" and selectedName or "(none — select from Player Mgmt tab)"))
            end
            cy = cy + 34

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Quick fun buttons
            local funQuick = {
                { "Ragdoll",      "ragdoll",    THEME.btnBg,     THEME.btnHover    },
                { "Respawn All",  "respawnall", THEME.btnGood,   THEME.btnGoodHv   },
            }
            local fx = PAD
            for _, q in ipairs(funQuick) do
                local lAction = q[2]
                MakeButton(inner, q[1], fx, cy, 140, 36, q[3], q[4], function()
                    if lAction ~= "respawnall" and selectedSteamID == "" then
                        Notify("Select a player first!", true) return
                    end
                    net.Start("AdminMenu_FunAction")
                    net.WriteString(lAction)
                    net.WriteString(selectedSteamID)
                    net.WriteString("")
                    net.SendToServer()
                    Notify("Action '" .. lAction .. "' sent")
                end)
                fx = fx + 148
            end
            cy = cy + 52

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Explode
            SectionHeader(inner, "Explode Player", PAD, cy, 200)
            cy = cy + 28
            local explodeMag = MakeInput(inner, "Magnitude (default 200)", PAD, cy, 200, 32)
            MakeButton(inner, "Explode!", PAD + 208, cy, 110, 32, THEME.btnDanger, THEME.btnDangerHv, function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                net.Start("AdminMenu_FunAction")
                net.WriteString("explode")
                net.WriteString(selectedSteamID)
                net.WriteString(explodeMag:GetValue())
                net.SendToServer()
                Notify("Exploded " .. selectedName)
            end)
            cy = cy + 52

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Set Model
            SectionHeader(inner, "Set Player Model", PAD, cy, 200)
            cy = cy + 28
            local modelInput = MakeInput(inner, "Model path (e.g. models/player/kleiner.mdl)", PAD, cy, 340, 32)
            MakeButton(inner, "Set Model", PAD + 348, cy, 120, 32, THEME.btnBg, THEME.btnHover, function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                local m = modelInput:GetValue()
                if m == "" then Notify("Enter a model path!", true) return end
                net.Start("AdminMenu_FunAction")
                net.WriteString("setmodel")
                net.WriteString(selectedSteamID)
                net.WriteString(m)
                net.SendToServer()
                Notify("Set model for " .. selectedName)
            end)
            cy = cy + 52

            Divider(inner, PAD, cy, CONTENT_W - 40)
            cy = cy + 12

            -- Change Name
            SectionHeader(inner, "Change Player Name (notify only)", PAD, cy, 320)
            cy = cy + 28
            local nameInput = MakeInput(inner, "New name", PAD, cy, 280, 32)
            MakeButton(inner, "Change Name", PAD + 288, cy, 130, 32, THEME.btnBg, THEME.btnHover, function()
                if selectedSteamID == "" then Notify("Select a player first!", true) return end
                local n = nameInput:GetValue()
                if n == "" then Notify("Enter a name!", true) return end
                net.Start("AdminMenu_FunAction")
                net.WriteString("changename")
                net.WriteString(selectedSteamID)
                net.WriteString(n)
                net.SendToServer()
                Notify("Name change notified for " .. selectedName)
            end)
            cy = cy + 60

            inner:SetTall(cy + PAD)
        end

        -- ====================================================
        -- ACTIVATE FIRST TAB
        -- ====================================================
        SwitchTab("players")
        net.Start("AdminMenu_GetPlayerList") net.SendToServer()
    end

    -- --------------------------------------------------------
    -- CONSOLE COMMAND (client)
    -- --------------------------------------------------------
    concommand.Add("admin_menu", function()
        if not LocalPlayer():IsAdmin() then
            LocalPlayer():ChatPrint("[AdminMenu] You are not an admin.")
            return
        end
        BuildMenu()
    end)

    -- --------------------------------------------------------
    -- CHAT COMMAND: !admin
    -- --------------------------------------------------------
    hook.Add("OnPlayerChat", "AdminMenu_ChatCommand", function(ply, text, teamChat, isDead)
        if ply ~= LocalPlayer() then return end
        if text:lower() == "!admin" then
            if LocalPlayer():IsAdmin() then
                timer.Simple(0.05, BuildMenu)
            else
                LocalPlayer():ChatPrint("[AdminMenu] You are not an admin.")
            end
            return true  -- suppress the chat message
        end
    end)

end -- END CLIENT
