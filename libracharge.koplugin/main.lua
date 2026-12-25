local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Device = require("device")
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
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
function Plugin:addToMainMenu(menu)
    local items={}
    local function add(label,action,question)
        local function apply()
            if action=="once" or action=="disable" then self:cancelAlarm() end
            show(command(action))
        end
        table.insert(items,{text=label,callback=function()
            if question then
                UIManager:show(ConfirmBox:new{text=question,ok_text=label,ok_callback=apply})
            else apply() end
        end})
    end
    add("Is the charge limit on?","status")
    add("Check support and save report","report")
    for _,limit in ipairs({80,70,90}) do
        add("Always limit charging to "..limit.."%","enable "..limit,
            ("Save a %d%% limit across unplugging and restarts? Charging can resume at %d%%. Keep the Kobo awake for the first test."):format(limit,limit-5))
    end
    add("Charge to 100% once","once")
    add("Turn off charge limit","disable")
    table.insert(items,{text="Recent charging activity",callback=function()
        local lines={}
        for line in read(base.."events"):gmatch("[^\n]+") do
            lines[#lines+1]=line
            if #lines>6 then table.remove(lines,1) end
        end
        show(#lines==0 and "No charging activity since startup." or table.concat(lines,"\n"))
    end})
    add("Check battery rest and current","resting")
    add("Remove charge service","remove","Remove automatic charging control and its NickelMenu entries? Turn off the limit first. You must remove this plugin separately.")
    menu.libracharge={text="Libra 2 Charge",sorting_hint="tools",sub_item_table=items}
end
return Plugin
