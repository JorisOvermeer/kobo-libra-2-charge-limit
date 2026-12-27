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
package.loaded["ui/widget/buttondialog"]=stub
package.loaded["ui/uimanager"]={
    show=function(_,x) last=x end,
    close=function(_,x) assert(last==x);last=nil end,
    unschedule=function()end,scheduleIn=function()end,
}
local p=dofile("libracharge.koplugin/main.lua")
local prefix="/usr/local/libracharge2/"
local base="/tmp/libracharge-v2/"
local power="/sys/class/power_supply/"
local files={[prefix.."service.sh"]="script",[power.."ac/online"]="0\n",[power.."usb/online"]="0\n"}
local cfg=prefix.."limit"
local calls={}
local live="Charging paused."
io.open=function(file,mode)
    assert(mode=="r")
    if files[file]==nil then return nil,"missing",2 end
    return {read=function(_,fmt)
        if fmt=="*l" then return files[file]:match("^[^\n]*") end
        return files[file]
    end,close=function()end}
end
io.popen=function(cmd)
    assert(cmd:find("sh /usr/local/libracharge2/service.sh ",1,true)==1)
    local arg=cmd:match("service.sh (.+) 2>")
    table.insert(calls,arg)
    local selection=arg:match("^enable (%d+)$")
    if selection then files[cfg]=selection.."\n" end
    if arg=="disable" then files[cfg]="off\n" end
    return {read=function()return arg=="sync" and "Checked" or live end,close=function()end}
end
p.ui={menu={registerToMainMenu=function(_,m) menu=m end}}
local box={}
p:init();assert(menu==p);p:addToMainMenu(box)
items=box.libracharge.sub_item_table
assert(#items==6 and items[1].keep_menu_open)
local count=0
local touch={updateItems=function() count=count+1 end}
local function status(expected)
    items[2].callback()
    assert(last.text:find(expected,1,true),last.text)
end
local function picker()
    items[1].callback(touch)
    assert(#last.buttons[1]==3)
    return last.buttons
end
assert(items[1].text_func():find("Off"))
status("Maximum charge 100%")
for i,v in ipairs({70,80,90}) do
    local before=#calls
    local buttons=picker()
    buttons[1][i].callback()
    assert(calls[#calls]=="enable "..v and count==i)
    assert(items[1].text_func():find(v.."%",1,true))
    status("Saved maximum "..v.."%")
    assert(last.text:find("Unplugged") and last.text:find((v-5).."%",1,true))
    buttons=picker()
    assert(buttons[1][i].text=="✓ "..v.."%")
    buttons[3][1].callback()
    assert(not last and #calls==before+1)
end
files[cfg]="80\n" -- external NickelMenu change
assert(items[1].text_func():find("80%",1,true))
files[base.."view"]="Monitoring\n70\n120\n1\n90\nold\n"
status("Saved maximum 80%")
files[power.."ac/online"]=nil
status("Charger connection unknown")
files[power.."ac/online"]="1"
status("Charging paused")
assert(last.text:find("80%",1,true))
items[3].callback();assert(calls[#calls]=="once")
live="100% allowed this time. The 80% limit returns after unplugging or restarting."
status("One-time maximum 100%")
assert(last.text:find("Saved maximum 80%",1,true))
live="Normal charging is unconfirmed."
files[base.."held"]="battery charging"
files[power.."ac/online"]="0"
status(live)
files[base.."held"]=nil
picker()[2][1].callback();assert(calls[#calls]=="disable")
status("Charge limit off")
files[cfg]="bad";status("Cannot read")
files[prefix.."service.sh"]=nil;status("KoboRoot")
items[1].callback();assert(last.text:find("KoboRoot"))
items[4].callback();assert(last.text:find("No charging activity"))
items[5].callback();assert(calls[#calls]=="resting")
local sub=items[6].sub_item_table
sub[1].callback();assert(calls[#calls]=="report")
sub[2].callback();assert(calls[#calls]~="remove");last.ok_callback();assert(calls[#calls]=="remove")
p:onSuspend();assert(not alarm)
files[base.."pid"]="42";p:onSuspend();assert(alarm[1]==120)
p:onCloseWidget();assert(not alarm)
files[base.."view"]="Paused\n80\n120\n1\n80\nOK\n";p:onSuspend();assert(not alarm)
print("PASS picker, all limits, cancel, refresh, saved status offline, override, recovery, maintenance, wake alarms")
