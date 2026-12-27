local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Device = require("device")
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local Plugin = WidgetContainer:extend{ name = "libracharge", is_doc_only = false }
local base = "/tmp/libracharge-v2/"
local script = "/usr/local/libracharge2/service.sh"
local function read(path)
    local f = io.open(path, "r")
    if not f then return "" end
    local text = f:read("*a")
    f:close()
    return text or ""
end
local function show(text)
    UIManager:show(InfoMessage:new{ text = text })
end
local function command(action)
    -- Only constant actions and the three menu percentages reach this function.
    local p=io.popen("sh "..script.." "..action.." 2>/dev/null","r")
    if not p then return "Cannot contact the charge service." end
    local text=p:read("*a")
    p:close()
    if not text or text=="" then
        return "Charge service unavailable. Install the matching KoboRoot.tgz and restart your Libra 2."
    end
    return (text:gsub("%s+$",""))
end
local function sync()
    local result=command("sync")
    if result=="Checked" then
        local pid=read("/proc/self/stat"):match("^(%d+)")
        if pid then
            local f=io.open(base.."reader","w")
            if f then f:write(pid); f:close() end
        end
    end
end
local function needsWake()
    return read(base.."pid"):match("^%d+") and read(base.."view"):match("^Monitoring\n")
end
function Plugin:init()
    self.ui.menu:registerToMainMenu(self)
    self.wake=function()
        if self.asleep then
            sync()
            UIManager:scheduleIn(4,self.rearm)
        end
    end
    self.rearm=function()
        if not self.asleep or not needsWake() then return end
        local mgr=Device.wakeup_mgr
        if not mgr or not mgr.addTask or not mgr.removeTasks then return end
        local delay=tonumber(read(base.."view"):match("^[^\n]*\n[^\n]*\n(%d+)"))
        if not delay or delay<60 or delay>600 then delay=60 end
        pcall(function()
            mgr:removeTasks(nil,self.wake)
            mgr:addTask(delay,self.wake)
        end)
    end
    sync()
end
function Plugin:cancelAlarm()
    self.asleep=false
    UIManager:unschedule(self.rearm)
    if Device.wakeup_mgr then
        pcall(function() Device.wakeup_mgr:removeTasks(nil,self.wake) end)
    end
end
function Plugin:onSuspend()
    self.asleep=true
    self.rearm()
end
function Plugin:onResume()
    self:cancelAlarm()
    sync()
end
function Plugin:onCharging()
    sync()
    if self.asleep then UIManager:scheduleIn(4,self.rearm) end
end
function Plugin:onNotCharging() sync() end
function Plugin:onCloseWidget() self:cancelAlarm() end
-- Read the same persistent setting as NickelMenu. The monitor exits on unplug.
local function preference()
    local f=io.open(script,"r")
    if not f then return "unavailable" end
    f:close()
    local cfg,_,errno=io.open("/usr/local/libracharge2/limit","r")
    if not cfg then
        -- A fresh install has no preference file until the first selection.
        if errno==2 then return "off" end
        return "unknown"
    end
    local value=cfg:read("*l")
    cfg:close()
    if value=="off" then return value end
    if value=="70" or value=="80" or value=="90" then return tonumber(value) end
    return "unknown"
end

local function label(limit)
    if type(limit)=="number" then return limit.."%" end
    if limit=="off" then return "Off" end
    if limit=="unavailable" then return "Service unavailable" end
    return "Unknown"
end

local function statusText()
    local limit=preference()
    if limit=="unavailable" then
        return "Charge service unavailable. Install the matching KoboRoot.tgz and restart your Libra 2."
    end
    if limit=="unknown" then
        return "Cannot read the saved charge limit. Check support and save a report."
    end
    local lines={}
    if limit=="off" then
        lines[1]="Charge limit off"
        lines[2]="Maximum charge 100%"
    else
        lines[1]="Charge limit enabled"
        lines[2]="Saved maximum "..limit.."%"
    end
    local ac=read("/sys/class/power_supply/ac/online"):match("^([01])%s*$")
    local usb=read("/sys/class/power_supply/usb/online"):match("^([01])%s*$")
    local held=read(base.."held")~=""
    if ac=="0" and usb=="0" and not held then
        if limit~="off" then lines[#lines+1]="Charging can resume at "..(limit-5).."%." end
        lines[#lines+1]=limit=="off" and "Unplugged. Normal charging is allowed." or
            "Unplugged. The saved limit applies next time you connect a charger."
    elseif ac~="1" and usb~="1" and not held and read(base.."pid")=="" then
        -- Other firmware can use different supply names. Never infer a live
        -- cutoff from a saved limit, even if a stale session view exists.
        lines[#lines+1]="No active monitor. Charger connection unknown."
    else
        local live=command("status")
        if live:find("100% allowed this time",1,true) then
            lines[1]="One-time maximum 100%"
            live="Your saved limit returns after unplugging or restarting."
        end
        lines[#lines+1]=live
    end
    return table.concat(lines,"\n")
end

local function refresh(menu)
    if menu and menu.updateItems then menu:updateItems() end
end

function Plugin:chooseLimit(menu)
    local current=preference()
    if current=="unavailable" then return show(statusText()) end
    local dialog
    local row={}
    local function choose(value)
        UIManager:close(dialog)
        local result
        if value=="off" then
            self:cancelAlarm()
            result=command("disable")
        else
            result=command("enable "..value)
        end
        refresh(menu)
        show(result)
    end
    for _,v in ipairs({70,80,90}) do
        local limit=v
        row[#row+1]={
            text=(current==limit and "✓ " or "")..limit.."%",
            callback=function() choose(limit) end,
        }
    end
    dialog=ButtonDialog:new{
        title="Charge limit · "..label(current).."\nChoose a maximum to save for every charge.",
        title_align="center",
        buttons={
            row,
            {{text="Turn off limit (100%)",callback=function() choose("off") end}},
            {{text="Cancel",callback=function() UIManager:close(dialog) end}},
        },
    }
    UIManager:show(dialog)
end

function Plugin:addToMainMenu(menu)
    local items={
        {
            text_func=function() return "Charge limit · "..label(preference()) end,
            keep_menu_open=true,
            callback=function(touchmenu) self:chooseLimit(touchmenu) end,
        },
        {text="Charging status",callback=function() show(statusText()) end},
        {text="Charge to 100% once",callback=function()
            self:cancelAlarm()
            show(command("once"))
        end,separator=true},
        {text="Recent charging activity",callback=function()
            local lines={}
            for line in read(base.."events"):gmatch("[^\n]+") do
                lines[#lines+1]=line
                if #lines>6 then table.remove(lines,1) end
            end
            show(#lines==0 and "No charging activity since startup." or table.concat(lines,"\n"))
        end},
        {text="Check battery rest and current",callback=function() show(command("resting")) end},
        {text="Maintenance",sub_item_table={
            {text="Check support and save report",callback=function() show(command("report")) end},
            {text="Remove charge service",callback=function()
                UIManager:show(ConfirmBox:new{
                    text="Remove automatic charging control and its NickelMenu entries? Turn off the limit first. Remove this plugin separately.",
                    ok_text="Remove service",
                    ok_callback=function() show(command("remove")) end,
                })
            end},
        }},
    }
    menu.libracharge={text="Libra 2 Charge",sorting_hint="tools",sub_item_table=items}
end
return Plugin
