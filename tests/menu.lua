local last,alarm,items,menu
local stub={}
function stub:extend(o) return o end
function stub:new(o) return o end
local mgr={
    addTask=function(_,n,fn) alarm={n,fn} end,
    removeTasks=function(_,_,fn) if alarm and alarm[2]==fn then alarm=nil end end
}
package.loaded.device={wakeup_mgr=mgr}
package.loaded["ui/widget/container/widgetcontainer"]=stub
package.loaded["ui/widget/confirmbox"]=stub
package.loaded["ui/widget/infomessage"]=stub
package.loaded["ui/uimanager"]={show=function(_,x) last=x end,unschedule=function()end,scheduleIn=function()end}
local p=dofile("libracharge.koplugin/main.lua")
local active,paused,missing=false,false,false
local calls={}
io.open=function(file,mode)
    assert(mode=="r")
    local s=active and (file:match("/pid$") and "42" or file:match("/view$") and ((paused and "Paused" or "Monitoring").."\n70\n120\n1\n80\nOK\n"))
    if s then return {read=function()return s end,close=function()end} end
end
io.popen=function(cmd)
    assert(cmd:find("sh /usr/local/libracharge2/service.sh ",1,true)==1)
    local arg=cmd:match("service.sh (.+) 2>")
    table.insert(calls,arg)
    return {read=function()return missing and "" or arg=="sync" and "Checked" or "Result" end,close=function()end}
end
p.ui={menu={registerToMainMenu=function(_,m) menu=m end}}
local box={}
p:init();assert(menu==p);p:addToMainMenu(box)
items=box.libracharge.sub_item_table
assert(#items==10)
for i,arg in ipairs({"status","report","enable 80","enable 70","enable 90","once","disable","recent","resting","remove"}) do
    items[i].callback()
    if last.ok_callback then last.ok_callback() end
    if arg~="recent" then assert(calls[#calls]==arg,arg) end
end
p:onSuspend();assert(not alarm)
active=true;p:onSuspend();assert(alarm[1]==120)
p:onCloseWidget();assert(not alarm)
paused=true;p:onSuspend();assert(not alarm)
missing=true;items[1].callback();assert(last.text:find("KoboRoot"))
print("PASS KOReader all menu actions, wake scheduling, missing service")
