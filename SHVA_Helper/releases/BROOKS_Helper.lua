script_name('BROOKS Helper')
script_author('BROOKS Helper; modules by ArzHub')
script_version('2.10.45-brooks-daily-summary')
-- Startup diagnostics intentionally need no external Lua libraries.
local boot={version='2.10.45-brooks-daily-summary',stage='source',guiError=nil,commands={},bytes=0,runtime={}}
do
 local function trace(err)return debug and debug.traceback and debug.traceback(tostring(err),2)or tostring(err)end
 local ok,dir=pcall(function()return getWorkingDirectory()end)
 boot.path=ok and(dir..'/SHEVA_Helper-startup.log')or nil
 if boot.path then local f=io.open(boot.path,'wb');if f then f:close()end end
 function boot:record(stage,text)
  self.stage=stage
  local line=os.date('%Y-%m-%d %H:%M:%S ')..'['..stage..'] '..tostring(text or '')..'\n'
  print('BROOKS Helper ['..stage..'] '..tostring(text or ''))
  if self.path and self.bytes<262144 then
   local f=io.open(self.path,'ab')
   if f then f:write(line);f:close();self.bytes=self.bytes+#line
   elseif not self.logWriteFailed then self.logWriteFailed=true;print('BROOKS Helper: cannot write startup log; check folder permissions: '..self.path)end
  end
 end
 function boot:run(stage,fn,...)
  local args={n=select('#',...),...};local values
  local ok,err=xpcall(function()values={fn(unpack(args,1,args.n))}end,trace)
  if not ok then self:record(stage..'-ERROR',err);return false,err end
  return true,unpack(values)
 end
 -- Russian chat remains readable even when encoding/iconv failed to load.
 function boot:chat(text)
  if type(sampAddChatMessage)~='function'then return end
  local encoded=tostring(text):gsub('[\194-\244][\128-\191]+',function(c)
   local a,b=c:byte(1,2);local point=(a-192)*64+b-128
   if #c==2 and point>=1040 and point<=1103 then return string.char(point-848)end
   if #c==2 and point==1025 then return string.char(168)end
   if #c==2 and point==1105 then return string.char(184)end
   return '?'
  end)
  pcall(sampAddChatMessage,'{78E03D}[BROOKS Helper] {FFFFFF}'..encoded,-1)
 end
 function boot:ready()
  if type(isSampAvailable)~='function'then return false end
  local ok,ready=pcall(isSampAvailable);return ok and ready
 end
 function boot:waitForSamp()
  self:record('wait-samp','Waiting for SA:MP API; startup log is already on disk')
  local attempts=0
  while not self:ready()do
   if self.updateTick then self:run('update-prequeue',self.updateTick)end
   wait(100);attempts=attempts+1
   if attempts==150 or attempts%600==0 then
    self:record('wait-samp','SA:MP not ready. Check SA:MP/SAMPFUNCS and the active game directory.')
    if type(printStringNow)=='function'then pcall(printStringNow,'BROOKS: see SHEVA_Helper-startup.log',5000)end
   end
  end
  self:record('samp-ready','SA:MP API available')
 end
 function boot:command(name,callback)
  if self.commands[name]then return true end
  if type(sampRegisterChatCommand)~='function'then self:record('command-ERROR','sampRegisterChatCommand unavailable');return false end
  if type(sampIsChatCommandDefined)=='function'then
   local ok,exists=pcall(sampIsChatCommandDefined,name)
   if ok and exists then self:record('command-conflict','/'..name..' belongs to another script; left unchanged');return false end
  end
  local ok,result=self:run('command-register',sampRegisterChatCommand,name,function(args)
   local handled=self:run('command-/'..name,callback,args)
   if not handled then self:chat('Ошибка команды. Подробности: SHEVA_Helper-startup.log')end
  end)
  if not ok or result==false then self:record('command-ERROR','Could not register /'..name);return false end
  self.commands[name]=true;self:record('command-ready','/'..name);return true
 end
 function boot:dependency(name)
  local ok,value=pcall(require,name)
  if ok then self:record('dependency-ready',name)else self:record('dependency-ERROR',name..': '..tostring(value))end
  return ok,value
 end
 function boot:installGuiGuard(real)
  local stack,tracking={},false
  local proxy={}
  -- The native igText* functions accept printf formats, not plain strings.
  -- Literal item names and error messages may contain percent signs.
  for _,name in ipairs({'Text','TextWrapped','TextDisabled'})do
   proxy[name]=function(text,...)
    if select('#',...)==0 then return real[name]('%s',tostring(text))end
    return real[name](text,...)
   end
  end
  proxy.TextColored=function(color,text,...)
   if select('#',...)==0 then return real.TextColored(color,'%s',tostring(text))end
   return real.TextColored(color,text,...)
  end
  local function callable(v)return type(v)=='function'or type(v)=='cdata'end
  -- One input path for shell and embedded modules; failures remain local to the field.
  local inputErrors={}
  local function inputError(kind,label,detail)
   local key=kind..':'..tostring(label);local now=os.time()
   if not inputErrors[key]or now-inputErrors[key]>=5 then inputErrors[key]=now;boot:record('input-ERROR',detail..'; field '..tostring(label)..'; input values omitted')end
  end
  local function fieldCall(kind,label,...)
   local fn=real[kind]
   if not callable(fn)then
    inputError(kind,label,kind..' unavailable');return false
   end
   local ok,result=pcall(fn,label,...)
   if not ok then
    -- Never record buffers or callback exception text: this also handles the token field.
    inputError(kind,label,kind..' failed')
    if callable(real.TextWrapped)then real.TextWrapped('%s','Поле ввода недоступно. Ошибка записана в SHEVA_Helper-startup.log; меню остаётся открытым.')end
    return false
   end
   if callable(real.IsItemActive)and real.IsItemActive()==true then boot.textInputActive=true end
   return result
  end
  if callable(real.InputText)then
   proxy.InputText=function(label,buffer,size,flags,callback,userData)
    return fieldCall('InputText',label,buffer,size,flags or 0,callback,userData)
   end
   proxy.InputTextWithHint=function(label,hint,buffer,size,flags,callback,userData)
    if callable(real.TextDisabled)then real.TextDisabled('%s',tostring(hint))end
    if callable(real.SmallButton)and callable(real.SetKeyboardFocusHere)then
     if callable(real.SameLine)then real.SameLine()end
     local focus=real.SmallButton('Ввод##focus'..tostring(label))
     if focus then real.SetKeyboardFocusHere()end
    end
    -- Stable native InputText; password flags and callbacks are passed through unchanged.
    return fieldCall('InputText',label,buffer,size,flags or 0,callback,userData)
   end
  end
  for _,kind in ipairs({'InputInt','InputFloat','InputDouble'})do
   if callable(real[kind])then proxy[kind]=function(label,...)return fieldCall(kind,label,...)end end
  end
  local function push(kind,fn)if tracking then stack[#stack+1]={kind=kind,close=fn}end end
  local function pop(kind,count)
   if not tracking then return false end
   for _=1,count or 1 do
    local found
    for i=#stack,1,-1 do if stack[i].kind==kind then found=i;break end end
    if not found then error('Unbalanced root GUI stack: '..kind,2)end
    local entry=table.remove(stack,found);entry.close()
   end
   return true
  end
  local pairsToTrack={{'Begin','End',false},{'BeginChild','EndChild',false},{'BeginChildFrame','EndChildFrame',false},
   {'BeginGroup','EndGroup',false},{'BeginTooltip','EndTooltip',false},{'BeginCombo','EndCombo',true},
   {'BeginPopup','EndPopup',true},{'BeginPopupModal','EndPopup',true},{'BeginMenu','EndMenu',true},
   {'BeginMenuBar','EndMenuBar',true},{'BeginMainMenuBar','EndMainMenuBar',true},
   {'BeginTabBar','EndTabBar',true},{'BeginTabItem','EndTabItem',true},{'BeginTable','EndTable',true},
   {'BeginListBox','EndListBox',true},{'PushFont','PopFont',false},{'PushIDStr','PopID',false},{'PushIDInt','PopID',false},{'PushIDPtr','PopID',false},{'PushIDRange','PopID',false},
   {'PushStyleVarVec2','PopStyleVar',false},{'PushStyleVarFloat','PopStyleVar',false},{'PushStyleColor','PopStyleColor',false},
   {'PushItemWidth','PopItemWidth',false},{'PushTextWrapPos','PopTextWrapPos',false},
   {'PushAllowKeyboardFocus','PopAllowKeyboardFocus',false},{'PushButtonRepeat','PopButtonRepeat',false},
   {'PushClipRect','PopClipRect',false}}
  for _,entry in ipairs(pairsToTrack)do
   local beginName,endName,conditional=entry[1],entry[2],entry[3]
   if callable(real[beginName])and callable(real[endName])then
    proxy[beginName]=function(...)
     local values={real[beginName](...)}
     if not conditional or values[1]then push(endName,function()real[endName]()end)end
     return unpack(values)
    end
    proxy[endName]=function(count)
     local multi=endName=='PopStyleVar'or endName=='PopStyleColor'
     if pop(endName,multi and(count or 1)or 1)then return end
     if multi then return real[endName](count or 1)end
     return real[endName]()
    end
   end
  end
  proxy.OnInitialize=function(fn)
   return real.OnInitialize(function()
    local ok,err=boot:run('gui-init',fn)
    if not ok then boot.guiError=err;boot.initFailed=true end
   end)
  end
  proxy.OnFrame=function(predicate,draw,...)
   return real.OnFrame(function(...)
    if boot.guiError then return false end
    local ok,visible=boot:run('gui-predicate',predicate,...)
    if not ok then boot.guiError=visible;return false end
    return visible
   end,function(player)
    stack={};tracking=true
    local ok,err=boot:run('gui-frame',draw,player)
    if ok and #stack>0 then ok=false;err='Root GUI left unclosed elements';boot:record('gui-frame-ERROR',err)end
    for i=#stack,1,-1 do local closed,closeError=pcall(stack[i].close);if not closed then boot:record('gui-unwind-ERROR',closeError)end end
    stack={};tracking=false
    if not ok then
     boot.guiError=err;boot:record('gui-context',boot.guiStage or 'root')
     if player then player.HideCursor=true;player.LockPlayer=false end
     if boot.onGuiError then pcall(boot.onGuiError,err)end
     boot:chat('Ошибка интерфейса. Игра не заблокирована. Пришли SHEVA_Helper-startup.log.')
     local reason=tostring(err):match('[^\r\n]+')or'unknown'
     reason=reason:match(':%d+:%s*(.*)')or reason
     boot:chat('Причина: '..reason:sub(1,90))
     boot:chat('Скопировать отчёт об ошибке: /shevadiag')
    end
   end,...)
  end
  return setmetatable(proxy,{__index=real})
 end
 boot:record('source','BROOKS Helper '..boot.version..'; working directory: '..tostring(dir))
 if ok then
  for _,relative in ipairs({'lib/moonloader.lua','lib/vkeys.lua','lib/encoding.lua','lib/iconv.dll','lib/mimgui/init.lua','lib/mimgui/cimguidx9.dll','lib/samp/events.lua','Cripto_Shewa/module_host.lua'})do
   local f=io.open(dir..'/'..relative,'rb')
   local size=f and f:seek('end');if f then f:close()end
   boot:record('file-check',relative..'='..(size and tostring(size)..' bytes'or'MISSING/unreadable'))
  end
 end
 if type(thisScript)=='function'then local ok,item=pcall(thisScript);if ok and item then boot:record('script-path',item.path or 'unknown')end end
 for _,name in ipairs({'getMoonloaderVersion','getGameVersion','isSampfuncsLoaded'})do
  if type(_G[name])=='function'then
   local ok,value=pcall(_G[name]);if ok then boot.runtime[name]=value end
   boot:record('runtime',name..'='..(ok and tostring(value)or 'error'))
  end
 end
end

local function dependencyFailure(name,err)
    function main()
        boot:waitForSamp()
        boot:command('shevadiag',function()boot:chat('Нет библиотеки '..name..'. Пришли moonloader.log и SHEVA_Helper-startup.log.')end)
        boot:chat('Запуск остановлен: '..name..'. Подробности: SHEVA_Helper-startup.log')
        while true do wait(1000)end
    end
end
if type(boot.runtime.getMoonloaderVersion)=='number'and boot.runtime.getMoonloaderVersion<26 then
    boot:record('compatibility-ERROR','This build requires MoonLoader 0.26 or newer')
    dependencyFailure('MoonLoader 0.26+',boot.runtime.getMoonloaderVersion);return
end
local moonAvailable,moonloader=boot:dependency('lib.moonloader')
if not moonAvailable then dependencyFailure('lib.moonloader',moonloader);return end
local moonAliasAvailable,moonAlias=boot:dependency('moonloader')
if not moonAliasAvailable then dependencyFailure('moonloader',moonAlias);return end
moonloader=moonAlias
local guiAvailable,imgui=boot:dependency('mimgui')
if not guiAvailable then dependencyFailure('mimgui',imgui);return end
local guiApiAvailable,guiApiError=boot:run('gui-api',function()
    assert(type(imgui)=='table','mimgui did not return a table')
    assert(type(imgui.new)=='table','mimgui.new is unavailable')
    for _,name in ipairs({'OnFrame','OnInitialize','GetIO','GetStyle','Begin','End'})do
        local kind=type(imgui[name]);assert(kind=='function'or kind=='cdata','mimgui.'..name..' is unavailable')
    end
end)
if not guiApiAvailable then dependencyFailure('mimgui API',guiApiError);return end
imgui=boot:installGuiGuard(imgui)
local ffiAvailable,ffi=boot:dependency('ffi')
if not ffiAvailable then dependencyFailure('ffi',ffi);return end
local encodingAvailable,encoding=boot:dependency('encoding')
if not encodingAvailable then dependencyFailure('encoding/iconv',encoding);return end
encoding.default = 'UTF-8'
local cp = encoding.CP1251
local root = getWorkingDirectory() .. '/config/Cripto_Shewa'
local moduleRoot = getWorkingDirectory() .. '/Cripto_Shewa/modules/'
local cfg = {name = 'BROOKS Helper', key = 72, ctrl = true, shift = true, alt = false, server = 32, mode = 'sell', enabled = {}, animation = true, artwork = true, palette = 'grove', skinVersion = 5, uiTheme = 'trader', atlasDesignVersion = 1, traderDesignVersion = 1, winterSkin = false, themeMode = 'dark', paydayNotifications = true, inventoryNames = false}
local modules = {
    {tabId=1,id='inventory-plus', name='Inventory Plus', title='Инвентарь', version='2.8.1-sheva', desc='Названия и поиск предметов в лавках, шкафах, складах и багажнике. Сортировка, «Забрать всё», MAX и подсчёт стоимости.', help='Открой инвентарь, лавку или хранилище. Улучшения появляются в исходном окне игры автоматически. «Забрать всё» по описанию автора не применяется к лавкам.', actions={{'Обновить справочник', '/ipreload'}}},
    {tabId=2,id='case-opener',name='Case Opener',title='Кейсы',version='2.3.0',desc='Панель открытия кейсов, история дропа и правила автоматического режима.',help='Открой кейс — панель появится в его интерфейсе. Автоматический режим и правила включаются в панели модуля.',actions={{'История и правила','/caselogs'}}},
    {tabId=3,id='battlepass-helper',name='BattlePass Helper',title='Боевой пропуск',version='1.5.0',desc='Задания боевого пропуска, прогресс, закрепление, скрытие и таймер сброса.',help='Настройки и задания открываются кнопкой ниже. Модуль может использовать собственную F9 — переназначь её в его настройках при конфликте.',actions={{'Задания и настройки','/bp'}}},
    {tabId=5,id='dialog-plus',name='Dialog Plus',title='Игровые окна',version='1.3.1',desc='Выбор пунктов цифрами, единая нумерация и MAX в поддерживаемых окнах количества.',help='Работает автоматически в поддерживаемых диалогах. Повторное нажатие цифры может подтвердить выбор — учитывай это при покупке.',actions={}},
    {tabId=6,id='craft-counter',name='Craft Counter',title='Крафт',version='1.5.0',desc='Прогресс крафта, удачные и неудачные попытки, расходы, время и история.',help='Счётчик начинает работать после запуска крафта в игре. История открывается кнопкой ниже.',actions={{'История крафтов','/cchistory'}}},
    {tabId=7,id='auto-spawn',name='Auto Spawn',title='Спавн',version='1.1.0',desc='Сохранённое место спавна с автоматическим выбором после отсчёта.',help='Работает с новым интерфейсом авторизации. Отметь нужное место звёздочкой. Не запускай одновременно другие скрипты автоспавна.',actions={}}
}
-- Stable page IDs preserve existing routes when an adapter is removed.
modules.byTab={}
for _,m in ipairs(modules)do m.packetIds={[220]=true};modules.byTab[m.tabId]=m end
local servers={'Vice-City','Phoenix','Tucson','Scottdale','Chandler','Brainburg','Saint-Rose','Mesa','Red-Rock','Yuma','Surprise','Prescott','Glendale','Kingman','Winslow','Payson','Gilbert','Show-Low','Casa-Grande','Page','Sun-City','Queen-Creek','Sedona','Holiday','Wednesday','Yava','Faraway','Bumble-Bee','Christmas','Mirage','Love','Drake','Space','Home'}
local defaultSet='https://arzset.fun/?v=3&b=.yI7IPUfQgiJDQAAAAAiOgAAFyUIiQ0AAAAAIhMAAB4tInENAAAAAB6sAAAAAAiJDQAAAAAiMh.zAAAIiQ0AAAAAH-cf2R4qCIkNAAAAAB6mKL4AABz8DAAAAAAc7iMZAAAc-wAAAAAAACeKJ1IAB..-ACekBRT..gAnkgPp..4AJ5UD6QF.'
cfg.setUrl=defaultSet
local opened=imgui.new.bool(false)
boot.onGuiError=function()opened[0]=false end
local query=imgui.new.char[256]()
local serverFilter=imgui.new.char[96]()
local monitor={rows={},received=0,sourceAge='',error='',busy=false,lastAttempt=0,seq=0,byQueue=false}
local tab=0
local initialized=false
local artwork=nil
local headingFont=nil
local titleFont=nil
local rootIconRanges=nil
local themeDirty=true
local artPath=getWorkingDirectory()..'/Cripto_Shewa/assets/space_city.png'
local binding=false
local deferred={}
local feedback=''
local accent=imgui.ImVec4(0.0,0.43,0.46,1)
local quiet=imgui.ImVec4(0.28,0.38,0.44,1)
local function say(s) sampAddChatMessage('{78E03D}[BROOKS Helper] {FFFFFF}'..cp(s),0xFFFFFF) end
local function log(s)
    boot:record('app-log',s)
    local old=io.open(root..'/unified.log','rb')
    if old then local size=old:seek('end');old:close();if size and size>1048576 then os.remove(root..'/unified.log.old');os.rename(root..'/unified.log',root..'/unified.log.old')end end
    local f=io.open(root..'/unified.log','ab')
    if f then f:write(os.date('%Y-%m-%d %H:%M:%S '),s,'\n');f:close() end
end
local function validSet(url) return type(url)=='string' and #url<=4096 and url:match('^https://arzset%.fun/[%w%?&=%.%_%-%%#~]*$')~=nil end
local function jsonTextUtf8(raw)
    if raw:sub(1,3)==string.char(239,187,191)then raw=raw:sub(4)end
    local i=1
    while i<=#raw do
        local c=raw:byte(i)
        local n=c<128 and 0 or(c>=194 and c<=223 and 1 or(c>=224 and c<=239 and 2 or(c>=240 and c<=244 and 3 or -1)))
        local valid=n>=0 and i+n<=#raw
        if valid then for j=1,n do local v=raw:byte(i+j);if v<128 or v>191 then valid=false;break end end end
        if valid and n==2 and(c==224 and raw:byte(i+1)<160 or c==237 and raw:byte(i+1)>159)then valid=false end
        if valid and n==3 and(c==240 and raw:byte(i+1)<144 or c==244 and raw:byte(i+1)>143)then valid=false end
        if not valid then
            local ok,text=pcall(function()return encoding.UTF8:encode(raw,'CP1251')end)
            if ok and type(text)=='string'then return text,true end
            return nil,false
        end
        i=i+n+1
    end
    return raw,false
end
local function readJsonFile(path,limit)
    local function read(candidate)
        local f=io.open(candidate,'rb');if not f then return nil end
        local raw=f:read((limit or 524288)+1);f:close()
        if #raw>(limit or 524288)then return nil end
        local text=jsonTextUtf8(raw);if not text then return nil end
        local ok,data=pcall(decodeJson,text)
        if ok and type(data)=='table'then return data,raw end
    end
    local value=read(path);if value then return value,false end
    value=read(path..'.bak');if value then return value,true end
    return nil,false
end
local function writeJsonFile(path,value,maxBytes)
    local byteLimit=maxBytes or 1048576
    if type(byteLimit)~='number'or byteLimit<1024 or byteLimit>4194304 or byteLimit~=math.floor(byteLimit)then return false,'Недопустимый размер файла.'end
    local ok,data=pcall(encodeJson,value)
    if not ok then return false,'Не удалось подготовить данные для сохранения.'end
    local function write(candidate,bytes)
        local f=io.open(candidate,'wb');if not f then return false end
        local result=f:write(bytes);local closed=f:close();return result~=nil and closed~=nil
    end
    if #data>byteLimit then return false,'Файл настроек слишком большой.'end
    if not write(path..'.tmp',data)then return false,'Нет доступа к файлу настроек.'end
    local oldFile=io.open(path,'rb');local existed=oldFile~=nil
    if oldFile then
        local old=oldFile:read(byteLimit+1);oldFile:close()
        if #old>byteLimit then os.remove(path..'.tmp');return false,'Прежний файл слишком большой; он сохранён без изменений.'end
        local valid,decoded=pcall(decodeJson,old)
        if valid and type(decoded)=='table'then
            if not write(path..'.bak',old)then os.remove(path..'.tmp');return false,'Не удалось сохранить резервную копию настроек.'end
        elseif not write(path..'.corrupt',old)then os.remove(path..'.tmp');return false,'Не удалось сохранить повреждённый файл отдельно.'end
        os.remove(path..'.previous')
        if not os.rename(path,path..'.previous')then os.remove(path..'.tmp');return false,'Файл занят. Изменения не сохранены.'end
    end
    if not os.rename(path..'.tmp',path)then
        local restored=not existed or os.rename(path..'.previous',path)
        os.remove(path..'.tmp')
        return false,restored and 'Сохранение отменено; прежний файл восстановлен.'or'Ошибка восстановления. Используй резервную копию .bak.'
    end
    os.remove(path..'.previous');return true
end
local settingsDirty=false
local function save()
    settingsDirty=true
    local ok,err=writeJsonFile(root..'/unified_settings.json',cfg)
    if not ok then feedback=err;log(err)else settingsDirty=false end
    return ok
end
local uiSkins=(function()
    local list={
        {"trader","Торговый центр","C8E640","718135","181A17","minimal"},
        {"atlas","Уличный атлас","F6A13B","B88865","21201F","city"},
        {"winter","Зимний Лос-Сантос","73D5FF","304E87","0C192E","snow"},
        {"graphite","Красный графит","FF627B","7D293E","151A26","minimal"},
        {"grove","Grove Street","8AE749","257557","111B16","city"},
        {"vice","Неоновый Vice","FF5EC7","26DBFA","171128","city"},
        {"ice","Платиновый лёд","C2EAFB","8295D7","16223B","crystal"},
        {"aurora","Полярное сияние","77F8C7","A586FF","0E1D32","waves"},
        {"cyber","Киберпанк","FFE34E","F756A7","1D1828","grid"},
        {"gold","Чёрное золото","E8BF67","7E5730","171818","grid"},
        {"moon","Лунная ночь","AFC0F9","535EB4","11152C","stars"},
        {"lava","Лавовый город","FFA34D","EF4A69","24151B","city"},
        {"sakura","Сакура","FFA6BF","C681A4","282035","petals"},
        {"matcha","Матча","BADD8A","598F71","17251F","forest"},
        {"ocean","Глубокий океан","6AE6F6","287EAA","102333","waves"},
        {"desert","Закат в пустыне","FFC08D","B77950","2A201C","waves"},
        {"storm","Фиолетовый шторм","C0A6FF","703CE1","1C1532","crystal"},
        {"terminal","Ретро-терминал","79F9A9","318D61","0D1B17","grid"},
        {"autumn","Осенний Лос-Сантос","F7B16D","A95845","291B1E","petals"},
        {"forest","Северный лес","8CE6C4","4A7D81","12252A","forest"},
        {"holiday","Снежный праздник","FFC677","C45775","211B36","snow"},
        {"mono","Монохром","EDF0F5","818894","171A21","minimal"},
    }
    local by={}
    local function rgb(hex)
        return {tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255,1}
    end
    for _,p in ipairs(list)do p.a=rgb(p[3]);p.b=rgb(p[4]);p.base=rgb(p[5]);by[p[1]]=p end
    local function active()
        return by[cfg.uiTheme]or by[cfg.winterSkin==false and'grove'or'winter']
    end
    local function mix(a,b,x)
        return {a[1]+(b[1]-a[1])*x,a[2]+(b[2]-a[2])*x,a[3]+(b[3]-a[3])*x,1}
    end
    local function vec(a)return imgui.ImVec4(a[1],a[2],a[3],a[4]or 1)end
    return {list=list,by=by,active=active,mix=mix,vec=vec}
end)()
local function load()
    local d,recovered=readJsonFile(root..'/unified_settings.json')
    if not d then return end
    if recovered then feedback='Настройки восстановлены из резервной копии.';log(feedback)end
    cfg.name='BROOKS Helper'
    if type(d.key)=='number' and d.key>=32 and d.key<=254 and not(d.key>=112 and d.key<=123) then cfg.key=math.floor(d.key) end
    for _,k in ipairs({'ctrl','shift','alt'}) do if type(d[k])=='boolean' then cfg[k]=d[k] end end
    if not(cfg.ctrl or cfg.shift or cfg.alt)then cfg.key=72;cfg.ctrl=true;cfg.shift=true;cfg.alt=false end
    if type(d.server)=='number' and d.server>=0 and d.server<#servers and d.server==math.floor(d.server) then cfg.server=d.server end
    if d.mode=='sell' or d.mode=='buy' or d.mode=='all' then cfg.mode=d.mode end
    if validSet(d.setUrl) then cfg.setUrl=d.setUrl end
    if type(d.inventoryNames)=='boolean'then cfg.inventoryNames=d.inventoryNames end
    if type(d.paydayNotifications)=='boolean'then cfg.paydayNotifications=d.paydayNotifications end
    if type(d.animation)=='boolean'then cfg.animation=d.animation end
    if type(d.artwork)=='boolean'then cfg.artwork=d.artwork end
    if type(d.winterSkin)=='boolean'then cfg.winterSkin=d.winterSkin end
    if type(d.uiTheme)=='string'and uiSkins.by[d.uiTheme]then cfg.uiTheme=d.uiTheme end
    if d.skinVersion==5 then
        if d.themeMode=='dark'or d.themeMode=='light'then cfg.themeMode=d.themeMode end
        if d.palette=='grove'or d.palette=='amber'or d.palette=='violet'or d.palette=='teal'then cfg.palette=d.palette end
    end
    if type(d.enabled)=='table' then for _,m in ipairs(modules) do if type(d.enabled[m.id])=='boolean' then cfg.enabled[m.id]=d.enabled[m.id] end end end
    cfg.atlasDesignVersion=1;if d.traderDesignVersion~=1 then cfg.uiTheme='trader';cfg.themeMode='dark';cfg.winterSkin=false end;cfg.traderDesignVersion=1
end
local host
local function navigateModule(id)
    if id=='__updates'then tab=10 else
        for _,m in ipairs(modules)do if m.id==id then tab=m.tabId;break end end
    end
    opened[0]=true
end
local function findModule(m)
    local item=host and host.items[m.id]
    if item and item.started and not item.error then return item end
end
local function startModule(m)
    local item=host and host.items[m.id]
    if not item then m.error='Нужен перезапуск игры для загрузки модуля.';return false end
    if item.error then m.error=item.error;return false end
    if not item.started and not host:start(m.id)then m.error=item.error or 'Не удалось запустить модуль.';return false end
    m.error=nil;return true
end
local function defer(f) deferred[#deferred+1]=f end
local function runAction(m,command)
    if not findModule(m)then feedback='Модуль не готов. Проверь журнал.';return end
    local ok,err=host:call(m.id,command)
    if not ok then feedback=err else navigateModule(m.id)end
end
-- Load private module environments before mimgui initializes its shared font atlas.
load()
boot:record('host-load','Loading private module host')
local ok,factory=pcall(dofile,getWorkingDirectory()..'/Cripto_Shewa/module_host.lua')
if ok and type(factory)=='table'and type(factory.new)=='function'then
    local created,value=boot:run('host-create',factory.new,{imgui=imgui,visible=function()return opened[0]end,navigate=navigateModule,log=log,close=function()opened[0]=false end,dispatch=defer,inventoryNames=function()return cfg.inventoryNames end,theme=function()return cfg.themeMode end})
    if created and type(value)=='table'and type(value.load)=='function'and type(value.start)=='function'then
        host=value;boot:record('host-version',tostring(value.revision or 'not reported'))
    else boot:record('host-ERROR','Host did not initialize; root menu remains available')end
    if host then for _,m in ipairs(modules)do
        if m.id~='dialog-plus' and cfg.enabled[m.id]~=false then
            boot:record('module-load-begin',m.id)
            local loaded,result=boot:run('module-load-'..m.id,function()return host:load(m,moduleRoot..m.id..'.lua')end)
            boot:record('module-load-end',m.id..'; success='..tostring(loaded and result~=false))
            if not loaded or not result then m.error=tostring(not loaded and result or(host.items[m.id]and host.items[m.id].error)or'Ошибка загрузки')end
        end
    end end
else boot:record('host-ERROR',tostring(factory));log('Module host unavailable: '..tostring(factory))end

local function marketUrl(text)
    local escaped=text:gsub('[^%w%-_%.~]',function(c)return string.format('%%%02X',c:byte())end)
    return 'https://online.arz-mcr.ru/?q='..escaped..'&server='..cfg.server..'&mode='..cfg.mode
end

local function stripHTML(text)
    return (text:gsub('<[^>]*>',' '):gsub('&nbsp;',' '):gsub('&#160;',' '):gsub('\194\160',' '):gsub('&amp;','&'):gsub('%s+',' '):gsub('^%s+',''):gsub('%s+$',''))
end
local function numberText(text)
    if not text then return nil end
    text=stripHTML(text)
    if not text:match('^[%d%s]+$') then return nil end
    local n=tonumber((text:gsub('%s','')))
    if n and n>=0 and n<=1000000 and n==math.floor(n) then return n end
end
local function parseServers(html)
    if type(html)~='string' or #html>2*1024*1024 then return nil,'Неверный размер страницы.' end
    local rows,seen={},{}
    for article in html:gmatch('<article[%s>][^>]*>(.-)</article>')do
        local name=article:match('<h3[^>]*>(.-)</h3>')
        local id=tonumber(article:match('/images/servers/arizona%-(%d+)%.webp'))
        local mobile=tonumber(article:match('/images/servers/arizonaMobile%-(%d+)%.webp'))
        if article:find('/images/servers/vc%-1%.webp')then id=0 elseif mobile then id=100+mobile end
        local stats=article:match('<div[^>]*class="[^"]*items%-baseline[^"]*"[^>]*>(.-)</div>')
        local online,capacity,queue=nil,nil,0
        if stats then
            for span in stats:gmatch('<span[^>]*>(.-)</span>')do
                local plain=stripHTML(span)
                if plain:find('в очереди',1,true)then queue=numberText(plain:match('^(.-)%s+в очереди'))
                elseif plain:match('^/')then capacity=numberText(plain:gsub('^/%s*',''))
                elseif not online then online=numberText(plain)end
            end
        end
        if name and id and online and capacity and queue and capacity>0 and not seen[id]then
            name=stripHTML(name)
            if #name>0 and #name<100 then
                rows[#rows+1]={id=id,name=name,online=online,capacity=capacity,queue=queue};seen[id]=true
            end
        end
    end
    if #rows<10 then return nil,'Сайт не отдал список серверов: возможна блокировка или изменение страницы.' end
    table.sort(rows,function(a,b)return a.id<b.id end)
    local sourceAge='не указано'
    for paragraph in html:gmatch('<p[^>]*>(.-)</p>')do
        local plain=stripHTML(paragraph)
        if plain:find('серверов',1,true)and plain:find('обновлено',1,true)then sourceAge=plain:match('обновлено%s+(.+)$')or sourceAge;break end
    end
    return rows,sourceAge
end
local function saveServerCache()
    local ok,err=writeJsonFile(root..'/servers_cache.json',{rows=monitor.rows,received=monitor.received,sourceAge=monitor.sourceAge})
    if not ok then log(err)end
end
local function loadServerCache()
    local value=readJsonFile(root..'/servers_cache.json')
    if not value or type(value.rows)~='table'then return end
    local rows={}
    for _,r in ipairs(value.rows)do
        if type(r)=='table'and type(r.name)=='string'and type(r.id)=='number'
            and type(r.online)=='number'and type(r.capacity)=='number'and type(r.queue)=='number'
            and r.online>=0 and r.capacity>0 and r.queue>=0 then rows[#rows+1]=r end
    end
    monitor.rows=rows
    if type(value.received)=='number'then monitor.received=value.received end
    if type(value.sourceAge)=='string'then monitor.sourceAge=value.sourceAge end
end
local function refreshServers()
    if monitor.busy then return false end
    if os.time()-monitor.lastAttempt<60 then return false end
    if type(downloadUrlToFile)~='function'then monitor.error='Загрузка недоступна в этой сборке MoonLoader.';return false end
    monitor.lastAttempt=os.time();monitor.deadline=os.time()+25;monitor.busy=true;monitor.error='';monitor.seq=monitor.seq+1
    local seq=monitor.seq
    local path=root..'/servers_request_'..seq..'.html'
    monitor.path=path
    local ok,err=pcall(downloadUrlToFile,'https://arzhub.top/servers',path,function(_,status)
        if status~=moonloader.download_status.STATUSEX_ENDDOWNLOAD then return end
        if seq~=monitor.seq or not monitor.busy then os.remove(path);return end
        monitor.completed=true
    end)
    if not ok then monitor.busy=false;monitor.error='Не удалось начать загрузку: '..tostring(err);log(monitor.error);return false end
    return true
end
local function pollServers()
    if monitor.busy and monitor.completed then
        monitor.completed=false;monitor.busy=false
        local f=io.open(monitor.path,'rb')
        if not f then monitor.error='Данные не получены. Повтори обновление позже.';return end
        local html=f:read(2*1024*1024+1);f:close();os.remove(monitor.path)
        local rows,detail=parseServers(html)
        if rows then
            local previous,changed,new={},0,0
            for _,v in ipairs(monitor.rows)do previous[v.id]=v end
            for _,v in ipairs(rows)do
                local o=previous[v.id]
                if not o then new=new+1 elseif o.online~=v.online or o.queue~=v.queue or o.capacity~=v.capacity then changed=changed+1 end
            end
            monitor.rows=rows;monitor.received=os.time();monitor.sourceAge=detail;monitor.error=''
            monitor.receipt={read=#rows,new=new,changed=changed}
            saveServerCache()
        else monitor.error=detail;log('Очереди: '..detail)end
    elseif monitor.busy and os.time()>monitor.deadline then
        monitor.busy=false;monitor.completed=false;monitor.error='Сайт не ответил за 25 секунд. Сохранённые данные не обновлены.';log(monitor.error)
    end
    if opened[0]and tab==11 and not monitor.busy and os.time()-monitor.lastAttempt>=60 then refreshServers()end
end
local function keyName()
    local key=cfg.key>=65 and cfg.key<=90 and string.char(cfg.key) or ('VK '..cfg.key)
    return (cfg.ctrl and 'Ctrl+' or '')..(cfg.shift and 'Shift+' or '')..(cfg.alt and 'Alt+' or '')..key
end

local function updateAccent()
    local p=uiSkins.active()
    if p[1]~='grove'and p[1]~='winter'then
        local dark=cfg.themeMode=='dark'
        accent=uiSkins.vec(dark and p.a or uiSkins.mix(p.a,p.base,0.68))
        quiet=dark and imgui.ImVec4(0.72,0.78,0.86,1)or imgui.ImVec4(0.26,0.34,0.43,1)
        return
    end
    if p[1]=='winter'then
        if cfg.themeMode=='dark'then
            accent=imgui.ImVec4(0.45,0.83,1,1);quiet=imgui.ImVec4(0.69,0.78,0.89,1)
        else
            accent=imgui.ImVec4(0.07,0.37,0.62,1);quiet=imgui.ImVec4(0.28,0.39,0.52,1)
        end
        return
    end
    quiet=cfg.themeMode=='dark'and imgui.ImVec4(0.73,0.83,0.78,1)or imgui.ImVec4(0.26,0.37,0.32,1)
    if cfg.palette=='grove'then accent=cfg.themeMode=='dark'and imgui.ImVec4(0.47,0.88,0.24,1)or imgui.ImVec4(0.18,0.38,0.04,1)
    elseif cfg.palette=='violet'then accent=imgui.ImVec4(0.39,0.26,0.64,1)
    elseif cfg.palette=='amber'then accent=imgui.ImVec4(0.55,0.34,0.06,1)
    else accent=imgui.ImVec4(0.0,0.43,0.46,1)end
end
local function theme()
    updateAccent()
    local st=imgui.GetStyle()
    st.WindowRounding=12;st.ChildRounding=9;st.FrameRounding=7;st.GrabRounding=7;st.ScrollbarRounding=9
    st.WindowBorderSize=1;st.ChildBorderSize=1;st.FrameBorderSize=0
    st.WindowPadding=imgui.ImVec2(16,12);st.ItemSpacing=imgui.ImVec2(12,10);st.FramePadding=imgui.ImVec2(12,8)
    st.ScrollbarSize=9
    local colors={
        WindowBg={0.88,0.94,0.97,1},ChildBg={0.94,0.98,0.99,0.97},PopupBg={0.96,0.99,1,1},
        Border={0.69,0.82,0.87,0.9},Text={0.07,0.14,0.19,1},TextDisabled={0.30,0.40,0.46,1},
        Button={0.82,0.92,0.95,1},ButtonHovered={0.66,0.86,0.89,1},ButtonActive={0.48,0.77,0.80,1},
        FrameBg={0.97,0.99,1,1},FrameBgHovered={0.88,0.96,0.98,1},FrameBgActive={0.80,0.92,0.95,1},
        Header={0.76,0.90,0.93,1},HeaderHovered={0.65,0.85,0.89,1},HeaderActive={0.53,0.79,0.83,1},
        ScrollbarBg={0.88,0.94,0.97,1},ScrollbarGrab={0.59,0.74,0.80,1},ScrollbarGrabHovered={0.40,0.65,0.71,1},
        TableHeaderBg={0.82,0.92,0.95,1},TableBorderStrong={0.69,0.82,0.87,1},TableBorderLight={0.78,0.88,0.92,1},
        TableRowBgAlt={0.83,0.93,0.96,0.45},TextSelectedBg={0.28,0.70,0.74,0.32},
        Separator={0.66,0.81,0.86,1},TitleBg={0.84,0.94,0.97,1},TitleBgActive={0.79,0.91,0.94,1}}
    if cfg.themeMode=='dark'then
        colors={WindowBg={0.055,0.065,0.060,1},ChildBg={0.075,0.085,0.078,1},PopupBg={0.09,0.105,0.09,1},
            Text={0.95,0.97,0.93,1},TextDisabled={0.72,0.77,0.69,1},Border={0.24,0.33,0.20,1},
            Button={0.12,0.17,0.105,1},ButtonHovered={0.19,0.30,0.11,1},ButtonActive={0.25,0.38,0.13,1},
            FrameBg={0.045,0.055,0.045,1},FrameBgHovered={0.10,0.15,0.07,1},FrameBgActive={0.14,0.22,0.08,1},
            Header={0.14,0.21,0.09,1},HeaderHovered={0.20,0.30,0.11,1},HeaderActive={0.26,0.38,0.13,1},
            ScrollbarBg={0.055,0.065,0.06,1},ScrollbarGrab={0.23,0.31,0.18,1},ScrollbarGrabHovered={0.34,0.48,0.23,1},
            TableHeaderBg={0.12,0.17,0.095,1},TableBorderStrong={0.24,0.33,0.20,1},TableBorderLight={0.15,0.20,0.13,1},
            TableRowBgAlt={0.15,0.20,0.12,0.35},TextSelectedBg={0.34,0.60,0.14,0.40},Separator={0.24,0.33,0.20,1},
            TitleBg={0.06,0.075,0.055,1},TitleBgActive={0.12,0.18,0.08,1}}
    else
        colors.WindowBg={0.93,0.95,0.90,1};colors.ChildBg={0.98,0.99,0.96,1};colors.PopupBg={0.99,1,0.97,1}
        colors.Text={0.10,0.16,0.07,1};colors.TextDisabled={0.31,0.38,0.27,1};colors.Border={0.65,0.75,0.55,1}
        colors.Button={0.83,0.90,0.75,1};colors.ButtonHovered={0.74,0.84,0.62,1};colors.ButtonActive={0.65,0.78,0.52,1}
        colors.FrameBg={0.99,1,0.97,1};colors.FrameBgHovered={0.92,0.96,0.85,1};colors.FrameBgActive={0.85,0.92,0.74,1}
        colors.Header={0.83,0.90,0.75,1};colors.HeaderHovered={0.74,0.84,0.62,1};colors.HeaderActive={0.65,0.78,0.52,1}
        colors.TableHeaderBg={0.83,0.90,0.75,1};colors.TableBorderStrong=colors.Border;colors.Separator=colors.Border
        colors.TitleBg={0.89,0.94,0.82,1};colors.TitleBgActive={0.82,0.90,0.73,1}
        colors.ScrollbarBg={0.93,0.95,0.90,1};colors.ScrollbarGrab={0.58,0.67,0.47,1};colors.ScrollbarGrabHovered={0.42,0.56,0.29,1}
        colors.TableBorderLight={0.75,0.82,0.66,1};colors.TableRowBgAlt={0.83,0.90,0.75,0.4};colors.TextSelectedBg={0.43,0.66,0.23,0.3}
    end
    local skin=uiSkins.active()
    if skin[1]=='winter'then
        if cfg.themeMode=='dark'then
            colors={WindowBg={0.048,0.067,0.10,1},ChildBg={0.087,0.115,0.166,1},PopupBg={0.11,0.15,0.22,1},
                Border={0.20,0.31,0.43,1},Text={0.94,0.97,1,1},TextDisabled={0.64,0.72,0.84,1},
                Button={0.13,0.20,0.29,1},ButtonHovered={0.17,0.31,0.44,1},ButtonActive={0.20,0.39,0.53,1},
                FrameBg={0.10,0.15,0.24,1},FrameBgHovered={0.14,0.25,0.38,1},FrameBgActive={0.21,0.34,0.48,1},
                Header={0.16,0.25,0.38,1},HeaderHovered={0.20,0.37,0.52,1},HeaderActive={0.20,0.43,0.58,1},
                ScrollbarBg={0.06,0.08,0.13,1},ScrollbarGrab={0.22,0.33,0.47,1},ScrollbarGrabHovered={0.34,0.49,0.62,1},
                TableHeaderBg={0.13,0.20,0.29,1},TableBorderStrong={0.20,0.31,0.43,1},TableBorderLight={0.13,0.21,0.33,1},
                TableRowBgAlt={0.13,0.20,0.30,0.5},TextSelectedBg={0.27,0.55,0.77,0.45},
                Separator={0.20,0.31,0.43,1},TitleBg={0.07,0.11,0.17,1},TitleBgActive={0.13,0.22,0.34,1}}
        else
            colors={WindowBg={0.90,0.94,0.98,1},ChildBg={0.96,0.98,1,1},PopupBg={0.97,0.99,1,1},
                Border={0.63,0.75,0.86,1},Text={0.08,0.15,0.25,1},TextDisabled={0.28,0.39,0.53,1},
                Button={0.79,0.88,0.96,1},ButtonHovered={0.69,0.84,0.96,1},ButtonActive={0.61,0.78,0.92,1},
                FrameBg={0.99,1,1,1},FrameBgHovered={0.89,0.95,0.99,1},FrameBgActive={0.81,0.91,0.98,1},
                Header={0.84,0.91,0.97,1},HeaderHovered={0.74,0.87,0.97,1},HeaderActive={0.65,0.82,0.96,1},
                ScrollbarBg={0.90,0.94,0.98,1},ScrollbarGrab={0.54,0.67,0.81,1},ScrollbarGrabHovered={0.43,0.59,0.76,1},
                TableHeaderBg={0.83,0.90,0.97,1},TableBorderStrong={0.63,0.75,0.86,1},TableBorderLight={0.77,0.85,0.93,1},
                TableRowBgAlt={0.80,0.90,0.98,0.56},TextSelectedBg={0.31,0.60,0.83,0.38},
                Separator={0.65,0.78,0.88,1},TitleBg={0.84,0.91,0.97,1},TitleBgActive={0.77,0.88,0.97,1}}
        end
    end
    if skin[1]~='grove'and skin[1]~='winter'then
        local mix=uiSkins.mix
        local dark=cfg.themeMode=='dark'
        local base=dark and skin.base or mix({0.97,0.98,1,1},skin.a,0.10)
        local subtle=mix(base,skin.a,dark and 0.095 or 0.085)
        local raised=mix(base,skin.a,dark and 0.18 or 0.16)
        local hovered=mix(base,skin.a,dark and 0.26 or 0.27)
        local picked=mix(base,skin.a,dark and 0.36 or 0.38)
        local line=mix(base,skin.b,dark and 0.42 or 0.27)
        colors={WindowBg=base,ChildBg=subtle,PopupBg=raised,Border=line,
            Text=dark and {0.955,0.97,1,1}or{0.08,0.12,0.18,1},TextDisabled=dark and {0.68,0.74,0.82,1}or{0.30,0.37,0.45,1},
            Button=raised,ButtonHovered=hovered,ButtonActive=picked,FrameBg=subtle,FrameBgHovered=raised,FrameBgActive=hovered,
            Header=raised,HeaderHovered=hovered,HeaderActive=picked,ScrollbarBg=base,ScrollbarGrab=hovered,ScrollbarGrabHovered=picked,
            TableHeaderBg=raised,TableBorderStrong=line,TableBorderLight=subtle,TableRowBgAlt=subtle,TextSelectedBg=picked,
            Separator=line,TitleBg=subtle,TitleBgActive=raised}
    end
    if skin[1]=='atlas' and cfg.themeMode=='dark'then
        st.WindowRounding=3;st.ChildRounding=0;st.FrameRounding=2;st.GrabRounding=2;st.WindowPadding=imgui.ImVec2(14,10);st.ItemSpacing=imgui.ImVec2(10,8);st.FramePadding=imgui.ImVec2(10,7)
        colors={WindowBg={.105,.105,.10,1},ChildBg={.13,.13,.12,1},PopupBg={.18,.17,.15,1},Border={.34,.30,.26,1},Text={.96,.94,.88,1},TextDisabled={.72,.69,.64,1},Button={.21,.20,.18,1},ButtonHovered={.38,.26,.14,1},ButtonActive={.54,.32,.12,1},FrameBg={.18,.17,.16,1},FrameBgHovered={.24,.21,.17,1},FrameBgActive={.32,.24,.17,1},Header={.26,.22,.18,1},HeaderHovered={.40,.29,.16,1},HeaderActive={.51,.32,.13,1},ScrollbarBg={.12,.12,.11,1},ScrollbarGrab={.41,.33,.25,1},ScrollbarGrabHovered={.68,.43,.19,1},TableHeaderBg={.23,.21,.19,1},TableBorderStrong={.34,.30,.26,1},TableBorderLight={.23,.22,.20,1},TableRowBgAlt={.17,.16,.14,1},TextSelectedBg={.65,.40,.17,.8},Separator={.36,.32,.29,1},TitleBg={.13,.13,.12,1},TitleBgActive={.27,.20,.15,1}}
    end
    if skin[1]=='trader' and cfg.themeMode=='dark'then
        st.WindowRounding=10;st.ChildRounding=8;st.FrameRounding=6;st.GrabRounding=5
        st.WindowPadding=imgui.ImVec2(12,10);st.ItemSpacing=imgui.ImVec2(8,7);st.FramePadding=imgui.ImVec2(9,5);st.ChildBorderSize=0;st.ScrollbarSize=8
        colors={WindowBg={.075,.082,.071,1},ChildBg={.09,.10,.086,1},PopupBg={.13,.15,.11,1},Border={.22,.25,.18,1},Text={.93,.94,.90,1},TextDisabled={.64,.68,.60,1},Button={.14,.16,.12,1},ButtonHovered={.23,.27,.14,1},ButtonActive={.34,.41,.17,1},FrameBg={.105,.115,.092,1},FrameBgHovered={.16,.20,.12,1},FrameBgActive={.24,.29,.17,1},Header={.15,.17,.12,1},HeaderHovered={.23,.27,.14,1},HeaderActive={.35,.42,.16,1},ScrollbarBg={.075,.082,.071,1},ScrollbarGrab={.25,.29,.18,1},ScrollbarGrabHovered={.48,.55,.25,1},TableHeaderBg={.13,.15,.10,1},TableBorderStrong={.22,.25,.17,1},TableBorderLight={.15,.17,.12,1},TableRowBgAlt={.106,.12,.091,1},TextSelectedBg={.42,.50,.19,.7},Separator={.20,.23,.16,1},TitleBg={.075,.082,.071,1},TitleBgActive={.13,.15,.10,1}}
    end
    for name,rgba in pairs(colors)do
        local ok,index=pcall(function()return imgui.Col[name]end)
        if ok and index then st.Colors[index]=imgui.ImVec4(unpack(rgba))end
    end
    for _,name in ipairs({'CheckMark','SliderGrab','SliderGrabActive','PlotLines','PlotHistogram','NavHighlight'})do
        local ok,index=pcall(function()return imgui.Col[name]end)
        if ok and index then st.Colors[index]=accent end
    end
end
local function selectTheme(mode)
    if mode~='dark'and mode~='light'then return false end
    cfg.themeMode=mode;themeDirty=true
    if host and host.setTheme then host:setTheme(mode)end
    return save()
end
local function clockSeconds()
    return type(getGameTimer)=='function'and getGameTimer()/1000 or os.clock()
end
local function pulseAlpha()
    if not cfg.animation then return 1 end
    return 0.76+0.24*(0.5+0.5*math.sin(clockSeconds()*1.8))
end
local function drawHero(compact)
    local skin=uiSkins.active()
    if skin[1]~='grove'then
        local v2,v4=imgui.ImVec2,imgui.ImVec4
        local pos=imgui.GetCursorScreenPos()
        local w=math.max(120,imgui.GetContentRegionAvail().x)
        local h=compact and 107 or 123
        local draw=imgui.GetWindowDrawList()
        local function c(r,g,b,a)return imgui.GetColorU32Vec4(v4(r,g,b,a or 1))end
        local function xy(x,y)return v2(pos.x+x,pos.y+y)end
        local function fill(x,y,x2,y2,color,round)
            if x2>x and y2>y then draw:AddRectFilled(xy(x,y),xy(x2,y2),color,round or 0)end
        end
        local motif=skin[6]
        local mix,v=uiSkins.mix,uiSkins.vec
        local function color(a)return imgui.GetColorU32Vec4(v(a))end
        fill(0,0,w,h,color(skin.base),10)
        draw:AddRectFilledMultiColor(xy(7,7),xy(w-7,h-7),color(mix(skin.base,skin.b,0.10)),
            color(mix(skin.base,skin.b,0.56)),color(mix(skin.base,skin.a,0.22)),color(skin.base))
        local tick=cfg.animation and clockSeconds()or 0
        if cfg.artwork and motif=='snow'then
            local right=math.max(246,w*0.52)
            if right<w-45 then
                local block=math.max(15,(w-right-15)/14)
                for i=0,13 do
                    local xx=right+i*block
                    local bh=15+(i*17%42)
                    local yy=h-9-bh
                    fill(xx,yy,math.min(w-9,xx+block-3),h-8,c(0.055,0.105,0.20,0.94),2)
                    fill(xx,yy,math.min(w-9,xx+block-3),yy+2,c(0.72,0.90,1,0.65))
                    if block>17 then
                        for row=1,math.floor(bh/12)-1 do
                            if ((i+row)%3)~=0 then fill(xx+5,yy+row*10,xx+8,yy+row*10+3,c(1,0.66,0.31,0.65))end
                        end
                    end
                end
                for j=1,25 do
                    local xx=right+((j*57)%math.max(10,w-right-18))
                    local yy=27+((j*31+tick*(3+j%5))%(h-39))
                    local size=(j%7==0)and 2 or 1
                    fill(xx,yy,xx+size,yy+size,c(0.83,0.94,1,0.55),1)
                end
            end
            local bulbs=math.min(23,math.max(3,math.floor(w/43)))
            local priorX,priorY
            local colors={{1,.52,.61},{.49,.87,1},{1,.76,.40},{.58,1,.78}}
            for i=0,bulbs do
                local x=13+(w-26)*i/bulbs
                local y=10+6*math.sin(i/bulbs*math.pi)
                if priorX and draw.AddLine then draw:AddLine(xy(priorX,priorY),xy(x,y),c(0.43,0.59,0.73,0.67),1)end
                priorX,priorY=x,y
                local col=colors[i%4+1];local glow=cfg.animation and(0.85+0.15*math.sin(tick*1.1+i*0.59))or 1
                fill(x-5,y+1,x+5,y+12,c(col[1],col[2],col[3],0.17),4)
                fill(x-2,y+3,x+2,y+9,c(col[1],col[2],col[3],glow),2)
            end
        end
        if cfg.artwork and motif~='snow'and motif~='minimal'and w>=355 then
            local start=math.max(275,w*.51)
            if start<w-15 then
                local rw=w-start-15
                for i=1,19 do
                    local xx=start+(rw-7)*(i-1)/18
                    local yy=23+(i*29)%62
                    local a,b=skin.a,skin.b
                    local tone=(i%2==0)and a or b
                    local low=c(tone[1],tone[2],tone[3],0.30)
                    local bright=c(tone[1],tone[2],tone[3],0.62)
                    if motif=='city'or motif=='forest'then
                        local high=13+i*19%56
                        local bw=math.max(3,rw/23)
                        fill(xx,h-9-high,math.min(w-8,xx+bw),h-8,c(.035,.057,.105,.92),2)
                        fill(xx,h-9-high,math.min(w-8,xx+bw),h-7-high,bright,1)
                        if motif=='forest'and draw.AddLine then
                            draw:AddLine(xy(xx,h-9-high),xy(math.min(w-8,xx+bw),h-2-high*.59),low,1)
                        elseif bw>=8 then fill(xx+3,h-3-high*.62,xx+5,h+1-high*.62,bright,1)end
                    elseif motif=='waves'and draw.AddLine and i<19 then
                        for j=1,4 do
                            local x2=start+(rw-7)*i/18
                            local y=30+j*12+8*math.sin(i*.55+j*.9+tick*.32)
                            local y2=30+j*12+8*math.sin((i+1)*.55+j*.9+tick*.32)
                            draw:AddLine(xy(xx,y),xy(x2,y2),j==2 and bright or low,1.4)
                        end
                    elseif motif=='grid'then
                        fill(xx,30,xx+1,h-12,low)
                        if i<19 then fill(xx,yy,math.min(w-8,xx+13),yy+2,bright,1)end
                    elseif motif=='crystal'and draw.AddLine then
                        draw:AddLine(xy(xx,70+i%3*9),xy(math.min(w-8,xx+17),26+i%4*6),low,2)
                    elseif motif=='petals'then
                        local px=math.min(w-10,xx+6*math.sin(tick*.8+i))
                        fill(px,yy,px+5,yy+3,bright,2)
                    else
                        local sz=i%5==0 and 3 or 1.4
                        fill(xx,yy,xx+sz,yy+sz,bright,1)
                        if sz==3 and draw.AddLine then
                            draw:AddLine(xy(xx-2,yy+1.5),xy(xx+5,yy+1.5),low,1)
                            draw:AddLine(xy(xx+1.5,yy-2),xy(xx+1.5,yy+5),low,1)
                        end
                    end
                end
            end
        end

        -- Motion stays in the artwork area; text, controls and mouse targets never move.
        if cfg.artwork and cfg.animation and w>=355 and (skin[1]=='winter'or skin[1]=='vice'or skin[1]=='aurora'or skin[1]=='lava')then
            local left=math.max(271,w*.52)
            local span=w-left-18
            if span>=54 then
                local which=skin[1]
                if which=='winter'then
                    for j=1,26 do
                        local z=j%3+1
                        local xx=left+((j*73 + tick*(4+z*1.9))%span)
                        local yy=24+((j*41+tick*(10+z*7))%(h-37))
                        local alpha=.34+z*.16
                        fill(xx-z*.42,yy,xx+z*.68,yy+z*1.21,c(.79,.92,1,alpha),2)
                        if z==3 and draw.AddLine then draw:AddLine(xy(xx-2,yy+1),xy(xx+3,yy+1),c(.61,.85,1,.48),1)end
                    end
                elseif which=='lava'then
                    for j=1,29 do
                        local reach=(j*33+tick*(18+j%7*4))%(h-39)
                        local xx=left+((j*73+tick*(2+j%3)+6*math.sin(j+tick))%span)
                        local yy=h-11-reach
                        local warm=j%3
                        local flicker=.36+.38*(1-reach/(h-39))+.13*math.sin(tick*3+j)
                        if draw.AddLine then draw:AddLine(xy(xx,yy),xy(math.min(w-9,xx+2),math.min(h-6,yy+4+warm)),c(1,.27+warm*.17,.07,flicker*.53),1)end
                        fill(xx,yy,xx+1.5+warm,yy+2+warm*.5,c(1,.38+warm*.20,.16,flicker),2)
                    end
                elseif draw.AddLine then
                    local ribbons=which=='aurora'and 4 or 3
                    for band=1,ribbons do
                        local accentBand=band%2==0 and skin.a or skin.b
                        local rr,gg,bb=accentBand[1],accentBand[2],accentBand[3]
                        local soft=c(rr,gg,bb,which=='aurora'and .19 or .24)
                        local bright=c(rr,gg,bb,which=='aurora'and .72 or .89)
                        local prevx,prevy
                        for j=0,13 do
                            local xx=left+span*j/13
                            local yy=33+band*9+math.sin(j*.37+tick*(which=='aurora'and 1.05 or 1.75)+band*.82)*(which=='aurora'and 13 or 10)
                            if prevx then
                                draw:AddLine(xy(prevx,prevy),xy(xx,yy),soft,which=='aurora'and 8 or 5)
                                draw:AddLine(xy(prevx,prevy),xy(xx,yy),bright,1.4)
                            end
                            prevx,prevy=xx,yy
                        end
                    end
                    for j=1,8 do
                        local xx=left+((j*61+tick*(which=='vice'and 31 or 9))%span)
                        local yy=29+(j*17)%46
                        local tone=j%2==0 and skin.a or skin.b
                        fill(xx,yy,math.min(w-8,xx+5),yy+2,c(tone[1],tone[2],tone[3],.6),1)
                    end
                end
            end
        end
        local nameFont=w>=360 and (titleFont or headingFont)or headingFont
        if nameFont then imgui.PushFont(nameFont)end
        imgui.SetCursorScreenPos(xy(21,34));imgui.TextColored(v4(.94,.98,1,1),cfg.name)
        if nameFont then imgui.PopFont()end
        imgui.SetCursorScreenPos(xy(22,77));imgui.TextColored(v(mix(skin.a,{1,1,1,1},.17)),(skin[1]=='winter'and'ЗИМНЯЯ СЕРИЯ  /  LOS SANTOS'or skin[2]))
        imgui.SetCursorScreenPos(pos);imgui.Dummy(v2(w,h+6))
        return
    end
    local pos=imgui.GetCursorScreenPos()
    local width=math.max(100,imgui.GetContentRegionAvail().x)
    local height=compact and 148 or 170
    local draw=imgui.GetWindowDrawList()
    local edge=imgui.ImVec2(pos.x+width,pos.y+height)
    draw:AddRectFilled(pos,edge,imgui.GetColorU32Vec4(cfg.themeMode=='dark'and imgui.ImVec4(0.075,0.085,0.065,1)or imgui.ImVec4(0.89,0.94,0.82,1)),10)
    if cfg.artwork and artwork then
        draw:AddImage(artwork,pos,edge,imgui.ImVec2(0,0.26),imgui.ImVec2(1,0.74),imgui.GetColorU32Vec4(imgui.ImVec4(1,1,1,1)))
        draw:AddRectFilledMultiColor(pos,edge,
            imgui.GetColorU32Vec4((cfg.themeMode=='dark'and imgui.ImVec4(0.01,0.04,0.02,0.35)or imgui.ImVec4(0.94,0.99,1,0.35))),
            imgui.GetColorU32Vec4((cfg.themeMode=='dark'and imgui.ImVec4(0.01,0.04,0.02,0.35)or imgui.ImVec4(0.94,0.99,1,0.35))),
            imgui.GetColorU32Vec4((cfg.themeMode=='dark'and imgui.ImVec4(0.01,0.04,0.02,0.04)or imgui.ImVec4(0.94,0.99,1,0.04))),
            imgui.GetColorU32Vec4((cfg.themeMode=='dark'and imgui.ImVec4(0.01,0.04,0.02,0.04)or imgui.ImVec4(0.94,0.99,1,0.04))))
    end
    local chosenFont=titleFont or headingFont
    if chosenFont then imgui.PushFont(chosenFont)end
    local nameSize=imgui.CalcTextSize(cfg.name)
    local x=pos.x+math.max(12,(width-nameSize.x)/2)
    local y=pos.y+math.floor((height-nameSize.y)/2)-9
    draw:AddRectFilled(imgui.ImVec2(x-18,y-6),imgui.ImVec2(x+nameSize.x+18,y+nameSize.y+6),imgui.GetColorU32Vec4((cfg.themeMode=='dark'and imgui.ImVec4(0.035,0.05,0.025,0.86)or imgui.ImVec4(0.95,0.99,1,0.91))),10)
    imgui.SetCursorScreenPos(imgui.ImVec2(x,y));imgui.TextColored((cfg.themeMode=='dark'and imgui.ImVec4(0.93,0.98,0.95,1)or imgui.ImVec4(0.04,0.12,0.17,1)),cfg.name)
    if chosenFont then imgui.PopFont()end
    imgui.SetCursorScreenPos(imgui.ImVec2(x,y+nameSize.y+4));imgui.TextColored(imgui.ImVec4(0.65,0.94,0.40,1),'GROVE STREET / LOS SANTOS')
    imgui.SetCursorScreenPos(pos);imgui.Dummy(imgui.ImVec2(width,height+6))
end
local function badge(text,good)
    local col=good and imgui.ImVec4(0.40,0.87,0.68,1)or quiet
    local pos=imgui.GetCursorScreenPos();local size=imgui.CalcTextSize(text)
    imgui.GetWindowDrawList():AddRectFilled(pos,imgui.ImVec2(pos.x+size.x+20,pos.y+size.y+10),imgui.GetColorU32Vec4(imgui.ImVec4(col.x,col.y,col.z,0.09)),5)
    imgui.SetCursorScreenPos(imgui.ImVec2(pos.x+10,pos.y+5));imgui.TextColored(col,text)
    imgui.SetCursorScreenPos(pos);imgui.Dummy(imgui.ImVec2(size.x+20,size.y+12))
end
imgui.OnInitialize(function()
    boot:record('gui-init','Initializing fonts, artwork and theme')
    local io=imgui.GetIO()
    local fontDir=(os.getenv('WINDIR')or'C:/Windows')..'/Fonts/'
    local function fontFile(primary,fallback)
        local path=fontDir..primary
        return doesFileExist(path)and path or fontDir..fallback
    end
    local regular=fontFile('segoeui.ttf','tahoma.ttf')
    local bold=fontFile('segoeuib.ttf','tahomabd.ttf')
    if not doesFileExist(bold)then bold=regular end
    local medium=fontFile('seguisb.ttf','tahomabd.ttf')
    if not doesFileExist(medium)then medium=bold end
    if doesFileExist(regular)then
        local ranges=io.Fonts:GetGlyphRangesCyrillic()
        local bodyFont=io.Fonts:AddFontFromFileTTF(regular,18,nil,ranges)
        uiSkins.winterReadingFont=bodyFont
        if bodyFont then io.FontDefault=bodyFont end
        -- Merge icons into the same deterministic default font used by all panels.
        local iconsAvailable,icons=pcall(require,'fAwesome6')
        if bodyFont and iconsAvailable then
            local ok,err=pcall(function()
                local config=imgui.ImFontConfig();config.MergeMode=true
                rootIconRanges=imgui.new.ImWchar[3](icons.min_range,icons.max_range,0)
                io.Fonts:AddFontFromMemoryCompressedBase85TTF(icons.get_font_data_base85('solid'),14,config,rootIconRanges)
            end)
            if not ok then log('Значки недоступны: '..tostring(err))end
        end
        headingFont=io.Fonts:AddFontFromFileTTF(bold,23,nil,ranges)
        titleFont=io.Fonts:AddFontFromFileTTF(bold,36,nil,ranges)
        uiSkins.winterNavFont=io.Fonts:AddFontFromFileTTF(bold,20,nil,ranges)
        uiSkins.winterSmallFont=io.Fonts:AddFontFromFileTTF(medium,17,nil,ranges)
        uiSkins.winterTitleFont=io.Fonts:AddFontFromFileTTF(bold,30,nil,ranges)
    end
    if imgui.CreateTextureFromFile~=nil and doesFileExist(artPath)then
        local ok,texture=pcall(imgui.CreateTextureFromFile,artPath)
        if ok and texture then artwork=texture else log('Фон недоступен; используется однотонная тема.')end
    end
    theme();initialized=true
    boot:record('gui-ready','GUI initialization completed')
end)
local function section(title,description)
    if uiSkins.reliefText then
        uiSkins.reliefText(title,imgui.GetStyle().Colors[imgui.Col.Text],headingFont,nil,2)
    else
        if headingFont then imgui.PushFont(headingFont)end
        imgui.TextWrapped(title)
        if headingFont then imgui.PopFont()end
    end
    imgui.Spacing();imgui.Separator()
    imgui.TextWrapped(description);imgui.Spacing()
end
local function drawModule(m)
    local item=host and host.items[m.id];if item and item.error then m.error=item.error end
    local hasPanel=item and item.frames and #item.frames>0
    local words=({
      ['auto-spawn']={'Место появления при входе','Выбирает сохранённую точку при следующем входе. Сейчас персонажа не переносит. Без выбранной точки место выбираешь сам в игре.'},
      ['craft-counter']={'Сколько крафтов получилось','Когда счётчик работает, он записывает попытки, удачи, неудачи и известные расходы. Сам не крафтит. Начни крафт в игре, потом открой историю результатов.'},
      ['battlepass-helper']={'Задания боевого пропуска','Показывает задания и прогресс, если модуль подключён. Задания проходишь сам.'}
    })[m.id]
    section(words and words[1]or m.title,words and words[2]or m.desc)
    local live=findModule(m)~=nil
    local desired=cfg.enabled[m.id]~=false
    local available=imgui.ImVec4(.50,.91,.68,1)
    if not host or (not item and not doesFileExist(moduleRoot..m.id..'.lua'))then
      imgui.TextColored(quiet,'Недоступно: файлы модуля не найдены')
      imgui.TextWrapped('Без файлов кнопка не запустит модуль. Этот раздел пока показывает только подсказку.')
      return
    end
    local stateText=live and 'Сейчас работает' or desired and 'Сейчас не работает' or 'Сейчас выключено'
    imgui.TextColored(live and available or quiet,stateText)
    if imgui.Button(desired and ('Выключить##'..m.id)or ('Включить##'..m.id),imgui.ImVec2(155,38))then
        local requested=not desired
        defer(function()
            local was=cfg.enabled[m.id]
            cfg.enabled[m.id]=requested
            if not save() and settingsDirty then
                cfg.enabled[m.id]=was
                feedback='Не удалось сохранить переключатель.'
                return
            end
            if requested and item and not findModule(m)then
                local ok,started=pcall(startModule,m)
                if ok and started and findModule(m)then feedback='Модуль включён.';return end
            end
            feedback=requested and 'Запуск выбран. Перезапусти игру, чтобы подключить модуль.'or 'Выключение сохранено. Применится после перезапуска игры.'
        end)
    end
    if live~=desired then
        imgui.TextWrapped(desired and 'Желаемое состояние: включено. Если не запустился, перезапусти игру.'or 'Желаемое состояние: выключено. Этот модуль остановится после перезапуска игры.')
    end
    if m.error and desired and not live then imgui.TextWrapped('Модуль не запустился. Открой настройки и сохрани диагностику, если ошибка повторится.')end
    imgui.Separator()
    if not live then return end
    if m.id=='auto-spawn'and item and item.env and item.env.SHVA_HostSpawnSettings then
        local state=item.env.SHVA_HostSpawnSettings()
        imgui.TextColored(accent,'Точка следующего появления')
        imgui.TextWrapped(state.target~=''and state.target or 'Не выбрана — автоспавн выключен')
        local delay=imgui.new.int(state.delay)
        if imgui.SliderInt('Пауза перед выбором, сек.',delay,0,30)then
            local value=delay[0];defer(function()
                local ok,err=item.env.SHVA_HostSetSpawnSettings(nil,value)
                feedback=ok and'Задержка спавна сохранена.'or tostring(err)
            end)
        end
        imgui.TextWrapped('Настройка применяется при следующем выборе места в игре. Эти кнопки не перемещают персонажа сейчас.')
        if #state.points==0 then
            imgui.TextWrapped('Список мест ещё не получен от игры. При следующем входе открой выбор спавна; места появятся здесь автоматически.')
        end
        for index,point in ipairs(state.points)do
            if imgui.Button(point..'##spawnPoint'..index,imgui.ImVec2(-1,34))then
                local target=point;defer(function()
                    local ok,err=item.env.SHVA_HostSetSpawnSettings(target,nil)
                    feedback=ok and'Место следующего спавна сохранено.'or tostring(err)
                end)
            end
        end
        if state.target~=''and imgui.Button('Выключить автоспавн')then defer(function()
            local ok,err=item.env.SHVA_HostSetSpawnSettings('',nil)
            feedback=ok and'Автоспавн выключен.'or tostring(err)
        end)end
        imgui.Separator()
    end
    if m.id=='inventory-plus'then
        local features={{'Поиск предметов','Лавки, шкафы, склады, багажник'},{'Сортировка','Предметы в алфавитном порядке'},{'Забрать всё','Поддерживаемые хранилища, кроме лавок'},{'MAX и «Итого»','Количество и стоимость в окнах покупки'}}
        local width=imgui.GetContentRegionAvail().x
        local columns=width>=500 and 2 or 1
        for i,item in ipairs(features)do
            imgui.BeginChild('##feature'..i,imgui.ImVec2((width-(columns-1)*12)/columns,88),true,imgui.WindowFlags.NoScrollbar)
            imgui.TextColored(accent,item[1]);imgui.TextWrapped(item[2]);imgui.EndChild()
            if i%columns~=0 and i<#features then imgui.SameLine()end
        end
        imgui.Spacing()
    end
    if m.id=='inventory-plus'then
        local plates=imgui.new.bool(cfg.inventoryNames)
        if imgui.Checkbox('Названия над иконками предметов',plates)then
            cfg.inventoryNames=plates[0];save()
            defer(function()
                if host and host.setInventoryNamePlates then
                    local ok,err=host:setInventoryNamePlates(cfg.inventoryNames)
                    feedback=ok and(cfg.inventoryNames and'Названия над предметами включены.'or'Названия над предметами скрыты.')or tostring(err)
                end
            end)
        end
        imgui.TextWrapped('Выключено по умолчанию. Поиск и сортировка продолжают работать; обычная подсказка игры при наведении сохраняется.')
    elseif m.id=='dialog-plus'then
        local examples={{'Номера в списках','В игровых окнах пункты получают номера. Это помогает быстро выбрать нужную строку.'},
            {'Выбор клавишами 1–0','1–9 выбирают строки 1–9, клавиша 0 — строку 10. Повторное нажатие подтверждает выбор.'},
            {'Кнопка MAX','В поддерживаемом окне количества MAX подставляет доступное количество.'}}
        local available=imgui.GetContentRegionAvail().x
        local columns=available>=720 and 3 or 1
        for index,example in ipairs(examples)do
            local width=(available-(columns-1)*12)/columns
            local height=columns==3 and 152 or 88
            local pos=imgui.GetCursorScreenPos()
            imgui.GetWindowDrawList():AddRectFilled(imgui.ImVec2(pos.x+3,pos.y+4),imgui.ImVec2(pos.x+width+3,pos.y+height+4),imgui.GetColorU32Vec4(imgui.ImVec4(0.28,0.50,0.58,0.10)),10)
            imgui.PushStyleColor(imgui.Col.ChildBg,(cfg.themeMode=='dark'and imgui.ImVec4(0.075,0.085,0.078,1)or imgui.ImVec4(0.98,0.99,0.96,1)))
            imgui.BeginChild('##dialogGuide'..index,imgui.ImVec2(width,height),true,imgui.WindowFlags.NoScrollbar)
            imgui.TextColored(accent,example[1]);imgui.TextWrapped(example[2]);imgui.EndChild();imgui.PopStyleColor()
            if index%columns~=0 then imgui.SameLine()end
        end
        imgui.TextWrapped('Проверка: закрой помощник и открой обычное игровое окно со списком. Этот инструмент изменяет такие окна, а не открывает отдельный чат.')
    end
    imgui.Spacing()
    for _,action in ipairs(m.actions) do
        if imgui.Button(action[1],imgui.ImVec2(260,35)) then local command=action[2];defer(function()runAction(m,command)end) end
    end
    imgui.Spacing();imgui.Separator()
    if live and host then
        local drawn,err=host:draw(m.id)
        if err then m.error=err;imgui.TextWrapped('Панель остановлена: '..tostring(err))
        elseif not drawn and m.id~='dialog-plus'and m.id~='inventory-plus'then imgui.TextWrapped('Этот модуль работает прямо в игровых окнах; отдельная панель ему не нужна.')end
    end
end

-- SHEVA winter illustration set; visual layer only.
local winterArt={}
do
 local V,Q=imgui.ImVec2,imgui.ImVec4
 local function color(r,g,b,a)return imgui.GetColorU32Vec4(Q(r,g,b,a))end
 local artDir=getWorkingDirectory()..'/config/Cripto_Shewa/winter-scenes-v1/'
 local images={}
 local entries={
  [0]={'grove','Обзор','Статус модулей, сервер и горячая клавиша','ГЛАВНОЕ МЕНЮ'},
  [1]={'gear','ИНВЕНТАРЬ','Поиск вещей и снаряжения','СКЛАД  /  ЛОС-САНТОС'},
  [2]={'cases','КЕЙСЫ','Ларцы, призы и история','ЗИМНИЙ СКЛАД'},
  [3]={'pass','Боевой пропуск','Задания, уровни и прогресс','ЗАДАНИЯ  /  ПРОГРЕСС'},
  [5]={'dialogs','Игровые окна','Клавиши и подсказки в диалогах','УПРАВЛЕНИЕ  /  ДИАЛОГИ'},
  [6]={'craft','История крафта','Твои предметы, удачи, неудачи и время','МАСТЕРСКАЯ  /  КРАФТ'},
  [7]={'spawn','Место появления','Куда попадёт персонаж при входе','КАРТА  /  СЛЕДУЮЩИЙ ВХОД'},
  [8]={'market','Средние цены','Скупка и продажа по выбранному серверу','РЫНОК  /  ЦЕНЫ'},
  [9]={'market','Мои сеты','Сохранённые списки предметов','РЫНОК  /  СПИСКИ'},
  [10]={'settings','Настройки','Тема, горячая клавиша и модули','BROOKS HELPER  /  ОФОРМЛЕНИЕ'},
  [11]={'servers','Серверы и очереди','Онлайн и очереди по серверам','ARIZONA RP  /  СЕРВЕРЫ'},
  [12]={'archive','История цен','Средние цены по дням, а не твои сделки','РЫНОК  /  ИСТОРИЯ'},
  [13]={'payday','Пейдей','Зарплата, награды и ларцы','PAYDAY  /  ЛОС-САНТОС'},
  [14]={'craft','Шахта','Что добыл, сколько осталось и сколько можно выручить','ПОДРАБОТКИ'},
  [15]={'market','Ферма льна и хлопка','Что собрал, сколько продал и почём','ПОДРАБОТКИ'},
  [16]={'gear','Мои вещи','Что лежало в твоих шкафах и багажниках при последнем сохранении','ЛИЧНЫЙ ЦЕНТР'},
  [17]={'craft','BROOKS Tools','Десять инструментов для вещей, работы и наград','TESLA DRIVE  /  ЛИЧНЫЙ ЦЕНТР'},
  [18]={'market','АвтоБазар','Средние цены, сравнение и история предложений','TESLA DRIVE  /  АВТОБАЗАР'},
  [19]={'payday','Статистика дня','Подтверждённые доходы, ежедневные цели и сводка','TESLA DRIVE  /  СТАТИСТИКА'},
  [20]={'market','Сканер лавок','Средние цены, сравнение, популярные и история','TESLA DRIVE  /  РЫНОК'}
 }
 local tints={
  [0]={.55,.86,1},[1]={.54,1,.87},[2]={.81,.66,1},[3]={.95,.75,.38},[4]={.42,.99,.62},
  [5]={.54,.8,1},[6]={1,.68,.37},[7]={.65,.84,1},[8]={.99,.75,.43},[9]={.67,.84,1},
  [10]={.75,.8,1},[11]={.59,.83,1},[12]={.98,.8,.57},[13]={1,.56,.69},[14]={1,.79,.47},[15]={.50,.95,.69}
 }
 function winterArt.enabled()
  return cfg.artwork and uiSkins.active()[1]=='winter'
 end
 local function texture(key)
  local t=images[key]
  if t==nil then
   t=false
   if imgui.CreateTextureFromFile and doesFileExist(artDir..key..'.jpg')then
    local ok,v=pcall(imgui.CreateTextureFromFile,artDir..key..'.jpg')
    if ok and v then t=v end
   end
   if not t then log('Winter illustration unavailable: '..key)end
   images[key]=t
  end
  return t
 end
 function winterArt.paint(key,w,h,kind,tint,active)
  local p=imgui.GetCursorScreenPos()
  local d=imgui.GetWindowDrawList()
  local function xy(x,y)return V(p.x+x,p.y+y)end
  local function rect(x,y,x2,y2,c,round)d:AddRectFilled(xy(x,y),xy(x2,y2),c,round or 0)end
  local r,g,b=tint[1],tint[2],tint[3]
  local rad=kind=='nav'and 8 or 11
  rect(1,3,w,h+3,color(0,.02,.055,.92),rad)
  rect(0,0,w,h,color(.059,.102,.17,1),rad)
  local tex=texture(key)
  if tex then
   -- Assets are 16:9. Crop with preserved proportions, keeping the subject in view.
   local ratio=w/math.max(1,h);local source=16/9
   local du,dv=math.min(1,ratio/source),math.min(1,source/ratio)
   local x=(1-du)*.60;local y=(1-dv)*(kind=='nav'and .54 or .55)
   d:AddImageRounded(tex,p,xy(w,h),V(x,y),V(x+du,y+dv),color(1,1,1,1),rad,15)
  end
  -- Maintain contrast where the live text sits without hiding the picture on the right.
  local left=color(.025,.05,.105,kind=='nav'and .92 or .91)
  local right=color(.025,.05,.105,kind=='nav'and .53 or .04)
  local bottom=color(.025,.05,.105,kind=='card'and .94 or .30)
  if kind=='nav'then
   local middle=color(.025,.05,.105,.89)
   d:AddRectFilledMultiColor(xy(1,1),xy(w*.64,h-1),left,middle,middle,left)
   d:AddRectFilledMultiColor(xy(w*.64,1),xy(w-1,h-1),middle,right,right,middle)
  else d:AddRectFilledMultiColor(xy(1,1),xy(w-1,h-1),left,right,right,left)end
  if kind=='card'then
   local clear=color(.025,.05,.105,0)
   d:AddRectFilledMultiColor(xy(1,h*.36),xy(w-1,h-1),clear,clear,bottom,bottom)
  end
  if kind=='hero'and cfg.animation then
   local clock=clockSeconds()
   for i=1,18 do
    local q=i%3+1;local x=w*.51+((i*43+clock*(q+3))%(w*.47));local y=9+((i*29+clock*(9+q*7))%(h-20))
    rect(x,y,x+q*.75,y+q*.75,color(.8,.94,1,.20+q*.14),2)
   end
  end
  d:AddRect(xy(0,0),xy(w,h),color(r,g,b,active and 1 or .43),rad,15,active and 2 or 1)
  d:AddLine(xy(9,2),xy(w-9,2),color(r,g,b,active and .9 or .45),1)
  return p,d
 end
 local function at(p,x,y,txt,col,font)
  imgui.SetCursorScreenPos(V(p.x+x,p.y+y))
  if font then imgui.PushFont(font)end
  imgui.TextColored(col,txt)
  if font then imgui.PopFont()end
 end
 local function lineHeight(text,font,width)
  if font then imgui.PushFont(font)end
  local size=imgui.CalcTextSize(text,nil,false,math.max(30,width))
  if font then imgui.PopFont()end
  return math.max(20,size.y)
 end
 local function inkAt(p,x,y,room,label,col,font)
  imgui.SetCursorScreenPos(V(p.x+x,p.y+y))
  imgui.PushTextWrapPos(imgui.GetCursorPosX()+math.max(30,room))
  at(p,x,y,label,col,font)
  imgui.PopTextWrapPos()
 end
 local function palette()
  local p=uiSkins.active();local light=cfg.themeMode=='light'
  local base=light and {.95,.965,.99,1}or uiSkins.mix(p.base,{.18,.21,.26,1},.23)
  local panel=light and {.985,.99,1,1}or uiSkins.mix(p.base,{.038,.047,.070,1},.28)
  local edge=uiSkins.mix(base,p.a,light and .36 or .32)
  local mark=light and uiSkins.mix(p.a,p.base,.73)or uiSkins.mix(p.a,{1,1,1,1},.10)
  local selected=uiSkins.mix(base,p.a,light and .22 or .20)
  local function u(v)return color(v[1],v[2],v[3],1)end
  return {base=u(base),panel=u(panel),edge=u(edge),icon=u(mark),selected=u(selected),
   ink=light and Q(.075,.115,.175,1)or Q(.98,.988,1,1),muted=light and Q(.24,.30,.39,1)or Q(.80,.86,.93,1)}
 end
 local function symbol(d,x,y,id,ink)
  local function line(x1,y1,x2,y2)d:AddLine(V(x+x1,y+y1),V(x+x2,y+y2),ink,1.7)end
  local function dot(x1,y1,r)d:AddCircleFilled(V(x+x1,y+y1),r,ink,12)end
  if id==0 then
   line(0,7,8,0);line(8,0,16,7);line(3,6,3,16);line(13,6,13,16);line(3,16,13,16);line(8,11,8,16)
  elseif id==13 then
   d:AddRect(V(x,y+2),V(x+16,y+14),ink,3,15,1.5);line(2,6,14,6);line(4,10,8,10)
  elseif id==14 or id==6 then
   line(2,15,13,4);line(4,1,13,1);line(13,1,16,4);line(7,1,14,8)
  elseif id==15 then
   line(8,16,8,2);line(8,11,1,7);line(1,7,2,12);line(2,12,8,15);line(8,8,15,4);line(15,4,14,9);line(14,9,8,12)
  elseif id==7 then
   d:AddCircle(V(x+8,y+7),5,ink,16,1.6);dot(8,7,1.6);line(4,10,8,16);line(12,10,8,16)
  elseif id==8 or id==12 then
   line(1,15,1,1);line(1,15,16,15);line(4,11,8,6);line(8,6,11,9);line(11,9,15,3)
  elseif id==11 then
   d:AddRect(V(x+1,y+2),V(x+15,y+7),ink,2,15,1.6)
   d:AddRect(V(x+1,y+9),V(x+15,y+14),ink,2,15,1.6);dot(4,4.5,1);dot(4,11.5,1)
  elseif id==10 then
   d:AddCircle(V(x+8,y+8),6,ink,16,1.7);dot(8,8,2)
   line(8,0,8,2);line(8,14,8,16);line(0,8,2,8);line(14,8,16,8)
  elseif id==3 then
   d:AddRect(V(x+2,y+1),V(x+14,y+15),ink,2,15,1.6);line(5,6,11,6);line(5,10,11,10)
  elseif id==4 then
   line(0,8,8,0);line(8,0,16,8);line(16,8,8,16);line(8,16,0,8);dot(8,8,2)
  else
   d:AddCircle(V(x+8,y+8),7,ink,16,1.6);dot(8,4,1.15);line(8,7,8,12)
  end
 end
 function winterArt.info(label,value,id)
  local p=imgui.GetCursorScreenPos();local w=math.max(100,imgui.GetContentRegionAvail().x)
  local d=imgui.GetWindowDrawList();local skin=palette()
  local detail=tostring(value)
  local two=w<625
  local pad=46
  local split=two and pad or math.min(282,w*.41)
  local function measure(t,room)
   local ok,m=pcall(imgui.CalcTextSize,t,nil,false,math.max(30,room))
   return ok and m and m.y and math.max(20,m.y)or 40
  end
  local a,b=measure(label,(two and w or split)-pad-12),measure(detail,w-split-16)
  local h=(two and a+b+24 or math.max(a,b)+22)
  d:AddRectFilled(p,V(p.x+w,p.y+h),skin.base,8)
  d:AddRect(p,V(p.x+w,p.y+h),skin.edge,8,15,1)
  symbol(d,p.x+15,p.y+12,id or 10,skin.icon)
  imgui.PushTextWrapPos(imgui.GetCursorPosX()+(two and w-10 or split-8))
  at(p,pad,9,label,skin.ink,uiSkins.winterNavFont)
  imgui.PopTextWrapPos()
  imgui.SetCursorScreenPos(V(p.x+split,p.y+(two and a+11 or 10)))
  imgui.PushStyleColor(imgui.Col.Text,skin.muted)
  imgui.TextWrapped(detail)
  imgui.PopStyleColor()
  imgui.SetCursorScreenPos(p);imgui.Dummy(V(w,h))
 end
 function winterArt.metric(label,value,width,index)
  local skin=palette()
  local p=imgui.GetCursorScreenPos();local d=imgui.GetWindowDrawList()
  local id=({10,11,0})[index]
  local h=99
  d:AddRectFilled(p,V(p.x+width,p.y+h),skin.base,9)
  d:AddRect(p,V(p.x+width,p.y+h),skin.edge,9,15,1)
  symbol(d,p.x+14,p.y+15,id,skin.icon)
  imgui.PushClipRect(p,V(p.x+width-8,p.y+h-2),true)
  at(p,40,11,label,skin.muted,uiSkins.winterSmallFont)
  at(p,15,46,value,skin.ink,headingFont)
  imgui.PopClipRect()
  imgui.SetCursorScreenPos(p);imgui.Dummy(V(width,h+3))
 end
  function winterArt.nav(label,id,active)
   if uiSkins.active()[1]=='atlas' and cfg.themeMode=='dark'then return winterArt.atlasNav(label,id,active)end
  local w=math.max(50,imgui.GetContentRegionAvail().x-2)
  local skin=palette()
  local p=imgui.GetCursorScreenPos()
  local d=imgui.GetWindowDrawList()
  local font=uiSkins.winterNavFont
  local room=w-49
  local labelH=lineHeight(label,font,room)
  local h=math.max(39,labelH+16)
  local pressed=imgui.InvisibleButton('##cleanNav'..id,V(w,h+2))
  local itemEnd=imgui.GetCursorScreenPos()
  local hovered=imgui.IsItemHovered()
  if active or hovered then
   d:AddRectFilled(p,V(p.x+w,p.y+h),skin.selected,8)
   d:AddRect(p,V(p.x+w,p.y+h),skin.edge,8,15,1)
  end
  if active then
   d:AddRectFilled(V(p.x+1,p.y+7),V(p.x+4,p.y+h-7),skin.icon,2)
   if winterArt.festive()then
    d:AddLine(V(p.x+37,p.y+h-3),V(p.x+w-10,p.y+h-3),color(.53,.86,1,.60),1)
   end
  end
  symbol(d,p.x+12,p.y+math.floor((h-16)/2),id,skin.icon)
  imgui.PushClipRect(V(p.x+34,p.y+1),V(p.x+w-6,p.y+h-1),true)
  inkAt(p,38,math.floor((h-labelH)/2),room,label,skin.ink,font)
  imgui.PopClipRect()
  imgui.SetCursorScreenPos(itemEnd)
  return pressed
 end

  -- Street Atlas: angular collage, inked paper labels and urban illustration.
  local atlasInk=imgui.ImVec4(.11,.10,.09,1)
  local atlasLight=imgui.ImVec4(.96,.93,.85,1)
  local atlasOrange=imgui.ImVec4(1,.65,.24,1)
  local function paper(d,p,w,h,tone)
   local bg=color(.13,.13,.12,1)
   local c=tone=='orange'and color(.96,.57,.18,1)or tone=='red'and color(.66,.14,.12,1)or color(.86,.83,.75,1)
   d:AddRectFilled(V(p.x+2,p.y+3),V(p.x+w+2,p.y+h+3),color(0,0,0,.6),0)
   d:AddRectFilled(p,V(p.x+w,p.y+h),c,0)
   for i=0,math.floor(w/13)do
    local x=p.x+i*13
    d:AddTriangleFilled(V(x,p.y),V(math.min(x+5,w+p.x),p.y),V(math.min(x+2,w+p.x),p.y+2+(i%3)),bg)
    d:AddTriangleFilled(V(x,p.y+h),V(math.min(x+8,w+p.x),p.y+h),V(math.min(x+3,w+p.x),p.y+h-2-(i%2)),bg)
   end
   for i=1,math.min(42,math.floor(w*h/430))do
    local x=p.x+4+(i*53)%math.max(1,w-8);local y=p.y+4+(i*29)%math.max(1,h-8)
    d:AddLine(V(x,y),V(x+2+i%3,y+.4),color(.10,.08,.06,.10),1)
   end
  end
  local function darkGrain(d,p,w,h)
   d:AddRectFilled(p,V(p.x+w,p.y+h),color(.11,.11,.105,1),0)
   for i=1,math.min(130,math.floor(w*h/480))do
    local x=p.x+2+(i*71)%math.max(1,w-4);local y=p.y+2+(i*37)%math.max(1,h-4)
    d:AddLine(V(x,y),V(x+4+(i%5),y+.8),color(.65,.60,.52,.09),1)
   end
  end
  function winterArt.atlasNav(label,id,active)
   local w=math.max(50,imgui.GetContentRegionAvail().x-2)
   local p=imgui.GetCursorScreenPos();local d=imgui.GetWindowDrawList()
   local font=uiSkins.winterSmallFont or uiSkins.winterNavFont
   local labelH=lineHeight(label,font,w-43);local h=math.max(33,labelH+12)
   local pressed=imgui.InvisibleButton('##atlasNav'..id,V(w,h+2))
   local nextPos=imgui.GetCursorScreenPos()
   local hover=imgui.IsItemHovered()
   if active then paper(d,p,w,h,'orange')
   elseif hover then d:AddRectFilled(p,V(p.x+w,p.y+h),color(.26,.23,.19,1),0)end
   local ink=active and atlasInk or atlasLight
   symbol(d,p.x+9,p.y+math.floor((h-16)/2),id,active and color(.12,.10,.08,1)or color(.93,.90,.83,1))
   imgui.PushClipRect(p,V(p.x+w-4,p.y+h),true)
   inkAt(p,34,math.floor((h-labelH)/2),w-39,label,ink,font)
   imgui.PopClipRect()
   imgui.SetCursorScreenPos(nextPos)
   return pressed
  end
  function winterArt.atlasLogo()
   local w=imgui.GetContentRegionAvail().x;local h=95
   local p=imgui.GetCursorScreenPos();local d=imgui.GetWindowDrawList()
   darkGrain(d,p,w,h)
   at(p,8,4,'BROOKS',atlasLight,uiSkins.winterTitleFont)
   at(p,8,35,'HELPER',atlasLight,uiSkins.winterTitleFont)
   local x,y=p.x+w-40,p.y+23;local o=color(1,.65,.24,1)
   d:AddLine(V(x-15,y+8),V(x-10,y-7),o,3);d:AddLine(V(x-10,y-7),V(x,y+1),o,3);d:AddLine(V(x,y+1),V(x+10,y-8),o,3);d:AddLine(V(x+10,y-8),V(x+9,y+12),o,3)
   d:AddLine(V(x-15,y+8),V(x+9,y+12),o,3)
   at(p,8,71,'ARIZONA  /  RP',atlasOrange,uiSkins.winterSmallFont)
   imgui.SetCursorScreenPos(p);imgui.Dummy(V(w,h))
  end
  local function streetBooth(d,p,w,h)
   if w<90 or h<72 then return end
   local function xy(x,y)return V(p.x+x*w,p.y+y*h)end
   local function rect(x,y,x2,y2,c)d:AddRectFilled(xy(x,y),xy(x2,y2),c,0)end
   local function line(x,y,x2,y2,c,z)d:AddLine(xy(x,y),xy(x2,y2),c,z or 1)end
   rect(.02,.02,.98,.98,color(.71,.69,.64,1))
   rect(.03,.06,.97,.62,color(.45,.44,.41,1))
   for i=0,9 do
    local x=.05+i*.09;local top=.18+(i*17%39)/100
    rect(x,top,x+.07,.65,color(.24+i%3*.06,.24+i%3*.06,.23+i%3*.06,1))
    for j=1,3 do line(x+.02,top+j*.065,x+.055,top+j*.065,color(.75,.72,.66,.58),1)end
   end
   for j=1,2 do
    local x=.11+j*.15;line(x,.64,x+.018,.21,color(.10,.10,.09,1),2.5)
    for i=1,5 do line(x+.018,.21,x+(i-3)*.052,.14+(i%2)*.05,color(.14,.14,.13,1),2)end
   end
   rect(.04,.66,.96,.96,color(.34,.34,.32,1))
   line(.12,.93,.45,.70,color(.76,.74,.68,1),2)
   local wood=color(.42,.29,.19,1);local trim=color(.19,.14,.10,1);local white=color(.92,.86,.73,1);local orange=color(.96,.55,.18,1)
   d:AddTriangleFilled(xy(.42,.82),xy(.95,.82),xy(.73,.97),color(.14,.12,.10,.8))
   rect(.46,.29,.49,.87,trim);rect(.87,.29,.90,.87,trim)
   rect(.48,.56,.89,.87,wood)
   for i=1,5 do line(.49,.56+i*.058,.88,.56+i*.058,trim,1.5)end
   rect(.43,.51,.93,.57,trim);rect(.44,.51,.92,.54,color(.62,.45,.30,1))
   for i=0,5 do
    local x=.40+i*.087;local c=i%2==0 and orange or white
    d:AddTriangleFilled(xy(x,.25),xy(x+.087,.25),xy(x+.13,.43),c)
    d:AddTriangleFilled(xy(x,.25),xy(x+.13,.43),xy(x+.044,.43),c)
   end
   rect(.44,.43,.98,.47,orange)
   rect(.52,.32,.72,.49,trim);rect(.54,.34,.70,.47,white)
   for i=0,2 do rect(.56+i*.038,.39-i*.015,.58+i*.038,.45,trim)end
   line(.39,.88,.47,.76,color(.89,.70,.47,1),2)
   line(.39,.88,.51,.90,color(.89,.70,.47,1),2)
  end
  function winterArt.atlasHeader(id)
   local titles={[0]='ОБЗОР',[8]='СРЕДНИЕ ЦЕНЫ',[9]='МОИ СЕТЫ',[10]='НАСТРОЙКИ',[11]='СЕРВЕРЫ И ОЧЕРЕДИ',[12]='ИСТОРИЯ ЦЕН',[13]='PAYDAY',[18]='АВТОБАЗАР',[20]='СКАНЕР ЛАВОК',[21]='УМНЫЙ РЫНОК',[23]='АКСЕССУАРЫ ПО РАБОТАМ',[24]='TELEGRAM',[25]='ДОНАТ-СКИДКИ'}
   local p=imgui.GetCursorScreenPos();local d=imgui.GetWindowDrawList()
   local w=math.max(120,imgui.GetContentRegionAvail().x-2);local h=124
   local art=w>=520 and cfg.artwork
   local room=art and math.floor(w*.63) or w-14
   darkGrain(d,p,w,h)
   paper(d,V(p.x+10,p.y+10),room-16,51,'orange')
   imgui.PushClipRect(p,V(p.x+w,p.y+h),true)
   inkAt(p,22,19,room-35,titles[id]or'BROOKS HELPER',atlasInk,room>=390 and uiSkins.winterTitleFont or headingFont)
   local note=id==21 and 'АНАЛИЗ ЦЕН  /  НЕ ПЕРЕПЛАЧИВАЙ' or 'ГОРОД  /  РАБОТА  /  РЫНОК'
   paper(d,V(p.x+18,p.y+71),room-35,31)
   inkAt(p,27,76,room-50,note,atlasInk,uiSkins.winterSmallFont)
   if art then streetBooth(d,V(p.x+room+10,p.y+7),w-room-17,h-14)end
   imgui.PopClipRect()
   imgui.SetCursorScreenPos(p);imgui.Dummy(V(w,h+4))
  end
  function winterArt.atlasPriceCard(label,value,width,tone)
   local w=math.max(80,width);local p=imgui.GetCursorScreenPos();local d=imgui.GetWindowDrawList();local h=76
   paper(d,p,w,h,tone)
   local ink=tone=='red'and atlasLight or atlasInk
   imgui.PushClipRect(p,V(p.x+w-3,p.y+h),true)
   inkAt(p,10,6,w-19,label,ink,uiSkins.winterSmallFont)
   inkAt(p,10,34,w-19,value,ink,headingFont)
   imgui.PopClipRect();imgui.SetCursorScreenPos(p);imgui.Dummy(V(w,h))
  end
  function winterArt.atlasHome()
   local w=imgui.GetContentRegionAvail().x
   winterArt.atlasPriceCard('ТЕКУЩИЙ СЕРВЕР',servers[cfg.server+1]or'Не выбран',w>=480 and (w-12)/2 or w)
   if w>=480 then imgui.SameLine()end
   winterArt.atlasPriceCard('БЫСТРЫЙ ДОСТУП',keyName(),w>=480 and (w-12)/2 or w,'orange')
   imgui.Spacing()
   if imgui.Button('УМНЫЙ РЫНОК##atlasHome',V(w,44))then tab=21 end
   if imgui.Button('PAYDAY##atlasHome',V(w,44))then tab=13 end
   if imgui.Button('TELEGRAM##atlasHome',V(w,44))then tab=24 end
   if imgui.Button('АКСЕССУАРЫ ПО РАБОТАМ##atlasHome',V(w,44))then tab=23 end
   imgui.TextWrapped('Ориентиры рынка обновляются при просмотре данных. Покупки подтверждаешь только ты.')
  end
  function winterArt.festive()
  return cfg.artwork and uiSkins.active()[1]=='winter'
 end
 function winterArt.garland(d,x,y,w,step)
  if w<52 then return end
  local palette={{1,.34,.39},{1,.74,.27},{.36,.91,.62},{.39,.77,1}}
  local time=cfg.animation and clockSeconds()or 0
  local count=math.min(21,math.max(3,math.floor(w/step)))
  local last
  for i=0,count do
   local f=i/count
   local p=V(x+w*f,y+math.sin(f*math.pi*2)^2*5)
   if last then d:AddLine(last,p,color(.12,.40,.34,.95),1.4)end
   last=p
   if i>0 and i<count then
    local c=palette[(i-1)%4+1]
    local a=cfg.animation and (.70+.30*(.5+.5*math.sin(time*2.6-i*.77)))or .91
    local q=V(p.x,p.y+4)
    d:AddCircleFilled(q,5,color(c[1],c[2],c[3],.16*a),9)
    d:AddCircleFilled(q,2.25,color(c[1],c[2],c[3],a),8)
   end
  end
 end
 function winterArt.celebrate(d,x,y,w,h,overview)
  if w<65 or h<54 then return end
  local function pt(a,b)return V(x+a,y+b)end
  local function line(a,b,c,e,k,t)d:AddLine(pt(a,b),pt(c,e),k,t or 1)end
  local function fill(a,b,c,e,k,r)d:AddRectFilled(pt(a,b),pt(c,e),k,r or 0)end
  local function circle(a,b,r,k)d:AddCircleFilled(pt(a,b),r,k,10)end
  local time=cfg.animation and clockSeconds()or 0
  d:PushClipRect(pt(2,2),pt(w-2,h-2),true)
  winterArt.garland(d,x+9,y+6,w-18,20)
  local n=math.min(24,math.floor(w/10)+5)
  for i=1,n do
   local z=i%4+1
   local sx=5+((i*43+4*math.sin(i+time))+time*(1+z))%(w-10)
   local sy=14+((i*37+time*(7+z*5))%(h-18))
   circle(sx,sy,.75+z*.31,color(.87,.96,1,.33+z*.10))
  end
  if overview then
   local cx=w-math.min(w*.26,51)
   local s=math.min(h/125,w/116,1.16)
   local foot=h-12
   local ink=color(.74,.90,1,.93)
   circle(cx,foot-85*s,9*s,color(1,.70,.22,.20))
   fill(cx-12*s,foot-2*s,cx+12*s,foot+3*s,color(.80,.93,1,.67),3)
   fill(cx-3*s,foot-10*s,cx+3*s,foot,color(.42,.22,.14,1),1)
   for tier=3,1,-1 do
    local base=foot-(4-tier)*13*s
    local half=(15+tier*5)*s
    local top=base-(27+tier*2)*s
    d:AddTriangleFilled(pt(cx,top),pt(cx-half,base),pt(cx+half,base),color(.045,.24+tier*.018,.195,.98))
    d:AddTriangleFilled(pt(cx,top+4*s),pt(cx-2*s,base),pt(cx+half,base),color(.10,.39,.30,.95))
    line(cx-half*.84,base-2*s,cx-half*.34,base-6*s,ink,1.8*s)
    line(cx+half*.26,base-5*s,cx+half*.88,base-1*s,ink,1.8*s)
    circle(cx-half*.42,base-7*s,2.5*s,color(1,.36,.43,1))
    circle(cx+half*.33,base-12*s,2.1*s,color(1,.73,.29,1))
   end
   local star=foot-76*s
   local gold=color(1,.78,.30,1)
   line(cx,star-7*s,cx,star+7*s,gold,2*s)
   line(cx-5*s,star+3*s,cx+5*s,star-3*s,gold,1.8*s)
   line(cx-5*s,star-3*s,cx+5*s,star+3*s,gold,1.8*s)
   fill(cx-27*s,foot-10*s,cx-10*s,foot+1*s,color(.85,.22,.31,1),2)
   fill(cx+13*s,foot-13*s,cx+29*s,foot+1*s,color(.27,.62,.88,1),2)
   line(cx-18*s,foot-10*s,cx-18*s,foot+1*s,gold,2*s)
   line(cx+21*s,foot-13*s,cx+21*s,foot+1*s,ink,2*s)
  end
  d:PopClipRect()
 end

  function winterArt.header(id)
   if uiSkins.active()[1]=='atlas' and cfg.themeMode=='dark'then return winterArt.atlasHeader(id)end
  if id==21 then entries[id]=entries[id]or {'market','Умный рынок','Сравни цену продавца и ориентир своего сервера','РЫНОК  /  ЦЕНЫ'}
  elseif id==22 then entries[id]=entries[id]or {'spawn','Метки на карте','Сохранить своё место и вернуться к нему','КАРТА  /  МОИ МЕСТА'}
  elseif id==23 then entries[id]=entries[id]or {'gear','Аксессуары по работам','Бонусы, цены и сравнение двух вещей','ПОДРАБОТКИ  /  БОНУСЫ'}end
  local o=entries[id]or entries[10];local t=tints[id]or tints[10]
  local skin=palette()
  local w=math.max(100,imgui.GetContentRegionAvail().x-2)
  local art=w>=640 and cfg.artwork
  local festive=winterArt.festive()
  local winterImage=art and festive
  local mini=festive and not art and id==0 and w>=390
  local p=imgui.GetCursorScreenPos();local d=imgui.GetWindowDrawList()
  local x=22
  local artEdge=art and math.floor(w*.56)or(mini and w-120 or w)
  local room=math.max(50,artEdge-x-18)
  local font=uiSkins.winterTitleFont or headingFont
  local eyebrow=festive and id==0 and 'ЗИМНИЙ ЛОС-САНТОС · НОВЫЙ ГОД'or o[4]
  local titleY=17+lineHeight(eyebrow,uiSkins.winterSmallFont,room-26)+8
  local descY=titleY+lineHeight(o[2],font,room)+8
  local h=math.max(id==0 and (art and 174 or 126)or 127,descY+lineHeight(o[3],uiSkins.winterReadingFont,room)+16)
  d:AddRectFilled(p,V(p.x+w,p.y+h),skin.panel,12)
  d:AddRect(p,V(p.x+w,p.y+h),skin.edge,12,15,1)
  if art then
   local imageW=w-artEdge-9
   imgui.SetCursorScreenPos(V(p.x+artEdge,p.y+8))
   local tex=winterImage and texture(o[1])
   if tex then
    local aw,ah=imageW,h-16
    local ratio=aw/ah;local du,dv=math.min(1,ratio/(16/9)),math.min(1,(16/9)/ratio)
    local u,vv=(1-du)*.60,(1-dv)*.53
    d:AddImageRounded(tex,V(p.x+artEdge,p.y+8),V(p.x+w-8,p.y+h-8),V(u,vv),V(u+du,vv+dv),color(1,1,1,1),9,15)

   else
    local active=uiSkins.active()
    local accent1,accent2=active.a,active.b
    local motif=active[6]
    local X,Y=p.x+artEdge,p.y+8;local aw,ah=imageW,h-16
    local endX,endY=X+aw,Y+ah
    local function c(a,k)return color(a[1],a[2],a[3],k)end
    d:AddRectFilled(V(X,Y),V(endX,endY),color(active.base[1],active.base[2],active.base[3],1),9)
    d:AddRectFilledMultiColor(V(X+1,Y+1),V(endX-1,endY-1),c(accent2,.40),c(accent1,.24),c(accent2,.17),c(accent1,.06))
    d:PushClipRect(V(X+3,Y+3),V(endX-3,endY-3),true)
    local tick=cfg.animation and clockSeconds()or 0
    if motif=='waves'then
     for k=1,3 do
      for i=0,15 do
       local y1=Y+ah*(.30+k*.16)+9*math.sin(k+i*.38+tick)
       local y2=Y+ah*(.30+k*.16)+9*math.sin(k+(i+1)*.38+tick)
       d:AddLine(V(X+aw*i/16,y1),V(X+aw*(i+1)/16,y2),c(k==2 and accent1 or accent2,.76),k==2 and 2.7 or 1.3)
      end
     end
    elseif motif=='city'or motif=='forest'or motif=='grid'then
     for k=0,12 do
      local xx=X+aw*(k+.3)/13;local tall=11+((k*17+id*13)%48)
      local yy=endY-8-tall;local ww=math.max(5,aw/17)
      if motif=='grid'then yy=Y+8+(k%3)*.245*ah;tall=10 end
      d:AddRectFilled(V(xx,yy),V(xx+ww,yy+tall),c(k%3==0 and accent1 or accent2,.26),3)
      d:AddLine(V(xx+2,yy+1),V(xx+ww-2,yy+1),c(accent1,.68),1.4)
     end
     if cfg.animation and (active[1]=='vice'or active[1]=='lava')then
      for k=1,10 do
       local x0=X+10+(k*47+tick*14)%math.max(10,aw-21)
       local y0=Y+9+(k*19+tick*(k%4+5))%math.max(10,ah-18)
       d:AddCircleFilled(V(x0,y0),k%3+1,c(accent1,.65),8)
      end
     end
    else
     for k=1,17 do
      local xx=X+8+((k*47+id*7+tick*2)%math.max(10,aw-16))
      local yy=Y+8+((k*21+id*5+tick*(k%3+2))%math.max(10,ah-16))
      local rr=k%4+1
      if motif=='crystal'then
       d:AddLine(V(xx,yy-rr*2),V(xx+rr*2,yy+rr*2),c(accent1,.53),1.5)
      else
       d:AddCircleFilled(V(xx,yy),rr*.7,c(k%3==0 and accent1 or accent2,.68),10)
      end
     end
    end
    d:PopClipRect()
    symbol(d,endX-32,Y+16,id,color(accent1[1],accent1[2],accent1[3],1))
    d:AddRect(V(X,Y),V(endX,endY),c(accent1,.44),9,15,1)
   end
   imgui.SetCursorScreenPos(p)
  end
  if festive then
   if art or mini then
    if mini then
     d:AddRectFilled(V(p.x+artEdge,p.y+8),V(p.x+w-8,p.y+h-8),color(.055,.12,.22,1),9)
    end
    winterArt.celebrate(d,p.x+artEdge,p.y+8,w-artEdge-8,h-16,id==0)
   elseif w>=230 then
    d:AddLine(V(p.x+20,p.y+h-7),V(p.x+w-20,p.y+h-7),color(.40,.69,.91,.42),1)
   end
  end
  symbol(d,p.x+x,p.y+16,id,skin.icon)
  imgui.PushClipRect(V(p.x+8,p.y+4),V(p.x+artEdge-9,p.y+h-2),true)
  inkAt(p,x+26,12,room-26,eyebrow,skin.muted,uiSkins.winterSmallFont)
  inkAt(p,x,titleY,room,o[2],skin.ink,font)
  imgui.SetCursorScreenPos(V(p.x+x,p.y+descY))
  imgui.PushTextWrapPos(imgui.GetCursorPosX()+room)
  imgui.PushStyleColor(imgui.Col.Text,skin.muted)
  imgui.TextWrapped(o[3])
  imgui.PopStyleColor()
  imgui.PopTextWrapPos()
  imgui.PopClipRect()
  imgui.SetCursorScreenPos(p);imgui.Dummy(V(w,h+3))
 end
end

local function raisedCard(id,size)
    local pos=imgui.GetCursorScreenPos()
    imgui.GetWindowDrawList():AddRectFilled(imgui.ImVec2(pos.x+2,pos.y+4),imgui.ImVec2(pos.x+size.x+2,pos.y+size.y+4),imgui.GetColorU32Vec4(imgui.ImVec4(0.18,0.40,0.50,0.12)),10)
    return imgui.BeginChild(id,size,true,imgui.WindowFlags.NoScrollbar)
end
local function metric(label,value,width)
    raisedCard('##metric'..label,imgui.ImVec2(width,70))
    imgui.TextColored(quiet,label)
    imgui.TextColored(accent,value)
    imgui.EndChild()
end
local function drawHome()
    if uiSkins.active()[1]=='atlas' and cfg.themeMode=='dark'then return winterArt.atlasHome()end
    local n,failed,total=0,0,0
    for _,m in ipairs(modules)do
        local i=m.tabId
        if i==3 or i==6 then
        total=total+1
        if findModule(m)then n=n+1 end
        local item=host and host.items[m.id]
        if m.error or(item and item.error)then failed=failed+1 end
        end
    end
    local width=math.max(250,imgui.GetContentRegionAvail().x);local cell=(width-24)/3
    do
        local fit=math.floor(imgui.GetContentRegionAvail().x)-4
        local horizontal=fit>=595
        local card=horizontal and math.floor((fit-18)/3)or fit
        winterArt.metric('Модули',n..' / '..total..' загружено',card,1)
        if horizontal then imgui.SameLine()end
        winterArt.metric('Твой сервер',servers[cfg.server+1],card,2)
        if horizontal then imgui.SameLine()end
        winterArt.metric('Горячая клавиша',keyName(),card,3)
    end
    local readable=winterArt.enabled()and uiSkins.winterReadingFont
    if readable then imgui.PushFont(readable)end
    imgui.Spacing();imgui.Text('Проверка инструментов');imgui.Separator()
    for _,m in ipairs(modules)do
        local i=m.tabId
        if i==3 or i==6 then
        local item=host and host.items[m.id]
        local name=i==6 and'История крафта'or m.title
        local status=not host and 'Нет файлов модуля' or (m.error or(item and item.error))and 'Не запустился' or findModule(m)and 'Работает' or 'Выключен'
        winterArt.info(name,status,i)
        end
    end
    if failed>0 and imgui.Button('Открыть диагностику')then tab=10 end
    imgui.Spacing();imgui.TextWrapped('Средние цены и архив показывают сохранённые данные, а не текущие предложения лавок.')
    if readable then imgui.PopFont()end
end
local localPrices={rows={},error='',loaded=false,page=1,filtered={},lastFilter=nil}
local priceFoldMap={}
do
    local upper='АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ'
    local lower='абвгдеёжзийклмнопрстуфхцчшщъыьэюя'
    for i=1,#upper,2 do priceFoldMap[upper:sub(i,i+1)]=lower:sub(i,i+1)end
end
local function priceFold(text)
    return tostring(text):gsub('[\194-\223][\128-\191]',priceFoldMap):lower()
end
-- Decode game item tokens through the locally installed item catalogue.
do
 local fallback={[731]='Талон: +1 AZ Coins',[1146]='Гражданский талон'}
 local lookup,ups=nil,{}
 for upper,lower in pairs(priceFoldMap)do ups[lower]=upper end
 local function title(name)
  return (name:gsub('^([\194-\223][\128-\191])',ups):gsub('^%l',string.upper))
 end
 function uiSkins.itemName(id)
  id=tonumber(id)
  if fallback[id]then return fallback[id] end
  if not lookup then
   lookup={}
   local index=readJsonFile(root..'/payday-icons-v1/index.json',1048576)or{}
   for name,num in pairs(index)do
    if type(name)=='string'and #name>0 and #name<220 and not name:find('[%c]')and type(num)=='number'and num>=0 then
     if not lookup[num]or name<lookup[num]then lookup[num]=name end
    end
   end
  end
  return lookup[id]and title(lookup[id])or nil
 end
 function uiSkins.resolveItems(value)
  if type(value)~='string'then return value end
  return (value:gsub(':[iI][tT][eE][mM](%d+):',function(id)
   return uiSkins.itemName(id)or ('Неизвестный предмет (ID '..id..')')
  end))
 end
end

local function priceLabel(value,currency)
    local text=string.format('%.0f',value)
    local sign=text:sub(1,1)=='-'and'-'or''
    if sign~=''then text=text:sub(2)end
    text=text:reverse():gsub('(%d%d%d)','%1 '):reverse():gsub('^ ','')
    local labels={sa='$',vc='VC$',az='AZ',btc='BTC',asc='ASC'}
    local label=labels[tostring(currency):lower()]or tostring(currency):upper()
    return label..' '..sign..text
end
local function loadLocalPrices()
    localPrices.loaded=true;localPrices.error='';localPrices.rows={};localPrices.lastFilter=nil
    local db,recovered=readJsonFile(root..'/prices.json',8*1024*1024)
    if not db then localPrices.error='Сохранённая база не найдена или повреждена. Новые цены не выдумываются.';return end
    if recovered then localPrices.error='Показана резервная копия базы. Обрати внимание на дату.'end
    for _,row in pairs(db)do
        if type(row)=='table'and type(row.name)=='string'and #row.name<=240 and not row.name:find('[%c]')and type(row.price)=='number'and row.price==row.price and row.price>=0 and row.price<=1000000000000000 then
            localPrices.rows[#localPrices.rows+1]={name=row.name,key=priceFold(row.name),price=row.price,currency=tostring(row.currency or 'sa'):sub(1,12):lower(),updated=tostring(row.updated or 'не указано'):sub(1,80)}
        end
    end
    table.sort(localPrices.rows,function(a,b)return a.key<b.key end)
end

local plans={version=1,active=1,sets={{name='Мой сет',items={}}}}
local plansLoaded=false
local plansDirty=false
local planNameBuffer=imgui.new.char[128]()
local planItemBuffer=imgui.new.char[256]()
local planPriceBuffer=imgui.new.char[48]()
local planBufferIndex=nil
local planCurrency='sa'
local deletePlanArmed=false
local function validMoney(n)return type(n)=='number'and n==n and n>=0 and n<=1000000000000000 end
local function cleanName(value,max)
 if type(value)~='string'then return nil end
 value=value:gsub('^%s+',''):gsub('%s+$','')
 if #value<1 or #value>max or value:find('[%c#]')then return nil end
 return value
end
local function loadPlans()
 plansLoaded=true
 local data,recovered=readJsonFile(root..'/sets.json',1048576)
 if not data or type(data.sets)~='table'then return end
 local sets={}
 for _,set in ipairs(data.sets)do
  if #sets>=20 then break end
  local name=type(set)=='table'and cleanName(set.name,120)
  if name and type(set.items)=='table'then
   local items={}
   for _,item in ipairs(set.items)do
    if #items>=60 then break end
    local itemName=type(item)=='table'and cleanName(item.name,240)
    if itemName and validMoney(item.price)and type(item.quantity)=='number'and item.quantity>=1 and item.quantity<=999
     and item.quantity==math.floor(item.quantity)and type(item.currency)=='string'and item.currency:match('^[%w_]+$')and #item.currency<=12 then
     items[#items+1]={name=itemName,price=item.price,quantity=item.quantity,currency=item.currency:lower(),updated=tostring(item.updated or 'Вручную'),source=item.source=='cache'and'cache'or'manual'}
    end
   end
   sets[#sets+1]={name=name,items=items}
  end
 end
 if #sets>0 then
  plans.sets=sets
  plans.active=type(data.active)=='number'and data.active==data.active and math.max(1,math.min(#sets,math.floor(data.active)))or 1
 end
 if recovered then feedback='Сеты восстановлены из резервной копии.';log(feedback)end
 planBufferIndex=nil
end
local function savePlans()
 plansDirty=true
 local ok,err=writeJsonFile(root..'/sets.json',plans)
 if not ok then feedback=err;log(err)else plansDirty=false end
 return ok
end
local function currentPlan()
 if not plansLoaded then loadPlans()end
 return plans.sets[plans.active]
end
local function planTotals(set)
 local totals={}
 for _,item in ipairs(set.items)do totals[item.currency]=(totals[item.currency]or 0)+item.price*item.quantity end
 return totals
end
local function addToPlan(row,source)
 local set=currentPlan();local name=cleanName(row.name,240)
 if not name or not validMoney(row.price)then feedback='Укажи название и неотрицательную цену.';return false end
 local currency=tostring(row.currency or 'sa'):lower()
 if #currency>12 or not currency:match('^[%w_]+$')then feedback='Неизвестная валюта.';return false end
 for _,item in ipairs(set.items)do
  if priceFold(item.name)==priceFold(name)and item.currency==currency then
   if item.quantity>=999 then feedback='Максимум 999 штук в строке.';return false end
   item.quantity=item.quantity+1;local ok=savePlans();return ok
  end
 end
 if #set.items>=60 then feedback='В одном сете максимум 60 строк.';return false end
 set.items[#set.items+1]={name=name,price=row.price,quantity=1,currency=currency,updated=tostring(row.updated or 'Вручную'),source=source=='cache'and'cache'or'manual'}
 local ok=savePlans();if ok then feedback='Добавлено в «'..set.name..'».'end
 return ok
end
local function drawMarket() uiSkins.avgMarket.draw() end
local function drawSets()
    section('Сеты BROOKS Helper','Планируй состав и бюджет внутри помощника. Это список с оценкой стоимости, без 3D-примерки и изменения вещей в игре.')
    local set=currentPlan()
    if plansDirty then
        imgui.TextColored((cfg.themeMode=='dark'and imgui.ImVec4(1,0.56,0.59,1)or imgui.ImVec4(0.70,0.18,0.23,1)),'Есть несохранённые изменения. Не закрывай игру до сохранения.')
        if imgui.Button('Повторить сохранение сета')then savePlans()end
    end
    if planBufferIndex~=plans.active then ffi.copy(planNameBuffer,set.name);planBufferIndex=plans.active;deletePlanArmed=false end
    imgui.TextColored(quiet,'Сохранённые сеты')
    local columns=math.max(1,math.floor(imgui.GetContentRegionAvail().x/190))
    for i,value in ipairs(plans.sets)do
        if imgui.Button((plans.active==i and '• 'or'')..value.name..'##plan'..i,imgui.ImVec2(180,32))then plans.active=i;planBufferIndex=nil;savePlans()end
        if i%columns~=0 and i<#plans.sets then imgui.SameLine()end
    end
    set=currentPlan()
    if imgui.Button('Новый сет')then
        if #plans.sets<20 then
            plans.sets[#plans.sets+1]={name='Новый сет '..(#plans.sets+1),items={}};plans.active=#plans.sets;planBufferIndex=nil;savePlans()
        else feedback='Можно сохранить максимум 20 сетов.'end
    end
    imgui.SameLine()
    if imgui.Button('Добавить предметы из справочника')then tab=8 end
    imgui.PushItemWidth(250);imgui.InputTextWithHint('##planName','Название сета',planNameBuffer,ffi.sizeof(planNameBuffer));imgui.PopItemWidth()
    imgui.SameLine()
    if imgui.Button('Переименовать')then
        local name=cleanName(ffi.string(planNameBuffer),120)
        if name then set.name=name;savePlans()else feedback='Название: до 120 байт, без управляющих символов и #.'end
    end
    do
        imgui.TextColored(accent,'Добавить предмет вручную')
        imgui.PushItemWidth(300);imgui.InputTextWithHint('##planItem','Название предмета',planItemBuffer,ffi.sizeof(planItemBuffer));imgui.PopItemWidth()
        imgui.PushItemWidth(200);imgui.InputTextWithHint('##planPrice','Оценка цены за штуку',planPriceBuffer,ffi.sizeof(planPriceBuffer));imgui.PopItemWidth()
        for _,currency in ipairs({'sa','vc'})do
            if imgui.Button(currency..'##planCurrency')then planCurrency=currency end;imgui.SameLine()
        end
        imgui.NewLine();imgui.TextDisabled('Валюта: '..planCurrency..'. Твоя оценка, не рыночная котировка.')
        if imgui.Button('Добавить в список')then
            addToPlan({name=ffi.string(planItemBuffer),price=tonumber((ffi.string(planPriceBuffer):gsub('%s',''))),currency=planCurrency},'manual')
        end
    end
    imgui.Spacing();imgui.Separator()
    local removeIndex
    imgui.Columns(5,'##setItems',true)
    for _,name in ipairs({'Предмет','Оценка / шт.','Количество','Источник','Действия'})do imgui.Text(name);imgui.NextColumn()end
    imgui.Separator()
    for i,item in ipairs(set.items)do
        imgui.TextWrapped(item.name);imgui.NextColumn()
        imgui.Text(priceLabel(item.price,item.currency));imgui.NextColumn()
        imgui.Text(tostring(item.quantity));imgui.NextColumn()
        imgui.TextWrapped(item.source=='cache'and('База: '..item.updated)or'Твоя оценка');imgui.NextColumn()
        if imgui.Button('-##quantity'..i)and item.quantity>1 then item.quantity=item.quantity-1;savePlans()end;imgui.SameLine()
        if imgui.Button('+##quantity'..i)and item.quantity<999 then item.quantity=item.quantity+1;savePlans()end
        if imgui.Button('Убрать##item'..i)then removeIndex=i end
        imgui.NextColumn()
    end
    imgui.Columns(1)
    if removeIndex then table.remove(set.items,removeIndex);savePlans()end
    local totals=planTotals(set)
    for _,currency in ipairs({'sa','vc'})do if totals[currency]then imgui.TextColored(accent,'Ориентир: '..priceLabel(totals[currency],currency))end end
    for currency,value in pairs(totals)do if currency~='sa'and currency~='vc'then imgui.TextColored(accent,'Ориентир: '..priceLabel(value,currency))end end
    if #set.items==0 then imgui.TextWrapped('Пока пусто. Добавь предмет из справочника или укажи свой.')end
    imgui.TextDisabled('Валюты считаются отдельно. Сохранённые средние цены могут устареть.')
    if imgui.Button('Скопировать список')then
        if type(setClipboardText)=='function'then
            local lines={set.name}
            for _,item in ipairs(set.items)do lines[#lines+1]=item.name..' x'..item.quantity..' — '..string.format('%.0f',item.price*item.quantity)..' '..item.currency end
            setClipboardText(cp(table.concat(lines,'\n')));feedback='Список скопирован.'
        else feedback='Буфер обмена недоступен.'end
    end
    imgui.SameLine()
    if imgui.Button(deletePlanArmed and 'Подтвердить удаление сета' or 'Удалить этот сет')then
        if not deletePlanArmed then deletePlanArmed=true else
            table.remove(plans.sets,plans.active)
            if #plans.sets==0 then plans.sets={{name='Мой сет',items={}}}end
            plans.active=math.min(plans.active,#plans.sets);planBufferIndex=nil;savePlans()
        end
    end
end
local function drawServers()
    if monitor.receipt then
      local r=monitor.receipt
      imgui.TextWrapped('Источник: ArzHub · проверено серверов: '..r.read..' · добавлено: '..r.new..' · изменилось: '..r.changed)
    end
    section('Серверы и очереди','Онлайн и очередь серверов. Обновление раз в минуту, пока открыт этот раздел.')
    if imgui.Button(monitor.busy and 'Загрузка...' or 'Обновить')then defer(refreshServers)end
    if monitor.received>0 then
        local age=math.max(0,os.time()-monitor.received)
        imgui.TextColored(age>120 and accent or quiet,'Получено: '..os.date('%d.%m %H:%M:%S',monitor.received)..' ('..math.floor(age/60)..' мин. назад)')
        imgui.TextDisabled('Обновление у источника: '..monitor.sourceAge)
    else imgui.TextDisabled('Список ещё не загружен. При недоступности источника повтори позже.')end
    if monitor.error~=''then imgui.TextWrapped('Не обновлено: '..monitor.error)end
    for _,row in ipairs(monitor.rows)do
        if row.id==cfg.server then
            imgui.TextColored(accent,'Твой сервер: '..row.name..' — '..row.online..'/'..row.capacity..'; очередь: '..row.queue)
            break
        end
    end
    imgui.PushItemWidth(240);imgui.InputTextWithHint('##serverFilter','Поиск сервера',serverFilter,ffi.sizeof(serverFilter));imgui.PopItemWidth()
    imgui.SameLine();if imgui.Button(monitor.byQueue and 'Порядок: очередь' or 'Порядок: номер')then monitor.byQueue=not monitor.byQueue end
    local filter=ffi.string(serverFilter):lower()
    local rows={};for _,r in ipairs(monitor.rows)do if r.name:lower():find(filter,1,true)then rows[#rows+1]=r end end
    table.sort(rows,function(a,b)if monitor.byQueue and a.queue~=b.queue then return a.queue>b.queue end return a.id<b.id end)
    imgui.Separator();imgui.Columns(3,'##servers',true)
    imgui.Text('Сервер');imgui.NextColumn();imgui.Text('Онлайн / мест');imgui.NextColumn();imgui.Text('Очередь');imgui.NextColumn();imgui.Separator()
    for _,r in ipairs(rows)do
        local label=(r.id==0 and 'VC' or r.id>=100 and 'M'..(r.id-100)or tostring(r.id))..'  '..r.name
        if r.id==cfg.server then imgui.TextColored(accent,label)else imgui.Text(label)end
        imgui.NextColumn();imgui.Text(r.online..' / '..r.capacity);imgui.NextColumn()
        imgui.TextColored(r.queue>0 and accent or quiet,tostring(r.queue));imgui.NextColumn()
    end
    imgui.Columns(1);imgui.Separator();imgui.TextDisabled('Очередь сервера, а не твоя персональная позиция. Источники перечислены в сведениях о программе.')
end

local function openArzPriceTable()
    tab=12;opened[0]=true;return true
end
local function registerArzAlias()
    return boot:command('crrhh',function()
        if boot.mainError then boot:chat('Основной цикл остановлен. Пришли SHEVA_Helper-startup.log.');return end
        defer(openArzPriceTable)
    end)
end
local function makePriceArchive()
 local A={server=nil,sides={},rows={},page=1,sort='name',filter=nil,filtered={},error='',seq=0,loading=false,selected=nil}
 local prefix='https://raw.githubusercontent.com/FREYM1337/forumnick/main/avg_price/info_users_'
 local function slug(id)
  local name=servers[id+1];if not name then return nil end
  if id==0 then return 'vc'end
  if name=='Saint-Rose'then return 'saintrose'end
  return name:lower()
 end
 local function money(n)return type(n)=='number'and n==n and n>=0 and n<=1e15 end
 local function isUtf8(s)
  local i=1
  while i<=#s do
   local c=s:byte(i);local n=c<128 and 0 or(c>=194 and c<=223 and 1 or(c>=224 and c<=239 and 2 or(c>=240 and c<=244 and 3 or -1)))
   if n<0 or i+n>#s then return false end
   for j=1,n do local v=s:byte(i+j);if v<128 or v>191 then return false end end
   if n==2 and(c==224 and s:byte(i+1)<160 or c==237 and s:byte(i+1)>159)then return false end
   if n==3 and(c==240 and s:byte(i+1)<144 or c==244 and s:byte(i+1)>143)then return false end
   i=i+n+1
  end
  return true
 end
 function A:parse(raw)
  if type(raw)~='string'then return nil,'Файл архива не удалось прочитать'end
  if #raw>12*1024*1024 then return nil,'Превышен размер архива'end
  if not isUtf8(raw)then
   local ok,value=pcall(function()return encoding.UTF8:encode(raw,'CP1251')end)
   if not ok or type(value)~='string'then return nil,'Не удалось прочитать кодировку архива'end
   raw=value
  end
  local ok,data=pcall(decodeJson,raw)
  if not ok or type(data)~='table'then return nil,'Ответ источника не является JSON'end
  local out,count={},0
  for name,item in pairs(data)do
   if type(name)=='string'and #name>0 and #name<=240 and not name:find('[%c]')and type(item)=='table'and type(item.list)=='table'then
    local history,seen={},{}
    for _,day in ipairs(item.list)do
     if type(day)=='table'and type(day[1])=='string'and day[1]:match('^%d%d%d%d%-%d%d%-%d%d$')and money(day[5])and not seen[day[1]]then
      local year,month,date=day[1]:match('^(%d+)%-(%d+)%-(%d+)$')
      year,month,date=tonumber(year),tonumber(month),tonumber(date)
      local leap=year%4==0 and(year%100~=0 or year%400==0)
      local days={31,leap and 29 or 28,31,30,31,30,31,31,30,31,30,31}
      if year>=2000 and year<=2100 and month>=1 and month<=12 and date>=1 and date<=days[month]then
       seen[day[1]]=true;history[#history+1]={date=day[1],price=day[5]}
      end
     end
    end
    table.sort(history,function(a,b)return a.date>b.date end)
    if #history>0 then
     while #history>90 do history[#history]=nil end
     out[name]={price=history[1].price,date=history[1].date,history=history};count=count+1
     if count>20000 then return nil,'Слишком много предметов в архиве'end
    end
   end
  end
  if count==0 then return nil,'В ответе нет корректных записей цен'end
  return out
 end
 local function read(path)
  local f=io.open(path,'rb');if not f then return end;local raw=f:read(12*1024*1024+1);f:close();return raw
 end
 function A:rebuild()
  local merged={}
  for _,side in ipairs({'buy','sell'})do
   for name,value in pairs(self.sides[side]or{})do
    local row=merged[name]or{name=name,key=priceFold(name)};merged[name]=row;row[side]=value
   end
  end
  self.rows={};self.latest=''
  for _,row in pairs(merged)do
   if row.buy and row.sell and row.buy.date==row.sell.date then row.gap=row.sell.price-row.buy.price end
   row.updated=(row.buy and row.buy.date or '')>(row.sell and row.sell.date or '')and row.buy.date or(row.sell and row.sell.date or '')
   if row.updated>self.latest then self.latest=row.updated end
   row.upgrade=tonumber(row.name:match('%(%+(%d+)%)$'))or 0
   self.rows[#self.rows+1]=row
  end
  self.filter=nil;self.selected=nil
 end
 local function recordDiff(before,after,readNames)
  local seen,added,changed={},0,0
  for _,row in ipairs(before or {})do seen[row.name]=row end
  local function different(a,b)
   if not a or not b then return (a~=nil)~=(b~=nil)end
   return a.price~=b.price or a.date~=b.date
  end
  local count=0;for _ in pairs(readNames)do count=count+1 end
  for _,v in ipairs(after or {})do
   if readNames[v.name] then
    local r=seen[v.name]
    if not r then added=added+1
    elseif different(r.sell,v.sell)or different(r.buy,v.buy)then changed=changed+1 end
   end
  end
  return count,added,changed
 end
 A.scanDiff=recordDiff
 function A:open(id,refresh)
  local tag=slug(id);if not tag then self.error='Нет архива для этого сервера';return end
  if self.server==id and not refresh then return end
  if self.loading and self.server==id then return end
  self.seq=self.seq+1;local generation=self.seq
  self.server=id;self.loading=true;self.pending={};self.error='';self.started=os.time()
  if not refresh then
   self.sides={}
   for _,side in ipairs({'buy','sell'})do
    local raw=read(root..'/archive_'..tag..'_'..side..'.json')
    if raw then self.sides[side]=self:parse(raw)end
   end
   self:rebuild()
  end
  self.beforeScan=self.rows;self.readNames={};self.scanCounts={};self.accepted=0
  for _,side in ipairs({'buy','sell'})do
   local record={side=side,target=root..'/archive_'..tag..'_'..side..'.json'}
   record.temp=record.target..'.download.'..generation;self.pending[#self.pending+1]=record
   local ok,err=pcall(downloadUrlToFile,prefix..side..'_'..tag..'.json',record.temp,function(_,status)
    if status==moonloader.download_status.STATUSEX_ENDDOWNLOAD then
     if self.seq~=generation or record.done then os.remove(record.temp)else record.ready=true end
    end
   end)
   if not ok then record.done=true;self.error='Не запущена загрузка: '..tostring(err)end
  end
 end
 function A:poll()
  if not self.loading then return end
  local remaining=false;local changed=false
  for _,record in ipairs(self.pending)do
   if not record.done and record.ready then
    record.done=true
    local raw=read(record.temp);local data,err=self:parse(raw)
    if data then
     local newest,previousDate='',''
     for _,e in pairs(data)do if e.date>newest then newest=e.date end end
     for _,e in pairs(self.sides[record.side]or{})do if e.date>previousDate then previousDate=e.date end end
     if newest<previousDate then data=nil;err='Ответ старее сохранённых данных'
     elseif newest>os.date('%Y-%m-%d')then data=nil;err='Дата источника не совпадает с календарём' end
    end
    if data then
     local got=0
     for name in pairs(data)do self.readNames[name]=true;got=got+1 end
     self.scanCounts[record.side]=got;self.accepted=self.accepted+1
     self.sides[record.side]=data;changed=true
     local previous=record.target..'.previous';os.remove(previous)
     local existing=io.open(record.target,'rb');local had=existing~=nil;if existing then existing:close()end
     local moved=not had or os.rename(record.target,previous)
     if moved and os.rename(record.temp,record.target)then os.remove(previous)
     else
      if moved and had then os.rename(previous,record.target)end
      os.remove(record.temp);self.error='Архив загружен, но не сохранён на диск'
     end
    else os.remove(record.temp);self.error=(record.side=='buy'and 'Скупка: 'or 'Продажа: ')..tostring(err)end
   elseif not record.done and os.time()-self.started>=45 then
    record.done=true;os.remove(record.temp);self.error='Источник не ответил за 45 секунд. Показан доступный кэш.'
   end
   if not record.done then remaining=true end
  end
  self.loading=remaining
  if changed then self:rebuild()end
  if not remaining then
   self.finished=self.seq
   local read,added,updated=recordDiff(self.beforeScan,self.rows,self.readNames)
   self.receipt={server=self.server,at=os.time(),read=read,added=added,changed=updated,buy=self.scanCounts.buy or 'нет ответа',sell=self.scanCounts.sell or 'нет ответа',sources=self.accepted}
   self.beforeScan=nil;self.readNames=nil
  end
 end
 function A:query(text)
  local filter=priceFold(text)
  if self.filter~=filter or self.lastSort~=self.sort then
   self.filter=filter;self.lastSort=self.sort;self.page=1;self.filtered={}
   for _,row in ipairs(self.rows)do if filter==''or row.key:find(filter,1,true)then self.filtered[#self.filtered+1]=row end end
   table.sort(self.filtered,function(a,b)
    if self.sort=='gap'and a.gap~=b.gap then
     if a.gap==nil then return false end;if b.gap==nil then return true end;return a.gap>b.gap
    end
    return a.key<b.key
   end)
  end
  return self.filtered
 end
 A.slug=slug
 return A
end
local priceArchive=makePriceArchive()
-- Market overview: read-only polling of the same public feed as price history.
do
 local P={next=0};uiSkins.avgMarket=P
 local function title(value)
  if headingFont then imgui.PushFont(headingFont)end
  imgui.TextWrapped(value)
  if headingFont then imgui.PopFont()end
 end
 local function label(date)
  return date:sub(9,10)..'.'..date:sub(6,7)..'.'..date:sub(1,4)
 end
 -- Public Arizona DNS snapshot 2026-12-31; verified all 34 PC servers.
 local addressToServer={['80.66.82.147']=0,['185.169.134.3']=1,['185.169.134.4']=2,['185.169.134.43']=3,['185.169.134.44']=4,['185.169.134.45']=5,['185.169.134.5']=6,['185.169.134.59']=7,['185.169.134.61']=8,['185.169.134.107']=9,['185.169.134.109']=10,['185.169.134.166']=11,['185.169.134.171']=12,['185.169.134.172']=13,['185.169.134.173']=14,['185.169.134.174']=15,['80.66.82.191']=16,['80.66.82.190']=17,['80.66.82.188']=18,['80.66.82.168']=19,['80.66.82.159']=20,['80.66.82.200']=21,['80.66.82.144']=22,['80.66.82.132']=23,['80.66.82.128']=24,['80.66.82.113']=25,['80.66.82.82']=26,['80.66.82.87']=27,['80.66.82.54']=28,['80.66.82.39']=29,['80.66.82.33']=30,['80.66.82.22']=31,['80.66.82.199']=32,['80.66.82.235']=33}
 local function serverKey(v)
  return tostring(v or ''):lower():gsub('[%s%-]','')
 end
 function P.serverFor(address,name,fallback)
  address=tostring(address or ''):lower():gsub(':%d+$',''):gsub('%.$','')
  name=priceFold(tostring(name or '')):gsub('{%x%x%x%x%x%x}',''):match('^%s*(.-)%s*$')
  local segment=name:match('^arizona role play%s*[|:]%s*([^|]+)')or name:match('^arizona rp%s*[|:]%s*([^|]+)')or name:match('^arizona%s*[|:]%s*([^|]+)')
  local byName,byAddress=nil,addressToServer[address]
  for i,server in ipairs(servers)do
   local key=serverKey(server)
   local host=server:lower()
   local slug=priceArchive.slug(i-1)
   if address==host..'.arizona-rp.com' or address==key..'.arizona-rp.com' or (slug and address==slug..'.arizona-rp.com')then byAddress=i-1 end
   local n=serverKey(segment or name)
   if n==key or (i==1 and n=='vc')then byName=i-1 end
  end
  -- Never silently choose a different account when title and address conflict.
  if byName~=nil and byAddress~=nil and byName~=byAddress then return tonumber(fallback)or 0,false end
  local id=byName or byAddress
  if id~=nil then return id,true end
  return tonumber(fallback)or 0,false
 end
 function P.step(a,id,now)
  if a.server~=id then
   a:open(id)
   P.next=now+1800
  elseif not a.loading and (P.server~=id or now>=P.next)then
   a:open(id,true)
   P.next=now+1800
  end
  P.server=id
  if not a.loading and a.finished and a.finished~=P.result then
   P.result=a.finished
   P.next=now+(a.error~=''and 300 or 1800)
  end
 end
 function P.tick()
  local now=os.time()
  if P.second==now then return end
  P.second=now
  local _,address=pcall(function()return sampGetCurrentServerAddress()end)
  local _,name=pcall(function()return sampGetCurrentServerName()end)
  local id,detected=P.serverFor(address,name,cfg.server)
  P.detected=detected
  if not detected then P.active=nil;return end
  P.active=id
  -- Preserve the server explicitly selected inside History while it is visible.
  if opened[0] and tab==12 then return end
  P.step(priceArchive,id,now)
 end
 local function quote(caption,value,currency,today)
  if not value then imgui.TextDisabled(caption..': нет данных');return end
  local age=(value.date<today)and ' · архив' or ''
  imgui.TextWrapped(caption..': '..priceLabel(value.price,currency)..'  ·  '..label(value.date)..age)
 end
 function P.scanReceipt(a)
  local r=a and a.receipt
  if not r or a.server~=r.server then return end
  local lead
  if r.sources==0 then lead='Проверка не удалась — база не обновлялась'
  elseif r.sources<2 then lead='Автообновление: один раздел получен'
  elseif r.added+r.changed==0 then lead='Проверено автоматически — новых цен нет'
  else lead='Средние цены автоматически обновлены'end
  imgui.PushStyleColor(imgui.Col.Text,accent)
  imgui.TextWrapped(lead..' · '..os.date('%d.%m %H:%M:%S',r.at))
  imgui.PopStyleColor()
  imgui.TextWrapped('Прочитано предметов: '..r.read..' · Добавлено: '..r.added..' · Изменено: '..r.changed..' · Источники: '..r.sources..'/2')
  imgui.TextWrapped('Форумник GTA: продажа '..r.sell..' · скупка '..r.buy)
 end
 local function drawLocal(P,id)
  local M=uiSkins.marketParser
  local data=M and M.priceView(id)
  if not data then imgui.TextWrapped('Нет подтверждённой связи с игровым сервером.');return end
  local r=data.receipt
  if r then
   imgui.TextWrapped('Лавка прочитана автоматически · '..os.date('%d.%m %H:%M:%S',r.at)..' · '..(r.side=='sell'and 'продажа'or'скупка'))
   imgui.TextWrapped('Строк проверено: '..r.read..' · Цен прочитано: '..r.accepted..' · Новых: '..r.added..' · Изменено: '..r.changed)
  else imgui.TextWrapped('Свежих снимков лавок пока нет. Открой лавку в игре, ничего вводить не нужно.')end
  imgui.TextWrapped('Источник: окна лавок, которые ты открыл. Выборка за 24 часа, не весь рынок сервера.')
  local rows=data.rows
  imgui.TextWrapped('Предметов в выборке: '..data.items..' · Ценовых групп с учётом заточки и валюты: '..#rows)
  if #rows==0 then return end
  imgui.PushItemWidth(math.max(120,math.min(440,imgui.GetContentRegionAvail().x)))
  imgui.InputTextWithHint('##itemLocalAvg','Найти предмет',query,ffi.sizeof(query));imgui.PopItemWidth()
  local q=priceFold(ffi.string(query))
  if P.shopQuery~=q then P.shopQuery=q;P.shopPage=1 end
  local filtered={}
  for _,v in ipairs(rows)do if v.key:find(q,1,true)then filtered[#filtered+1]=v end end
  local max=math.max(1,math.ceil(#filtered/14))
  P.shopPage=math.max(1,math.min(max,P.shopPage or 1))
  if imgui.SmallButton('Назад##avgShops')then P.shopPage=math.max(1,P.shopPage-1)end
  imgui.SameLine();imgui.Text(P.shopPage..' / '..max..' · найдено '..#filtered)
  imgui.SameLine();if imgui.SmallButton('Далее##avgShops')then P.shopPage=math.min(max,P.shopPage+1)end
  if #filtered==0 then imgui.TextWrapped('По этому названию не найдено.');return end
  local f=(P.shopPage-1)*14+1
  for i=f,math.min(f+13,#filtered)do
   local v=filtered[i]
   imgui.Separator();imgui.PushStyleColor(imgui.Col.Text,accent)
   imgui.TextWrapped(v.name..(v.enchant>=0 and ' · +'..v.enchant or ' · заточка не указана'))
   imgui.PopStyleColor()
   for _,side in ipairs({'sell','buy'})do
    local a=v[side];local title=side=='sell'and'Продажа'or'Скупка'
    imgui.TextWrapped(title..': '..(a.avg and priceLabel(a.avg,v.currency)..' · предложений '..a.n or'нет данных'))
   end
  end
 end

 function P.draw()
  local A=priceArchive
  local id=P.active or cfg.server
  title('Средние цены · '..(servers[id+1]or 'сервер не выбран'))
  imgui.Spacing()
  imgui.TextColored(accent,'Автообновление включено')
  imgui.TextWrapped('Проверка при входе на распознанный сервер и каждые 30 минут. Ничего вводить не нужно.')
  if not P.detected then imgui.TextWrapped('Жду игровой сервер. До этого момента новые цены не запрашиваю.');return end
  if imgui.SmallButton('Пикап ЦР##avgSource')then P.source='pickup' end
  imgui.SameLine()
  if imgui.SmallButton('По открытым лавкам##avgSource')then P.source='shops' end
  imgui.SameLine()
  if imgui.SmallButton('Архив Форумника##avgSource')then P.source='forum' end
  local pickup=uiSkins.pickupPrices
  if pickup and (P.source=='pickup'or not P.source and pickup.hasRows(id))then pickup.draw(id);return end
  local live=uiSkins.marketParser and uiSkins.marketParser.priceView(id)
  if P.source=='shops'or(not P.source and live and #live.rows>0)then drawLocal(P,id);return end
  imgui.Spacing();imgui.Separator();imgui.Spacing()
  if A.server~=id then imgui.TextWrapped('Подготовка цен…');return end
  local latest=A.latest
  local today=os.date('%Y-%m-%d')
  if A.loading then
   imgui.TextColored(accent,#A.rows>0 and 'Проверяю новые данные · пока видны сохранённые' or 'Загружаю цены…')
  elseif A.error~=''then
   imgui.TextWrapped(#A.rows>0 and 'Не удалось обновить всё. Показаны доступные цены, следующая попытка через 5 минут.' or 'Источник не ответил или пока не даёт цены для этого сервера. Повторю через 5 минут.')
  elseif latest and latest~=''then
   imgui.TextColored(accent,latest<today and 'Архив · у источника нет данных за сегодня' or 'Есть данные за сегодня')
  end
  P.scanReceipt(A)
  if latest and latest~=''then imgui.TextWrapped('Дата данных в источнике: '..label(latest)..'  ·  Предметов в базе: '..#A.rows)end
  imgui.TextDisabled('Источник: Форумник GTA. Средние цены не равны ценникам отдельных лавок.')
  if #A.rows==0 then return end
  imgui.Spacing()
  imgui.PushItemWidth(math.max(120,math.min(440,imgui.GetContentRegionAvail().x)))
  imgui.InputTextWithHint('##item','Найти предмет',query,ffi.sizeof(query));imgui.PopItemWidth()
  local rows=A:query(ffi.string(query))
  if #rows==0 then imgui.TextWrapped('По этому названию ничего не найдено.');return end
  local size=16
  local pages=math.ceil(#rows/size)
  A.page=math.max(1,math.min(pages,A.page))
  if imgui.SmallButton('Назад##avgPrices')then A.page=math.max(1,A.page-1)end
  imgui.SameLine()
  imgui.Text(A.page..' / '..pages..' · найдено '..#rows)
  imgui.SameLine()
  if imgui.SmallButton('Далее##avgPrices')then A.page=math.min(pages,A.page+1)end
  local first=(A.page-1)*size+1
  for i=first,math.min(first+size-1,#rows)do
   local row=rows[i]
   imgui.Spacing();imgui.Separator();imgui.Spacing()
   imgui.PushStyleColor(imgui.Col.Text,accent);imgui.TextWrapped(row.name);imgui.PopStyleColor()
   quote('Продажа',row.sell,id==0 and 'vc' or 'sa',today)
   quote('Скупка',row.buy,id==0 and 'vc' or 'sa',today)
  end
 end
end
local archiveQuery=imgui.new.char[256]()
local archiveSearchFocus=false
local function drawArchiveSearch()
 imgui.TextColored(accent,'Поиск по названию предмета')
 if imgui.Button('Ввести название##archiveFocus')then archiveSearchFocus=true end
 imgui.SameLine()
 if imgui.Button('Очистить##archiveClear')then ffi.fill(archiveQuery,ffi.sizeof(archiveQuery),0);archiveSearchFocus=true end
 local dark=cfg.themeMode=='dark'
 imgui.PushStyleColor(imgui.Col.FrameBg,dark and imgui.ImVec4(0.08,0.105,0.065,1)or imgui.ImVec4(1,1,1,1))
 imgui.PushStyleColor(imgui.Col.FrameBgHovered,dark and imgui.ImVec4(0.13,0.20,0.08,1)or imgui.ImVec4(0.91,0.97,0.94,1))
 imgui.PushStyleColor(imgui.Col.FrameBgActive,dark and imgui.ImVec4(0.18,0.27,0.09,1)or imgui.ImVec4(0.84,0.94,0.89,1))
 imgui.PushStyleColor(imgui.Col.Text,dark and imgui.ImVec4(0.94,0.99,0.96,1)or imgui.ImVec4(0.035,0.13,0.08,1))
 imgui.PushItemWidth(math.max(120,math.min(480,imgui.GetContentRegionAvail().x-12)))
 if archiveSearchFocus then imgui.SetKeyboardFocusHere();archiveSearchFocus=false end
 -- Use the basic binding with explicit flags; keep one stable ID and one persistent char buffer.
 local ok,changed=boot:run('archive-input',function()return imgui.InputText('##archiveQuery',archiveQuery,ffi.sizeof(archiveQuery),0)end)
 local active=imgui.IsItemActive()==true
 imgui.PopItemWidth();imgui.PopStyleColor(4)
 if active then boot.textInputActive=true end
 if not ok then
  imgui.TextWrapped('Ошибка поля поиска записана в SHEVA_Helper-startup.log. Меню остаётся открытым.')
 elseif ffi.string(archiveQuery)==''and not active then imgui.TextColored(quiet,'Нажми поле или «Ввести название», затем набери название. Поиск сразу фильтрует список.')end
 return ok and changed==true
end
local function drawArzTable()
 section('Что здесь можно узнать','Как менялась средняя цена предмета на выбранном сервере. Это не список твоих покупок и продаж и не цены в лавках прямо сейчас.')
 imgui.TextWrapped('1. Выбери сервер ниже.  2. Введи название предмета.  3. Нажми строку, чтобы открыть график.')
 imgui.TextWrapped('Скупка показывает цену, по которой покупали. Продажа показывает цену, по которой продавали. Нет записи за день - цены за этот день нет.')
 imgui.TextColored(quiet,'Серверы — выбери нужный')
 local columns=math.max(1,math.floor(imgui.GetContentRegionAvail().x/112))
 for index,name in ipairs(servers)do
  if cfg.server==index-1 then imgui.PushStyleColor(imgui.Col.Button,cfg.themeMode=='dark'and imgui.ImVec4(0.18,0.32,0.09,1)or imgui.ImVec4(0.75,0.87,0.57,1))end
  if imgui.Button(name..'##archiveServer'..index,imgui.ImVec2(102,28))then
   local selected=index-1;defer(function()cfg.server=selected;save();priceArchive:open(selected)end)
  end
  if cfg.server==index-1 then imgui.PopStyleColor()end
  if index%columns~=0 and index<#servers then imgui.SameLine()end
 end
 if priceArchive.server~=cfg.server then defer(function()priceArchive:open(cfg.server)end)end
 imgui.TextColored(accent,'Сервер: '..servers[cfg.server+1]..' / предметов: '..#priceArchive.rows)
 if priceArchive.server==cfg.server then uiSkins.avgMarket.scanReceipt(priceArchive)end
 if imgui.Button(priceArchive.loading and 'Загрузка архива...'or 'Загрузить свежую историю')and not priceArchive.loading then defer(function()priceArchive:open(cfg.server,true)end)end
 imgui.SameLine();if imgui.Button(priceArchive.sort=='name'and 'Сортировка: название'or 'Сортировка: разница')then priceArchive.sort=priceArchive.sort=='name'and'gap'or'name'end
 boot.guiStage='archive-search';drawArchiveSearch();boot.guiStage='archive-table'
 if priceArchive.error~=''then imgui.TextWrapped(priceArchive.error)end
 if priceArchive.latest and priceArchive.latest~=''then imgui.TextColored(accent,'Последняя запись в архиве: '..priceArchive.latest..'. Сверяй дату — это не цена на сегодня.')end
 local rows=priceArchive:query(ffi.string(archiveQuery));local pages=math.max(1,math.ceil(#rows/50))
 if imgui.Button('Назад##archive')then priceArchive.page=math.max(1,priceArchive.page-1)end;imgui.SameLine()
 imgui.Text(priceArchive.page..' / '..pages..' · найдено '..#rows);imgui.SameLine()
 if imgui.Button('Далее##archive')then priceArchive.page=math.min(pages,priceArchive.page+1)end
 imgui.Columns(6,'##archiveTable',true)
 for _,header in ipairs({'Предмет','Заточка','Покупки','Продажи','Разница','Дата'})do imgui.Text(header);imgui.NextColumn()end
 imgui.Separator()
 local first=(priceArchive.page-1)*50+1
 for index=first,math.min(first+49,#rows)do
  local row=rows[index]
  if imgui.Selectable(row.name..'##arc'..index,priceArchive.selected==row)then priceArchive.selected=row end;imgui.NextColumn()
  imgui.Text('+'..row.upgrade);imgui.NextColumn()
  imgui.Text(row.buy and string.format('%.0f',row.buy.price)or '—');imgui.NextColumn()
  imgui.Text(row.sell and string.format('%.0f',row.sell.price)or '—');imgui.NextColumn()
  imgui.Text(row.gap and string.format('%.0f',row.gap)or '—');imgui.NextColumn()
  imgui.Text(row.updated);imgui.NextColumn()
 end
 imgui.Columns(1);imgui.Separator()
 local selected=priceArchive.selected
 if selected then
  imgui.TextColored(accent,selected.name..' — история, до 90 записей')
  for _,side in ipairs({'buy','sell'})do
   local record=selected[side]
   if record then
    local history=record.history;local points=ffi.new('float[?]',#history)
    for i=1,#history do points[i-1]=history[#history-i+1].price end
    imgui.PlotLines(side=='buy'and 'Покупки##history'or 'Продажи##history',points,#history,0,nil,nil,nil,imgui.ImVec2(-1,110))
    imgui.TextDisabled(history[#history].date..' → '..history[1].date..' / '..#history..' записей (не календарных дней)')
   end
  end
 end
 imgui.TextWrapped('Разница считается только для записей одной даты. Это не гарантированная прибыль. Источник: открытый архив FREYM1337/forumnick; сведения об авторах сохранены.')
end


-- Updates: pinned own stable channel; only one text Lua file.
local releaseVersion=boot.version
local updater={state='Проверка обновлений ожидается.',busy=false,available=false,seq=0,lastCheck=0}
local checkUpdates,installUpdate,pollUpdates,sha256
do
 local url='https://raw.githubusercontent.com/xromxgame-lgtm/-/shva-updates/SHVA_Helper/manifest.json'
 local prefix='https://raw.githubusercontent.com/xromxgame-lgtm/-/'
 local suffix='/SHVA_Helper/releases/BROOKS_Helper.lua'
 local limit=2097152
 local function read(path,max)
  local f=io.open(path,'rb');if not f then return nil end
  local data=f:read(max+1);f:close();if data and #data<=max then return data end
 end
 local function parts(v,suffixAllowed)
  if type(v)~='string' or #v>80 then return nil end
  local a,b,c=v:match(suffixAllowed and '^(%d+)%.(%d+)%.(%d+)[%w%.%-]*$' or '^(%d+)%.(%d+)%.(%d+)$')
  if not a or #a>6 or #b>6 or #c>6 then return nil end
  return {tonumber(a),tonumber(b),tonumber(c)}
 end
 local function newer(v)
  local a,b=parts(v,false),parts(releaseVersion,true)
  if not a or not b then return false end
  for i=1,3 do if a[i]~=b[i]then return a[i]>b[i]end end
  return false
 end
 local function validate(m)
  if type(m)~='table' or m.schema~=1 or m.channel~='stable' or m.files~=nil or not parts(m.version,false) then return false end
  if type(m.size)~='number' or m.size<1 or m.size>limit or m.size~=math.floor(m.size) then return false end
  if type(m.sha256)~='string' or #m.sha256~=64 or m.sha256:find('[^%x]')then return false end
  if type(m.url)~='string' or m.url:sub(1,#prefix)~=prefix or m.url:sub(-#suffix)~=suffix then return false end
  local commit=m.url:sub(#prefix+1,-#suffix-1)
  return #commit==40 and not commit:find('[^%x]')
 end
 sha256=function(data)
 local bit=require 'bit'
 local band,bxor,bnot,ror,rshift=bit.band,bit.bxor,bit.bnot,bit.ror,bit.rshift
 local K={0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2}
 local H={0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19}
 local bits=#data*8
 data=data..'\128'..string.rep('\0',(55-#data)%64)..string.char(0,0,0,0,band(rshift(bits,24),255),band(rshift(bits,16),255),band(rshift(bits,8),255),band(bits,255))
 for pos=1,#data,64 do
  local w={}
  for i=0,15 do local a,b,c,d=data:byte(pos+i*4,pos+i*4+3);w[i]=a*16777216+b*65536+c*256+d end
  for i=16,63 do local a,b=w[i-15],w[i-2];w[i]=bit.tobit(w[i-16]+bxor(ror(a,7),ror(a,18),rshift(a,3))+w[i-7]+bxor(ror(b,17),ror(b,19),rshift(b,10)))end
  local a,b,c,d,e,f,g,h=unpack(H)
  for i=0,63 do
   local t=bit.tobit(h+bxor(ror(e,6),ror(e,11),ror(e,25))+bxor(band(e,f),band(bnot(e),g))+K[i+1]+w[i])
   local u=bit.tobit(bxor(ror(a,2),ror(a,13),ror(a,22))+bxor(band(a,b),band(a,c),band(b,c)))
   h,g,f,e,d,c,b,a=g,f,e,bit.tobit(d+t),c,b,a,bit.tobit(t+u)
  end
  local v={a,b,c,d,e,f,g,h};for i=1,8 do H[i]=bit.tobit(H[i]+v[i])end
 end
 local out={};for i=1,8 do out[i]=bit.tohex(H[i])end;return table.concat(out)
end

 local function hash(data)local ok,h=pcall(sha256,data);return ok and h or nil end
 local function err(s)updater.state=s;updater.busy=false;updater.available=false;updater.popup=false end
 local function begin(kind,where)
  if updater.busy then return end
  updater.seq=updater.seq+1;local seq=updater.seq
  updater.path=root..'/brooks-update-'..os.time()..'-'..seq..'.tmp'
  local collision=io.open(updater.path,'rb');if collision then collision:close();err('Временный файл уже существует.');return end
  updater.busy=true;updater.kind=kind;updater.started=os.time();updater.done=false
  local ok=pcall(downloadUrlToFile,where,updater.path,function(_,status)
   if updater.seq==seq and updater.busy and status==moonloader.download_status.STATUSEX_ENDDOWNLOAD then updater.done=true end
  end)
  if not ok then err('Загрузка не началась.')end
 end
 checkUpdates=function()
  if updater.busy or updater.installed or os.time()-updater.lastCheck<30 then return end
  updater.lastCheck=os.time()
  if type(downloadUrlToFile)~='function'then err('Загрузчик MoonLoader недоступен.');return end
  updater.state='Проверяем новую версию...';begin('manifest',url)
 end
 installUpdate=function()
  if updater.busy or not updater.available or not validate(updater.manifest)then return end
  updater.popup=false;updater.state='Загружаем '..updater.manifest.version..'...';begin('script',updater.manifest.url)
 end
 -- Exclusive creation and same-volume replacement; never remove the live script.
 local function replace(data,expected)
  local target=thisScript().path
  if type(target)~='string' or target:find('[^ -~]') then return false,'Путь не поддерживается.' end
  if type(thisScript().reload)~='function'then return false,'Перезагрузка скрипта недоступна.'end
  local old=read(target,limit);if not old or not hash(old)then return false,'Текущий файл не прочитан.'end
  local oldHash=hash(old)
  local stamp=os.time()..'-'..updater.seq
  local stage=target..'.update-'..stamp..'.new'
  local backup=target..'.update-'..stamp..'.bak'
  local ok,result,why=pcall(function()
   ffi.cdef[[
     void* __stdcall CreateFileA(const char*,unsigned long,unsigned long,void*,unsigned long,unsigned long,void*);
     int __stdcall WriteFile(void*,const void*,unsigned long,unsigned long*,void*);
     int __stdcall FlushFileBuffers(void*);
     int __stdcall CloseHandle(void*);
     int __stdcall MoveFileExA(const char*,const char*,unsigned long);
   ]]
   local win=ffi.load('kernel32')
   local function exclusive(path,bytes)
    local h=win.CreateFileA(path,0x40000000,0,nil,1,0x80,nil)
    if h==nil or h==ffi.cast('void*',-1)then return false end
    local n=ffi.new('unsigned long[1]')
    local written=win.WriteFile(h,bytes,#bytes,n,nil)~=0 and tonumber(n[0])==#bytes
    local flushed=written and win.FlushFileBuffers(h)~=0
    local closed=win.CloseHandle(h)~=0
    return flushed and closed
   end
   if not exclusive(backup,old) or hash(read(backup,limit)or '')~=oldHash then return false,'Резервная копия не проверена.'end
   if not exclusive(stage,data) or hash(read(stage,limit)or '')~=expected then return false,'Файл обновления не проверен.'end
   if hash(read(target,limit)or '')~=oldHash then return false,'Исходный файл изменился.'end
   if win.MoveFileExA(stage,target,9)==0 then return false,'Замена файла не удалась.'end
   if hash(read(target,limit)or '')~=expected then return false,'Проверка записи не прошла. Копия сохранена.'end
   return true
  end)
  if not ok then return false,'Windows не разрешила безопасную замену.'end
  return result,why
 end
 pollUpdates=function()
  -- The file watcher normally reloads automatically. A single delayed fallback avoids racing that watcher.
  if updater.reloadAfter then
   if os.time()>=updater.reloadAfter then
    updater.reloadAfter=nil
    local ok=pcall(function()thisScript():reload()end)
    if not ok then updater.state='Версия сохранена. Перезагрузка BROOKS не удалась.'end
   end
   return
  end
  if updater.installed then return end
  if updater.remindAt and os.time()>=updater.remindAt and updater.available and not updater.busy then updater.popup=true;updater.remindAt=nil end
  if updater.request then local a=updater.request;updater.request=nil;if a=='install'then installUpdate()elseif a=='check'then updater.lastCheck=0;checkUpdates()end end
  if not updater.busy then if os.time()-updater.lastCheck>=180 then checkUpdates()end;return end
  if os.time()-updater.started>30 then updater.seq=updater.seq+1;err('Сервер обновлений не ответил.');return end
  if not updater.done then return end
  updater.busy=false
  local data=read(updater.path,updater.kind=='manifest'and 32768 or limit);os.remove(updater.path)
  if not data then err('Ошибка чтения загрузки.');return end
  if updater.kind=='manifest'then
   local ok,m=pcall(decodeJson,data)
   if not ok or not validate(m)then err('Нет проверенной стабильной версии.');return end
   if not newer(m.version)then updater.available=false;updater.popup=false;updater.manifest=nil;updater.remindAt=nil;updater.state='Установлена актуальная версия: '..releaseVersion;return end
   local same=updater.manifest and updater.manifest.version==m.version;local show=updater.popup==true;if not same then updater.remindAt=nil;show=updater.dismissed~=m.version end;updater.manifest=m;updater.available=true;updater.popup=show;updater.state='Доступна версия '..m.version
  else
   local m=updater.manifest
   if not validate(m)or not newer(m.version)or #data~=m.size or hash(data)~=m.sha256:lower()or data:byte(1)==27 or not loadstring(data,'BROOKS update')then err('Проверка обновления не пройдена.');return end
   local ok,why=replace(data,m.sha256:lower())
   if not ok then err(why);return end
   updater.available=false;updater.installed=true;updater.popup=false;updater.state='Обновление установлено. Перезагружаем только BROOKS...'
   boot:record('update-installed',m.version)
   updater.reloadAfter=os.time()+3
  end
 end
 boot.updateTick=pollUpdates
end
imgui.OnFrame(function()return updater.popup==true and not updater.busy and updater.available end,function(player)
 player.HideCursor=false;player.LockPlayer=false
 local sw,sh=getScreenResolution()
 imgui.SetNextWindowPos(imgui.ImVec2(sw/2-230,sh/2-115),imgui.Cond.Appearing)
 imgui.SetNextWindowSize(imgui.ImVec2(460,230),imgui.Cond.Always)
 if imgui.Begin('BROOKS | Новая версия###BROOKSUpdate',nil,imgui.WindowFlags.NoResize+imgui.WindowFlags.NoCollapse)then
  imgui.TextColored(accent,'Доступно обновление '..updater.manifest.version)
  imgui.TextWrapped('Установлено: '..releaseVersion..'. Обновляется только BROOKS Helper, без перезапуска игры.')
  imgui.Separator()
  if imgui.Button('Обновить сейчас',imgui.ImVec2(-1,40))then updater.request='install';updater.popup=false end
  if imgui.Button('Обновить позже',imgui.ImVec2(-1,34))then updater.dismissed=updater.manifest.version;updater.popup=false end
  if imgui.Button('Напомнить через 30 минут',imgui.ImVec2(-1,34))then updater.remindAt=os.time()+1800;updater.popup=false end
 end
 imgui.End()
end)
-- Payday journal: passive server-message accounting; no outgoing game actions.
local function makePaydayJournal(options)
 local J={contexts={},current=nil,pending={},toasts={},error='',period='today',page=1,hooks=false}
 local function contains(s,part)return s:find(part,1,true)~=nil end
 local function clip(s,n)
  if #s<=n then return s end
  while n>0 do local nextByte=s:byte(n+1);if not nextByte or nextByte<128 or nextByte>191 then break end;n=n-1 end
  return s:sub(1,n)
 end
 local function normalize(raw)
  if type(raw)~='string'or #raw>8192 then return end
  local s=options.normalize and options.normalize(raw)or raw
  s=s:gsub('{%x%x%x%x%x%x%x%x}',''):gsub('{%x%x%x%x%x%x}',''):gsub('^%[%d%d:%d%d:%d%d%]%s*',''):gsub('\194\160',' '):gsub('[\r\n\t]',' '):gsub('%s+',' '):match('^%s*(.-)%s*$')
  if #s==0 or #s>2048 then return end
  return s
 end
 local function playerMessage(s)
  return contains(s,'[sHEVA')or contains(s,'[sheva_helper]')or contains(s,'[brooks helper]')or contains(s,'[vip')or contains(s,'[premium]')or contains(s,'[forever]')or contains(s,'[реклама]')or contains(s,'[news')or contains(s,'[новости]')or contains(s,'[семья]')or contains(s,'[альянс]')or contains(s,'говорит:')or contains(s,'кричит:')or contains(s,'шепчет:')or s:match('[^%s%[%]]+%[%d+%]%s*:')~=nil
 end
 local function number(raw)
  raw=raw:gsub('^%s+',''):gsub('%s+$',''):gsub('[.,]+$','')
  if raw:find('[., ]')then
   local grouped=raw:gsub(' +',' ')
   local sep=grouped:match('(%D)')
   if not sep then return end
   local separators=grouped:gsub('%d','');if separators:gsub('%'..sep,'')~=''then return end
   local chunks={};for n in grouped:gmatch('%d+')do chunks[#chunks+1]=n end
   if #chunks<2 or #chunks[1]>3 then return end
   for i=2,#chunks do if #chunks[i]~=3 then return end end
   raw=table.concat(chunks)
  end
  if not raw:match('^%d+$')then return end
  local n=tonumber(raw);if n and n>=0 and n<=1000000000000 then return n end
 end
 local function money(s)
  -- Match only one identifiable amount; a balance, deduction or multi-currency
  -- statement is not a credit without an unambiguous positive amount.
  if s:find('%-%s*vc%s*%$')or s:find('%-%s*%$')or s:find('%$%s*%-')or s:find('%-%s*:cashv?:')or s:find(':cashv?:%s*%-')or
     s:find('%-%s*%d[%d%., ]*%s*%$')or s:find('%-%s*%d[%d%., ]*%s*:cashv?:')then return end
  local mark=s:gsub(':cashv:','@VC@'):gsub(':cash:','@SA@'):gsub('vc%s*%$','@VC@'):gsub('%$','@SA@')
  local _,markers=mark:gsub('@[VS][CA]@','')
  if markers~=1 then return end
  local token,raw=mark:match('(@[VS][CA]@)%s*%+?%s*([%d][%d%., ]*)')
  if not token then raw,token=mark:match('([%d][%d%., ]*)%s*(@[VS][CA]@)')end
  local n=raw and number(raw)
  if n then return n,token=='@VC@'and 'VC$'or '$'end
 end

 -- Payday V2: read a bank receipt, not arbitrary chat amounts.
 local function receiptClean(raw)
  return raw:gsub('\194\160',' '):gsub('\226\128\175',' '):gsub('\226\136\146','-')
   :gsub('&nbsp;',' '):gsub('&#160;',' '):gsub(':[uU]%x+:','')
   :gsub('<[^>]+>',''):gsub('^%s*[%[%]%-–—*•]+%s*',''):gsub('^%s+',''):gsub('%s+$','')
 end
 local function receiptMoney(unit)
  unit=unit:gsub('^%s+',''):gsub('%s+$','')
  if unit=='' or unit:find('-',1,true) then return end
  local s=unit:lower():gsub(':cashv:','@VC@'):gsub(':cash:','@SA@'):gsub('vc%s*%$','@VC@'):gsub('%$','@SA@')
  s=s:gsub('руб%.?%s*$','@SA@')
  s=s:gsub('^%s*%+%s*',''):gsub('^%s*',''):gsub('[%!%.%s]+$','')
  local s1,a,s2=s:match('^(@[VS][CA]@)%s*%+?%s*([%d][%d%., ]*)%s*(@[VS][CA]@)$')
  if s1 and s2~=s1 then return end
  if not a then s1,a=s:match('^(@[VS][CA]@)%s*%+?%s*([%d][%d%., ]*)$')end
  if not a then a,s1=s:match('^([%d][%d%., ]*)%s*(@[VS][CA]@)$')end
  local n=a and number(a)
  if n~=nil then return n,s1=='@VC@'and 'VC$'or '$'end
 end
 local function receiptAmount(raw)
  local t=receiptClean(raw):gsub("^%s*|%s*","")
  if t=='' or playerMessage(t) then return end
  local label,value=t:match('^([^:]+)%s*:%s*(.+)$')
  if not label then return end
  label=label:gsub('^%s*%[[^%]]+%]%s*',''):gsub('%s+$','')
  local k,agg
  if label=='текущая сумма на депозите'or label=='баланс депозита'or label=='сумма на депозите' then
   local delta=value:match('%(%s*%+%s*([^()]*)%)%s*[%.%!]*$')
   if not delta then return nil,true end
   local n,c=receiptMoney(delta)
   if n~=nil then return {kind='deposit',amount=n,currency=c},true end
   return nil,true
  elseif label=='общая заработная плата'or label=='общая зарплата'or label=='итого зарплата'or label=='итого заработная плата' then
   k,agg='salary',true
  elseif label=='зарплата'or label=='начислено зарплаты'or label=='ваша зарплата'or label=='заработная плата'or label=='выплаченная зарплата'
      or label:match('^зарплата на работ')or label:match('^заработная плата на работ')or label:match('^зарплата за работ') then
   k='salary'
  elseif label=='зарплата организации'or label=='зарплата фракции'or label=='зарплата в организации'or label=='зарплата во фракции'
      or label=='заработная плата организации'or label=='заработная плата во фракции'or label=='зарплата от организации' then
   k='salary_org'
  elseif label=='проценты по депозиту'or label=='проценты с депозита'or label=='проценты от депозита'
      or label=='процент по депозиту'or label=='доход по депозиту'or label=='доход с депозита'
      or label=='выплата по депозиту'or label=='прибыль с депозита'or label=='проценты по вкладу'or label=='начислено процентов' then
   k='deposit'
  elseif label=='бонус payday'or label=='бонус пейдея'or label=='премия к зарплате'or label=='бонус к зарплате' then
   k='bonus'
  else return end
  local n,c=receiptMoney(value)
  if n~=nil then return {kind=k,amount=n,currency=c,salaryAggregate=agg,paydayBonus=(k=='bonus')or nil},true end
  return nil,true
 end

 local cashKind={salary=true,salary_org=true,deposit=true,bonus=true}
 function J:isPaydayCredit(e)
  return cashKind[e.kind] and e.includedInPaydaySalary~=true and (e.kind~='bonus'or e.paydayBonus==true or e.reason=='Payday')
 end
 function J:trade(text)
  local low=options.fold(text)
  local clean=low:gsub(':[uU]%x+:',''):gsub('^%s+',''):gsub('^%[[^%]]+%]%s*','')
  if playerMessage(low)or contains(low,'не удалось')or contains(low,'вы не продали')or contains(low,'не был продан')or contains(low,'выставлен на продажу')or contains(low,'снят с продажи')or contains(low,'предлагает')then return end
  local market=contains(low,'центральн')and (contains(low,'рынок')or contains(low,'рынке')or contains(low,'рынка')or contains(low,'рынке:'))
  market=market or contains(low,'в вашей лавке')or contains(low,'из вашей лавки')or contains(low,'вашей лавки')or clean:match('^лавка%s*:')
  local bought=contains(clean,'вы купили')or contains(clean,'вы приобрели')or contains(clean,'вам продал')or contains(clean,'вам продали')or contains(clean,'вы скупили')
  if bought then return 'purchase',market and 'market'or 'other',money(low) end
  local sale=contains(clean,'вы продали')or contains(clean,'купил у вас')or contains(clean,'купила у вас')or contains(clean,'купили у вас')
    or contains(clean,'у вас купил')or contains(clean,'у вас купили')or contains(clean,'приобрел у вас')or contains(clean,'приобрёл у вас')
    or contains(clean,'ваш товар продан')or contains(clean,'ваш предмет продан')or contains(clean,'ваш лот продан')
    or (market and (contains(clean,'ваш товар куп')or contains(clean,'ваши товары куп')or contains(clean,'в вашей лавке куп')or contains(clean,'с вашей лавки куп')))
  if sale then return 'sale',market and 'market'or 'other',money(low)end
 end
 function J:sales(rows,from,untilAt)
  local out={market={n=0,missing=0},other={n=0,missing=0}}
  for _,e in ipairs(rows or {})do
   if e.kind=='sale'and (not from or e.ts>=from)and (not untilAt or e.ts<untilAt)then
    local a=out[e.venue]or out.other;a.n=a.n+1
    if type(e.amount)=='number'and(e.currency=='$'or e.currency=='VC$')then a[e.currency]=(a[e.currency]or 0)+e.amount else a.missing=a.missing+1 end
   end
  end
  return out
 end
 function J:tradeToday()
  local now=options.now()
  local d=os.date('*t',now);d.hour=0;d.min=0;d.sec=0
  local day=os.time(d)
  local result={sale={n=0,missing=0},purchase={n=0,missing=0}}
  for _,e in ipairs(self.current and self.current.events or {})do
   local t=result[e.kind]
   if t and type(e.ts)=='number'and e.ts>=day and e.ts<=now then
    t.n=t.n+1
    if type(e.amount)=='number'and e.amount>=0 and e.amount<=1000000000000 and(e.currency=='$'or e.currency=='VC$')then
     t[e.currency]=(t[e.currency]or 0)+e.amount
    else t.missing=t.missing+1 end
   end
  end
  return result
 end
 function J:cashToday(fromId,toId)
  local now=options.now()
  local date=os.date('*t',now);date.hour=0;date.min=0;date.sec=0
  local day=os.time(date)
  local totals={salary={},salary_org={},deposit={},bonus={},sum={},missing=0,count=0}
  for _,e in ipairs(self.current and self.current.events or {})do
   if self:isPaydayCredit(e)and e.ts>=day and e.ts<=now and (not fromId or e.id>fromId)and(not toId or e.id<=toId)then
    local currency=e.currency
    if not currency and e.amount~=nil then local n,c=money(options.fold(e.raw));if n==e.amount then currency=c end end
    if e.amount~=nil and(currency=='$'or currency=='VC$')then
     local row=totals[e.kind];row[currency]=(row[currency]or 0)+e.amount
     totals.sum[currency]=(totals.sum[currency]or 0)+e.amount;totals.count=totals.count+1
    else totals.missing=totals.missing+1 end
   end
  end
  return totals
 end
 function J:bankHeader(text)
  local low=options.fold(normalize(text)or ''):gsub(':[uU]%x+:',''):gsub('^[_~%= %-%s]+',''):gsub('[_~%= %-%s]+$',''):gsub('^%s+',''):gsub('%s+$','')
  return low=='банковский чек'or low=='payday'or low=='пейдей'or low=='[payday]'or low=='[пейдей]'
 end
 function J:bankLines(text,source)
  local any=false
  for line in text:gsub('<[bB][rR]%s*/?>','\n'):gmatch('[^\r\n]+')do if self:ingest(line,source,true)then any=true end end
  return any
 end

 local function rewardLabel(x)
  if type(x)~='string'then return end
  x=x:gsub('^%s*:[uU]%x+:%s*',''):gsub('^%s*',''):gsub('[%s.!]+$','')
  local q=x:match('^«(.-)»')or x:match('^"([^"]+)"')or x:match("^'([^']+)'")
  if q then x=q end
  if x==''or #x>190 then return end
  return clip(x,180)
 end
 local function chestName(x)
  local label=rewardLabel(x)
  if not label then return end
  label=uiSkins.resolveItems(label)
  local low=options.fold(label)
  if low:match('^ларец')or low:match('^ларца')or low:match('^кейс')or low:match('^сундук')or low:match('^бокс')or low:match('^шкатул')or low:match('^case ')then return label end
 end
 local function vehiclePrize(x)
  local low=options.fold(x or '')
  local model
  for _,prefix in ipairs({'автомобиль:','автомобиль ','авто:','машина:','транспорт:','транспортное средство:','сертификат на автомобиль ','сертификат на транспорт '})do
   if low:sub(1,#prefix)==prefix then model=rewardLabel(x:sub(#prefix+1));break end
  end
  return model
 end
 local function itemKey(s)
  return type(s)=='string'and options.fold(uiSkins.resolveItems(s)):gsub('ё','е'):gsub('«',''):gsub('»',''):gsub('"',''):gsub('%s+',' '):gsub('^%s+',''):gsub('%s+$','')or nil
 end
 function J:chestLine(text,ctx)
  if not text then return end
  local low=options.fold(text)
  local prefix='^%[[^%]]+%]%s*'
  local clean=text:gsub(prefix,'')
  low=low:gsub(prefix,'')
  local who=low:match('^игрок%s+([a-z0-9_]+)%s+использовал%s+')or low:match('^удача улыбнулась игроку%s+([a-z0-9_]+)%s+при открытии%s+')
  local nick=ctx.owner:match('|([^|]+)$')
  if who and (not nick or who~=options.fold(nick))then return 'foreign' end
  local _,left=low:find('^игрок%s+[a-z0-9_]+%s+использовал%s+')
  if not left then _,left=low:find('^удача улыбнулась игроку%s+[a-z0-9_]+%s+при открытии%s+')end
  local action
  if not left then
   _,left=low:find('^вы открыли%s+')
   if not left then _,left=low:find('^вы использовали%s+')end
   if not left then _,left=low:find('^вы вскрыли%s+')end
   action=left~=nil
  end
  if not left then return end
  local cut=low:find('%s+и%s+выиграл%s+',left+1)or low:find('%s+и%s+он%s+выиграл%s+',left+1)or low:find('%s+и%s+получил%s+',left+1)
  local name=chestName(clean:sub(left+1,cut and cut-1 or #clean))
  if not name then return end
  if cut then
   local _,stop=low:find('%s+и%s+выиграл%s+',cut)
   if not stop then _,stop=low:find('%s+и%s+он%s+выиграл%s+',cut)end
   if not stop then _,stop=low:find('%s+и%s+получил%s+',cut)end
   local result=rewardLabel(clean:sub(stop+1))
   if result then
    local fold=options.fold(result)
    for _,label in ipairs({'легендарный приз:','предмет:','награду:','приз:'})do
     if fold:sub(1,#label)==label then result=rewardLabel(result:sub(#label+1));break end
    end
    if result then
     -- An ellipsis is a truncated broadcast, not an exact car or item name.
     if clean:find('...',1,true)or clean:find('…',1,true)then return 'open',name end
     return 'reward',name,result,vehiclePrize(result)
    end
   end
  end
  if action then return 'open',name end
 end
 local function recentMatch(ctx,name,now)
  local key=itemKey(name)
  if not key or key==''then return end
  for i=#ctx.events,math.max(1,#ctx.events-9),-1 do
   local prev=ctx.events[i]
   if now-prev.ts>3 then break end
   if prev.kind=='item'and itemKey(prev.item)==key then return prev end
  end
 end

 local function rewardReason(low)
  if contains(low,'ежедневного бонуса')or contains(low,'ежедневный бонус')then return 'Ежедневный бонус' end
  if contains(low,'за активацию промокода')or contains(low,'по промокоду')or low:find('^%[промокод')then return 'Активация промокода' end
  if contains(low,'за выполнение задания')or contains(low,'за выполнение квеста')then
   return contains(low,'квеста')and'Выполнение квеста'or'Выполнение задания'
  end
  if contains(low,'за открытие ларца')or contains(low,'из ларца')then return 'Открытие ларца' end
  if contains(low,'за открытие кейса')or contains(low,'из кейса')then return 'Открытие кейса' end
  if contains(low,'подарок от ')or contains(low,'вам подарил')or contains(low,'подарил вам')then return 'Подарок от игрока' end
  if contains(low,'за участие в мероприятии')or contains(low,'за победу в мероприятии')then return 'Игровое мероприятие' end
  if low:find('^%[payday%]')or low:find('^%[пейдей%]')or contains(low,'за payday')or contains(low,'за пейдей')or
    contains(low,'во время payday')or contains(low,'во время пейдея')then return 'Payday' end
 end
 local function otherPlayersStock(low)
  return (contains(low,'склад фракции')or contains(low,'склад организации')or contains(low,'склад семьи')or contains(low,'склад банды'))
     and (contains(low,'доставил')or contains(low,'доставила')or contains(low,'добавлено'))
 end
 function J:parse(raw,source,bank)
  local text=normalize(raw);if not text then return end
  local low=options.fold(text);if otherPlayersStock(low)or playerMessage(low)or contains(low,'не начислен')or contains(low,'не выплачен')or contains(low,'не удалось')or contains(low,'вы не получили')then return end
  local clean=low:gsub(':[uU]%x+:',''):gsub('^%s+',''):gsub('^%[[^%]]+%]%s*',''):gsub('^%s*[%-%*]%s*','')
  local awarded=contains(low,'вам начислен')or contains(low,'вы получили')or contains(low,'вам выдан')or contains(low,'вам выплачен')or contains(low,'начислено')or contains(low,'начислены')or contains(low,'зачислен')or contains(low,'выплачена')or contains(low,'получен предмет')or contains(low,'получена награда')
  local sent=contains(low,'отправлен')or contains(low,'помещен')or contains(low,'помещён')or contains(low,'перемещен')or contains(low,'перемещён')or contains(low,'добавлен')
  local storage=contains(low,'хранилищ')or contains(low,'storage')or contains(low,'сторадж')or contains(low,'на склад')or contains(low,'на ваш склад')or contains(low,'в ваш склад')
  local inventory=contains(low,'в инвентарь')or contains(low,'в ваш инвентарь')or contains(low,'в твой инвентарь')
    or contains(low,'в вашем инвентаре')or contains(low,'в твоём инвентаре')or contains(low,'в инвентаре')
  local destination=inventory and (not storage and 'inventory'or'unspecified')or(storage and'storage'or'unspecified')
  local field=contains(low,':')
  local reason=rewardReason(low)
  if reason=='Подарок от игрока'then
   local k=low:find('подарок от ',1,true)
   local nick=k and text:sub(k+#'подарок от '):match('^([A-Za-z0-9_]+)')or nil
   if not nick then nick=text:match('([A-Za-z0-9_]+)%s+подарил вам')end
   if nick and #nick>=2 and #nick<=32 then reason='Подарок от '..nick end
  end
  local e={raw=text,source=source or'chat',reason=reason}
  local trade,venue,paid,unit=self:trade(text)
  if trade=='purchase'then e.kind='purchase';e.venue=venue;e.amount=paid;e.currency=unit;return e end
  if trade=='sale'then e.kind='sale';e.venue=venue;e.amount=paid;e.currency=unit;return e end
  if bank then
   local field,recognized=receiptAmount(low)
   if field then
    field.raw=text;field.source=source or 'chat';return field
   end
   if recognized then return end
  end
  -- Older labels remain available for receipts from other server versions.
  if bank and (clean:match('^текущая сумма на депозите%s*:')or clean:match('^баланс депозита%s*:'))then
   local delta=clean:match('%(%s*%+%s*([^()]*)%)%s*[%.%!]*$')
   local amount,unit
   if delta then amount,unit=money(delta)end
   if amount~=nil then e.kind='deposit';e.amount=amount;e.currency=unit;return e end
   return
  end
  if bank and (clean:match('^общая заработная плата%s*:')or clean:match('^общая зарплата%s*:'))then
   local amount,unit=money(low)
   if amount~=nil then e.kind='salary';e.amount=amount;e.currency=unit;e.salaryAggregate=true;return e end
   return
  end
  local payday=self:bankHeader(text)
  if payday and not contains(low,'кейс')and not contains(low,'бокс')and not contains(low,'case')and not contains(low,'предмет')and not contains(low,'награда')and not contains(low,'приз')and not contains(low,'зарплат')and not contains(low,'депозит')then e.kind='payday';return e end
  local deposit=contains(clean,'депозит')or contains(clean,'по вкладу')or contains(clean,'с вклада')
  local interest=contains(clean,'процент')or contains(clean,'доход')or contains(clean,'прибыл')
  local depositField=(bank and clean:match('^депозит%s*:'))or clean:match('^процент[ыа]? по депозиту%s*:')or clean:match('^проценты с депозита%s*:')or clean:match('^доход по депозиту%s*:')
  if deposit and not contains(clean,'баланс')and not contains(clean,'пополнен')and not contains(clean,'снят')and not contains(clean,'сумма депозита')and
     (depositField or(interest and(awarded or bank and field))or(bank and clean:match('^выплата по депозиту%s*:')))then
   e.kind='deposit';e.amount,e.currency=money(low);return e
  end
  local salary=contains(clean,'зарплат')or contains(clean,'заработная плата')
  local salaryField=clean:match('^зарплата[^:]*:')or clean:match('^заработная плата[^:]*:')or clean:match('^начислено зарплаты%s*:')
  if salary and not contains(clean,'до следующ')and not contains(clean,'снята')and not contains(clean,'налог')and not contains(clean,'ваша зарплата составляет')and (awarded or salaryField or bank and (clean:match('^ваша зарплата%s')or clean:match('^зарплата%s'))and money(low)~=nil)then
   e.kind=(contains(clean,'организац')or contains(clean,'фракц'))and 'salary_org'or 'salary'
   e.amount,e.currency=money(low);return e
  end
  local itemWord=contains(low,'кейс')or contains(low,'бокс')or contains(low,'предмет')or contains(low,'награда')or contains(low,'case')or contains(low,'box')
    or contains(low,'талон:')or contains(low,'приз')or contains(low,'подарок от ')or contains(low,'подарил вам')
  local personal=contains(low,'вы получили')or contains(low,'вам выдан')or contains(low,'вам начислен')or contains(low,'в ваше хранилище')or contains(low,'на ваш склад')
  if ((awarded or reason and reason:find('Подарок от ',1,true)) and itemWord)or((storage or inventory) and sent and (personal or itemWord))then
   e.kind='item';e.destination=destination
   local begin,finish=low:find('предмет%s*:%s*')
   if not finish then begin,finish=low:find('награда%s*:%s*')end
   if not finish then begin,finish=low:find('приз%s*:%s*')end
   local voucher=low:find('талон%s*:%s*')
   local cage=low:find(' из ларца',1,true)or low:find(' за открытие ларца',1,true)or low:find(' из кейса',1,true)or low:find(' за открытие кейса',1,true)
   if cage then
    local tail=text:sub(cage)
    local quoted=tail:match('«(.-)»')or tail:match('"([^"]+)"')or tail:match("'([^']+)'")
    local box=quoted and rewardLabel(quoted)
    if not box then
     local prefix=options.fold(tail)
     for _,rule in ipairs({{' из ларца ','Ларец '},{' за открытие ларца ','Ларец '},{' из кейса ','Кейс '}})do
      if prefix:sub(1,#rule[1])==rule[1]then
       local rest=rewardLabel(tail:sub(#rule[1]+1):match('^([^,;.!]+)'))
       if rest and #rest<=100 then box=rule[2]..rest end
       break
      end
     end
    end
    if box then e.chest=box;e.reason='Открытие: '..box end
   end
   local name=voucher and text:sub(voucher)or(finish and text:sub(finish+1)or text:match(':%s*(.+)'))
   if not name then
    for _,word in ipairs({'кейс','бокс','case','box'})do local i=low:find(word,1,true);if i then name=text:sub(i);break end end
   end
   if name then
    local folded=options.fold(name)
    for _,suffix in ipairs({'. он отправлен',' был отправлен',' была отправлена',' отправлен в ',' отправлен на ',' в хранилище',' на склад',
     ' за выполнение ежедневного бонуса',' за ежедневный бонус',' за активацию промокода',' по промокоду',' за выполнение задания',' за выполнение квеста',
     '. предмет добавлен','. награда уже',' добавлен в ',' добавлена в ',' помещён в ',' помещен в ',' помещена в ',' в ваш инвентарь',' в инвентарь',' в вашем инвентаре',' в инвентаре',
     ' за открытие ларца',' из ларца',' за открытие кейса',' из кейса',' за участие в мероприятии',' за победу в мероприятии',' за payday',' за пейдей',' во время payday',' во время пейдея'})do
     local i=folded:find(suffix,1,true);if i then name=name:sub(1,i-1);folded=options.fold(name)end
    end
    name=name:match('^%s*(.-)%s*$'):gsub('[.]+$','')
    local count,stem
    if not name:find(',',1,true)and not name:find(';',1,true)then
     stem,count=name:match('^(.-)%s*%(%s*(%d+)%s*шт%.?%s*%)%s*$')
     if not count then stem,count=name:match('^(.-)%s+(%d+)%s*шт%.?%s*$')end
     if not count then stem,count=name:match('^(.-)%s+[xX]%s*(%d+)%s*$')end
     if not count then stem,count=name:match('^(.-)%s+×%s*(%d+)%s*$')end
     if not count then stem,count=name:match('^(.-)%s+х%s*(%d+)%s*$')end
    end
    local n=tonumber(count)
    if n and n>=1 and n<=1000000 and stem~=''then name=stem;e.quantity=n end
    if name~=''then e.item=clip(name,180);e.vehicle=vehiclePrize(name)end
   end
   return e
  end
  if awarded and(contains(low,'премия')or contains(low,'бонус')or contains(low,'денежная награда'))then e.kind='bonus';e.amount,e.currency=money(low);e.paydayBonus=(bank and reason=='Payday')or nil;return e end
  if storage or payday then e.kind='notice';return e end
 end
 local kinds={payday=true,deposit=true,salary_org=true,salary=true,item=true,bonus=true,notice=true,sale=true,purchase=true}
 function J:bind()
  local ok,id=pcall(options.owner)
  if not ok or type(id)~='string'or id==''or #id>160 then self.current=nil;return end
  local ctx=self.contexts[id]
  if not ctx then
   ctx={owner=id,path=options.path(id),events={},recent={},nextId=0,dirty=false,lastSave=0};self.contexts[id]=ctx
   local data=options.read(ctx.path)
   if type(data)=='table'and data.schema==1 and data.owner==id and type(data.events)=='table'then
    for i=math.max(1,#data.events-1399),#data.events do
     local e=data.events[i]
     if type(e)=='table'and type(e.raw)=='string' then
      local kind,venue,amount,currency=self:trade(e.raw)
      if kind=='sale'then e.kind='sale';e.venue=venue;e.amount=amount;e.currency=currency;e.destination=nil;e.reason=nil;e.chest=nil;e.openedNearby=nil
      elseif kind=='purchase'then e.kind='purchase';e.venue=venue;e.amount=amount;e.currency=currency;e.destination=nil;e.reason=nil;e.chest=nil
      elseif e.kind=='payday'and not self:bankHeader(e.raw)then e.kind='notice'end
     end
     if type(e)=='table'and kinds[e.kind]and type(e.ts)=='number'and e.ts>0 and e.ts<=options.now()+86400 and type(e.raw)=='string'and #e.raw<=2048 and(type(e.amount)=='nil'or(type(e.amount)=='number'and e.amount>=0 and e.amount<=1000000000000 and e.amount==math.floor(e.amount)))then
      e.id=tonumber(e.id)or 0;e.item=type(e.item)=='string'and clip(e.item,180)or nil
      e.quantity=type(e.quantity)=='number'and e.quantity>=1 and e.quantity<=1000000 and e.quantity==math.floor(e.quantity)and e.quantity or nil
      e.source=e.source=='cef'and'cef'or(e.source=='dialog'and'dialog'or'chat');e.destination=(e.destination=='storage'or e.destination=='inventory')and e.destination or'unspecified'
      ctx.events[#ctx.events+1]=e;ctx.nextId=math.max(ctx.nextId,e.id)
      ctx.recent[options.fold(e.raw)]=e.ts
     end
    end
   end
  end
  if self.current~=ctx then self.page=1;self.toasts={}end
  self.current=ctx
 end
 function J:ingest(raw,source,bank)
  if type(raw)=='string'and #raw<=8192 and raw:find('[\r\n]')then
   local any=false
   for line in raw:gmatch('[^\r\n]+')do if self:ingest(line,source,bank)then any=true end end
   return any
  end
  local text=normalize(raw)
  local isHeader=text and self:bankHeader(text)
  if isHeader or bank then self:bind() end
  if isHeader and self.current then self.current.bankAt=options.now()end
  local inBank=bank or(self.current and self.current.bankAt and options.now()>=self.current.bankAt and options.now()-self.current.bankAt<=14)
  local e=self:parse(raw,source,inBank)
  local low=text and options.fold(text)or ''
  if inBank and not e and options.receiptSample and (contains(low,'зарплат')or contains(low,'заработн')or contains(low,'депозит')or contains(low,'процент')) and not playerMessage(low)then
   local slot=self.current and self.current.receipt
   if slot and (slot.samples or 0)<6 then
    slot.samples=(slot.samples or 0)+1
    pcall(options.receiptSample,source,clip(text,240))
   end
  end
  local couldChest=contains(low,'ларец')or contains(low,'ларца')or contains(low,'кейс')or contains(low,'сундук')or contains(low,'бокс')or contains(low,'шкатул')or contains(low,'вы использовали')or contains(low,'вы открыли')
  if not e and not couldChest then return false end
  self:bind()
  if not self.current then return false end
  local ctx=self.current;local now=options.now()
  if couldChest and (not e or (e.kind~='sale'and e.kind~='purchase'))then
   local mode,name,prize,car=self:chestLine(text,ctx)
   if mode=='foreign'then return false end
   if mode=='open'then ctx.lastChest={name=name,at=now};return false end
   if mode=='reward'then
    local prior=recentMatch(ctx,prize,now)
    if prior and not prior.reason then prior.chest=name;prior.reason='Открытие: '..name;prior.vehicle=car or prior.vehicle;ctx.dirty=true;return true,prior end
    e={kind='item',source=source or 'chat',raw=text,item=prize,chest=name,reason='Открытие: '..name,vehicle=car,destination='unspecified'}
   end
  end
  if not e then return false end
  if e.kind=='item'and not e.reason and e.item then
   local prior=recentMatch(ctx,e.item,now)
   if prior and prior.chest and prior.destination=='unspecified'and e.destination~='unspecified'then
    prior.destination=e.destination;ctx.dirty=true;return true,prior
   end
   local opened=ctx.lastChest
   if opened and now>=opened.at and now-opened.at<=4 then e.openedNearby=opened.name end
  end
  local fingerprint=options.fold(e.raw)
  if cashKind[e.kind]and e.amount~=nil and e.currency then
   fingerprint=e.kind..'|'..e.amount..'|'..e.currency..'|'..options.fold(e.raw)
   for i=#ctx.events,math.max(1,#ctx.events-90),-1 do
    local old=ctx.events[i]
    if now-old.ts>8 then break end
    if old.kind==e.kind and old.amount==e.amount and old.source~=e.source and (not not old.salaryAggregate)==(not not e.salaryAggregate) then
     local previousCurrency=old.currency;if not previousCurrency then local _,c=money(options.fold(old.raw));previousCurrency=c end
     if previousCurrency==e.currency then return false end
    end
   end
  end
  local previous=ctx.recent[fingerprint]
  if previous and now>=previous and now-previous<8 then return false end
  ctx.recent[fingerprint]=now
  if #ctx.events>=1400 then
   local pos=1;for i,v in ipairs(ctx.events)do if not cashKind[v.kind] or v.amount==nil then pos=i;break end end
   table.remove(ctx.events,pos);ctx.recent={};ctx.recent[fingerprint]=now
  end
  e.id=ctx.nextId+1;ctx.nextId=e.id;e.ts=now;e.raw=clip(e.raw,1024)
  local receipt=ctx.receipt
  if receipt and now<=receipt.readyAt and (e.kind=='salary'or e.kind=='salary_org')and e.currency then
   receipt.salary=receipt.salary or{}
   if e.salaryAggregate then
    receipt.salary[e.currency]=true
    for i=#ctx.events,1,-1 do
     local old=ctx.events[i]
     if old.id<=receipt.event.id then break end
     if old.currency==e.currency and (old.kind=='salary'or old.kind=='salary_org')then old.includedInPaydaySalary=true end
    end
   elseif receipt.salary[e.currency]then e.includedInPaydaySalary=true end
  end
  ctx.events[#ctx.events+1]=e;ctx.dirty=true
  ctx.miniEvents=ctx.miniEvents or {}
  if e.kind=='payday'then ctx.miniEvents.payday=now end
  if self:isPaydayCredit(e)then ctx.miniEvents.income=now end
  if e.kind=='item'and e.destination=='storage'then ctx.miniEvents.storage=now end
  if e.kind=='sale'then ctx.miniEvents.sales=now end
  if options.emit then
   local details=self:isPaydayCredit(e)and self:cashToday()or nil
   if e.kind=='sale'or e.kind=='purchase'then details={trade=self:tradeToday()}end
   if e.kind=='payday'then
    ctx.receipt={event=e,readyAt=now+15,lastId=e.id}
   elseif (self:isPaydayCredit(e)or e.includedInPaydaySalary)and ctx.receipt and now<=ctx.receipt.readyAt then
    ctx.receipt.lastId=e.id
   else pcall(options.emit,e,ctx.owner,details)
   end
  end
  if e.kind~='notice'and e.kind~='payday'then
   self.toasts[#self.toasts+1]={owner=ctx.owner,text=e.raw,kind=e.kind,ts=now,event=e}
   if #self.toasts>8 then table.remove(self.toasts,1)end
  end
  return true,e
 end
 function J:poll()
  self:bind()
  local now=options.now()
  for _,ctx in pairs(self.contexts)do
   local receipt=ctx.receipt
   if receipt and ctx~=self.current then ctx.receipt=nil end
   if receipt and ctx==self.current and now>=receipt.readyAt then
    ctx.receipt=nil
    local today=self:cashToday();today.receipt=self:cashToday(receipt.event.id,receipt.lastId)
    if options.receiptLog then pcall(options.receiptLog,today.receipt)end
    if options.emit then pcall(options.emit,receipt.event,ctx.owner,today)end
   end
   if ctx.dirty and now-ctx.lastSave>=5 then
    ctx.lastSave=now
    local called,ok,err=pcall(options.write,ctx.path,{schema=1,owner=ctx.owner,events=ctx.events})
    if not called then err=ok;ok=false end
    if ok then ctx.dirty=false;ctx.error=nil else ctx.error=tostring(err or'Ошибка сохранения журнала')end
   end
  end
  self.error=self.current and(self.current.error or'')or''
 end
 function J:flush()
  for _,ctx in pairs(self.contexts)do if ctx.dirty then ctx.lastSave=-math.huge end end
  self:poll()
 end
 function J:rows(period)
  local rows={};local from=0;local now=options.now()
  if period=='today'then local t=os.date('*t',now);t.hour=0;t.min=0;t.sec=0;from=os.time(t)
  elseif period=='week'then from=now-7*86400 end
  if self.current then for i=#self.current.events,1,-1 do local e=self.current.events[i];if e.ts>=from then rows[#rows+1]=e end end end
  return rows
 end
 function J:totals(period)
  local totals={salary_org=0,salary=0,deposit=0,bonus=0,items=0,unpriced=0}
  for _,e in ipairs(self:rows(period))do
   if e.kind=='item'then totals.items=totals.items+1
   elseif totals[e.kind]~=nil then if e.amount~=nil then totals[e.kind]=totals[e.kind]+e.amount else totals.unpriced=totals.unpriced+1 end end
  end
  return totals
 end
 -- Decode only JSON notification arguments. Never evaluate received JavaScript.
 function J:cef(code)
  if type(code)~='string'or #code>65536 then return false end
  if options.normalize then code=options.normalize(code)end
  if type(code)~='string'or #code>65536 then return false end
  local tail=code:match('event%.notify%.initialize["\'`]%s*,%s*(.+)')
  if not tail then return false end
  local first=tail:sub(1,1);local payload
  if first=='"'or first=='\''or first=='`'then
   local escaped=false;local finish
   for i=2,#tail do local c=tail:sub(i,i);if not escaped and c==first then finish=i;break end;if c=='\\'and not escaped then escaped=true else escaped=false end end
   if not finish then return false end
   if first=='"'then local ok,value=pcall(options.decode,tail:sub(1,finish));if not ok or type(value)~='string'then return false end;payload=value
   else payload=tail:sub(2,finish-1)end
  else return false end
  local ok,args=pcall(options.decode,payload)
  if not ok or type(args)~='table'then return false end
  if args[1]=='error'or args[1]=='danger'or args[1]=='fail'then return false end
  if type(args[2])=='string'and type(args[3])=='string'then
   local title=options.fold(args[2])
   if self:bankHeader(args[2])then self:ingest(args[2],'cef');return self:bankLines(args[3],'cef')end
   local header=self:parse(args[2]..': '..(normalize(args[3])or ''),'cef')
   if header and (header.kind=='sale'or header.kind=='purchase'or (cashKind[header.kind]and header.amount~=nil))then return self:ingest(args[2]..': '..args[3]:gsub('[\r\n]',' '),'cef')==true end
   if contains(title,'получен предмет')or contains(title,'получена награда')or contains(title,'вы получили')then
    return self:ingest(args[2]..': '..args[3],'cef')==true
   end
  end
  if type(args[3])=='string'and self:ingest(args[3],'cef')then return true end
  return false
 end
 return J
end
-- End payday journal factory.

-- Windows-only transport: built-in System32 curl, restricted handles, secret config via stdin.
local function makeTelegramWindowsBackend()
 local B={initialized=false,ready=false}
 local api
 local declarations=[[
 typedef struct { unsigned int nLength; void* lpSecurityDescriptor; int bInheritHandle; } SHVA_TG214_SECURITY;
 typedef struct { unsigned int cb; unsigned short* lpReserved; unsigned short* lpDesktop; unsigned short* lpTitle;
 unsigned int dwX,dwY,dwXSize,dwYSize,dwXCountChars,dwYCountChars,dwFillAttribute,dwFlags;
 unsigned short wShowWindow,cbReserved2; unsigned char* lpReserved2; void* hStdInput;void* hStdOutput;void* hStdError; } SHVA_TG214_STARTUP;
 typedef struct { SHVA_TG214_STARTUP StartupInfo;void* lpAttributeList; } SHVA_TG214_STARTUP_EX;
 typedef struct { void* hProcess;void* hThread;unsigned int dwProcessId,dwThreadId; } SHVA_TG214_PROCESS;
 typedef struct { unsigned int cbData; unsigned char* pbData; } SHVA_TG214_BLOB;
 ]]
 B.declarations=declarations
 local function initialize()
  if B.initialized then return B.ready end
  B.initialized=true
  if ffi.os~='Windows'then return false end
  local ok=pcall(function()
   if not pcall(ffi.typeof,'SHVA_TG214_STARTUP')then ffi.cdef(declarations)end
   pcall(ffi.cdef,'void* __stdcall GetModuleHandleA(const char*);')
   pcall(ffi.cdef,'void* __stdcall LoadLibraryA(const char*);')
   pcall(ffi.cdef,'void* __stdcall GetProcAddress(void*,const char*);')
   local k=ffi.load('kernel32');local kernel=k.GetModuleHandleA('kernel32.dll');local crypt=k.LoadLibraryA('crypt32.dll')
   if kernel==nil or crypt==nil then error('native')end
   local function fn(module,name,signature)local p=k.GetProcAddress(module,name);if p==nil then error('native')end;return ffi.cast(signature,p)end
   api={kernel=k}
   local signatures={
    CreatePipe='int (__stdcall *)(void**,void**,SHVA_TG214_SECURITY*,unsigned int)',
    SetHandleInformation='int (__stdcall *)(void*,unsigned int,unsigned int)',
    CloseHandle='int (__stdcall *)(void*)',
    GetSystemDirectoryW='unsigned int (__stdcall *)(unsigned short*,unsigned int)',
    GetWindowsDirectoryW='unsigned int (__stdcall *)(unsigned short*,unsigned int)',
    GetFileAttributesW='unsigned int (__stdcall *)(const unsigned short*)',
    InitializeProcThreadAttributeList='int (__stdcall *)(void*,unsigned int,unsigned int,size_t*)',
    UpdateProcThreadAttribute='int (__stdcall *)(void*,unsigned int,size_t,void*,size_t,void*,size_t*)',
    DeleteProcThreadAttributeList='void (__stdcall *)(void*)',
    CreateProcessW='int (__stdcall *)(const unsigned short*,unsigned short*,void*,void*,int,unsigned int,void*,const unsigned short*,void*,SHVA_TG214_PROCESS*)',
    WriteFile='int (__stdcall *)(void*,const void*,unsigned int,unsigned int*,void*)',
    ReadFile='int (__stdcall *)(void*,void*,unsigned int,unsigned int*,void*)',
    PeekNamedPipe='int (__stdcall *)(void*,void*,unsigned int,unsigned int*,unsigned int*,unsigned int*)',
    WaitForSingleObject='unsigned int (__stdcall *)(void*,unsigned int)',
    GetExitCodeProcess='int (__stdcall *)(void*,unsigned int*)',
    TerminateProcess='int (__stdcall *)(void*,unsigned int)',
    GetTickCount='unsigned int (__stdcall *)(void)',LocalFree='void* (__stdcall *)(void*)'}
   for name,sig in pairs(signatures)do api[name]=fn(kernel,name,sig)end
   api.protect=fn(crypt,'CryptProtectData','int (__stdcall *)(SHVA_TG214_BLOB*,const unsigned short*,SHVA_TG214_BLOB*,void*,void*,unsigned int,SHVA_TG214_BLOB*)')
   api.unprotect=fn(crypt,'CryptUnprotectData','int (__stdcall *)(SHVA_TG214_BLOB*,void*,SHVA_TG214_BLOB*,void*,void*,unsigned int,SHVA_TG214_BLOB*)')
   local function executable(directoryFn,suffix)
    local directory=ffi.new('unsigned short[32768]');local n=tonumber(directoryFn(directory,32768))
    if n==0 or n>32700 then return end
    local app=ffi.new('unsigned short[?]',n+#suffix+1);ffi.copy(app,directory,n*2)
    for i=1,#suffix do app[n+i-1]=suffix:byte(i)end
    local attrs=tonumber(api.GetFileAttributesW(app))
    if attrs==4294967295 or require('bit').band(attrs,16)~=0 then return end
    return app,n+#suffix
   end
   local app,count
   if ffi.abi('32bit')then app,count=executable(api.GetWindowsDirectoryW,'\\Sysnative\\curl.exe')end
   if not app then app,count=executable(api.GetSystemDirectoryW,'\\curl.exe')end
   if not app then error('curl missing')end
   local args=' --disable --config -';local command=ffi.new('unsigned short[?]',count+2+#args+1)
   command[0]=34;ffi.copy(command+1,app,count*2);command[count+1]=34
   for i=1,#args do command[count+1+i]=args:byte(i)end
   B.app=app;B.command=command;B.commandSize=ffi.sizeof(command)
  end)
  B.ready=ok
  return ok
 end
 local function close(h)if h~=nil then api.CloseHandle(h)end end
 function B.crypt(data,decrypt)
  if type(data)~='string'or #data<1 or #data>16384 or not initialize()then return nil end
  local input=ffi.new('unsigned char[?]',#data);ffi.copy(input,data,#data)
  local source=ffi.new('SHVA_TG214_BLOB[1]');source[0].cbData=#data;source[0].pbData=input
  local output=ffi.new('SHVA_TG214_BLOB[1]')
  local ok=decrypt and api.unprotect(source,nil,nil,nil,nil,1,output)or(not decrypt and api.protect(source,nil,nil,nil,nil,1,output))
  ffi.fill(input,#data,0)
  if ok==0 or ok==false then return nil end
  local value
  if output[0].pbData~=nil then
   if output[0].cbData>0 and output[0].cbData<=16384 then value=ffi.string(output[0].pbData,output[0].cbData)end
   ffi.fill(output[0].pbData,output[0].cbData,0);api.LocalFree(output[0].pbData)
  end
  return value
 end
 local function numericChat(chat)return type(chat)=='string'and chat:match('^%-?%d+$')and #chat<=17 end
 function B.rpcConfig(token,method,payload)
  if type(token)~='string'or not token:match('^%d+:[A-Za-z0-9_%-]+$')or #token>160 or type(payload)~='table'then return nil end
  local bodyData
  if method=='sendMessage'then
   if not numericChat(payload.chat_id)or type(payload.text)~='string'or #payload.text>700 then return nil end
   bodyData={chat_id=payload.chat_id,text=payload.text,link_preview_options={is_disabled=true}}
   if payload.reply_markup then
    local rows=payload.reply_markup.inline_keyboard
    if type(rows)~='table'or #rows~=1 or type(rows[1])~='table'or #rows[1]~=2 then return nil end
    local safe={}
    for i,button in ipairs(rows[1])do
     if type(button)~='table'or type(button.text)~='string'or #button.text>80 or type(button.callback_data)~='string'or #button.callback_data>64 or not button.callback_data:match('^[a-f0-9]+:[a-z]+$')then return nil end
     safe[i]={text=button.text,callback_data=button.callback_data}
    end
    bodyData.reply_markup={inline_keyboard={safe}}
   end
  elseif method=='getUpdates'then
   if type(payload.offset)~='number'or payload.offset<0 or payload.offset~=math.floor(payload.offset)or payload.offset>4503599627370495 or payload.limit~=5 or(payload.timeout~=0 and payload.timeout~=5)then return nil end
   bodyData={offset=payload.offset,limit=5,timeout=payload.timeout,allowed_updates={'message','callback_query'}}
  elseif method=='getChat'then
   if not numericChat(payload.chat_id)or (tonumber(payload.chat_id)or 0)>=0 then return nil end
   bodyData={chat_id=payload.chat_id}
  elseif method=='getWebhookInfo'then bodyData={}
  elseif method=='answerCallbackQuery'then
   if type(payload.callback_query_id)~='string'or #payload.callback_query_id>200 or not payload.callback_query_id:match('^[A-Za-z0-9_%-]+$')or type(payload.text)~='string'or #payload.text>160 then return nil end
   bodyData={callback_query_id=payload.callback_query_id,text=payload.text}
  else return nil end
  local ok,body=pcall(encodeJson,bodyData);if method=='getWebhookInfo'then ok=true;body='{}'end;if not ok or type(body)~='string'then return nil end
  local function quote(v)return '"'..v:gsub('\\','\\\\'):gsub('"','\\"'):gsub('\r','\\r'):gsub('\n','\\n'):gsub('\t','\\t')..'"'end
  local config='url = '..quote('https://api.telegram.org/bot'..token..'/'..method)..'\nrequest = "POST"\nheader = "Content-Type: application/json"\ndata-binary = '..quote(body)..'\nproto = "=https"\nmax-time = 12\nconnect-timeout = 5\nmax-redirs = 0\nsilent\nshow-error\n'
  if #config>3500 then return nil end;return config
 end
 function B.config(token,chat,text)return B.rpcConfig(token,'sendMessage',{chat_id=chat,text=text})end
 function B.cancel(job)
  if not job or job.closed or not api then return end
  if job.process~=nil then api.TerminateProcess(job.process,1);close(job.process)end
  close(job.output);job.process=nil;job.output=nil;job.closed=true
 end
 local function launch(config)
  if not config or not initialize()then return nil end
  local pipes={};local process;local attributes;local attrReady=false
  local function cleanup()
   for _,h in pairs(pipes)do close(h)end;pipes={}
   if attrReady then api.DeleteProcThreadAttributeList(attributes);attrReady=false end
  end
  local ok,result=pcall(function()
   local security=ffi.new('SHVA_TG214_SECURITY[1]');security[0].nLength=ffi.sizeof(security[0]);security[0].bInheritHandle=1
   local r,w=ffi.new('void*[1]'),ffi.new('void*[1]')
   if api.CreatePipe(r,w,security,65536)==0 then error('pipe')end;pipes.outRead=r[0];pipes.outWrite=w[0]
   if api.SetHandleInformation(pipes.outRead,1,0)==0 then error('pipe')end
   if api.CreatePipe(r,w,security,65536)==0 then error('pipe')end;pipes.inRead=r[0];pipes.inWrite=w[0]
   if api.SetHandleInformation(pipes.inWrite,1,0)==0 then error('pipe')end
   local size=ffi.new('size_t[1]');api.InitializeProcThreadAttributeList(nil,1,0,size)
   if size[0]<1 or size[0]>65536 then error('attribute')end
   attributes=ffi.new('unsigned char[?]',size[0])
   if api.InitializeProcThreadAttributeList(attributes,1,0,size)==0 then error('attribute')end;attrReady=true
   local inherited=ffi.new('void*[2]',pipes.inRead,pipes.outWrite)
   if api.UpdateProcThreadAttribute(attributes,0,0x00020002,inherited,ffi.sizeof(inherited),nil,nil)==0 then error('attribute')end
   local startup=ffi.new('SHVA_TG214_STARTUP_EX[1]');startup[0].StartupInfo.cb=ffi.sizeof(startup[0]);startup[0].StartupInfo.dwFlags=0x101
   startup[0].StartupInfo.wShowWindow=0;startup[0].StartupInfo.hStdInput=pipes.inRead;startup[0].StartupInfo.hStdOutput=pipes.outWrite;startup[0].StartupInfo.hStdError=pipes.outWrite;startup[0].lpAttributeList=attributes
   local info=ffi.new('SHVA_TG214_PROCESS[1]');local command=ffi.new('unsigned short[?]',B.commandSize/2);ffi.copy(command,B.command,B.commandSize)
   if api.CreateProcessW(B.app,command,nil,nil,1,0x08080000,nil,nil,startup,info)==0 then error('process')end
   process=info[0].hProcess;close(info[0].hThread)
   close(pipes.inRead);pipes.inRead=nil;close(pipes.outWrite);pipes.outWrite=nil
   local written=ffi.new('unsigned int[1]')
   if api.WriteFile(pipes.inWrite,config,#config,written,nil)==0 or written[0]~=#config then error('pipe')end
   close(pipes.inWrite);pipes.inWrite=nil
   local job={process=process,output=pipes.outRead,started=tonumber(api.GetTickCount()),data='',closed=false}
   process=nil;pipes.outRead=nil;cleanup();return job
  end)
  if not ok then if process~=nil then api.TerminateProcess(process,1);close(process)end;cleanup();return nil end
  return result
 end
 function B.start(token,chat,text)return launch(B.config(token,chat,text))end
 function B.photoConfig(token,chat,text,id)
  if type(token)~='string'or not token:match('^%d+:[A-Za-z0-9_%-]+$')or #token>160 or
    not numericChat(chat)or type(text)~='string'or #text>700 or type(id)~='number'or id%1~=0 or id<0 or id>99999 then return nil end
  local path=root..'/payday-thumbs-v2/'..tostring(id)..'.jpg'
  if path:find('[%c";]')then return nil end
  local f=io.open(path,'rb');if not f then return nil end
  local signature=f:read(2);f:close();if signature~=string.char(255,216)then return nil end
  local function quote(v)return '"'..v:gsub('\\','\\\\'):gsub('"','\\"'):gsub('\r','\\r'):gsub('\n','\\n'):gsub('\t','\\t')..'"'end
  local form='photo=@"'..path..'";type=image/jpeg'
  local config='url = '..quote('https://api.telegram.org/bot'..token..'/sendPhoto')..'\nrequest = "POST"\nform-string = '..
    quote('chat_id='..chat)..'\nform-string = '..quote('caption='..text)..'\nform-string = '..quote('show_caption_above_media=true')..'\nform = '..quote(form)..
    '\nproto = "=https"\nmax-time = 12\nconnect-timeout = 5\nmax-redirs = 0\nsilent\nshow-error\n'
  if #config>3500 then return nil end
  return config
 end
 function B.startPhoto(token,chat,text,id)return launch(B.photoConfig(token,chat,text,id))end
 function B.request(token,method,payload)return launch(B.rpcConfig(token,method,payload))end
 function B.poll(job)
  if not job or job.closed then return true,nil end
  local bytes=ffi.new('unsigned int[1]');local got=ffi.new('unsigned int[1]');local buffer=ffi.new('char[16384]')
  local function drain()
  for _=1,4 do
   if api.PeekNamedPipe(job.output,nil,0,nil,bytes,nil)==0 or bytes[0]==0 then break end
   local n=math.min(tonumber(bytes[0]),16384)
   if api.ReadFile(job.output,buffer,n,got,nil)==0 then break end
   job.data=job.data..ffi.string(buffer,got[0])
   if #job.data>65536 then return false end
  end
   return true
  end
  if not drain()then B.cancel(job);return true,nil end
  local elapsed=tonumber(api.GetTickCount())-job.started;if elapsed<0 then elapsed=elapsed+4294967296 end
  local wait=tonumber(api.WaitForSingleObject(job.process,0))
  if wait==258 and elapsed<15000 then return false end
  if wait~=0 then B.cancel(job);return true,nil end
  if not drain()then B.cancel(job);return true,nil end
  local code=ffi.new('unsigned int[1]');local gotCode=api.GetExitCodeProcess(job.process,code)
  local data=gotCode~=0 and tonumber(code[0])==0 and job.data or nil
  close(job.process);close(job.output);job.process=nil;job.output=nil;job.closed=true;job.data=''
  return true,data
 end
 return B
end
-- End Windows Telegram transport.

-- Optional Telegram controller. No connection or notification before explicit consent.
local function makeTelegramController(o)
 local T={owner=nil,profile=nil,active=nil,queue={},nextAt=0,status='Не подключён. Отправка выключена.',setup=false,lastLoad=nil}
 local allowed={payday=true,salary=true,salary_org=true,deposit=true,bonus=true,item=true,sale=true,purchase=true}
 local conn={live=nil,offline=nil,job=nil,readySince=nil,lastPoll=-1,lastNotice=-1}
 local miniPolicy={at=-1,value=nil}
 local function miniAppAllows(kind,profile)
  if not profile or not tonumber(profile.chatId) or tonumber(profile.chatId)<=0 then return true end
  local now=o.now()
  if miniPolicy.at~=now then
   miniPolicy.at=now;miniPolicy.value=nil
   local f=io.open(root..'/brooks_miniapp_preferences.json','rb')
   if f then
    local raw=f:read(8193);f:close()
    if raw and #raw<=8192 then
     local ok,value=pcall(o.decode,raw)
     if ok and type(value)=='table' and value.schema==1 then miniPolicy.value=value end
    end
   end
  end
  local p=miniPolicy.value
  local bot=profile.token and profile.token:match('^(%d+):')
  if not p or type(p.owner)~='string' or p.owner~=profile.chatId or p.bot~=bot then return true end
  if p.paused==true then return false end
  return type(p.filters)~='table' or p.filters[kind]~=false
 end

 local function clip(s,n)
  if #s<=n then return s end
  while n>0 do local b=s:byte(n+1);if not b or b<128 or b>191 then break end;n=n-1 end
  return s:sub(1,n)..'…'
 end
 local function credentials(token,chat)
  if type(token)~='string'or type(chat)~='string'then return end
  token=token:match('^%s*(.-)%s*$');chat=chat:match('^%s*(.-)%s*$')
  local bot,key=token:match('^(%d+):([A-Za-z0-9_%-]+)$')
  if not bot or #bot<5 or #bot>16 or #key<20 or #key>128 or not chat:match('^%-?%d+$')or #chat>17 or tonumber(chat)==0 then return end
  if chat:match('^0')or chat:match('^%-0')or math.abs(tonumber(chat))>4503599627370495 then return end
  return token,chat
 end
 T.credentials=credentials
 local function cancel()
  if T.active then pcall(o.backend.cancel,T.active.job);T.active=nil end
 end
 local function loadOwner()
  local id=o.owner()
  if id==T.owner then return end
  cancel();T.owner=id;T.profile=nil;T.groupCandidate=nil;T.queue={};T.setup=false;T.nextAt=0
  T.status='Не подключён. Отправка выключена.'
  if not id then return end
  local ok,data=pcall(o.load,id)
  if not ok then T.status='Не удалось прочитать подключение. Подключи Telegram заново.';return end
  if type(data)=='table'and data.schema==1 and data.owner==id and data.confirmed==true then
   local token,chat=credentials(data.token,data.chatId)
   if token then
    local group=tonumber(chat)<0
    local groupOK=group and data.shareGroup==true and type(data.groupTitle)=='string'
    T.profile={schema=1,owner=id,token=token,chatId=chat,confirmed=true,enabled=data.enabled==true and (not group or groupOK),remoteEnabled=not group and data.remoteEnabled==true,connectionEnabled=not group and data.connectionEnabled==true,shareGroup=groupOK,groupTitle=groupOK and data.groupTitle or nil}
    T.status=T.profile.enabled and 'Подключено. Все новые события отправляются автоматически.'or 'Подключение сохранено, отправка выключена.'
   end
  end
 end
 function T:checkGroup(token,chat,consent)
  loadOwner()
  token,chat=credentials(token,chat)
  if not self.owner or not token or tonumber(chat)>=0 or consent~=true or self.active then
   self.status='Проверь токен, отрицательный Chat ID и отметь согласие.';return false
  end
  self.groupCandidate=nil
  local ok,job=pcall(o.backend.request,token,'getChat',{chat_id=chat})
  if not ok or not job then self.status='Не удалось проверить группу.';return false end
  self.active={job=job,owner=self.owner,mode='lookupGroup',token=token,chatId=chat,started=o.now()}
  self.status='Проверяю название группы. Сообщения пока не отправляю.'
  return true
 end
 function T:confirmGroup()
  loadOwner()
  local g=self.groupCandidate
  if not g or g.owner~=self.owner or g.expires<o.now()then
   self.groupCandidate=nil;self.status='Проверка группы устарела. Проверь группу ещё раз.';return false
  end
  self.groupCandidate=nil
  return self:connect(g.token,g.chatId,true,g)
 end
 function T:connect(token,chat,consent,group)
  loadOwner()
  if consent~=true then self.status='Сначала подтверди согласие на отправку уведомлений.';return false end
  if not self.owner then self.status='Сначала войди на сервер персонажем.';return false end
  token,chat=credentials(token,chat)
  if not token then self.status='Проверь токен бота и числовой Chat ID.';return false end
  if tonumber(chat)<0 and (not group or group.owner~=self.owner or group.chatId~=chat or group.token~=token or group.expires<o.now())then return false end
  cancel();self.queue={}
  -- Changing recipient disables an old connection before another one can be confirmed.
  if self.profile and self.profile.enabled then
   self.profile.enabled=false
   local saved,value=pcall(o.save,self.owner,self.profile)
   if not saved or not value then self.status='На этот запуск отправка выключена, но изменить сохранённое подключение не удалось.';return false end
  end
  local ok,job=pcall(o.backend.start,token,chat,'BROOKS Helper: тест подключения. Новые начисления будут отправляться после подтверждения этого подключения.')
  if not ok or not job then self.status='Не удалось начать отправку. Проверь поддержку curl в Windows и соединение.';return false end
  self.active={job=job,owner=self.owner,mode='confirm',token=token,chatId=chat,started=o.now(),groupTitle=group and group.title or nil}
  self.status='Отправляю тест. Подключение ещё не включено.'
  return true
 end
 function T:setEnabled(enabled)
  loadOwner()
  if not self.profile or not self.profile.confirmed then return false end
  cancel();self.queue={}
  self.profile.enabled=enabled==true
  if not self.profile.enabled then conn.offline=nil;conn.live=nil;conn.readySince=nil end
  local ok,saved=pcall(o.save,self.owner,self.profile)
  if not ok or not saved then self.profile.enabled=false;self.status='Отправка выключена на этот запуск; сохранить переключатель не удалось.';return false end
  self.status=self.profile.enabled and'Отправка включена. Старые записи не отправляются.'or'Отправка выключена.'
  return true
 end
 function T:setRemoteEnabled(enabled,consent)
  loadOwner()
  if not self.profile then return false end
  if enabled and(consent~=true or not self.profile.enabled or tonumber(self.profile.chatId)<=0)then self.status='Для пульта нужны личный Chat ID, включённое подключение и отдельное согласие.';return false end
  self.profile.remoteEnabled=enabled==true
  local ok,saved=pcall(o.save,self.owner,self.profile)
  if not ok or not saved then self.profile.remoteEnabled=false;self.status='Пульт выключен: сохранить настройку не удалось.';return false end
  self.status=enabled and'Пульт включён. Проверяется личный чат.'or'Пульт выключен.';return true
 end
 function T:setConnectionEnabled(value)
  loadOwner()
  local p=self.profile
  if not p or not p.confirmed or (tonumber(p.chatId)or 0)<=0 then return false end
  p.connectionEnabled=value==true
  if not p.connectionEnabled then conn.offline=nil;conn.live=nil;conn.readySince=nil end
  local ok,saved=pcall(o.save,self.owner,p)
  if not ok or not saved then p.connectionEnabled=false;return false end
  return true
 end
 function T:cancelSetup()
  if self.active and (self.active.mode=='confirm'or self.active.mode=='lookupGroup')then cancel();self.status='Проверка отменена.'end
  self.groupCandidate=nil
  self.setup=false
 end
 function T:disconnect()
  loadOwner();cancel();self.queue={}
  if not self.owner then self.profile=nil;return true end
  if self.profile then self.profile.enabled=false;pcall(o.save,self.owner,self.profile)end
  local ok,removed=pcall(o.remove,self.owner)
  self.profile=nil;self.setup=false
  if not ok or not removed then self.status='На этот запуск отключено; файл подключения удалить не удалось. Проверь подключение после перезапуска.';return false end
  self.status='Отключено. Данные подключения удалены.';return true
 end
  function T.incomeString(n)
   return string.format('%.0f',n):reverse():gsub('(%d%d%d)','%1 '):reverse():gsub('^ ','')
  end
  function T.incomePair(pair)
   local parts={}
   for _,c in ipairs({'$','VC$'})do if pair[c]~=nil then parts[#parts+1]=T.incomeString(pair[c])..' '..c end end
   return #parts>0 and table.concat(parts,' + ')or 'нет данных'
  end
  function T.incomeLines(x)
   local salary={}
   for _,c in ipairs({'$','VC$'})do if x.salary[c]~=nil or x.salary_org[c]~=nil then salary[c]=(x.salary[c]or 0)+(x.salary_org[c]or 0)end end
   local l={'📊 Сегодня с Пейдея: '..T.incomePair(x.sum),'💼 Зарплата за день: '..T.incomePair(salary),'🏦 Проценты за день: '..T.incomePair(x.deposit)}
   if next(x.bonus)then l[#l+1]='💵 Бонусы: '..T.incomePair(x.bonus)end
   if x.missing>0 then l[#l+1]='Некоторые суммы не подтверждены: '..x.missing end
   return table.concat(l,'\n')
  end
  local function formatPaydayNotice(e,owner,today)
  local titles={payday='💰 Пейдей',salary_org='💼 Зарплата организации',salary='💼 Зарплата',
    deposit='🏦 Доход по депозиту',bonus='💵 Денежный бонус',item='🎁 Личная награда',notice='🔔 Уведомление игры'}
  if e.kind=='sale'then titles.sale=e.venue=='market'and '💰 Продажа · Рынок / лавка'or '💰 Продажа'end
  if e.kind=='purchase'then titles.purchase=e.venue=='market'and '🛍 Покупка · Рынок / лавка'or '🛍 Покупка'end
  local lines={(e.chest and '🎁 Награда из ларца или кейса')or titles[e.kind] or '💰 Начисление'}
  if e.kind=='item'then
   if type(e.item)=='string' and e.item~='' then
    local label=uiSkins.resolveItems(e.vehicle or e.item):gsub('[\r\n]+',' ')
    local quantity=tonumber(e.quantity)
    lines[#lines+1]=(e.vehicle and '🚘 Машина: 'or '📦 Что: ')..label..(quantity and (' × '..quantity) or '')
   else
    lines[#lines+1]='📦 Что: игра не указала предмет'
   end
   if e.chest then lines[#lines+1]='🧰 Из: '..e.chest
   elseif e.reason then lines[#lines+1]='🧾 За что: '..e.reason
   elseif e.openedNearby then lines[#lines+1]='🧰 Перед этим открыт: '..e.openedNearby
   else lines[#lines+1]='🧾 Источник не подтверждён'end
   if e.destination=='storage'then
    lines[#lines+1]='📍 Забрать: /storage'
   elseif e.destination=='inventory'then
    lines[#lines+1]='🎒 Уже в инвентаре'
   else
    lines[#lines+1]='📍 Куда попало: игра не указала'
   end
  elseif e.kind=='purchase'or e.kind=='sale'then
   local valid=type(e.amount)=='number'and e.amount>=0 and e.amount<=1000000000000 and(e.currency=='$'or e.currency=='VC$')
   if valid then lines[#lines+1]=(e.kind=='sale'and '💵 Получено: +'or '💳 Потрачено: -')..T.incomeString(e.amount)..' '..e.currency
   else lines[#lines+1]='Сумма не подтверждена'end
   if type(e.raw)=='string'and e.raw~=''then
    lines[#lines+1]=clip(uiSkins.resolveItems(e.raw):gsub(':[uU]%x+:',''):gsub(':CASHV:', 'VC$'):gsub(':CASH:', '$'):gsub('[\r\n]+',' '),140)
   end
   if today and today.trade then
    local sale,purchase=today.trade.sale,today.trade.purchase
    lines[#lines+1]=''
    lines[#lines+1]='📊 День · записанные сделки'
    lines[#lines+1]='Продажи ('..sale.n..'): '..T.incomePair(sale)
    lines[#lines+1]='Покупки ('..purchase.n..'): '..T.incomePair(purchase)
    local missing=sale.missing+purchase.missing
    if missing>0 then lines[#lines+1]='Без суммы: '..missing end
   end
  elseif type(e.amount)=='number'then
   if e.kind=='bonus'then lines[#lines+1]='🧾 За что: '..(e.reason or 'игра не указала')end
   local integer,fraction=string.format('%.2f',e.amount):match('^(%d+)%.(%d%d)$')
   if integer then
    local spaced=integer:reverse():gsub('(%d%d%d)','%1 '):reverse():gsub('^ ','')
    lines[#lines+1]='💵 +'..spaced..(fraction~='00' and (','..fraction) or '')..' '..(e.currency or '$')
   else
    lines[#lines+1]='Сумма не указана'
   end
  elseif e.kind=='payday'then
   local r=today and today.receipt
   if r and r.count>0 then
    lines[#lines+1]='💵 Зачислено в этот Пейдей: '..T.incomePair(r.sum)
    local salary={}
    for _,c in ipairs({'$','VC$'})do if r.salary[c] or r.salary_org[c]then salary[c]=(r.salary[c]or 0)+(r.salary_org[c]or 0)end end
    lines[#lines+1]='💼 Зарплата по чеку: '..T.incomePair(salary)
    lines[#lines+1]='🏦 Проценты по чеку: '..T.incomePair(r.deposit)
    if next(r.bonus)then lines[#lines+1]='💵 Бонусы по чеку: '..T.incomePair(r.bonus)end
   else lines[#lines+1]='В игре появился заголовок банковского чека. Подтверждённых сумм по нему пока нет.'end
  elseif type(e.raw)=='string' and e.raw~=''then
   lines[#lines+1]=e.raw
  end
   if today and not today.trade then lines[#lines+1]='';lines[#lines+1]=T.incomeLines(today)end
  local address,nick=owner:match('^([^|]+)|([^|]+)$')
  local isSpace=address and address:lower():match('^space%.arizona%-rp%.com:%d+$')
  local details={}
  if nick and nick~=''then details[#details+1]=nick end
  if isSpace then details[#details+1]='Space' end
  if e.ts then details[#details+1]=os.date('%H:%M',e.ts)end
  if #details>0 then lines[#lines+1]='';lines[#lines+1]='👤 '..table.concat(details,' · ')end
  return table.concat(lines,'\n')
 end
 function T:onEvent(e,owner,today)
  loadOwner()
  if not self.profile or self.profile.enabled~=true or self.profile.confirmed~=true or owner~=self.owner or self.active and self.active.mode=='confirm'or not allowed[e.kind]then return false end
  if not miniAppAllows(e.kind,self.profile) then return false end
  if (tonumber(self.profile.chatId)or 0)<=0 then
   if self.profile.shareGroup~=true then return false end
   today=nil
  end
  local text=formatPaydayNotice(e,owner,today)
  text=text:gsub('[%z\1-\8\11\12\14-\31\127]',' ')
  local imageId
  if e.kind=='item'and type(e.item)=='string'and o.photo then
   local ok,id=pcall(o.photo,e.item)
   if ok then imageId=id end
  end
  self.queue[#self.queue+1]={owner=owner,text=clip(text,600),created=o.now(),readyAt=o.now()+(e.kind=='item'and 3 or 0),event=e,today=today,attempts=0,photo=imageId}
  if #self.queue>20 then table.remove(self.queue,1);self.status='Очередь переполнена: самые старые уведомления пропущены. Записи остались в журнале.'end
  return true
 end
 local function response(data,chat)
  if type(data)~='string'or #data>65536 then return false,'network'end
  local ok,r=pcall(o.decode,data)
  if not ok or type(r)~='table'then return false,'network'end
  if r.ok==true and type(r.result)=='table'and type(r.result.chat)=='table'and tonumber(r.result.chat.id)==tonumber(chat)then return true end
  local code=tonumber(r.error_code)
  if code==429 then local retry=type(r.parameters)=='table'and tonumber(r.parameters.retry_after)or 30;return false,'rate',math.max(1,math.min(300,retry or 30))end
  return false,code==400 and'bad_request'or code==401 and'token'or code==403 and'blocked'or'network'
 end
 function T:poll()
  loadOwner()
  local now=o.now()
  if self.active then
   local request=self.active
   local called,done,data=pcall(o.backend.poll,request.job)
   if not called or now-request.started>16 then cancel();self.status='Отправка не подтверждена. Автоповтор не выполняется, чтобы не дублировать сообщение.';return end
   if not done then return end
   self.active=nil
   if request.owner~=self.owner then return end
   if request.mode=='lookupGroup'then
    local ok,r=pcall(o.decode,data or '')
    local v=ok and type(r)=='table'and r.ok==true and r.result or nil
    if type(v)~='table'or tonumber(v.id)~=tonumber(request.chatId)or (v.type~='group'and v.type~='supergroup')or type(v.title)~='string'or v.title==''then
     self.status='Группа не найдена. Проверь Chat ID и добавлен ли бот в эту группу.';return
    end
    local title=clip(v.title:gsub('[%z\1-\31\127]',' '),160)
    self.groupCandidate={token=request.token,chatId=request.chatId,owner=request.owner,title=title,expires=now+180}
    self.status='Группа найдена. Проверь название и подтверди получателя.'
    return
   end
   local ok,reason,retry=response(data,request.chatId)
   if request.mode=='confirm'then
    if ok then
     local profile={schema=1,owner=self.owner,token=request.token,chatId=request.chatId,confirmed=true,enabled=true,remoteEnabled=false,shareGroup=request.groupTitle~=nil,groupTitle=request.groupTitle}
     local saved,value=pcall(o.save,self.owner,profile)
     if saved and value then self.profile=profile;self.setup=false;self.status='Подключено. Telegram подтвердил отправку теста; включены новые начисления.'
     else self.profile=nil;self.status='Тест отправлен, но защищённое сохранение не удалось. Отправка не включена.'end
    else
     self.status=reason=='token'and'Неверный токен. Отправка не включена.'or(reason=='blocked'and'Открой своего бота и нажми Start. Проверь Chat ID. Отправка не включена.'or'Тест не подтверждён. Проверь бота, Chat ID и соединение; отправка не включена.')
    end
   elseif ok then
    if o.log and request.entry and request.entry.event and request.entry.event.kind~='item'then o.log('Telegram accepted: '..request.entry.event.kind)end
    self.status='Последнее уведомление отправлено.';self.nextAt=now+1
    elseif reason=='bad_request'and request.entry.photo then
     request.entry.photo=nil;table.insert(self.queue,1,request.entry);self.nextAt=now+1
   elseif reason=='rate'and request.entry.attempts<2 then
    request.entry.attempts=request.entry.attempts+1;table.insert(self.queue,1,request.entry);self.nextAt=now+retry;self.status='Лимит Telegram. Отправка продолжится после паузы.'
   else self.nextAt=now+3;self.status='Доставка не подтверждена. Запись осталась в локальном журнале.'end
   return
  end
  if not self.profile or self.profile.enabled~=true or now<self.nextAt then return end
  while self.queue[1]and(now-self.queue[1].created>120 or self.queue[1].owner~=self.owner)do table.remove(self.queue,1)end
  if self.queue[1]and self.queue[1].readyAt and now<self.queue[1].readyAt then return end
  local e=table.remove(self.queue,1);if not e then return end
  if not miniAppAllows(e.event and e.event.kind or 'daily',self.profile) then return end
  if e.event then e.text=clip(formatPaydayNotice(e.event,e.owner,e.today):gsub('[%z\1-\8\11\12\14-\31\127]',' '),600)end
   local ok,job
   if e.photo and o.backend.startPhoto then
    ok,job=pcall(o.backend.startPhoto,self.profile.token,self.profile.chatId,e.text,e.photo)
   end
   if not job then
    e.photo=nil
    ok,job=pcall(o.backend.start,self.profile.token,self.profile.chatId,e.text)
   end
  if not ok or not job then self.status='Не удалось начать отправку. Запись осталась в журнале.';self.nextAt=now+5;return end
  self.active={job=job,owner=self.owner,mode='notify',chatId=self.profile.chatId,entry=e,started=now}
 end
 function T:dailyRoute()
  loadOwner()
  local p=self.profile
  if not p or not p.confirmed or not p.enabled or not tonumber(p.chatId)or tonumber(p.chatId)<=0 then return end
  if not miniAppAllows('daily',p) then return end
  local bot=p.token:match('^(%d+):')
  if not bot then return end
  return sha256(bot..'|'..p.chatId)
 end
 function T:canDaily(route)
  return type(route)=='string'and self:dailyRoute()==route and #self.queue<15
 end
 function T:queueDaily(route,text)
  if not self:canDaily(route)or type(text)~='string'or text==''then return false end
  local now=o.now()
  self.queue[#self.queue+1]={owner=self.owner,text=clip(text,600),created=now,attempts=0,daily=route}
  return true
 end
 function T:dropDaily(route)
  for i=#self.queue,1,-1 do if self.queue[i].daily==route then table.remove(self.queue,i)end end
 end

 -- BROOKS Connection: outbound status only, no login or reconnect automation.
 local function eligible(p,kind)
  return type(p)=='table'and p.confirmed==true and p.enabled==true and p.connectionEnabled==true
   and (tonumber(p.chatId)or 0)>0 and (not kind or miniAppAllows(kind,p))
 end
 local function sendConn(p,kind)
  if conn.job or not eligible(p,kind)then return false end
  local text=kind=='connection_lost'and'🔌 BROOKS: соединение с игровым сервером прервано.'or'✅ BROOKS: персонаж снова в игре.'
  local ok,job=pcall(o.backend.start,p.token,p.chatId,text)
  if not ok or not job then return false end
  conn.job={id=job,chat=p.chatId,kind=kind,started=o.now()};return true
 end
 function T:connectionLost()
  local p=self.profile;local now=o.now()
  if not self.owner or conn.live~=self.owner or conn.offline or not eligible(p)then return false end
  if conn.lastNotice>=0 and now-conn.lastNotice<10 then return false end
  conn.offline={owner=self.owner,chat=p.chatId,at=now}
  conn.live=nil;conn.readySince=nil;conn.lastNotice=now
  return sendConn(p,'connection_lost')
 end
 function T:connectionTick(ready)
  local now=o.now()
  if conn.lastPoll==now then return end;conn.lastPoll=now
  if conn.job then
   local j=conn.job;local ok,done,data=pcall(o.backend.poll,j.id)
   if not ok or now-j.started>16 then pcall(o.backend.cancel,j.id);conn.job=nil
   elseif done then
    if response(data,j.chat)and o.log then o.log('Telegram accepted: '..j.kind)end;conn.job=nil
   end
  end
  if conn.offline and (now-conn.offline.at>43200 or (self.owner and self.owner~=conn.offline.owner))then conn.offline=nil end
  local p=self.profile
  if not ready or not self.owner or not eligible(p)then conn.readySince=nil;return end
  if not conn.readySince or conn.readySince.owner~=self.owner then conn.readySince={owner=self.owner,at=now};return end
  if now-conn.readySince.at<3 then return end
  conn.live=self.owner
  if conn.offline and conn.offline.owner==self.owner then
   if conn.offline.chat~=p.chatId then conn.offline=nil;return end
   if not conn.job then conn.offline=nil;sendConn(p,'connection_restored')end
  end
 end
 function T:shutdown()
  cancel();self.queue={}
  if conn.job then pcall(o.backend.cancel,conn.job.id);conn.job=nil end
  conn.offline=nil;conn.live=nil
 end
 return T
end
-- End optional Telegram controller.

-- Remote intents bind to one character, one current dialog and a short-lived confirmation.
local function makeRemoteIntents(o)
 local R={pending={},sequence=0,dialog=nil,call=nil,status='Пульт выключен.'}
 local function clean(s)return o.normalize(type(s)=='string'and s or''):gsub('{%x%x%x%x%x%x}',''):gsub('%s+',' '):match('^%s*(.-)%s*$')end
 local function entry(kind,data)
  R.sequence=R.sequence+1
  local nonce=o.hash(o.session..':'..R.sequence..':'..o.now()):sub(1,20)
  local e={nonce=nonce,kind=kind,data=data,owner=o.owner(),expires=o.now()+30,stage='initial'};R.pending[nonce]=e;return e
 end
 local function buttons(e,first,action,second,other)
  return {inline_keyboard={{{text=first,callback_data=e.nonce..':'..action},{text=second,callback_data=e.nonce..':'..other}}}}
 end
 function R:invalidate()
  self.pending={};self.dialog=nil;self.call=nil
 end
 function R:dialogChanged(id,style,title,b1,b2,text)
  self.dialog=nil
  for nonce,e in pairs(self.pending)do if e.kind=='dialog'then self.pending[nonce]=nil end end
  if not o.enabled()or not o.ready()or style~=0 then return end
  title,text,b1,b2=clean(title),clean(text),clean(b1),clean(b2)
  local positive={['принять']=true,['да']=true,['согласен']=true,['купить']=true}
  local negative={['отклонить']=true,['отказаться']=true,['нет']=true,['отмена']=true}
  if not positive[o.fold(b1)]or not negative[o.fold(b2)]or title==''or text==''then return end
  local full='Предложение в игре\n'..title..'\n'..text..'\nКнопки: '..b1..' / '..b2
  -- No active button when a full review does not fit; never truncate financial terms.
  if #full>600 then o.send('Большое предложение: '..title..'\nПолный текст проверь в игре. Удалённое подтверждение недоступно.');return end
  local snapshot={id=id,title=title,text=text,style=style,button1=b1,button2=b2}
  self.dialog=snapshot;local e=entry('dialog',snapshot)
  o.send(full,buttons(e,b1,'accept',b2,'decline'))
 end
 local function player(s)
  return s:find('[vip',1,true)or s:find('[premium]',1,true)or s:find('[forever]',1,true)or s:find('[семья]',1,true)or s:find('говорит:',1,true)or s:match('[%w_]+%[%d+%]%s*:')
 end
 function R:message(raw)
  if not o.enabled()or not o.ready()then return end
  local text=clean(raw);local low=o.fold(text);if player(low)then return end
  if low:match('^sms:')or low:match('^%[sms%]')or low:match('^смс:')or low:match('^%[смс%]')then
   local phone=low:match('телефон%s*:%s*(%d+)')or low:match('номер%s*:%s*(%d+)')
   if #text<=600 then o.send('Входящее СМС\n'..text..(phone and('\nОтветь на это сообщение или /sms '..phone..' текст')or'\nОтвет: /sms НОМЕР текст'),nil,phone and{phone=phone}or nil)end
   return
  end
  local incoming=low:match('^вам звонит')or low:match('^%[телефон%].-вам звонит')or low:match('^входящий вызов')
  if incoming then
   for nonce,e in pairs(self.pending)do if e.kind=='call'then self.pending[nonce]=nil end end
   self.call=nil
   if #text>550 then return end
   if low:find('/p',1,true)and low:find('/h',1,true)then
    local e=entry('call',{raw=text});self.call=e.nonce;o.send('Входящий звонок\n'..text..'\nАудиомост не подключён.',buttons(e,'Ответить','answer','Отклонить','hangup'))
   else o.send('Входящий звонок\n'..text..'\nКоманды звонка в сообщении не распознаны. Кнопки управления не добавлены.')end
  elseif low:find('разговор окончен',1,true)or low:find('вызов завершён',1,true)or low:find('собеседник повесил трубку',1,true)then
   self.call=nil;for nonce,e in pairs(self.pending)do if e.kind=='call'then self.pending[nonce]=nil end end
  end
 end
 function R:sms(phone,text)
  if not o.enabled()or not o.ready()then return false,'Игра или пульт не готовы.'end
  if type(phone)~='string'or not phone:match('^%d+$')or #phone<3 or #phone>15 or type(text)~='string'or #text<1 or #text>160 or text:find('[%z\1-\31\127]')then return false,'Формат: /sms НОМЕР текст, одной строкой.'end
  local encoded=o.smsCommand(phone,text)
  if type(encoded)~='string'or #encoded>140 then return false,'Текст не поддерживается игрой или слишком длинный.'end
  local e=entry('sms',{phone=phone,text=text,command=encoded});e.stage='confirm'
  o.send('Отправить игровое СМС?\nНомер: '..phone..'\nТекст: '..text..'\nВ игре будет использована команда /sms.',buttons(e,'Отправить','send','Отмена','cancel'))
  return true
 end
 local function valid(e)
  if not e or e.owner~=o.owner()or o.now()>e.expires or not o.enabled()or not o.ready()then return false end
  if e.kind=='dialog'then
   local current=o.dialog()
   return current and R.dialog==e.data and current.id==e.data.id and clean(current.title)==e.data.title and clean(current.text)==e.data.text
  elseif e.kind=='call'then return R.call==e.nonce end
  return true
 end
 function R:callback(data)
  if type(data)~='string'then return 'Неизвестная кнопка.'end
  local nonce,action=data:match('^([a-f0-9]+):([a-z]+)$');local e=nonce and self.pending[nonce]
  if not valid(e)then if nonce then self.pending[nonce]=nil end;return 'Действие устарело или окно уже изменилось.'end
  if action=='cancel'then self.pending[nonce]=nil;return 'Отменено.'end
  if e.kind=='dialog'and action=='accept'and e.stage=='initial'then
   e.stage='confirm'
   o.send('Подтвердить действие?\n'..e.data.title..'\n'..e.data.text,buttons(e,'Подтвердить','commit','Отмена','cancel'))
   return 'Проверь условия и нажми подтверждение.'
  end
  local op
  if e.kind=='dialog'and(action=='decline'or action=='commit'and e.stage=='confirm')then op=action=='decline'and 0 or 1
  elseif e.kind=='sms'and action=='send'and e.stage=='confirm'then op='sms'
  elseif e.kind=='call'and(action=='answer'or action=='hangup')then op=action=='answer'and'/p'or'/h'
  else return 'Сначала требуется подтверждение.'end
  self.pending[nonce]=nil
  o.dispatch(function()
   if not valid(e)then o.send('Действие отменено: состояние игры изменилось.');return end
   if e.kind=='dialog'then self.dialog=nil;o.answerDialog(e.data.id,op)
   elseif e.kind=='sms'then o.sendGame(e.data.command)
   else self.call=nil;o.sendGame(op)end
   o.send('Запрос передан игре. Выполнение подтверждает сервер.')
  end)
  return 'Передаю запрос игре.'
 end
 function R:poll()
  for nonce,e in pairs(self.pending)do if o.now()>e.expires or e.owner~=o.owner()then self.pending[nonce]=nil end end
 end
 return R
end
-- End remote intents.

-- Private-chat receiver. Webhooks are inspected, never removed; initial backlog is discarded.
local function makeRemoteReceiver(o)
 local P={ready=false,key=nil,owner=nil,active=nil,queue={},offset=0,nextAt=0,phase='webhook',blocked=false,replies={},status='Пульт выключен.'}
 function P:reset()
  if self.active then pcall(o.backend.cancel,self.active.job)end
  self.active=nil;self.queue={};self.replies={};self.ready=false;self.offset=0;self.key=nil;self.owner=nil;self.phase='webhook';self.blocked=false;self.nextAt=0
  o.invalidate()
 end
 function P:send(text,markup,meta)
  if not self.ready or type(text)~='string'or #text>700 then return false end
  if #self.queue>=20 then self.status='Очередь пульта переполнена. Действия проверь в игре.';return false end
  self.queue[#self.queue+1]={method='sendMessage',payload={chat_id=self.chatId,text=text,reply_markup=markup,link_preview_options={is_disabled=true}},meta=meta,ts=o.now()}
  return true
 end
 local function authorized(user,chat)
  return type(user)=='table'and user.is_bot==false and tonumber(user.id)==tonumber(P.chatId)and type(chat)=='table'and chat.type=='private'and tonumber(chat.id)==tonumber(P.chatId)
 end
 local function ack(query,text)
  if #text>140 then local n=140;while n>0 and text:byte(n+1)>=128 and text:byte(n+1)<=191 do n=n-1 end;text=text:sub(1,n)end
  if #P.queue>=20 then return end
  if type(query.id)=='string'and #query.id<=200 and query.id:match('^[A-Za-z0-9_%-]+$')then
   table.insert(P.queue,1,{method='answerCallbackQuery',payload={callback_query_id=query.id,text=text},ts=o.now()})
  end
 end
 function P:update(u)
  if type(u)~='table'then return end
  local q=u.callback_query
  if type(q)=='table'then
   local profile=o.profile();if not profile or not profile.remoteEnabled then return end
   local m=q.message
   if type(m)~='table'or not authorized(q.from,m.chat)or type(m.from)~='table'or m.from.is_bot~=true or tonumber(m.from.id)~=tonumber(self.botId)then return end
   ack(q,o.callback(q.data));return
  end
  local m=u.message
  if type(m)~='table'or not authorized(m.from,m.chat)or type(m.date)~='number'or m.date<self.startedAt-2 or o.now()-m.date>60 or m.date>o.now()+10 then return end
  if type(m.text)=='string'and #m.text<=512 then
   local cmd=m.text:match('^/([a-zA-Z]+)')
   if cmd then
    cmd=cmd:lower()
    if cmd=='start'or cmd=='help'or cmd=='payday'or cmd=='today'then
     local tail=m.text:match('^/[a-zA-Z]+(.*)$')or ''
     if tail==''or tail:match('^%s')or tail:match('^@[A-Za-z0-9_]+%s*$')then
      if cmd=='today'or cmd=='payday'then
       self:send(o.readToday and o.readToday()or 'Подтверждённых сумм за сегодня пока нет.')
      else
       self:send('ARIZONA PAYDAY • BROOKS\nБот на связи. /today — подтверждённые суммы за день. /payday — тот же итог.\nПейдей и покупки приходят, пока помощник подключён к игре.')
      end
      return
     end
    end
   end
  end
  local profile=o.profile();if not profile or not profile.remoteEnabled then return end
  if m.voice or m.audio then self:send('Живой голосовой мост пока не подключён. Доступны текстовые СМС и кнопки предложений.');return end
  if type(m.text)~='string'or #m.text>512 then return end
  local phone,text=m.text:match('^/sms%s+(%d+)%s+(.+)$')
  if phone then local ok,why=o.sms(phone,text);if not ok then self:send(why)end;return end
  local reply=m.reply_to_message
  local target=type(reply)=='table'and self.replies[reply.message_id]
  if target and target.owner==self.owner and target.expires>=o.now()then local ok,why=o.sms(target.phone,m.text);if not ok then self:send(why)end;return end
  self:send('Пульт BROOKS Helper\nСМС: /sms НОМЕР текст. Перед отправкой появится подтверждение. На входящее СМС с известным номером можно ответить функцией Reply. Предложения приходят кнопками. Игра должна быть запущена. Голосовой мост не подключён.')
 end
 local function fail(text)
  P.ready=false;P.blocked=true;P.queue={};P.status=text;o.invalidate()
 end
 function P:poll()
  local p=o.profile()
  if not p or p.enabled~=true or p.confirmed~=true or (tonumber(p.chatId)or 0)<=0 then if self.key then self:reset()end;self.status='Telegram не подключён.';return end
  local key=p.owner..'|'..p.token..'|'..p.chatId
  if key~=self.key then self:reset();self.key=key;self.owner=p.owner;self.chatId=p.chatId;self.botId=p.token:match('^(%d+):');self.startedAt=o.now();self.status='Проверяю подключение пульта.'end
  if self.blocked then return end
  local now=o.now()
  for id,target in pairs(self.replies)do if target.expires<now or target.owner~=self.owner then self.replies[id]=nil end end
  if self.active then
   local request=self.active;local ok,done,body=pcall(o.backend.poll,request.job)
   if not ok or now-request.started>16 then pcall(o.backend.cancel,request.job);self.active=nil;self.nextAt=now+5;self.status='Нет ответа Telegram; действия не выполняются.';return end
   if not done then return end;self.active=nil
   local decoded,r=pcall(o.decode,body or'')
   if not decoded or type(r)~='table'or r.ok~=true then
    if type(r)=='table'and r.error_code==409 then fail('Бот уже обслуживается другим обработчиком. Пульт не включён; настройки чужого обработчика не менялись.')
    else self.nextAt=now+5;self.status='Ошибка связи пульта с Telegram.'end
    return
   end
   if request.method=='getWebhookInfo'then
    if type(r.result)~='table'or r.result.url~=''then fail('У бота подключён webhook. Для пульта нужен отдельный бот; webhook не удалялся.');return end
    self.phase='drain';self.status='Пропускаю старые команды.'
   elseif request.method=='getUpdates'then
    if type(r.result)~='table'then fail('Неверный ответ Telegram. Пульт остановлен.');return end
    local count=0
    for _,u in ipairs(r.result)do
     if type(u)=='table'and type(u.update_id)=='number'and u.update_id>=self.offset and u.update_id==math.floor(u.update_id)then
      self.offset=u.update_id+1;count=count+1
      if self.phase=='poll'then self:update(u)end
     end
    end
    if self.phase=='drain'and count<5 then self.phase='poll';self.ready=true;self.status='Пульт подключён. Принимаются только новые команды из твоего личного чата.'end
   elseif request.method=='sendMessage'and request.meta and type(r.result)=='table'and type(r.result.chat)=='table'and tonumber(r.result.chat.id)==tonumber(self.chatId)then
    local id=r.result.message_id;if type(id)=='number'then self.replies[id]={phone=request.meta.phone,owner=self.owner,expires=now+180}end
   end
   return
  end
  if now<self.nextAt then return end
  local request=table.remove(self.queue,1)
  while request and now-request.ts>20 do request=table.remove(self.queue,1)end
  if not request then
   if self.phase=='webhook'then request={method='getWebhookInfo',payload={}}
   else request={method='getUpdates',payload={offset=self.offset,limit=5,timeout=self.phase=='poll'and 5 or 0,allowed_updates=p.remoteEnabled and {'message','callback_query'} or {'message'}}}end
  end
  local ok,job=pcall(o.backend.request,p.token,request.method,request.payload)
  if not ok or not job then self.nextAt=now+5;self.status='Не удалось начать запрос пульта.';return end
  request.job=job;request.started=now;self.active=request
 end
 return P
end
-- End private-chat receiver.

local remoteIntents,remoteReceiver
local telegram
local payday=makePaydayJournal({normalize=jsonTextUtf8,fold=priceFold,decode=decodeJson,now=os.time,
 owner=function()
  if type(sampGetCurrentServerAddress)~='function'or type(sampGetPlayerIdByCharHandle)~='function'or type(sampGetPlayerNickname)~='function'or PLAYER_PED==nil then return end
  local found,id=sampGetPlayerIdByCharHandle(PLAYER_PED);if not found then return end
  local nick=sampGetPlayerNickname(id);local address,port=sampGetCurrentServerAddress()
  if type(nick)~='string'or nick==''or type(address)~='string'or address==''or type(port)~='number'then return end
  return address..':'..port..'|'..nick
 end,
 emit=function(event,owner,today)if telegram then telegram:onEvent(event,owner,today)end end,
 receiptSample=function(source,raw)log('Payday V2 unmatched receipt field ['..tostring(source)..']: '..raw)end,
 receiptLog=function(r)log('Payday V2 income: salary='..((next(r.salary)or next(r.salary_org))and 'yes'or'no')..'; deposit='..(next(r.deposit)and 'yes'or'no'))end,
 path=function(id)return root..'/payday_'..sha256(id):sub(1,24)..'.json'end,
 read=function(path)return readJsonFile(path,4194304)end,write=function(path,data)return writeJsonFile(path,data,4194304)end})
local paydayNames={sale='Продажа',purchase='Покупка',payday='Пейдей',salary_org='Зарплата организации',salary='Зарплата',deposit='Доход по депозиту',bonus='Денежный бонус',item='Предмет / кейс',notice='Уведомление: формат не распознан'}
-- Local encrypted settings are deliberately separate from ordinary JSON settings and updater payloads.
local telegramWindows=makeTelegramWindowsBackend()
local function telegramPath(owner)return root..'/telegram_'..sha256(owner):sub(1,24)..'.dat'end
local function readTelegramProfile(owner)
 local f=io.open(telegramPath(owner),'rb');if not f then return end
 local encrypted=f:read(16385);f:close();if #encrypted>16384 then error('protected profile')end
 local value=telegramWindows.crypt(encrypted,true);if not value then error('protected profile')end
 local ok,data=pcall(decodeJson,value);if not ok or type(data)~='table'then error('protected profile')end
 return data
end
local function writeTelegramProfile(owner,data)
 local encoded,plain=pcall(encodeJson,data);if not encoded or type(plain)~='string'or #plain>8192 then return false end
 local encrypted=telegramWindows.crypt(plain,false);if not encrypted then return false end
 local path=telegramPath(owner);local f=io.open(path..'.new','wb');if not f then return false end
 local wrote=f:write(encrypted);local closed=f:close()
 if not wrote or not closed then os.remove(path..'.new');return false end
 local old=io.open(path,'rb');local exists=old~=nil;if old then old:close()end
 os.remove(path..'.previous')
 if exists and not os.rename(path,path..'.previous')then os.remove(path..'.new');return false end
 if not os.rename(path..'.new',path)then if exists then os.rename(path..'.previous',path)end;os.remove(path..'.new');return false end
 os.remove(path..'.previous');return true
end
local function removeTelegramProfile(owner)
 local good=true
 for _,suffix in ipairs({'','.previous','.new'})do
  local path=telegramPath(owner)..suffix;local f=io.open(path,'rb')
  if f then f:close();if not os.remove(path)then good=false end end
 end
 return good
end
local paydayPhotoIndex
local function paydayPhotoId(name)
 local item=type(name)=='string' and name:match('^%s*:[iI][tT][eE][mM](%d+):%s*$')
 if item and tonumber(item)<=99999 then return tonumber(item)end
 if not paydayPhotoIndex then paydayPhotoIndex=readJsonFile(root..'/payday-icons-v1/index.json',1048576)or{} end
 local normalized=priceFold(name):gsub('{%x%x%x%x%x%x}',''):gsub('ё','е'):gsub('%s+',' '):match('^%s*(.-)%s*$')
 local id=paydayPhotoIndex[normalized]
 if type(id)=='number'then return id end
end
telegram=makeTelegramController({backend=telegramWindows,now=os.time,decode=decodeJson,names=paydayNames,photo=paydayPhotoId,
 owner=function()return payday.current and payday.current.owner end,load=readTelegramProfile,save=writeTelegramProfile,remove=removeTelegramProfile,log=log})
local function remoteReady()
 return type(isSampAvailable)=='function'and isSampAvailable()and type(isPlayerPlaying)=='function'and PLAYER_HANDLE~=nil and isPlayerPlaying(PLAYER_HANDLE)and payday.current~=nil
end
local function remoteEnabled()
 return telegram.profile and telegram.profile.enabled and telegram.profile.remoteEnabled and remoteReceiver and remoteReceiver.ready and remoteReceiver.owner==(payday.current and payday.current.owner)
end
local function liveRemoteDialog()
 if type(sampIsDialogActive)~='function'or not sampIsDialogActive()or type(sampGetCurrentDialogId)~='function'or type(sampGetDialogCaption)~='function'or type(sampGetDialogText)~='function'then return end
 return {id=sampGetCurrentDialogId(),title=sampGetDialogCaption(),text=sampGetDialogText()}
end
remoteIntents=makeRemoteIntents({normalize=jsonTextUtf8,fold=priceFold,hash=sha256,session=tostring(os.time())..':'..tostring({}),now=os.time,
 owner=function()return payday.current and payday.current.owner end,enabled=remoteEnabled,ready=remoteReady,dialog=liveRemoteDialog,
 smsCommand=function(phone,text)
  local ok,value=pcall(cp,'/sms '..phone..' '..text);if not ok or type(value)~='string'or #value>140 then return end
  local round,utf=pcall(function()return encoding.UTF8:encode(value,'CP1251')end)
  if round and utf=='/sms '..phone..' '..text then return value end
 end,
 send=function(text,markup,meta)return remoteReceiver:send(text,markup,meta)end,dispatch=defer,
 answerDialog=function(id,button)if type(sampSendDialogResponse)~='function'then error('dialog response unavailable')end;sampSendDialogResponse(id,button,0,'')end,
 sendGame=function(command)
  if command~='/p'and command~='/h'and not command:match('^/sms %d+ [^%z\1-\31\127]+$')then error('remote command rejected')end
  if type(sampSendChat)~='function'then error('chat unavailable')end;sampSendChat(command)
 end})
remoteReceiver=makeRemoteReceiver({backend=telegramWindows,now=os.time,decode=decodeJson,profile=function()return telegram.profile end,
 readToday=function()
  local summary=payday:cashToday()
  return 'Пейдей за день\n'..telegram.incomeLines(summary)
 end,
 invalidate=function()remoteIntents:invalidate()end,callback=function(data)return remoteIntents:callback(data)end,sms=function(phone,text)return remoteIntents:sms(phone,text)end})
local telegramUI={}
local function ensureTelegramForm()
 if not telegramUI.token then telegramUI.token=imgui.new.char[256]();telegramUI.chat=imgui.new.char[48]();telegramUI.consent=imgui.new.bool(false)end
 if not telegramUI.remoteConsent then telegramUI.remoteConsent=imgui.new.bool(false)end
end
local function clearTelegramForm()
 if not telegramUI.token then return end
 ffi.fill(telegramUI.token,ffi.sizeof(telegramUI.token),0);ffi.fill(telegramUI.chat,ffi.sizeof(telegramUI.chat),0);telegramUI.consent[0]=false
end
local function drawTelegramSettings()
 local c=imgui.ImVec4
 local blue,mint,amber,dim=c(.35,.76,1,1),c(.38,.92,.75,1),c(1,.75,.42,1),c(.65,.72,.82,1)
 local bg,border,field=c(.10,.14,.21,1),c(.21,.34,.47,1),c(.075,.11,.17,1)
 local waiting=telegram.active and (telegram.active.mode=='confirm'or telegram.active.mode=='lookupGroup')
 local active=telegram.profile and telegram.profile.enabled
 local function card(id,height,draw)
  imgui.PushStyleColor(imgui.Col.ChildBg,bg)
  imgui.PushStyleColor(imgui.Col.Border,border)
  imgui.PushStyleVarVec2(imgui.StyleVar.WindowPadding,imgui.ImVec2(13,10))
  imgui.BeginChild(id,imgui.ImVec2(0,height),true,0)
  imgui.PopStyleVar()
  draw()
  imgui.EndChild()
  imgui.PopStyleColor(2)
 end
 local function primary(label)
  imgui.PushStyleColor(imgui.Col.Button,c(.08,.36,.60,1))
  imgui.PushStyleColor(imgui.Col.ButtonHovered,c(.11,.46,.73,1))
  imgui.PushStyleColor(imgui.Col.ButtonActive,c(.08,.31,.52,1))
  local pressed=imgui.Button(label,imgui.ImVec2(0,34))
  imgui.PopStyleColor(3)
  return pressed
 end
 local function pasteValue(kind,buf)
  local ok,src=pcall(imgui.GetClipboardText)
  local value
  if ok and src~=nil then
   if type(src)=='string'then value=src
   elseif type(src)=='cdata'then local good,str=pcall(ffi.string,src);if good then value=str end end
  end
  local v=value and value:match('^%s*(.-)%s*$')or ''
  if kind=='token' then
   v=telegram.credentials(v,'1')
   if not v then telegram.status='В буфере нет токена. Скопируй токен бота и попробуй снова.';return end
  else
   if not v:match('^%-?[1-9]%d*$')or #v>17 or math.abs(tonumber(v))>4503599627370495 then
    telegram.status='В буфере нет числового Chat ID.';return
   end
  end
  ffi.fill(buf,ffi.sizeof(buf),0);ffi.copy(buf,v,#v)
  telegram.status=kind=='token'and 'Токен вставлен. Проверь значение перед подтверждением.'or 'Chat ID вставлен.'
 end
 local function drawField(id,title,hint,buf,kind,pasteLabel,height)
  card(id,height,function()
   imgui.TextColored(blue,title)
   imgui.TextColored(dim,hint)
   local w=imgui.GetContentRegionAvail().x
   local pasteW=imgui.CalcTextSize(pasteLabel).x+24
   local horizontal=w>=pasteW+150
   imgui.PushStyleColor(imgui.Col.FrameBg,field)
   imgui.PushItemWidth(horizontal and (w-pasteW-10) or w)
   imgui.InputText('##'..id,buf,ffi.sizeof(buf),0)
   imgui.PopItemWidth()
   imgui.PopStyleColor()
   if horizontal then imgui.SameLine()end
   if imgui.Button(pasteLabel..'##'..id..'Paste',imgui.ImVec2(pasteW,0))then pasteValue(kind,buf)end
   if kind=='token' and buf[0]~=0 then imgui.TextWrapped(ffi.string(buf))end
  end)
 end
 imgui.TextColored(blue,'TELEGRAM  /  УВЕДОМЛЕНИЯ')
 imgui.TextWrapped('Пейдей, покупки и награды для текущего персонажа.')
 imgui.Spacing()
 card('##tgStatusCard',83,function()
  imgui.TextColored(active and mint or (waiting and blue or amber),waiting and 'ПРОВЕРЯЮ ПОДКЛЮЧЕНИЕ' or (active and 'ПОДКЛЮЧЕНО' or 'ОТПРАВКА НЕ ВКЛЮЧЕНА'))
  imgui.TextWrapped(telegram.status)
 end)
 if waiting then
  imgui.TextColored(dim,'Токен скрыт. Жду ответа Telegram.')
  if imgui.Button('Отменить проверку##tgCancel')then telegram:cancelSetup();clearTelegramForm()end
 elseif telegram.groupCandidate then
  local g=telegram.groupCandidate
  imgui.TextColored(blue,'ПОЛУЧАТЕЛЬ: '..g.title)
  imgui.TextWrapped('Все участники этой группы увидят новые пейдеи, покупки, продажи и награды. Старая история не отправляется.')
  if primary('Подтвердить группу и отправить тест')then defer(function()telegram:confirmGroup()end)end
  imgui.SameLine()
  if imgui.Button('Назад##tgGroupBack')then telegram:cancelSetup();telegram.setup=true;clearTelegramForm()end
 elseif telegram.setup or not telegram.profile then
  ensureTelegramForm()
  if not telegram.setup then telegram.setup=true;telegramUI.consent[0]=false end
  imgui.Spacing()
  drawField('tgTokenField','01  Токен бота','Скопируй токен в Telegram или вставь через Ctrl+V.',telegramUI.token,'token','Вставить токен',164)
  drawField('tgChatField','02  Chat ID','ID личного чата или группы. У группы ID с минусом.',telegramUI.chat,'chat','Вставить Chat ID',108)
  imgui.Checkbox('Разрешаю отправлять все новые события в указанный чат',telegramUI.consent)
  imgui.TextWrapped('Токен виден только до подтверждения. Сохранённое подключение защищено Windows.')
  local groupInput=ffi.string(telegramUI.chat):match('^%s*%-')~=nil
  if primary(groupInput and 'Проверить группу' or 'Подтвердить и отправить тест')then
   local token,chat,consent=ffi.string(telegramUI.token),ffi.string(telegramUI.chat),telegramUI.consent[0]
   local checked,recipient=telegram.credentials(token,chat)
   if not checked then
    telegram.status='Проверь токен и числовой Chat ID.'
   elseif not consent then telegram.status='Отметь согласие рядом с кнопкой теста.'
   else
    clearTelegramForm()
    defer(function()if tonumber(recipient)<0 then telegram:checkGroup(checked,recipient,true)else telegram:connect(checked,recipient,true)end end)
   end
  end
  if telegram.profile then
   imgui.SameLine()
   if imgui.Button('Назад##tgBack')then telegram:cancelSetup();clearTelegramForm()end
  end
 else
  imgui.Spacing()
  if primary('Изменить подключение')then ensureTelegramForm();telegram.setup=true;telegramUI.consent[0]=false end
  imgui.Spacing()
 if telegram.profile then
  imgui.TextColored(quiet,'Chat ID: …'..telegram.profile.chatId:sub(-4))
  local enabled=imgui.new.bool(telegram.profile.enabled)
  if imgui.Checkbox('Отправлять новые начисления в Telegram',enabled)then local value=enabled[0];defer(function()telegram:setEnabled(value)end)end
  ensureTelegramForm()
  if telegram.profile.shareGroup then
   imgui.TextWrapped('Группа: '..telegram.profile.groupTitle)
   imgui.TextWrapped('Сюда идут все новые события. Управление игрой из группы отключено.')
   return
  end
  imgui.Separator()
  imgui.TextColored(accent,'Связь с сервером')
  local cn=imgui.new.bool(telegram.profile.connectionEnabled==true)
  if imgui.Checkbox('Личные уведомления о разрыве и возвращении',cn)then
   local value=cn[0];defer(function()telegram:setConnectionEnabled(value)end)
  end
  imgui.TextWrapped('Уведомления при наблюдаемом разрыве и возвращении того же персонажа. Коды входа не передаются.')
  imgui.Separator();imgui.TextColored(accent,'Telegram-пульт · тестовая интеграция')
  imgui.TextWrapped(remoteReceiver.status)
  imgui.TextWrapped('Поддерживаются короткие предложения в обычных окнах SA:MP с двумя кнопками, входящие СМС и уведомления о звонках. CEF-обмены и живой голос пока не поддерживаются. Игра должна оставаться запущенной.')
  if telegram.profile.remoteEnabled then
   if imgui.Button('Выключить Telegram-пульт')then defer(function()telegram:setRemoteEnabled(false);remoteReceiver:reset()end)end
  else
   imgui.Checkbox('Разрешаю управление игрой из моего личного Telegram-чата',telegramUI.remoteConsent)
   if imgui.Button('Включить Telegram-пульт')then local consent=telegramUI.remoteConsent[0];defer(function()telegram:setRemoteEnabled(true,consent);telegramUI.remoteConsent[0]=false end)end
  end
  imgui.TextWrapped('Для пульта используй отдельного бота без webhook и другого обработчика. Принятие предложения требует второго подтверждения; кнопка действует 30 секунд. СМС отправляется после предпросмотра и подтверждения. Голосовые сообщения не передаются в игровой звонок.')
  if imgui.Button('Отключить и удалить подключение')then defer(function()telegram:disconnect();clearTelegramForm()end)end
 end
 end
end
-- End optional Telegram UI.

local function drawPayday()
 local vec2,vec4=imgui.ImVec2,imgui.ImVec4
 local rose,ink,muted=vec4(1,0.37,0.46,1),vec4(0.96,0.97,1,1),vec4(0.70,0.75,0.84,1)
 local mint,amber=vec4(0.53,0.93,0.77,1),vec4(1,0.78,0.51,1)
 local panel,card,edge=vec4(0.105,0.127,0.174,1),vec4(0.127,0.152,0.208,1),vec4(0.24,0.28,0.38,1)
 local function beginCard(id,w,h,bg)
  imgui.PushStyleColor(imgui.Col.ChildBg,bg or card)
  imgui.PushStyleColor(imgui.Col.Border,edge)
  imgui.PushStyleColor(imgui.Col.Text,ink)
  imgui.BeginChild(id,vec2(w,h),true,imgui.WindowFlags.NoScrollbar)
 end
 local function endCard()
  imgui.EndChild()
  imgui.PopStyleColor(3)
 end
 local function wrapped(color,text)
  imgui.PushStyleColor(imgui.Col.Text,color)
  imgui.TextWrapped(text)
  imgui.PopStyleColor()
 end
 local function measured(text,w)
  local ok,v=pcall(imgui.CalcTextSize,text,nil,false,math.max(100,w))
  if ok and v and v.y then return math.max(18,v.y)end
  local chars=#text:gsub('[\128-\191]','')
  return 22*math.max(1,math.ceil(chars/math.max(8,math.floor(w/9))))
 end
 local function badge(label,value,width,col)
  beginCard('##payBadge'..label,width,65)
  imgui.TextColored(muted,label)
  if headingFont then imgui.PushFont(headingFont)end
  imgui.TextColored(col,value)
  if headingFont then imgui.PopFont()end
  endCard()
 end
 local function button(label,active)
  imgui.PushStyleColor(imgui.Col.Button,active and vec4(0.52,0.15,0.22,1)or vec4(0.18,0.21,0.29,1))
  imgui.PushStyleColor(imgui.Col.ButtonHovered,vec4(0.62,0.21,0.29,1))
  imgui.PushStyleColor(imgui.Col.ButtonActive,vec4(0.70,0.26,0.34,1))
  imgui.PushStyleColor(imgui.Col.Text,ink)
  local pressed=imgui.Button(label)
  imgui.PopStyleColor(4)
  return pressed
 end
 local owner=payday.current and payday.current.owner or ''
 if payday.graphiteOwner~=owner then payday.graphiteOwner=owner;payday.graphiteDetails={};payday.filterKind='all'end
 local details=payday.graphiteDetails
 local aw=math.max(140,math.floor(imgui.GetContentRegionAvail().x)-2)
 beginCard('##payGraphiteHead',aw,110,panel)
 if headingFont then imgui.PushFont(headingFont)end
 imgui.TextColored(rose,'ПЕЙДЕЙ')
 if headingFont then imgui.PopFont()end
 local address,nick=owner:match('^([^|]+)|([^|]+)$')
 local label=address and (address:lower():find('space.arizona-rp.com:',1,true)and'Space'or'Текущий сервер')or 'Персонаж ещё не подключён'
 wrapped(muted,nick and(label..'  /  '..nick)or label)
 local notify=imgui.new.bool(cfg.paydayNotifications)
 if imgui.Checkbox('Карточка при начислении',notify)then cfg.paydayNotifications=notify[0];save()end
 endCard()
 imgui.Spacing()
 for i,o in ipairs({{'Сегодня','today'},{'7 дней','week'},{'Вся история','all'}})do
  if i>1 and aw>=310 then imgui.SameLine()end
  if button(o[1]..'##payPeriod',payday.period==o[2])then payday.period=o[2];payday.page=1 end
 end
 imgui.Spacing()
 for i,o in ipairs({{'Все','all'},{'Пейдей','pay'},{'Продажи','sale'},{'Награды','item'}})do
  if i>1 and aw>=460 then imgui.SameLine()end
  if button(o[1]..'##payKind'..o[2],(payday.filterKind or 'all')==o[2])then payday.filterKind=o[2];payday.page=1 end
 end
 local data=payday:rows(payday.period);local rows={};local count,storage,inventory=0,0,0
 local sources={chat=0,cef=0,dialog=0};local named,newest=0,nil
 for _,e in ipairs(data)do
  -- Hide old false-positive stock deliveries in this view; do not rewrite the journal.
  local raw=e.raw or''
  local group=e.kind=='item' and (raw:find('склад фракции',1,true)or raw:find('склад организации',1,true)or raw:find('склад семьи',1,true)or raw:find('склад банды',1,true))
  if not group then
    local pick=payday.filterKind
    if not pick or pick=='all'or pick==e.kind or (pick=='sale'and e.kind=='purchase')or (pick=='pay'and (e.kind=='payday'or payday:isPaydayCredit(e)))then rows[#rows+1]=e end
    if sources[e.source]~=nil then sources[e.source]=sources[e.source]+1 end
   if not newest or e.ts>newest then newest=e.ts end
   if e.kind=='item'then
    count=count+1
    if type(e.item)=='string'and e.item~=''then named=named+1 end
    if e.destination=='storage'then storage=storage+1 elseif e.destination=='inventory'then inventory=inventory+1 end
   end
  end
 end
 local cell=aw>=520 and math.floor((aw-20)/3)or aw
 badge('НАГРАДЫ',tostring(count),cell,ink)
 if aw>=520 then imgui.SameLine()end
 badge('В /storage',tostring(storage),cell,rose)
 if aw>=520 then imgui.SameLine()end
 badge('В ИНВЕНТАРЕ',tostring(inventory),cell,mint)
 imgui.TextWrapped('Записей: '..#rows..' · наград с названием: '..named..' · чат: '..sources.chat..' · уведомления игры: '..sources.cef..' · диалоги: '..sources.dialog)
 if newest then imgui.TextWrapped('Последняя запись: '..os.date('%d.%m %H:%M',newest))end
 local totals=payday:totals(payday.period)
 local deals=payday:sales(data)
 imgui.Spacing()
 if deals.market.n+deals.other.n>0 then wrapped(quiet,'Продажи отдельно: ЦР — '..deals.market.n..', прочие — '..deals.other.n)end
 wrapped(quiet,'Зарплата: '..priceLabel(totals.salary_org+totals.salary,'sa')..'   /   Депозит: '..priceLabel(totals.deposit,'sa')..'   /   Бонусы: '..priceLabel(totals.bonus,'sa'))
 if totals.unpriced>0 then wrapped(quiet,'Начислений без распознанной суммы: '..totals.unpriced)end
 if payday.error~=''then wrapped(accent,payday.error..' Записи пока в памяти, сохранение повторится.')end
 if #rows==0 then
  beginCard('##payEmpty',aw,78,panel);wrapped(muted,'Пока нет начислений за этот период. Новые награды появятся здесь автоматически.');endCard()
  return
 end
 local pages=math.max(1,math.ceil(#rows/20));payday.page=math.max(1,math.min(payday.page,pages))
 if pages>1 then
  if button('Назад##payPage',false)then payday.page=math.max(1,payday.page-1)end;imgui.SameLine()
  imgui.Text(payday.page..' / '..pages);imgui.SameLine()
  if button('Далее##payPage',false)then payday.page=math.min(pages,payday.page+1)end
 end
 local hour
 for idx=(payday.page-1)*20+1,math.min(payday.page*20,#rows)do
  local e=rows[idx];local eid=tostring(e.id or'none')..'_'..idx
  local group=os.date('%d.%m.%Y  /  %H:00',e.ts)
  if hour~=group then hour=group;imgui.Spacing();imgui.TextColored(quiet,group)end
  local item=e.kind=='item'
  local name=item and (e.item and e.item~=''and uiSkins.resolveItems(e.item) or'Предмет не указан')or(paydayNames[e.kind]or'Начисление')
  if item and e.quantity then name=name..' × '..e.quantity end
  local reason=item and('За что: '..(e.reason or'игра не указала'))or(e.reason and('За что: '..e.reason)or nil)
  local where=item and (e.destination=='storage'and'Забрать: /storage'or(e.destination=='inventory'and'Уже в инвентаре'or'Куда попало: игра не указала'))or nil
  local value=e.amount~=nil and priceLabel(e.amount,e.currency=='VC$'and 'vc'or 'sa')or((e.kind=='sale'or e.kind=='purchase'or e.kind=='deposit'or e.kind=='salary'or e.kind=='salary_org'or e.kind=='bonus')and'Сумма не указана'or nil)
  if e.kind=='sale' and e.venue=='market'then name='Продажа · Центральный рынок'end
  if e.kind=='purchase' and e.venue=='market'then name='Покупка · Центральный рынок'end
  local raw=e.raw or''
  local h=65+measured(name,aw-28)+(reason and measured(reason,aw-28)+5 or 0)+(where and measured(where,aw-28)+5 or 0)+(value and measured(value,aw-28)+5 or 0)
  if details[eid] then h=h+measured(raw,aw-28)+12 end
  beginCard('##payReward'..eid,aw,h,item and card or panel)
  imgui.TextColored(item and rose or muted,(item and'ЛИЧНАЯ НАГРАДА  /  'or(e.kind=='sale'and 'ПРОДАЖА  /  'or(e.kind=='purchase'and 'ПОКУПКА  /  'or 'НАЧИСЛЕНИЕ  /  ')))..os.date('%H:%M',e.ts))
  wrapped(ink,name)
  if reason then wrapped(muted,reason)end
  if where then wrapped(e.destination=='inventory'and mint or(e.destination=='storage'and rose or amber),where)end
  if value then wrapped(mint,value)end
  if raw~='' and imgui.SmallButton((details[eid] and'Скрыть' or 'Сообщение игры')..'##payRaw'..eid)then details[eid]=not details[eid] end
  if details[eid] then wrapped(muted,raw)end
  endCard()
 end
end
-- Read-only game message journal and offline estimates for gathering jobs.
local gathering={}
do
 local J=gathering
 local V,C=imgui.ImVec2,imgui.ImVec4
 local colors={mine=C(1,.80,.48,1),farm=C(.54,.96,.72,1)}
 local val=C(.96,.98,1,1)
 local blue=C(.49,.86,1,1)
 local warn=C(1,.71,.55,1)
 local terms={
  {name='Камень',mine=true,words={'камень','камня','камней'}},
  {name='Металл',mine=true,words={'металл','металла','металлов'}},
  {name='Сплав',mine=true,words={'сплав','сплава','сплавов'}},
  {name='Руда',mine=true,words={'руда','руду','руды'}},
  {name='Железная руда',mine=true,words={'железная руда','железную руду','железной руды'}},
  {name='Медная руда',mine=true,words={'медная руда','медную руду','медной руды'}},
  {name='Золотая руда',mine=true,words={'золотая руда','золотую руду','золотой руды'}},
  {name='Уголь',mine=true,farm=true,words={'уголь','угля'}},
  {name='Лён',farm=true,words={'лён','лен','льна'}},
  {name='Хлопок',farm=true,words={'хлопок','хлопка'}},
  {name='Редкая ткань',farm=true,words={'редкая ткань','редкую ткань','редкой ткани'}},
  {name='Краситель',farm=true,words={'краситель','красителя','красителей'}}
 }
 local itemByName,aliases={},{}
 for _,item in ipairs(terms)do
  itemByName[item.name]=item
  for _,word in ipairs(item.words)do aliases[word]=item end
 end
 local pages={
  mine={title='Шахта',tag='ДОБЫЧА РЕСУРСОВ',guide='Шахта — подработка для добычи камня, металла и других ресурсов. Маршрут ищи в игровом /gps: «Шахта (Добыча ресурсов)». Допуск и доступные инструменты проверь в игре.',
   tip='Перед поездкой проверь разрешение и свободное место. Оценка ниже не включает расходы на инструмент, аренду и сборы.'},
  farm={title='Ферма льна и хлопка',tag='УРОЖАЙ И ПРОДАЖА',guide='На ферме собирают лён, хлопок и дополнительные материалы. Ищи «Ферма (Добыча ресурсов)» в /gps. Условия работы и бонусы смотри в меню фермы.',
   tip='Лён и хлопок идут в разные строки, даже если собраны за один заход. Редкие находки считаются отдельно, если игра называет их в сообщении.'}
 }
 local limit=1048576
 local activeOwner,activeJob,session,rows,filename
 local dirty,nextSave=false,0
 local controls={}
 local source={}
 local recent,recentSince={},nil
 local function trim(s)return (s:gsub('^%s+',''):gsub('%s+$',''))end
 local function whole(s)
  s=trim(tostring(s or''))
  if not s:match('^%d+$')then return end
  local n=tonumber(s);if n and n>=1 and n<=1e15 then return n end
 end
 local function clean(raw)
  if type(raw)~='string'or #raw>480 then return end
  local str=jsonTextUtf8(raw);if not str then return end
  str=priceFold(str:gsub('{%x%x%x%x%x%x%x%x}',''):gsub('{%x%x%x%x%x%x}',''))
  return trim(str)
 end
 function J.parse(raw,armed)
  local text=clean(raw);if not text then return end
  local explicit
  repeat
   local tag,rest=text:match('^%[([^%]]+)%]%s*(.+)$')
   if not tag then break end
   if tag=='шахта'then if explicit=='farm'then return end;explicit='mine'
   elseif tag=='ферма'or tag=='ферма льна и хлопка'then if explicit=='mine'then return end;explicit='farm'
   elseif tag~='информация'and tag~='работа'and tag~='добыча ресурсов'then return end
   text=rest
  until false
  local body
  for _,prefix in ipairs({'вы добыли ','вы собрали ','вы успешно добыли ','вы успешно собрали ','добыто: ','собрано: '})do
   if text:sub(1,#prefix)==prefix then body=text:sub(#prefix+1);break end
  end
  if not body then return end
  body=trim(body:gsub('[%.!]+$',''):gsub('%s+шт$',''):gsub('%s+ед$',''))
  body=body:gsub('(%d+)%s+шт%.?%s*%)','%1)'):gsub('(%d+)%s+ед%.?%s*%)','%1)')
  local name,n=body:match('^(.-)%s*%(%s*(%d+)%s*%)$')
  if not name then name,n=body:match('^(.-)%s+[xX]%s*(%d+)$')end
  if not name then name,n=body:match('^(.-)%s*×%s*(%d+)$')end
  if not name then n,name=body:match('^(%d+)%s+шт%.?%s+(.+)$')end
  if not name then n,name=body:match('^(%d+)%s+(.+)$')end
  if not name then name,n=body:match('^(.-)%s*:%s*(%d+)$')end
  if not name then name,n=body:match('^(.-)%s+(%d+)$')end
  local item=name and aliases[trim(name)]
  n=whole(n)
  if not item or not n or n>100000 then return end
  local tagged=explicit and item[explicit] and explicit
  if explicit and not tagged then return end
  -- Without a trusted job tag, only a player-selected timed session and a unique resource qualify.
  local unique=item.mine~=item.farm and (item.mine and 'mine' or 'farm')or nil
  local job=tagged or (armed and armed==unique and armed)
  if not job then return end
  return job,item.name,n,tagged and 'tagged' or 'session'
 end
 local function validRow(e)
  return type(e)=='table'and pages[e.job] and itemByName[e.item] and itemByName[e.item][e.job]
   and type(e.ts)=='number'and e.ts>=1577836800 and e.ts<=4102444800
   and type(e.qty)=='number'and e.qty>=1 and e.qty<=100000 and e.qty==math.floor(e.qty)
   and (e.kind=='auto'or e.kind=='manual'or(e.kind=='sale'and type(e.cash)=='number'and e.cash>=1 and e.cash<=1e15 and e.cash==math.floor(e.cash)))
 end
 local function owner()
  if type(sampGetCurrentServerAddress)~='function'or type(sampGetPlayerIdByCharHandle)~='function'or type(sampGetPlayerNickname)~='function'or PLAYER_PED==nil then return end
  local found,id=sampGetPlayerIdByCharHandle(PLAYER_PED);if not found then return end
  local nick=sampGetPlayerNickname(id);local address,port=sampGetCurrentServerAddress()
  if type(nick)~='string'or nick==''or type(address)~='string'or address==''or type(port)~='number'then return end
  return address:lower()..':'..port..'|'..nick
 end
 local function flush()
  if not dirty or not filename then return true end
  local ok=writeJsonFile(filename,{version=1,entries=rows},limit)
  if ok then dirty=false end
  return ok
 end
 local function ensureOwner()
  local o=owner()
  if o==activeOwner then return o end
  if not flush()then return nil end
  activeOwner=o;activeJob=nil;session=nil;recent={};controls={}
  filename=o and (root..'/gathering_'..sha256(o):sub(1,24)..'.json')or nil
  rows={}
  local value=filename and readJsonFile(filename,limit)
  if type(value)=='table'and type(value.entries)=='table'then
   for _,e in ipairs(value.entries)do
    if #rows>=3500 then break end
    if validRow(e)then rows[#rows+1]=e end
   end
  end
  return o
 end
 function J.salesSince(from,to)
  local out={mine={amount=0,count=0},farm={amount=0,count=0}}
  if not ensureOwner()then return out end
  from=tonumber(from)or 0;to=tonumber(to)or os.time()
  for _,item in ipairs(rows)do
   local v=out[item.job]
   if v and item.kind=='sale'and item.ts>=from and item.ts<=to and type(item.cash)=='number'then
    v.amount=v.amount+item.cash;v.count=v.count+1
   end
  end
  return out
 end
 local function append(job,name,n,kind,cash,origin)
  if not ensureOwner()then return false end
  local e={job=job,item=name,qty=n,kind=kind,ts=os.time(),cash=cash,origin=origin}
  if not validRow(e)then return false end
  rows[#rows+1]=e
  if #rows>3500 then table.remove(rows,1);if session then session.index=math.max(0,session.index-1)end end
  if not dirty then nextSave=e.ts+3 end
  dirty=true
  return true
 end
 function J.observe(raw)
  -- Existing server-message hook only: do not start/perform jobs or send commands.
  local job,name,n,origin=J.parse(raw,activeJob)
  if not job or not ensureOwner()then return false end
  if origin=='session'and job~=activeJob then return false end
  local now=os.time()
  local key=job..'|'..name..'|'..n
  local clock=clockSeconds()
  if not recentSince or clock<recentSince or clock-recentSince>5 then recentSince=clock;recent={}end
  if recent[key]and clock-recent[key]<.22 then return false end
  recent[key]=clock
  if not append(job,name,n,'auto',nil,origin)then return false end
  if session and session.job==job then session.last=now end
  return true
 end
 function J.poll()
  if dirty and os.time()>=nextSave then
   nextSave=os.time()+10
   flush()
  end
 end
 J.flush=flush
 local function actualServer()
  local o=activeOwner or''
  for i,name in ipairs(servers)do
   local hostName=({['Saint-Rose']='saintrose'})[name] or name:lower()
   if o:match('^([^:]+)')==hostName..'.arizona-rp.com'then return i-1,true end
  end
  return cfg.server,false
 end
 local function priceSource(id,reload)
  if not reload and source.id==id then return source end
  source={id=id,index={buy={},sell={}}}
  local tag=priceArchive.slug(id)
  if not tag then return source end
  for _,side in ipairs({'buy','sell'})do
   local f=io.open(root..'/archive_'..tag..'_'..side..'.json','rb')
   if f then
    local raw=f:read(12*1024*1024+1);f:close()
    local data=priceArchive:parse(raw)
    for name,e in pairs(data or{})do
     local item=aliases[priceFold(name)]
     if item then
      local cur=source.index[side][item.name]
      if not cur or e.date>cur.date then source.index[side][item.name]=e end
     end
    end
   end
  end
  return source
 end
 function J.quote(index,name,side,today,oldest)
  local p=index[side][name]
  if p and p.date>=oldest and p.date<=today and p.price>0 then return p.price,p.date end
 end
 local function capture(from,to,first,only)
  local out={mine={auto=0,manual=0,autoRows=0,last=nil},farm={auto=0,manual=0,autoRows=0,last=nil}}
  for i,e in ipairs(rows or {})do
   if i>first and e.ts>=from and e.ts<=to and (not only or only==e.job)then
    local r=out[e.job]
    if r then
     if e.kind=='auto'then
      r.auto=r.auto+e.qty;r.autoRows=r.autoRows+1;r.last=math.max(r.last or 0,e.ts)
     elseif e.kind=='manual'then r.manual=r.manual+e.qty end
    end
   end
  end
  return out
 end
 function J.gatheredSince(from,to)
  if not ensureOwner()then return {}end
  return capture(tonumber(from)or 0,tonumber(to)or os.time(),0)
 end
 local function stats(job,cut,from)
  local items,total,realized={},0,0
  for index,e in ipairs(rows or{})do
   if index>from and e.job==job and e.ts>=cut then
    local v=items[e.item]or{qty=0,sold=0,cash=0}
    items[e.item]=v
    if e.kind=='sale'then v.sold=v.sold+e.qty;v.cash=v.cash+e.cash;realized=realized+e.cash
    else v.qty=v.qty+e.qty;total=total+e.qty end
   end
  end
  return items,total,realized
 end
 local function formatShort(ts)
  return os.date('%H:%M',ts)
 end
 local function setBuf(buf)
  ffi.fill(buf,ffi.sizeof(buf))
 end
 local function pageControl(job)
  if controls[job]then return controls[job]end
  local list={}
  for _,item in ipairs(terms)do if item[job]then list[#list+1]=item end end
  local c={list=list,which=1,qty=imgui.new.char[12](),value=imgui.new.char[20](),goal=imgui.new.char[12](),tab='summary',period='today'}
  controls[job]=c
  return c
 end
 function J.copy(text,tint)
  if tint then imgui.PushStyleColor(imgui.Col.Text,tint)end
  imgui.TextWrapped(text)
  if tint then imgui.PopStyleColor()end
 end
 function J.ink()
  return cfg.themeMode=='light' and C(.15,.23,.33,1)or C(.81,.89,.98,1)
 end
 function J.heading(text,tint)
  imgui.Spacing()
  if headingFont then imgui.PushFont(headingFont)end
  J.copy(text,cfg.themeMode=='light'and C(.07,.30,.48,1)or tint)
  if headingFont then imgui.PopFont()end
 end
 function J.startPanel(id,w,h)
  imgui.PushStyleVarVec2(imgui.StyleVar.WindowPadding,V(15,11))
  local p=uiSkins.active()
  local base=uiSkins.mix(p.base,{.065,.105,.165,1},.31)
  local edge=uiSkins.mix(base,p.a,.33)
  imgui.PushStyleColor(imgui.Col.ChildBg,C(base[1],base[2],base[3],1))
  imgui.PushStyleColor(imgui.Col.Border,C(edge[1],edge[2],edge[3],1))
  imgui.PushStyleColor(imgui.Col.Text,val)
  imgui.BeginChild('##jobPanel'..id,V(w,h),true,imgui.WindowFlags.NoScrollbar)
 end
 function J.finishPanel()
  imgui.EndChild();imgui.PopStyleColor(3);imgui.PopStyleVar()
 end
 function J.action(label,active,w)
  if active then
   imgui.PushStyleColor(imgui.Col.Button,C(.11,.36,.54,1))
   imgui.PushStyleColor(imgui.Col.Text,val)
  end
  local click=imgui.Button(label,V(w or 0,36))
  if active then imgui.PopStyleColor(2)end
  return click
 end
 function J.note(text)J.copy(text,J.ink())end
 function J.example(job)return job=='mine'and '10 камней' or '10 единиц льна'end
 function J.tabs(c)
  local options={{'Что я собрал','summary','Количество, цены и полученные деньги.'},
   {'Мои записи','history','Что и во сколько попало в журнал.'},
   {'Как начать','guide','Куда ехать и как включить подсчёт.'}}
  local room=math.floor(imgui.GetContentRegionAvail().x)-2
  local line=room>=645
  if line then
   local w=math.floor((room-24)/3)
   for i,o in ipairs(options)do
    if i>1 then imgui.SameLine()end
    J.startPanel(o[2],w,124)
    if J.action(o[1],c.tab==o[2],-1)then c.tab=o[2]end
    J.copy(o[3],C(.83,.91,1,1))
    J.finishPanel()
   end
  else
   for _,o in ipairs(options)do
    if J.action(o[1],c.tab==o[2],-1)then c.tab=o[2]end
    J.note(o[3])
   end
  end
 end
 function J.filter(c,hasShift)
  if not hasShift then
   c.period='today';J.note('Показаны записи за сегодня.')
   return
  end
  if J.action('За сегодня##jobToday',c.period=='today')then c.period='today'end
  imgui.SameLine()
  if J.action('С включения##jobShift',c.period=='shift')then c.period='shift'end
  if c.period=='today'then J.note('Все записи этого персонажа за сегодня.')
  else J.note('Только записи после последнего включения счётчика.')end
 end
 function J.metric(id,title,value,explain,tint,w)
  J.startPanel(id,w,153)
  J.copy(title,tint)
  if headingFont then imgui.PushFont(headingFont)end
  J.copy(value,val)
  if headingFont then imgui.PopFont()end
  J.copy(explain,C(.83,.91,1,1))
  J.finishPanel()
 end
 function J.pageBody(job)
  local page=pages[job];local tint=colors[job]
  if not winterArt.enabled()then section(page.title,page.tag)end
  if not ensureOwner()then J.note('Сначала зайди на сервер под своим персонажем. Тогда откроются его записи.');return end
  local c=pageControl(job)
  local id,verified=actualServer()
  local actual=uiSkins.toolsHub and uiSkins.toolsHub.serverId and uiSkins.toolsHub.serverId()
  if actual~=nil then id,verified=actual,true end
  local currency=id==0 and 'vc'or'sa'
  local function saleAmount(v)
   if verified then return priceLabel(v,currency)end
   return priceLabel(v,'sa'):sub(3)..' (валюта не подтверждена)'
  end
  if c.refresh then if verified then priceSource(id,true)end;c.refresh=nil end
  J.tabs(c)
  local ex=J.example(job)
  if c.tab=='guide'then
   J.heading('1. Найди работу в игре',tint)
   local gps=job=='mine'and '«Шахта (Добыча ресурсов)»'or '«Ферма (Добыча ресурсов)»'
   J.note('Введи /gps и найди '..gps..'. Условия допуска и инструменты проверь в самой игре.')
   J.heading('2. Подтверждённый сбор записывается сам',tint)
   J.note('Если игра прямо назвала работу, материал и количество, запись появится автоматически. Замер нужен только для темпа и сообщений с однозначным материалом, где работа не названа.')
   J.heading('3. Проверь, что записалось',tint)
   J.note('Открой «Мои записи». Например, если ты собрал '..ex..', а строки нет, добавь это сам через «Добавить пропущенный сбор». Не добавляй то, что уже есть в списке.')
   J.heading('4. Закончил собирать?',tint)
   J.note('Останови замер, если запускал его. Сообщения с точной отметкой работы по-прежнему добавляются автоматически. Продажи без надёжного подтверждения можно записать вручную, но это необязательно.')
   return
  end
  local running=activeJob==job and session~=nil
  local now=os.time()
  if c.tab=='summary'then
   J.heading('Сбор автоматически · источник: чат игры',tint)
   if running then
    if J.action('Закончить замер темпа',true)then activeJob=nil;flush();running=false end
   elseif J.action('Начать замер темпа',false)then
    activeJob=job;session={job=job,index=#rows,start=now};recent={};c.period='shift';running=true
   end
   if running then
    J.note('Замер с '..formatShort(session.start)..'. Неоднозначные ресурсы без отметки работы не записываются.')
   else
    J.note('Замер не запущен. Добыча с точной отметкой работы уже записывается сама, даже при закрытом окне.')
    if activeJob and activeJob~=job then J.note('Сейчас идёт замер другой работы. Новый замер закончится при переключении или остановке.')end
   end
  end
  imgui.Spacing()
  J.filter(c,session and session.job==job)
  local d=os.date('*t',now);d.hour=0;d.min=0;d.sec=0;d.isdst=nil
  local cut,from=os.time(d),0
  if c.period=='shift'and session and session.job==job then cut=session.start;from=session.index end
  local counts,total,realized=stats(job,cut,from)
  local observed=capture(cut,now,from,job)[job]
  J.note('Из чата: '..observed.auto..' шт. / '..observed.autoRows..' сообщений   ·   Вручную: '..observed.manual..' шт.')
  J.note(observed.last and ('Последняя запись из чата: '..os.date('%d.%m %H:%M:%S',observed.last)) or 'В этом периоде ещё нет надёжно распознанного сбора.')
  if c.tab=='history'then
   J.heading('Что записал помощник',tint)
   J.note('В каждой строке: время, материал, количество и откуда взялась запись.')
   local count=0
   for i=#rows,from+1,-1 do
    local e=rows[i]
    if e.job==job and e.ts>=cut then
     local desc=e.kind=='sale'and ('Продано за '..saleAmount(e.cash)..' · записано вручную')or(e.kind=='auto'and (e.origin=='tagged'and 'Чат игры: работа указана' or e.origin=='session'and 'Чат игры: во время замера' or 'Подтверждено чатом игры')or'Добавлено тобой')
     J.copy(formatShort(e.ts)..'   |   '..e.item..': '..e.qty..' шт.   |   '..desc)
     count=count+1;if count>=22 then break end
    end
   end
   if count==0 then J.note('Пока пусто. Здесь появятся подтверждённые находки и продажи, записанные тобой.')end
   if #rows>from and rows[#rows].job==job and rows[#rows].ts>=cut then
    if c.confirmUndo then
     J.note('Удалится только последняя строка из журнала. В самой игре ничего не изменится.')
     if imgui.Button('Удалить эту запись')then
      local token=c.confirmUndo;c.confirmUndo=nil
      if rows[#rows]==token then table.remove(rows);dirty=true;flush()end
     end
     imgui.SameLine()
     if imgui.Button('Оставить запись')then c.confirmUndo=nil end
    elseif imgui.Button('Удалить последнюю запись')then c.confirmUndo=rows[#rows]end
   end
   return
  end
  local width=math.floor(imgui.GetContentRegionAvail().x)-2
  local wide=width>=645
  local w=wide and math.floor((width-24)/3)or width
  local elapsed=running and math.max(0,now-session.start)or 0
  local _,shiftTotal=nil,0
  if running then _,shiftTotal=stats(job,session.start,session.index)end
  J.metric('total',job=='mine'and'Добыто' or 'Собрано',total..' шт.','Все записанные находки, включая уже проданные.',tint,w)
  if wide then imgui.SameLine()end
  J.metric('cash','Продажи в журнале',saleAmount(realized),'Пока только суммы продаж, которые ты сам записал.',tint,w)
  if wide then imgui.SameLine()end
  J.metric('pace','Скорость сбора',elapsed>=60 and (math.floor(shiftTotal*3600/elapsed+.5)..' шт./ч')or 'Пока нет','Оценка по включённому счётчику, после первой минуты.',blue,w)
  imgui.Spacing()
  if imgui.CollapsingHeader('Поставить цель по сбору')then
   J.note('Впиши, сколько штук хочешь собрать. Полоса покажет, сколько уже записано из этой цели.')
   imgui.PushItemWidth(155)
   imgui.InputTextWithHint('##jobGoal','Например, 100',c.goal,ffi.sizeof(c.goal))
   imgui.PopItemWidth()
   local target=whole(ffi.string(c.goal))
   if target and target<=100000 then imgui.ProgressBar(math.min(total/target,1),V(-1,23),total..' / '..target..' шт.')end
  end
  J.heading('Сколько можно выручить за непроданное',tint)
  J.note('Это примерная цена за остаток из выбранных записей, а не деньги на руках. Скупка: за сколько у игроков обычно покупают. Лавка: за сколько игроки обычно продают.')
  local book=verified and priceSource(id)or{index={buy={},sell={}}}
  local today=os.date('%Y-%m-%d',now)
  local oldest=os.date('%Y-%m-%d',now-21*86400)
  if verified then
   J.note('Сохранённые цены: '..tostring(servers[id+1]or 'сервер не выбран')..'. Цены старше 21 дня не учитываются.')
   if imgui.SmallButton('Перечитать цены с диска')then c.refresh=true end
   imgui.SameLine()
  else J.note('Сервер не распознан. Цены с другого сервера не подставляются.') end
  if imgui.SmallButton('Открыть «Средние цены»')then tab=8 end
  local got=false
  local sums={buy=0,sell=0}
  local missing={buy=0,sell=0}
  for _,item in ipairs(c.list)do
   local row=counts[item.name]
   if row then
    got=true
    local remaining=math.max(0,row.qty-row.sold)
    J.copy(item.name..': осталось '..remaining..' шт. (собрано '..row.qty..', продано '..row.sold..').')
    local lines={}
    for _,side in ipairs({'buy','sell'})do
     local quote,asof=J.quote(book.index,item.name,side,today,oldest)
     if remaining>0 then
      if quote then
       sums[side]=sums[side]+remaining*quote
       lines[#lines+1]=(side=='buy'and 'Скупка: 'or'Лавка: ')..priceLabel(quote,currency)..' за шт. ('..asof..')'
      else
       missing[side]=missing[side]+remaining
       lines[#lines+1]=side=='buy'and 'Скупка: нет цены' or 'Лавка: нет цены'
      end
     end
    end
    if #lines>0 then J.note(table.concat(lines,'   |   '))end
   end
  end
  if got then
   imgui.Separator()
   for _,side in ipairs({'buy','sell'})do
    local estimate=sums[side]>0 and priceLabel(sums[side],currency)or'нет оценки'
    J.copy((side=='buy'and 'Итого по скупке: 'or'Итого по лавке: ')..estimate..(missing[side]>0 and (' (без цены: '..missing[side]..' шт.)')or''))
   end
  else J.note('Список пока пуст. Здесь появится подтверждённый игрой сбор.')end
  if not imgui.CollapsingHeader('Ручная запись (необязательно)')then return end
  J.heading('Добавить сбор или продажу самому',tint)
  J.note('Если собрал '..ex..', но в «Моих записях» их нет, выбери материал и укажи 10. Нажми «Добавить пропущенный сбор».')
  J.note('Если уже продал эти 10 штук, введи количество и всю полученную сумму, а не цену за штуку. Нажми «Записать полученные деньги». Помощник только запишет факт.')
  J.copy('Материал')
  local chosen=c.list[c.which]
  imgui.PushItemWidth(math.min(270,math.max(120,width-12)))
  if imgui.BeginCombo('##jobMaterial',chosen.name)then
   for i,item in ipairs(c.list)do
    if imgui.Selectable(item.name,c.which==i)then c.which=i end
   end
   imgui.EndCombo()
  end
  imgui.PopItemWidth()
  chosen=c.list[c.which]
  local sideBySide=width>=495
  imgui.BeginGroup()
  J.copy('Количество, шт.')
  imgui.PushItemWidth(174);imgui.InputTextWithHint('##jobQty','Например, 10',c.qty,ffi.sizeof(c.qty));imgui.PopItemWidth()
  imgui.EndGroup()
  if sideBySide then imgui.SameLine()end
  imgui.BeginGroup()
  J.copy('Вся сумма продажи')
  imgui.PushItemWidth(207);imgui.InputTextWithHint('##jobCash','Например, 50 000',c.value,ffi.sizeof(c.value));imgui.PopItemWidth()
  imgui.EndGroup()
  if J.action('Добавить пропущенный сбор##jobManual',false,sideBySide and 0 or -1)then
   local q=whole(ffi.string(c.qty))
   if q and append(job,chosen.name,q,'manual')then setBuf(c.qty);c.note='Сбор добавлен в «Мои записи».';flush()
   else c.note='В поле количества впиши целое число от 1 до 100 000.'end
  end
  if width>=655 then imgui.SameLine()end
  if J.action('Записать полученные деньги##jobManual',true,width>=655 and 0 or -1)then
   local q,cash=whole(ffi.string(c.qty)),whole((ffi.string(c.value):gsub('%s+','')))
   local all=stats(job,0,0)
   local saved=all[chosen.name]or{qty=0,sold=0}
   if not q or not cash then c.note='Для продажи нужны два поля: количество и общая сумма.'
   elseif q>saved.qty-saved.sold then c.note='Столько нет в записях: сначала добавь пропущенный сбор.'
   elseif append(job,chosen.name,q,'sale',cash)then setBuf(c.qty);setBuf(c.value);c.note='Продажа записана. Появится в «Моих записях».';flush()
   else c.note='Не удалось сохранить продажу.'end
  end
  if c.note then J.note(c.note)end
  if dirty and nextSave-now>3 then J.copy('Записи ещё не сохранились на диск.',warn)end
 end
 function J.draw(job)
  local font=uiSkins.winterReadingFont
  if font then imgui.PushFont(font)end
  J.pageBody(job)
  if font then imgui.PopFont()end
 end
end

uiSkins.myStuff={}
do
 local S=uiSkins.myStuff
 local V,C=imgui.ImVec2,imgui.ImVec4
 local owner,db,arm,review,selected
 local revision=0
 S.view={mode='home',panel='places',scale=100}
 local mode,note,filterNow='home','',true
 local house,car,search,paste
 local limit=2097152
 local function trim(x)return (x:gsub('^%s+',''):gsub('%s+$',''))end
 local function decoded(x)
  if type(x)~='string'then return ''end
  local val=jsonTextUtf8(x)
  return val and val:gsub('{%x%x%x%x%x%x%x%x}',''):gsub('{%x%x%x%x%x%x}','')or''
 end
 local function quantity(x)
  local n=tonumber(x)
  return n and n>=1 and n<=10000000 and n==math.floor(n)and n or nil
 end
 function S.key(group,title,variant)
  title=trim(tostring(title or ''))
  if group=='home'then
   local n=title:match('^#?(%d+)$')
   n=n and tonumber(n)
   if not n or n<1 or n>999999 then return end
   return 'home:'..n..(variant=='stock'and ':stock'or''),'Дом №'..n..(variant=='stock'and ' · склад'or''),tostring(n)
  end
  if group~='car'or #title<2 or #title>100 or title:find('[%c{}]')then return end
  return 'car:'..priceFold(title),'Багажник: '..title,title
 end
 function S.titleKind(title)
  local t=trim(priceFold(decoded(title)))
  if t=='шкаф'or t=='домашний шкаф'or t=='инвентарь дома'or t=='шкаф дома'then return 'home'end
  local n=t:match('^шкаф дома%s*№%s*(%d+)$')or t:match('^шкаф дома%s*(%d+)$')or t:match('^инвентарь дома%s*#%s*(%d+)$')
  if n then return 'home',tonumber(n)end
  if t=='багажник'or t=='багажник автомобиля'or t=='багажник транспорта'or t:find('багажник: ',1,true)==1 then return 'car'end
 end
 function S.parse(raw)
  local str=decoded(raw)
  if #str>24000 then return {} end
  local result,seen={},{}
  for line in str:gmatch('[^\r\n]+')do
   if #result>=100 then break end
   line=trim(line):gsub('^%d+[%.%)]%s+','')
   local name,n=line:match('^(.-)%s*\t%s*(%d+)%s*$')
   if not name then name,n=line:match('^(.-)%s*×%s*(%d+)%s*$')end
   if not name then name,n=line:match('^(.-)%s+[xX]%s*(%d+)%s*$')end
   if not name then name,n=line:match('^(.-)%s+х%s*(%d+)%s*$')end
   if not name then name,n=line:match('^(.-)%s*%(%s*(%d+)%s*шт%.?%s*%)%s*$')end
   if not name then name,n=line:match('^(.-)%s+(%d+)%s+шт%.?%s*$')end
   if name then
    name=trim(uiSkins.resolveItems(name))
    local key=priceFold(name)
    n=quantity(n)
    if n and #name>=2 and #name<=210 and not name:match('^%d+$')and not name:find('[%c]')and
     not key:find('пароль',1,true)and not key:find('секрет',1,true) and not key:find('код доступа',1,true)then
     if seen[key]then seen[key].qty=seen[key].qty+n
     else local row={name=name,qty=n};seen[key]=row;result[#result+1]=row end
    end
   end
  end
  return result
 end
 function S.quality(q)
  return type(q)=='number'and q>=0 and q<=100 and q%1==0 and q or nil
 end
 function S.label(v)
  return type(v)=='string'and #v<=80 and not v:find('[%c]')and trim(v)or nil
 end
 function S.money(m)
  if type(m)=='table'and type(m.amount)=='number'and m.amount>=0 and m.amount<=1000000000000 and m.amount%1==0 and
   (m.currency=='$'or m.currency=='VC$')then return {amount=m.amount,currency=m.currency}end
 end
 function S.slots(n)
  return type(n)=='number'and n>=0 and n<=320 and n%1==0 and n or nil
 end
 function S.write()
  db.scale=S.view.scale
  return writeJsonFile(root..'/my_stuff_'..sha256(owner):sub(1,24)..'.json',{version=1,places=db.places,history=db.history,auto=db.auto,grid=db.grid,scale=db.scale},limit)
 end
 local function bind()
  local id=payday.current and payday.current.owner
  if id==owner then return owner end
  owner=id;db={places={},history={},auto=true,grid=true,scale=100};arm=nil;review=nil;selected=nil;filterNow=true;note='';S.view.mode='home';S.view.panel='places';S.view.scale=100;S.labelKey=nil
  if not owner then return end
  local p=readJsonFile(root..'/my_stuff_'..sha256(owner):sub(1,24)..'.json',limit)
  if type(p)=='table'and type(p.places)=='table'and p.version==1 then
   db.auto=p.auto~=false;db.grid=p.grid~=false
   S.view.scale=math.max(85,math.min(140,tonumber(p.scale)or 100));db.scale=S.view.scale
   for _,h in ipairs(type(p.history)=='table'and p.history or {})do
    if #db.history>=250 then break end
    if type(h)=='table'and type(h.ts)=='number'and h.ts>=1577836800 and h.ts<4102444800 and
      type(h.place)=='string'and #h.place<=220 and not h.place:find('[%c]')and type(h.name)=='string'and #h.name<=210 and not h.name:find('[%c]')and
      type(h.delta)=='number'and math.abs(h.delta)<=10000000 and h.delta~=0 and h.delta%1==0 then
     db.history[#db.history+1]={ts=h.ts,place=h.place,name=h.name,delta=h.delta}
    end
   end
   for _,place in ipairs(p.places)do
    if #db.places>=100 then break end
    if type(place)=='table'and type(place.tag)=='string'and type(place.rows)=='table'and type(place.ts)=='number'and place.ts>=1577836800 and place.ts<=4102444800 then
     local key,title,tag=S.key(place.group,place.tag,place.variant)
     if key then
      local items={}
      for _,row in ipairs(place.rows)do
       if #items>=100 then break end
       if type(row)=='table'and type(row.name)=='string'and #row.name>=2 and #row.name<=210 and not row.name:find('[%c]')and quantity(row.qty)then
        items[#items+1]={name=row.name,qty=row.qty,slots=quantity(row.slots),uncertain=row.uncertain==true,id=quantity(row.id),quality=S.quality(row.quality)}
       end
      end
      db.places[#db.places+1]={key=key,title=title,group=place.group,tag=tag,rows=items,ts=place.ts,variant=place.variant=='stock'and'stock'or nil,source=(place.source=='dialog'or place.source=='cef')and place.source or'manual',automatic=place.automatic==true,scanSlots=quantity(place.scanSlots),stats=type(place.stats)=='table'and place.stats or nil,label=S.label(place.label),money=S.money(place.money),used=S.slots(place.used)}
     end
    end
   end
  end
  return owner
 end
 function S.arm(group,tag)
  if not bind()then return false end
  local key,title,display=S.key(group,tag)
  if not key and not(group=='car'and trim(tag or'')=='')then
   note=group=='home'and 'Сначала впиши номер своего дома, например 100.'or 'Сначала впиши название и номер машины, чтобы не перепутать багажники.'
   return false
  end
  arm={owner=owner,key=key,title=title,group=group,tag=display or '',expires=os.time()+95}
  review=nil
  note=title and('Жду открытое хранилище для «'..title..'».')or'Жду багажник. Название подставлю, только если игра покажет модель и госномер.'
  return true
 end
 function S.observe(style,title,raw)
  if not arm or not bind()or not arm or arm.owner~=owner then return false end
  if os.time()>arm.expires then arm=nil;note='Сканирование истекло. Нажми кнопку и открой хранилище ещё раз.';return false end
  local kind,number=S.titleKind(title)
  if kind~=arm.group then return false end
  if number and tonumber(arm.tag)~=number then
   note='В окне игры другой номер дома. Снимок не сохранён.'
   return false
  end
  if style~=2 and style~=4 and style~=5 then return false end
  local result=S.parse(raw)
  if #result==0 then
   note='Окно появилось, но в нём не прочитались предметы с количеством. Старый снимок не изменён.'
   return false
  end
  review={key=arm.key,title=arm.title,group=arm.group,tag=arm.tag,rows=result,source='dialog'}
  arm=nil
  return true
 end

 local catalogue
 local function lookup(id)
  if not catalogue then catalogue=readJsonFile(root..'/my-stuff-catalog-v1.json',1048576)or{} end
  return catalogue[tostring(id)]
 end
 local function int(v,lo,hi)
  v=(type(v)=='number'or type(v)=='string')and tonumber(v)
  return v and v>=lo and v<=hi and v==math.floor(v)and v or nil
 end

 -- Use the seated vehicle, never the last vehicle menu or the closest parked car.
 local trunkSession,trunkCache,keyUp,partTrunk
 local function call(fn,...)
  if type(fn)~='function'then return end
  local ok,a,b=pcall(fn,...)
  if ok then return a,b end
 end
 local function seated()
  if not PLAYER_PED or not call(isCharInAnyCar,PLAYER_PED)then return end
  local handle=call(storeCarCharIsInNoSave,PLAYER_PED)
  if not handle or handle==0 then return end
  local ok,id=call(sampGetVehicleIdByCarHandle,handle)
  local model=call(getCarModel,handle)
  if type(model)~='number'then return end
  local label=call(getNameOfVehicleModel,model)
  local translated=type(label)=='string'and call(getGxtText,label)
  if type(translated)=='string'and translated~=''and translated~='NULL'and translated~='GXT ERROR'then label=translated end
  if type(label)~='string'or label==''or label=='NULL'then label='Модель '..model end
  return {handle=handle,id=ok==true and tonumber(id)or nil,model=model,label=trim(decoded(label))}
 end
 local function same(a,b)
  return a and b and a.handle==b.handle and a.id==b.id and a.model==b.model
 end
 local function trunkDialog()
  return call(sampIsDialogActive)and S.titleKind(call(sampGetDialogCaption))=='car'
 end
 local function cursor()
  return call(sampIsCursorActive)==true or ((tonumber(call(sampGetCursorMode))or 0)>0)
 end
 local function busy()
  return call(isPauseMenuActive)or call(sampIsChatInputActive)or call(sampIsDialogActive)
 end
 local function tap(key)
  if keyUp or type(setVirtualKeyDown)~='function'then return false end
  if not pcall(setVirtualKeyDown,key,true)then return false end
  keyUp=key
  return true
 end
 local function carReview(v,rows,source)
  review={group='car',rows=rows,source=source,candidateModel=v and v.label}
  arm=nil
  note='Список считан. Впиши или проверь подпись багажника и сохрани.'
 end
 function S.scanTrunk()
  if not bind()then return false end
  local v=seated()
  if not v then note='Сядь в свою машину и нажми «Сканировать багажник».';return false end
  if trunkSession or keyUp then return false end
  review=nil;arm=nil
  if trunkDialog()then
   local rows=S.parse(call(sampGetDialogText))
   if #rows>0 then carReview(v,rows,'dialog');return true end
   note='Игра открыла окно, но список вещей в нём не распознан. Старый снимок не изменён.'
   return false
  end
  if cursor()and trunkCache and trunkCache.owner==owner and same(v,trunkCache.vehicle)and os.time()-trunkCache.at<=30 then
   carReview(v,trunkCache.rows,'cef')
   return true
  end
  if busy()or cursor()then
   note='Закрой открытое окно игры и нажми «Сканировать» ещё раз.'
   return false
  end
  trunkCache=nil;partTrunk=nil
  trunkSession={owner=owner,vehicle=v,phase='start',expires=os.time()+8}
  note='Открываю штатное окно багажника. Жду список от игры.'
  opened[0]=false
  return true
 end
 function S.trunkTick()
  if keyUp then pcall(setVirtualKeyDown,keyUp,false);keyUp=nil end
  if not trunkSession and not trunkCache then return end
  local v=seated()
  if trunkCache and (not same(trunkCache.vehicle,v)or os.time()-trunkCache.at>30 or call(isKeyJustPressed,27))then trunkCache=nil end
  local t=trunkSession
  if not t then return end
  if not bind()or t.owner~=owner or not same(t.vehicle,v)or os.time()>t.expires then
   trunkSession=nil;opened[0]=true
   note='Багажник не подтвердился или машина сменилась. Старый снимок не изменён.'
   return
  end
  if t.phase=='start'then
   -- Let ImGui release focus before sending one normal keypress to the game.
   t.phase='open'
  elseif t.phase=='open'then
   if busy()or cursor()or not tap(0xA4)then
    trunkSession=nil;opened[0]=true;note='Не удалось нажать левый Alt в игре. Открой багажник вручную.'
   else t.phase='await'end
  elseif t.phase=='close'then
   if not call(isPauseMenuActive)and not call(sampIsChatInputActive)and (trunkDialog()or(not call(sampIsDialogActive)and cursor()))then
    tap(27);t.phase='return'
   else
    trunkSession=nil;opened[0]=true
    note='Список считан. Если окно багажника осталось открыто, закрой его вручную.'
   end
  elseif t.phase=='return'then
   trunkSession=nil;opened[0]=true;trunkCache=nil
  end
 end
 local function trunkFinish(rows,source,v)
  local t=trunkSession
  if t and t.phase=='await'and t.owner==owner and same(t.vehicle,v)then
   carReview(v,rows,source)
   t.phase='close'
   return true
  end
  return false
 end
 local function trunkSlots(part,items)
  if #items>320 or(next(items)and #items==0)then part.invalid=true end
  if part.invalid then return end
  for _,item in ipairs(items)do
   local slot=type(item)=='table'and int(item.slot,0,319)
   local id=type(item)=='table'and int(item.item,0,2000000)
   if not slot or not id then part.invalid=true;break end
   part.slots[slot]={id=id,n=int(item.amount,1,10000000)}
  end
 end
 local function trunkRows(part)
  local rows,byid={},{}
  for _,it in pairs(part.slots)do
   if it.id>0 then
    local meta=lookup(it.id)
    local name=uiSkins.itemName(it.id)or(type(meta)=='table'and meta[1])or('Неизвестный предмет (ID '..it.id..')')
    local stack=type(meta)=='table'and int(meta[2],1,1000000)
    local known=stack==1 or(stack and stack>1 and it.n)
    local row=byid[it.id]
    if not row then row={name=name,qty=0,slots=0,id=it.id};byid[it.id]=row;rows[#rows+1]=row end
    if row.slots==0 then row.quality=it.quality elseif row.quality~=it.quality then row.quality=nil end
    row.qty=row.qty+(stack==1 and 1 or(known and it.n or 1));row.slots=row.slots+1
    if not known then row.uncertain=true end
   end
  end
  if #rows>100 then return end
  table.sort(rows,function(x,y)return priceFold(x.name)<priceFold(y.name)end)
  return rows
 end

 -- A background save is permitted only when the server identifies both the owner
 -- and a stable container on the same completed CEF batch. Missing evidence is not inferred.
 function S.autoIdentity(kind,d,v,nick)
  local function own(value)
   return type(value)=='string'and priceFold(trim(decoded(value)))==priceFold(nick)
  end
  local named=d.ownerName or d.owner
  if d.ownerName~=nil and d.owner~=nil and (not own(d.ownerName)or not own(d.owner))then return nil,'foreign' end
  if named~=nil and not own(named)then return nil,'foreign' end
  if not nick or nick==''or not own(named)or d.isOwner==false then return nil,'unknown' end
  if kind==5 or kind==49 then
   local id=int(d.houseId or d.houseNumber,1,999999)
   if d.houseId~=nil and d.houseNumber~=nil and int(d.houseNumber,1,999999)~=id then return nil,'unknown'end
   if not id then return nil,'unknown'end
   local variant=kind==49 and 'stock'or nil
   local key,title,tag=S.key('home',tostring(id),variant)
   return {key=key,title=title,tag=tag,group='home',variant=variant}
  end
  if kind~=8 or not v or not v.id or int(d.vehicleId,0,65535)~=v.id then return nil,'unknown'end
  local plate=type(d.plate)=='string'and trim(decoded(d.plate))or ''
  if #plate<3 or #plate>20 or not plate:match('^[A-Za-z0-9][A-Za-z0-9 -]+$')or not plate:find('%d')or not plate:find('%a')then return nil,'unknown'end
  if type(v.label)~='string'or #v.label<2 then return nil,'unknown'end
  local key,title,tag=S.key('car',v.label..' · '..plate:upper())
  if not key then return nil,'unknown'end
  return {key=key,title=title,tag=tag,group='car',vehicle=v}
 end
 function S.readOwn(kind,action,d,now)
  if kind~=5 and kind~=49 and kind~=8 then
   if kind==25 then S.autoPart=nil end
   return false
  end
  if action~=0 and action~=1 then S.autoPart=nil;return false end
  if not owner then S.autoPart=nil;return false end
  local v=kind==8 and seated()or nil
  local nick=owner:match('|([^|]+)$')
  local identity,why=S.autoIdentity(kind,d,v,nick)
  if not identity then
   S.autoPart=nil
   return false,why=='foreign'
  end
  if db.auto==false then S.autoPart=nil;return false end
   if arm and arm.key and arm.key~=identity.key and not(arm.group=='home'and tonumber(arm.tag)==tonumber(identity.tag))then S.autoPart=nil;return false end
  local slots=int(d.slotCount or d.totalSlots,0,320)
  if d.slotCount~=nil and d.totalSlots~=nil and int(d.totalSlots,0,320)~=slots then S.autoPart=nil;return false end
  local function compatible(p)
   return p and p.owner==owner and now-p.at<=4 and p.kind==kind and p.identity.key==identity.key and
    (kind~=8 or same(v,p.identity.vehicle))
  end
  if action==0 then
   if slots==nil or type(d.items)~='table' then S.autoPart=nil;return false end
   if not compatible(S.autoPart)then S.autoPart={owner=owner,kind=kind,identity=identity,slots={},expected=slots,at=now}end
   local part=S.autoPart
   if part.expected~=slots then S.autoPart=nil;return false end
   local arrayN=0
   for k,item in pairs(d.items)do
    if type(k)~='number'or k~=math.floor(k)or k<1 or k>#d.items then S.autoPart=nil;return false end
    arrayN=arrayN+1
    if arrayN>320 or type(item)~='table' then S.autoPart=nil;return false end
    local slot=int(item.slot,0,319)
    local id=int(item.item,0,2000000)
    if not slot or slot>=slots or not id or part.slots[slot]then S.autoPart=nil;return false end
    part.slots[slot]={id=id,n=int(item.amount,1,10000000),quality=S.quality(item.quality)}
   end
   if arrayN~=#d.items then S.autoPart=nil;return false end
   return false
  end
  local part=S.autoPart;S.autoPart=nil
  if not compatible(part)or slots~=part.expected then return false end
  for i=0,part.expected-1 do if not part.slots[i]then return false end end
  local rows=trunkRows(part)
  if not rows then return false end
  for _,r in ipairs(rows)do
   if r.uncertain or not quantity(r.qty)or r.name:find('Неизвестный предмет',1,true)then
    if not review then
     identity.rows=rows;identity.source='cef';review=identity;mode=identity.group
     note='Владелец и место подтверждены, но количество некоторых вещей неясно. Старый снимок на месте.'
    end
    return false
   end
  end
  local oldReview=review
  identity.rows=rows;identity.source='cef';identity.automatic=true;identity.scanSlots=part.expected
   local used=0;for _,st in pairs(part.slots)do if st.id>0 then used=used+1 end end;identity.used=used
   if kind==5 or kind==49 then identity.money=S.money({amount=d.storageMoney,currency=d.storageCurrency})end
  review=identity
  if S.confirm()then
   if oldReview then review=oldReview end
   if arm and arm.group==identity.group then arm=nil end
   local t=trunkSession
   if kind==8 and t and t.owner==owner and t.phase=='await'and same(t.vehicle,v)then t.phase='close'end
   return true
  end
  if oldReview then review=oldReview end
  return false
 end


 local function readTrunk(kind,action,d,now)
  if kind~=8 then
   if kind==5 or kind==49 or kind==25 then trunkCache=nil;partTrunk=nil end
   return false
  end
  local v=seated()
  if not v then trunkCache=nil;partTrunk=nil;return false end
  if d.vehicleId~=nil and (not v.id or tonumber(d.vehicleId)~=v.id)then trunkCache=nil;partTrunk=nil;return false end
  if action==0 and type(d.items)=='table'then
   trunkCache=nil
   if not partTrunk or not same(partTrunk.vehicle,v)or partTrunk.owner~=owner or now-partTrunk.at>4 then
    partTrunk={vehicle=v,owner=owner,slots={},at=now}
   end
   partTrunk.at=now;trunkSlots(partTrunk,d.items)
  elseif action==1 and partTrunk then
   local p=partTrunk;partTrunk=nil
   if p.owner~=owner or not same(p.vehicle,v)or p.invalid or now-p.at>5 then return false end
   local rows=trunkRows(p)
   if not rows then return false end
   trunkCache={vehicle=v,owner=owner,rows=rows,at=now}
   return trunkFinish(rows,'cef',v)
  elseif action==2 then
   -- Do not reuse a snapshot if the live contents changed.
   trunkCache=nil
  end
  return false
 end
 function S.trunkDialogArrived(style,title,text)
  if not trunkSession or not bind()or S.titleKind(title)~='car'or (style~=2 and style~=4 and style~=5)then return false end
  local rows=S.parse(text)
  if #rows>0 then return trunkFinish(rows,'dialog',seated())end
  return false
 end

 -- Read only the inventory UI event already received by the game.
 function S.observeCef(code)
  if not bind()then return false end
  local now=os.time()
  if arm and now>arm.expires then arm=nil;note='Ожидание окна истекло. Старый снимок на месте.';return false end
  if type(code)~='string'or #code>65500 or not code:find('playerInventory',1,true)then return false end
  local q=string.char(96)
  local payload=code:match("playerInventory['\"]%s*,%s*"..q.."(.+)"..q)
             or code:match("playerInventory['\"]%s*,%s*(%b[])%s*%)")
  if not payload or not payload:match('^%s*%[')then return false end
  local ok,data=pcall(decodeJson,payload)
  if not ok or type(data)~='table'then
   local has,lib=pcall(require,'dkjson')
   if not has then return false end
   ok,data=pcall(lib.decode,payload)
  end
  if not ok or type(data)~='table'or #data>128 then return false end
  local scanned=false
  for _,event in ipairs(data)do
   local d=type(event)=='table'and event.data
   if type(d)=='table'then
    local kind,action=int(d.type,0,150),int(event.action,0,5)
    local autoSaved,foreign=S.readOwn(kind,action,d,now)
    if autoSaved then scanned=true
    elseif foreign then partTrunk=nil;trunkCache=nil;if arm then arm.partial=nil end
    elseif readTrunk(kind,action,d,now)then scanned=true end
    if not autoSaved and not foreign and arm and arm.group=='home'and (kind==5 or kind==49)then
     if action==0 and type(d.items)=='table'then
      if not arm.partial or arm.partial.kind~=kind or now-arm.partial.at>4 then arm.partial={kind=kind,at=now,slots={},invalid=false}end
      local part=arm.partial;part.at=now
      if #d.items>320 or(next(d.items)and #d.items==0)then part.invalid=true end
      if not part.invalid then
       for _,item in ipairs(d.items)do
        local slot=type(item)=='table'and int(item.slot,0,319)
        local id=type(item)=='table'and int(item.item,0,2000000)
        if not slot or not id then part.invalid=true;break end
        part.slots[slot]={id=id,n=int(item.amount,1,10000000)}
       end
      end
     elseif action==1 and arm.partial and arm.partial.kind==kind then
      local part=arm.partial;arm.partial=nil
      if not part.invalid and now-part.at<=5 then
       local rows,byid={},{}
       for _,it in pairs(part.slots)do
        if it.id>0 then
         local meta=lookup(it.id)
         local itemName=uiSkins.itemName(it.id)or(type(meta)=='table'and meta[1])or('Неизвестный предмет (ID '..it.id..')')
         local stack=type(meta)=='table'and int(meta[2],1,1000000)
         local known=stack==1 or(stack and stack>1 and it.n)
         local qty=stack==1 and 1 or(known and it.n or 1)
         local row=byid[it.id]
         if not row then
          row={name=itemName,qty=0,slots=0,id=it.id};byid[it.id]=row;rows[#rows+1]=row
         end
         row.qty=row.qty+qty;row.slots=row.slots+1
         if not known then row.uncertain=true end
        end
       end
       if #rows>100 then note='Слишком много позиций. Старый снимок не изменён.';return false end
       table.sort(rows,function(x,y)return priceFold(x.name)<priceFold(y.name)end)
       local variant=kind==49 and 'stock'or nil
       local key,title,tag=S.key(arm.group,arm.tag,variant)
       review={key=key,title=title,tag=tag,group=arm.group,variant=variant,rows=rows,source='cef'}
       arm=nil
       return true
      else note='Игра прислала неполный список. Старый снимок не изменён.'end
     end
    end
   end
  end
  return scanned
 end

 function S.fromText(group,tag,raw)
  if not bind()then return false end
  local key,title,display=S.key(group,tag)
  if not key then note='Сначала заполни поле с домом или машиной.';return false end
  local result=S.parse(raw)
  if #result==0 then note='Не нашёл строк в формате «Название × 2». Старый снимок не изменён.';return false end
  review={key=key,title=title,group=group,tag=display,rows=result,source='manual'}
  arm=nil
  return true
 end
 local function current(id)
  if not db then return end
  for i,place in ipairs(db.places)do if place.key==id then return place,i end end
 end
 function S.changeStats(previous,place)
  local stat={scanned=#place.rows,added=0,changed=0,removed=0,uncertain=0,comparable=previous~=nil and place.source==previous.source}
  local function rows(p)local out={}
   for _,r in ipairs(p and p.rows or {})do
    local k=priceFold(r.name);local old=out[k]
    if old then old.uncertain=true else out[k]={qty=r.qty,id=r.id,uncertain=r.uncertain} end
   end
   return out
  end
  local a,b=rows(previous),rows(place)
  for k,v in pairs(b)do
   local old=a[k]
   if v.uncertain or (old and(old.uncertain or old.id and v.id and old.id~=v.id))then stat.uncertain=stat.uncertain+1
   elseif stat.comparable then if not old then stat.added=stat.added+1 elseif old.qty~=v.qty then stat.changed=stat.changed+1 end end
  end
  if stat.comparable then for k,v in pairs(a)do if not b[k]and not v.uncertain then stat.removed=stat.removed+1 end end end
  return stat
 end
 function S.diff(previous,place)
  local delta={}
  if not previous or not previous.automatic or not place.automatic or previous.source~='cef' or place.source~='cef' then return delta end
  local a,b={},{}
  for _,r in ipairs(previous.rows)do if r.uncertain or not r.id then return {} end;a[r.id]=r end
  for _,r in ipairs(place.rows)do if r.uncertain or not r.id then return {} end;b[r.id]=r end
  local function add(row,n)
   if n~=0 and math.abs(n)<=10000000 then delta[#delta+1]={name=row.name,delta=n,ts=place.ts,place=place.title}end
  end
  for id,r in pairs(b)do add(r,r.qty-(a[id]and a[id].qty or 0))end
  for id,r in pairs(a)do if not b[id]then add(r,-r.qty)end end
  table.sort(delta,function(x,y)return x.name<y.name end)
  return delta
 end
 function S.confirm()
  if not bind()or not review or not review.key then return false end
  local previous,idx=current(review.key)
  if not idx and #db.places>=100 then note='Достигнут лимит в 100 мест. Существующие снимки не изменены.';return false end
  local place={key=review.key,title=review.title,group=review.group,tag=review.tag,rows=review.rows,variant=review.variant,source=review.source,ts=os.time(),automatic=review.automatic==true,scanSlots=review.scanSlots,used=review.used,money=review.money,label=previous and previous.label or nil}
  place.stats=S.changeStats(previous,place)
  idx=idx or #db.places+1
  db.places[idx]=place
  local oldHistory=db.history
  local newHistory={};for _,h in ipairs(oldHistory)do newHistory[#newHistory+1]=h end
  for _,h in ipairs(S.diff(previous,place))do newHistory[#newHistory+1]=h end
  while #newHistory>250 do table.remove(newHistory,1)end
  db.history=newHistory
  if not S.write()then
   db.history=oldHistory
   db.places[idx]=previous
   note='Не удалось сохранить. Предыдущий снимок не изменён.'
   return false
  end
  revision=revision+1
  if uiSkins.toolsHub then
   local good=pcall(uiSkins.toolsHub.snapshot,previous,place)
   if not good then log('Tools snapshot comparison error')end
  end
  note=(place.automatic and 'Сохранено автоматически: ' or 'Снимок сохранён: ')..place.title..' · '..#place.rows..' поз.'
  selected=place.key;mode=place.group;S.view.mode=place.group=='car'and 'car'or(place.variant=='stock'and 'stock'or'home');filterNow=false;review=nil
  return true
 end
 function S.snapshots()
  if not bind()then return end
  return db.places,revision
 end
 function S.find(term)
  term=trim(priceFold(term or''))
  local list={}
  if term==''or not db then return list end
  for _,place in ipairs(db.places)do
   local rows={}
   for _,row in ipairs(place.rows)do if priceFold(row.name):find(term,1,true)or (row.id and tostring(row.id)==term)then rows[#rows+1]=row end end
   if #rows>0 then list[#list+1]={place=place,rows=rows}end
  end
  table.sort(list,function(x,y)return x.place.ts>y.place.ts end)
  return list
 end
 local function put(buf,text)
  ffi.fill(buf,ffi.sizeof(buf))
  ffi.copy(buf,text,math.min(#text,ffi.sizeof(buf)-1))
 end
 local function choose(place)
  mode=place.group;S.view.mode=place.group=='car'and 'car'or(place.variant=='stock'and 'stock'or'home');selected=place.key;filterNow=false
  put(mode=='home'and house or car,place.tag)
 end
 local function title(text)
  imgui.Spacing()
  if headingFont then imgui.PushFont(headingFont)end
  imgui.TextWrapped(text)
  if headingFont then imgui.PopFont()end
 end
 local function short(place)
  return os.date('%d.%m, %H:%M',place.ts)
 end
 local function visible(list)
  for i,row in ipairs(list)do
   if i>100 then break end
   winterArt.info(row.name,row.uncertain and ((row.slots or 1)..' яч. · количество не подтверждено')or (row.qty..' шт.'),16)
  end
 end
 function S.qty(row)
  return row.uncertain and ((row.slots or 1)..' яч. · количество не подтверждено')or(row.qty..' шт.')
 end
 function S.renderItems(rows)
  local ratio=S.view.scale/100
  local cols=db.grid and math.max(1,math.min(6,math.floor(imgui.GetContentRegionAvail().x/(139*ratio))))or 1
  if db.grid then imgui.Columns(cols,'##wardrobeItems',false)end
  for i,row in ipairs(rows)do
   if i>100 then break end
   local texture=uiSkins.craftJournal and uiSkins.craftJournal.itemTexture(row.name)
   local side=(db.grid and 48 or 30)*ratio
   if texture then imgui.Image(texture,V(side,side));if not db.grid then imgui.SameLine()end end
   if row.quality then
    local tint=row.quality>=75 and C(1,.72,.27,1)or(row.quality>=25 and C(.44,.78,1,1)or C(.62,.91,.79,1))
    imgui.PushStyleColor(imgui.Col.Text,tint)
   end
   imgui.TextWrapped(row.name)
   if row.quality then imgui.PopStyleColor()end
   imgui.TextWrapped(S.qty(row)..(row.id and (' · ID '..row.id)or '')..(row.quality and (' · качество '..row.quality)or ''))
   if db.grid then imgui.NextColumn()else imgui.Separator()end
  end
  if db.grid then imgui.Columns(1)end
 end
 function S.category(p)
  return p.group=='car'and 'car'or(p.variant=='stock'and 'stock'or'home')
 end
 function S.summary()
  local by={home=0,stock=0,car=0}
  local n=0
  for _,place in ipairs(db.places)do by[S.category(place)]=by[S.category(place)]+1;n=n+#place.rows end
  return by,n
 end
 function S.controls()
  local by,n=S.summary()
  title('Мои вещи')
  imgui.TextWrapped('Сохранённые снимки для этого персонажа и сервера. Открывай своё хранилище в игре: автоскан сохраняет только подтверждённый полный список.')
  if imgui.Button((db.auto and 'Автоскан: ВКЛ' or 'Автоскан: ВЫКЛ')..'##wardrobeAuto')then
   local old=db.auto;db.auto=not old
   if not S.write()then db.auto=old;note='Не удалось сохранить настройку.'end
  end
  if imgui.GetContentRegionAvail().x>=480 then imgui.SameLine()end
  if imgui.Button('Плитки##wardrobeGrid')then local old=db.grid;db.grid=true;if not S.write()then db.grid=old end end
  imgui.SameLine()
  if imgui.Button('Список##wardrobeList')then local old=db.grid;db.grid=false;if not S.write()then db.grid=old end end
  imgui.SameLine()
  if imgui.SmallButton('−##wardrobeSize')then local old=S.view.scale;S.view.scale=math.max(85,S.view.scale-5);if not S.write()then S.view.scale=old end end
  imgui.SameLine();imgui.Text('Масштаб '..S.view.scale..'%');imgui.SameLine()
  if imgui.SmallButton('+##wardrobeSize')then local old=S.view.scale;S.view.scale=math.min(140,S.view.scale+5);if not S.write()then S.view.scale=old end end
  imgui.Spacing()
  for i,d in ipairs({{'home','Дома'},{'stock','Склады'},{'car','Багажники'},{'summary','Сводка'},{'history','История'}})do
   if i>1 and (imgui.GetContentRegionAvail().x>=540 or i~=4)then imgui.SameLine()end
   local active=(S.view.panel==d[1])or(S.view.panel=='places'and S.view.mode==d[1])
   local txt=d[2]..(by[d[1]] and (' · '..by[d[1]])or'')
   if active then imgui.PushStyleColor(imgui.Col.Button,C(.22,.33,.51,1))end
   if imgui.Button(txt..'##wardTab'..d[1])then
    if by[d[1]]~=nil then S.view.panel='places';S.view.mode=d[1];mode=d[1]=='car'and 'car'or'home';selected=nil
    else S.view.panel=d[1]end
    filterNow=false
   end
   if active then imgui.PopStyleColor()end
  end
  return by,n
 end
 function S.drawBody()
  if not bind()then imgui.TextWrapped('Зайди на сервер под персонажем. Списки привязаны к нему.');return end
  house=house or imgui.new.char[16]();car=car or imgui.new.char[112]();search=search or imgui.new.char[192]();paste=paste or imgui.new.char[12000]()
   local by,count=S.controls()
   imgui.PushItemWidth(-1)
   if imgui.InputTextWithHint('##stuffSearch','Поиск по всем местам: название или ID',search,ffi.sizeof(search))then filterNow=true end
   imgui.PopItemWidth()
   local q=trim(ffi.string(search))
   if filterNow and q~=''then
    local hits=S.find(q)
    imgui.TextWrapped('Найдено мест: '..#hits)
    for _,entry in ipairs(hits)do
     local found=entry.place
     if imgui.Button(found.title..'##found'..found.key,V(-1,34))then choose(found);S.view.panel='places' end
     imgui.TextWrapped('Последний снимок: '..short(found));S.renderItems(entry.rows)
    end
    if #hits==0 then imgui.TextWrapped('В сохранённых местах ничего не найдено.')end
    return
   end
   if S.view.panel=='summary'then
    title('Сводка по всем местам')
    imgui.TextWrapped('Дома: '..by.home..'   Склады: '..by.stock..'   Багажники: '..by.car..'   Позиций во всех снимках: '..count)
    for _,p in ipairs(db.places)do
     if imgui.Button(p.title..(p.label and p.label~=''and (' · '..p.label)or '')..' · '..#p.rows..' поз.##all'..p.key,V(-1,34))then choose(p);S.view.panel='places' end
    end
    return
   end
   if S.view.panel=='history'then
    title('Что положили и забрали')
    imgui.TextWrapped('Сравниваются два полных автоснимка одного места. Если игра не сказала, кто изменил вещи, это не приписывается никому.')
    if #db.history==0 then imgui.TextWrapped('История появится после следующего подтверждённого изменения.')end
    for i=#db.history,math.max(1,#db.history-79),-1 do
     local h=db.history[i]
     winterArt.info((h.delta>0 and '+'or '')..h.delta..' · '..h.name,h.place..' · '..short(h)..' · кто изменил: неизвестно',16)
    end
    return
   end
   imgui.Separator()
   local isHome=mode=='home'
   title(S.view.mode=='stock'and 'Склады домов'or(isHome and 'Шкафы домов'or 'Багажники машин'))
  local inCar=not isHome and seated()
  imgui.TextWrapped(isHome and 'Подпиши шкаф номером дома, потом открой его в игре.'
   or (inCar and ('Ты сейчас в: '..inCar.label..'. Нажми «Сканировать багажник».')or 'Сядь в свою машину, чтобы сканировать её багажник.'))
  imgui.PushItemWidth(-1)
  local buf=isHome and house or car
  imgui.InputTextWithHint('##stuffPlace',isHome and 'Номер дома: 100'or 'Подпись: модель и госномер',buf,ffi.sizeof(buf))
  imgui.PopItemWidth()
  local activePlace=current(selected)
  local update=activePlace and activePlace.group==mode and activePlace.tag==ffi.string(buf)
  if imgui.Button(isHome and (update and 'Обновить снимок' or 'Сканировать открытый шкаф')or 'Сканировать багажник',V(-1,42))then
   if isHome then
    if S.arm(mode,ffi.string(buf))then opened[0]=false;boot:chat('Открой свой шкаф, затем вернись в «Мои вещи».')end
   elseif S.scanTrunk()then
    selected=nil;put(car,inCar and (inCar.label..' ')or '')
   end
  end
  imgui.TextWrapped(isHome and 'Список появится после открытия шкафа. Без ответа игры старый снимок не изменится.'
    or 'Помощник читает содержимое и не перемещает вещи. Проверь подпись машины перед сохранением.')
  if arm then
   if os.time()>arm.expires then arm=nil;note='Сканирование истекло без подходящего окна. Старый снимок сохранён.'
   elseif imgui.Button('Отменить ожидание окна')then arm=nil;note='Сканирование отменено.'end
  end
  if review then
   title('Проверить перед сохранением')
   if not review.key then
    imgui.TextWrapped('Впиши госномер или свою метку рядом с моделью, чтобы различать одинаковые машины.'..(review.candidateModel and (' Модель: '..review.candidateModel..'.')or ''))
    if imgui.Button('Подписать этот снимок')then
     local key,title,tag=S.key(review.group,ffi.string(buf),review.variant)
     if key and (not review.candidateModel or priceFold(tag)~=priceFold(review.candidateModel))then review.key,review.title,review.tag=key,title,tag else note='Допиши госномер или свою метку после названия.'end
    end
   end
   imgui.TextWrapped((review.title or 'Новый багажник')..' | найдено позиций: '..#review.rows..'. Сверь список, прежде чем заменять старый снимок.')
   if #review.rows==0 then imgui.TextWrapped('Открытое хранилище сообщило, что список пуст.')end
   visible(review.rows)
   if review.key then if imgui.Button('Сохранить этот список',V(240,39))then S.confirm()end;imgui.SameLine()end
   if imgui.Button('Не сохранять',V(155,39))then review=nil;note='Предыдущий снимок не изменён.'end
  end
  if imgui.CollapsingHeader('Сохранить список вручную')then
   imgui.TextWrapped('Вставь по одному предмету на строку: Очки пилота × 1. Ничего не вводи, кроме названий и количества.')
   imgui.InputTextMultiline('##stuffPaste',paste,ffi.sizeof(paste),V(-1,112))
   if imgui.Button('Проверить список из поля')then S.fromText(mode,ffi.string(buf),ffi.string(paste))end
  end
  if note~=''then imgui.TextWrapped(note)end
  title('Сохранённые места')
  local matching={}
  for _,p in ipairs(db.places)do if S.category(p)==S.view.mode then matching[#matching+1]=p end end
  table.sort(matching,function(x,y)return x.ts>y.ts end)
  for _,p in ipairs(matching)do
   if imgui.Button(p.title..(p.label and p.label~='' and (' · '..p.label)or '')..' · '..short(p)..'##stuffPick'..p.key,V(-1,35))then choose(p)end
  end
  if #matching==0 then imgui.TextWrapped('Пока нет сохранённых мест этой категории.')end
  local place=current(selected)
  if place and S.category(place)==S.view.mode then
    title(place.title..(place.label and place.label~=''and (' · '..place.label)or ''))
    if place.scanSlots and place.scanSlots>0 and place.used~=nil and place.used<=place.scanSlots then
     imgui.ProgressBar(place.used/place.scanSlots,V(-1,20),'Слоты: '..place.used..' / '..place.scanSlots)
    else imgui.TextWrapped('Заполненность: нет подтверждённых данных.')end
    if place.group=='home'then imgui.TextWrapped(place.money and ('Деньги: '..place.money.amount..' '..place.money.currency)or'Деньги: игра не указала.')end
    if S.labelKey~=place.key then S.view.labelBuf=S.view.labelBuf or imgui.new.char[84]();S.labelKey=place.key;put(S.view.labelBuf,place.label or '')end
    imgui.PushItemWidth(-1)
    imgui.InputTextWithHint('##wardrobeLabel','Метка места, например: зимний сет',S.view.labelBuf,ffi.sizeof(S.view.labelBuf))
    imgui.PopItemWidth()
    if imgui.SmallButton('Сохранить метку##wardrobe')then
     local new=S.label(ffi.string(S.view.labelBuf))
     if new then local old=place.label;place.label=new;if not S.write()then place.label=old;note='Не удалось сохранить метку.'end end
    end
   imgui.TextWrapped('Последнее чтение: '..short(place)..(place.source=='manual'and ' · введено вручную' or (place.automatic and ' · игра, автосохранение' or ' · окно игры, проверено вручную'))..' · прочитано позиций: '..#place.rows..'. Это сохранённый снимок.')
   local st=place.stats
   if st and st.comparable then
    imgui.TextWrapped('Новых: '..(tonumber(st.added)or 0)..' · изменилось количество: '..(tonumber(st.changed)or 0)..' · исчезло: '..(tonumber(st.removed)or 0))
   elseif st then imgui.TextWrapped('Исходный снимок: сопоставимого предыдущего чтения нет.')end
   if st and tonumber(st.uncertain) and tonumber(st.uncertain)>0 then imgui.TextWrapped('Не сопоставлено из-за неизвестного количества или ID: '..tonumber(st.uncertain))end
    S.renderItems(place.rows)
   end
  end
  function S.draw()
   local mul=imgui.SetWindowFontScale
   if mul and S.view.scale~=100 then mul(S.view.scale/100)end
   local ok,err=pcall(S.drawBody)
   if mul then mul(1)end
   if not ok then error(err)end
  end
 end


uiSkins.craftJournal={}
do
 local J=uiSkins.craftJournal
 local path=getWorkingDirectory()..'/config/ArzHub/craft-counter/craft_history.json'
 local V=imgui.ImVec2
 local owner,history,legacy,legacyAt,filter,limit=nil,{},nil,0,'all',30
 local photos,photoIndex={},nil
 local function clean(v)
  if type(v)~='string'or #v>900 then return ''end
  return (jsonTextUtf8(v):gsub('{%x%x%x%x%x%x%x%x}',''):gsub('{%x%x%x%x%x%x}',''):gsub(' ',' '):gsub('^%s+',''):gsub('%s+$',''))
 end
 local function number(v)
  local n=tonumber(v)
  if n and n>=0 and n<=1e12 and n==math.floor(n)then return n end
 end
 local function photoId(v)
  local id=paydayPhotoId(v)
  if id then return id end
  if not photoIndex then
   photoIndex={}
   for k,rec in pairs(readJsonFile(root..'/my-stuff-catalog-v1.json',1048576)or{})do
    local n=type(rec)=='table'and type(rec[1])=='string'and priceFold(rec[1]):gsub('ё','е')
    local id=number(k)
    if n and id and id>0 then
     if photoIndex[n]==nil then photoIndex[n]=id
     elseif photoIndex[n]~=id then photoIndex[n]=false end
    end
   end
  end
  return photoIndex[priceFold(v):gsub('ё','е')]
 end
 local function nameFor(v)
  v=clean(v):gsub('^«',''):gsub('»$',''):gsub('^"',''):gsub('"$','')
  if #v<2 or #v>170 or v:find('[%c]')then return '',nil end
  local id=photoId(v)
  return uiSkins.resolveItems(v),id
 end
 local rules={
  {'вам не удалось скрафтить ',false},{'вы не смогли скрафтить ',false},{'не удалось скрафтить ',false},
  {'вам не удалось создать предмет ',false},{'вам не удалось создать ',false},{'крафт не удался',false},
  {'попытка крафта не удалась',false},{'неудачный крафт',false},{'крафт завершился неудачей',false},
  {'вы успешно скрафтили ',true},{'вы скрафтили ',true},{'вам удалось скрафтить ',true},
  {'вы успешно создали предмет ',true},{'вы успешно создали ',true},{'вы создали предмет ',true},
  {'крафт прошел успешно',true},{'предмет успешно создан',true},{'предмет успешно скрафчен',true},
  {'аксессуар успешно создан',true}
 }
 function J.parse(msg)
  local original=clean(msg):gsub('^%[%d%d:%d%d:%d%d%]%s*','')
  local lower=priceFold(original)
  for _,prefix in ipairs({'[крафт]','[создание предметов]','крафт:','[информация]'})do
   if lower:sub(1,#prefix)==prefix then
    original=original:sub(#prefix+1):gsub('^%s+','')
    lower=priceFold(original)
   end
  end
  lower=lower:gsub('ё','е')
  for _,rule in ipairs(rules)do
   local phrase,success=rule[1],rule[2]
   if lower:sub(1,#phrase)==phrase then
    local raw=original:sub(#phrase+1)
    local name,id
    if phrase:sub(-1)==' 'then
     raw=raw:gsub('^предмет%s*:%s*',''):gsub('%s*[.!]+%s*$','')
     name,id=nameFor(raw)
    else
     local quoted=raw:match('«(.-)»')or raw:match('"([^"]+)"')or raw:match('(:[iI][tT][eE][mM]%d+:)')
     name,id=nameFor(quoted)
    end
    return {success=success,name=name,id=id}
   end
  end
 end
 local function account()
  local next=payday.current and payday.current.owner
  if owner~=next then
   owner=next
   local p=owner and readJsonFile(root..'/craft_log_'..sha256(owner):sub(1,24)..'.json',524288)
   history=type(p)=='table'and type(p.rows)=='table'and p.rows or {}
  end
  return owner
 end
 function J.liveRows()
  return account() and history or {}
 end
 function J.observe(msg)
  if not account()then return false end
  local hit=J.parse(msg)
  if not hit then return false end
  hit.ts=os.time()
  table.insert(history,1,hit)
  if #history>450 then history[#history]=nil end
  return writeJsonFile(root..'/craft_log_'..sha256(owner):sub(1,24)..'.json',{version=1,rows=history},524288)
 end
 function J.import()
  local now=os.time()
  if legacy and now-legacyAt<4 then return legacy end
  legacyAt=now
  legacy={}
  local journal=readJsonFile(path,2097152)
  if type(journal)=='table'then
   for i=math.max(1,#journal-449),#journal do
    local e=journal[i]
    if type(e)=='table'and type(e.date)=='string'and e.date:match('^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d$')then
     local yes,no=number(e.success)or 0,number(e.fail)or 0
     if yes+no>0 then
      local name,id=nameFor(e.item)
      legacy[#legacy+1]={date=e.date,name=name,id=id,yes=yes,no=no,spent=number(e.spent),chance=number(e.chance)}
     end
    end
   end
   table.sort(legacy,function(a,b)return a.date>b.date end)
  end
  return legacy
 end
 local function texture(id)
  if not id or type(id)~='number'or not imgui.CreateTextureFromFile then return end
  if photos[id]~=nil then return photos[id]end
  if photos.n and photos.n>=100 then return end
  local file=root..'/payday-icons-v1/'..math.floor(id)..'.jpg'
  if not doesFileExist(file)then file=root..'/craft-icons-v1/'..math.floor(id)..'.png'end
  photos[id]=false
  if doesFileExist(file)then
   local ok,t=pcall(imgui.CreateTextureFromFile,file)
   if ok and t then photos[id]=t;photos.n=(photos.n or 0)+1 end
  end
  return photos[id]
 end
 function J.itemTexture(name)
  if type(name)~="string" then return end
  local _,id=nameFor(name)
  return texture(id)
 end
 local function outcome(e)
  if type(e.success)=='boolean'then return e.success and 'Удачно' or 'Неудачно',e.success and 1 or 0,e.success and 0 or 1 end
  return 'Серия попыток',number(e.yes)or 0,number(e.no)or 0
 end
 local function card(e,key)
  local status,yes,no=outcome(e)
  local date=e.date or(type(e.ts)=='number'and os.date('%d.%m.%Y, %H:%M:%S',e.ts))or 'Время не записано'
  imgui.PushIDStr('craft_'..key)
  local pos=imgui.GetCursorScreenPos()
  local t=texture(number(e.id))
  if t then imgui.Image(t,V(68,68))else
   imgui.GetWindowDrawList():AddRectFilled(pos,V(pos.x+68,pos.y+68),imgui.GetColorU32Vec4(imgui.GetStyle().Colors[imgui.Col.FrameBg]),8)
   imgui.SetCursorScreenPos(V(pos.x+12,pos.y+12))
   imgui.TextDisabled('Нет\nфото')
   imgui.SetCursorScreenPos(pos);imgui.Dummy(V(68,68))
  end
  if imgui.GetContentRegionAvail().x>=220 then imgui.SameLine(0,14)end
  imgui.BeginGroup()
  if uiSkins.winterNavFont then imgui.PushFont(uiSkins.winterNavFont)end
  imgui.TextWrapped(e.name and e.name~=''and e.name or 'Игра не указала предмет')
  if uiSkins.winterNavFont then imgui.PopFont()end
  local dark=cfg.themeMode~='light'
  local green=dark and imgui.ImVec4(.51,.96,.72,1)or imgui.ImVec4(.08,.39,.21,1)
  local red=dark and imgui.ImVec4(1,.58,.64,1)or imgui.ImVec4(.60,.14,.23,1)
  imgui.TextDisabled(date)
  if type(e.success)=='boolean'then imgui.TextColored(e.success and green or red,status)
  else
   if yes>0 then imgui.TextColored(green,'Удачных: '..yes)end
   if no>0 then imgui.TextColored(red,'Неудачных: '..no)end
  end
  if e.spent and e.spent>0 then imgui.TextWrapped('Расходы: '..priceLabel(e.spent,'sa'))end
  imgui.EndGroup()
  imgui.PopID();imgui.Separator();imgui.Spacing()
 end
 function J.draw()
  account()
  local past=J.import()
  section('История крафта','Последние попытки: предмет, время, результат и картинка из каталога, если предмет точно опознан.')
  if imgui.Button('Все##craft')then filter='all';limit=30 end;imgui.SameLine()
  if imgui.Button('Удачные##craft')then filter='yes';limit=30 end;imgui.SameLine()
  if imgui.Button('Неудачные##craft')then filter='no';limit=30 end
  local count=0
  for _,rows in ipairs({history,past})do
   local shown=false
   for i,e in ipairs(rows)do
    if type(e)=='table'then
     local _,yes,no=outcome(e)
     if filter=='all'or (filter=='yes'and yes>0)or(filter=='no'and no>0)then
      count=count+1
      if count<=limit then
       if rows==past and not shown then
        section('Старый журнал','Старый журнал хранит серии крафтов, а не время каждой попытки. Аккаунт в нём не записан.')
        shown=true
       end
       card(e,(rows==past and 'old_'or'new_')..i)
      end
     end
    end
   end
  end
  if count==0 then imgui.TextWrapped('Записей пока нет. Начни крафт в игре: результат появится, если игра сообщит его в чат.')end
  if count>limit and imgui.Button('Показать ещё##craft')then limit=limit+30 end
 end
end

-- BROOKS Tools: locally saved views over confirmed game messages and personal snapshots.
do
 local T={views={}};uiSkins.toolsHub=T
 local V,C=imgui.ImVec2,imgui.ImVec4
 local active=1
 local owner,data,path,dirty,saveAt,problem,buffers=nil,nil,nil,false,0,nil,{}
 local cap=2097152
 local stockCache,stockPlaces,stockRevision,quoteRows,quoteIndex
 local specs={
  {'Хватит ли на крафт?','Что уже есть в шкафах и багажниках и чего не хватает.'},
  {'Забрать из /storage','Награды, о которых игра сообщила и которые ещё предстоит забрать.'},
  {'Сколько принёс ларец','Открытия, подтверждённая добыча и приблизительная стоимость.'},
  {'Что изменилось','Что появилось или исчезло между двумя снимками одного места.'},
  {'Метка на вещи','Отметь предметы, которые хочешь оставить или продать.'},
  {'Кошелёк за смену','Поступления и расходы за выбранную смену.'},
  {'Радар цен','Слежение за ценами избранных предметов.'},
  {'Какая работа выгоднее','Сравнение заработка за час по записанным сменам.'},
  {'Коллекции и наборы','Списки нужных вещей и проверка, что уже найдено.'},
  {'Дубликаты на продажу','Лишние копии и места, где они лежат.'}
 }
 local function trim(x)return (tostring(x or''):gsub('^%s+',''):gsub('%s+$',''))end
 function T.cash(n)return priceLabel(tonumber(n)or 0,'sa'):sub(3)end
 function T.flush()
  if not dirty then return true end
  local ok=path and writeJsonFile(path,data,cap)
  if ok then dirty=false;problem=nil;return true end
  problem='Не удалось сохранить изменения. Хелпер попробует ещё раз.'
  return false
 end
 function T.state()
  local id=payday.current and payday.current.owner
  if id~=owner then
   if not T.flush()then return end
   owner=id;data=nil;path=nil;buffers={};stockCache=nil
   if not id then return end
   path=root..'/tools_v1_'..sha256(id):sub(1,24)..'.json'
   local old,recovered=readJsonFile(path,cap)
   data=type(old)=='table'and old.version==1 and old or {version=1}
   if recovered then problem='Загружена резервная копия настроек.'else problem=nil end
  end
  return data
 end
 function T.save()
  if not data or not path then return end
  if not dirty then saveAt=os.time()+2 end
  dirty=true
 end
 function T.input(id,hint,width)
  if not buffers[id]then buffers[id]=imgui.new.char[256]()end
  local b=buffers[id]
  imgui.PushItemWidth(math.max(60,math.min(width or 380,imgui.GetContentRegionAvail().x-4)))
  imgui.InputTextWithHint('##tools_'..id,hint,b,ffi.sizeof(b))
  imgui.PopItemWidth()
  return ffi.string(b)
 end
 function T.clear(id)
  local b=buffers[id];if b then ffi.fill(b,ffi.sizeof(b))end
 end
 function T.serverId()
  local ok,address=pcall(function()return sampGetCurrentServerAddress()end)
  local named,name=pcall(function()return sampGetCurrentServerName()end)
  local id,known=uiSkins.avgMarket.serverFor(ok and address,named and name,cfg.server)
  if known then return id end
 end
 function T.quoteCurrency()
  local id=T.serverId()
  if id~=nil then return id==0 and 'VC$'or'$' end
 end
 function T.quote(name,side)
  local id=T.serverId()
  if id==nil or priceArchive.server~=id or type(name)~='string'or (side~='buy'and side~='sell')then return end
  if quoteRows~=priceArchive.rows then
   quoteRows=priceArchive.rows;quoteIndex={}
   for _,r in ipairs(quoteRows)do
    local k=priceFold(r.name)
    if quoteIndex[k]==nil then quoteIndex[k]=r else quoteIndex[k]=false end
   end
  end
  local row=quoteIndex[priceFold(trim(name))]
  local q=row and row[side]
  if q and type(q.price)=='number'and q.price>0 and q.date<=os.date('%Y-%m-%d')then return q.price,q.date end
 end
 function T.row(title,detail,photoName)
  local width=math.max(32,imgui.GetContentRegionAvail().x)
  title=tostring(title or'');detail=tostring(detail or'')
  local texture=photoName and width>=255 and uiSkins.craftJournal.itemTexture(photoName)
  local inset=texture and 65 or 13
  local available=math.max(32,width-inset-12)
  local col=cfg.themeMode=='dark'and C(.38,.87,.95,1)or C(.02,.35,.44,1)
  if uiSkins.winterNavFont then imgui.PushFont(uiSkins.winterNavFont)end
  local hh=imgui.CalcTextSize(title,nil,false,available).y
  if uiSkins.winterNavFont then imgui.PopFont()end
  local body=imgui.CalcTextSize(detail,nil,false,available).y
  local h=math.max(texture and 60 or 42,hh+body+22)
  local p=imgui.GetCursorScreenPos()
  local d=imgui.GetWindowDrawList()
  local function pt(x,y)return V(p.x+x,p.y+y)end
  local function col32(c)return imgui.GetColorU32Vec4(c)end
  d:AddRectFilled(p,pt(width,h),col32(cfg.themeMode=='dark'and C(.07,.13,.17,.96)or C(.87,.94,.97,1)),8)
  d:AddRect(p,pt(width,h),col32(C(.28,.66,.75,.65)),8)
  d:AddRectFilled(pt(3,8),pt(6,h-8),col32(col),2)
  if texture then imgui.SetCursorScreenPos(pt(11,8));imgui.Image(texture,V(44,44))end
  local function lines(y,value)
   imgui.SetCursorScreenPos(pt(inset,y))
   imgui.PushTextWrapPos(imgui.GetCursorPosX()+available)
   imgui.TextWrapped(value)
   imgui.PopTextWrapPos()
  end
  if uiSkins.winterNavFont then imgui.PushFont(uiSkins.winterNavFont)end
  imgui.PushStyleColor(imgui.Col.Text,col);lines(7,title);imgui.PopStyleColor()
  if uiSkins.winterNavFont then imgui.PopFont()end
  lines(hh+11,detail)
  imgui.SetCursorScreenPos(p);imgui.Dummy(V(width,h))
  imgui.Spacing()
 end
 local function counts(place)
  local out={}
  for _,r in ipairs(place and place.rows or {})do
   local key=priceFold(trim(r.name));local n=tonumber(r.qty)
   if key~=''and n and n>0 then
    local e=out[key]or{name=r.name,count=0}
    out[key]=e
    if r.uncertain or key:find('неизвестный предмет',1,true)or(e.id and r.id and e.id~=r.id)then e.uncertain=true end
    e.id=e.id or r.id
    e.count=e.count+n
   end
  end
  return out
 end
 function T.stock()
  local places,rev=uiSkins.myStuff.snapshots()
  if not places then return {} end
  if stockCache and stockPlaces==places and stockRevision==rev then return stockCache end
  local out={}
  for _,place in ipairs(places)do
   for k,r in pairs(counts(place))do
    local v=out[k]or{name=r.name,count=0,places={}};out[k]=v
    if not r.uncertain and not(v.id and r.id and v.id~=r.id)then
     v.count=v.count+r.count
     v.places[#v.places+1]={label=place.title,count=r.count,ts=place.ts,source=place.source}
     v.id=v.id or r.id
    else
     v.uncertain=true
     if v.id and r.id and v.id~=r.id then v.ambiguous=true end
    end
   end
  end
  for _,v in pairs(out)do if v.ambiguous then v.count=0;v.places={}end end
  stockCache=out;stockPlaces=places;stockRevision=rev
  return out
 end
 function T.delta(previous,current)
  local a,b=counts(previous),counts(current)
  local result={}
  for k,v in pairs(b)do
   local old=a[k]
   if not v.uncertain and not(old and (old.uncertain or old.id and v.id and old.id~=v.id))then
    local d=v.count-(old and old.count or 0)
    if d~=0 then result[#result+1]={name=v.name,delta=d}end
   end
  end
  for k,v in pairs(a)do if not b[k]and not v.uncertain then result[#result+1]={name=v.name,delta=-v.count}end end
  table.sort(result,function(x,y)return priceFold(x.name)<priceFold(y.name)end)
  return result
 end
 function T.snapshot(previous,current)
  local state=T.state()
  if not state or not previous or not current or previous.key~=current.key then return end
  -- Parse modes can expose different portions of the same container; never compare across modes.
  if previous.source~=current.source then return end
  local list=T.delta(previous,current)
  if #list==0 then return end
  if type(state.delta)~='table'then state.delta={}end
  table.insert(state.delta,1,{label=current.title,from=previous.ts,to=current.ts,list=list,stats=current.stats,source=current.source,automatic=current.automatic})
  while #state.delta>30 do table.remove(state.delta)end
  T.save()
 end
 local function timestamp(ts)
  return type(ts)=='number'and os.date('%d.%m %H:%M',ts)or 'нет даты'
 end
 local function locationText(v)
  local parts={}
  for i,p in ipairs(v.places)do
   if i>6 then parts[#parts+1]='и ещё '..(#v.places-6);break end
   parts[#parts+1]=p.label..' · '..p.count..' шт. · '..timestamp(p.ts)..(p.source=='manual'and ' (вручную)'or'')
  end
  return #parts>0 and table.concat(parts,'\n')or 'Нет подтверждённого количества в сохранённых снимках.'
 end
 T.views[4]=function()
  local state=T.state()
  if type(state.delta)~='table'or #state.delta==0 then
   T.row('Сравни два снимка','Сохрани в «Мои вещи» два снимка одного шкафа или багажника одним способом. Сравниваются записи, а не живое содержимое.')
   return
  end
  for i=1,math.min(#state.delta,12)do
   local e=state.delta[i]
   if imgui.CollapsingHeader(e.label..' · '..timestamp(e.to)..'##delta'..i)then
    imgui.TextWrapped('Было: '..timestamp(e.from)..'  /  Стало: '..timestamp(e.to)..(e.automatic and ' · игра, автоматически' or ''))
    local st=e.stats
    if type(st)=='table'then imgui.TextWrapped('Прочитано: '..(tonumber(st.scanned)or 0)..' · новых: '..(tonumber(st.added)or 0)..' · изменилось: '..(tonumber(st.changed)or 0)..' · исчезло: '..(tonumber(st.removed)or 0))end
    for _,r in ipairs(e.list)do T.row(r.name,(r.delta>0 and '+'or '−')..math.abs(r.delta)..' шт. по снимку')end
   end
  end
 end
 T.views[5]=function()
  local state=T.state()
  if type(state.marks)~='table'then state.marks={}end
  local query=priceFold(trim(T.input('mark','Найти вещь или посмотреть метки')))
  local stock=T.stock();local keys,seen={},{}
  for k in pairs(state.marks)do if query==''or k:find(query,1,true)then keys[#keys+1]=k;seen[k]=true end end
  if query~=''then for k in pairs(stock)do if not seen[k]and k:find(query,1,true)then keys[#keys+1]=k end end end
  table.sort(keys)
  if #keys==0 then T.row('Метки не найдены','Для новой метки начни вводить название вещи из сохранённых снимков. Метка не продаёт и не перемещает предмет.')end
  for i=1,math.min(#keys,35)do
   local k=keys[i];local v=stock[k];local m=state.marks[k]
   local name=v and v.name or m.name
   T.row(name,(m and ('Метка: '..(m.kind=='keep'and 'оставить' or 'продать')..'\n')or '')..(v and locationText(v)or'В последних сохранённых снимках не найдено.'))
   imgui.PushIDStr('mark_'..i)
   if imgui.SmallButton('Оставить')then state.marks[k]={name=name,kind='keep'};T.save()end
   imgui.SameLine()
   if imgui.SmallButton('Продать')then state.marks[k]={name=name,kind='sell'};T.save()end
   if m then imgui.SameLine();if imgui.SmallButton('Снять метку')then state.marks[k]=nil;T.save()end end
   imgui.PopID()
  end
 end
 function T.extras(stock,marks)
  local rows={}
  for k,v in pairs(stock)do
   if v.count>1 and not v.ambiguous then
    local tag=marks[k]
    if not tag or tag.kind~='keep'then rows[#rows+1]={key=k,count=v.count-1,item=v}end
   end
  end
  table.sort(rows,function(a,b)if a.count==b.count then return a.key<b.key end;return a.count>b.count end)
  return rows
 end
 T.views[10]=function()
  local saved=T.state()
  imgui.TextWrapped('Оставляем по одной копии. Вещи с меткой «Оставить» исключены. Список составлен по сохранённым снимкам; хелпер ничего не выставляет.')
  local rows=T.extras(T.stock(),saved.marks or{})
  local query=priceFold(trim(T.input('duplicates','Найти среди дубликатов')))
  local shown=0
  for _,r in ipairs(rows)do
   if query==''or r.key:find(query,1,true)then
    T.row(r.item.name,'Лишние копии: '..r.count..' шт.\n'..locationText(r.item),r.item.name)
    shown=shown+1;if shown>=35 then break end
   end
  end
  if shown==0 then imgui.TextWrapped('Подтверждённых дубликатов нет.')end
 end
 function T.tick()
  local now=os.time()
  if T.second==now then return end
  T.second=now
  if uiSkins.selectedTools then uiSkins.selectedTools.mapTick()end
  if dirty and now>=saveAt then if not T.flush()then saveAt=now+5 end end
  if opened[0]and tab==17 and (active==3 or active==7)then
   if T.serverId()~=nil then uiSkins.avgMarket.tick()end
  end
 end
 function T.draw()
  local spec=specs[active]
  if headingFont then imgui.PushFont(headingFont)end
  imgui.TextWrapped('BROOKS Tools')
  if headingFont then imgui.PopFont()end
  imgui.TextWrapped('10 инструментов · данные твоего персонажа')
  local width=imgui.GetContentRegionAvail().x
  local gap=imgui.GetStyle().ItemSpacing.x
  local cols=width>=390 and 10 or 5
  local buttonW=math.max(23,math.floor((width-(cols-1)*gap)/cols)-1)
  for i=1,10 do
   if (i-1)%cols~=0 then imgui.SameLine()end
   if i==active then imgui.PushStyleColor(imgui.Col.Button,accent)end
   local picked=imgui.Button(string.format('%02d##toolpick',i),V(buttonW,32))
   if i==active then imgui.PopStyleColor()end
   if imgui.IsItemHovered()then imgui.SetTooltip('%s',specs[i][1])end
   if picked then active=i end
  end
  if imgui.CollapsingHeader('Все 10 инструментов##hubIndex')then
   for i,v in ipairs(specs)do
    if imgui.Selectable(string.format('%02d · %s##hubName',i,v[1]),i==active)then active=i end
   end
  end
  spec=specs[active]
  section(string.format('%02d · %s',active,spec[1]),spec[2])
  local state=T.state()
  if problem then imgui.TextWrapped(problem)end
  if not state then imgui.TextWrapped('Открой раздел после входа на сервер под своим персонажем.');return end
  local f=T.views[active]
  if f then f()else imgui.TextWrapped('Раздел не подключён.')end
 end
-- Recipes and collections: local plans, compared with last saved inventory snapshots.
do
 local U={}
 T.recipeTools=U
 local function clean(raw,n)
  if type(raw)~='string' then return '' end
  local s=raw:gsub('[%c]',' '):gsub('%s+',' '):match('^%s*(.-)%s*$')
  if #s>n then return '' end
  return s
 end
 function U.quantity(v)
  if type(v)~='string' or not v:match('^%s*%d+%s*$') then return end
  local n=tonumber(v)
  if n and n>=1 and n<=1000000 then return n end
 end
 function U.match(plan,stock)
  local entries,has,all={},0,0
  for key,r in pairs(plan.items or {})do
   local want=tonumber(r.need)or 0
   if want>0 then
    local item=stock[key]
    local count=math.max(0,item and tonumber(item.count)or 0)
    all=all+1
    if count>=want then has=has+1 end
    entries[#entries+1]={key=key,name=r.name or key,need=want,count=count,short=math.max(0,want-count),places=item and item.places or{}}
   end
  end
  table.sort(entries,function(a,b)
   if (a.short>0)~=(b.short>0)then return a.short>0 end
   return a.key<b.key
  end)
  return entries,has,all
 end
 local view={}
 local opts={
  [1]={field='recipePlans',title='Хватит ли на крафт?',desc='Сравни нужные материалы с последними сохранёнными сканами шкафов и багажников. Рецепты вводишь из игры; помощник ничего не крафтит.',hint='Название рецепта',create='Создать рецепт',pick='Выбери рецепт'},
  [9]={field='collectionPlans',title='Коллекции и наборы',desc='Собери список деталей набора. Хелпер отметит найденное в сохранённых шкафах и багажниках и покажет, чего не хватает.',hint='Название коллекции',create='Создать коллекцию',pick='Выбери коллекцию'}
 }
 local function count(t)
  local n=0;for _ in pairs(t)do n=n+1 end;return n
 end
 local function date(ts)
  local n=tonumber(ts)
  if not n or n<946684800 or n>os.time()+86400 then return 'дата не записана' end
  return os.date('%d.%m %H:%M',n)..(os.time()-n>86400 and ' · старый скан' or '')
 end
 local function draw(id)
  local o=opts[id]
  local st=T.state()
  local v=view[id]
  if not v or v.state~=st then v={state=st,selection=nil,error='',delete=nil};view[id]=v end
  section(o.title,o.desc)
  if not st then imgui.TextWrapped('Подключись к серверу и войди в персонажа, чтобы сохранить список.');return end
  local saved=type(st[o.field])=='table'and st[o.field]or{}
  local widest=math.max(100,math.min(418,imgui.GetContentRegionAvail().x))
  local planName=clean(T.input('ideasPlan'..id,o.hint,widest),100)
  if imgui.SmallButton(o.create..'##ideasPlanAdd'..id)then
   if planName==''then v.error='Впиши название.' 
   else
    local key=priceFold(planName)
    if not saved[key] and count(saved)>=30 then v.error='Можно хранить до 30 списков.'
    else
     if not saved[key]then
      saved[key]={name=planName,items={}}
      st[o.field]=saved;T.save()
     end
     v.selection=key;v.delete=nil;v.error=''
    end
   end
  end
  local keys={};for key,p in pairs(saved)do if type(p)=='table'and type(p.items)=='table'then keys[#keys+1]=key end end
  table.sort(keys)
  if #keys>0 then
   if not saved[v.selection or '']then v.selection=keys[1]end
   imgui.Spacing()
   if imgui.BeginCombo('##ideasPlanSelect'..id,saved[v.selection].name or o.pick)then
    for k,key in ipairs(keys)do
     local plan=saved[key]
     if imgui.Selectable((plan.name or key)..'##ideaPlanChoice'..id..'-'..k,v.selection==key)then v.selection=key;v.delete=nil;v.error='' end
    end
    imgui.EndCombo()
   end
  end
  local active=saved[v.selection or '']
  if active then
   local material=clean(T.input('ideasPlanItem'..id,'Точное название предмета из игры',widest),180)
   local amount=T.input('ideasPlanNeed'..id,'Количество, пусто = 1',math.min(widest,210))
   if imgui.SmallButton('Записать предмет##ideasPlanWrite'..id)then
    local qty=(amount or ''):match('^%s*$') and 1 or U.quantity(amount)
    if material==''then v.error='Впиши точное название предмета.'
    elseif not qty then v.error='Впиши целое количество от 1 до 1 000 000.'
    else
     local key=priceFold(material)
     if not active.items[key]and count(active.items)>=60 then v.error='В одном списке можно хранить до 60 предметов.'
     else active.items[key]={name=material,need=qty};T.save();v.error='' end
    end
   end
   local deleting=v.delete==v.selection
   if imgui.SmallButton((deleting and 'Да, удалить список' or 'Удалить этот список')..'##ideasPlanDelete'..id)then
    if deleting then saved[v.selection]=nil;v.selection=nil;v.delete=nil;T.save()
    else v.delete=v.selection end
   end
   if deleting then imgui.SameLine();if imgui.SmallButton('Отмена##ideasPlanCancel'..id)then v.delete=nil end end
  end
  if v.error~=''then imgui.TextWrapped(v.error)end
  if not active or not v.selection then return end
  local stock=T.stock()or{}
  local rows,have,total=U.match(active,stock)
  imgui.Spacing();imgui.Separator();imgui.Spacing()
  if total==0 then imgui.TextWrapped('Добавь первый предмет в список.');return end
  T.row((id==1 and 'Материалы: ' or 'Коллекция: ')..have..' из '..total,
    have==total and 'По сохранённым сканам хватает всего.' or 'Сначала показаны предметы, которых по сканам не хватает.')
  for i,entry in ipairs(rows)do
   local parts={}
   for _,p in ipairs(entry.places)do parts[#parts+1]=tostring(p.label)..': '..tostring(p.count)..' ('..date(p.ts)..')' end
   local balance=entry.short==0 and 'Хватает по сканам' or ('Не хватает по сканам: '..entry.short)
   T.row(entry.name,balance..' · найдено '..entry.count..' / нужно '..entry.need..
    (#parts>0 and ('\nГде лежит: '..table.concat(parts,'; ')) or '\nВ сохранённых сканах не найдено.'))
   if imgui.SmallButton('Убрать предмет##ideasPlanRemove'..id..'-'..i)then active.items[entry.key]=nil;T.save()end
  end
  imgui.TextWrapped('Вещи при себе, непроверенные шкафы и багажники в расчёт не входят. Если вещь переложил, пересканируй оба места.')
 end

 local function stockPlaces(p)
  local list={}
  for _,x in ipairs(p and p.places or{})do
   list[#list+1]=tostring(x.label or'Неизвестное место')..': '..tostring(x.count or 0)..' ('..date(x.ts)..')'
  end
  return #list>0 and table.concat(list,'; ') or 'В сохранённых сканах не найдено.'
 end
 function U.recordedCrafts(records)
  local by,total,yes,no={},0,0,0
  for _,e in ipairs(records or{})do
   if type(e)=='table'and type(e.success)=='boolean'then
    total=total+1
    if e.success then yes=yes+1 else no=no+1 end
    local name=clean(e.name,180)
    if name~=''then
     local key=priceFold(name)
     local r=by[key]or{name=name,key=key,yes=0,no=0}
     by[key]=r
     if e.success then r.yes=r.yes+1 else r.no=r.no+1 end
     if type(e.ts)=='number'and e.ts>=(r.ts or 0)then r.ts=e.ts;r.latest=e.success end
    end
   end
  end
  local out={}
  for _,r in pairs(by)do out[#out+1]=r end
  table.sort(out,function(a,b)if (a.ts or 0)~=(b.ts or 0)then return (a.ts or 0)>(b.ts or 0)end return a.key<b.key end)
  return out,total,yes,no
 end
 function U.recordedSets(stock)
  local out={}
  for key,item in pairs(stock or{})do
   if type(key)=='string'and type(item)=='table'and not item.ambiguous and tonumber(item.count)and item.count>0
      and (key:match('^набор%s')or key:match('^комплект%s')or key:match('^коллекция%s'))then
    out[#out+1]=item
   end
  end
  table.sort(out,function(a,b)return priceFold(tostring(a.name))<priceFold(tostring(b.name))end)
  return out
 end
 local function autoPlans(id,st,stock)
  local o=opts[id]
  local plans=st and st[o.field]
  if type(plans)~='table'then return end
  local keys={}
  for k,p in pairs(plans)do if type(p)=='table'and type(p.items)=='table'then keys[#keys+1]=k end end
  table.sort(keys)
  for i,k in ipairs(keys)do
   local plan=plans[k]
   local rows,have,total=U.match(plan,stock)
   if total>0 then
    T.row(plan.name or k,'Сохранённый список · по сканам есть '..have..' из '..total..' позиций.')
    if imgui.CollapsingHeader('Состав · '..(plan.name or k)..'##knownPlan'..id..'-'..i)then
     for _,r in ipairs(rows)do
      local item=stock[r.key]
      local status=item and item.uncertain and 'Количество по сканам неполное' or r.short>0 and ('По сканам не хватает '..r.short) or 'По сканам хватает'
      T.row(r.name,status..' · найдено '..r.count..' / нужно '..r.need..'\n'..stockPlaces(item),r.name)
     end
    end
   end
  end
 end
 local visible={[1]=12,[9]=12}
 local lastState={}
 local function autoDraw(id)
  local o=opts[id]
  local st=T.state()
  section(o.title,id==1 and 'История попыток заполняется из уведомлений игры. Где лежат предметы, видно по последним сканам.' or 'Готовые наборы из сохранённых сканов и проверка состава для уже известных списков.')
  if not st then imgui.TextWrapped('Данные появятся после входа в персонажа.');return end
  if lastState[id]~=st then lastState[id]=st;visible[id]=12 end
  local stock=T.stock()or{}
  if id==1 then
   local rows,total,yes,no=U.recordedCrafts(uiSkins.craftJournal.liveRows())
   T.row('Что удалось скрафтить',total==0 and 'Пока нет подтверждённых попыток в журнале этого персонажа.' or ('Последние записанные попытки: '..total..' · удачных: '..yes..' · неудачных: '..no))
   if total>0 then T.row('Фактическая доля удач',string.format('%.1f%%',yes*100/total)..' по записям; не шанс рецепта')end
   T.row('Рецепты из игры','Подтверждённых данных о составе рецептов пока нет. По одному результату нельзя узнать, какие материалы нужны.')
   for i=1,math.min(#rows,visible[id])do
    local r=rows[i];local item=stock[r.key]
    local detail='Удачных: '..r.yes..' · неудачных: '..r.no
    if r.ts then detail=detail..' · последняя '..os.date('%d.%m %H:%M',r.ts) end
    if item and item.count>0 then detail=detail..'\nПо сканам: '..stockPlaces(item)end
    T.row(r.name,detail,r.name)
   end
   if #rows>visible[id] and imgui.SmallButton('Показать ещё##autoCraft')then visible[id]=visible[id]+12 end
  else
   local rows=U.recordedSets(stock)
   T.row('Готовые наборы по сканам',#rows==0 and 'В сохранённых сканах готовые наборы не найдены.' or 'Показаны предметы, чьи названия начинаются с «Набор», «Комплект» или «Коллекция».')
   T.row('Чего не хватает','Без подтверждённого состава игры хелпер не угадывает недостающие детали.')
   for i=1,math.min(#rows,visible[id])do
    local r=rows[i]
    T.row(r.name,'По сканам: '..r.count..' шт.'..(r.uncertain and ' · данные неполные' or '')..'\n'..stockPlaces(r),r.name)
   end
   if #rows>visible[id] and imgui.SmallButton('Показать ещё##autoCollections')then visible[id]=visible[id]+12 end
  end
  autoPlans(id,st,stock)
  if imgui.CollapsingHeader('Свои списки (необязательно)##ideaManual'..id)then draw(id)end
 end
 T.views[1]=function()autoDraw(1)end
 T.views[9]=function()autoDraw(9)end

 function U.selftest()
  assert(U.quantity(' 12 ')==12 and U.quantity('0')==nil and U.quantity('1.5')==nil and U.quantity('1000001')==nil)
  local e,h,t=U.match({items={a={need=4,name='A'},b={need=2,name='B'},c={need=1,name='C'}}},
   {a={count=6,places={{label='Test',count=6,ts=1000}}},b={count=1}})
  assert(t==3 and h==1 and e[1].key=='b' and e[1].short==1 and e[2].key=='c' and e[3].places[1].label=='Test')
  return true
 end
end

-- Workbench: confirmed storage and chest summary. Passive, local journal only.
do
 local function label(value)
  if type(value)~='string'then return nil end
  local clean=value:gsub('{%x%x%x%x%x%x%x%x}',''):gsub('{%x%x%x%x%x%x}','')
  clean=clean:gsub(':[uU]%x%x%x%x%x?%x?:',''):gsub('\194\160',' ')
  clean=uiSkins.resolveItems(clean):gsub('[\r\n\t]',' '):gsub('%s+',' '):match('^%s*(.-)%s*$')
  if clean==''or #clean>240 then return nil end
  return clean
 end
 local function key(value)
  local named=label(value)
  return named and priceFold(named):gsub('ё','е'):gsub('«',''):gsub('»',''):gsub('^"',''):gsub('"$','')
 end
 local function quantity(n)
  return type(n)=='number'and n==math.floor(n)and n>0 and n<=1000000 and n or nil
 end
 local function pickup(raw)
  local clean=label(raw)
  if not clean then return end
  local lo=priceFold(clean):gsub('^%[[^%]]+%]%s*','')
  if not lo:find('^вы забрали предмет%s') then return end
  if not lo:find('из хранилища%.?$') then return end
  local item=clean:match("'(.-)'%s*,?%s+из хранилища")or clean:match('«(.-)»%s*,?%s+из хранилища')or clean:match('"(.-)"%s*,?%s+из хранилища')
  if not item then return end
  local n,stem
  stem,n=item:match('^(.-)%s*%((%d+)%s*шт%.?%)$')
  n=quantity(tonumber(n))
  if not n then return end
  return key(stem),n
 end
 local function deadline(raw)
  if type(raw)~='string'then return end
  local lower=priceFold(raw)
  local d,m,y,h,min=lower:match('хранится до (%d%d)%.(%d%d)%.(%d%d%d%d)%s+(%d%d):(%d%d)')
  if not d then d,m,y,h,min=lower:match('срок хранения:%s*до (%d%d)%.(%d%d)%.(%d%d%d%d)%s+(%d%d):(%d%d)')end
  if not d then return end
  d,m,y,h,min=tonumber(d),tonumber(m),tonumber(y),tonumber(h),tonumber(min)
  if y<2025 or y>2100 or m<1 or m>12 or d<1 or d>31 or h>23 or min>59 then return end
  local stamp=os.time({year=y,month=m,day=d,hour=h,min=min,sec=0})
  local actual=stamp and os.date('*t',stamp)
  if actual and actual.day==d and actual.month==m and actual.hour==h then return stamp end
 end
 local function cash(n)
  local currency=T.quoteCurrency and T.quoteCurrency()or ''
  return T.cash(n)..(currency~=''and (' '..currency)or '')
 end
 local function rewardState(s)
  if type(s.rewardTools)~='table'then s.rewardTools={}end
  local r=s.rewardTools
  if type(r.storage)~='table'then r.storage={}end
  if type(r.opened)~='table'then r.opened={}end
  return r
 end
 local function storageStep(r,events,now)
  local changed=false
  local last=tonumber(r.seen)or 0
  local oldest=events[1]and tonumber(events[1].id)
  if oldest and oldest>last+1 and #events>=400 then r.gap=true end
  for _,e in ipairs(events)do
   local id=tonumber(e.id)or 0
   if id>last and type(e.ts)=='number' then
    if e.ts>now-4 then break end -- allow Payday to merge matching chat/CEF receipts
    last=id;changed=true
    local named,count=pickup(e.raw)
    if named then
     local remaining=count
     for _,row in ipairs(r.storage)do
      if row.key==named and remaining>0 and not row.review and (not row.deadline or row.deadline>=e.ts)then
       if row.count then
        local withdrawn=math.min(remaining,row.count)
        row.count=row.count-withdrawn
        remaining=remaining-withdrawn
       else
        row.review=true -- one exact pickup; original quantity was not reported
        remaining=0
       end
      end
     end
    elseif e.kind=='item'and e.destination=='storage'then
     local name=label(e.item)
     local folded=name and priceFold(name)
     if folded and (folded:find('^приз отправлен')or folded:find('^неизвестный предмет'))then name=nil end
     local count=quantity(e.quantity)
     r.storage[#r.storage+1]={name=name,key=key(name),count=count,ts=e.ts,deadline=deadline(e.raw),id=id}
    end
   end
  end
  r.seen=last
  for i=#r.storage,1,-1 do
   local p=r.storage[i]
   if type(p)~='table'or (p.count and p.count<=0)then table.remove(r.storage,i);changed=true end
  end
  while #r.storage>500 do table.remove(r.storage,1);r.gap=true;changed=true end
  return changed
 end
 function T.rewardSync()
  local s=T.state();local ctx=payday.current
  if not s or not ctx then return end
  local r=rewardState(s)
  local now=os.time()
  local last=ctx.events[#ctx.events]
  local changed=last and (tonumber(last.id)or 0)>(tonumber(r.seen)or 0) and storageStep(r,ctx.events,now)
  if r.salesSplit~=true then
   local bad={};for _,e in ipairs(ctx.events)do
    if e.id and (e.kind=='sale'or e.kind=='purchase'or (e.kind=='notice'and payday:trade(e.raw)=='purchase'))then bad[e.id]=true end
   end
   for i=#r.storage,1,-1 do if type(r.storage[i])=="table" and bad[r.storage[i].id]then table.remove(r.storage,i)end end
   r.salesSplit=true;changed=true
  end
  if changed then T.save()end
  return r
 end
 function T.onRewardMessage(raw)
  local text=label(jsonTextUtf8(raw))
  if not text then return end
  local folded=priceFold(text)
  if not (folded:find('вы открыли',1,true)or folded:find('вы использовали',1,true)or folded:find('вы вскрыли',1,true)or folded:find('удача улыбнулась',1,true)or folded:find('и выиграл',1,true)or folded:find('и он выиграл',1,true))then return end
  payday:bind()
  local ctx=payday.current;local s=T.state()
  if not ctx or not s then return end
  local mode,name=payday:chestLine(text,ctx)
  if not name or (mode~='open' and mode~='reward')then return end
  local r=rewardState(s)
  local now=os.time()
  local isOwn=folded:find('вы открыли',1,true)or folded:find('вы использовали',1,true)or folded:find('вы вскрыли',1,true)
  -- World broadcasts supply reward evidence, not a second opening count.
  if not isOwn and mode~='open'then return end
  if mode=='open' and not isOwn then return end
  r.opened[#r.opened+1]={name=name,ts=now}
  for i=#r.opened,1,-1 do if now-r.opened[i].ts>8*86400 then table.remove(r.opened,i)end end
  while #r.opened>500 do table.remove(r.opened,1);r.opensCapped=true end
  T.save()
 end
 T.views[2]=function()
  imgui.TextWrapped('Призы, которые ещё ждут. Список по подтверждениям игры, а не полный снимок /storage.')
  local r=T.rewardSync()
  if not r then imgui.TextDisabled('Войди персонажем, чтобы открыть его журнал.');return end
  local waiting,anon,review,shown=0,0,0,0
  local now=os.time()
  for i=#r.storage,1,-1 do
   local p=r.storage[i]
   if p.review then review=review+1
   elseif not p.name then anon=anon+1
   else
    waiting=waiting+1
    if shown<40 then
     local name=p.name..(p.count and (' ×'..p.count) or '')
     local hint=os.date('%d.%m %H:%M',p.ts)..(not p.count and ' · количество не указано' or '')
     if p.deadline then
      if p.deadline<=now then hint=hint..' · указанный срок прошёл'
      elseif p.deadline-now<=86400 then hint=hint..' · скоро сгорит: '..os.date('%d.%m %H:%M',p.deadline)
      else hint=hint..' · до '..os.date('%d.%m %H:%M',p.deadline)end
     else hint=hint..' · срок не указан'end
     T.row(name,hint,p.name)
     shown=shown+1
    end
   end
  end
  if waiting==0 then imgui.TextWrapped('Нет незакрытых записей с названиями предметов.')end
  if waiting>shown then imgui.TextWrapped('Показано '..shown..' из '..waiting..' последних записей.')end
  if anon>0 then T.row('Без названия: '..anon,'Игра сообщила только об отправке в /storage. Связать запись с конкретным предметом нельзя.')end
  if review>0 then T.row('Частично сверено: '..review,'Получение совпало по названию, но первоначальное количество неизвестно. Остаток проверь в /storage.')end
  if r.gap then imgui.TextWrapped('Часть старых сообщений не сохранилась. Проверь фактический остаток в /storage.')end
 end
 T.views[3]=function()
  imgui.TextWrapped('За сегодня: подтверждённые открытия и выпавшие награды. Оценка по цене скупки, не заработанные деньги.')
  local s=T.state()
  if not s or not payday.current then imgui.TextDisabled('Войди персонажем, чтобы открыть его журнал.');return end
  local r=rewardState(s)
  local today=os.date('%Y-%m-%d')
  local groups={}
  local function group(name)
   local k=key(name)
   if not k then return end
   if not groups[k]then groups[k]={name=name,opens=0,items={},total=0,unknown=0}end
   return groups[k]
  end
  for _,o in ipairs(r.opened)do
   if type(o)=='table'and type(o.ts)=='number'and os.date('%Y-%m-%d',o.ts)==today then
    local g=group(o.name);if g then g.opens=g.opens+1 end
   end
  end
  for _,e in ipairs(payday:rows('today'))do
   if e.kind=='item' and e.chest then
    local g=group(e.chest)
    local name=label(e.item)
    if g and name then
     local k=key(name)
     local item=g.items[k]or{name=name,qty=0,nd=0}
     local amount=quantity(e.quantity)
     if not amount and (e.vehicle or priceFold(e.raw or ''):find('выиграл',1,true)) then amount=1 end
     if amount then item.qty=item.qty+amount else item.nd=item.nd+1 end
     g.items[k]=item
    elseif g then g.unknown=g.unknown+1 end
   end
  end
  local list={}
  for _,g in pairs(groups)do list[#list+1]=g end
  table.sort(list,function(a,b)return priceFold(a.name)<priceFold(b.name)end)
  if #list==0 then imgui.TextWrapped('Пока нет подтверждённых открытий или именных наград из ларцов за сегодня.');return end
  for i,g in ipairs(list)do
   if i>20 then imgui.TextDisabled('Показано 20 видов ларцов.');break end
   local items={}
   for _,item in pairs(g.items)do
    local price,date=T.quote(item.name,'buy')
    if type(price)=='number'and price>0 and type(date)=='string'and date~='' and item.qty>0 then
     item.value=price*item.qty;item.date=date;g.total=g.total+item.value
    end
    items[#items+1]=item
   end
   table.sort(items,function(a,b)return priceFold(a.name)<priceFold(b.name)end)
   T.row(g.name,(g.opens>0 and ('Открытий по личным сообщениям: '..g.opens) or 'Счётчик открытий: нет личных подтверждений')..
    (g.total>0 and (' · оценка известных наград: '..cash(g.total)) or ' · оценка недоступна'))
   for j,item in ipairs(items)do
    if j>12 then imgui.TextDisabled('Других видов наград: '..(#items-12));break end
    local info=item.name..(item.qty>0 and (' ×'..item.qty) or '')
    if item.nd>0 then info=info..' · без количества: '..item.nd end
    if item.value then info=info..' · '..cash(item.value)..' (цена от '..item.date..(item.date<today and ', архив' or '')..')'
    elseif item.qty>0 then info=info..' · нет цены'end
    imgui.TextWrapped(info)
   end
   if g.unknown>0 then imgui.TextWrapped('Наград без названия: '..g.unknown)end
  end
  if r.opensCapped then imgui.TextDisabled('Сохранены только последние 500 подтверждённых открытий.')end
  imgui.TextDisabled('Открытие и награда считаются отдельно: неизвестные причины не приписываются ларцам.')
 end
 if T.tests then T.tests.reward={pickup=pickup,deadline=deadline,storageStep=storageStep}end
end

-- BROOKS Helper: 06 Wallet, 07 Radar, 08 Work per hour.
do
 local W={}
 T.moneyTools=W
 local pays={salary=true,salary_org=true,deposit=true,bonus=true}
 local jobNames={mine='Шахта',farm='Ферма льна и хлопка'}
 local jobs={'mine','farm'}
 local live
 local memo={}
 local function trim(v,max)
  if type(v)~='string' then return '' end
  v=v:match('^%s*(.-)%s*$') or ''
  if v:find('[%z%c]') or #v>(max or 160) then return '' end
  return v
 end
 local function amount(v,allowZero)
  if type(v)=='string' then
   v=v:gsub(' ',''):gsub('\194\160','')
   if not v:match('^%d+$') then return end
   v=tonumber(v)
  end
  if type(v)=='number' and v>= (allowZero and 0 or 1) and v<=1e12 and v==math.floor(v) then return v end
 end
 local function date(ts)
  return os.date('%d.%m %H:%M',ts)
 end
 local function price(n,currency)
  return (T.cash(n):gsub('%s*VC%$%s*',''):gsub('%s*%$%s*',''):gsub('^%s+',''):gsub('%s+$',''))..' '..currency
 end
 local function period(started,ended)
  return date(started)..'  →  '..date(ended)
 end
 local function currentMoney()
  local s=T.state()
  if not s then return end
  if type(s.moneyTools)~='table' then s.moneyTools={} end
  local m=s.moneyTools
  if type(m.wallet)~='table' then m.wallet={} end
  if type(m.watch)~='table' then m.watch={} end
  if type(m.work)~='table' then m.work={} end
  return m
 end
 local function validMoment(v) return type(v)=='number' and v>=1577836800 and v<=4102444800 end
 local function walletCalc(events,from,to,currency,expenses,opening)
  local x={income=0,expenses=0,unpriced=0,other=0,count=0}
  for _,e in ipairs(events or {}) do
   if type(e)=='table' and validMoment(e.ts) and e.ts>=from and e.ts<=to and pays[e.kind] then
    local raw=type(e.raw)=='string' and priceFold(e.raw) or ''
    local curr=raw:find('vc$',1,true) and 'VC$' or '$'
    if curr~=currency then x.other=x.other+1
    elseif amount(e.amount,true) and not raw:find('%-%s*%$') and not raw:find('%$%s*%-') then
     x.income=x.income+e.amount;x.count=x.count+1
    else x.unpriced=x.unpriced+1 end
   end
  end
  for _,e in ipairs(expenses or {}) do if type(e)=='table' and amount(e.n) then x.expenses=x.expenses+e.n end end
  x.net=x.income-x.expenses
  if amount(opening,true) then x.balance=opening+x.net end
  return x
 end
 W.walletCalc=walletCalc
 local function walletSummary(x,currency)
  T.row('Начислено',price(x.income,currency)..'  ·  '..x.count..' записей')
  T.row('Расходы',price(x.expenses,currency)..'  ·  введены вручную')
  T.row('Итог по записям',price(x.net,currency))
  if type(x.balance)=='number' then T.row('Расчётный остаток',price(x.balance,currency)) end
  if x.unpriced>0 or x.other>0 then
   imgui.TextWrapped('Пропущено: без суммы — '..x.unpriced..'; в другой валюте — '..x.other..'.')
  end
 end
 T.views[6]=function()
  local m=currentMoney();if not m then return end
  local w=m.wallet
  local now=os.time()
  imgui.TextWrapped('Считает зарплату, бонусы и проценты из журнала Пейдея. Расходы вписывай сам. Это не остаток на игровом счёте.')
  local d=w.draft
  if type(d)=='table' and validMoment(d.start) and d.start<=now and (d.currency=='$' or d.currency=='VC$') then
   if type(d.expenses)~='table' then d.expenses={} end
   local x=walletCalc(payday:rows('all'),d.start,now,d.currency,d.expenses,d.opening)
   T.row('Смена идёт',period(d.start,now)..'  ·  '..d.currency)
   walletSummary(x,d.currency)
   local n=amount(T.input('walletCost','Сколько потратил',200))
   local what=trim(T.input('walletWhy','На что (необязательно)',250),100)
   if imgui.Button('Записать расход##wallet') and n and #d.expenses<100 then
    d.expenses[#d.expenses+1]={n=n,name=what};T.save()
   end
   for i,e in ipairs(d.expenses) do
    if amount(e.n) then
     T.row(e.name~='' and e.name or 'Расход',price(e.n,d.currency))
     if imgui.SmallButton('Убрать расход##wallet'..i) then table.remove(d.expenses,i);T.save();break end
    end
   end
   if imgui.Button('Закрыть смену##wallet') then
    w.last={start=d.start,stop=now,currency=d.currency,stats=x};w.draft=nil;T.save()
   end
  else
   if type(w.last)=='table' and type(w.last.stats)=='table' and validMoment(w.last.start) and validMoment(w.last.stop) then
    T.row('Последняя смена',period(w.last.start,w.last.stop))
    walletSummary(w.last.stats,w.last.currency)
   end
   local openingText=trim(T.input('walletStart','Стартовый остаток (необязательно)',275))
   local opening=amount(openingText,true)
   local currency=(T.quoteCurrency and T.quoteCurrency()) or '$'
   imgui.TextWrapped('Валюта смены: '..currency..'.')
   if imgui.Button('Открыть смену##wallet') then
    if openingText=='' or opening then
     w.draft={start=now,currency=currency,opening=opening,expenses={}};memo.wallet=nil;T.save()
    else memo.wallet='Введи остаток целым числом или оставь поле пустым.' end
   end
   if memo.wallet then imgui.TextWrapped(memo.wallet) end
  end
 end

 local function day(s) return type(s)=='string' and s:match('^%d%d%d%d%-%d%d%-%d%d$') and s or nil end
 local function radarSample(entry,side,q,d,currency)
  d=day(d)
  if type(q)~='number' or not(q>=0 and q<=1e15 and q==q) or not d or not currency then return false end
  local key=side=='buy' and 'buy' or 'sell'
  local old=entry[key]
  if type(old)~='table' or old.currency~=currency or not day(old.date) then
   entry[key]={price=q,date=d,currency=currency};return true
  end
  if d<old.date or d==old.date and q==old.price then return false end
  local previous=d>old.date and old.price or old.previous
  entry[key]={price=q,date=d,currency=currency,previous=previous}
  return true
 end
 W.radarSample=radarSample
 local function quoteLine(label,e,current,today)
  if type(e)~='table' or type(e.price)~='number' or not day(e.date) or type(e.currency)~='string' then return label..': нет цены' end
  local info=label..': '..price(e.price,e.currency)..'  ·  '..e.date
  if e.date~=today then info=info..' (архив)'
  elseif not current then info=info..' (сохранено)' end
  if type(e.previous)=='number' and e.previous~=e.price then
   info=info..'  ·  '..(e.price>e.previous and '+' or '')..price(e.price-e.previous,e.currency)..' к прошлой дате'
  end
  return info
 end
 T.views[7]=function()
  local m=currentMoney();if not m then return end
  local list=m.watch
  imgui.TextWrapped('Добавляй вещи по названию. Продажа и скупка показаны отдельно. Архивная цена не считается сегодняшним предложением.')
  if imgui.Button('Открыть средние цены##radar') then tab=8 end
  local name=trim(T.input('watchName','Название предмета',310))
  if imgui.Button('Следить за предметом##radar') and name~='' then
   local key=priceFold(name)
   local duplicate=false
   for _,e in ipairs(list) do if type(e)=='table' and type(e.name)=='string' and priceFold(e.name)==key then duplicate=true;break end end
   if duplicate then memo.radar='Этот предмет уже в списке.'
   elseif #list>=24 then memo.radar='В списке уже 24 предмета.'
   else list[#list+1]={name=name};memo.radar=nil;memo.radarLast=nil;T.save() end
  end
  if memo.radar then imgui.TextWrapped(memo.radar) end
  if #list==0 then
   local localView=uiSkins.marketParser and uiSkins.marketParser.priceView(T.serverId())
   local recent={}
   for _,r in ipairs(localView and localView.rows or {})do recent[#recent+1]=r end
   table.sort(recent,function(a,b)if a.last==b.last then return a.name<b.name end;return (a.last or 0)>(b.last or 0)end)
   if #recent==0 then imgui.TextWrapped('Авторадар ждёт первые цены из открытой лавки. Название вводить не нужно.');return end
   imgui.TextWrapped('Авторадар: последние предметы из открытых лавок · показано '..math.min(8,#recent)..' из '..#recent)
   for i=1,math.min(8,#recent)do
    local x=recent[i]
    T.row(x.name..(x.enchant<0 and ' · заточка не указана'or(' · +'..x.enchant)),
      'Продажа: '..(x.sell.avg and priceLabel(x.sell.avg,x.currency)or'нет данных')..' · Скупка: '..(x.buy.avg and priceLabel(x.buy.avg,x.currency)or'нет данных')..'\nИсточник: открытые лавки · '..os.date('%d.%m %H:%M',x.last))
   end
   return
  end
  local today=os.date('%Y-%m-%d')
  local currency=T.quoteCurrency and T.quoteCurrency() or nil
  local now=os.time()
  local refresh=memo.radarOwner~=m or memo.radarCurrency~=currency or not memo.radarLast or now-memo.radarLast>=10
  if refresh then
   memo.radarLast=now;memo.radarOwner=m;memo.radarCurrency=currency
   local changed=false
   if currency then
    for _,e in ipairs(list) do
     if type(e)=='table' and trim(e.name)~='' then
      for _,side in ipairs({'buy','sell'}) do
       local q,d=T.quote(e.name,side)
       if day(d) and d<=today and radarSample(e,side,q,d,currency) then changed=true end
      end
     end
    end
   end
   if changed then T.save() end
  end
  for i,e in ipairs(list) do
   if type(e)=='table' and trim(e.name)~='' then
    T.row(e.name,quoteLine('Продажа',e.sell,currency,today)..'\n'..quoteLine('Скупка',e.buy,currency,today))
    if imgui.SmallButton('Не следить##radar'..i) then table.remove(list,i);T.save();break end
   end
  end
 end

 local function ranked(rows)
  local out={mine={seconds=0,money=0,n=0},farm={seconds=0,money=0,n=0}}
  for _,r in ipairs(rows or {}) do
   if type(r)=='table' and out[r.job] and type(r.seconds)=='number' and r.seconds>=60 and r.seconds<=14400
    and amount(r.cash,true) and type(r.count)=='number' and r.count>0 then
    local slot=out[r.job];slot.seconds=slot.seconds+r.seconds;slot.money=slot.money+r.cash;slot.n=slot.n+1
   end
  end
  for _,slot in pairs(out) do if slot.n>0 then slot.rate=math.floor(slot.money*3600/slot.seconds+.5) end end
  return out
 end
 W.ranked=ranked
 T.views[8]=function()
  local m=currentMoney();if not m then return end
  local now=os.time()
  if live and live.owner~=m then live=nil end
  local currency=(T.quoteCurrency and T.quoteCurrency()) or '$'
  imgui.TextWrapped('Запусти замер, поработай и внеси продажу в журнал шахты или фермы до конца замера. Сравнение берёт выручку по записям, без расходов. Замер без продажи не попадает в сравнение.')
  if live then
   local duration=now-live.start
   if duration<0 or duration>14400 then live=nil;memo.work='Замер вышел за допустимое время (до 4 часов). Запусти новый.'
   else
    local spans=gathering.salesSince and gathering.salesSince(live.start+1,now) or {}
    local r=spans[live.job] or {}
    T.row(jobNames[live.job],math.floor(duration/60)..' мин  ·  '..price(r.amount or 0,live.currency)..' записано')
    if imgui.Button('Закончить замер##work') then
     if duration<60 then memo.work='Для сравнения нужен замер хотя бы на минуту.'
     else
      table.insert(m.work,1,{job=live.job,seconds=duration,cash=r.amount or 0,count=r.count or 0,ended=now,currency=live.currency})
      if #m.work>24 then table.remove(m.work) end
      live=nil;memo.work=nil;T.save()
     end
    end
    imgui.SameLine()
    if imgui.Button('Отменить##work') then live=nil;memo.work=nil end
   end
  else
   if imgui.Button('Замерить шахту##work') then live={owner=m,job='mine',start=now,currency=currency};memo.work=nil end
   imgui.SameLine()
   if imgui.Button('Замерить ферму##work') then live={owner=m,job='farm',start=now,currency=currency};memo.work=nil end
  end
  if memo.work then imgui.TextWrapped(memo.work) end
  local same={}
  for _,r in ipairs(m.work) do if type(r)=='table' and r.currency==currency then same[#same+1]=r end end
  local all=ranked(same)
  local a,b=all.mine.rate,all.farm.rate
  if a and b then
   if a==b then T.row('Пока одинаково',price(a,currency)..' в час по обеим работам')
   else local best=a>b and 'mine' or 'farm';T.row(jobNames[best]..' дала больше',price(math.abs(a-b),currency)..' в час разницы по журналу') end
  end
  for _,job in ipairs(jobs) do
   local x=all[job]
   T.row(jobNames[job],x.rate and (price(x.rate,currency)..' в час  ·  '..x.n..' замеров с продажами') or 'Нет завершённых замеров с продажами')
  end
  for i=1,math.min(5,#same) do
   local r=same[i]
   if jobNames[r.job] and validMoment(r.ended) and type(r.seconds)=='number' and type(r.cash)=='number' then
    T.row(jobNames[r.job]..'  ·  '..date(r.ended),math.floor(r.seconds/60)..' мин  ·  '..price(r.cash,currency))
   end
  end
 end
end

end

-- Local read-only car market journal. Only display callbacks get cosmetic annotations.
do
 local A={};uiSkins.autoMarket=A
 local server,path,db,dirty,nextSave,note,query,sel,filter,lastSec,sampleAt
 local dataLimit=2097152
 local labels={}
 local sorted,sortedVersion,listVersion=nil,-1,0
 local function trim(s)return tostring(s or''):match('^%s*(.-)%s*$')end
 local function plain(raw)
  if type(raw)~='string'or #raw>65536 then return ''end
  local s=jsonTextUtf8(raw)
  return (s:gsub('{%x%x%x%x%x%x%x%x}',''):gsub('{%x%x%x%x%x%x}',''):gsub('<[bB][rR]%s*/?>','\n'):gsub('</?[bBiI]>',''):gsub('\194\160',' '):gsub('\r',''))
 end
 local function model(raw)
  if type(raw)~='string'then return end
  local s=trim(raw):gsub('%s+%[%d+%]$',''):gsub('^«',''):gsub('»$','')
  if #s<2 or #s>105 or s:find('[%c$|<>]')or not s:find('[%a\192-\255]')then return end
  local k=priceFold(s)
  if k=='название'or k=='автомобиль'or k=='модель'or k=='транспорт'or k:find('владелец',1,true)then return end
  return s,k
 end
 local function money(s)
  if type(s)=='number'then return s==math.floor(s)and s>0 and s<=1e15 and s or nil end
  s=trim(s)
  s=trim((s:gsub('^VC%s*%$', ''):gsub('^%$', ''):gsub('VC%s*%$$',''):gsub('%$$','')))
  if not s:match('^%d[%d%. ,]*$')then return end
  if s:find('[ %. ,]')then
   local sep=s:match('(%D)');local digit=s:gsub('%d','')
   if digit:gsub('%'..sep,'')~=''then return end
   local i=0
   for p in s:gmatch('%d+')do
    i=i+1;if (i==1 and #p>3)or(i>1 and #p~=3)then return end
   end
   if i<2 or not s:match('%d$')then return end
  end
  local n=tonumber((s:gsub('%D','')))
  if n and n>0 and n<=1e15 then return n end
 end
 A.money=money
 local function avgTitle(title)
  title=priceFold(trim(title)):gsub('%s+',' ')
  return title=='средняя цена автомобилей'or title=='средние цены автомобилей'or
         title=='средние цены на автомобили'or title=='средние цены на транспорт'or title=='средняя цена транспорта'
 end
 function A.tableRows(title,raw)
  if not avgTitle(plain(title))then return {}end
  local body=plain(raw)
  local rows,seen={},{}
  for l in body:gmatch('[^\n]+')do
   local n,p=l:match('^%s*(.-)\t+%s*(.-)%s*$')
   if not n then n,p=l:match('^%s*(.-)%s+—%s*(%$[%d%., ]+)%s*$')end
   if not n then n,p=l:match('^%s*(.-)%s+%-%s*(%$[%d%., ]+)%s*$')end
   if not n then n,p=l:match('^%s*(.-)%s+(%$[%d%., ]+)%s*$')end
   if not n then n,p=l:match('^%s*(.-)%s*:%s*(%$?[%d%., ]+)%s*$')end
   local name,k=model(n)
   local price=money(p)
   if name and price and not seen[k]then
    seen[k]=true;rows[#rows+1]={name=name,key=k,price=price}
    if #rows>=1800 then break end
   end
  end
  return rows
 end
 function A.sign(raw,attached)
  local t=plain(raw)
  if #t>800 then return end
  local ls={};for l in t:gmatch('[^\n]+')do ls[#ls+1]=trim(l)end
  local h=priceFold(ls[1]or'')
  local hasTitle=h=='продается автомобиль'or h=='продаётся автомобиль'or h=='продажа автомобиля'or h=='продаётся транспорт'or h=='продается транспорт'
  if not hasTitle and not attached then return end
  local name,key=model(ls[hasTitle and 2 or 1])
  if not name then return end
  local p
  for i=hasTitle and 3 or 2,#ls do
   local k=priceFold(ls[i])
   local tail=k:match('^цена%s*:%s*(.+)$')or k:match('^стоимость%s*:%s*(.+)$')
   if tail then p=money(tail);break end
  end
  if not p and attached and #ls==2 and (ls[2]:match('^%$')or ls[2]:match('%$$'))then p=money(ls[2])end
  if not p then return end
  return {name=name,key=key,price=p}
 end
 function A.grade(price,reference)
  if not reference or reference<=0 then return nil end
  return (price-reference)*100/reference
 end
 local function currency()return server==0 and 'vc'or'sa'end
 local function amount(n)return priceLabel(n,currency())end
 local function nowStr(n)return os.date('%d.%m %H:%M',n)end
 local function archiveLimit(rows,n)while #rows>n do table.remove(rows)end end
 function A.flush()
  if not dirty then return true end
  if path and writeJsonFile(path,db,dataLimit)then dirty=false;return true end
  return false
 end
 local function bind()
  local k=uiSkins.toolsHub.serverId()
  if k==nil then return false end
  if k==server and db then return true end
  if not A.flush()then return false end
  server=k;path=root..'/autobazar_v1_'..tostring(k)..'.json'
  local old=readJsonFile(path,dataLimit)
  db={index={},archive={},enabled=true}
  if type(old)=='table'and old.version==1 then
   db.enabled=old.enabled~=false
   for key,r in pairs(type(old.index)=='table'and old.index or{})do
    local name,id=model(type(r)=='table'and r.name)
    if name and id==key and type(r.ts)=='number'and type(r.price)=='number'and money(string.format('%.0f',r.price))then db.index[key]=r end
   end
   for _,r in ipairs(type(old.archive)=='table'and old.archive or{})do
    local name,id=model(type(r)=='table'and r.name)
    if name and id==r.key and type(r.ts)=='number'and type(r.price)=='number'and r.price>0 and r.price<=1e15 then
     db.archive[#db.archive+1]=r
    end
   end
  end
  db.version=1;labels={};sampleAt=nil;note=nil;listVersion=listVersion+1
  return true
 end
 local function change()
  if not dirty then nextSave=os.time()+2 end
  dirty=true
 end
 local function insert(r)
  table.insert(db.archive,1,r);archiveLimit(db.archive,1600);change()
 end
 local function reference(key)
  local r=db and db.index[key]
  if r and r.ts<=os.time() and os.time()-r.ts<=7*86400 then return r.price end
 end
 function A.capture(rows)
  if #rows==0 or not bind()then return 0 end
  local now=os.time();local added,changed=0,0
  for _,r in ipairs(rows)do
   local old=db.index[r.key]
   if not old then added=added+1 elseif old.price~=r.price then changed=changed+1 end
   if not old or old.price~=r.price then insert({name=r.name,key=r.key,price=r.price,ts=now,source='Средняя цена игры'})end
   db.index[r.key]={name=r.name,price=r.price,ts=now}
  end
  sampleAt=now;note='Окно средних цен Arizona · '..nowStr(now)..' · прочитано моделей: '..#rows..' · добавлено: '..added..' · изменено: '..changed
  listVersion=listVersion+1;change()
  return #rows
 end
 local function fmtDelta(pct)
  return string.format('%+.1f%%',pct)
 end
 function A.observeSign(id,attached,raw)
  local r=A.sign(raw,attached)
  if not r or not bind()then return end
  -- Labels with no explicit sale header are accepted only for models already in the local price menu.
  local clean=priceFold(plain(raw))
  if not clean:find('продаёт',1,true)and not clean:find('продает',1,true)and not clean:find('продажа автомобиля',1,true)and not db.index[r.key]then return end
  local now=os.time()
  local fingerprint=r.key..'|'..r.price
  if not labels[fingerprint]or now-labels[fingerprint]>600 then
   labels[fingerprint]=now
   local seen=0;for k,ts in pairs(labels)do if now-ts>1800 then labels[k]=nil else seen=seen+1 end end
   if seen>1800 then labels={[fingerprint]=now}end
   r.ts=now;r.source='Цена предложения';r.ref=reference(r.key);insert(r)
  end
  local value=reference(r.key)
  if not value or not db.enabled then return end
  local diff=A.grade(r.price,value)
  local paint=diff<=-5 and '{4EE890}'or diff>=5 and '{FF766D}'or'{F4DEA4}'
  return '\n'..paint..'Средняя: '..amount(value)..' ('..fmtDelta(diff)..')'
 end
 function A.dialog(style,title,raw)
  if type(raw)~='string'then return end
  local rows=A.tableRows(title,raw)
  if #rows>0 then A.capture(rows);return end
  if style~=0 or not bind()or not db.enabled then return end
  local t=priceFold(trim(plain(title)))
  if t~='паспорт транспортного средства'and t~='паспорт автомобиля'and t~='птс'then return end
  for line in plain(raw):gmatch('[^\n]+')do
   local k=priceFold(trim(line))
   local _,j=k:find('^модель%s*:%s*')
   if not j then _,j=k:find('^транспорт%s*:%s*')end
   if j then
    local _,id=model(trim(line):sub(j+1))
    local v=id and db.index[id]
    if v then return '\n\n{52DAE6}Средняя по игре: '..amount(v.price)..' · '..nowStr(v.ts)end
   end
  end
 end
 -- Strictly decode JSON arguments from the displayed dialog; never execute its JavaScript.
 function A.cef(raw)
  if type(raw)~='string'or #raw>65536 then return 0 end
  local code=jsonTextUtf8(raw)
  if #code<10 then return 0 end
  local name,tail=code:match([[window%.executeEvent%(%s*['"]([%w%.]+)['"]%s*,%s*(.+)]])
  if not name or not (name:lower():find('dialog',1,true)or name:lower():find('modal',1,true)or name:lower():find('vehicle',1,true))then return 0 end
  local q=tail:sub(1,1)
  local json
  if q=='"'or q=="'"or q==string.char(96)then
   local escaped=false;local j
   for i=2,#tail do local ch=tail:sub(i,i);if not escaped and ch==q then j=i;break end
    if not escaped and ch=='\\'then escaped=true else escaped=false end
   end
   if not j then return 0 end
   if q=='"'then local ok,v=pcall(decodeJson,tail:sub(1,j));if ok then json=v end
   else json=tail:sub(2,j-1)end
  elseif q=='['or q=='{'then json=tail:match('^(.-)%)%s*;?%s*$')end
  if type(json)~='string' then return 0 end
  local ok,data=pcall(decodeJson,json)
  if not ok or type(data)~='table'then return 0 end
  local function walk(obj,depth)
   if depth>4 then return {}end
   local title=obj.title or obj.caption or obj.header or obj[1]
   local text=obj.text or obj.body or obj.message or obj[2]
   if not (type(title)=='string'and avgTitle(plain(title)))then title=obj[2];text=obj[3]end
   if type(title)=='string'and avgTitle(plain(title))then
    if type(text)=='string'then return A.tableRows(title,text)end
    local list=obj.rows or obj.items or(type(text)=='table'and text)
    local rows={}
    for _,r in ipairs(type(list)=='table'and list or{})do
     if type(r)=='table'then
      local n,k=model(r.model or r.name or r[1])
      local p=money(r.averagePrice or r.price or r[2])
      if n and p then rows[#rows+1]={name=n,key=k,price=p}end
     end
     if #rows>=1800 then break end
    end
    return rows
   end
   local steps=0
   for _,v in pairs(obj)do
    steps=steps+1;if steps>16 then break end
    if type(v)=='table'then local rows=walk(v,depth+1);if #rows>0 then return rows end end
   end
   return {}
  end
  return A.capture(walk(data,0))
 end
 function A.tick()
  local now=os.time();if lastSec==now then return end;lastSec=now
  if dirty and now>=nextSave and not A.flush()then nextSave=now+5;note='Не удалось сохранить базу. Повторю запись.'end
 end
 local function list()
  if sortedVersion==listVersion and sorted then return sorted end
  local r={}
  for _,x in pairs(db.index)do r[#r+1]=x end
  table.sort(r,function(a,b)return priceFold(a.name)<priceFold(b.name)end)
  sorted=r;sortedVersion=listVersion;return r
 end
 function A.command(raw)
  local arg=trim(plain(raw))
  if arg==''then tab=18;opened[0]=true;return end
  if not bind()then boot:chat('Сначала зайди на сервер; база цен разделена по серверам.');return end
  local key=priceFold(arg)
  local row=db.index[key]
  if not row then
   local matches={}
   for _,r in ipairs(list())do if priceFold(r.name):find(key,1,true)then matches[#matches+1]=r;if #matches==5 then break end end end
   if #matches==1 then row=matches[1]
   elseif #matches>0 then
    local names={};for _,r in ipairs(matches)do names[#names+1]=r.name end
    boot:chat('Уточни модель: '..table.concat(names,', '));return
   end
  end
  if row then boot:chat(row.name..': '..amount(row.price)..' · замер '..nowStr(row.ts))
  else boot:chat('Нет цены для этой модели. Открой в игре «Средняя цена автомобилей».')end
 end
 local function export()
  if not bind()then return end
  local name='autobazar_'..server..'_'..os.date('%Y%m%d_%H%M%S')..'.csv'
  local target=root..'/'..name
  local previous=io.open(target,'rb')
  if previous then previous:close();note='Экспорт с таким временем уже есть.';return end
  local file=io.open(target,'wb')
  if not file then note='Не удалось открыть файл для экспорта.';return end
  local writes=file:write(string.char(239,187,191)..'Модель;Цена;Средняя при замере;Источник;Дата\r\n')
  for _,r in ipairs(db.archive)do
   local n=r.name:gsub('"','""')
   if n:match('^[=+@%-]')then n="'"..n end
   if writes then writes=file:write('"'..n..'";'..r.price..';'..(r.ref or '')..';'..r.source..';'..os.date('%Y-%m-%d %H:%M:%S',r.ts)..'\r\n')end
  end
  local closed=file:close()
  note=writes and closed and ('Сохранено в папку настроек: '..name)or'Экспорт не завершился.'
 end
 function A.draw()
  section('АвтоБазар','Локальная база средних цен и отдельная история цен предложений. Помощник не покупает машины.')
  if not bind()then imgui.TextWrapped('Сначала зайди на сервер. Если сервер не определился, цены другого сервера не показываются.');return end
  for i,v in ipairs({'Обзор','База цен','Снайпер','История'})do
   if i>1 then imgui.SameLine()end
   if imgui.SmallButton(v..'##AB'..i)then sel=i;filter=nil end
  end
  sel=sel or 1
  if note then imgui.TextWrapped(note)end
  if sel==1 then
   local count=#list()
   imgui.TextWrapped('Сервер: '..servers[server+1]..' · моделей в базе: '..count)
   imgui.TextWrapped('Открой в игре «Средняя цена автомобилей». Если окно распознано, цены сохранятся автоматически. Обычный текст меню и табличек не скрывается.')
   imgui.TextWrapped('Сравнение подсвечивается, если средняя цена не старше 7 дней. История предложений — не история продаж.')
   if imgui.Button(db.enabled and 'Выключить подсветку##AB'or'Включить подсветку##AB')then db.enabled=not db.enabled;change()end
   return
  end
  query=query or imgui.new.char[128]()
  imgui.PushItemWidth(math.max(100,math.min(420,imgui.GetContentRegionAvail().x)))
  imgui.InputTextWithHint('##abfind','Поиск модели',query,ffi.sizeof(query));imgui.PopItemWidth()
  local name=priceFold(ffi.string(query))
  if sel==4 and imgui.SmallButton('Сохранить CSV##abExport')then defer(export)end
  if sel==3 then
   if imgui.SmallButton('Все##abfilter')then filter=nil end;imgui.SameLine()
   if imgui.SmallButton('Только выгодные##abfilter')then filter='cheap'end;imgui.SameLine()
   if imgui.SmallButton('Только дорогие##abfilter')then filter='expensive'end
  end
  local n=0
  for _,r in ipairs(sel==2 and list()or db.archive)do
   local pct=sel==3 and A.grade(r.price,reference(r.key))or A.grade(r.price,r.ref)
   local good=not filter or (pct and ((filter=='cheap'and pct<=-5)or(filter=='expensive'and pct>=5)))
   if (sel~=3 or (r.source=='Цена предложения'and os.time()-r.ts<=1800))and good and priceFold(r.name):find(name,1,true)then
    local color=pct and pct<=-5 and imgui.ImVec4(.25,.85,.56,1)or pct and pct>=5 and imgui.ImVec4(1,.45,.38,1)or imgui.GetStyle().Colors[imgui.Col.Text]
    imgui.PushStyleColor(imgui.Col.Text,color)
    imgui.TextWrapped(r.name..' · '..amount(r.price)..(pct and (' · '..fmtDelta(pct))or''))
    imgui.PopStyleColor()
    imgui.TextDisabled(nowStr(r.ts)..' · '..(r.source or 'Средняя цена игры'))
    n=n+1;if n>=60 then imgui.TextDisabled('Первые 60 строк. Уточни модель в поиске.');break end
   end
  end
  if n==0 then imgui.TextWrapped('Пока нет подходящих записей.')end
 end
end

-- Daily Stats for BROOKS Helper. Uses existing journals and never reads new remote data.
do
 local T=uiSkins.toolsHub
 local S={page='today'}
 uiSkins.dailyStats=S
 local token={}
 local run
 local nextTick=0
 local nextSave=0
 local selectedPlace=nil
 local account=nil
 local cashKinds={'salary','salary_org','bonus','deposit'}
 local cashNames={salary='Зарплата',salary_org='Организация',bonus='Бонусы',deposit='Проценты по депозиту'}
 local function validTS(v)return type(v)=='number' and v==math.floor(v) and v>=1577836800 and v<4102444800 end
 local function number(v,high)return type(v)=='number' and v==v and v>=0 and v<=high and v==math.floor(v) end
 local function cash(n,currency)return T.cash(n)..' '..currency end
 local function count(v) return T.cash(v) end
 local function minutes(seconds)
  local n=math.floor(seconds/60)
  return n>=60 and (math.floor(n/60)..' ч '..(n%60)..' мин') or (n..' мин')
 end
 local function safe(v,max)
  return type(v)=='string' and #v<=max and not v:find('[%c]') and v or nil
 end
 local function fromISO(day)
  if type(day)~='string'then return end
  local y,m,d=day:match('^(%d%d%d%d)%-(%d%d)%-(%d%d)$');if not y then return end
  y,m,d=tonumber(y),tonumber(m),tonumber(d)
  if y<2020 or y>=2100 or m<1 or m>12 or d<1 or d>31 then return end
  local a=os.time({year=y,month=m,day=d,hour=0,min=0,sec=0})
  if not a or os.date('%Y-%m-%d',a)~=day then return end
  local b=os.time({year=y,month=m,day=d+1,hour=0,min=0,sec=0})
  if b and b>a then return a,b end
 end
 S.dayBounds=fromISO
 local function data()
  local d=T.state();if not d then return end
  if type(d.dailyStats)~='table'then d.dailyStats={} end
  local s=d.dailyStats
  if type(s.goals)~='table'then s.goals={} end
  if type(s.windows)~='table'then s.windows={} end
  return s
 end
 local function finishWindow(s,last)
  local a=s.afk
  if type(a)=='table' and validTS(a.from) and validTS(last) and last>a.from then
   s.windows[#s.windows+1]={from=a.from,to=last}
   while #s.windows>60 do table.remove(s.windows,1) end
  end
  s.afk=nil;T.save()
 end
 local function repairRun(s,now)
  if run and run.state~=s then run=nil end
  if type(s.afk)=='table' and (not run or run.state~=s or run.token~=token or not validTS(s.afk.last) or now<s.afk.last or now-s.afk.last>60) then
   finishWindow(s,s.afk.last);run=nil
  end
 end
 function S.tick()
  local now=os.time()
  if now<nextTick-5 then nextTick=0 end
  if now<nextTick then return end
  nextTick=now+3
  local s=data()
  if not s then run=nil;return end
  repairRun(s,now)
  if run and type(s.afk)=='table' then
   s.afk.last=now
   if now>=nextSave then nextSave=now+20;T.save() end
  end
 end
 function S.flush()
  local s=data()
  if s and run and s==run.state and type(s.afk)=='table' then finishWindow(s,s.afk.last);run=nil end
 end
 local function intervals(s,a,b,now)
  local out={}
  local function add(f,e)
   if validTS(f) and validTS(e) and e>f and e>a and f<b then
    out[#out+1]={from=math.max(f,a),to=math.min(e,b)}
   end
  end
  for _,w in ipairs(s.windows) do if type(w)=='table'then add(w.from,w.to) end end
  if type(s.afk)=='table' and validTS(s.afk.last)then
   local ending=s.afk.last
   if run and run.state==s and now>=ending and now-ending<=5 then ending=now end
   add(s.afk.from,ending)
  end
  table.sort(out,function(x,y)return x.from<y.from end)
  local merged={}
  for _,w in ipairs(out)do
   local last=merged[#merged]
   if last and w.from<=last.to then last.to=math.max(last.to,w.to)else merged[#merged+1]=w end
  end
  return merged
 end
 local function parsedCurrency(e)
  local raw=type(e.raw)=='string' and priceFold(e.raw)or''
   if e.currency=='$'or e.currency=='VC$'then return e.currency,raw end
  if raw:find('vc$',1,true)or raw:find(':cashv:',1,true)then return 'VC$',raw end
  if raw:find('$',1,true)or raw:find(':cash:',1,true)then return '$',raw end
  return nil,raw
 end
 function S.calculate(rows,windows,a,b,sales)
  local x={by={},total={['$']=0,['VC$']=0},afk={['$']=0,['VC$']=0},items=0,cashCount=0,unpriced=0,secs=0,sales={}}
  for _,k in ipairs(cashKinds)do x.by[k]={['$']=0,['VC$']=0,n=0} end
  for _,w in ipairs(windows or {}) do x.secs=x.secs+(w.to-w.from) end
  for _,e in ipairs(rows or{}) do
   if type(e)=='table' and validTS(e.ts) and e.ts>=a and e.ts<b then
    if e.kind=='item'then x.items=x.items+1
    elseif x.by[e.kind] and payday and payday:isPaydayCredit(e)then
     local c,raw=parsedCurrency(e)
     if c and number(e.amount,1e12) and not raw:find('%-%s*%$') and not raw:find('%$%s*%-') then
      local target=x.by[e.kind]
      target[c]=target[c]+e.amount;target.n=target.n+1
      x.total[c]=x.total[c]+e.amount;x.cashCount=x.cashCount+1;x.last=math.max(x.last or 0,e.ts)
      for _,w in ipairs(windows or {})do
       if e.ts>=w.from and e.ts<w.to then x.afk[c]=x.afk[c]+e.amount;break end
      end
     else x.unpriced=x.unpriced+1 end
    end
   end
  end
  for _,job in ipairs({'mine','farm'})do
   local j=sales and sales[job]
   x.sales[job]=type(j)=='table'and number(j.amount,3.5e18)and number(j.count,3500)and {amount=j.amount,count=j.count}or {amount=0,count=0}
  end
  return x
 end
 local function summary(day,now,todayRows)
  local a,b=fromISO(day);if not a then return end
  local s=data()
  if not s or not payday.current then return end
  local sales=gathering.salesSince and gathering.salesSince(a,math.min(now,b-1))or{}
  local rows=payday:rows(todayRows and 'today' or 'all')
  local x=S.calculate(rows,intervals(s,a,b,now),a,b,sales)
  x.market=payday:sales(rows,a,b)
  x.gathered=gathering.gatheredSince and gathering.gatheredSince(a,math.min(now,b-1))or{}
  return x,rows,s
 end
 local function amounts(pair)
  if pair['VC$']>0 and pair['$']>0 then return cash(pair['$'],'$')..' + '..cash(pair['VC$'],'VC$') end
  if pair['VC$']>0 then return cash(pair['VC$'],'VC$') end
  if pair['$']>0 then return cash(pair['$'],'$') end
  return '0'
 end
 local function dateOffset(day,offset)
  local a=fromISO(day);if not a then return end
  local t=os.date('*t',a);t.day=t.day+offset;t.hour=12;t.min=0;t.sec=0;t.isdst=nil
  return os.date('%Y-%m-%d',os.time(t))
 end
 local function deltaText(cur,prev)
  if not prev or prev.cashCount==0 then return 'нет записей для сравнения' end
  local p={}
  for _,c in ipairs({'$','VC$'})do
   if cur.total[c]>0 or prev.total[c]>0 then
    local d=cur.total[c]-prev.total[c]
    p[#p+1]=(d>=0 and '+'or '-')..cash(math.abs(d),c)
   end
  end
  return #p>0 and table.concat(p,' / ')or '0'
 end
 local function bestHours(rows,a,b)
  local bins={['$']={},['VC$']={}}
  for _,e in ipairs(rows or{})do
   if type(e)=='table' and validTS(e.ts) and e.ts>=a and e.ts<b and payday and payday:isPaydayCredit(e)then
    local c,raw=parsedCurrency(e)
    if c and number(e.amount,1e12) and not raw:find('%-%s*%$') and not raw:find('%$%s*%-') then
     local h=os.date('%Y-%m-%d %H:00',e.ts)
     bins[c][h]=(bins[c][h]or 0)+e.amount
    end
   end
  end
  local res={}
  for _,c in ipairs({'$','VC$'})do
   local h,n=nil,0
   for hh,v in pairs(bins[c])do if v>n or (v==n and h and hh<h)then h,n=hh,v end end
   if h then res[#res+1]=h:sub(12)..' · '..cash(n,c) end
  end
  return #res>0 and table.concat(res,' / ')or nil
 end
 local function marketText(x)
  local q=x.market.market;local o=x.market.other
  return (q.n+o.n)>0 and amounts({['$']=(q['$']or 0)+(o['$']or 0),['VC$']=(q['VC$']or 0)+(o['VC$']or 0)})..' · '..(q.n+o.n)..' сделок' or nil
 end
 local function appendBounded(lines,line)
  if type(line)=='string' and #table.concat(lines,'\n')+#line+1<=590 then lines[#lines+1]=line end
 end
 -- Only observed outcomes from the current character; no legacy imports.
 function S.craftSummary(a,b,now)
  local out={n=0,yes=0,no=0,days={}}
  if not payday.current or type(a)~='number'or type(b)~='number'or b<=a then return out end
  local j=uiSkins.craftJournal
  if not j or type(j.liveRows)~='function'then return out end
  local ok,rows=pcall(j.liveRows)
  if not ok or type(rows)~='table'then return out end
  for _,e in ipairs(rows)do
   if type(e)=='table'and type(e.success)=='boolean'and validTS(e.ts)and e.ts>=a and e.ts<b and e.ts<=now then
    out.n=out.n+1
    if e.success then out.yes=out.yes+1 else out.no=out.no+1 end
    out.days[os.date('%Y-%m-%d',e.ts)]=true
   end
  end
  return out
 end
 local function craftText(c)
  if not c or c.n==0 then return end
  local pct=math.floor(c.yes*1000/c.n+.5)/10
  return '⚒ Крафт: '..c.n..' записей · '..c.yes..' удач. / '..c.no..' неудач. ('..string.format('%.1f',pct)..'% факт.)'
 end
 function S.lastReward(rows,a,b,now)
  local chosen=nil
  for _,e in ipairs(rows or{})do
   if type(e)=='table'and e.kind=='item'and validTS(e.ts)and e.ts>=a and e.ts<b and e.ts<=now
    and type(e.item)=='string'and #e.item>0 and #e.item<=180 and not e.item:find('[%c]')
    and (not chosen or e.ts>chosen.ts or(e.ts==chosen.ts and (tonumber(e.id)or 0)>(tonumber(chosen.id)or 0)))then
    chosen=e
   end
  end
  if not chosen then return end
  local label=chosen.item
  if type(uiSkins.resolveItems)=='function'then local ok,x=pcall(uiSkins.resolveItems,chosen.vehicle or chosen.item);if ok and type(x)=='string'and #x>0 then label=x end end
  label=label:gsub('[%c]',' '):gsub(':[uU]%x+:','')
  if #label>110 then
   local k=110;while k>0 do local c=label:byte(k+1);if not c or c<128 or c>191 then break end;k=k-1 end
   label=label:sub(1,k)..'…'
  end
  local qty=number(chosen.quantity,1000000)and chosen.quantity>=1 and(' ×'..chosen.quantity)or''
  return '🎁 Последняя награда: '..label..qty
 end

 local function rewardName(v)
  if type(v)~='string' or #v<1 or #v>220 or v:find('[%c]') then return nil end
  v=v:match('^%s*(.-)%s*$');if v=='' then return nil end;return v
 end
 local function rewardPrice(v)
  if type(v)~='number' or v~=v or v<=0 or v>1e12 or v~=math.floor(v) then return nil end
  return v
 end
 function S.parseRewardPrice(text)
  if type(text)~='string' or #text>32 then return nil end
  local cleaned=text:gsub('%s','')
  if not cleaned:match('^%d+$') then return nil end
  return rewardPrice(tonumber(cleaned))
 end
 function S.rewardPriceBook()
  local T=uiSkins.toolsHub
  if not T or not T.state or not T.serverId then return nil end
  local server=T.serverId();if type(server)~='number' or server~=math.floor(server) or server<0 or server>200 then return nil end
  local state=T.state();if type(state)~='table' then return nil end
  if type(state.rewardPrices)~='table' then state.rewardPrices={} end
  local key=tostring(server)
  if type(state.rewardPrices[key])~='table' then state.rewardPrices[key]={} end
  return state.rewardPrices[key],server
 end
 function S.setRewardPrice(name,price)
  name=rewardName(name);local prices=S.rewardPriceBook()
  if not name or not prices or (price~=nil and not rewardPrice(price)) then return false end
  if price and prices[name]==nil then
   local n=0;for _ in pairs(prices) do n=n+1 end;if n>=1500 then return false end
  end
  prices[name]=price
  uiSkins.toolsHub.save()
  return true
 end
 function S.rewardPriceRows(drops,prices)
  local out={rows={},priced=0,unpriced=0,total=0,unknown=0,pricedQty=0,unpricedQty=0}
  local by={}
  for _,v in ipairs(type(drops)=='table' and drops or {}) do
   if type(v)=='table' then
    local name=rewardName(v.name)
    if name then
     local qty=v.qty
     if type(qty)=='number' and qty==math.floor(qty) and qty>0 and qty<=1e8 then
      by[name]=(by[name] or 0)+qty
     else out.unknown=out.unknown+1 end
    else out.unknown=out.unknown+1 end
   end
  end
  for name,qty in pairs(by) do
   local price=type(prices)=='table' and rewardPrice(prices[name]) or nil
   local value=price and qty*price or nil
   if value and value>9e15 then value=nil;price=nil end
   out.rows[#out.rows+1]={name=name,qty=qty,price=price,value=value}
   if price then out.priced=out.priced+1;out.pricedQty=out.pricedQty+qty;out.total=out.total+value
   else out.unpriced=out.unpriced+1;out.unpricedQty=out.unpricedQty+qty end
  end
  table.sort(out.rows,function(a,b)return a.qty>b.qty or a.qty==b.qty and a.name<b.name end)
  return out
 end
 function S.rewardValuation(rows,a,b,now)
  local prices,server=S.rewardPriceBook()
  if not prices then return nil end
  local drops={}
  for _,v in ipairs(rows or {}) do
   if type(v)=='table' and v.kind=='item' and validTS(v.ts) and v.ts>=a and v.ts<b and v.ts<=now then
    local name=v.item
    if type(uiSkins.resolveItems)=='function' then
     local ok,x=pcall(uiSkins.resolveItems,v.vehicle or v.item)
     if ok and rewardName(x) then name=x end
    end
    drops[#drops+1]={name=name,qty=v.quantity}
   end
  end
  local x=S.rewardPriceRows(drops,prices);x.currency=server==0 and 'VC$' or '$'
  return x
 end
 local function rewardLine(rows,a,b,now)
  local r=S.rewardValuation(rows,a,b,now)
  if not r or (r.pricedQty+r.unpricedQty+r.unknown)==0 then return end
  local line='Награды без цены: '..r.unpricedQty..' шт.'
  if r.priced>0 then line=line..'; оценка: '..cash(r.total,r.currency) end
  if r.unknown>0 then line=line..'; без кол-ва: '..r.unknown end
  return line
 end
 function S.reportFor(day)
  local x,rows=summary(day,os.time(),false)
  if not x then return end
  local a,b=fromISO(day)
  local craft=S.craftSummary(a,b,os.time())
  if x.cashCount==0 and x.items==0 and x.sales.mine.count==0 and x.sales.farm.count==0 and x.market.market.n+x.market.other.n==0 and craft.n==0 then return end
  local prev=summary(dateOffset(day,-1),os.time(),false)
  local lines={'📊 BROOKS · ИТОГ ДНЯ',day,'💰 Начислено: '..(x.cashCount>0 and amounts(x.total)or 'нет подтверждённых записей')}
  appendBounded(lines,rewardLine(rows,a,b,os.time()))
  local N=uiSkins.vice
  if N and type(N.savedDay)=='function' then
   local ok,d=pcall(N.savedDay,day,os.time())
   if ok and d then
    if d.money~=nil then
     local suffix=d.delta and (' · '..(d.delta>=0 and '+'or'')..d.delta..'% к ср. 7 дней')or''
     appendBounded(lines,'Сохр. доход: '..cash(d.money,T.serverId()==0 and 'VC$'or '$')..suffix)
    end
    local l={}
    if d.az~=nil then l[#l+1]='AZ счёт +'..d.az end
    if d.vouchers~=nil then l[#l+1]='талоны +'..d.vouchers end
    if d.tempAZ~=nil then l[#l+1]='из них врем. +'..d.tempAZ end
    if #l>0 then appendBounded(lines,'🪙 Сохр. статистика: '..table.concat(l,' · ')) end
    l={}
    if d.cases~=nil then l[#l+1]='Case Anarchy '..d.cases end
    if d.stash~=nil then l[#l+1]='тайники '..d.stash end
    if #l>0 then appendBounded(lines,'🎁 Сохр. статистика: '..table.concat(l,' · '))end
    if d.top and #d.top<=80 then appendBounded(lines,'Чаще получено: '..d.top..' ×'..d.topQty)end
   end
  end
  appendBounded(lines,craftText(craft))
  appendBounded(lines,'📈 К предыдущему дню (записи): '..deltaText(x,prev))
  local best=bestHours(rows,a,b)
  if best then appendBounded(lines,'⏱ Лучший час: '..best)end
  for _,k in ipairs(cashKinds)do if x.by[k].n>0 then appendBounded(lines,'• '..cashNames[k]..': '..amounts(x.by[k])) end end
  local market=marketText(x);if market then appendBounded(lines,'🛒 Выручка: '..market)end
  if x.sales.mine.count>0 or x.sales.farm.count>0 then
   appendBounded(lines,'Шахта/ферма (ручные записи): '..count(x.sales.mine.amount)..' / '..count(x.sales.farm.amount))
  end
  if x.items>0 then appendBounded(lines,'🎁 Наград: '..x.items) end
  if x.unpriced>0 then appendBounded(lines,'Без суммы: '..x.unpriced)end
  if x.secs>0 then appendBounded(lines,'AFK: '..amounts(x.afk))end
  appendBounded(lines,S.lastReward(rows,a,b,os.time()))
  return table.concat(lines,'\n')
 end
 function S.reportWeek(endDay)
  local _,b=fromISO(endDay);local startDay=dateOffset(endDay,-6)
  local a=fromISO(startDay);local pa=fromISO(dateOffset(endDay,-13))
  if not a or not b or not pa or not payday.current or not data()then return end
  local rows=payday:rows('all')
  local x=S.calculate(rows,{},a,b,{});local prev=S.calculate(rows,{},pa,a,{})
  x.market=payday:sales(rows,a,b)
  local craft=S.craftSummary(a,b,os.time())
  if x.cashCount==0 and x.items==0 and x.market.market.n+x.market.other.n==0 and craft.n==0 then return end
  local days={}
  for _,e in ipairs(rows)do if type(e)=='table'and validTS(e.ts)and e.ts>=a and e.ts<b then days[os.date('%Y-%m-%d',e.ts)]=true end end
  for d in pairs(craft.days)do days[d]=true end
  local countDays=0;for _ in pairs(days)do countDays=countDays+1 end
  local lines={'📊 BROOKS · ИТОГ НЕДЕЛИ',startDay..' — '..endDay,'Записи за '..countDays..' из 7 дней','💰 Начислено: '..(x.cashCount>0 and amounts(x.total)or 'нет подтверждённых записей')}
  appendBounded(lines,rewardLine(rows,a,b,os.time()))
  appendBounded(lines,craftText(craft))
  appendBounded(lines,'📈 К прошлой неделе (по записям): '..deltaText(x,prev))
  for _,k in ipairs(cashKinds)do if x.by[k].n>0 then appendBounded(lines,'• '..cashNames[k]..': '..amounts(x.by[k])) end end
  local market=marketText(x);if market then appendBounded(lines,'🛒 Выручка: '..market)end
  if x.items>0 then appendBounded(lines,'🎁 Наград: '..x.items)end
  if x.unpriced>0 then appendBounded(lines,'Без суммы: '..x.unpriced)end
  appendBounded(lines,S.lastReward(rows,a,b,os.time()))
  return table.concat(lines,'\n')
 end
 local function receiptRows(rows)
  local shown=0
  for _,e in ipairs(rows)do
   if e.kind=='item' and safe(e.item,240)then
    local name=uiSkins.resolveItems(e.vehicle or e.item)
    local dest=e.destination=='storage'and'/storage' or e.destination=='inventory'and'Инвентарь'or'Место не указано'
    local qty=number(e.quantity,1000000) and e.quantity>1 and (' ×'..e.quantity) or ''
    T.row(name..qty,os.date('%H:%M',e.ts)..'  ·  '..dest,name)
    shown=shown+1;if shown>=6 then break end
   end
  end
 end
 local function goalValue(s,day,k)
  local g=s.goals[day]
  if type(g)=='table' and number(g[k],1e12)and g[k]>0 then return g[k] end
 end
 local function goalCard(title,target,value,unit)
  if not target then return end
  local pct=math.min(100,math.floor(value/target*100))
  T.row(title,(value>=target and 'Выполнено  ·  'or'')..count(value)..' / '..count(target)..unit..'  ·  '..pct..'%')
  if imgui.ProgressBar then
   imgui.ProgressBar(pct/100,imgui.ImVec2(math.max(1,math.min(370,imgui.GetContentRegionAvail().x-6)),15),'')
  end
 end
 local function overview(x,rows,s,now,day)
  T.row('Пейдей за сегодня · отдельно от продаж',x.cashCount>0 and (amounts(x.total)..'  ·  '..x.cashCount..' подтверждений Пейдея\nПоследнее: '..os.date('%H:%M:%S',x.last)) or 'Пока нет подтверждённых начислений с суммой и валютой. Источник: уведомления игры.')
  for _,k in ipairs(cashKinds)do
   local src=x.by[k]
   if src.n>0 then T.row(cashNames[k],amounts(src)..'  ·  '..src.n..' начислений') end
  end
  local m=x.market.market
  T.row('Продажи на Центральном рынке',m.n>0 and (amounts({['$']=m['$']or 0,['VC$']=m['VC$']or 0})..' · '..m.n..' сделок'..(m.missing>0 and (' · без суммы: '..m.missing)or''))or 'Нет подтверждённых записей.')
  if x.unpriced>0 then imgui.TextWrapped('Без точной суммы или валюты: '..x.unpriced..' сообщений. В итог не включены.') end
  for _,job in ipairs({'mine','farm'})do
   local observed=x.gathered[job]
   local label=job=='mine' and 'Шахта' or 'Ферма'
   local line='Пока нет подтверждённого сбора.'
   if observed and observed.autoRows>0 then
    line=count(observed.auto)..' шт.  ·  '..observed.autoRows..' сообщений чата  ·  '..os.date('%H:%M:%S',observed.last)
   end
   if observed and observed.manual>0 then line=line..'\nОтдельно вручную: '..count(observed.manual)..' шт.' end
   T.row(label..' · сбор',line)
  end
  local currency=(T.quoteCurrency and T.quoteCurrency()) or ''
  T.row('Шахта · продажи из журнала',x.sales.mine.count>0 and (count(x.sales.mine.amount)..' '..currency..'  ·  '..x.sales.mine.count..' ручных записей')or'Продаж не записано.')
  T.row('Ферма · продажи из журнала',x.sales.farm.count>0 and (count(x.sales.farm.amount)..' '..currency..'  ·  '..x.sales.farm.count..' ручных записей')or'Продаж не записано.')
  imgui.TextWrapped('Ручной ввод необязателен. Продажи из ручного журнала показаны отдельно и не входят в подтверждённые начисления.')
  local active=run and run.state==s and type(s.afk)=='table'
  local stats=x.secs>0 and (minutes(x.secs)..'  ·  начислено '..amounts(x.afk)) or 'Нет отмеченного времени.'
  T.row(active and 'Отметка АФК идёт' or 'За отмеченное АФК',stats)
  imgui.TextWrapped('Отметка ставится вручную. Хелпер считает поступления в этот промежуток, но не угадывает, был ли ты за ПК.')
  if active then
   if imgui.Button('Закончить отметку АФК##daily')then
    finishWindow(s,now);run=nil
   end
  elseif imgui.Button('Начать отметку АФК##daily')then
   s.afk={from=now,last=now};run={state=s,token=token};nextSave=now+20;T.save()
  end
  goalCard('Цель · вирты',goalValue(s,day,'sa'),x.total['$'],' $')
  goalCard('Цель · VC$',goalValue(s,day,'vc'),x.total['VC$'],' VC$')
  goalCard('Цель · награды',goalValue(s,day,'item'),x.items,'')
  if uiSkins.dailyReport and uiSkins.dailyReport.draw then uiSkins.dailyReport.draw() end
  if x.items>0 then
   T.row('Последние награды',x.items..' событий сегодня. Иконки видны у опознанных предметов.')
   receiptRows(rows)
  end
 end
 local function drawSets()
  if not plansLoaded then defer(loadPlans) end
  imgui.TextWrapped('Прочитано из твоих локальных сетов BROOKS Helper. Это планы, а не проверка того, что сейчас надето на персонаже.')
  local active=plans.sets and plans.sets[plans.active]
  if not active then T.row('Сеты','Локальных сетов пока нет.');return end
  if imgui.Button('Настроить сеты##daily')then tab=9 end
  local totals={}
  for _,it in ipairs(active.items or{})do totals[it.currency]=(totals[it.currency] or 0)+it.price*it.quantity end
  local groups={}
  for k,v in pairs(totals)do groups[#groups+1]=priceLabel(v,k) end
  table.sort(groups)
  T.row(active.name,(#groups>0 and ('Оценка плана: '..table.concat(groups,'  ·  '))or'В этом сете ещё нет предметов.'))
  for i,it in ipairs(active.items or{})do
   if i>24 then imgui.TextWrapped('Остальные вещи доступны в разделе сетов.');break end
   T.row(it.name,'План: ×'..it.quantity..'  ·  '..priceLabel(it.price,it.currency)..' за штуку',it.name)
  end
 end
 local function stash(s)
  if account~=s then selectedPlace=nil;account=s end
  imgui.TextWrapped('Тайники берутся из «Мои вещи». Показан последний сохранённый снимок, не живое содержимое.')
  if imgui.Button('Открыть «Мои вещи»##daily')then tab=16 end
  local places=uiSkins.myStuff.snapshots()
  if type(places)~='table'or #places==0 then T.row('Тайники','Нет сохранённых снимков. Добавь шкаф или багажник в «Моих вещах».');return end
  if selectedPlace then
   for _,p in ipairs(places)do
    if p.key==selectedPlace then
     if imgui.Button('К списку тайников##daily')then selectedPlace=nil;return end
     T.row(p.title or 'Тайник','Снимок от '..os.date('%d.%m.%Y %H:%M',p.ts)..'  ·  позиций '..#p.rows)
     for i,r in ipairs(p.rows)do
      if i>40 then imgui.TextWrapped('Весь список доступен в «Моих вещах».');break end
      T.row(r.name,r.uncertain and 'Список игры не дал точное количество' or ('На снимке: ×'..r.qty),r.name)
     end
     return
    end
   end
   selectedPlace=nil
  end
  local sorted={}
  for _,p in ipairs(places)do sorted[#sorted+1]=p end
  table.sort(sorted,function(a,b)return a.ts>b.ts end)
  for i,p in ipairs(sorted)do
   if i>18 then imgui.TextWrapped('Другие тайники доступны в «Моих вещах».');break end
   T.row(p.title or 'Тайник',os.date('%d.%m.%Y %H:%M',p.ts)..'  ·  позиций '..#p.rows)
   if imgui.SmallButton('Вещи этого тайника##daily'..i)then selectedPlace=p.key end
  end
 end
 local function goals(s,x,day)
  imgui.TextWrapped('Цели действуют до полуночи по местному времени Windows. Новые цели завтра можно задать отдельно. Доход считается только из подтверждённых начислений.')
  local definitions={{key='sa',title='Вирты',unit=' $',amount=x.total['$'],max=1e12},{key='vc',title='VC$',unit=' VC$',amount=x.total['VC$'],max=1e12},{key='item',title='Награды',unit='',amount=x.items,max=10000}}
  for _,d in ipairs(definitions)do
   local value=goalValue(s,day,d.key)
   goalCard(d.title,value,d.amount,d.unit)
   local input=T.input('daily-goal-'..d.key,'Цель: '..d.title,230)
   if imgui.Button('Задать##daily'..d.key)then
    local raw=input:gsub('%s+','')
    local n=raw:match('^%d+$') and tonumber(raw)
    if number(n,d.max) and n>0 then
     if type(s.goals[day])~='table'then s.goals[day]={} end
     s.goals[day][d.key]=n;T.clear('daily-goal-'..d.key);T.save()
     local days={}
     for k in pairs(s.goals)do if fromISO(k)then days[#days+1]=k else s.goals[k]=nil end end
     table.sort(days);for i=1,#days-16 do s.goals[days[i]]=nil end
     S.goalNote=nil
    else S.goalNote='Введи положительное целое число. Для наград максимум 10 000.' end
   end
   if value then
    imgui.SameLine()
    if imgui.SmallButton('Снять цель##daily'..d.key)then s.goals[day][d.key]=nil;T.save() end
   end
  end
  if S.goalNote then imgui.TextWrapped(S.goalNote) end
 end
 function S.open()
  opened[0]=true;tab=19;S.page='today'
 end
 function S.draw()
  local now=os.time()
  local day=os.date('%Y-%m-%d',now)
  local x,rows,s=summary(day,now,true)
  section('Статистика дня',os.date('%d.%m.%Y',now)..'  ·  /qs')
  if not x then imgui.TextWrapped('Статистика появится после входа за персонажа.');return end
  if imgui.Button('Доход##daily')then S.page='today' end
  imgui.SameLine()
  if imgui.Button('Цели##daily')then S.page='goals' end
  if imgui.GetContentRegionAvail().x>=450 then imgui.SameLine() end
  if imgui.Button('Сеты##daily')then S.page='sets' end
  imgui.SameLine()
  if imgui.Button('Тайники##daily')then S.page='stash' end
  imgui.Spacing()
  if S.page=='goals'then goals(s,x,day)
  elseif S.page=='sets'then drawSets()
  elseif S.page=='stash'then stash(s)
  else overview(x,rows,s,now,day) end
 end
end

do
 local D={};uiSkins.dailyReport=D
 local lastSec
 local function config()
  local s=uiSkins.toolsHub.state()
  if not s then return end
  if type(s.dailyTelegram)~='table'then s.dailyTelegram={}end
  return s.dailyTelegram
 end
 local function previousDay(now)
  local day=os.date('*t',now);day.day=day.day-1;day.hour=12;day.min=0;day.sec=0;day.isdst=nil
  return os.date('%Y-%m-%d',os.time(day))
 end
 function D.draw()
  local p=config();if not p then return end
  local route=telegram and telegram:dailyRoute()
  imgui.Spacing()
  imgui.TextWrapped('Итоги дня и недели в Telegram')
  if p.enabled and p.route==route and route then
   imgui.TextWrapped('Включено. Итог за вчера уходит в уже подключённый личный чат, когда Arizona запущена.')
   if imgui.SmallButton('Выключить итог дня##dailyTelegram')then
    telegram:dropDaily(route);p.enabled=false;uiSkins.toolsHub.save()
   end
  elseif route then
   imgui.TextWrapped('Отправляется только сводка дохода. Ничего не отправляется, пока не включишь.')
   if imgui.SmallButton('Включить итог в личный Telegram##dailyTelegram')then
    p.enabled=true;p.route=route;p.from=os.date('%Y-%m-%d');uiSkins.toolsHub.save()
   end
  else imgui.TextWrapped('Для сводки нужен личный Telegram, подключённый в разделе «Пейдей». Группы не используются.')end
  if p.last then imgui.TextDisabled('Последний итог в очереди: '..p.last)end
 end
 function D.tick()
  local now=os.time()
  if lastSec and now-lastSec<12 and now>=lastSec then return end
  lastSec=now
  local p=config()
  if not p or not p.enabled or not telegram or not telegram:canDaily(p.route)then return end
  local date=previousDay(now)
  if type(p.from)~='string'or date<p.from then return end
  local function queue(key,text)
   if type(text)~='string'or text==''or not telegram:canDaily(p.route)then return end
   local former=p[key];p[key]=date
   uiSkins.toolsHub.save()
   if not uiSkins.toolsHub.flush()or not telegram:queueDaily(p.route,text)then
    p[key]=former;uiSkins.toolsHub.save()
   end
  end
  if not p.last or date>p.last then queue('last',uiSkins.dailyStats.reportFor(date))end
  if os.date('*t',now).wday==2 and (not p.lastWeek or date>p.lastWeek) then
   queue('lastWeek',uiSkins.dailyStats.reportWeek(date))
  end
 end
end

-- Market Parser: keep only visible shop offers, locally and per server.
do
 local M={};uiSkins.marketParser=M
 local db,server,path,dirty,saveAt,shop,pending,lastTick,catalog,search,view,listCache,seen,note
 local smartOffers,smartLast,smartSearch,smartCache={},nil,nil,nil
 local smartSamples={}
 local cap=2097152
 local saleType={ [13]='sell',[28]='buy' }
 local function integer(x,lo,hi)
  local n=(type(x)=='number'or type(x)=='string')and tonumber(x)
  if n and n==math.floor(n)and n>=lo and n<=hi then return n end
 end
 local function mark()
  if not dirty then saveAt=os.time()+3 end
  dirty=true
 end
 function M.flush()
  if not dirty then return true end
  if path and writeJsonFile(path,db,cap)then dirty=false;return true end
  return false
 end
 local function key(r)
  return r.side..':'..r.id..':'..r.enchant..':'..r.currency..':'..(r.shop and ('s'..r.shop..':'..r.slot)or ('u'..r.price..':'..r.qty))
 end
 local function valid(r)
  return type(r)=='table' and (r.side=='buy'or r.side=='sell')and integer(r.id,1,2000000)and integer(r.enchant,-1,100)
   and integer(r.price,1,1e15)and integer(r.qty,0,10000000)and integer(r.ts,1577836800,4102444800)
   and (r.currency=='sa'or r.currency=='vc')and (not r.shop or integer(r.shop,1,2000000000))and integer(r.slot,0,5000)
 end
 local function bind()
  local id=uiSkins.toolsHub.serverId()
  if id==nil then pending=nil;shop=nil;return false end
  if server==id and db then return true end
  if not M.flush()then return false end
  local newPath=root..'/market_parser_v1_'..id..'.json'
  local raw=readJsonFile(newPath,cap)
  local new={version=1,sell=true,buy=true,rows={}}
  local index={}
  if type(raw)=='table'and raw.version==1 then
   new.sell=raw.sell~=false;new.buy=raw.buy~=false
   new.last=integer(raw.last,1577836800,4102444800)
   local x=raw.receipt
   if type(x)=='table'and (x.side=='sell'or x.side=='buy') and integer(x.at,1577836800,4102444800) and integer(x.read,0,400) and
      integer(x.accepted,0,400)and integer(x.added,0,400)and integer(x.changed,0,400)then new.receipt=x end
   for _,row in ipairs(type(raw.rows)=='table'and raw.rows or {})do
    if #new.rows>=6500 then break end
    if valid(row)then new.rows[#new.rows+1]=row;index[key(row)]=row end
   end
  end
  server=id;path=newPath;db=new;seen=index;pending=nil;shop=nil;listCache=nil;note=nil;smartOffers={};smartSamples={};smartLast=nil;smartCache=nil;M.smartVisible=false
  return true
 end
 local function fromCash(item,serverID)
  local usd=integer(item.unitPrice or item.pricePerUnit or item.price,1,1e15)
  local vc=integer(item.unitPriceVC or item.price_vc or item.priceVC,1,1e15)
  local cur=type(item.currency)=='string'and item.currency:lower()
  if cur=='vc'or cur=='vc$'then return vc or usd,'vc'end
  if cur=='sa'or cur=='$'or cur=='usd'then return usd,'sa'end
  if cur and cur~=''then return end
  if serverID==0 then
   if vc then return vc,'vc' end
   return usd,'vc'
  end
  if usd then return usd,'sa'end
  return vc,'vc'
 end
 function M.parse(item,side,shopID,serverID,now)
  if type(item)~='table' then return end
  local id=integer(item.item or item.itemId or item.item_id,1,2000000)
  local slot=integer(item.slot or item.slotId or item.slot_id,0,5000)
  local price,cur=fromCash(item,serverID)
  local ench=item.enchantment;if ench==nil then ench=item.enchant end;if ench==nil then ench=item.upgrade end
  if type(ench)=='string'then ench=ench:match('^%+?(%d+)$')end
  local qty=integer(item.amount or item.count or item.quantity,1,10000000)
  local explicitQty=item.amount or item.count or item.quantity
  if not id or not price or (explicitQty~=nil and qty==nil) or item.available==false then return end
  return {id=id,enchant=integer(ench,0,100)or -1,qty=qty or 0,price=price,currency=cur,slot=slot or 0,shop=shopID,ts=now,side=side}
 end
 local function name(id)
  if not catalog then catalog=readJsonFile(root..'/my-stuff-catalog-v1.json',1048576)or{} end
  local e=catalog[tostring(id)]
  return uiSkins.itemName(id)or (type(e)=='table'and type(e[1])=='string'and e[1])or 'Предмет ID '..id
 end
 local function identity(obj)
  return type(obj)=='table'and integer(obj.lavkaId or obj.lavkaUid or obj.shopId or obj.shopID or obj.storeId,1,2000000000)or nil
 end
 local function record(rows,side,shopID,now)
  if not db[side]or #rows>400 then return 0 end
   if side=='sell'then smartOffers={};smartLast=nil;smartCache=nil end
  local occurrences={}
  local found,added,changed=0,0,0
  for _,item in ipairs(rows)do
   local r=M.parse(item,side,shopID,server,now)
   if r then
    local explicit=(r.currency=='vc' and (item.unitPriceVC or (type(item.currency)=='string' and (item.currency:lower()=='vc'or item.currency:lower()=='vc$')and (item.unitPrice or item.pricePerUnit))))or(r.currency=='sa'and(item.unitPrice or item.pricePerUnit))
    if side=='sell'and tonumber(explicit)==r.price then
      if uiSkins.selectedTools then uiSkins.selectedTools.rememberMarket(server,r.id,r.enchant,r.currency,r.price,r.qty,r.shop,r.slot,now)end
      local q=item.quality or item.grade or item.qualityLevel
      if type(q)~='string' and type(q)~='number' then q=nil end
      r.smartQuality=q and tostring(q) or nil
      if r.qty>0 then
       smartOffers[#smartOffers+1]=r;smartLast=now;smartCache=nil
       if #smartOffers>400 then table.remove(smartOffers,1)end
       if r.shop then
        smartSamples[tostring(r.shop)..':'..r.id..':'..r.enchant..':'..r.currency..':'..tostring(r.smartQuality or '-')..':'..r.slot]=r
       end
      end
     end
    local k=key(r);local old=seen[k]
    if not occurrences[k]then
     occurrences[k]=true;found=found+1
     if not old then added=added+1
     elseif r.price~=old.price or r.qty~=old.qty then changed=changed+1 end
     if not old or r.price~=old.price or r.qty~=old.qty or now-old.ts>=600 then
      db.rows[#db.rows+1]=r;seen[k]=r
     end
    end
   end
  end
  db.receipt={side=side,at=now,read=#rows,accepted=found,added=added,changed=changed}
  while #db.rows>6500 do local v=table.remove(db.rows,1);local k=key(v);if seen[k]==v then seen[k]=nil end end
  db.last=now;listCache=nil;note=nil;mark()
  return found
 end
 local function payload(raw)
  if type(raw)~='string'or #raw>65500 then return end
  local event,tail=raw:match([[^%s*window%.executeEvent%(%s*['"]([%w%.]+)['"]%s*,%s*(.+)]])
  if event~='event.inventory.setLavkaVisible'and event~='event.inventory.playerInventory'and event~='event.arizonaRent.initializePropertyList'and event~='event.arizonaRent.initializeRentLimits'then return end
  local q=tail:sub(1,1);local j
  local body
  if q==string.char(96)or q=="'"or q=='"'then
   local escaped=false
   for i=2,#tail do local ch=tail:sub(i,i);if not escaped and ch==q then j=i;break end
    if not escaped and ch=='\\'then escaped=true else escaped=false end
   end
   if j then
    if q=='"'then local ok,v=pcall(decodeJson,tail:sub(1,j));if ok then body=v end
    else body=tail:sub(2,j-1)end
   end
  else body=tail:match('^(.-)%)%s*;?%s*$')end
  if type(body)~='string'then return end
  local ok,v=pcall(decodeJson,body)
  if ok and type(v)=='table'then return event,v end
  if ok and type(v)=='boolean'and event=='event.inventory.setLavkaVisible'then return event,{v}end
  if event=='event.inventory.setLavkaVisible'then
   local first=body:match('^%s*%[?%s*(%a+)[,%]%s]')
   if first=='true'or first=='false'then return event,{first=='true'}end
  end
 end
 function M.event(event,args,now)
  if not bind()or type(args)~='table'then return 0 end
  now=now or os.time()
  if event=='event.inventory.setLavkaVisible'then
   local visible=args[1]
   if visible==nil and type(args.visible)=='boolean'then visible=args.visible end
   if type(visible)=='table'then visible=visible.visible end
   if visible==false then shop=nil;pending=nil;M.smartVisible=false;return 0 end
   if visible~=true then return 0 end
   shop={at=now,id=identity(args)or identity(args[1])or identity(args[2])};smartOffers={};smartLast=nil;smartCache=nil;M.smartVisible=true
   local batches=pending;pending=nil
   local n=0
   for _,b in ipairs(batches or{})do
    if now>=b.ts and now-b.ts<=2 and(not shop.id or not b.id or shop.id==b.id)then
     n=n+record(b.items,b.side,b.id or shop.id,now)
    end
   end
   return n
  end
  if event~='event.inventory.playerInventory'or #args>128 then return 0 end
  if args.action then args={args}end
  local count=0
  for _,e in ipairs(args)do
   local d=type(e)=='table'and e.data
   local side=type(d)=='table'and saleType[tonumber(d.type)]
   if side and tonumber(e.action)==0 and db[side]and type(d.items)=='table'and #d.items<=400 then
    local sid=identity(d)or identity(e)
    if shop and now-shop.at<=12 and(not sid or not shop.id or sid==shop.id)then
     count=count+record(d.items,side,sid or shop.id,now)
    else
     if not pending or #pending>=10 or now-pending[1].ts>2 then pending={}end
     pending[#pending+1]={side=side,items=d.items,id=sid,ts=now}
    end
   end
  end
  return count
 end
 -- Personal inventory valuation uses only exact, independently observed variants.
 function M.inventoryBand(values)
  if type(values)~='table' then return end
  local v={}
  for _,n in ipairs(values)do if type(n)=='number'and n==n and n>0 and n<=1e12 then v[#v+1]=n end end
  if #v<3 then return end
  table.sort(v)
  local function quantile(a,p)
   local k=1+(#a-1)*p;local i=math.floor(k);return a[i]+(a[math.min(i+1,#a)]-a[i])*(k-i)
  end
  local mid=quantile(v,.5)
  local clean={}
  for _,n in ipairs(v)do if n>=mid/4 and n<=mid*4 then clean[#clean+1]=n end end
  if #clean<3 then return end
  local m=quantile(clean,.5)
  return math.floor(quantile(clean,.25)+.5),math.floor(m+.5),math.floor(quantile(clean,.75)+.5),#clean
 end
 -- Optional public read-only marketplace feed. Requests contain server and side only.
 local externalInventory={server=nil,rows={},requested=0,loading=false,status='Не обновлялось',generation=0}
 function M.externalInventoryParse(data,srv,now)
  if type(data)~='table'or type(data.listings)~='table'or #data.listings>30000 then return nil end
  local out={}
  local count=0
  for k,r in pairs(data.listings)do
   count=count+1
   if type(k)~='number'or k%1~=0 or k<1 or k>#data.listings or count>30000 then return nil end
   if type(r)=='table'and tonumber(r.serverId)==srv and r.side=='sell'and type(r.uuid)=='string'and #r.uuid<=80 and #r.uuid>0 and not r.uuid:find('[%c]')then
    local id=integer(r.item,1,2000000);local price=integer(r.price,1,1e12);local time=integer(r.ostime,1,4102444800);local qty=integer(r.count,1,10000000)
    local ench=r.enchant
    if type(ench)=='string'then ench=ench:match('^%+?(%d+)$')end
    ench=integer(ench,0,100)
    local quality=r.quality or r.grade or r.qualityLevel
    if quality~=nil then if (type(quality)=='string'or type(quality)=='number')and #tostring(quality)<=32 and not tostring(quality):find('[%c]')then quality=tostring(quality)else quality=false end end
    if id and price and time and qty and now>=time and now-time<=900 and quality~=false then
     local key=tostring(id);local a=out[key]or{};out[key]=a
     a[#a+1]={id=id,enchant=ench,quality=quality,shop=r.uuid,price=price,ts=time}
    end
   end
  end
  if count~=#data.listings then return nil end
  return out
 end
 function M.externalInventoryBand(rows,id,ench,quality,now,plain)
  if type(rows)~='table' then return end
  local by={}
  for _,r in ipairs(rows[tostring(id)]or{})do
   local exact=(r.enchant==ench or plain and ench==0 and r.enchant==nil) and r.quality==quality
   -- API has no guaranteed grade field. Unidentified grade allowed only for known resources.
   if exact and (quality~=nil or plain)and now>=r.ts and now-r.ts<=900 then
    local p=by[r.shop];if not p or p.ts<r.ts then by[r.shop]=r end
   end
  end
  local values,latest={},0
  for _,r in pairs(by)do values[#values+1]=r.price;latest=math.max(latest,r.ts)end
  local l,m,h,n=M.inventoryBand(values)
  if l then return {low=l,mid=m,high=h,at=latest,count=n,source='Arizona Market · '..n..' лавок',indicative=false}end
 end
 function M.inventoryExternalStatus(srv,now)
  if externalInventory.server~=srv then return 'API: не обновлялось'end
  if externalInventory.loading and now-externalInventory.requested>45 then externalInventory.loading=false;externalInventory.status='API не ответил за 45 сек.' end
  return externalInventory.status
 end
 function M.refreshInventoryExternal(srv,now)
  if not integer(srv,0,33)or type(downloadUrlToFile)~='function'then return false end
  if externalInventory.server~=srv then externalInventory={server=srv,rows={},requested=0,loading=false,status='Не обновлялось',generation=externalInventory.generation+1}end
  if externalInventory.loading and now-externalInventory.requested>45 then externalInventory.loading=false;externalInventory.status='API не ответил за 45 сек.'end
  if externalInventory.loading or now-externalInventory.requested<120 then return false end
  local e=externalInventory;e.generation=e.generation+1;local gen=e.generation
  e.requested=now;e.loading=true;e.status='API: загрузка предложений текущего сервера...'
  local file=root..'/inventory-market-'..srv..'-'..gen..'.download'
  local ok=pcall(downloadUrlToFile,'https://api.arizonamarket.fun/market?server='..srv..'&side=sell',file,function(_,status)
   if status~=moonloader.download_status.STATUSEX_ENDDOWNLOAD then return end
   local valid,rows=pcall(function()local data=readJsonFile(file,8388608);return M.externalInventoryParse(data,srv,os.time())end)
   os.remove(file)
   if externalInventory~=e or e.generation~=gen then return end
   e.loading=false
   if valid and rows and next(rows)then e.rows=rows;e.status='API: свежие предложения получены'
   elseif valid and rows then e.rows={};e.status='API: свежих предложений не найдено'
   else e.status='API недоступен или ответ не распознан. Использую местные данные.'end
  end)
  if not ok then e.loading=false;e.status='API: загрузка не запустилась'end
  return ok
 end
 function M.inventoryQuote(srv,id,ench,quality,currency,now,plain)
  if not bind()or srv~=server or not integer(id,1,2000000)or not integer(ench,0,100)or not (currency=='sa'or currency=='vc')then return end
  if externalInventory.server==srv and currency==(srv==0 and 'vc'or'sa')then local q=M.externalInventoryBand(externalInventory.rows,id,ench,quality,now,plain);if q then return q end end
  local sellers={}
  for _,r in pairs(smartSamples)do
   if r.shop and r.id==id and r.enchant==ench and r.smartQuality==quality and r.currency==currency and r.ts<=now and now-r.ts<=86400 then
    local p=sellers[r.shop];if not p or p.ts<r.ts then sellers[r.shop]=r end
   end
  end
  local values,latest={},0
  for _,r in pairs(sellers)do values[#values+1]=r.price;latest=math.max(latest,r.ts)end
  local low,mid,high,n=M.inventoryBand(values)
  if low then return {low=low,mid=mid,high=high,at=latest,source='Лавки: '..n..' продавцов',count=n,indicative=false}end
  -- Name-only pickup price is never used for skins, graded items or enhancements.
  if plain==true and ench==0 and quality==nil and uiSkins.pickupPrices and uiSkins.pickupPrices.smartQuote then
   local value,at=uiSkins.pickupPrices.smartQuote(srv,name(id),currency,now)
   if value and value>0 and value<=1e12 then return {low=math.max(1,math.floor(value*.9+.5)),mid=value,high=math.floor(value*1.1+.5),at=at,source='Пикап ЦР · ±10% ориентир',indicative=true}end
  end
 end
 function M.rentPayload(raw)
  if type(raw)~='string' or #raw>65500 or not raw:find('event.arizonaRent.',1,true)then return end
  local name,args=payload(jsonTextUtf8(raw))
  if name=='event.arizonaRent.initializePropertyList' or name=='event.arizonaRent.initializeRentLimits'then return name,args end
 end
 function M.inventoryPayload(raw)
  if type(raw)~='string'or #raw>65500 or not raw:find('playerInventory',1,true)then return end
  local event,args=payload(jsonTextUtf8(raw))
  if event=='event.inventory.playerInventory' and type(args)=='table'then return args end
 end
 function M.observe(raw)
  if type(raw)~='string'or (not raw:find('setLavkaVisible',1,true)and not raw:find('playerInventory',1,true))then return end
  if not raw:find('setLavkaVisible',1,true)and not raw:find('"type"%s*:%s*13%f[^%d]')and not raw:find('"type"%s*:%s*28%f[^%d]')and not raw:find('\\"type\\"',1,true)then return end
  local event,args=payload(jsonTextUtf8(raw))
  if event then return M.event(event,args)end
 end
 function M.aggregate(rows,now)
  local latest,groups={},{}
  for _,r in ipairs(rows)do
   if r.ts<=now and r.ts>=now-86400 then local k=key(r);local o=latest[k];if not o or o.ts<=r.ts then latest[k]=r end end
  end
  for _,r in pairs(latest)do
   local k=r.id..':'..r.enchant..':'..r.currency
   local g=groups[k]or{id=r.id,enchant=r.enchant,currency=r.currency,sell={n=0,sum=0,shops={},known=0},buy={n=0,sum=0,shops={},known=0},shops={},known=0}
   groups[k]=g
   local q=g[r.side]
   q.n=q.n+1;q.sum=q.sum+r.price;g.last=math.max(g.last or 0,r.ts)
   if r.shop and not q.shops[r.shop]then q.shops[r.shop]=true;q.known=q.known+1 end
   if r.shop and not g.shops[r.shop]then g.shops[r.shop]=true;g.known=g.known+1 end
   if not q.min or r.price<q.min then q.min=r.price end
   if not q.max or r.price>q.max then q.max=r.price end
  end
  local result={}
  for _,g in pairs(groups)do
   if g.sell.n>0 then g.sell.avg=g.sell.sum/g.sell.n end
   if g.buy.n>0 then g.buy.avg=g.buy.sum/g.buy.n end
   if g.sell.min and g.buy.max and g.enchant>=0 then g.profit=(g.buy.max-g.sell.min)/g.sell.min*100 end
   result[#result+1]=g
  end
  return result
 end
 local function aggregates(now)
  if listCache and now-listCache.at<10 then return listCache.rows end
  local rows=M.aggregate(db.rows,now)
  for _,v in ipairs(rows)do v.name=name(v.id)end
  listCache={at=now,rows=rows}
  return rows
 end
 function M.priceView(id)
  if not bind()or (id~=nil and id~=server)then return end
  local now=os.time()
  local cache=aggregates(now)
  if listCache and listCache.priceView then return listCache.priceView end
  local r={server=server,receipt=db.receipt,rows={},items=0}
  local used={}
  for _,x in ipairs(cache)do
   if not used[x.id]then used[x.id]=true;r.items=r.items+1 end
   x.key=priceFold(x.name)
   r.rows[#r.rows+1]=x
  end
  table.sort(r.rows,function(a,b)if a.key==b.key then return a.id<b.id end;return a.key<b.key end)
  listCache.priceView=r
  return r
 end
 local function label(v)
  return (v.name or name(v.id))..(v.enchant<0 and ' · заточка не указана'or(' · +'..v.enchant))
 end
 local function amount(p,c)return p and priceLabel(p,c)or '—'end
 local function when(t)return os.date('%d.%m.%Y %H:%M:%S',t)end
 local function row(title,detail)
  uiSkins.toolsHub.row(title,detail)
 end
  -- Read-only comparison of explicit visible unit prices; never sends game actions.
  function M.smartCompare(ask,reference)
   if type(ask)~='number'or type(reference)~='number'or ask<=0 or reference<=0 then return end
   local delta=ask-reference;local pct=delta/reference*100
   return delta,pct,pct>10 and 'ДОРОГО' or pct< -10 and 'ВЫГОДНО' or 'ПО РЫНКУ'
  end

  -- Manual, read-only transaction arithmetic; no game actions or purchase callbacks.
  function M.dealNumber(text,max)
   if type(text)~='string' then return nil end
   local digits=text:gsub(' ',''):gsub('\194\160',''):gsub('\226\128\175','')
   if #digits==0 or #digits>16 or not digits:match('^%d+$')then return nil end
   local num=tonumber(digits)
   if not num or num<1 or num>max or num~=math.floor(num) then return nil end
   return num
  end
  function M.dealMath(quantity,lotTotal,referenceUnit)
   local q=M.dealNumber(quantity,1000000)
   local total=M.dealNumber(lotTotal,1000000000000000)
   if not q then return nil,'Введи целое количество от 1 до 1 000 000.' end
   if not total then return nil,'Введи полную сумму из окна сделки (только цифры и пробелы).' end
   local v={qty=q,total=total,unit=total/q}
   local reference=tostring(referenceUnit or '')
   if reference:match('^%s*$') then return v end
   local ref=M.dealNumber(reference,1000000000000000)
   if not ref or ref*q>1000000000000000 then return nil,'Ориентир за штуку или общая сумма вне допустимого диапазона.' end
   v.expected=ref*q;v.delta=total-v.expected;v.percent=v.delta/v.expected*100;v.multiple=total/v.expected
   v.status=v.multiple>=2 and 'СТОП: СИЛЬНАЯ ПЕРЕПЛАТА' or v.percent>10 and 'ДОРОГО' or v.percent< -10 and 'ДЕШЕВЛЕ ОРИЕНТИРА' or 'ПО ОРИЕНТИРУ'
   return v
  end
  function M.lotTotals(qty,unit,reference)
   if type(qty)~='number' or qty~=qty or qty<1 or qty>1000000 or qty~=math.floor(qty) or type(unit)~='number' or unit~=unit or unit<=0 or unit*qty>1e15 then return nil end
   local result={qty=qty,total=unit*qty}
   if type(reference)=='number' and reference==reference and reference>0 and reference*qty<=1e15 then result.expected=reference*qty;result.delta=result.total-result.expected end
   return result
  end
  local function smartReference(r,now)
   local title=name(r.id)
   local pickup=uiSkins.pickupPrices
   -- Base catalogue average cannot prove upgraded or graded variants.
   if r.enchant<=0 and not r.smartQuality and pickup and pickup.smartQuote then
    local p,t=pickup.smartQuote(server,title,r.currency,now)
    if p then return p,t,'Пикап ЦР (ориентир по названию)'end
   end
   -- Independent sellers only, matching unit price, item, currency and attributes.
   if not r.shop or r.enchant<0 then return end
   local sellers={}
   for k,v in pairs(smartSamples)do
    if now-v.ts>86400 or now<v.ts then smartSamples[k]=nil
    elseif v.shop~=r.shop and v.id==r.id and v.enchant==r.enchant and v.currency==r.currency and v.smartQuality==r.smartQuality then
     local x=sellers[v.shop]
     if not x or x.ts<v.ts then sellers[v.shop]=v end
    end
   end
   local values,latest={},0
   for _,v in pairs(sellers)do values[#values+1]=v.price;latest=math.max(latest,v.ts)end
   if #values<3 then return end
   table.sort(values)
   local mid=math.floor((#values+1)/2)
   local median=#values%2==1 and values[mid] or (values[mid]+values[mid+1])/2
   return median,latest,'Медиана: '..#values..' других лавок (24 ч)'
  end
  local function smartRows()
   local now=os.time()
   if not bind() or not smartLast or now-smartLast>180 or now<smartLast then return {} end
   if smartCache and now-smartCache.at<3 then return smartCache.rows end
   local result={}
   for _,r in ipairs(smartOffers)do
    local average,at,source=smartReference(r,now)
    local delta,pct,status=M.smartCompare(r.price,average)
    result[#result+1]={r=r,title=name(r.id),average=average,at=at,source=source,delta=delta,pct=pct,status=status}
   end
   smartCache={at=now,rows=result}
   return result
  end
  local function smartColor(v)
   if v.status=='ДОРОГО'then return imgui.ImVec4(1,.40,.35,1)
   elseif v.status=='ВЫГОДНО'then return imgui.ImVec4(.30,.95,.60,1)
   else return imgui.ImVec4(.98,.81,.36,1)end
  end
  local function smartLine(v)
   imgui.TextWrapped(v.title..(v.r.enchant>0 and ' +'..v.r.enchant or ''))
   imgui.TextWrapped('Продавец: '..priceLabel(v.r.price,v.r.currency)..' / шт.')

   local lot=M.lotTotals(v.r.qty,v.r.price,v.average)
   if lot and lot.qty>1 then
    imgui.TextWrapped('ИТОГО ЗА '..lot.qty..' ШТ.: '..priceLabel(lot.total,v.r.currency))
    if lot.delta then imgui.TextWrapped((lot.delta>0 and 'Переплата за весь лот: 'or lot.delta<0 and 'Экономия за весь лот: 'or 'Разница за весь лот: ')..priceLabel(math.abs(lot.delta),v.r.currency))end
   end

   if v.average then
    imgui.TextWrapped('Ориентир: '..priceLabel(v.average,v.r.currency))
    local d=v.delta
    local wording=d>0 and 'Переплата: 'or d<0 and 'Экономия: 'or 'Разница: '
    imgui.TextColored(smartColor(v),v.status..' · '..wording..priceLabel(math.abs(d),v.r.currency)..string.format(' (%+.1f%%)',v.pct))
    imgui.TextDisabled(v.source..' · '..os.date('%d.%m %H:%M',v.at))
   else imgui.TextDisabled('Нет свежей сопоставимой цены')end
  end

  local function dealPanel()
   if imgui.Button((M.dealOpen and 'Свернуть' or 'Открыть')..' ПРОВЕРКУ СДЕЛКИ##brooksDeal',imgui.ImVec2(-1,38))then M.dealOpen=not M.dealOpen end
   if not M.dealOpen then return end
   if not M.dealBuffers then
    M.dealBuffers={qty=imgui.new.char[40](),total=imgui.new.char[48](),ref=imgui.new.char[48]()}
    ffi.copy(M.dealBuffers.qty,'1');M.dealCurrency='sa'
   end
   local b=M.dealBuffers;local width=math.max(150,math.min(420,imgui.GetContentRegionAvail().x))
   imgui.TextWrapped('Вручную перепиши итоговую сумму из окна сделки. Скрипт ничего не покупает и не подтверждает.')
   imgui.PushItemWidth(width)
   imgui.InputTextWithHint('Количество##brooksDealQty','Сколько предметов',b.qty,ffi.sizeof(b.qty))
   imgui.InputTextWithHint('Сумма сделки##brooksDealTotal','Полная сумма, не цена за штуку',b.total,ffi.sizeof(b.total))
   imgui.InputTextWithHint('Цена за штуку##brooksDealRef','Рыночный ориентир (необязательно)',b.ref,ffi.sizeof(b.ref))
   imgui.PopItemWidth()
   if imgui.Button('Валюта: '..(M.dealCurrency=='sa' and '$'or'VC$')..'##brooksDealCurrency')then M.dealCurrency=M.dealCurrency=='sa' and 'vc'or'sa' end
   imgui.SameLine();if imgui.Button('Сбросить##brooksDealReset')then ffi.fill(b.qty,ffi.sizeof(b.qty));ffi.fill(b.total,ffi.sizeof(b.total));ffi.fill(b.ref,ffi.sizeof(b.ref));ffi.copy(b.qty,'1') end
   local v,e=M.dealMath(ffi.string(b.qty),ffi.string(b.total),ffi.string(b.ref));local c=M.dealCurrency
   if not v then imgui.TextWrapped(e or 'Введите значения');imgui.Separator();return end
   imgui.TextWrapped('К ОПЛАТЕ ЗА ВСЁ: '..priceLabel(v.total,c)..' · '..tostring(v.qty)..' шт.')
   imgui.TextWrapped('За 1 штуку: '..(v.unit~=math.floor(v.unit) and '≈ ' or '')..priceLabel(v.unit,c))
   if v.expected then
    imgui.TextWrapped('Рыночный ориентир за всё: '..priceLabel(v.expected,c))
    local col=v.delta>0 and imgui.ImVec4(1,.38,.35,1)or imgui.ImVec4(.30,.92,.60,1)
    imgui.TextColored(col,v.status)
    imgui.TextWrapped((v.delta>0 and 'Переплата' or v.delta<0 and 'Экономия' or 'Разница')..': '..priceLabel(math.abs(v.delta),c)..string.format(' (%+.1f%%)',v.percent))
    if v.multiple>=2 then imgui.TextWrapped(string.format('Итоговая сумма в %.1f раза выше ориентира. Перепроверь цифры до подтверждения.',v.multiple))end
   else imgui.TextDisabled('Добавь ориентир за штуку для расчёта переплаты.')end
   imgui.Separator()
  end
  function M.smartDraw()
   dealPanel()
   if uiSkins.active()[1]~='trader'then section('Умный рынок','Открой лавку вручную. Сравниваются только явно указанные цены за единицу. Никаких покупок.')end
   local rows=smartRows()
   if not bind()then imgui.TextWrapped('Сначала войди на сервер.');return end
   imgui.TextWrapped('Сервер: '..(servers[server+1]or tostring(server))..' · Источник: цены ЦР или другие просмотренные лавки.')
   imgui.TextWrapped('Открой пикап средних цен и вручную пролистай нужные страницы, чтобы обновить ориентиры.')
   if #rows==0 then imgui.TextWrapped('Открой вкладку продажи в лавке. Пока нет распознанных цен за штуку.');return end
   smartSearch=smartSearch or imgui.new.char[256]()
   imgui.PushItemWidth(math.min(350,imgui.GetContentRegionAvail().x))
   imgui.InputTextWithHint('##smartName','Найти товар в последней лавке',smartSearch,ffi.sizeof(smartSearch));imgui.PopItemWidth()
   local q=priceFold(ffi.string(smartSearch))
    if uiSkins.active()[1]=='atlas' and cfg.themeMode=='dark'then
     local filtered={};local selected
     for _,v in ipairs(rows)do
      if priceFold(v.title):find(q,1,true)then
       local id=tostring(v.r.id)..':'..tostring(v.r.slot)
       filtered[#filtered+1]=v
       if M.atlasSelected==id then selected=v end
      end
     end
     selected=selected or filtered[1]
     if not selected then imgui.TextWrapped('Ничего не найдено');return end
     local w=math.max(120,imgui.GetContentRegionAvail().x-3)
     winterArt.atlasPriceCard('ПРЕДМЕТ',selected.title..(selected.r.enchant>0 and ' +'..selected.r.enchant or ''),w)
     local wide=w>=560;local cw=wide and math.floor((w-24)/3) or w
     local v=selected
     winterArt.atlasPriceCard('СРЕДНЯЯ ЦЕНА',v.average and priceLabel(v.average,v.r.currency)or'Нет данных',cw)
     if wide then imgui.SameLine()end
     winterArt.atlasPriceCard('ПРОДАВЕЦ',priceLabel(v.r.price,v.r.currency),cw)
     if wide then imgui.SameLine()end
     winterArt.atlasPriceCard(v.delta and (v.delta>0 and 'ПЕРЕПЛАТА'or'ЭКОНОМИЯ')or'РАЗНИЦА',v.delta and priceLabel(math.abs(v.delta),v.r.currency)or'—',cw,'orange')
     if v.average then
      winterArt.atlasPriceCard(v.source and 'СРАВНЕНИЕ' or 'ОРИЕНТИР',v.status..string.format('   %+.1f%%',v.pct),w,v.delta>0 and 'red'or'orange')
      imgui.TextWrapped(v.source..' · '..os.date('%d.%m %H:%M',v.at)..' · за 1 шт.')
      local lot=M.lotTotals(v.r.qty,v.r.price,v.average);if lot and lot.qty>1 then imgui.TextWrapped('ИТОГО ЗА '..lot.qty..' ШТ.: '..priceLabel(lot.total,v.r.currency));if lot.delta then imgui.TextWrapped((lot.delta>0 and 'Переплата за лот: 'or 'Экономия за лот: ')..priceLabel(math.abs(lot.delta),v.r.currency))end end
     else imgui.TextWrapped('Нет сопоставимой свежей цены. Обнови средние цены на ЦР.')end
     imgui.Spacing();imgui.TextColored(accent,'ТОВАРЫ ПОСЛЕДНЕЙ ЛАВКИ · '..#filtered)
     for i,item in ipairs(filtered)do
      local id=tostring(item.r.id)..':'..tostring(item.r.slot)
      local label=item.title..'   /   '..priceLabel(item.r.price,item.r.currency)..'##atlasOffer'..i
      if imgui.Button((item==selected and '>  'or'')..label,imgui.ImVec2(w,36))then M.atlasSelected=id end
     end
     return
    end
         if uiSkins.active()[1]=='trader' and cfg.themeMode=='dark'then
      imgui.Columns(5,'##traderSmart',false)
      for _,title in ipairs({'Предмет','Кол-во','Продавец / шт.','Ориентир','Разница'})do imgui.TextWrapped(title);imgui.NextColumn()end
      imgui.Separator()
      for _,v in ipairs(rows)do if priceFold(v.title):find(q,1,true)then
       imgui.TextWrapped(v.title..(v.r.enchant>0 and ' +'..v.r.enchant or ''));imgui.NextColumn()
       imgui.Text(tostring(v.r.qty));imgui.NextColumn()
       imgui.TextWrapped(priceLabel(v.r.price,v.r.currency));local lot=M.lotTotals(v.r.qty,v.r.price,v.average);if lot and lot.qty>1 then imgui.TextWrapped('Итого: '..priceLabel(lot.total,v.r.currency))end;imgui.NextColumn()
       imgui.TextWrapped(v.average and priceLabel(v.average,v.r.currency)or'—');if v.at then imgui.TextDisabled(os.date('%d.%m %H:%M',v.at))end;imgui.NextColumn()
       if v.pct then imgui.TextColored(smartColor(v),string.format('%+.1f%%',v.pct));imgui.TextWrapped(v.status)else imgui.TextDisabled('Нет данных')end
       imgui.NextColumn();imgui.Separator()
      end end
      imgui.Columns(1);return
     end
     for _,v in ipairs(rows)do if priceFold(v.title):find(q,1,true)then imgui.Separator();smartLine(v)end end
  end
  imgui.OnFrame(function()
   return not opened[0] and M.smartVisible==true and smartLast~=nil and os.time()-smartLast<=120 and os.time()>=smartLast and #smartOffers>0
  end,function()
   local rows=smartRows();if #rows==0 then return end
   local sw,sh=getScreenResolution()
   local V=imgui.ImVec2;local F=imgui.WindowFlags
   local width=math.min(320,sw*.32)
   imgui.SetNextWindowPos(V(sw-width-12,math.max(40,sh*.15)),imgui.Cond.Always)
   imgui.SetNextWindowSize(V(width,0),imgui.Cond.Always)
   if imgui.Begin('Умный рынок###ShevaSmartMarket',nil,F.NoInputs+F.NoMove+F.NoResize+F.NoFocusOnAppearing+F.NoSavedSettings+F.NoCollapse)then
    local shown=0
    for _,v in ipairs(rows)do
     if v.average and shown<3 then smartLine(v);imgui.Separator();shown=shown+1 end
    end
    if shown==0 then imgui.TextWrapped('Нет свежих сравнимых цен. Открой пикап ЦР.')end
    imgui.TextDisabled('Все товары: /brooks → Умный рынок')
   end
   imgui.End()
  end)
  function M.open()tab=20;opened[0]=true end
 function M.tick()
  local now=os.time()
  if lastTick==now then return end;lastTick=now
  if dirty and now>=saveAt and not M.flush()then saveAt=now+6;note='Не удалось записать базу. Повторю.'end
  if pending and now-pending[1].ts>2 then pending=nil end
  if shop and now-shop.at>12 then shop=nil end
 end
 function M.draw()
  section('Сканер лавок','Открой лавку как обычно: цены из видимых вкладок сохраняются автоматически.')
  if not bind()then imgui.TextWrapped('Войди на игровой сервер. Данные разных серверов не смешиваются.');return end
  imgui.TextWrapped('Сервер: '..servers[server+1]..' · Последний скан: '..(db.last and when(db.last)or'пока не было'))
  if note then imgui.TextWrapped(note)end
  local receipt=db.receipt
  if receipt then
   local side=receipt.side=='sell'and'продажа'or'скупка'
   imgui.TextWrapped('Источник: открытая лавка · '..side..' · проверено строк: '..receipt.read..' · прочитано цен: '..receipt.accepted..' · добавлено: '..receipt.added..' · изменено: '..receipt.changed)
  end
  if imgui.Button('Скан продажи: '..(db.sell and 'вкл.'or'выкл.')..'##mpSell')then db.sell=not db.sell;mark()end
  imgui.SameLine()
  if imgui.Button('Скан скупки: '..(db.buy and 'вкл.'or'выкл.')..'##mpBuy')then db.buy=not db.buy;mark()end
  imgui.Spacing()
  for i,text in ipairs({'Средние','Сравнение','Популярные','История'})do
   if i>1 then imgui.SameLine()end
   if imgui.SmallButton(text..'##mp'..i)then view=i end
  end
  view=view or 1
  search=search or imgui.new.char[256]()
  imgui.PushItemWidth(math.max(80,math.min(390,imgui.GetContentRegionAvail().x)))
  imgui.InputTextWithHint('##mpSearch','Название предмета',search,ffi.sizeof(search));imgui.PopItemWidth()
  local q=priceFold(ffi.string(search))
  local n=0
  if view==4 then
   for i=#db.rows,1,-1 do
    local r=db.rows[i]
    local t=label(r)
    if priceFold(t):find(q,1,true)then
     row(t,(r.side=='sell'and'Лавка продаёт: 'or'Лавка скупает: ')..amount(r.price,r.currency)..' · '..when(r.ts)..(r.shop and (' · лавка №'..r.shop)or''))
     n=n+1;if n>=65 then break end
    end
   end
  else
   if view==2 then imgui.TextWrapped('Профит до комиссии, не гарантия сделки. Без известной заточки процент не рассчитывается.')
   elseif view==3 then imgui.TextWrapped('Рейтинг по числу разных опознанных лавок. Номера неизвестных лавок не выдумываются.')
   else imgui.TextWrapped('Среднее из последних найденных предложений за 24 часа. Продажа и скупка считаются отдельно.')end
   local rows=aggregates(os.time())
   table.sort(rows,function(a,b)
    if view==2 and a.profit~=b.profit then return (a.profit or -math.huge)>(b.profit or -math.huge)end
    if view==3 and a.known~=b.known then return a.known>b.known end
    if a.name==b.name then if a.id==b.id then return a.enchant<b.enchant end;return a.id<b.id end
    return a.name<b.name
   end)
   for _,r in ipairs(rows)do
    if priceFold(label(r)):find(q,1,true)and(view~=2 or r.sell.min and r.buy.max)then
     if view==2 then
      row(label(r),'Купить от '..amount(r.sell.min,r.currency)..' · продать до '..amount(r.buy.max,r.currency)..'\n'..(r.profit and string.format('Разница: %+.1f%%',r.profit)or'Разница не определена'))
     else
      row(label(r),'Продажа: '..amount(r.sell.avg,r.currency)..' · '..r.sell.known..' лавок с ID\nСкупка: '..amount(r.buy.avg,r.currency)..' · '..r.buy.known..' лавок с ID')
     end
     n=n+1;if n>=65 then break end
    end
   end
  end
  if n==0 then imgui.TextWrapped('Пока нет подходящих записей. Открой нужную вкладку в реальной лавке, затем вернись сюда.')end
  if n>=65 then imgui.TextDisabled('Показано 65 строк. Уточни запрос.')end
 end
end

-- Arizona's native Central Market price window. Read and page only the visible list.
do
 local K={};uiSkins.pickupPrices=K
 local ID,MAX_PAGES,MAX_ITEMS,CAP=15073,260,14000,3145728
 local S,server,path,db,dirty,view,notice,keyRelease,blocked,visit,refreshAt,refreshServer
 local function clean(raw)
  if type(raw)~='string'then return ''end
  local v=jsonTextUtf8(raw)
  return (v:gsub('{%x%x%x%x%x%x%x%x}',''):gsub('{%x%x%x%x%x%x}',''):gsub('\194\160',' '):gsub('\r',''))
 end
 local function trim(x)return (x:match('^%s*(.-)%s*$'))end
 local function call(fn,...)
  if type(fn)~='function'then return end
  local ok,a=pcall(fn,...)
  if ok then return a end
 end
 local function millis()
  return call(getGameTimer)or os.clock()*1000
 end
 local function matchTitle(id,title)
  if id~=ID then return false end
  local s=priceFold(trim(clean(title)))
  return s:find('^средняя цена товаров при продаже')~=nil
 end
 K.matchTitle=matchTitle
 local function money(raw)
  local v=trim(raw)
  if not v:match('^%d[%d %.,]*$')or not v:match('%d$')then return end
  local separator=v:match('[ %.,]')
  if separator then
   if v:gsub('%d',''):gsub('%'..separator,'')~=''then return end
   local n=0
   for a in v:gmatch('%d+')do n=n+1;if n==1 and #a>3 or n>1 and #a~=3 then return end end
   if n<2 then return end
  end
  local p=tonumber((v:gsub('%D','')))
  if p and p>0 and p<=1e15 then return p end
 end
 function K.parse(style,raw)
  local rows,nextRow,n={},nil,0
  local ord=-1
  local fp={}
  if type(raw)~='string'or #raw>65536 or (style~=4 and style~=5 and style~=2)then return rows,nil,'' end
  for line in clean(raw):gmatch('[^\n]+')do
   ord=ord+1
   local a,b=line:match('^([^\t]+)\t(.*)$')
   local first=trim(a or line)
   if priceFold(first)=='следующая страница'then
    local idx=ord-(style==5 and 1 or 0)
    if idx>=0 and idx<500 then if nextRow~=nil then nextRow=-2 else nextRow=idx end end
   end
   if a and b and #first>=2 and #first<=210 and not first:find('[%c{}]')then
    local tag,value=trim(b):match('^(:CASHV?:)%s*(.+)$')
    local p=tag and money(value)
    if p then
     n=n+1
     local curr=tag==':CASHV:'and'vc'or'sa'
     rows[#rows+1]={name=first,k=priceFold(first)..'|'..curr,currency=curr,value=p}
     fp[#fp+1]=rows[#rows].k..'='..string.format('%.0f',p)
    end
   end
  end
  return rows,nextRow,table.concat(fp,'\n')
 end
 local function release()
  if keyRelease then pcall(setVirtualKeyDown,13,false);keyRelease=nil end
 end
 local function save()
  if not dirty then return true end
  if path and writeJsonFile(path,db,CAP)then dirty=false;return true end
  return false
 end
 local function bind()
  local current=uiSkins.toolsHub.serverId()
  if current==nil then return end
  if current==server and db then return true end
  if not save()then return end
  S=nil;visit=nil;release();server=current
  path=root..'/central_pickup_v1_'..current..'.json'
  local old=readJsonFile(path,CAP)
  db={version=1,map={},count=0}
  if type(old)=='table'and old.version==1 and type(old.map)=='table'then
   for k,r in pairs(old.map)do
    if type(k)=='string'and type(r)=='table'and type(r.name)=='string'and #r.name<=210 and not r.name:find('[%c]')and
       (r.currency=='sa'or r.currency=='vc')and k==priceFold(r.name)..'|'..r.currency and type(r.min)=='number'and
       type(r.max)=='number'and r.min>0 and r.max>=r.min and r.max<=1e15 and type(r.ts)=='number'and
       r.ts>=1577836800 and r.ts<=4102444800 and db.count<MAX_ITEMS then
     db.map[k]=r;db.count=db.count+1
    end
   end
   local q=old.receipt
   if type(q)=='table'and type(q.at)=='number'and q.at>=1577836800 and q.at<=4102444800 and
      type(q.read)=='number'and type(q.items)=='number'and type(q.added)=='number'and type(q.changed)=='number'and
      type(q.pages)=='number'and type(q.reason)=='string'and #q.reason<180 then db.receipt=q end
  end
  view=nil
  return true
 end
 local function commit(reason,complete,silent)
  local w=S;S=nil
  if not w then return end
  release()
  local read,added,changed,items=0,0,0,0
  local names={}
  local now=os.time()
  for _,r in pairs(w.data)do
   local old=db.map[r.k]
   if old or db.count<MAX_ITEMS then
    read=read+1
    if not names[r.name]then names[r.name]=true;items=items+1 end
    if not old then added=added+1;db.count=db.count+1
    elseif old.min~=r.min or old.max~=r.max then changed=changed+1 end
    db.map[r.k]={name=r.name,currency=r.currency,min=r.min,max=r.max,ts=now}
   end
  end
  if read>0 then
   db.receipt={at=now,read=read,items=items,scanRows=w.lines,pages=w.pages,added=added,changed=changed,complete=complete==true,reason=reason}
   view=nil;dirty=true
   local stored=save()
   notice=stored and nil or 'Не получилось сохранить на диск. Цены пока видны в памяти.'
   if not silent then
    boot:chat(('Пикап ЦР: %s · страниц %d · предметов %d · новых %d · изменений %d'):format(stored and (complete and 'цены сохранены' or 'сохранена прочитанная часть') or'запись на диск не удалась',w.pages,items,added,changed))
   end
  else
   notice='Окно пикапа распознано, но читаемых цен нет.'
  end
 end
 -- On manual opening, read every row delivered in that page. Public archives are refreshed separately.
 -- No clicks, game dialog responses, input injection or hidden page requests.
 local function publicRefresh(now)
  if refreshServer==server and refreshAt and now-refreshAt<120 then return end
  refreshAt,refreshServer=now,server
  local P=uiSkins.avgMarket
  if P then P.source='pickup' end
  if priceArchive and type(priceArchive.open)=='function'and not priceArchive.loading then
   pcall(priceArchive.open,priceArchive,server,priceArchive.server==server)
  end
  local market=uiSkins.marketParser
  if market and type(market.refreshInventoryExternal)=='function'then pcall(market.refreshInventoryExternal,server,now)end
 end
 function K.observe(id,style,title,b1,raw)
  if not matchTitle(id,title)then visit=nil;blocked=nil;return end
  if not bind()then return end
  local now=millis()
  local rows,nextRow,fp=K.parse(style,raw)
  if #rows==0 then notice='Окно пикапа распознано, но читаемых цен нет.';return end
  if not visit or now<visit.last or now-visit.last>150000 or visit.ownerServer~=server then visit={started=now,pages=0,data={},seen={},lines=0,ownerServer=server,last=now}end
  local w=visit;w.last=now
  publicRefresh(os.time())
  if w.seen[fp]then return end
  if w.pages>=MAX_PAGES then return end
  w.seen[fp]=true;w.pages=w.pages+1;w.lines=w.lines+#rows
  for _,r in ipairs(rows)do
   local x=w.data[r.k]
   if not x then w.data[r.k]={name=r.name,k=r.k,currency=r.currency,min=r.value,max=r.value}
   else x.min=math.min(x.min,r.value);x.max=math.max(x.max,r.value)end
  end
  S=w
  local last=nextRow==nil
  commit(last and 'Достигнута последняя открытая страница. Сохранены все прочитанные строки.'or'Открытые страницы сохранены автоматически. Архив других опубликованных цен загружается отдельно.',false,w.pages>1)
  if last then visit=nil end
 end
 function K.cancel()visit=nil;release()end
 function K.tick()
  if visit then
   local now=millis()
   if uiSkins.toolsHub.serverId()~=server or now<visit.last or now-visit.last>150000 then visit=nil end
  end
 end
 function K.flush()
  if S then commit('Игра закрылась до конца просмотра.',false,true)end
  release()
  return save()
 end
 function K.smartQuote(id,title,currency,now)
   if not bind()or server~=id or type(title)~='string'then return end
   local r=db.map[priceFold(title)..'|'..currency]
   if r and now>=r.ts and now-r.ts<=86400 and r.min==r.max then return r.min,r.ts end
  end
  function K.hasRows(id)
  return bind()and server==id and db.count>0
 end
 function K.draw(id)
  if not bind()or server~=id then imgui.TextWrapped('Жду вход на игровой сервер.');return end
  imgui.TextWrapped('Пикап ЦР: открытые игровые страницы читаются автоматически. С остальных предметов отдельная цена из публичного архива, не цена пикапа.')
  if notice then imgui.TextWrapped(notice)end
  local q=db.receipt
  if q then imgui.TextWrapped('ЦР · прочитано страниц '..q.pages..' · предметов '..q.items..' · '..os.date('%d.%m %H:%M:%S',q.at))end
  local archive=priceArchive and priceArchive.server==id and priceArchive.rows or nil
  if priceArchive and priceArchive.loading then imgui.TextDisabled('Загружаю опубликованные рыночные цены…')end
  imgui.TextWrapped('Пикап: '..db.count..' цен. Публичный архив: '..(archive and #archive or 0)..' предметов. Источники не смешиваются.')
  K.find=K.find or imgui.new.char[256]()
  imgui.PushItemWidth(math.max(120,math.min(440,imgui.GetContentRegionAvail().x)))
  imgui.InputTextWithHint('##centralPickupSearch','Найти предмет',K.find,ffi.sizeof(K.find));imgui.PopItemWidth()
  local term=priceFold(ffi.string(K.find))
  if not view or view.term~=term or view.archive~=archive or view.archiveCount~=(archive and #archive or 0) then
   view={term=term,rows={},archive=archive,archiveCount=archive and #archive or 0};local pickupNames={}
   for k,r in pairs(db.map)do
    pickupNames[priceFold(r.name)]=true
    if k:find(term,1,true)then view.rows[#view.rows+1]={label=r.name,from='pickup',row=r}end
   end
   for _,r in ipairs(archive or{})do if not pickupNames[priceFold(r.name)]and priceFold(r.name):find(term,1,true)then view.rows[#view.rows+1]={label=r.name,from='archive',row=r}end end
   table.sort(view.rows,function(a,b)if a.label==b.label then return a.from<b.from end;return a.label<b.label end)
  end
  imgui.TextDisabled('Найдено '..#view.rows..' · прокрутка колесом мыши')
  local h=50;local V=imgui.ImVec2;local C=imgui.ImVec4
  local w=math.max(100,imgui.GetContentRegionAvail().x-2)
  local p=imgui.GetCursorScreenPos();local wp=imgui.GetWindowPos();local wh=imgui.GetWindowSize().y
  local first=math.max(1,math.min(#view.rows+1,math.floor((wp.y-p.y)/h)+1))
  local last=math.min(#view.rows,math.ceil((wp.y+wh-p.y)/h)+1)
  last=math.max(first-1,last)
  imgui.PushStyleVarVec2(imgui.StyleVar.ItemSpacing,V(0,0))
  if first>1 then imgui.Dummy(V(w,(first-1)*h))end
  local curr=id==0 and 'vc'or'sa'
  for i=first,last do
   local v=view.rows[i];local r=v.row;local text
   if v.from=='pickup'then text='ЦР · '..priceLabel(r.min,r.currency)..(r.max~=r.min and' – '..priceLabel(r.max,r.currency)or'')..' · '..os.date('%d.%m %H:%M',r.ts)
   else text='Архив, не пикап · '..(r.sell and ('Прод. '..priceLabel(r.sell.price,curr)..' ('..r.sell.date..')')or'Прод. —')..' · '..(r.buy and ('Скуп. '..priceLabel(r.buy.price,curr)..' ('..r.buy.date..')')or'Скуп. —')end
   local q=imgui.GetCursorScreenPos();local d=imgui.GetWindowDrawList()
   d:AddRectFilled(q,V(q.x+w,q.y+h-3),imgui.GetColorU32Vec4(C(.08,.15,.21,.96)),6)
   d:AddText(V(q.x+8,q.y+5),imgui.GetColorU32Vec4(C(.91,.97,1,1)),v.label)
   d:AddText(V(q.x+8,q.y+26),imgui.GetColorU32Vec4(v.from=='pickup'and C(.37,.94,.68,1)or C(.66,.76,.91,1)),text)
   imgui.Dummy(V(w,h))
  end
  if last<#view.rows then imgui.Dummy(V(w,(#view.rows-last)*h))end
  imgui.PopStyleVar()
 end
end

-- Selected BROOKS Helper features #02 and #04.
do
 uiSkins.selectedTools=uiSkins.selectedTools or {}
 local S,T=uiSkins.selectedTools,uiSkins.toolsHub
 local currencies={sa='$',vc='VC$'}
 local function digit(text,max)
  if type(text)~='string' then return end
  local raw=text:match('^%s*(.-)%s*$'):gsub('\194\160',' '):gsub('\226\128\175',' ')
  if not raw:match('^%d[%d .]*%d$')and not raw:match('^%d$')then return end
  if raw:find('[ .]')then
   local sep=raw:find(' ',1,true)and ' 'or '.'
   local rule=sep==' 'and ' 'or '%.'
   if sep==' 'and raw:find('.',1,true)then return end
   local head,rest=raw:match('^(%d+)'..rule..'(.*)$')
   if not head or #head>3 then return end
   while #rest>0 do
    if not rest:match('^%d%d%d')then return end
    if #rest==3 then break end
    if rest:sub(4,4)~=sep then return end
    rest=rest:sub(5)
   end
   if #rest~=3 then return end
   raw=raw:gsub('[ .]','')
  end
  local v=tonumber(raw)
  if v and v>=1 and v<=max then return v end
 end
 local function int(n,lo,hi)return type(n)=='number'and n>=lo and n<=hi and n%1==0 end
 function S.pack(total,qty)
  local n,q=digit(total,1000000000000),digit(qty,10000000)
  if n and q then return {total=n,qty=q}end
 end
 -- Compare exact rational prices without multiplying two large integers.
 function S.comparePacks(a,b)
  if not a or not b then return end
  local n,d,m,e=a.total,a.qty,b.total,b.qty;local sign=1
  while true do
   local q,r=math.floor(n/d),math.floor(m/e)
   if q~=r then return (q<r and -1 or 1)*sign end
   local x,y=n-q*d,m-r*e
   if x==0 or y==0 then return (x==y and 0 or(x==0 and -1 or 1))*sign end
   n,d,m,e=d,x,e,y;sign=-sign
  end
 end
 local function pretty(n)
  local s=string.format('%.4f',n):gsub('0+$',''):gsub('%.$','')
  local whole,frac=s:match('^(%d+)%.?(%d*)$')
  if not whole then return s end
  if n>0 and tonumber(s)==0 then return '< 0,0001'end
  return whole:reverse():gsub('(%d%d%d)','%1 '):reverse():gsub('^ ','')..(#frac>0 and ','..frac or '')
 end
 local seenMarket={}
 function S.rememberMarket(server,id,enchant,currency,unit,qty,shop,slot,at)
  if not int(server,0,1000)or not int(id,1,2000000)or not int(enchant,-1,100)or not currencies[currency]or
    not int(unit,1,1000000000000)or not int(qty,1,10000000)or not int(at,1,4102444800)or unit>1000000000000/qty then return end
  if S.marketServer~=server then seenMarket={};S.marketServer=server;S.marketA=nil;S.marketB=nil end
  for i=#seenMarket,1,-1 do
   local r=seenMarket[i]
   if r.id==id and r.enchant==enchant and r.currency==currency and r.shop==shop and r.slot==slot and
      (shop~=nil or r.unit==unit and r.qty==qty)then table.remove(seenMarket,i)end
  end
  local r={id=id,enchant=enchant,currency=currency,unit=unit,qty=qty,total=unit*qty,shop=shop,slot=slot,at=at}
  table.insert(seenMarket,1,r)
  if #seenMarket>50 then table.remove(seenMarket)end
 end
 local function live(r,now)
  return r and now>=r.at and now-r.at<=1800
 end
 local function compareDraw(a,b,currency)
  if a then T.row('Предложение А',pretty(a.total/a.qty)..' '..currency..' за 1 шт. · '..pretty(a.qty)..' шт.')end
  if b then T.row('Предложение Б',pretty(b.total/b.qty)..' '..currency..' за 1 шт. · '..pretty(b.qty)..' шт.')end
  local result=S.comparePacks(a,b)
  if result==nil then return end
  if result==0 then T.row('Одинаковая цена за штуку','Смотри, сколько штук действительно нужно.');return end
  local low,high=a,b
  if result>0 then low,high=b,a end
  local ratio=100*(1-(low.total/low.qty)/(high.total/high.qty))
  local gain=ratio<0.1 and 'меньше 0,1%' or string.format('%.1f',ratio):gsub('%.',',')..'%'
  T.row(result<0 and 'А дешевле за штуку' or 'Б дешевле за штуку','На '..gain..' относительно более дорогого предложения.')
 end
 function S.priceDraw()
  local state=T.state();if not state then return end
  imgui.TextWrapped('Сравнивай одинаковые предметы в одной валюте. Хелпер ничего не покупает.')
  if S.priceMode~='market'then
   if imgui.SmallButton('Ввести вручную##pack_manual_selected')then S.priceMode='manual'end
   imgui.SameLine();if imgui.SmallButton('Недавние лавки##pack_market')then S.priceMode='market'end
  else
   if imgui.SmallButton('Ввести вручную##pack_manual')then S.priceMode='manual'end
   imgui.SameLine();imgui.SmallButton('Недавние лавки##pack_market_selected')
  end
  if S.priceMode=='market'then
   local server=T.serverId();local now=os.time()
   if not server or server~=S.marketServer then
    S.marketA,S.marketB=nil,nil
    imgui.TextWrapped('Нет свежих позиций с указанной ценой за штуку. Открой лавку с включённым сканером продаж или введи данные вручную.')
    return
   end
   if not live(S.marketA,now)then S.marketA=nil end
   if not live(S.marketB,now)then S.marketB=nil end
   for _,v in ipairs({{'А',S.marketA},{'Б',S.marketB}})do
    if v[2]then imgui.TextWrapped(v[1]..': '..uiSkins.resolveItems(':item'..v[2].id..':')..' · '..pretty(v[2].unit)..' '..currencies[v[2].currency]..' / шт.')end
   end
   local a,b=S.marketA,S.marketB
   if a and b then
    if a.id==b.id and a.enchant==b.enchant and a.currency==b.currency and a.enchant>=0 then compareDraw(a,b,currencies[a.currency])
    else imgui.TextWrapped('Нужны одинаковый предмет, известная одинаковая заточка и одна валюта. Для предложений без видимой заточки используй ручное сравнение.')end
   end
   imgui.Separator()
   imgui.TextWrapped('До 30 минут после открытия лавки. Это сохранённые цены; наличие и цену проверь перед покупкой.')
   local q=priceFold(T.input('packSearch','Название предмета или ID'))
   local shown=0
   for i,r in ipairs(seenMarket)do
    local name=uiSkins.resolveItems(':item'..r.id..':')
    if live(r,now)and(q==''or priceFold(name):find(q,1,true)or tostring(r.id)==q)then
     local ench=r.enchant>=0 and ' · +'..r.enchant or ' · заточка не указана'
     T.row(name,pretty(r.unit)..' '..currencies[r.currency]..' / шт. · в наличии '..pretty(r.qty)..' шт.'..ench..' · '..os.date('%H:%M',r.at),name)
     if imgui.SmallButton('Поставить в А##pack_a'..i)then S.marketA=r end
     imgui.SameLine();if imgui.SmallButton('Поставить в Б##pack_b'..i)then S.marketB=r end
     shown=shown+1;if shown>=20 then break end
    end
   end
   if shown==0 then imgui.TextWrapped('Подходящих позиций нет. Можно ввести обе цены вручную.')end
   return
  end
  local currency=S.packCurrency or (T.quoteCurrency()=='VC$'and 'vc'or'sa')
  if imgui.SmallButton((currency=='sa'and '✓ 'or '')..'$##packUSD')then S.packCurrency='sa';currency='sa'end
  imgui.SameLine();if imgui.SmallButton((currency=='vc'and '✓ 'or '')..'VC$##packVC')then S.packCurrency='vc';currency='vc'end
  imgui.TextWrapped('А: цена всей пачки и количество')
  local aTotal=T.input('packATotal','Например, 15 000',230)
  local aQty=T.input('packAQty','Например, 10',230)
  imgui.TextWrapped('Б: цена всей пачки и количество')
  local bTotal=T.input('packBTotal','Например, 32 500',230)
  local bQty=T.input('packBQty','Например, 25',230)
  local a,b=S.pack(aTotal,aQty),S.pack(bTotal,bQty)
  if not a or not b then imgui.TextWrapped('Введи цену и количество целыми числами для обеих пачек.')end
  compareDraw(a,b,currencies[currency])
 end

 local function location(n,limit)return type(n)=='number'and math.abs(n)<=limit end
 local function point(x,y,z)return location(x,10000)and location(y,10000)and location(z,5000)end
 local function placeLabel(s)
  if type(s)~='string'then return end
  s=s:gsub('[%c%%#]',' '):gsub('%s+',' '):match('^%s*(.-)%s*$')
  if s~=''and #s<=96 then return s end
 end
 local function nativeReady()
  if type(PLAYER_PED)~='number'and type(PLAYER_PED)~='cdata'then return false end
  if type(doesCharExist)=='function'then local ok,exists=pcall(doesCharExist,PLAYER_PED);if not ok or not exists then return false end end
  if type(isCharDead)=='function'then local ok,dead=pcall(isCharDead,PLAYER_PED);if not ok or dead then return false end end
  return true
 end
 local function exterior()
  if type(getActiveInterior)~='function'then return false end
  local ok,id=pcall(getActiveInterior)
  return ok and id==0
 end
 function S.releaseMarker()
  if not S.mapHandle then return true end
  if type(removeBlip)~='function'then return false end
  local ok,result=pcall(removeBlip,S.mapHandle)
  if ok and result~=false then S.mapHandle,S.mapOwner,S.mapIndex=nil,nil,nil;return true end
  return false
 end
 function S.mapTick()
  local owner=payday.current and payday.current.owner
  if S.mapHandle and (S.mapOwner~=owner or not nativeReady() or not exterior())then S.releaseMarker()end
 end
 function S.markPoint(r,owner,index)
  if not owner or type(r)~='table'or not point(r.x,r.y,r.z)then return false end
  if not nativeReady()or not exterior()or type(addBlipForCoord)~='function'or type(removeBlip)~='function'or type(changeBlipDisplay)~='function'then
   return false
  end
  if S.mapOwner==owner and S.mapIndex==index and S.mapHandle then return true end
  if not S.releaseMarker()then return false end
  local ok,h=pcall(addBlipForCoord,r.x,r.y,r.z)
  if not ok or type(h)~='number'or h==0 or h==-1 then return false end
  S.mapHandle,S.mapOwner,S.mapIndex=h,owner,index
  local shown,result=pcall(changeBlipDisplay,h,2)
  if not shown or result==false then S.releaseMarker();return false end
  if type(changeBlipColour)=='function'then pcall(changeBlipColour,h,1)end
  if type(changeBlipScale)=='function'then pcall(changeBlipScale,h,2)end
  return true
 end
 function S.savedPoint(name)
  local label=placeLabel(name)
  if not label then return nil,'Напиши короткое название места.'end
  if not nativeReady()or type(getCharCoordinates)~='function'then return nil,'Координаты персонажа сейчас недоступны.'end
  if not exterior()then return nil,'Выйди на улицу, чтобы сохранить точку на карте.'end
  local ok,x,y,z=pcall(getCharCoordinates,PLAYER_PED)
  if not ok or not point(x,y,z)then return nil,'Координаты персонажа сейчас недоступны.'end
  return {name=label,x=x,y=y,z=z}
 end
 function S.mapDraw()
  local state=T.state()
  local owner=payday.current and payday.current.owner
  if not state or not owner then return end
  if S.mapNoticeOwner~=owner then S.mapNoticeOwner=owner;S.mapNotice=nil;S.mapDelete=nil end
  if type(state.personalMapPoints)~='table'then state.personalMapPoints={}end
  local rows=state.personalMapPoints
  imgui.TextWrapped('Встань рядом с местом, дай ему имя и сохрани. Точки хранятся только у этого персонажа и сервера. На игровой карте показывается одна выбранная метка.')
  local name=T.input('personalMapName','Например, где оставил машину')
  if imgui.Button('Сохранить это место##personalMapSave')then
   local r,err=S.savedPoint(name)
   if not r then S.mapNotice=err
   elseif #rows>=50 then S.mapNotice='Сохранено 50 мест. Удали ненужную точку.'
   else
    rows[#rows+1]=r;T.save();T.clear('personalMapName')
    S.mapNotice=T.flush()and 'Место сохранено.'or 'Место добавлено; запись на диск пока не подтверждена.'
   end
  end
  if S.mapHandle and S.mapOwner==owner then
   if imgui.SmallButton('Скрыть метку с карты##personalMapHide')then
    S.mapNotice=S.releaseMarker()and 'Метка скрыта.'or 'Не удалось скрыть метку.'
   end
  end
  if S.mapNotice then imgui.TextWrapped(S.mapNotice)end
  if #rows==0 then imgui.TextWrapped('Нет сохранённых мест.');return end
  imgui.Separator()
  local search=priceFold(T.input('personalMapFind','Найти по названию'))
  local shown=0
  for i=1,math.min(#rows,50)do
   local r=rows[i]
   local n=type(r)=='table'and placeLabel(r.name)
   if n and point(r.x,r.y,r.z)and (search==''or priceFold(n):find(search,1,true))then
    shown=shown+1
    local badge=S.mapOwner==owner and S.mapIndex==i and 'Сейчас отмечено на карте' or 'Личная точка'
    T.row(n,badge)
    if imgui.SmallButton('Показать на карте##personalMapShow'..i)then
     S.mapNotice=S.markPoint(r,owner,i)and 'Метка поставлена на игровой карте. Открой карту, чтобы увидеть её.'or 'Не удалось поставить метку. Попробуй на улице, когда персонаж загружен.'
    end
    imgui.SameLine();if imgui.SmallButton('Удалить##personalMapDelete'..i)then S.mapDelete=i end
    if S.mapDelete==i then
     if imgui.SmallButton('Да, удалить точку##personalMapConfirm'..i)then
      if S.mapOwner==owner and S.mapIndex==i and not S.releaseMarker()then
       S.mapNotice='Не удалось убрать активную метку. Точка не удалена.'
      else
       table.remove(rows,i)
       if S.mapOwner==owner and S.mapIndex and S.mapIndex<=50 and S.mapIndex>i then S.mapIndex=S.mapIndex-1 end
       T.save()
       S.mapNotice=T.flush()and 'Точка удалена.'or 'Изменение на диске пока не подтверждено.'
      end
      S.mapDelete=nil;break
     end
     imgui.SameLine();if imgui.SmallButton('Отмена##personalMapCancel'..i)then S.mapDelete=nil end
    end
   end
  end
  if shown==0 then imgui.TextWrapped('По этому названию ничего не найдено.')end
 end
end


-- Selected feature 06: the local client's item descriptions, not a remote shop or buyer.
do
 uiSkins.selectedTools=uiSkins.selectedTools or {}
 local X=uiSkins.selectedTools
 local T=uiSkins.toolsHub
 local ui={job='',pick={},page=1}
 local db
 local modes={
  fishing={{'pay_fishing','Прибыль от сдачи рыбы','%'},{'fish_coin','Шанс рыбной монеты','%'},{'fish_double','Шанс удвоить улов','%'}},
  farm={{'farm_units','Ресурсов за сбор',' шт.'},{'farm_sec','Время сбора',' сек.',true},{'fabric','Базовый шанс ткани','%'},{'fabric_add','Бонус к шансу ткани','%'},{'farm_add','Доп. ресурс',' шт.'},{'coal','Шанс угля','%'}},
  mine={{'mine_mult','Добыча на обычной шахте','×'},{'mine_sec','Секунды в подземной шахте',' сек.',true},{'coal','Шанс угля','%'}},
  wood={{'pay_wood','Зарплата лесоруба','%'}},pilot={{'pay_pilot','Зарплата пилота','%'}},fire={{'pay_fire','Зарплата пожарного','%'}},
  faction={{'pay_faction','Зарплата во фракции','%'}},deposit={{'deposit_pct','Прибыль по депозиту','%'}}
 }
 local jobs={
  {'fishing','Рыбалка',{'рыбал','рыболов','рыба','продажа рыбы'}}, {'mine','Шахта',{'шахт','шахтер','добыча','подзем'}}, {'farm','Ферма',{'ферм','хлоп','лен','огород'}},
  {'wood','Лесоруб',{'лесоруб','лесник','лесопил'}},{'pilot','Пилот',{'пилот','летчик'}},{'fire','Пожарный',{'пожар'}},
  {'deposit','Депозит',{'депозит','вклад'}},{'payday','Пейдей',{'payday','пейдей','пэйдей','пейдэй'}},{'craft','Крафт',{'крафт'}},{'stash','Тайники',{'тайник'}},{'faction','Фракции',{'фракци','полици','гетто'}}
 }
 local function fold(v)
  return (priceFold(v or ''):gsub('ё','е'):gsub('^%s+',''):gsub('%s+$',''))
 end
 function X.accessoryJob(v)
  v=fold(v)
  if #v<3 then return end
  for _,j in ipairs(jobs)do for _,word in ipairs(j[3])do
   if v:find(word,1,true) or #v>=6 and word:sub(1,#v)==v then return j[1],j[2]end
  end end
 end
 local function hasTag(row,tag)
  if not tag then return true end
  for _,x in ipairs(row.tags or {})do if x==tag then return true end end
  return false
 end
 function X.accessoryList(items,job,key,query,all,ascending,generic)
  local out={}
  for _,r in ipairs(items)do
   if (all or r.benefit==true)and hasTag(r,job)and (query==''or r.key:find(query,1,true)or tostring(r.id)==query or generic and r.text:find(query,1,true))then out[#out+1]=r end
  end
  table.sort(out,function(a,b)
   local av=key and a.metrics[key];local bv=key and b.metrics[key]
   if av~=bv then
    if av==nil or bv==nil then return av~=nil end
    if ascending then return av<bv else return av>bv end
   end
   if a.benefit~=b.benefit then return a.benefit end
   if a.key~=b.key then return a.key<b.key end
   return a.id<b.id
  end)
  return out
 end
 function X.accessoryReturn(base,pct,buy,rent,hours)
  if not base or base<=0 or not pct or pct<0 then return end
  local add=base*pct/100
  return {extra=add,total=base+add,payback=buy and add>0 and buy/add or nil,
   rentNet=rent and add-rent or nil,buyVsRent=buy and rent and rent>0 and buy/rent or nil,
   rentSession=rent and hours and (add-rent)*hours or nil}
 end
 local function number(x)
  x=(x or ''):gsub(' ',''):gsub('\194\160',''):gsub(',','.')
  if not x:match('^%d+%.?%d*$')then return end
  local n=tonumber(x)
  if n and n>=0 and n<=1e12 then return n end
 end
 local function loadCatalog()
  if db then return db end
  local g=readJsonFile(root..'/work-accessories-v1.json',4194304)
  if type(g)~='table'or g.version~=1 or type(g.items)~='table'or #g.items>10000 then return end
  local items,index,names={},{},{}
  for _,r in ipairs(g.items)do
   if type(r.id)=='number'and type(r.name)=='string'and #r.name<=300 and type(r.metrics)=='table' and type(r.tags)=='table' then
    r.key=fold(r.name);r.text=fold(r.description);r.benefit=r.benefit==true
    for k,n in pairs(r.metrics)do if type(n)~='number'or n<0 or n>1000 then r.metrics[k]=nil end end
    if not index[r.id]then items[#items+1]=r;index[r.id]=r;names[r.key]=(names[r.key]or 0)+1 end
   end
  end
  db={items=items,index=index,names=names}
  return db
 end
 local function money(n,c)
  if not n then return '—'end
  local s=string.format('%.0f',math.abs(n)):reverse():gsub('(%d%d%d)','%1 '):reverse():gsub('^ ','')
  return (n<0 and '−'or'')..s..' '..c
 end
 local function metric(r,m)
  local n=m and r.metrics[m[1]]
  if n==nil then return end
  if m[3]=='×'then return m[2]..': ×'..n end
  return m[2]..': '..n..m[3]
 end
 local function detail(d,r,mode,c)
  local parts={}
  local s=metric(r,mode);if s then parts[#parts+1]=s end
  if r.kind=='guard'then parts[#parts+1]='На спутника, не на персонажа.'
  elseif r.kind=='other'then parts[#parts+1]='Дополнительно: скин или нашивка, не аксессуар.'end
  if type(r.summary)=='string'and r.summary~=''then parts[#parts+1]=r.summary
  elseif not s then parts[#parts+1]='Бонус не указан в описании клиента.'end
  if d.names[r.key]==1 then
   local q,dt=T.quote(r.name,'sell')
   if q and dt and T.quoteCurrency()then parts[#parts+1]='Средняя цена продажи: '..money(q,T.quoteCurrency())..' · '..dt..' (не объявление)'end
  end
  if type(r.acquire)=='string'and r.acquire~=''then parts[#parts+1]='Где искать по описанию игры: '..r.acquire end
  return table.concat(parts,'\n')
 end
 function X.accessoryDraw()
  section('Аксессуары по работам','Выбери работу, найди бонус и назначь две вещи для сравнения.')
  local d=loadCatalog()
  if not d then imgui.TextWrapped('Локальная база бонусов не найдена.');return end
  local query=fold(T.input('accessWork','Работа: рыбалка, шахта, ферма…'))
  for i,j in ipairs(jobs)do
   if (i-1)%3~=0 and imgui.GetContentRegionAvail().x>=400 then imgui.SameLine()end
   if imgui.SmallButton(j[2]..'##accJob'..i)then T.clear('accessWork');query='';ui.job=j[2];ui.page=1 end
  end
  if imgui.SmallButton('Сбросить работу##accJob')then T.clear('accessWork');ui.job='';query='';ui.page=1 end
  local v=query~=''and query or fold(ui.job)
  local job,label=X.accessoryJob(v)
  local generic=v~=''and not job
  local search=fold(T.input('accessExact','Название аксессуара или ID'))
  local terms=(generic and search=='')and v or search
  local flag=imgui.new.bool(ui.all==true)
  if imgui.Checkbox('Показать и вещи без подтверждённого бонуса',flag)then ui.all=flag[0];ui.page=1 end
  local chosen=modes[job]
  if ui.lastJob~=job then ui.mode=1;ui.lastJob=job end
  if chosen and #chosen>1 then
   for i,m in ipairs(chosen)do if imgui.SmallButton(((ui.mode==i)and '✓ 'or'')..m[2]..'##accMetric'..i)then ui.mode=i;ui.page=1 end end
  end
  local mode=chosen and chosen[ui.mode or 1]
  local key=(job or'')..'|'..terms..'|'..tostring(mode and mode[1])..'|'..tostring(ui.all)
  if ui.key~=key then
   ui.page=1;ui.key=key;ui.rows=X.accessoryList(d.items,job,mode and mode[1],terms,ui.all,mode and mode[4],generic)
  end
  local rows=ui.rows or {}
  imgui.TextWrapped((label and label..' · 'or'')..'Найдено: '..#rows..' · в каталоге клиента: '..#d.items)
  imgui.TextWrapped('Учитываются бонусы, видимые в описаниях. Заточки, скрытые условия и наличие в лавках проверяй в игре.')
  local currency=T.quoteCurrency()or'$'
  if ui.pick[1]or ui.pick[2]then
   section('Сравнение A и B','Для денежного бонуса укажи доход за час без этих вещей. Покупка и аренда вводятся отдельно в той же валюте.')
   local base=number(T.input('accessBase','Базовый доход за час'))
   local hours=number(T.input('accessHours','Часов работы (для расчёта за смену)'))
   local calculations={}
   for i=1,2 do
    local r=d.index[ui.pick[i]or 0]
    if r then
     local side=i==1 and 'A' or 'B'
     local text=detail(d,r,mode,currency)
     local comparable=mode and hasTag(r,job) and (mode[1]:sub(1,4)=='pay_'or mode[1]=='deposit_pct') and r.metrics[mode[1]]
     if comparable~=nil then
      local buy=number(T.input('accessBuy'..i,'Покупка '..side..': цена'))
      local rent=number(T.input('accessRent'..i,'Аренда '..side..': в час'))
      local x=X.accessoryReturn(base,comparable,buy,rent,hours)
      calculations[i]=x
      if x then
       text=text..'\nДоплата за час: '..money(x.extra,currency)..' · всего: '..money(x.total,currency)
       if x.payback then text=text..'\nПокупка окупится примерно за '..string.format('%.1f ч',x.payback) end
       if x.rentNet then text=text..'\nПосле аренды: '..money(x.rentNet,currency)..' за час' end
       if x.rentSession then text=text..' · '..money(x.rentSession,currency)..' за смену' end
       if x.buyVsRent then text=text..'\nПокупка сравняется с арендой примерно через '..string.format('%.1f ч',x.buyVsRent) end
      end
     elseif mode and not hasTag(r,job) then text=text..'\nЭта вещь не подтверждена для выбранной работы.'end
     T.row(side..' · '..r.name,text,r.name)
    end
   end
   if calculations[1]and calculations[2]then
    local gap=calculations[1].extra-calculations[2].extra
    imgui.TextWrapped(gap==0 and 'Доплата одинаковая.'or ((gap>0 and 'A' or 'B')..' даёт больше на '..money(math.abs(gap),currency)..' за час без учёта аренды.'))
   end
   if imgui.SmallButton('Очистить сравнение##acc')then ui.pick={};for i=1,2 do T.clear('accessBuy'..i);T.clear('accessRent'..i)end end
  end
  if #rows==0 then imgui.TextWrapped('Нет подтверждённых совпадений. Попробуй название предмета или соседнюю работу.');return end
  local pages=math.max(1,math.ceil(#rows/8))
  if imgui.SmallButton('Назад##acc')then ui.page=math.max(1,ui.page-1)end
  imgui.SameLine();imgui.Text(ui.page..' / '..pages)
  imgui.SameLine();if imgui.SmallButton('Дальше##acc')then ui.page=math.min(pages,ui.page+1)end
  for i=(ui.page-1)*8+1,math.min(ui.page*8,#rows)do
   local r=rows[i]
   T.row(r.name..' · ID '..r.id,detail(d,r,mode,currency),r.name)
   if imgui.SmallButton('Сравнить A##acc'..r.id)then ui.pick[1]=r.id;T.clear('accessBuy1');T.clear('accessRent1')end
   imgui.SameLine();if imgui.SmallButton('Сравнить B##acc'..r.id)then ui.pick[2]=r.id;T.clear('accessBuy2');T.clear('accessRent2')end
   imgui.SameLine();if imgui.SmallButton('Из игры##acc'..r.id)then if ui.detail==r.id then ui.detail=nil else ui.detail=r.id end end
   if ui.detail==r.id then imgui.TextWrapped(type(r.description)=='string'and r.description or 'Описание отсутствует.')end
   imgui.Spacing()
  end
 end
end

local function installPaydayHooks()
 local events=require 'samp.events';local previous=events.onServerMessage
 local oldLost=events.onConnectionLost
 events.onConnectionLost=function(...)
  if telegram then pcall(telegram.connectionLost,telegram)end
  if oldLost then return oldLost(...)end
 end
 local oldClosed=events.onConnectionClosed
 events.onConnectionClosed=function(...)
  if telegram then pcall(telegram.connectionLost,telegram)end
  if oldClosed then return oldClosed(...)end
 end
 events.onServerMessage=function(color,text)
  local craftOk,craftError=pcall(uiSkins.craftJournal.observe,text)
  if not craftOk then log('Craft journal: '..tostring(craftError))end
  local gathered,gatherError=pcall(gathering.observe,text)
  if not gathered then log('Gathering chat: '..tostring(gatherError))end
  local remoteOK=true;if remoteIntents then remoteOK=pcall(remoteIntents.message,remoteIntents,text)end;if not remoteOK then log('Remote chat adapter failed')end
  local ok,err=pcall(payday.ingest,payday,text,'chat');if not ok then log('Payday chat: '..tostring(err))end
  if uiSkins.toolsHub.onRewardMessage then local yes=pcall(uiSkins.toolsHub.onRewardMessage,text);if not yes then log('Tools reward event error')end end
  if previous then return previous(color,text)end
 end
 local oldLabel=events.onCreate3DText
 events.onCreate3DText=function(id,color,pos,distance,los,player,vehicle,text)
  if oldLabel then
   local mod=oldLabel(id,color,pos,distance,los,player,vehicle,text)
   if mod~=nil then return mod end
  end
  local ok,addon=pcall(uiSkins.autoMarket.observeSign,id,type(vehicle)=='number'and vehicle>=0 and vehicle<65535,text)
  if ok and addon and #text<=650 then return {id,color,pos,distance,los,player,vehicle,text..cp(addon)}end
 end
 local previousDialog=events.onShowDialog
 events.onShowDialog=function(id,style,title,button1,button2,text)
  if uiSkins.ownProfile then pcall(uiSkins.ownProfile.observe,style,title,text)end
  pcall(uiSkins.pickupPrices.observe,id,style,title,button1,text)
  pcall(uiSkins.myStuff.trunkDialogArrived,style,title,text)
  pcall(uiSkins.myStuff.observe,style,title,text)
  local remoteOK=true;if remoteIntents then remoteOK=pcall(remoteIntents.dialogChanged,remoteIntents,id,style,title,button1,button2,text)end;if not remoteOK then log('Remote dialog adapter failed')end
  local ok,err=pcall(function()
   if type(title)~='string'or type(text)~='string'then return end
   local clean=priceFold(jsonTextUtf8(title))
   if clean:find('payday',1,true)or clean:find('пейдей',1,true)or clean:find('банковский чек',1,true)then
    payday:ingest(title,'dialog')
    if payday:bankHeader(title)then payday:bankLines(text,'dialog')end
   end
  end)
  if not ok then log('Payday dialog: '..tostring(err))end
  local a,addon=pcall(uiSkins.autoMarket.dialog,style,title,text)
  if previousDialog then
   local mod=previousDialog(id,style,title,button1,button2,text)
   if mod~=nil then return mod end
  end
  if a and addon and #text<3800 then return {id,style,title,button1,button2,text..cp(addon)}end
 end
 local previousResponse=events.onSendDialogResponse
 events.onSendDialogResponse=function(...)
  if remoteIntents then remoteIntents.dialog=nil end
  if previousResponse then return previousResponse(...)end
 end
 payday.hooks=true
 if type(addEventHandler)=='function'then addEventHandler('onScriptTerminate',function(script)
  if type(thisScript)=='function'and script==thisScript()then if remoteReceiver then remoteReceiver:reset()end;if telegram then telegram:shutdown()end;pcall(gathering.flush);pcall(uiSkins.dailyStats.flush);pcall(uiSkins.toolsHub.flush);pcall(uiSkins.autoMarket.flush);pcall(uiSkins.marketParser.flush);pcall(uiSkins.pickupPrices.flush);pcall(uiSkins.selectedTools.releaseMarker);local ok,err=pcall(payday.flush,payday);if not ok then log('Payday save: '..tostring(err))end end
 end)end
 if type(addEventHandler)~='function'or type(raknetBitStreamResetReadPointer)~='function'or type(raknetBitStreamGetReadOffset)~='function'or type(raknetBitStreamSetReadOffset)~='function'then return end
 addEventHandler('onReceivePacket',function(id,bs)
  if id~=220 or not bs then return end
  local offset=raknetBitStreamGetReadOffset(bs)
  local ok,err=pcall(function()
   raknetBitStreamResetReadPointer(bs)
   local bytes=raknetBitStreamGetNumberOfBytesUsed(bs);if bytes<9 or bytes>131072 then return end
   raknetBitStreamIgnoreBits(bs,8);if raknetBitStreamReadInt8(bs)~=17 then return end
   raknetBitStreamIgnoreBits(bs,32)
   local length=raknetBitStreamReadInt16(bs);local encoded=raknetBitStreamReadInt8(bs)
   if length<=0 or length>32767 or length+8>bytes then return end
   local code=encoded~=0 and raknetBitStreamDecodeString(bs,length+encoded)or raknetBitStreamReadString(bs,length)
   if code then pcall(uiSkins.trader.observeInventory,code);pcall(uiSkins.myStuff.observeCef,code);pcall(uiSkins.autoMarket.cef,code);pcall(uiSkins.marketParser.observe,code);if uiSkins.suiteModules then pcall(uiSkins.suiteModules.observe,code)end;payday:cef(code)end
  end)
  raknetBitStreamSetReadOffset(bs,offset)
  if not ok then log('Payday CEF: '..tostring(err))end
 end)
end
-- BROOKS independent module state: local read-only rental observations and balance history.
do
 local R={};uiSkins.suiteModules=R
 local function int(v,lo,hi)
  if type(v)~='number' or v~=math.floor(v)or v<lo or v>hi then return nil end;return v
 end
 local function money(v)
  if type(v)~='number' or v~=v or v<0 or v>1e15 then return nil end;return v
 end
 local function flag(v)if v==0 or v==false then return false elseif v==1 or v==true then return true end end
 function R.properties(args)
  if type(args)~='table' or #args~=1 or type(args[1])~='table' then return nil end
  local arr=args[1];local out,seen={},{}
  if #arr>200 then return end
  local count=0;for k in pairs(arr)do if not int(k,1,#arr)then return end;count=count+1 end
  if count~=#arr then return end
  for _,e in ipairs(arr)do
   if type(e)~='table' then return end
   local id=int(e.houseID,1,10000000);local cur=int(e.currentRoom,0,10000);local max=int(e.maxRoom,0,10000);local pub=flag(e.isPublish);local apt=flag(e.isApartment)
   if not id or not cur or not max or cur>max or pub==nil or apt==nil or seen[id]then return end
   seen[id]=true;out[#out+1]={id=id,title=(type(e.title)=='string' and e.title:match('^Дом №%d+$')and e.title or ('Объект №'..id)),current=cur,max=max,published=pub,apartment=apt}
  end
  table.sort(out,function(a,b)return a.id<b.id end);return out
 end
 function R.limits(args)
  if type(args)~='table'or #args~=1 or type(args[1])~='table'then return end
  local t=args[1];local v={}
  for _,k in ipairs({'roomCostMin','roomCostMax','roomValueMin','roomValueMax','fullCostMin','fullCostMax','fullValueMin','fullValueMax'})do v[k]=int(t[k],0,1000000000);if v[k]==nil then return end end
  if v.roomCostMin>v.roomCostMax or v.roomValueMin>v.roomValueMax or v.fullCostMin>v.fullCostMax or v.fullValueMin>v.fullValueMax then return end
  return v
 end
 local function who()
  local ok,id,srv=pcall(function()
   local found,player=sampGetPlayerIdByCharHandle(PLAYER_PED);if not found then return end
   local nick=sampGetPlayerNickname(player);local address,port=sampGetCurrentServerAddress()
   if type(nick)~='string'or not nick:match('^[%w_%-]+$')or #nick>32 or type(address)~='string'or address==''or type(port)~='number'then return end
   local owner=address..':'..port..'|'..nick
   if not payday.current or payday.current.owner~=owner then return end
   return owner,uiSkins.toolsHub.serverId()
  end)
  if ok and type(id)=='string'and int(srv,0,36)then return id,srv end
 end
 local key,state,path
 local function bind()
  local owner,srv=who()
  if not owner then key,state,path=nil,nil,nil;return end
  local ident=sha256(owner..':'..srv):sub(1,24)
  if key~=ident then
   key=ident;path=root..'/suite_observations_'..key..'.json'
   local saved=readJsonFile(path,262144)
   state={schema=1,key=key,coins={}}
   if type(saved)=='table'and saved.schema==1 and saved.key==key then
    local now=os.time()
    if type(saved.coins)=='table'then
     for i=math.max(1,#saved.coins-179),#saved.coins do local v=saved.coins[i];if type(v)=='table'then R.addBalance(state.coins,v.at,v.btc,v.asc,now)end end
    end
    if type(saved.rent)=='table'and int(saved.rent.at,1577836800,now)and type(saved.rent.rows)=='table'and #saved.rent.rows<=200 then
     local raw={}
     for _,v in ipairs(saved.rent.rows)do if type(v)=='table'then raw[#raw+1]={houseID=v.id,title=v.title,currentRoom=v.current,maxRoom=v.max,isPublish=v.published,isApartment=v.apartment}end end
     if #raw==#saved.rent.rows then local p=R.properties({raw});if p then state.rent={at=saved.rent.at,rows=p}end end
    end
    if type(saved.limits)=='table'and int(saved.limits.at,1577836800,now)then
     local v=R.limits({saved.limits.values});if v then state.limits={at=saved.limits.at,values=v}end
    end
   end
  end
  return state,owner,srv
 end
 local function save()return path and writeJsonFile(path,state,262144)end
 function R.observe(raw)
  local event,args=uiSkins.marketParser.rentPayload(raw)
  if not event then return false end
  local st=bind();if not st then return false end
  local at=os.time()
  if event=='event.arizonaRent.initializePropertyList'then
   local v=R.properties(args);if not v then return false end
   st.rent={at=at,rows=v};save();return true
  elseif event=='event.arizonaRent.initializeRentLimits'then
   local v=R.limits(args);if not v then return false end
   st.limits={at=at,values=v};save();return true
  end
  return false
 end
 function R.addBalance(rows,at,btc,asc,now)
  if type(rows)~='table'or not int(at,1577836800,now)or (money(btc)==nil and money(asc)==nil)then return false end
  local last=rows[#rows]
  if type(last)=='table' and (type(last.at)~='number' or at<=last.at)then return false end
  rows[#rows+1]={at=at,btc=money(btc),asc=money(asc)}
  while #rows>180 do table.remove(rows,1)end
  return true
 end
 function R.balanceSummary(rows,now)
  local first,last=nil,nil
  for _,v in ipairs(type(rows)=='table'and rows or {})do
   if type(v)=='table'and int(v.at,1577836800,now)and (money(v.btc)~=nil or money(v.asc)~=nil) and v.at>=now-86400 then
    if not first or v.at<first.at then first=v end
    if not last or v.at>last.at then last=v end
   end
  end
  if not last then return {n=0}end
  local different=last.at>first.at
  return {first=first,last=last,btc=different and money(last.btc) and money(first.btc) and last.btc-first.btc or nil,asc=different and money(last.asc) and money(first.asc) and last.asc-first.asc or nil}
 end
 function R.record(a)
  local st,owner,srv=bind()
  if not st or type(a)~='table'or a.server~=srv or type(a.nick)~='string'or owner:match('|([^|]+)$')~=a.nick or type(a.profile)~='table' then return false end
  if R.addBalance(st.coins,a.profile.coinsAt,a.profile.btc,a.profile.asc,os.time())then save();return true end
  return false
 end
 function R.current(a)
  local st,owner,srv=bind()
  if not st or type(a)~='table'or a.server~=srv or owner:match('|([^|]+)$')~=a.nick then return nil end
  return st
 end
end
-- End payday journal UI.

local function diagnosticText()
    local lines={'BROOKS Helper '..releaseVersion,os.date('%Y-%m-%d %H:%M:%S'),'Клавиши: '..keyName()}
    lines[#lines+1]='Журнал запуска: '..tostring(boot.path)
    lines[#lines+1]='Инициализация GUI: '..tostring(initialized)..'; ошибка: '..tostring(boot.guiError)
    lines[#lines+1]='Ошибка main: '..tostring(boot.mainError)
    lines[#lines+1]='Версия хоста: '..(host and tostring(host.revision or 'не указана')or'не загружен')
    lines[#lines+1]='Этап отрисовки: '..tostring(boot.guiStage or 'не начат')
    local width,height=getScreenResolution();lines[#lines+1]='Экран: '..width..'x'..height
    for _,m in ipairs(modules)do
        local item=host and host.items[m.id]
        local status=item and(item.error or(item.started and'запущен'or'не запущен'))or'не загружен'
        lines[#lines+1]=m.title..': '..status
    end
    lines[#lines+1]='Сохранённых цен: '..#localPrices.rows
    lines[#lines+1]='Сохранённых сетов: '..#plans.sets
    lines[#lines+1]='Обновления: '..updater.state
    lines[#lines+1]='Telegram: '..(telegram.profile and(telegram.profile.enabled and'включён'or'выключен')or'не подключён')
    lines[#lines+1]='Пейдей: '..tostring(payday.hooks)..'; записей: '..(payday.current and #payday.current.events or 0)..'; сохранение: '..payday.error
    lines[#lines+1]='Очереди: '..(monitor.error~=''and monitor.error or tostring(#monitor.rows)..' серверов')
    return table.concat(lines,'\n')
end
local function exportDiagnostics()
    local text=diagnosticText()
    local copied=false
    if type(setClipboardText)=='function'then local ok,result=pcall(setClipboardText,cp(text));copied=ok and result~=false end
    local f=io.open(root..'/diagnostic.txt','wb')
    if not f then feedback=copied and'Отчёт скопирован; файл записать не удалось.'or'Не удалось записать или скопировать отчёт диагностики.';return copied end
    local wrote=f:write(text);local closed=f:close()
    if not wrote or not closed then feedback=copied and'Отчёт скопирован; ошибка записи файла.'or'Ошибка записи отчёта диагностики.';return copied end
    if copied then feedback='Отчёт сохранён и скопирован. Его можно вставить в сообщение.'
    else feedback='Отчёт сохранён: config/Cripto_Shewa/diagnostic.txt'end
    return true
end
local function drawThemeGallery()
    section('Тема интерфейса','Выбери оформление. Оно применится сразу и сохранится.')
    local active=uiSkins.active()
    imgui.TextColored(accent,'Сейчас: '..active[2])
    imgui.TextWrapped('Живые темы: Зимний Лос-Сантос, Неоновый Vice, Полярное сияние, Лавовый город.')
    local w=math.max(155,imgui.GetContentRegionAvail().x)
    local cols=w>=730 and 3 or(w>=468 and 2 or 1)
    local cell=math.floor((w-(cols-1)*13-3)/cols)
    for i,p in ipairs(uiSkins.list)do
        if (i-1)%cols~=0 then imgui.SameLine()end
        local selected=active[1]==p[1]
        local mix,vc=uiSkins.mix,uiSkins.vec
        imgui.PushStyleColor(imgui.Col.Button,vc(mix(p.base,p.a,selected and 0.33 or 0.18)))
        imgui.PushStyleColor(imgui.Col.ButtonHovered,vc(mix(p.base,p.a,0.37)))
        imgui.PushStyleColor(imgui.Col.ButtonActive,vc(mix(p.base,p.a,0.45)))
        imgui.PushStyleColor(imgui.Col.Text,imgui.ImVec4(0.97,0.98,1,1))
        local hit=imgui.Button((selected and'•  'or'')..p[2]..'##uiSkin'..p[1],imgui.ImVec2(cell,34))
        imgui.PopStyleColor(4)
        if hit and not selected then
            cfg.uiTheme=p[1];cfg.winterSkin=p[1]=='winter'
            if p[1]=='grove'then cfg.palette='grove'end
            if p[1]=='atlas'or p[1]=='trader'then cfg.themeMode='dark'end
            theme();save()
            active=p
        end
    end
end

do
 local H={};uiSkins.miniPanel=H
 local V,C=imgui.ImVec2,imgui.ImVec4
 local T=uiSkins.toolsHub
 H.presets={
  ice={label='Ледяной неон',width=318,bg={.036,.067,.094,.96},edge={.24,.70,.79,.95},icon={.34,.87,.97,1},iconBg={.09,.22,.28,1},muted={.61,.87,.91,1},round=11},
  red={label='Красный графит',width=302,bg={.055,.048,.058,.98},edge={.76,.25,.32,.95},icon={1,.40,.48,1},iconBg={.25,.10,.14,1},muted={.96,.77,.80,1},round=6},
  slim={label='Тонкая полоска',width=256,bg={.09,.11,.14,.82},edge={.22,.25,.28,.65},icon={.86,.89,.94,1},iconBg={.18,.21,.25,.82},muted={.79,.82,.86,1},round=5}
 }
 local locations={{'righttop','Справа под HUD'},{'rightbottom','Справа внизу'},{'lefttop','Слева вверху'},{'leftbottom','Слева над картой'}}
 function H.config()
  local s=T.state();if not s then return end
  if type(s.miniPanel)~='table'then s.miniPanel={}end
  return s.miniPanel
 end
 local function cash(n)
  return string.format('%.0f',n):reverse():gsub('(%d%d%d)','%1 '):reverse():gsub('^ ','')
 end
 function H.values(events,rewards,income,now,sales)
  local last
  for i=#events,1,-1 do
   local e=events[i]
   if e.ts<=now and (e.kind=='salary'or e.kind=='salary_org'or e.kind=='deposit'or(e.kind=='payday'and payday:bankHeader(e.raw)))then last=e.ts;break end
  end
  local count,unknown=0,0
  for _,p in ipairs(type(rewards)=='table'and type(rewards.storage)=='table'and rewards.storage or {})do
   if type(p)=='table'and not p.review and (not p.deadline or p.deadline>now)then
    if tonumber(p.count) and tonumber(p.count)>0 then count=count+tonumber(p.count) else unknown=unknown+1 end
   end
  end
  local a,b=income.sum['$'],income.sum['VC$']
  local earned=a~=nil and cash(a)..' $'or nil
  if b~=nil then earned=(earned and (earned..' + ')or '')..cash(b)..' VC$'end
  local storage=(count>0 and (count..' шт.')or nil)
  if unknown>0 then storage=(storage and (storage..' + ')or '')..unknown..' без кол-ва'end
  return {payday=last and ('Был в '..os.date('%d.%m %H:%M',last))or'Нет записи',
    storage=storage or 'Нет записей',income=earned or'Нет данных',uncertain=income.missing>0,
    sales=H.salesText(sales)}
 end
 function H.salesText(sales)
  if not sales or sales.market.n+sales.other.n==0 then return 'Нет записей'end
  local a,b=(sales.market['$']or 0)+(sales.other['$']or 0),(sales.market['VC$']or 0)+(sales.other['VC$']or 0)
  if a==0 and b==0 and sales.market.missing+sales.other.missing>0 then return 'Сумма не подтверждена'end
  return (a>0 and (cash(a)..' $')or '')..(a>0 and b>0 and ' + 'or '')..(b>0 and (cash(b)..' VC$')or a==0 and '0'or '')
 end
 function H.get()
  local ctx=payday.current;if not ctx then return end
  local now=os.time()
  if H.owner~=ctx.owner or H.at~=now then
   H.owner,H.at=ctx.owner,now
   H.data=H.values(ctx.events,T.rewardSync(),payday:cashToday(),now,payday:sales(payday:rows('today')))
  end
  return H.data
 end
 function H.settings()
  local s=H.config()
  if not s then return end
  imgui.Separator();imgui.TextColored(accent,'Мини-панель в игре')
  local enabled=imgui.new.bool(s.enabled~=false)
  if imgui.Checkbox('Показывать мини-панель##shevaHud',enabled)then s.enabled=enabled[0];T.save()end
  imgui.TextWrapped('Появляется на 8 секунд при новом Пейдее, начислении, награде в /storage или продаже. Выбери угол и нужные строки.')
  imgui.TextWrapped('Стиль мини-панели')
  for _,name in ipairs({'ice','red','slim'})do
   local skin=H.presets[name]
   if imgui.SmallButton(((s.skin or 'ice')==name and '✓ 'or '')..skin.label..'##shevaHudSkin'..name)then s.skin=name;T.save()end
  end
  imgui.TextWrapped('Положение')
  for _,o in ipairs(locations)do
   if imgui.SmallButton(((s.place or 'righttop')==o[1]and '✓ 'or '')..o[2]..'##shevaHud'..o[1])then s.place=o[1];T.save()end
  end
  for _,o in ipairs({{'payday','Последний Пейдей'},{'storage','Награды /storage'},{'income','Доход Пейдея'},{'sales','Продажи за день'}})do
   local t=imgui.new.bool(s[o[1]]~=false)
   if imgui.Checkbox(o[2]..'##shevaHud',t)then s[o[1]]=t[0];T.save()end
  end
 end
 local function uiActive(f)
  if type(f)~='function'then return false end
  local ok,v=pcall(f);return ok and (v==true or v==1)
 end
 function H.recent(s,events,now)
  if not s or s.enabled==false or not events then return false end
  for key,at in pairs(events)do
   if s[key]~=false and now>=at and now-at<8 then return true end
  end
  return false
 end
 function H.visible()
  if opened[0]or not initialized or not payday.current or uiActive(isPauseMenuActive)or uiActive(sampIsDialogActive)or uiActive(sampIsChatInputActive)then return false end
  local s=H.config()
  return H.recent(s,payday.current.miniEvents,os.time())
 end
 function H.layout(w,h,place,rows,skin)
  local width=math.min((H.presets[skin]or H.presets.ice).width,w-36)
  local height=15+rows*43
  local left=place=='lefttop'or place=='leftbottom'
  local x=left and 18 or w-width-20
  local anchor=place=='lefttop'and h*.31 or(place=='leftbottom'and h*.66 or(place=='rightbottom'and h-height-30 or h*.38))
  return x,math.max(15,math.min(h-height-16,math.floor(anchor))),width,height
 end
 function H.draw(player)
  local s=H.config();local data=H.get()
  if not s or not data then return end
  player.HideCursor=true;player.LockPlayer=false
  local rows={}
  if s.payday~=false then rows[#rows+1]={'Пейдей',data.payday,'clock'}end
  if s.storage~=false then rows[#rows+1]={'Награды в /storage',data.storage,'box'}end
  if s.income~=false then rows[#rows+1]={'Доход Пейдея',data.income..(data.uncertain and ' *'or''),'wallet'}end
  if s.sales~=false then rows[#rows+1]={'Продажи за день',data.sales,'wallet'}end
  local skin=H.presets[s.skin]or H.presets.ice
  local w,h=getScreenResolution();local x,y,wide,tall=H.layout(w,h,s.place,#rows,s.skin)
  if wide<185 or h<tall+32 then return end
  imgui.SetNextWindowPos(V(x,y),imgui.Cond.Always)
  imgui.SetNextWindowSize(V(wide,tall),imgui.Cond.Always)
  local F=imgui.WindowFlags
  local flags=F.NoTitleBar+F.NoResize+F.NoMove+F.NoInputs+F.NoFocusOnAppearing+F.NoCollapse+(F.NoSavedSettings or 0)+(F.NoBackground or 0)+(F.NoScrollbar or 0)
  if imgui.Begin('Мини-панель###ShevaMiniPanel',nil,flags)then
   local p=imgui.GetWindowPos();local d=imgui.GetWindowDrawList()
   local function pt(a,b)return V(p.x+a,p.y+b)end
   local function ink(a,b,c,alpha)return imgui.GetColorU32Vec4(C(a,b,c,alpha))end
   local cyan=ink(unpack(skin.icon))
   d:AddRectFilled(pt(1,1),pt(wide-1,tall-1),ink(unpack(skin.bg)),skin.round)
   if s.skin~='slim'then d:AddRect(pt(1,1),pt(wide-1,tall-1),ink(unpack(skin.edge)),skin.round)end
   if s.skin=='red'then d:AddRectFilled(pt(3,8),pt(6,tall-8),cyan,2)end
   local function line(x1,y1,x2,y2,col)d:AddLine(pt(x1,y1),pt(x2,y2),col or cyan,1.3)end
   for i,row in ipairs(rows)do
    local iy=12+(i-1)*43
    if i>1 then line(12,iy-3,wide-12,iy-3,ink(.31,.54,.63,.45))end
    d:AddRectFilled(pt(12,iy+3),pt(42,iy+31),ink(unpack(skin.iconBg)),7)
    if row[3]=='clock'then
     d:AddRect(pt(19,iy+9),pt(35,iy+25),cyan,7);line(27,iy+12,27,iy+18);line(27,iy+18,31,iy+20)
    elseif row[3]=='box'then
     d:AddRect(pt(19,iy+10),pt(35,iy+24),cyan,2);line(19,iy+14,35,iy+14);line(27,iy+14,27,iy+24)
    else d:AddRect(pt(19,iy+10),pt(35,iy+24),cyan,2);line(29,iy+17,34,iy+17)end
    imgui.SetCursorScreenPos(pt(51,iy));imgui.TextColored(C(.94,.98,1,1),row[1])
    imgui.SetCursorScreenPos(pt(51,iy+18))
    if uiSkins.winterSmallFont then imgui.PushFont(uiSkins.winterSmallFont)end
    imgui.TextColored(C(unpack(skin.muted)),row[2])
    if uiSkins.winterSmallFont then imgui.PopFont()end
   end
  end
  imgui.End()
 end
end

do
 local D={url='https://arz-wiki.com/arz-rp/articles/donate-items-percent/',list={},page=1,server=0,seq=0,last=0}
 uiSkins.donateDeals=D
 local entities={amp='&',quot='"',apos="'",lt='<',gt='>',nbsp=' ',ndash='–',mdash='—',minus='−'}
 local function clean(h)
  return ((h or ''):gsub('<[^>]+>',''):gsub('&#(%d+);',function(k)
   local n=tonumber(k)
   return ({[34]='"',[38]='&',[39]="'",[160]=' ',[8211]='–',[8212]='—',[8722]='−'})[n]or (n>=32 and n<=126 and string.char(n)or ' ')
  end):gsub('&([a-z]+);',entities):gsub('\194\160',' '):gsub('%s+',' '):match('^%s*(.-)%s*$'))
 end
 function D.parse(html)
  if type(html)~='string'or #html>2*1024*1024 then return nil end
  local tab=html:match('<table[^>]-class="responsive"[^>]*>(.-)</table>')
  if not tab or not tab:find('arz-dt-pricecell',1,true)then return nil end
  local list={}
  for row in tab:gmatch('<tr[^>]*>(.-)</tr>')do
   local t={}
   for cell in row:gmatch('<td[^>]*>(.-)</td>')do t[#t+1]=cell end
   if #t>=5 then
    local name,cat,server=clean(t[1]),clean(t[2]),clean(t[3])
    local p=clean(t[4]:match('<b[^>]*>(.-)</b>'))
    local old=clean(t[4]:match('<del[^>]*>(.-)</del>'))
    local disc=tonumber((clean(t[4]):match('(%d+)%%')))
    local expiry=clean(t[5])
    if name~='' and cat~='' and server:find('%d') and p~=''and old~=''and disc and disc>0 and disc<=100 and #name<=230 then
     local ids=t[3]:match('title="Серверы:%s*([%d, ]+)"')
     list[#list+1]={name=name,category=cat,server=server,ids=ids,price=p,old=old,pct=disc,expiry=expiry~=''and expiry or '—'}
     if #list>1000 then return nil end
    end
   end
  end
  if #list==0 then return nil end
  return list,html:match('последнее обновление:%s*(%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d)')
 end
 function D.forServer(row,id)
  if id==0 then return true end
  if row.ids then
   for n in row.ids:gmatch('%d+')do if tonumber(n)==id then return true end end
   return false
  end
  local a,b=row.server:match('(%d+)%s*–%s*(%d+)')
  if not a then a,b=row.server:match('(%d+)%s*%-%s*(%d+)')end
  if a then return id>=tonumber(a)and id<=tonumber(b)end
  for n in row.server:gmatch('%d+')do if id==tonumber(n)then return true end end
  return false
 end
 -- DONATE DEALS PARSER END
 local cache=root..'/donate-deals-public-v1.json'
 local function fetch()
  if D.busy or os.time()-D.last<60 then return end
  if type(downloadUrlToFile)~='function'then D.error='Загрузка недоступна. Открой источник в браузере.';return end
  D.last=os.time();D.seq=D.seq+1;D.busy=true;D.completed=false;D.error=nil;D.deadline=os.time()+23
  local seq=D.seq
  local path=root..'/donate-deals-request-'..os.time()..'-'..seq..'.html'
  D.path=path
  local ok=pcall(downloadUrlToFile,D.url,path,function(_,status)
   if status~=moonloader.download_status.STATUSEX_ENDDOWNLOAD then return end
   if D.seq==seq and D.busy then D.completed=true else os.remove(path)end
  end)
  if not ok then D.busy=false;D.error='Не удалось начать обновление.' end
 end
 function D.tick()
  if not D.busy then return end
  if D.completed then
   D.busy=false;D.completed=false
   local f=io.open(D.path,'rb');local html
   if f then html=f:read(2*1024*1024+1);f:close()end
   os.remove(D.path)
   local list,source=D.parse(html)
   if list then
    D.list=list;D.source=source;D.received=os.time();D.page=1
    writeJsonFile(cache,{rows=list,source=source,received=D.received},1048576)
   else D.error='Таблица недоступна. Показываю последнюю сохранённую копию, если она есть.' end
  elseif os.time()>=D.deadline then
   D.busy=false;D.error='Сайт не ответил. Сохранённые данные не менялись.'
   os.remove(D.path)
  end
 end
 function D.draw()
  if not D.loaded then
   D.loaded=true
   local cached=readJsonFile(cache,1048576)
   if type(cached)=='table'and type(cached.rows)=='table'and #cached.rows<=1000 then
    for _,row in ipairs(cached.rows)do
     if type(row)=='table'and type(row.name)=='string'and type(row.server)=='string'and type(row.category)=='string'
      and type(row.price)=='string'and type(row.old)=='string'and type(row.pct)=='number'and type(row.expiry)=='string'
      and (row.ids==nil or type(row.ids)=='string')then D.list[#D.list+1]=row end
    end
    D.source=type(cached.source)=='string'and cached.source or nil
    D.received=type(cached.received)=='number'and cached.received or nil
   end
   D.query=imgui.new.char[120]()
   defer(fetch)
  end
  imgui.TextColored(accent,'ДОНАТ-СКИДКИ  /  ARZ WIKI')
  imgui.TextWrapped('Публичная таблица скидок по серверам. Без входа на ARZ Wiki данные могут отставать.')
  imgui.TextWrapped('Обновление на сайте: '..(D.source or 'не указано')..'  |  '..(D.received and 'Копия получена: '..os.date('%d.%m %H:%M',D.received)or 'Локальной копии нет'))
  if D.error then imgui.TextWrapped(D.error)end
  if imgui.Button(D.busy and 'Загрузка…##donateRefresh'or 'Обновить##donateRefresh')then defer(fetch)end
  imgui.SameLine()
  if imgui.Button('Скопировать ссылку##donateSource')and type(setClipboardText)=='function'then setClipboardText(D.url)end
  imgui.Separator()
  imgui.PushItemWidth(math.min(320,imgui.GetContentRegionAvail().x))
  if imgui.InputText('Поиск предмета##donateName',D.query,ffi.sizeof(D.query),0)then D.page=1 end
  imgui.PopItemWidth()
  local current=D.server==0 and 'Все серверы'or ('Сервер №'..D.server)
  if imgui.BeginCombo('Сервер##donateServer',current)then
   for i=0,36 do
    if imgui.Selectable(i==0 and 'Все серверы'or ('Сервер №'..i),D.server==i)then D.server=i;D.page=1 end
   end
   imgui.EndCombo()
  end
  local q=priceFold(ffi.string(D.query))
  local matches={}
  for _,row in ipairs(D.list)do
   if D.forServer(row,D.server)and(q==''or priceFold(row.name):find(q,1,true)or priceFold(row.category):find(q,1,true))then matches[#matches+1]=row end
  end
  local per=18
  local pages=math.max(1,math.ceil(#matches/per))
  D.page=math.min(D.page,pages)
  imgui.TextColored(quiet,('Найдено: %d из %d   |   Страница %d / %d'):format(#matches,#D.list,D.page,pages))
  if D.page>1 and imgui.Button('Назад##donatePrev')then D.page=D.page-1 end
  if D.page>1 and D.page<pages then imgui.SameLine()end
  if D.page<pages and imgui.Button('Дальше##donateNext')then D.page=D.page+1 end
  if #matches==0 then
   imgui.TextWrapped(D.busy and 'Загружаю публичную таблицу…'or (#D.list==0 and 'Таблица пока не получена.'or 'Нет строк по этим фильтрам.'))
   return
  end
  local width=imgui.GetContentRegionAvail().x
  imgui.Columns(5,'##donateDeals',true)
  if type(imgui.SetColumnWidth)=='function'or type(imgui.SetColumnWidth)=='cdata'then
   for j,fraction in ipairs({.34,.16,.12,.20,.18})do imgui.SetColumnWidth(j-1,width*fraction)end
  end
  for _,h in ipairs({'Название','Категория','Сервер','Скидки','Временный'})do imgui.TextWrapped(h);imgui.NextColumn()end
  imgui.Separator()
  for i=(D.page-1)*per+1,math.min(D.page*per,#matches)do
   local row=matches[i]
   imgui.TextWrapped(row.name);imgui.NextColumn()
   imgui.TextWrapped(row.category);imgui.NextColumn()
   imgui.TextWrapped(row.server);imgui.NextColumn()
   imgui.TextColored(accent,row.price..'  −'..row.pct..'%');imgui.TextWrapped('Было: '..row.old);imgui.NextColumn()
   imgui.TextWrapped(row.expiry);imgui.NextColumn()
   imgui.Separator()
  end
  imgui.Columns(1)
 end
end
local function drawSettings()
    section('Информация о помощнике','Версия, оформление и быстрый доступ.')
    winterArt.info('Оформление и журнал','BROOKS Helper',10)
    winterArt.info('Исходные модули','ArzHub',3)
    winterArt.info('Версия',releaseVersion,12)
    winterArt.info('Открыть помощник',keyName(),0)
    imgui.Spacing()
    if settingsDirty then
        imgui.TextColored((cfg.themeMode=='dark'and imgui.ImVec4(1,0.56,0.59,1)or imgui.ImVec4(0.70,0.18,0.23,1)),'Настройки изменены, но не сохранены на диск.')
        if imgui.Button('Повторить сохранение настроек')then save()end
    end
    imgui.TextColored(accent,'Обновления BROOKS Helper · '..releaseVersion)
    imgui.TextWrapped(updater.state)
    if imgui.Button('Проверить обновления')then defer(checkUpdates)end
    if updater.available and not updater.busy then imgui.SameLine();if imgui.Button('Обновить до '..updater.manifest.version)then defer(installUpdate)end end
    imgui.TextWrapped('Обновление только BROOKS. Игра остаётся открытой.')
    imgui.Separator()
    section('Настройки','Сочетание открытия можно изменить. F-клавиши не принимаются, чтобы не занимать управление игрой.')
    imgui.TextColored(accent,'BROOKS Helper / '..uiSkins.active()[2])
    imgui.Spacing()
    local motion=imgui.new.bool(cfg.animation)
    if imgui.Checkbox('Анимация тем и кнопок',motion)then cfg.animation=motion[0];save()end
    local art=imgui.new.bool(cfg.artwork)
    if imgui.Checkbox('Атмосферный фон',art)then cfg.artwork=art[0];save()end
    imgui.TextColored(quiet,'Режим оформления')
    for _,option in ipairs({{'Тёмная','dark'},{'Светлая','light'}})do
        if imgui.Button((cfg.themeMode==option[2]and'• 'or'')..option[1]..'##theme'..option[2],imgui.ImVec2(160,36))then local mode=option[2];defer(function()selectTheme(mode)end)end
        imgui.SameLine()
    end
    imgui.NewLine();imgui.TextWrapped('Тема сохраняется и применяется к встроенным панелям без перезапуска игры.')
    drawThemeGallery()
    imgui.Spacing()
    imgui.Text('Сейчас: '..keyName())
    if imgui.Button(binding and 'Нажми сочетание... Esc — отмена' or 'Изменить сочетание',imgui.ImVec2(340,36))then binding=true end
    imgui.Spacing();imgui.TextWrapped('Рекомендуется сочетание с Ctrl, Shift или Alt. Без модификаторов назначение не сохраняется.')
    imgui.Separator()
    uiSkins.miniPanel.settings()
    if imgui.Button('Открыть Telegram##settingsTg')then tab=24 end
    if imgui.Button('Скопировать диагностику')then defer(exportDiagnostics)end
    imgui.TextWrapped('Отчёт содержит версию, состояния модулей и ошибки. Сам никуда не отправляется.')
    imgui.Separator()
    imgui.TextWrapped('Старая база средних цен и настройки модулей не удаляются. Источники: arzhub.top — каталоги и мониторинг; открытый архив FREYM1337/forumnick — история цен. Сайты автоматически не открываются.')
end

-- Slow phased navigation shimmer. Text contrast stays fixed; no layout or focus changes.
local function navColors(index,selected,time)
 local phase=cfg.animation and(0.5+0.5*math.sin((time or clockSeconds())*1.1-index*0.48))or 0.35
 local dark=cfg.themeMode=='dark'
 if uiSkins.active()[1]=='winter'then
  local v=imgui.ImVec4
  if selected then
   local ice=dark and v(0.40+0.06*phase,0.76+0.08*phase,0.94,1)or v(0.09,0.36+0.06*phase,0.60,1)
   return ice,dark and v(0.03,0.09,0.16,1)or v(1,1,1,1),ice,ice
  end
  return dark and v(0.12,0.18+phase*0.02,0.27,1)or v(0.80,0.89,0.97,1),
    dark and v(0.92,0.96,1,1)or v(0.08,0.18,0.30,1),
    dark and v(0.19,0.32,0.45,1)or v(0.68,0.84,0.96,1),
    dark and v(0.24,0.40,0.54,1)or v(0.59,0.79,0.95,1)
 end
 local p=uiSkins.active()
 if p[1]~='grove'then
  local v,mix=uiSkins.vec,uiSkins.mix
  local base=dark and p.base or {0.91,0.95,0.99,1}
  if selected then
   local pick=dark and p.a or mix(p.a,p.base,.60)
   local skinText=dark and {0.04,0.08,0.13,1}or{1,1,1,1}
   return v(pick),v(skinText),v(pick),v(pick)
  end
  local skinText=dark and {0.95,0.97,1,1}or{0.08,0.12,0.21,1}
  return v(mix(base,p.b,.14)),v(skinText),v(mix(base,p.a,.28)),v(mix(base,p.a,.40))
 end
 local bg,text,hover,active
 if selected then
  bg=dark and imgui.ImVec4(0.43+phase*0.12,0.79+phase*0.12,0.14+phase*0.13,1)or imgui.ImVec4(0.17,0.33+phase*0.06,0.045,1)
  text=dark and imgui.ImVec4(0.015,0.055,0.04,1)or imgui.ImVec4(1,1,1,1)
  hover=bg;active=bg
 else
  bg=dark and imgui.ImVec4(0.085+phase*0.025,0.12+phase*0.055,0.07+phase*0.015,1)or imgui.ImVec4(0.83+phase*0.03,0.91+phase*0.02,0.75+phase*0.04,1)
  text=dark and imgui.ImVec4(0.93,0.98,0.95,1)or imgui.ImVec4(0.04,0.19,0.13,1)
  hover=dark and imgui.ImVec4(0.17,0.28,0.10,1)or imgui.ImVec4(0.69,0.86,0.79,1)
  active=dark and imgui.ImVec4(0.21,0.34,0.11,1)or imgui.ImVec4(0.60,0.80,0.71,1)
 end
 return bg,text,hover,active
end
-- BROOKS read-only profile observer. Only whitelisted fields are retained in memory.
do
 local O={};uiSkins.ownProfile=O
 local snap=nil
 local function clean(s)
  if type(s)~='string'then return ''end
  return s:gsub('{%x%x%x%x%x%x}',''):gsub('^%s+',''):gsub('%s+$','')
 end
 local function number(s,limit)
  if type(s)~='string'then return end
  s=s:gsub('[%. ,]','');if not s:match('^%d+$')then return end
  local n=tonumber(s);if n and n<=limit and n>=0 and n==math.floor(n)then return n end
 end
 local function label(s)
  if type(s)~='string'then return end
  s=clean(s);if #s==0 or #s>180 or s:find('[%c]')then return end
  return s
 end
 function O.parse(raw,expected)
  if type(raw)~='string'or #raw>64000 or type(expected)~='string'or not expected:match('^[%w_%-]+$')then return end
  raw=clean(raw)
  -- Exact signature prevents parsing unrelated dialogs or another player's statistics.
  if not raw:find('Авторизация на сервере',1,true)or not raw:find('Текущее состояние счета',1,true)then return end
  local fields,seen={},{}
  for line in raw:gmatch('[^\r\n]+')do
   local k,v=line:match('^%s*([^:]+):%s*(.-)%s*$')
   if k and v then
    k=clean(k);if seen[k]then fields[k]=nil else fields[k]=clean(v);seen[k]=true end
   end
  end
  local n=fields['Имя'] and fields['Имя']:match('^([%w_%-]+)%s*%[')
  if n~=expected then return end
  local lvl=fields['Уровень'] and fields['Уровень']:match('^%[(%d+)%]')
  lvl=number(lvl,100000);if not lvl then return end
  local out={nick=n,level=lvl,job=label(fields['Работа']),organization=label(fields['Организация']),rank=label(fields['Должность']),family=label(fields['Семья'])}
  local sa=fields['Наличные деньги (SA$)'];local vc=fields['Наличные деньги (VC$)']
  out.cashSA=number(sa and sa:match('^:CASH:%s*(.+)$'),1e15)
  out.cashVC=number(vc and vc:match('^:CASHV:%s*(.+)$'),1e15)
  return out
 end
 local function identity()
  local own=payday.current and payday.current.owner;local srv=uiSkins.toolsHub.serverId()
  if type(own)~='string'or srv==nil then return end
  local n=own:match('|([^|]+)$')
  if type(n)~='string'or not n:match('^[%w_%-]+$')then return end
  local ok,found,id=pcall(sampGetPlayerIdByCharHandle,PLAYER_PED)
  if not ok or not found then return end
  local yes,actual=pcall(sampGetPlayerNickname,id)
  if not yes or n~=actual then return end
  return own,srv,n
 end
 function O.observe(style,_,text)
  if style~=0 and style~=2 and style~=4 and style~=5 then return false end
  local own,srv,n=identity();if not own then snap=nil;return false end
  if snap and (snap.owner~=own or snap.server~=srv)then snap=nil end
  local raw=type(text)=='string'and jsonTextUtf8(text)
  local data=O.parse(raw,n);if not data then return false end
  data.owner=own;data.server=srv;data.at=os.time();snap=data
  return true
 end
 function O.current(srv,now)
  local own,s,n=identity()
  if not own or s~=srv or not snap or snap.owner~=own or snap.nick~=n or snap.server~=srv or now<snap.at or now-snap.at>120 then return end
  return {nick=n,server=srv,at=snap.at,level=snap.level,job=snap.job,organization=snap.organization,rank=snap.rank,family=snap.family,cashSA=snap.cashSA,cashVC=snap.cashVC}
 end
end

uiSkins.autoSourceNotes={
 [0]='Источники: игровые окна и сообщения Arizona, локальные записи и указанные в разделах сайты.',
 [3]='Источник: модуль боевого пропуска. Без его файлов автоматические данные недоступны.',
 [6]='Источник: подтверждённые результаты крафта из игры.',
 [8]='Источники раздельно: пикап Центрального рынка, открытые лавки и архив Форумника GTA.',
 [9]='Источник: твои сохранённые наборы. Состав набора игра здесь не передаёт.',
 [10]='Источник: локальная конфигурация BROOKS Helper.',
 [11]='Источник: ArzHub. Очереди проверяются автоматически, пока раздел открыт.',
 [12]='Источник: архив Форумника GTA. Дата замера не равна времени проверки.',
 [13]='Источник: игровые сообщения о начислениях и наградах.',
 [14]='Источник: подтверждения добычи в игре. Только распознанные находки.',
 [15]='Источник: подтверждения сбора в игре. Только распознанные находки.',
 [16]='Источник: подтверждённые снимки твоих шкафов и багажников.',
 [17]='Источники: твои сохранённые вещи, игровые подтверждения и цены выбранного сервера.',
 [18]='Источники: окно средних цен автомобилей и видимые таблички предложений.',
 [19]='Источник: журнал начислений игры. Подтверждённые данные отделены от ручных записей.',
 [20]='Источник: видимые окна лавок. Продажа и скупка считываются отдельно.'
}

do
 local T={};uiSkins.trader=T
 local V,C=imgui.ImVec2,imgui.ImVec4
 local green=C(.76,.89,.25,1);local red=C(.98,.38,.38,1);local muted=C(.64,.67,.62,1)
 local labels={[0]={'Торговый центр','Контроль цен, сделок и дохода'},[8]={'Средние цены','Цены выбранного игрового сервера'},[12]={'История цен','Архив цен с датой наблюдения'},[13]={'Пейдей','Начисления и награды'},[20]={'Сканер лавок','Сохранённые наблюдения по ценам'},[21]={'Проверка лавки','Сравнение предложений и ориентиров'},[24]={'Telegram','Связь и уведомления'},[25]={'Скидки','Донат-магазин'},[26]={'Склад','Твои позиции и план продажи'},[27]={'Лавка','Текущие предложения и сравнение цен'},[28]={'Логи','Подтверждённые покупки и продажи'},[29]={'Оценка обмена','Сравни стоимость обеих сторон'},[30]={'Инвентарь','Подтверждённые снимки твоих хранилищ'},[23]={'Аксессуары','Справочник по работам'},[10]={'Настройки','Оформление и инструменты'},[18]={'АвтоБазар','Цены автомобилей'},[11]={'Серверы','Очереди и сервера'},[9]={'Мои сеты','Сохранённые наборы'},[31]={'История продаж','Подтверждённая выручка и последние продажи'},[32]={'FAQ','Помощь по разделам и источникам данных'},[33]={'Оценка инвентаря','Три ориентира цены с учётом заточки'}}
 local buf={};local rows={};local editing=nil;local owner,path;local status='';local period='today';local mode='all'
 local function trim(s)return tostring(s or ''):gsub('^%s+',''):gsub('%s+$','')end
 local function integer(v,min,max)
  v=tonumber((tostring(v or ''):gsub('%s',''))); if v and v>=min and v<=max and v==math.floor(v)then return v end
 end
 function T.calculate(cost,ask,qty,fee)
  cost=integer(cost,0,1e12);ask=integer(ask,1,1e12);qty=integer(qty,1,1e4);fee=tonumber(fee)
  if not cost or not ask or not qty or not fee or fee~=fee or fee<0 or fee>100 then return end
  local gross=ask*qty;local invested=cost*qty;if gross>1e15 or invested>1e15 then return end
  local net=math.floor(gross*(100-fee)/100+.5)
  return invested,gross,net,net-invested
 end
 local function input(id,hint,width)
  if not buf[id]then buf[id]=imgui.new.char[256]()end
  imgui.PushItemWidth(math.max(80,math.min(width or 360,imgui.GetContentRegionAvail().x-4)))
  imgui.InputTextWithHint('##trader_'..id,hint,buf[id],ffi.sizeof(buf[id]));imgui.PopItemWidth()
  return trim(ffi.string(buf[id]))
 end
 local function put(id,value)
  if not buf[id]then buf[id]=imgui.new.char[256]()end
  local s=tostring(value or '');ffi.fill(buf[id],ffi.sizeof(buf[id]));ffi.copy(buf[id],s,math.min(#s,ffi.sizeof(buf[id])-1))
 end
 local function money(n,c)return n and priceLabel(math.abs(n),c) or '—' end
 local function signed(n,c)return n and ((n<0 and '−'or n>0 and '+'or '')..money(n,c))or'—'end
 local function bind()
  local id=uiSkins.toolsHub.serverId()
  local who=payday.current and payday.current.owner
  if not who or id==nil then owner=nil;path=nil;rows={};return nil end
  local key=who..':'..id
  if owner~=key then
   editing=nil;owner=key;path=root..'/trader_plan_v1_'..sha256(key):sub(1,24)..'.json';rows={};buf={};status=''
   local data=readJsonFile(path,1048576)
   if type(data)=='table' and data.version==1 and type(data.rows)=='table'then
    for _,r in ipairs(data.rows)do
     if #rows>=500 then break end
     if type(r)=='table' and type(r.name)=='string' and #r.name<=180 and not r.name:find('[%c]')and T.calculate(r.cost,r.ask,r.qty,r.fee)then rows[#rows+1]=r end
    end
   end
  end
  return id
 end
 local function savePlan()
  if path and writeJsonFile(path,{version=1,rows=rows},1048576)then return true end
  status='Не удалось сохранить план';return false
 end
 local function textColor(value,n)
  imgui.TextColored(n and (n<0 and red or green)or muted,value)
 end
 local function card(id,title,value,n,width)
  imgui.PushStyleVarVec2(imgui.StyleVar.WindowPadding,V(12,10))
  imgui.BeginChild('##tradecard'..id,V(width,73),true,imgui.WindowFlags.AlwaysUseWindowPadding or 65536)
  imgui.TextDisabled(title)
  if headingFont then imgui.PushFont(headingFont)end
  textColor(value,n)
  if headingFont then imgui.PopFont()end
  imgui.EndChild();imgui.PopStyleVar()
 end
 local function stats()
  local p,s,np,ns,missing=0,0,0,0,0
  local id=uiSkins.toolsHub.serverId();local c=id==0 and 'VC$'or '$'
  if id==nil then return p,s,np,ns,missing,nil end
  for _,e in ipairs(payday:rows(period))do
   if e.kind=='sale'or e.kind=='purchase'then
    if e.kind=='sale'then ns=ns+1 else np=np+1 end
    if e.currency==c and type(e.amount)=='number'then if e.kind=='sale'then s=s+e.amount else p=p+e.amount end
    else missing=missing+1 end
   end
  end
  return p,s,np,ns,missing,id==0 and'vc'or'sa'
 end
 local function metrics()
  local p,s,np,ns,missing,c=stats()
  local w=imgui.GetContentRegionAvail().x
  local wide=w>=560;local cw=wide and math.floor((w-20)/3)or w
  card('1','ПОКУПКИ · '..np,c and money(p,c)or'—',nil,cw);if wide then imgui.SameLine()end
  card('2','ПРОДАЖИ · '..ns,c and money(s,c)or'—',s,cw);if wide then imgui.SameLine()end
  card('3','ДЕНЕЖНЫЙ ПОТОК',c and signed(s-p,c)or'—',s-p,cw)
  imgui.TextWrapped('Поступления минус расходы за период; это не прибыль по отдельным товарам.')
  if missing>0 then imgui.TextDisabled('Без подтверждённой суммы/валюты: '..missing)end
 end
 local function periods()
  for i,v in ipairs({{'Сегодня','today'},{'7 дней','week'},{'Всё время','all'}})do
   if i>1 then imgui.SameLine()end
   if period==v[2]then imgui.PushStyleColor(imgui.Col.Button,green);imgui.PushStyleColor(imgui.Col.Text,C(.07,.09,.04,1))end
   local hit=imgui.Button(v[1]..'##traderperiod'..i)
   if period==v[2]then imgui.PopStyleColor(2)end
   if hit then period=v[2]end
  end
 end
 local function col(values)
  for _,v in ipairs(values)do imgui.TextWrapped(tostring(v));imgui.NextColumn()end
 end
 function T.nav(label,id,active)
  local w=math.max(60,imgui.GetContentRegionAvail().x-2)
  imgui.PushStyleColor(imgui.Col.Button,active and green or C(.085,.09,.08,1))
  imgui.PushStyleColor(imgui.Col.ButtonHovered,active and C(.83,.95,.37,1)or C(.17,.20,.13,1))
  imgui.PushStyleColor(imgui.Col.ButtonActive,green)
  imgui.PushStyleColor(imgui.Col.Text,active and C(.07,.09,.04,1)or C(.83,.85,.80,1))
  local pressed=imgui.Button(label..'##traderNav'..id,V(w,29))
  imgui.PopStyleColor(4);return pressed
 end
 function T.header(id)
  local text=labels[id]or labels[0]
  if headingFont then imgui.PushFont(headingFont)end;imgui.Text(text[1]);if headingFont then imgui.PopFont()end
  imgui.TextDisabled(text[2]);imgui.Separator()
 end
 function T.home()
  periods();metrics()
  imgui.Spacing();imgui.TextColored(green,'ТОРГОВЛЯ')
  for i,v in ipairs({{'Склад и цены продажи',26},{'Текущая лавка',27},{'Инвентарь',30},{'Оценка инвентаря',33},{'Логи сделок',28},{'Проверка цен',21},{'Оценка обмена',29}})do
   local w=imgui.GetContentRegionAvail().x
   if imgui.Button(v[1]..'   >##traderhome'..i,V(math.max(100,w),38))then tab=v[2]end
  end
 end
 function T.stock()
  local id=bind();if id==nil then imgui.TextWrapped('Войди на сервер, чтобы открыть личный торговый склад.');return end
  local c=id==0 and'vc'or'sa'
  imgui.TextColored(green,'ПЛАН ПРОДАЖИ')
  local title=input('name','Название предмета',400)
  local cost=input('cost','Покупка за 1 шт.',200);imgui.SameLine();local ask=input('ask','Продажа за 1 шт.',200)
  local qty=input('qty','Количество',130);imgui.SameLine();local fee=input('fee','Комиссия, % (укажи)',175)
  local a,b,n,d=T.calculate(cost,ask,qty,fee)
  if a then imgui.TextWrapped('Вложения: '..money(a,c)..'  ·  Выручка: '..money(b,c));textColor('Ожидаемая прибыль: '..signed(d,c),d)end
  if imgui.Button((editing and 'Сохранить изменения' or 'Добавить в план')..'##traderadd')then
   if title=='' or #title>180 or title:find('[%c]') or a==nil then status='Укажи название, цену, количество и комиссию (0–100%).'
   elseif #rows>=500 and not editing then status='Лимит 500 позиций'
   else
    local r={name=title,cost=integer(cost,0,1e12),ask=integer(ask,1,1e12),qty=integer(qty,1,1e4),fee=tonumber(fee),at=os.time()}
    local i=editing or (#rows+1);local old=rows[i];rows[i]=r;if savePlan()then status='Позиция сохранена';editing=nil;put('name','')else rows[i]=old end
   end
  end
  if editing then imgui.SameLine();if imgui.Button('Отмена##traderCancel')then editing=nil;put('name','') end end;if status~=''then imgui.TextWrapped(status)end
  imgui.Separator()
  local q=priceFold(input('stockfilter','Поиск в плане',330))
  imgui.Columns(6,'##traderStock',false);col({'Предмет','Кол-во','Вложено','Продажа / шт.','Прибыль','Действие'});imgui.Separator()
  local rm=nil;local totalCount,totalCost,totalGross,totalNet,totalProfit=0,0,0,0,0
  for i,r in ipairs(rows)do
   if priceFold(r.name):find(q,1,true)then
    local cost,gross,net,profit=T.calculate(r.cost,r.ask,r.qty,r.fee)
    if cost then
     totalCount=totalCount+r.qty;totalCost=totalCost+cost;totalGross=totalGross+gross;totalNet=totalNet+net;totalProfit=totalProfit+profit;col({r.name,r.qty,money(cost,c),money(r.ask,c)})
     textColor(signed(profit,c),profit);imgui.NextColumn()
     if imgui.SmallButton('Править##traderEdit'..i)then editing=i;for _,k in ipairs({'name','cost','ask','qty','fee'})do put(k,r[k])end end;if imgui.SmallButton('Убрать##traderRm'..i)then rm=i end;imgui.NextColumn();imgui.Separator()
    end
   end
  end
  imgui.Columns(1)
  if rm then local old=table.remove(rows,rm);if not savePlan()then table.insert(rows,rm,old)else editing=nil end end;imgui.TextWrapped('По фильтру: '..totalCount..' шт. | Вложено: '..money(totalCost,c)..' | Выручка: '..money(totalGross,c)..' | После комиссии: '..money(totalNet,c));textColor('Плановая прибыль: '..signed(totalProfit,c),totalProfit)
  if #rows==0 then imgui.TextDisabled('План пуст. Добавь товар, стоимость и количество.')end
  imgui.TextWrapped('Это личный план. Ничего не выставляется на продажу автоматически.')
 end
 -- BROOKS buy-order planner. All game actions stay with the player.
 do
 local B={rows={},status='',budget=nil,owner=nil,preset='',editing=nil,catalog=nil,results=nil}
 T.buy=B
 local MAX=120
 local function amount(v,lo,hi)
  if type(v)=='string'then v=v:gsub('%s','');if not v:match('^%d+$')then return end end
  if type(v)=='number'or type(v)=='string'then v=tonumber(v);if v and v==math.floor(v)and v>=lo and v<=hi then return v end end
 end
 function T.buyRow(raw)
  if type(raw)~='table'or type(raw.name)~='string'or #raw.name==0 or #raw.name>180 or raw.name:find('[%c]')then return end
  local id=raw.id~=nil and amount(raw.id,1,2000000)or nil;if raw.id~=nil and not id then return end
  local qty,price=amount(raw.qty,1,100000),amount(raw.price,1,1e12)
  local filled=amount(raw.filled or 0,0,qty or 0)
  if not qty or not price or filled==nil or qty*price>1e15 then return end
  return {id=id,name=raw.name,qty=qty,price=price,filled=filled}
 end
 function T.buyTotals(list,budget)
  local total,remaining,units,filled=0,0,0,0
  for _,raw in ipairs(list or{})do
   local r=T.buyRow(raw);if not r then return end
   total=total+r.qty*r.price;remaining=remaining+(r.qty-r.filled)*r.price;units=units+r.qty;filled=filled+r.filled
   if total>1e15 then return end
  end
  local cash=amount(budget,0,1e15)
  return {total=total,remaining=remaining,units=units,filled=filled,cash=cash,balance=cash and cash-remaining or nil,allowed=cash~=nil and cash>=remaining}
 end
 function T.buyValidate(raw,reset)
  if type(raw)~='table'or raw.version~=1 or type(raw.rows)~='table'or #raw.rows>MAX then return end
  local list,seen={},{}
  for index,v in ipairs(raw.rows)do
   local r=T.buyRow(v);if not r then return end
   local key=r.id and 'id:'..r.id or 'name:'..priceFold(r.name)
   if seen[key]then return end;seen[key]=true
   if reset then r.filled=0 end;list[index]=r
  end
  local count=0;for k in pairs(raw.rows)do if type(k)~='number'or k%1~=0 or k<1 or k>#list then return end;count=count+1 end
  if count~=#list or not T.buyTotals(list,nil)then return end
  return list
 end
 function T.buyMove(list,i,dir)
  if dir~=1 and dir~=-1 then return false end
  if not amount(i,1,#list)or not list[i+dir]then return false end
  list[i],list[i+dir]=list[i+dir],list[i];return true
 end
 function T.buyCatalog(raw)
  local out={}
  for k,v in pairs(type(raw)=='table'and raw or{})do
   local id=amount(k,1,2000000);local name=type(v)=='table'and v[1]
   if id and type(name)=='string'and #name>0 and #name<=180 and not name:find('[%c]')then out[#out+1]={id=id,name=name,fold=priceFold(name)}end
   if #out>=22000 then break end
  end
  table.sort(out,function(a,b)if a.fold==b.fold then return a.id<b.id end;return a.fold<b.fold end)
  return out
 end
 function T.buySearch(list,query,limit)
  local out={};local term=priceFold(query or'');local exact=amount(term,1,2000000)
  if #term<2 and not exact then return out,0 end
  local total=0;for _,r in ipairs(list or{})do if (exact and r.id==exact)or (not exact and r.fold:find(term,1,true))then total=total+1;if #out<(limit or 60)then out[#out+1]=r end end end
  return out,total
 end
 local function save()
  if not B.path then return false end
  if writeJsonFile(B.path,{version=1,rows=B.rows,budget=B.budget},1048576)then return true end
  B.status='Не удалось сохранить. Предыдущий файл не меняю.';return false
 end
 local function bindBuy()
  local srv=uiSkins.toolsHub.serverId();local own=payday.current and payday.current.owner
  if not own or srv==nil then B.owner=nil;B.path=nil;B.rows={};B.budget=nil;B.editing=nil;return end
  local key=own..':'..srv
  if key~=B.owner then
   B.owner=key;B.path=root..'/buy_plan_v1_'..sha256(key):sub(1,24)..'.json';B.rows={};B.budget=nil;B.editing=nil;B.selected=nil;B.status='';B.term=nil;B.results=nil
   for _,k in ipairs({'buyname','buyqty','buyprice','buybudget','buysearch','buypreset','buyfilled'})do put(k,'')end
   local r=readJsonFile(B.path,1048576);local rows=T.buyValidate(r,false)
   if rows then B.rows=rows;B.budget=amount(r.budget,0,1e15);if B.budget then put('buybudget',B.budget)end end
  end
  return srv
 end
 local function selectRow(r,index)
  B.editing=index;B.selected=r and r.id or nil;B.selectedName=r and r.name or nil;put('buyname',r and r.name or'');put('buyqty',r and r.qty or'');put('buyprice',r and r.price or'');put('buyfilled',r and r.filled or 0)
 end
 local function presetPath(name)
  if type(name)~='string'or #name<1 or #name>32 or not name:match('^[%w_-]+$')then return end
  return root..'/brooks_buy_preset_'..name..'.json'
 end
 function T.buyPresetFile(name)return presetPath(name)end
 local buyIcons={};local buyIconCount=0
 local function buyIcon(id)
  if uiSkins.vice and uiSkins.vice.icon then return uiSkins.vice.icon(id) end
  if not amount(id,1,2000000)or buyIconCount>=120 then return end
  if buyIcons[id]==nil then
   local path=getWorkingDirectory()..'/config/Cripto_Shewa/scan-icons-v1/'..id..'.png'
   local ok,t=pcall(imgui.CreateTextureFromFile,path);buyIcons[id]=ok and t or false
   if buyIcons[id]then buyIconCount=buyIconCount+1 end
  end
  return buyIcons[id]or nil
 end
 function T.buyDraw()
  local srv=bindBuy();if srv==nil then imgui.TextWrapped('Войди в игру, чтобы открыть свой план скупки.');return end
  local c=srv==0 and'vc'or'sa'
  imgui.TextColored(green,'СКУПКА • БЮДЖЕТ И СПИСОК')
  imgui.TextWrapped('Готовь список по игровому каталогу. Количество и цену вводишь один раз. Игровые заявки выставляешь вручную; прогресс отмечаешь после покупки.')
  local budgetText=input('buybudget','Деньги на скупку (сейчас)',260)
  local po=uiSkins.ownProfile and uiSkins.ownProfile.current(srv,os.time())
  local observed=nil;if po then if srv==0 then observed=po.cashVC else observed=po.cashSA end end
  if observed~=nil then
   imgui.TextDisabled('Наличные из открытого игрового профиля: '..money(observed,c)..' · '..os.date('%H:%M:%S',po.at))
   if imgui.SmallButton('Использовать эту сумму##buy_use_cash')then local old=B.budget;B.budget=observed;if save()then put('buybudget',observed);B.status='Бюджет взят из наблюдаемого профиля.'else B.budget=old end end
  else imgui.TextDisabled('Открой свою статистику (/stats) вручную, чтобы взять наличные из игры, или введи сумму.')end
  if imgui.Button('Сохранить бюджет##buy_budget')then local v=amount(budgetText,0,1e15);if v then local old=B.budget;B.budget=v;if not save()then B.budget=old else B.status='Бюджет сохранён.'end else B.status='Введи целое количество игровой валюты.'end end
  local sum=T.buyTotals(B.rows,B.budget)
  if sum then imgui.TextWrapped('План: '..money(sum.total,c)..'   ·   Осталось купить на '..money(sum.remaining,c));textColor(sum.balance~=nil and('Остаток бюджета: '..signed(sum.balance,c))or'Бюджет не задан.',sum.balance);imgui.TextWrapped('Предметы: '..sum.filled..' / '..sum.units..' (отмечено вручную)') end
  if imgui.Button('Обновить каталог##buycat')or B.catalog==nil then
   B.catalog=T.buyCatalog(readJsonFile(root..'/my-stuff-catalog-v1.json',1048576)or{});B.term=nil;B.results=nil
  end
  imgui.TextDisabled('Локальный игровой каталог: '..#B.catalog..' позиций; наличие в лавке проверяй в игре.')
  local query=input('buysearch','Название или ID предмета',350)
  if B.term~=query or not B.results then B.term=query;B.results,B.matches=T.buySearch(B.catalog,query,60)end
  if #B.results>0 then
   imgui.TextDisabled('Найдено '..B.matches..'; показано '..#B.results..'. Уточни поиск по названию или ID.')
   for _,v in ipairs(B.results)do if imgui.Button(v.name..'  [ID '..v.id..']##buycat'..v.id,V(-1,28))then selectRow({id=v.id,name=v.name},nil)end end
  elseif query~='' then imgui.TextDisabled('Нет совпадений. Можно ввести название вручную.')end
  imgui.Separator()
  imgui.TextColored(green,B.editing and 'ИЗМЕНИТЬ ПОЗИЦИЮ' or 'НОВАЯ ПОЗИЦИЯ')
  local title=input('buyname','Название предмета',420);local qty=input('buyqty','Количество',150);imgui.SameLine();local price=input('buyprice','Цена за штуку',220)
  if B.editing then input('buyfilled','Уже куплено (отметить вручную)',220)end
  local filled=nil
  -- The editable buffer is used directly, without a second input field.
  if B.editing then filled=buf.buyfilled and trim(ffi.string(buf.buyfilled))or '0' end
  local selected=B.selected;if selected and B.selectedName~=title then selected=nil end
  local r=T.buyRow({id=selected,name=title,qty=qty,price=price,filled=filled or 0})
  local quote;local pickup=uiSkins.pickupPrices
  if title~=''and pickup and type(pickup.smartQuote)=='function'then local ok,v=pcall(pickup.smartQuote,srv,title,c,os.time());if ok then quote=v end end
  if quote then imgui.TextDisabled('Последняя подтверждённая цена ЦР: '..money(quote,c));if imgui.SmallButton('Подставить цену ЦР##buyquote')then put('buyprice',quote)end end
  if r then imgui.TextWrapped('Стоимость позиции: '..money(r.qty*r.price,c))end
  if imgui.Button((B.editing and 'Сохранить позицию' or'Добавить в список')..'##buyadd',V(-1,36))then
   if not r then B.status='Проверь название, количество, цену и купленное количество.'
   elseif #B.rows>=MAX and not B.editing then B.status='Лимит '..MAX..' позиций.'
   else
    local index=B.editing or #B.rows+1;local old=B.rows[index];B.rows[index]=r
    local valid=T.buyValidate({version=1,rows=B.rows},false)
    local plan=T.buyTotals(B.rows,B.budget)
    if not valid or not plan then B.rows[index]=old;B.status='Дубликат или превышен допустимый размер плана.'
    elseif B.budget~=nil and not plan.allowed then B.rows[index]=old;B.status='Скупка превышает введённый бюджет.'
    elseif save()then B.status='Позиция сохранена.';selectRow(nil,nil)
    else B.rows[index]=old end
   end
  end
  if B.editing and imgui.Button('Отмена##buycancel')then selectRow(nil,nil)end
  imgui.Separator();imgui.TextColored(green,'СПИСОК ДЛЯ СКУПКИ')
  local action,index=nil,nil
  for i,v in ipairs(B.rows)do
   local tex=buyIcon(v.id);if tex then imgui.Image(tex,V(44,44));imgui.SameLine()end
   imgui.TextWrapped(i..'. '..v.name..' — '..v.qty..' × '..money(v.price,c)..' = '..money(v.qty*v.price,c))
   imgui.TextDisabled('Куплено '..v.filled..' / '..v.qty..' · осталось '..(v.qty-v.filled))
   if imgui.SmallButton('Править##buyedit'..i)then selectRow(v,i)end;imgui.SameLine()
   if imgui.SmallButton('Вверх##buyup'..i)then action,index='up',i end;imgui.SameLine()
   if imgui.SmallButton('Вниз##buydown'..i)then action,index='down',i end;imgui.SameLine()
   if imgui.SmallButton('Убрать##buyrm'..i)then action,index='rm',i end
   imgui.Separator()
  end
  if action then
   if action=='rm'then local old=table.remove(B.rows,index);if not save()then table.insert(B.rows,index,old)end
   else local dir=action=='up'and-1 or 1;if T.buyMove(B.rows,index,dir)and not save()then T.buyMove(B.rows,index+dir,-dir)end end
   selectRow(nil,nil)
  end
  if #B.rows==0 then imgui.TextDisabled('Список пуст.')end
  local preset=input('buypreset','Имя пресета (латиница, цифры, _)',300);local p=presetPath(preset)
  if imgui.Button('Сохранить пресет##buysave')then
   local v=T.buyValidate({version=1,rows=B.rows},true)
   if not p then B.status='Имя пресета: 1–32 буквы латиницей, цифры, _ или -.'
   elseif v and writeJsonFile(p,{version=1,rows=v},1048576)then B.status='Пресет сохранён: brooks_buy_preset_'..preset..'.json'
   else B.status='Не получилось сохранить пресет.'end
  end
  imgui.SameLine();if imgui.Button('Загрузить пресет##buyload')then
   local v=p and T.buyValidate(readJsonFile(p,1048576),true);local totals=v and T.buyTotals(v,B.budget)
   if not v or not totals then B.status='Пресет не найден или повреждён.'
   elseif B.budget~=nil and not totals.allowed then B.status='Пресет превышает введённый бюджет.'
   else local old=B.rows;B.rows=v;if save()then B.status='Пресет загружен.';selectRow(nil,nil)else B.rows=old end end
  end
  imgui.TextDisabled('Пресет — обычный JSON без имени игрока и бюджета.')
  if B.status~=''then imgui.TextWrapped(B.status)end
 end
 end
 -- Local snapshot of the inventory that the player opened themselves. No game actions.
 local invPart,invSnapshot,invAccount,invCatalog,invCache
 local invNotice='Открой свой инвентарь вручную, затем /invprice.'
 T.invScan={state='idle',count=0}
 function T.invReport(text,announce)
  if announce then pcall(say,text)end
  if boot and boot.record then pcall(function()boot:record('inventory-status',text)end)end
 end
 function T.scanFinish(state,now,notice,count,expected)
  local report=T.invScan.armed
  T.invScan.state=state;T.invScan.ended=now;T.invScan.count=count or T.invScan.count or 0
  T.invScan.expected=expected or T.invScan.expected;T.invScan.armed=false
  invNotice=notice
  T.invReport(notice..' Слотов: '..T.invScan.count..(T.invScan.expected and ' / '..T.invScan.expected or '')..'. Время: '..math.max(0,now-(T.invScan.started or now))..' сек.',report)
 end
 local basicResources={[594]=true,[595]=true,[596]=true,[1187]=true,[7424]=true,[7425]=true}
 local function invIdentity()
  local srv=uiSkins.toolsHub.serverId();local who=payday.current and payday.current.owner
  return who and srv~=nil and tostring(who)..':'..srv or nil,srv
 end
 local function invResetAccount()
  local account,srv=invIdentity()
  if account~=invAccount then invAccount=account;invPart=nil;invSnapshot=nil;invCache=nil;T.invScan={state='idle',count=0};invNotice='Открой инвентарь вручную, затем /invprice.' end
  return account,srv
 end
 function T.beginInventoryScan(now)
  local account=invResetAccount()
  if not account then invNotice='Войди на сервер.';return false end
  invPart=nil;invSnapshot=nil;invCache=nil
  T.invScan={state='waiting',count=0,started=now,armed=true}
  invNotice='Ожидаю открытие твоего инвентаря (30 сек.).'
  T.invReport('Начало проверки: открой обычный инвентарь вручную. Результат появится в чате.',true)
  return true
 end
 function T.inventoryTick(now)
  if T.invScan.state=='waiting' and now-(T.invScan.started or now)>=30 then
   T.scanFinish('timeout',now,'Инвентарь не получен за 30 сек. Повтори проверку.',0)
  elseif T.invScan.state=='reading' and invPart and now-invPart.at>5 then
   local p=invPart;invPart=nil;invSnapshot=nil;invCache=nil
   T.scanFinish('error',now,'Пакет оборвался. Полный снимок не получен.',p.count,p.expected)
  end
 end
 function T.inventoryScanStatus(now)
  T.inventoryTick(now)
  local p=T.invScan
  local age=invSnapshot and math.max(0,now-invSnapshot.at) or nil
  local state=p.state
  if (state=='complete' or state=='partial') and (not age or age>120)then state='expired' end
  local count=p.count or 0
  return {state=state,count=count,expected=p.expected,elapsed=math.max(0,(p.ended or now)-(p.started or now)),age=age,
   fraction=p.expected and p.expected>0 and math.min(1,count/p.expected) or nil,armed=p.armed==true}
 end
 local function numberField(d,keys,lo,hi)
  local out
  for _,key in ipairs(keys)do
   if d[key]~=nil then
    local raw=d[key];if type(raw)=='string'then raw=raw:match('^%+?(%d+)$')end
    local n=integer(raw,lo,hi)
    if n==nil or out~=nil and out~=n then return nil,false end
    out=n
   end
  end
  return out,true
 end
 local function qualityField(d)
  local v
  for _,k in ipairs({'quality','grade','qualityLevel'})do
   if d[k]~=nil then
    local s=d[k]
    if type(s)~='number'and type(s)~='string'then return nil,false end
    s=tostring(s)
    if #s>32 or s:find('[%c]')or v and v~=s then return nil,false end
    v=s
   end
  end
  return v,true
 end
 function T.inventoryItem(item,meta)
  if type(item)~='table'then return end
  local id,valid=numberField(item,{'item','itemId','item_id'},0,2000000)
  if not valid or id==nil then return end
  if id==0 then return {id=0}end
  local qty,qtyOK=numberField(item,{'amount','count','quantity'},1,10000000)
  local enchant,enchOK=numberField(item,{'enchant','enchantment','upgrade'},0,100)
  local quality,qOK=qualityField(item)
  local stack=type(meta)=='table' and integer(meta[2],1,10000000)or nil
  local plain=basicResources[id]==true and quality==nil and (enchant==nil or enchant==0) and enchOK and qOK
  if plain and enchant==nil then enchant=0 end
  if qty==nil and qtyOK and stack==1 then qty=1 end
  local name=uiSkins.itemName(id)or(type(meta)=='table'and meta[1])or('Предмет ID '..id)
  if type(name)~='string'or #name>210 or name:find('[%c]')then name='Предмет ID '..id end
  return {id=id,name=name,qty=qtyOK and qty or nil,enchant=enchOK and enchant or nil,quality=quality,qualityKnown=qOK,plain=plain,locked=item.available==false or item.available==0}
 end
 function T.inventoryRows(slots)
  local result={}
  for _,item in pairs(slots)do
   if item.id>0 then
    local key=table.concat({item.id,tostring(item.enchant or '?'),tostring(item.quality or '-'),tostring(item.qualityKnown),tostring(item.locked)},':')
    local row=result[key]
    if not row then row={id=item.id,name=item.name,qty=0,enchant=item.enchant,quality=item.quality,qualityKnown=item.qualityKnown,plain=item.plain,locked=item.locked,uncertain=false};result[key]=row end
    if item.qty then row.qty=row.qty+item.qty else row.uncertain=true end
   end
  end
  local rows={}
  for _,row in pairs(result)do rows[#rows+1]=row end
  table.sort(rows,function(a,b)if a.name==b.name then return (a.enchant or -1)<(b.enchant or -1)end;return a.name<b.name end)
  return rows
 end
 function T.inventoryEvent(args,now)
  local account,srv=invResetAccount()
  if not account or type(args)~='table'or #args>128 then return false end
  if args.action~=nil then args={args}end
  local got=false
  for _,ev in ipairs(args)do
   local d=type(ev)=='table'and ev.data
   if type(d)=='table'and tonumber(d.type)==1 then
    local action=tonumber(ev.action)
    if action==0 and type(d.items)=='table' then
     invSnapshot=nil;invCache=nil
     if not invPart or now-invPart.at>5 or now<invPart.at then
       invPart={at=now,slots={},count=0,invalid=false}
       if T.invScan.state~='waiting' then T.invScan={state='reading',started=now,count=0,armed=false} end
       T.invScan.state='reading'
       if T.invScan.armed then T.invReport('Инвентарь найден. Считываю слоты...',true)end
      end
     local p=invPart;p.at=now
     local expected,ok=numberField(d,{'slotCount','totalSlots'},0,320)
     if not ok or expected and p.expected and expected~=p.expected then p.invalid=true end
     p.expected=expected or p.expected
     if #d.items>320 or next(d.items)and #d.items==0 then p.invalid=true end
     if not invCatalog then invCatalog=readJsonFile(root..'/my-stuff-catalog-v1.json',1048576)or{} end
     local n=0
     for k,item in pairs(d.items)do
      n=n+1
      if type(k)~='number'or k%1~=0 or k<1 or k>#d.items or n>320 or type(item)~='table'then p.invalid=true;break end
      local slot,slotOK=numberField(item,{'slot','slotId'},0,319)
      local rawId=numberField(item,{'item','itemId','item_id'},0,2000000)
      local r=T.inventoryItem(item,rawId and invCatalog[tostring(rawId)]or nil)
      if not slotOK or slot==nil or not r or p.slots[slot] or p.expected and slot>=p.expected then p.invalid=true;break end
      p.slots[slot]=r;p.count=p.count+1
      if p.count>320 then p.invalid=true;break end
     end
     if n~=#d.items then p.invalid=true end
     T.invScan.count=p.count;T.invScan.expected=p.expected;invNotice='Читаю открытые слоты инвентаря.'
    elseif action==1 then
     local p=invPart;invPart=nil
     if p and not p.invalid and now>=p.at and now-p.at<=5 then
      local expected,ok=numberField(d,{'slotCount','totalSlots'},0,320)
      if not ok or expected and p.expected and expected~=p.expected then T.scanFinish('error',now,'Размер инвентаря не совпал. Открой снова.',p.count,p.expected)
      else
       expected=expected or p.expected
       local complete=expected~=nil and p.count==expected
       if complete then for i=0,expected-1 do if not p.slots[i]then complete=false;break end end end
       if p.count>0 or expected==0 then
        invSnapshot={at=now,rows=T.inventoryRows(p.slots),slots=p.count,complete=complete,server=srv,account=account,personalSlots=p.slots}
        invCache=nil;T.scanFinish(complete and 'complete'or'partial',now,complete and 'ГОТОВО: полный снимок получен. Введи /invprice.'or'ЧАСТИЧНО: только видимые слоты. Введи /invprice.',p.count,expected)
        got=true
       else T.scanFinish('error',now,'Снимок без слотов; данные не подтверждены.',p.count,expected) end
      end
     else T.scanFinish('error',now,'Полный пакет не подтверждён. Открой инвентарь снова.',p and p.count or 0,p and p.expected)end
    elseif action==2 then
     invPart=nil;invSnapshot=nil;invCache=nil;T.invScan={state='changed',count=0,started=now,ended=now};invNotice='Содержимое изменилось. Открой инвентарь заново для свежей оценки.'
    end
   end
  end
  return got
 end
 function T.ownInventory(nick,wantedServer,now)
  local account,srv=invResetAccount()
  local owner=payday.current and payday.current.owner
  if not account or srv~=wantedServer or type(owner)~='string' or owner:match('|([^|]+)$')~=nick then return end
  local s=invSnapshot
  if not s or s.account~=account or s.server~=srv or now<s.at or now-s.at>120 then return end
  local rows={}
  for slot,r in pairs(s.personalSlots or {})do
   if type(r)=='table' and type(r.id)=='number' and r.id>0 then
    rows[#rows+1]={slot=tostring(slot),id=r.id,name=r.name,qty=r.qty,enchant=r.enchant,quality=r.quality,qualityKnown=r.qualityKnown,plain=r.plain,locked=r.locked,condition=nil}
   end
  end
  table.sort(rows,function(a,b)return tonumber(a.slot)<tonumber(b.slot)end)
  return {at=s.at,server=srv,nick=nick,rows=rows,slots=s.slots,complete=s.complete}
 end
 function T.observeInventory(raw)
  local args=uiSkins.marketParser.inventoryPayload(raw)
  if args then return T.inventoryEvent(args,os.time())end
 end
 function T.valueRow(r,srv,currency,now)
  if r.locked then return nil,'недоступен' end
  if r.uncertain or not r.qty or r.qty<=0 then return nil,'нет количества' end
  if not r.qualityKnown then return nil,'качество не подтверждено' end
  if r.enchant==nil then return nil,'заточка не указана' end
  local q=uiSkins.marketParser.inventoryQuote(srv,r.id,r.enchant,r.quality,currency,now,r.plain)
  if not q then return nil,'нет точной цены' end
  if q.high*r.qty>1e15 then return nil,'сумма вне диапазона' end
  return {low=q.low*r.qty,mid=q.mid*r.qty,high=q.high*r.qty,unit=q,qty=r.qty}
 end
 function T.inventoryValue()
  local account,srv=invResetAccount()
  imgui.TextColored(green,'ОЦЕНКА ЛИЧНОГО ИНВЕНТАРЯ')
  imgui.TextWrapped('1. Начать проверку  →  2. Открой игровой инвентарь  →  3. Дождись сообщения и введи /invprice.')
  if not account then imgui.TextDisabled('Войди на сервер.');return end
  local now=os.time()
  if imgui.Button('НАЧАТЬ ПРОВЕРКУ##invClose',V(245,39))then if T.beginInventoryScan(now)then opened[0]=false end end
  imgui.SameLine();if imgui.Button('Очистить##invReset',V(105,39))then invPart=nil;invSnapshot=nil;invCache=nil;T.invScan={state='idle',count=0};invNotice='Открой инвентарь заново.'end
  local st=T.inventoryScanStatus(now)
  local titles={idle='ОЖИДАНИЕ ПРОВЕРКИ',waiting='ОЖИДАЮ ИНВЕНТАРЬ',reading='СЧИТЫВАНИЕ',complete='ГОТОВО · ПОЛНЫЙ СНИМОК',partial='ГОТОВО · ЧАСТИЧНО',expired='СНИМОК УСТАРЕЛ',changed='ИНВЕНТАРЬ ИЗМЕНИЛСЯ',error='ОШИБКА СЧИТЫВАНИЯ',timeout='ИСТЕКЛО ВРЕМЯ'}
  imgui.Separator()
  imgui.TextColored(st.state=='complete' and green or (st.state=='error'or st.state=='timeout'or st.state=='expired')and red or accent,titles[st.state]or titles.idle)
  imgui.TextWrapped(invNotice)
  local count='Слотов: '..st.count..(st.expected and ' / '..st.expected or ' · общий объём неизвестен')
  if st.fraction then imgui.ProgressBar(st.fraction,V(-1,25),count)
  else imgui.Text(count)end
  imgui.TextDisabled('Время: '..st.elapsed..' сек.'..(st.state=='waiting' and ' · Осталось: '..math.max(0,30-st.elapsed)..' сек.'or'')..(st.age and ' · Снимок: '..st.age..' сек. назад'or''))
  uiSkins.marketParser.refreshInventoryExternal(srv,now)
  imgui.TextWrapped('ЦЕНЫ · '..uiSkins.marketParser.inventoryExternalStatus(srv,now))
  imgui.Separator()
  local s=invSnapshot
  if not s or s.server~=srv or now<s.at or now-s.at>120 then
   imgui.TextWrapped('Нужен свежий снимок (до 2 минут). Открой инвентарь в игре и дождись загрузки списка.');return
  end
  local currency=srv==0 and 'vc'or'sa'
  local cache=invCache
  if not cache or cache.snap~=s or now-cache.at>=3 then
   cache={snap=s,at=now,rows={},low=0,mid=0,high=0,unknown=0,known=0}
   for _,r in ipairs(s.rows)do
    local v,why=T.valueRow(r,srv,currency,now)
    if v then cache.known=cache.known+1;cache.low=cache.low+v.low;cache.mid=cache.mid+v.mid;cache.high=cache.high+v.high else cache.unknown=cache.unknown+1 end
    cache.rows[#cache.rows+1]={r=r,v=v,why=why}
   end
   invCache=cache
  end
  imgui.TextWrapped('Сервер: '..srv..' · '..os.date('%H:%M:%S',s.at)..' · Считано слотов: '..s.slots..' · Позиций: '..#s.rows)
  if not s.complete then imgui.TextColored(red,'Неподтверждённая полнота: итоги только по считанным позициям.')end
  local w=imgui.GetContentRegionAvail().x;local wide=w>=560;local cw=wide and math.floor((w-20)/3)or w
  card('inv1','БЫСТРАЯ ПРОДАЖА',cache.known>0 and money(cache.low,currency)or'Нет цен',nil,cw);if wide then imgui.SameLine()end
  card('inv2','ПО РЫНКУ',cache.known>0 and money(cache.mid,currency)or'Нет цен',cache.known>0 and cache.mid or nil,cw);if wide then imgui.SameLine()end
  card('inv3','ПОДОРОЖЕ',cache.known>0 and money(cache.high,currency)or'Нет цен',nil,cw)
  imgui.TextWrapped('С ценой: '..cache.known..' · Без надёжной оценки: '..cache.unknown..'. Итоги без комиссии; не гарантия продажи.')
  if #cache.rows>0 then imgui.ProgressBar(cache.known/#cache.rows,V(-1,22),'Подтверждены цены: '..cache.known..' / '..#cache.rows)end
  if cache.unknown>0 then imgui.TextColored(red,'Неполная оценка — цены без подтверждения не входят в итог.')end
  local q=priceFold(input('invvaluer','Поиск по названию или ID',340))
  imgui.Columns(6,'##invValueTable',false);col({'Предмет / заточка','Кол-во','Быстро / шт.','Рынок / шт.','Дороже / шт.','Партия по рынку'});imgui.Separator()
  for _,entry in ipairs(cache.rows)do
   local r,v=entry.r,entry.v
   if q==''or priceFold(r.name):find(q,1,true)or tostring(r.id)==q then
    local title=r.name..' · '..(r.enchant~=nil and '+'..r.enchant or '?')..(r.quality and ' · кач. '..r.quality or '')
    if v then
     col({title,r.qty,money(v.unit.low,currency),money(v.unit.mid,currency),money(v.unit.high,currency),money(v.mid,currency)..' · '..v.unit.source..' '..os.date('%H:%M',v.unit.at)})
    else col({title,r.uncertain and 'неизв.' or r.qty,'—','—','—',entry.why})end
   end
  end
  imgui.Columns(1)
  imgui.TextWrapped('Источник: свежие предложения Arizona Market или одинаковые варианты в открытых лавках (не менее 3 продавцов), либо пикап ЦР для обычных ресурсов. ±10% от пикапа — ориентиры, а не наблюдённые котировки.')
 end
 function T.inventory()
  local id=bind();if id==nil then imgui.TextWrapped('Сначала зайди на сервер.');return end
  local places=uiSkins.myStuff.snapshots()or{}
  local q=priceFold(input('inventoryfilter','Поиск по названию или ID',350))
  imgui.TextDisabled('Сохранённые снимки хранилищ · не полный текущий инвентарь')
  imgui.Columns(4,'##traderInv',false);col({'Предмет','Количество','Хранилище','Дата снимка'});imgui.Separator()
  local shown=0
  for _,place in ipairs(places)do
   for _,r in ipairs(place.rows or {})do
    if shown<200 and (priceFold(r.name):find(q,1,true)or (q~=''and tostring(r.id)==q))then
     col({r.name..(r.id and ' · ID '..r.id or '')..(r.quality and ' · качество '..r.quality or ''),uiSkins.myStuff.qty(r),place.title or place.tag or 'Хранилище',os.date('%d.%m %H:%M',place.ts)})
     shown=shown+1
    end
   end
  end
  imgui.Columns(1)
  if shown==0 then imgui.TextWrapped('Нет подтверждённых снимков для текущего аккаунта или по поиску.')end
  if shown==200 then imgui.TextDisabled('Показано первые 200; уточни поиск.')end
 end
 -- Trade journal pagination: bounded rows, preserves original history.
 local tradePages={}
 function T.tradePage(rows,which,q,page,size,fold)
  size=math.max(1,math.min(80,math.floor(tonumber(size)or 40)))
  page=math.max(1,math.floor(tonumber(page)or 1))
  q=type(q)=='string'and q or ''
  fold=fold or priceFold
  local function match(e)
   return type(e)=='table' and (e.kind=='sale'or e.kind=='purchase') and (which=='all'or which==e.kind)
    and (q==''or fold(type(e.raw)=='string'and e.raw or ''):find(q,1,true)~=nil)
  end
  local n,result=0,{}
  local begin=(page-1)*size+1;local finish=page*size
  for _,e in ipairs(rows or {})do
   if match(e)then n=n+1;if n>=begin and n<=finish then result[#result+1]=e end end
  end
  local max=math.max(1,math.ceil(n/size))
  if page>max then return T.tradePage(rows,which,q,max,size,fold)end
  return {rows=result,total=n,page=page,pages=max}
 end
 local function tradeView(key,which,q)
  local ctx=payday.current
  local now=os.time()
  local prev=tradePages[key]
  local same=prev and prev.owner==ctx and prev.period==period and prev.which==which and prev.q==q
  local page=same and prev.page or 1
  local serial=ctx and ctx.nextId or 0
  local count=ctx and #(ctx.events or {}) or 0
  local function update(p)
   local result=T.tradePage(payday:rows(period),which,q,p,40)
   result.owner=ctx;result.period=period;result.which=which;result.q=q;result.serial=serial;result.count=count;result.at=now
   tradePages[key]=result;return result
  end
  if not same or prev.serial~=serial or prev.count~=count or prev.at~=now then prev=update(page)end
  if imgui.Button('<##tradePrev'..key,imgui.ImVec2(38,28))and prev.page>1 then prev=update(prev.page-1)end
  imgui.SameLine();imgui.Text('Страница '..prev.page..' / '..prev.pages..' | Записей: '..prev.total);imgui.SameLine()
  if imgui.Button('>##tradeNext'..key,imgui.ImVec2(38,28))and prev.page<prev.pages then prev=update(prev.page+1)end
  return prev
 end
 function T.logs()
  periods();metrics()
  for i,v in ipairs({{'Все','all'},{'Покупки','purchase'},{'Продажи','sale'}})do
   if i>1 then imgui.SameLine()end;if imgui.Button(v[1]..'##traderlog'..i)then mode=v[2]end
  end
  local q=priceFold(input('logfilter','Поиск по журналу',350))
  local view=tradeView('logs',mode,q)
  imgui.Columns(4,'##traderLogs',false);col({'Дата','Операция','Сообщение игры','Сумма'});imgui.Separator()
  local count=0
  for _,e in ipairs(view.rows)do
   if (e.kind=='sale'or e.kind=='purchase')and (mode=='all'or mode==e.kind)and priceFold(e.raw or''):find(q,1,true) then
    count=count+1
    col({os.date('%d.%m %H:%M',e.ts),e.kind=='sale'and'Продажа' or 'Покупка',e.raw or'—'})
    local c=e.currency=='VC$'and'vc'or e.currency=='$'and'sa'or nil
    local delta=c and type(e.amount)=='number'and(e.kind=='sale'and e.amount or -e.amount)or nil
    textColor(delta and signed(delta,c)or'—',delta);imgui.NextColumn();imgui.Separator()
   end
  end
  imgui.Columns(1);if count==0 then imgui.TextDisabled('Нет распознанных сделок за выбранный период.')end
 end
 function T.sales()
  periods()
  local p,s,np,ns,missing,c=stats()
  local w=imgui.GetContentRegionAvail().x
  card('sales','ВЫРУЧКА · '..ns,c and money(s,c)or'—',s,w)
  imgui.TextWrapped('Продажи по сообщениям игры. Себестоимость неизвестных товаров не выдумывается.')
  local q=priceFold(input('salesfilter','Поиск по продажам',350))
  local view=tradeView('sales','sale',q)
  imgui.Columns(3,'##traderSales',false);col({'Дата','Сообщение игры','Сумма'});imgui.Separator()
  local count=0
  for _,e in ipairs(view.rows)do
   if e.kind=='sale' and priceFold(e.raw or''):find(q,1,true)then
    count=count+1
    col({os.date('%d.%m %H:%M',e.ts),e.raw or'—'})
    local cur=e.currency=='VC$'and'vc'or e.currency=='$'and'sa'or nil
    local delta=cur and type(e.amount)=='number'and e.amount or nil
    textColor(delta and signed(delta,cur)or'—',delta);imgui.NextColumn();imgui.Separator()
   end
  end
  imgui.Columns(1);if count==0 then imgui.TextDisabled('Пока нет подтверждённых продаж.')end
 end
 -- BROOKS Knowledge Center: offline reference, not observed guard status.
 local knowledge={
  {id='start',title='Первый запуск и обновления',tags='brooks установка загрузка автообновление очередь',body='Открой /brooks. В Настройках есть проверка обновления. Новая стабильная версия показывается отдельным окном; можно отложить её или напомнить через 30 минут.'},
  {id='scan',title='Один скан: профиль, инвентарь и имущество',tags='скан персонаж сервер ранг задания вещи',body='После входа нажми «Сканировать». Сверяются персонаж, сервер и сохранённые снимки. Проверь дату снимка. Если поле не подтверждено, BROOKS не подставляет ноль и не считает чужие данные.'},
  {id='value',title='Рыночная стоимость и заточка',tags='рынок цены заточка оценка',body='Сравни текущую цену за штуку и качество вещи. Стоимость без подтверждённой цены или количества не входит в итог. Сведения о предложениях не гарантируют продажу по этой цене.'},
  {id='trade',title='Журнал сделок',tags='продажа покупка журнал поиск страницы',body='Выбери период, тип сделки и поиск. Журнал показывает по 40 записей. Суммы покупок и продаж отражают денежный поток; разницу нельзя считать прибылью конкретного товара без его себестоимости.'},
  {id='stats',title='Доход за день и неделю',tags='статистика payday пейдей крафт награды',body='Сводки основаны на записанных событиях. Валюты не складываются друг с другом. Доля успешного крафта — наблюдаемая статистика, а не гарантированный шанс рецепта.'},
  {id='guard',title='Охранники и ауры',tags='охранник спутник эссенция комплект',body='Справочные бонусы ниже относятся к разным цветам эссенций. Известны три вида и семь цветов. Активный бонус конкретного охранника требует подтверждения экипировки и состояния в игре.',source='https://t.me/s/arizona_rpcom/1561'},
  {id='taxguard',title='Taxguard | тайники',tags='таксгард тайник охранник эссенция',body='По официальному анонсу: вероятность дополнительной добычи 2–25%, бонус к времени восстановления тайника 10–25%. Не определяет твой текущий цвет или бонус.',source='https://t.me/s/arizona_rpcom/1561'},
  {id='twinner',title='Twinner | заточка',tags='твиннер камень охранник эссенция',body='Сохранение камня и заточки: 2–30%. Дополнительный шанс улучшения аксессуаров — до +1.5 (обозначение из анонса). Конкретное значение зависит от цвета.',source='https://t.me/s/arizona_rpcom/1561'},
  {id='guidance',title='Guidance | эликсиры',tags='гайденс эликсир охранник эссенция',body='Бонус длительности 5–60%, вероятность сохранить эликсир — до 15%. Для точного значения смотри данные конкретного предмета.',source='https://t.me/s/arizona_rpcom/1561'},
  {id='mining',title='Майнинг и охлаждение',tags='майнинг btc asc ферма видеокарта охладитель крипта',body='Баланс BTC/ASC в профиле не равен доходу с отдельных ферм. Дом в списке имущества не обязательно имеет ферму. Прогноз расхода возможен только по двум сопоставимым замерам одного дома без пополнения или смены видеокарт.'},
  {id='telegram',title='Уведомления Telegram',tags='телеграм бот уведомления фильтры статус',body='Настройки Telegram позволяют выбрать типы событий. Запись в журнале сама по себе не подтверждает доставку в Telegram. Проверяй статус отправки отдельно.'}
 }
 function T.knowledgeSearch(q,fold)
  fold=fold or priceFold
  q=type(q)=='string' and fold(q) or ''
  local out={}
  for _,e in ipairs(knowledge)do
   if q==''or fold(e.title..' '..e.tags..' '..e.body):find(q,1,true)then out[#out+1]=e end
  end
  return out
 end
 function T.knowledgeDeficit(required,owned,price)
  local function count(v,max)
   if type(v)~='string'and type(v)~='number'then return end
   if type(v)=='string'and not v:match('^%d+$')then return end
   local n=tonumber(v);if n and n==math.floor(n)and n>=0 and n<=max then return n end
  end
  local r,o=count(required,1000000),count(owned,1000000)
  if not r or not o or r==0 then return nil end
  local missing=math.max(0,r-o)
  local p=count(price,1000000000)
  local expense=p and missing*p or nil
  return {required=r,owned=o,missing=missing,expense=expense}
 end
 function T.faq()
  imgui.TextColored(green,'БАЗА ЗНАНИЙ / BROOKS')
  imgui.TextWrapped('Руководство и официальные справочные значения. Не отображает неподтверждённый активный бонус.')
  local q=input('knowledge_search','Поиск: скан, Taxguard, майнинг...',440)
  local entries=T.knowledgeSearch(q)
  imgui.TextDisabled('Найдено: '..#entries)
  for _,v in ipairs(entries)do
   imgui.Separator()
   if uiSkins.reliefText then uiSkins.reliefText(v.title,green,headingFont,nil,2)else imgui.TextColored(green,v.title)end
   imgui.TextWrapped(v.body)
   if v.source then imgui.TextDisabled('Источник: официальный Arizona RP, пост 1561') end
  end
  if #entries==0 then imgui.TextWrapped('Нет совпадений. Попробуй другое слово.')end
  imgui.Separator()
  imgui.TextColored(green,'Калькулятор эссенций')
  imgui.TextWrapped('Введи количество из актуального игрового рецепта и своего инвентаря. Рецепт и цену BROOKS не угадывает.')
  local need=input('essence_need','Требуется по рецепту',340)
  local have=input('essence_have','Есть в инвентаре',340)
  local price=input('essence_price','Цена за единицу (необязательно)',340)
  local r=T.knowledgeDeficit(need,have,price)
  if r then
   imgui.TextColored(green,'Не хватает: '..r.missing)
   if r.expense~=nil then imgui.TextWrapped('Оценка покупки: '..string.format('%.0f',r.expense)..' по введённой цене')end
  else imgui.TextDisabled('Введи целые неотрицательные количества и требование больше нуля.') end
 end
 -- BROOKS Present calculator: original read-only seasonal planner.
 local toyCost={6,5,4,4,3,3,2}
 local toyUpgrade={5,5,4,4,4}
 local toyNames={'Снежинка','Мишура','Стеклянный шар','Леденцовая трость','Фарфоровый снеговик','Хрустальная сосулька','Золотая звезда'}
 local toyGifts={'Носок с сюрпризом','Пакет Чем богаты','Коробка с бантом','Праздничная коробка','Сундук Санты','Мешок Санты','Новогоднее чудо'}
 function T.presentPlan(counts,upgrade)
  if type(counts)~='table'then return nil end
  local v,out,conv={},{},{}
  for i=1,7 do
   local n=counts[i]
   if type(n)=='string'then if n==''then n='0'end;if not n:match('^%d+$')then return nil end;n=tonumber(n)end
   if type(n)~='number'or n~=math.floor(n)or n<0 or n>1000000 then return nil end
   v[i]=n;out[i]=0;conv[i]=0
  end
  local function available(i)
   if not upgrade or i==1 or i==7 then return v[i]end
   return v[i]+math.floor(available(i-1)/toyUpgrade[i-1])
  end
  local function take(i,n)
   local own=math.min(v[i],n);v[i]=v[i]-own;n=n-own
   if n>0 then conv[i-1]=conv[i-1]+n;take(i-1,n*toyUpgrade[i-1])end
  end
  local total=0
  for i=7,1,-1 do out[i]=math.floor(available(i)/toyCost[i]);take(i,out[i]*toyCost[i]);total=total+out[i]end
  return {gifts=out,left=v,conversions=conv,total=total,visits=math.ceil(total/10)}
 end
 -- BROOKS Present Trail: only personally and explicitly recorded coordinates.
 local trailCap=500
 local function validTrailPoint(p)
  return type(p)=='table'and type(p.name)=='string'and #p.name>0 and #p.name<=96
   and not p.name:find('[%c%%#]')and type(p.x)=='number'and type(p.y)=='number'and type(p.z)=='number'
   and math.abs(p.x)<=10000 and math.abs(p.y)<=10000 and math.abs(p.z)<=5000
 end
 function T.presentRecord(rows,p)
  if type(rows)~='table'or not validTrailPoint(p)then return nil,'invalid'end
  for i=1,math.min(#rows,trailCap)do
   local q=rows[i]
   if validTrailPoint(q)and (q.x-p.x)^2+(q.y-p.y)^2<=225 and math.abs(q.z-p.z)<=8 then
    q.visited=true;return i,'existing'
   end
  end
  if #rows>=trailCap then return nil,'full'end
  rows[#rows+1]={name=p.name,x=p.x,y=p.y,z=p.z,visited=true,icicle=false}
  return #rows,'added'
 end
 function T.presentSummary(rows)
  local t={total=0,visited=0,icicle=0}
  if type(rows)~='table'then return t end
  for i=1,math.min(#rows,trailCap)do
   local r=rows[i]
   if validTrailPoint(r)then
    t.total=t.total+1;if r.visited==true then t.visited=t.visited+1 end
    if r.icicle==true then t.icicle=t.icicle+1 end
   end
  end
  return t
 end
 function T.presentReset(rows)
  if type(rows)~='table'then return false end
  for i=1,math.min(#rows,trailCap)do if validTrailPoint(rows[i])then rows[i].visited=false end end
  return true
 end
 local trailUi={owner=nil,page=1,onlyNew=false,reset=false,notice=nil}
 function T.presentTrackerDraw()
  local h,S=uiSkins.toolsHub,uiSkins.selectedTools
  local owner=payday.current and payday.current.owner
  local state=owner and h.state()
  if not state or not S then imgui.TextDisabled('Личный маршрут доступен после входа персонажа.');return end
  if trailUi.owner~=owner then trailUi={owner=owner,page=1,onlyNew=false,reset=false,notice=nil}end
  if state.presentTrail==nil then state.presentTrail={}end
  if type(state.presentTrail)~='table'then imgui.TextWrapped('Личный маршрут имеет неизвестный формат. Данные оставлены без изменений.');return end
  local rows=state.presentTrail
  local t=T.presentSummary(rows)
  imgui.Separator();imgui.TextColored(green,'ЛИЧНЫЙ МАРШРУТ')
  imgui.TextWrapped('Проверено: '..t.visited..' / '..t.total..' · отмеченные мной сосульки: '..t.icicle)
  if t.total>0 then imgui.ProgressBar(t.visited/t.total,imgui.ImVec2(-1,0))end
  imgui.TextWrapped('Сохраняй только места, которые проверил сам. Хранятся на этом персонаже и сервере. Наличие игрушки не отслеживается.')
  local name=h.input('presentTrailName','Название места (можно пустое)',340)
  local function saved(msg)
   h.save();trailUi.notice=h.flush()and msg or 'Изменение в памяти, запись на диск пока не подтверждена.'
  end
  if imgui.Button('Записать текущее место##presentTrailAdd')then
   if not remoteReady()then trailUi.notice='Сначала войди персонажем в игру.'
   else
    local p,err=S.savedPoint(name==''and('Точка '..(#rows+1))or name)
    if not p then trailUi.notice=err
    else
     local i,reason=T.presentRecord(rows,p)
     if i then h.clear('presentTrailName');saved(reason=='existing'and'Близкое место отмечено проверенным.'or'Личная точка добавлена.');trailUi.page=1
     else trailUi.notice=reason=='full'and'Достигнут лимит 500 точек.'or'Некорректная точка.'end
    end
   end
  end
  if S.mapOwner==owner and S.mapIndex and S.mapIndex>1000 then
   if imgui.SmallButton('Скрыть метку##presentTrailHide')then trailUi.notice=S.releaseMarker()and'Метка скрыта.'or'Не удалось скрыть метку.'end
  end
  if t.total>0 then
   if imgui.SmallButton('Новый обход##presentTrailReset')then trailUi.reset=true end
   if trailUi.reset then
    imgui.TextWrapped('Сбросить посещения? Все точки и отметки сосулек сохранятся.')
    if imgui.SmallButton('Да, начать заново##presentTrailYes')then T.presentReset(rows);trailUi.reset=false;saved('Начат новый обход.');trailUi.page=1 end
    imgui.SameLine();if imgui.SmallButton('Отмена##presentTrailNo')then trailUi.reset=false end
   end
   local only=imgui.new.bool(trailUi.onlyNew)
   if imgui.Checkbox('Только непроверенные##presentTrailOnly',only)then trailUi.onlyNew=only[0];trailUi.page=1 end
   local indices={}
   for i=1,math.min(#rows,trailCap)do local r=rows[i];if validTrailPoint(r)and(not trailUi.onlyNew or r.visited~=true)then indices[#indices+1]=i end end
   local pages=math.max(1,math.ceil(#indices/20));trailUi.page=math.max(1,math.min(pages,trailUi.page))
   if imgui.SmallButton('Назад##presentTrailPrev')then trailUi.page=math.max(1,trailUi.page-1)end
   imgui.SameLine();imgui.TextDisabled(trailUi.page..' / '..pages);imgui.SameLine()
   if imgui.SmallButton('Дальше##presentTrailNext')then trailUi.page=math.min(pages,trailUi.page+1)end
   for k=(trailUi.page-1)*20+1,math.min(#indices,trailUi.page*20)do
    local i=indices[k];local r=rows[i]
    imgui.TextWrapped((r.visited==true and 'Проверено: 'or 'Не проверено: ')..r.name..(r.icicle==true and ' · сосулька' or ''))
    if imgui.SmallButton('На карту##presentTrailMark'..i)then
     trailUi.notice=S.markPoint(r,owner,1000+i)and'Метка поставлена на игровой карте.'or'Карта недоступна.'
    end
    imgui.SameLine();if imgui.SmallButton((r.visited==true and 'Не проверено' or 'Проверено')..'##presentTrailVisit'..i)then r.visited=r.visited~=true;saved('Статус сохранён.')end
    imgui.SameLine();if imgui.SmallButton((r.icicle==true and 'Снять сосульку' or 'Отметить сосульку')..'##presentTrailIce'..i)then r.icicle=r.icicle~=true;saved('Отметка сохранена.')end
   end
  end
  if trailUi.notice then imgui.TextWrapped(trailUi.notice)end
 end
 -- Public approximate X/Y coordinates transcribed from ARZ Wiki, 29.12.2026.
 -- No height, object scanning, source artwork, private data or automatic pickup.
 do
 local publicToyPoints={{-2787,-266},{-2769,823},{-2762,231},{-2760,-351},{-2758,83},{-2719,-5},{-2690,276},{-2690,1406},{-2619,2234},{-2547,1132},{-2487,2220},{-2454,2508},{-2440,1043},{-2433,2317},{-2404,950},{-2401,-249},{-2322,1026},{-2279,920},{-2276,-129},{-2193,-2296},{-2179,-2420},{-2168,1204},{-2154,-2364},{-2129,18},{-2125,910},{-2122,435},{-2115,-737},{-2115,173},{-2104,-2479},{-2100,661},{-2090,-879},{-2083,790},{-2075,-40},{-2045,875},{-2029,182},{-2018,-75},{-1954,186},{-1950,1110},{-1947,-1017},{-1936,995},{-1865,-10},{-1811,1079},{-1754,941},{-1725,293},{-1714,1274},{-1711,399},{-1686,-1439},{-1686,1332},{-1482,-1177},{-1475,2609},{-1418,-2127},{-978,-209},{-131,-311},{-77,-1555},{37,-267},{84,-182},{98,-595},{148,-178},{191,-240},{205,-178},{209,-1431},{241,-54},{244,-1875},{248,26},{291,-111},{302,93},{305,-1594},{305,-240},{359,-84},{391,-1910},{398,-1536},{445,-1350},{487,-1505},{527,-1807},{602,-1185},{613,-924},{613,-502},{634,-626},{673,-1532},{673,-448},{702,-622},{720,-1483},{745,-1124},{766,-1422},{788,-853},{813,-1341},{827,-1057},{856,-591},{963,-937},{984,-1050},{991,1731},{1027,-733},{1045,-990},{1049,-289},{1049,1669},{1049,2033},{1081,1070},{1177,-1110},{1206,-990},{1220,-1807},{1252,-1111},{1270,-1785},{1284,-1022},{1363,2620},{1406,674},{1413,884},{1456,-1141},{1478,-1838},{1567,1896},{1578,2252},{1613,1949},{1667,-1909},{1667,967},{1710,422},{1721,-1932},{1728,2112},{1774,2682},{1824,-1879},{1846,-1044},{1864,-1816},{1892,2352},{1906,-1865},{1910,959},{1921,-2106},{1928,-1998},{1971,751},{1992,954},{2014,-963},{2060,-990},{2064,1922},{2114,2744},{2135,-1008},{2167,-1426},{2178,-1337},{2185,-1514},{2232,-1612},{2242,-1683},{2253,-1758},{2257,-1101},{2271,-1030},{2303,-2278},{2335,-1252},{2403,-1559},{2428,-2402},{2464,1762},{2471,1534},{2493,-1768},{2507,1678},{2507,2340},{2514,1594},{2532,-1479},{2546,741},{2568,-1759},{2575,2304},{2657,-1754},{2661,-1585},{2668,-2425},{2679,-2527},{2721,-1057},{2750,-1594},{2750,-1470},{2754,-1172},{2779,2211},{2793,874},{2839,-1266}}
 local publicMapUi={owner=nil,pick=1,zoom=1,reset=false,notice=nil}
 function T.presentPublicPoint(i)
  local p=type(i)=='number'and publicToyPoints[i]or nil
  if not p then return nil end
  return {x=p[1],y=p[2],z=0,name='Опубликованная точка '..i}
 end
 function T.presentPublicCount()return #publicToyPoints end
 function T.presentPublicProgress(checks)
  local n=0;if type(checks)=='table'then for i=1,#publicToyPoints do if checks[tostring(i)]==true then n=n+1 end end end
  return n
 end
 function T.presentPublicSearch(x,y,maxDistance)
  if type(x)~='number'or type(y)~='number'or type(maxDistance)~='number'or maxDistance<0 or x~=x or y~=y then return nil end
  local best,dist=nil,maxDistance*maxDistance
  for i,p in ipairs(publicToyPoints)do local d=(p[1]-x)^2+(p[2]-y)^2;if d<=dist then best,dist=i,d end end
  return best
 end
 function T.presentPublicDraw()
  local h,S=uiSkins.toolsHub,uiSkins.selectedTools
  local own=payday.current and payday.current.owner
  local state=own and h.state()
  if publicMapUi.owner~=own then publicMapUi={owner=own,pick=1,zoom=1,reset=false,notice=nil}end
  local checks={}
  if state then
   if state.presentPublicVisits==nil then state.presentPublicVisits={}end
   if type(state.presentPublicVisits)=='table'then checks=state.presentPublicVisits end
  end
  imgui.TextColored(green,'КАРТА ПОДАРКОВ / BROOKS PRESENT')
  imgui.TextWrapped('165 опубликованных мест. Приблизительные X/Y с публичной карты, высота неизвестна. Не показывает наличие игрушки.')
  imgui.TextWrapped('Проверено: '..T.presentPublicProgress(checks)..' / '..#publicToyPoints..' · красные — не проверены, зелёные — отмечены.')
  if imgui.SmallButton('Вся карта##presentMapFull')then publicMapUi.zoom=1 end
  imgui.SameLine();if imgui.SmallButton('Приблизить##presentMapZoom')then publicMapUi.zoom=math.min(4,publicMapUi.zoom*2)end
  imgui.SameLine();if imgui.SmallButton('Отдалить##presentMapOut')then publicMapUi.zoom=math.max(1,publicMapUi.zoom/2)end
  local V=imgui.ImVec2
  local function ink(r,g,b,a)return imgui.GetColorU32Vec4(imgui.ImVec4(r,g,b,a or 1))end
  local size=math.max(100,math.min(440,imgui.GetContentRegionAvail().x-4))
  local p=imgui.GetCursorScreenPos();local d=imgui.GetWindowDrawList()
  local picked=publicToyPoints[publicMapUi.pick]or publicToyPoints[1]
  local span=6000/publicMapUi.zoom;local half=span/2
  local cx,cy=0,0
  if publicMapUi.zoom>1 then cx=math.max(-3000+half,math.min(3000-half,picked[1]));cy=math.max(-3000+half,math.min(3000-half,picked[2]))end
  local function toScreen(x,y)return V(p.x+(x-cx+half)/span*size,p.y+(cy+half-y)/span*size)end
  local function visible(x,y)return math.abs(x-cx)<=half and math.abs(y-cy)<=half end
  d:AddRectFilled(p,V(p.x+size,p.y+size),ink(.055,.105,.16,1),8)
  for v=-3000,3000,500 do
   if math.abs(v-cx)<=half then local a=toScreen(v,cy-half);local b=toScreen(v,cy+half);d:AddLine(a,b,ink(.3,.5,.65,.26),1)end
   if math.abs(v-cy)<=half then local a=toScreen(cx-half,v);local b=toScreen(cx+half,v);d:AddLine(a,b,ink(.3,.5,.65,.26),1)end
  end
  local function label(x,y,t)
   if visible(x,y)then local z=toScreen(x,y);if z.x>=p.x+4 and z.x<=p.x+size-70 and z.y>=p.y+4 and z.y<=p.y+size-16 then d:AddText(z,ink(.8,.91,.98,.85),t)end end
  end
  label(-2450,1550,'SAN FIERRO');label(1250,2450,'LAS VENTURAS');label(1150,-2350,'LOS SANTOS')
  for i,v in ipairs(publicToyPoints)do
   if visible(v[1],v[2])then
    local dot=toScreen(v[1],v[2]);local color=checks[tostring(i)]==true and ink(.18,.92,.56,1)or ink(.98,.34,.35,1)
    d:AddCircleFilled(dot,i==publicMapUi.pick and 5 or 3,color,12)
    if i==publicMapUi.pick then d:AddCircle(dot,7,ink(1,.94,.64,1),18,1.4)end
   end
  end
  if remoteReady()and type(getCharCoordinates)=='function'and type(getActiveInterior)=='function'then
   local io,interior=pcall(getActiveInterior)
   local ok,x,y=pcall(getCharCoordinates,PLAYER_PED)
   if io and interior==0 and ok and type(x)=='number'and type(y)=='number'and visible(x,y)then d:AddCircleFilled(toScreen(x,y),5,ink(.28,.8,1,1),14)end
  end
  if imgui.InvisibleButton('##presentMapCanvas',V(size,size))then
   local m=imgui.GetIO().MousePos
   local x=cx-half+(m.x-p.x)/size*span;local y=cy+half-(m.y-p.y)/size*span
   local i=T.presentPublicSearch(x,y,span*12/size)
   if i then publicMapUi.pick=i end
  end
  imgui.TextWrapped('Точка '..publicMapUi.pick..' · X '..picked[1]..' / Y '..picked[2]..' · без высоты')
  if imgui.SmallButton('Предыдущая##presentMapPrevious')then publicMapUi.pick=math.max(1,publicMapUi.pick-1)end
  imgui.SameLine();if imgui.SmallButton('Следующая##presentMapNext')then publicMapUi.pick=math.min(#publicToyPoints,publicMapUi.pick+1)end
  if state and type(state.presentPublicVisits)=='table'then
   local key=tostring(publicMapUi.pick);local function saveMap(msg)h.save();publicMapUi.notice=h.flush()and msg or'Запись пока не подтверждена.'end
   if imgui.Button(checks[key]==true and'Пометить непроверенной##presentMapVisit'or'Отметить проверенной##presentMapVisit')then checks[key]=checks[key]~=true;saveMap('Статус сохранён.')end
   imgui.SameLine()
   if imgui.Button('Метка на радаре##presentMapBlip')then publicMapUi.notice=S.markPoint(T.presentPublicPoint(publicMapUi.pick),own,2000+publicMapUi.pick)and'Метка на карте: приблизительные X/Y, высота не определена.'or'Метка недоступна.'end
   if S.mapOwner==own and S.mapIndex and S.mapIndex>2000 and imgui.SmallButton('Скрыть метку##presentMapHide')then S.releaseMarker()end
   if imgui.SmallButton('Сбросить посещения##presentMapReset')then publicMapUi.reset=true end
   if publicMapUi.reset then
    if imgui.SmallButton('Подтвердить новый обход##presentMapResetYes')then state.presentPublicVisits={};publicMapUi.reset=false;saveMap('Начат новый обход.')end
    imgui.SameLine();if imgui.SmallButton('Отмена##presentMapResetNo')then publicMapUi.reset=false end
   end
  else imgui.TextDisabled('Сохранение отметок доступно после входа персонажем.')end
  if publicMapUi.notice then imgui.TextWrapped(publicMapUi.notice)end
  if imgui.SmallButton('Источник карты##presentMapSource')and type(setClipboardText)=='function'then setClipboardText('https://arz-wiki.com/arz-rp/articles/elochnye-igrushki-arizona-rp/')end
 end
 end
 function T.presentDraw()
  T.presentPublicDraw()
  imgui.Separator();imgui.TextColored(green,'НОВОГОДНЯЯ ЁЛКА / BROOKS PRESENT')
  imgui.TextWrapped('Сравни обмен без улучшений и с приоритетом редких подарков. Это не расчёт прибыли.')
  local counts={}
  for i,name in ipairs(toyNames)do counts[i]=input('present_count_'..i,name..' · количество',340)end
  local direct,rare=T.presentPlan(counts,false),T.presentPlan(counts,true)
  if direct and rare then
   imgui.TextWrapped('Без улучшений: '..direct.total..' подарков, заходов: '..direct.visits)
   imgui.TextWrapped('Приоритет редкости: '..rare.total..' подарков, заходов: '..rare.visits)
   for i=7,1,-1 do
    if direct.gifts[i]>0 or rare.gifts[i]>0 then imgui.TextWrapped(toyGifts[i]..': '..direct.gifts[i]..' / '..rare.gifts[i])end
   end
   for i=1,5 do if rare.conversions[i]>0 then imgui.TextWrapped('Улучшение: '..toyNames[i]..' → '..toyNames[i+1]..' x'..rare.conversions[i]..' (расход '..rare.conversions[i]*toyUpgrade[i]..')')end end
   imgui.TextDisabled('Лимит: 10 подарков за обмен. Время: 13:00, 17:00, 21:00 по времени игры.')
  else imgui.TextDisabled('Вводи целые количества от 0 до 1 000 000.')end
  imgui.TextWrapped('Карта ARZ Wiki: 165 опубликованных мест. Это внешняя справочная карта, не 334 подтверждённые точки BROOKS.')
  if imgui.Button('Скопировать ссылку на карту##brooksPresentMap')and type(setClipboardText)=='function'then
   setClipboardText('https://arz-wiki.com/arz-rp/articles/elochnye-igrushki-arizona-rp/')
  end
  imgui.TextWrapped('Источник цен обмена: описания предметов и руководство ARZ Wiki от 29 декабря. Игрушки удаляются 17 января.')
  T.presentTrackerDraw()
 end
 do local before=T.faq;function T.faq()before();T.presentDraw()end end
 function T.exchange()
  local id=uiSkins.toolsHub.serverId();if id==nil then imgui.TextWrapped('Сначала войди на сервер.');return end
  local c=id==0 and'vc'or'sa'
  imgui.TextWrapped('Введи оценку всех предметов и доплаты с обеих сторон в одной валюте.')
  local give=integer(input('give','Отдаю · общая стоимость',360),0,1e15)
  local take=integer(input('take','Получаю · общая стоимость',360),0,1e15)
  if give and take then
   local diff=take-give;local w=imgui.GetContentRegionAvail().x
   card('exchange','РАЗНИЦА',signed(diff,c),diff,w)
   if diff<0 then imgui.TextColored(red,'По твоей оценке отдаёшь больше.')
   elseif diff>0 then imgui.TextColored(green,'По твоей оценке получаешь больше.')
   else imgui.TextDisabled('Оценки равны.')end
  end
  imgui.TextWrapped('Сверяй состав обмена перед подтверждением. Значения введены вручную; скрипт не принимает обмен за тебя.')
 end
end

local function navHeading(label,index)
 if uiSkins.winterSmallFont then imgui.PushFont(uiSkins.winterSmallFont)end
 imgui.PushStyleColor(imgui.Col.Text,accent)
 imgui.TextWrapped(label)
 imgui.PopStyleColor()
 if uiSkins.winterSmallFont then imgui.PopFont()end
end
local function navButton(label,value)
 local display=({[6]='История крафта',[11]='Серверы и очереди'})[value]or label
 if (uiSkins.active()[1]=='trader' and cfg.themeMode=='dark' and uiSkins.trader.nav(display,value,tab==value)) or ((uiSkins.active()[1]~='trader' or cfg.themeMode~='dark')and winterArt.nav(display,value,tab==value))then tab=value end
end
-- NEON VICE: original radial shell. Read-only import of local user snapshots.
-- BROOKS RELIEF: bounded layered text and truthful scan progress.
do
 local V,C=imgui.ImVec2,imgui.ImVec4
 local function ink(r,g,b,a)return imgui.GetColorU32Vec4(C(r,g,b,a))end
 function uiSkins.reliefAt(draw,x,y,text,face,depth)
  depth=math.max(0,math.min(3,depth or 2))
  text=tostring(text or '')
  if depth>0 then
   for n=depth,1,-1 do draw:AddText(V(x+n,y+n),ink(.015,.035,.065,.94),text)end
   draw:AddText(V(x,y+1),ink(.22,.39,.53,.9),text)
  end
  draw:AddText(V(x,y),face,text)
 end
 function uiSkins.reliefText(text,face,font,room,depth)
  text=tostring(text or '')
  if font then imgui.PushFont(font)end
  local w=math.max(1,room or imgui.GetContentRegionAvail().x)
  local p=imgui.GetCursorScreenPos()
  local sz=imgui.CalcTextSize(text)
  if sz.x+3>w then
   imgui.PushStyleColor(imgui.Col.Text,face)
   imgui.TextWrapped(text)
   imgui.PopStyleColor()
  else
   uiSkins.reliefAt(imgui.GetWindowDrawList(),p.x,p.y,text,imgui.GetColorU32Vec4(face),depth)
   imgui.Dummy(V(sz.x+3,sz.y+3))
  end
  if font then imgui.PopFont()end
 end
 function uiSkins.scanProgress(step,reading,animate,now)
  local f=math.max(0,math.min(1,(tonumber(step)or 0)/6))
  local p=imgui.GetCursorScreenPos();local w=math.max(1,imgui.GetContentRegionAvail().x);local h=25
  local d=imgui.GetWindowDrawList()
  d:AddRectFilled(p,V(p.x+w,p.y+h),ink(.035,.075,.095,1),7)
  if f>0 and w>6 then
   local a=V(p.x+3,p.y+3);local b=V(p.x+3+(w-6)*f,p.y+h-3)
   d:AddRectFilledMultiColor(a,b,ink(.11,.68,.35,1),ink(.39,.96,.6,1),ink(.16,.59,.30,1),ink(.065,.34,.20,1))
   if reading and animate and b.x>a.x then
    local x=a.x+((tonumber(now)or 0)*155)%math.max(1,b.x-a.x)
    local e=math.min(b.x,x+18)
    if e>x then d:AddRectFilled(V(x,a.y),V(e,b.y),ink(.85,1,.9,.15),2)end
   end
  end
  d:AddRect(p,V(p.x+w,p.y+h),ink(.35,.71,.62,.8),7,15,1)
  local label=math.floor(f*100+.5)..'%';local z=imgui.CalcTextSize(label)
  uiSkins.reliefAt(d,p.x+(w-z.x)/2,p.y+(h-z.y)/2,label,ink(.98,1,.98,1),2)
  imgui.Dummy(V(w,h))
  return f
 end
end
do
 local N={stage='idle',step=0,note='Нажми «Сканировать» для чтения локальных сохранений.',data=nil,asset=nil,lastScan=0}
 uiSkins.vice=N
 local V,C=imgui.ImVec2,imgui.ImVec4
 local function rgba(r,g,b,a)return imgui.GetColorU32Vec4(C(r,g,b,a or 1))end
 local function num(v,lo,hi)
  v=tonumber(v);if v and v==v and v>=lo and v<=hi and v==math.floor(v)then return v end
 end
 local function txt(v,limit)
  if type(v)~='string' or v=='' or #v>(limit or 220)or v:find('[%c]')then return nil end
  return v
 end
 local function asTable(v)return type(v)=='table'and v or{}end
 local function count(t)local n=0;for _ in pairs(asTable(t))do n=n+1 end;return n end
 local function dt(t)return num(t,1577836800,4102444800)and os.date('%d.%m %H:%M:%S',t)or'нет даты' end
 local function safeUtf8(raw)
  -- Preserve valid UTF-8 runs and repair only malformed legacy bytes.
  local out,i={},1
  while i<=#raw do
   local a=raw:byte(i);local n=a<128 and 0 or(a>=194 and a<=223 and 1 or(a>=224 and a<=239 and 2 or(a>=240 and a<=244 and 3 or -1)))
   local ok=n>=0 and i+n<=#raw
   if ok then for j=1,n do local b=raw:byte(i+j);if b<128 or b>191 then ok=false;break end end end
   local b=raw:byte(i+1)
   if ok and n==2 and ((a==224 and b<160)or(a==237 and b>159))then ok=false end
   if ok and n==3 and ((a==240 and b<144)or(a==244 and b>143))then ok=false end
   if ok then out[#out+1]=raw:sub(i,i+n);i=i+n+1
   else local converted,part=pcall(function()return encoding.UTF8:encode(raw:sub(i,i),'CP1251')end);out[#out+1]=converted and type(part)=='string'and part or '?';i=i+1 end
  end
  return table.concat(out):gsub('^\239\187\191','')
 end
 function N.read(path)
  local f=io.open(path,'rb');if not f then return end
  local raw=f:read(2*1024*1024+1);f:close()
  if not raw or #raw>2*1024*1024 then return end
  local ok,res=pcall(decodeJson,(safeUtf8(raw)));if ok and type(res)=='table'then return res end
 end
 local function owner()
  local ok,nick,srv=pcall(function()
   local found,id=sampGetPlayerIdByCharHandle(PLAYER_PED)
   if not found then return end
   return sampGetPlayerNickname(id),uiSkins.toolsHub.serverId()
  end)
  if not ok or type(nick)~='string'or not nick:match('^[%w_%-]+$')or #nick>32 or not num(srv,0,36)or not servers[srv+1]then return end
  return nick,srv
 end
  local function sameSavedServer(value,expected)
   if type(value)~='string' or type(expected)~='string' then return false end
   local clean=value:gsub('{%x%x%x%x%x%x}',''):lower():match('^%s*(.-)%s*$')
   local segment=clean:match('^arizona role play%s*[|:]%s*([^|]+)')or clean:match('^arizona rp%s*[|:]%s*([^|]+)')or clean:match('^arizona%s*[|:]%s*([^|]+)')
   if not segment then return false end
   local a,b=segment:gsub('[%s%-]',''),expected:lower():gsub('[%s%-]','')
   return a==b or (a=='vc'and b=='vicecity')
  end
 -- Read the user's character-keyed daily counters only. Global box histories have no owner.
 function N.dayBreakdown(stats,nick,srv,day,now)
  local a=asTable(asTable(stats).accs)[nick];local expected=servers[srv+1]
  if type(a)~='table' or a.nick~=nick or not expected or not sameSavedServer(a.server,expected) then return end
  if type(day)~='string' or not day:match('^%d%d%d%d%-%d%d%-%d%d$') or day>os.date('%Y-%m-%d',now) then return end
  local days=asTable(stats.days);local row=asTable(days[day])[nick]
  if type(row)~='table' then return end
  local c=asTable(row.cnt);local k=asTable(row.k)
  local x={day=day,money=num(row.money,0,1e15),az=num(c['AZ-монета'],0,1e9),vouchers=num(c['Талон: +1 AZ Coins'],0,1e9),tempAZ=num(asTable(k.cont).az,0,1e9),cases=num(asTable(row.box)['Case Anarchy'],0,1e9),stash=nil,top=nil,topQty=0,baselineDays=0}
  if type(row.open)=='table' then
   local total,ok=0,true
   for _,key in ipairs({'vc','ls','elon','plat','rould','roul'})do
    local q=row.open[key];if q~=nil then q=num(q,0,1e9);if not q then ok=false;break end;total=total+q end
   end
   if ok then x.stash=total end
  end
  for name,v in pairs(c)do
   local q=num(v,1,1e9)
   if q and txt(name,180) and name~='AZ-монета' and name~='Талон: +1 AZ Coins' and name~='Case Anarchy' and
     (q>x.topQty or q==x.topQty and name<(x.top or ''))then x.top=name;x.topQty=q end
  end
  local y,m,d=day:match('^(%d%d%d%d)%-(%d%d)%-(%d%d)$')
  local t=os.time({year=tonumber(y),month=tonumber(m),day=tonumber(d),hour=12})
  if t and os.date('%Y-%m-%d',t)==day then
   local total=0
   for i=1,7 do
    local dt=os.date('*t',t);dt.day=dt.day-i;dt.isdst=nil
    local prev=asTable(asTable(days[os.date('%Y-%m-%d',os.time(dt))])[nick]);local p=num(prev.money,0,1e15)
    if p then total=total+p;x.baselineDays=x.baselineDays+1 end
   end
   if x.baselineDays==7 and total>0 and x.money then x.avg=total/7;x.delta=math.floor((x.money/x.avg-1)*100+0.5)end
  end
  return x
 end
 function N.savedDay(day,now)
  local nick,srv=owner();if not nick then return end
  return N.dayBreakdown(N.read(getWorkingDirectory()..'/config/QWE Stats/data.json'),nick,srv,day,now)
 end
 function N.build(stats,compact,mirror,nick,srv,now)
  local a=asTable(asTable(stats).accs)[nick];local expected=servers[srv+1]
  if type(a)~='table' or a.nick~=nick or not expected or not sameSavedServer(a.server,expected) then return nil,'Нет совпадения персонажа и сервера в сохранении.'end
  local out={nick=nick,server=srv,serverName=expected,profileAt=num(a.scanAt,1577836800,4102444800),readAt=now,profile={},set={},cars={},houses={},props={},dates={},inventory={},invAt=nil,inventoryMatching=false}
  local p=out.profile;local lvl=asTable(a.lvlInfo);local coins=asTable(a.coins)
  p.level=num(lvl.lvl,0,100000);p.exp=num(lvl.exp,0,100000000);p.need=num(lvl.need,1,100000000);p.az=num(a.azBal,0,1e15);p.btc=num(coins.btc,0,1e15);p.asc=num(coins.asc,0,1e15);p.skin=num(a.skin,0,1000000);p.vip=txt(a.vip,100)
  p.levelAt=num(lvl.at,1577836800,4102444800)
  p.coinsAt=num(coins.at,1577836800,4102444800)
  if p.coinsAt and p.coinsAt>now then p.coinsAt=nil;p.btc=nil;p.asc=nil end
  local rawStats=asTable(a.raw).stats
  if type(rawStats)=='string' then
   local fields={}
   for line in rawStats:gmatch('[^\r\n]+') do
    local key,val=line:gsub('{%x%x%x%x%x%x}',''):match('^%s*([^:]+):%s*(.-)%s*$')
    if key and val then fields[key]=txt(val,220) end
   end
   p.organization=fields['Организация'];p.rank=fields['Должность'];p.job=fields['Работа'];p.family=fields['Семья']
  end
  local s=asTable(a.set);out.setAt=num(asTable(a.wornInfo).at,1577836800,4102444800);out.setQuality=num(s.quality,0,1e7)
  for _,v in ipairs(asTable(s.slots))do if #out.set>=60 then break end
   if type(v)=='table'and (txt(v.acc) or num(v.id,1,2000000))then
    local tr={};for _,x in ipairs(asTable(v.tr))do if #tr<10 and txt(x)then tr[#tr+1]=x end end
    out.set[#out.set+1]={name=txt(v.acc)or ('ID '..v.id),rating=num(v.rating,0,1e7),transfer=table.concat(tr,', '),id=num(v.id,1,2000000)}
   end
  end
  local pass=asTable(a.pass);out.carsAt=num(pass.at,1577836800,4102444800);out.housesAt=num(a.housesAt,1577836800,4102444800)
  for _,v in ipairs(asTable(pass.cars))do if #out.cars>=300 then break end;if type(v)=='table'and txt(v.name)then out.cars[#out.cars+1]={name=v.name,status=txt(v.status)}end end
  for _,v in ipairs(asTable(a.houses))do if #out.houses>=100 then break end;if type(v)=='table'and txt(v.name)then out.houses[#out.houses+1]={name=v.name,status=txt(v.status),number=num(v.num,0,10000000)}end end
  for _,v in ipairs(asTable(pass.props))do if #out.props>=100 then break end;if type(v)=='table'and txt(v.name)then out.props[#out.props+1]={name=v.name,details=txt(asTable(v.raw).text,350)}end end
  for day,by in pairs(asTable(stats.days))do
   local v=asTable(by)[nick];if type(day)=='string'and day:match('^%d%d%d%d%-%d%d%-%d%d$')and type(v)=='table'then
    local on=asTable(asTable(stats.online)[day])[nick];out.dates[#out.dates+1]={day=day,money=num(v.money,0,1e15),pd=num(v.pd,0,1e9),online=num(on,0,86400)}
   end
  end
  table.sort(out.dates,function(x,y)return x.day>y.day end)
  local cells=asTable(asTable(compact).cells);local ts=num(asTable(compact).at,1577836800,4102444800)
  out.invAt=ts;out.slotCount=count(cells);out.mirrorCount=count(mirror)
  -- Per-user compact file must agree with shared mirror across EVERY occupied snapshot slot.
  local ok=ts and now>=ts and now-ts<=120 and out.slotCount>0 and out.slotCount<=500 and out.mirrorCount==out.slotCount
  local items={}
  if ok then
   for slot,entry in pairs(cells)do
    if not num(slot,0,1000)then ok=false;break end
    local row=asTable(mirror)[slot];if not row and tonumber(slot)then row=asTable(mirror)[tonumber(slot)]end
    if type(entry)~='table'or type(row)~='table'or not num(entry[1],1,2000000)or tonumber(row.item)~=tonumber(entry[1])then ok=false;break end
    local qty=num(row.amount,1,10000000)
    if not qty then ok=false;break end
    local q=uiSkins.trader.inventoryItem(row,nil)
    if not q or q.id~=entry[1] then ok=false;break end
    q.qty=qty;q.slot=tostring(slot);q.condition=num(row.strength,0,1e7)
    -- Strength is durability, NOT item grade. No fabricated enhanced price.
    if not q.plain and q.quality==nil then q.qualityKnown=false end
    items[#items+1]=q
   end
  end
  if ok then table.sort(items,function(x,y)return tonumber(x.slot)<tonumber(y.slot)end);out.inventory=items;out.inventoryMatching=true end
  return out
 end
 local previousBuild=N.build
 local function rowAt(t,k) return asTable(t)[tostring(k)] or asTable(t)[tonumber(k)] end
 local function safePairs(t)
  local out={}
  for _,v in ipairs(asTable(t))do if type(v)=='table' and txt(v[1],180) and txt(tostring(v[2]or''),128) then out[#out+1]={label=v[1],value=tostring(v[2])};if #out>=20 then break end end end
  return out
 end
 function N.build(stats,compact,mirror,nick,srv,now,extra)
  local out,why=previousBuild(stats,compact,mirror,nick,srv,now)
  if not out then return nil,why end
  extra=asTable(extra)
  local a=asTable(asTable(stats).accs)[nick]
  local cat=asTable(extra.catalog)
  out.skinName=asTable(cat.skinNames)[tostring(out.profile.skin or '')]
  out.catalog=cat
  local taskData=asTable(extra.tasks)
  out.tasks={};out.tasksAt=num(extra.tasksAt,1577836800,4102444800)
  out.tasksBound=extra.tasksBound==true
  for _,v in ipairs(asTable(taskData.tasks))do
   if #out.tasks>=100 then break end
   if type(v)=='table' and txt(v.title,350) then
    local goal=num(v.goal,1,10000000)
    local progress=out.tasksBound and num(v.progress,0,10000000) or nil
    out.tasks[#out.tasks+1]={title=v.title,goal=goal,progress=progress,completed=out.tasksBound and v.completed==true}
   end
  end
  local worn=asTable(asTable(a.wornInfo).items);local detailed={}
  for index,r in ipairs(worn)do
   if type(r)=='table' and txt(r.name,500) and #detailed<60 then
    local item={name=r.name,id=num(r.id,1,2000000)or num(asTable(cat.setItems)[r.name],1,2000000),
     rating=num(r.rating,0,1e7),enchant=num(r.enchant,0,100),strength=num(r.strength,0,1e7),power=num(r.power,0,1e7),
     class=txt(r.class,100),paint=txt(r.paint,120),color=txt(r.color,80),burn=txt(r.burn,100),slot=num(r.slot,0,1000),
     setTag=txt(r.setTag,170),setHave=num(r.setHave,0,100),setAll=num(r.setAll,0,100),
     bonuses=safePairs(r.bonuses),special=safePairs(r.special),transfer=asTable(r.tr),typ=num(r.typ,0,1000)}
    local names=asTable(asTable(a.set).slots);local old=names[index]
    if type(old)=='table' and old.id==r.id and (r.id or (txt(old.acc) and r.name:find(old.acc,1,true)==1)) then item.transferLabel=table.concat(asTable(old.tr),', ')end
    detailed[#detailed+1]=item
   end
  end
  if #detailed>0 then out.set=detailed end
  for i,v in ipairs(out.cars)do v.iconId=num(asTable(cat.vehicles)[v.name],1,2000000);local raw=asTable(asTable(a.pass).cars)[i];if type(raw)=='table'and raw.name==v.name then v.details=txt(raw.details,350);v.upgrades=txt(raw.tuning,350);v.mileage=num(raw.mileage,0,1e9);v.plate=txt(raw.plate,80)end end
  for i,v in ipairs(out.houses)do
   local raw=asTable(a.houses)[i]
   if type(raw)=='table'and raw.name==v.name then v.title=txt(raw.title,260);v.details=txt(raw.ln,350)end
  end
  local own=asTable(extra.owner);local finish=asTable(extra.ownerAfter);local active=own.key==nick and finish.key==nick and own.size==finish.size
  local personal=asTable(extra.personal);local cells=asTable(asTable(compact).cells)
  local use,cached,source
  if active and count(mirror)>0 and count(mirror)<=500 then use=mirror;cached=asTable(extra.cache);source='Сохранение текущего персонажа'
  elseif count(asTable(personal.mirror))>0 and count(asTable(personal.mirror))<=500 then use=personal.mirror;cached=asTable(personal.cache);source='Личное сохранение персонажа'
  else use={};cached={};source='Личный компактный снимок' end
  local entries,seen={},{}
  local function add(slot,r,confirmation)
   local n=num(slot,0,1000);if not n or seen[n] or #entries>=500 then return end
   local id=num(r.item or r.id,1,2000000);if not id then return end
   local qty=num(r.amount,1,10000000)
   local clone={item=id,amount=qty,enchant=r.enchant,quality=r.quality,available=r.available}
   local v=uiSkins.trader.inventoryItem(clone,nil)
   if not v then return end
   v.qty=qty;v.slot=tostring(n);v.condition=num(r.strength,0,1e7);v.source=confirmation
   seen[n]=true;entries[#entries+1]=v
  end
  -- Match the two owner-bound cache views individually; mismatched entries are not merged or valued.
  for slot,r in pairs(use)do
   local c=rowAt(cached,slot)
   if type(r)=='table'and type(c)=='table' and tonumber(r.item or r.id)==tonumber(c.id or c.item) and tonumber(r.amount)==tonumber(c.amount) then
    local row={item=r.item or r.id,amount=r.amount,enchant=r.enchant,quality=r.quality,strength=r.strength,available=r.available}
    if r.enchant==nil then row.enchant=c.enchant elseif c.enchant~=nil and tonumber(c.enchant)~=tonumber(r.enchant) then row.enchant=nil end
    if row.strength==nil then row.strength=c.strength end
    add(slot,row,source)
   end
  end
  -- Compact snapshot is keyed by the character. Never infer quantity from its overloaded metadata.
  for slot,r in pairs(cells)do if type(r)=='table' and num(r[1],1,2000000) and not seen[tonumber(slot)] then add(slot,{item=r[1]},'Только ID; количество не подтверждено')end end
  table.sort(entries,function(x,y)return tonumber(x.slot)<tonumber(y.slot)end)
  out.inventory=entries;out.inventoryMatching=#entries>0;out.invSource=source;out.slotCount=count(cells);out.knownQty=0
  for _,v in ipairs(entries)do if v.qty then out.knownQty=out.knownQty+1 end end
  if active then out.invAt=extra.mirrorAt or out.invAt elseif source=='Личное сохранение персонажа' then out.invAt=extra.personalAt or out.invAt end
  out.dailyBreakdown=N.dayBreakdown(stats,nick,srv,os.date('%Y-%m-%d',now),now)
  out.dashboard=N.dashboardData(stats,a,nick,now)
  out.invSaved=true
  return out
 end
 function N.fromOwn(res,nick,srv,now,live,skin,ownProfile)
  if not res then
   res={nick=nick,server=srv,serverName=servers[srv+1],profile={},set={},cars={},houses={},props={},dates={},inventory={},tasks={},knownQty=0,sourceLimited=true,inventoryMatching=false,readAt=now,invSource='Нет собственного снимка. Открой обычный инвентарь вручную.',slotCount=0}
  end
  if skin and num(skin,0,1000000) and not res.profile.skin then res.profile.skin=skin end
  if type(ownProfile)=='table'and ownProfile.nick==nick and ownProfile.server==srv and type(ownProfile.at)=='number'and now>=ownProfile.at and now-ownProfile.at<=120 then
   res.profile.level=num(ownProfile.level,0,100000)or res.profile.level
   for _,k in ipairs({'job','organization','rank','family'})do local v=txt(ownProfile[k],180);if v then res.profile[k]=v end end
   res.profileAt=ownProfile.at;res.ownProfileAt=ownProfile.at
  end
  if type(live)=='table' and live.nick==nick and live.server==srv and type(live.at)=='number' and now>=live.at and now-live.at<=120 and type(live.rows)=='table' then
   res.inventory=live.rows;res.invAt=live.at;res.invSource=live.complete and 'Собственный снимок BROOKS: все подтверждённые слоты' or 'Собственный снимок BROOKS: видимые слоты'
   res.inventoryMatching=live.complete==true or #live.rows>0;res.invSaved=false;res.knownQty=0;res.slotCount=live.slots or #live.rows;res.ownSnapshot=live.at
   for _,v in ipairs(live.rows)do if v.qty then res.knownQty=res.knownQty+1 end end
  end
  return res
 end
 function N.request()
  local nick,srv=owner()
  if not nick then
   N.stage='error';N.note='Не удалось определить активного персонажа или сервер. Проверь, что персонаж загружен; /shevadiag поможет проверить причину.';N.data=nil;return
  end
  N.autoOwner=nick..':'..srv;N.autoNext=os.time()+15;N.stage='reading';N.step=0;N.note='Подключаю локальные источники…';N.started=os.time();N.pending={nick=nick,srv=srv};N.nextStep=0
 end
 local function mtime(path)
  local ok,lfs=pcall(require,'lfs')
  if ok and lfs and lfs.attributes then local result,v=pcall(lfs.attributes,path,'modification');if result then return num(v,1577836800,4102444800)end end
 end
 function N.tick()
  local nick,srv=owner()
  local key=nick and (nick..':'..srv) or nil
  if N.taskOwner~=key then N.taskOwner=key;N.taskSince=key and os.time() or nil end
  if N.data and (N.data.nick~=nick or N.data.server~=srv)then N.data=nil;N.stage='idle';N.note='Персонаж изменился. Нажми сканировать.' end
  if N.stage~='reading' then
   if not nick then N.autoOwner=nil;N.autoNext=nil;N.autoStamp=nil;return end
   local now=os.time()
   if N.autoOwner~=key then N.autoOwner=key;N.autoNext=now+15;N.autoStamp=nil;N.request();return end
   if now<(N.autoNext or 0) then return end;N.autoNext=now+15
   local root0=getWorkingDirectory()..'/config/'
   local stamp=table.concat({tostring(mtime(root0..'QWE Stats/data.json')or 0),tostring(mtime(root0..'QWE Stats/inv_'..nick..'.json')or 0),tostring(mtime(root0..'qwe_trade/inv_acc_'..nick..'.json')or 0)},':')
   local old=N.autoStamp;N.autoStamp=stamp
   local ok,s=pcall(uiSkins.trader.ownInventory,nick,srv,now)
   local prOk,pr=pcall(function()if uiSkins.ownProfile then return uiSkins.ownProfile.current(srv,now)end end)
   if (old and old~=stamp)or not N.data or (ok and s and s.at~=N.data.ownSnapshot)or(prOk and pr and pr.at~=N.data.ownProfileAt)then N.request()end
   return
  end
  local p=N.pending
  if not p or p.nick~=nick or p.srv~=srv then N.pending=nil;N.stage='error';N.note='Персонаж изменился.';return end
  local t=clockSeconds();if N.nextStep and t<N.nextStep then return end;N.nextStep=t+.115
  local base=getWorkingDirectory()..'/config/'
  if N.step==0 then N.note='1/6 · Профиль, сет и имущество';p.stats=N.read(base..'QWE Stats/data.json')
  elseif N.step==1 then N.note='2/6 · Сохранённый инвентарь';p.inv=N.read(base..'QWE Stats/inv_'..nick..'.json');p.owner=N.read(base..'qwe_trade/inv_owner.json')
  elseif N.step==2 then N.note='3/6 · Количество и заточки';local path=base..'qwe_trade/inv_mirror.json';p.mirror=N.read(path);p.mirrorAt=mtime(path);p.cache=N.read(base..'qwe_trade/inv_cache.json');p.ownerAfter=N.read(base..'qwe_trade/inv_owner.json')
  elseif N.step==3 then N.note='4/6 · Личный резерв и изображения';local path=base..'qwe_trade/inv_acc_'..nick..'.json';p.personal=N.read(path);p.personalAt=mtime(path);p.catalog=N.read(base..'Cripto_Shewa/scan-icons-v1/catalog.json')
   local taskPath=base..'QWE Stats/cef_event.bank.giveaway.updateDailyTasks.json';p.tasksAt=mtime(taskPath);p.tasks=N.read(taskPath);p.tasksBound=p.tasksAt and N.taskSince and p.tasksAt>N.taskSince and mtime(taskPath)==p.tasksAt and N.taskOwner==key or false
  elseif N.step==4 then N.note='5/6 · Сверка бонусов и имущества';local now=os.time();local ok,res=pcall(N.build,p.stats,p.inv,p.mirror,nick,srv,now,p);if not ok then res=nil end;local ownOk,live=pcall(uiSkins.trader.ownInventory,nick,srv,now);local skinOk,skin=pcall(function()return getCharModel(PLAYER_PED)end);local prOk,pr=pcall(function()if uiSkins.ownProfile then return uiSkins.ownProfile.current(srv,now)end end);p.result=N.fromOwn(res,nick,srv,now,ownOk and live or nil,skinOk and skin or nil,prOk and pr or nil)
  else
   N.note='6/6 · Цены и готовые карточки';local res=p.result;local current=os.time()
   local curr=res.server==0 and 'vc'or'sa';pcall(uiSkins.marketParser.refreshInventoryExternal,res.server,current)
   local known,low,mid,high=0,0,0,0;local values={}
   for _,v in ipairs(res.inventory)do
    local q;if v.qty then local ok,q0=pcall(uiSkins.trader.valueRow,v,res.server,curr,current);if ok then q=q0 end end
    values[#values+1]={v=v,q=q};if q and type(q.low)=='number' and type(q.mid)=='number' and type(q.high)=='number'then known=known+1;low=low+q.low;mid=mid+q.mid;high=high+q.high end
   end
   res.valuation={at=current,rows=values,known=known,low=low,mid=mid,high=high}
   N.data=res;if uiSkins.suiteModules then pcall(uiSkins.suiteModules.record,res)end;N.lastScan=current;N.animStart=t;N.pageIndex={};N.pending=nil;N.stage=res.inventoryMatching and not res.sourceLimited and 'ready'or'partial'
   if boot and boot.record then boot:record('scan-complete',N.stage..'; inventory='..#res.inventory..'; set='..#res.set..'; cars='..#res.cars..'; houses='..#res.houses)end
   N.note=res.sourceLimited and (res.invAt and ('Собственный инвентарь: '..#res.inventory..' предметов; сет и имущество: нет данных.')or'Персонаж и сервер определены. Открой обычный инвентарь, чтобы BROOKS получил свои данные.')or('Готово: '..#res.inventory..' предметов · '..#res.set..' элементов сета · '..#res.cars..' авто · '..#res.houses..' домов')
  end
  N.step=N.step+1
 end
 local function scanStatus()
  local col=N.stage=='error'and C(1,.47,.42,1)or N.stage=='ready'and C(.36,.90,.70,1)or C(.72,.81,.94,1)
  imgui.TextColored(col,N.note or '')
  if N.stage=='reading'then uiSkins.scanProgress(N.step,true,cfg.animation~=false,clockSeconds())end
  if N.data then imgui.TextDisabled('Сохранено: '..dt(N.data.invAt)..'  •  Автоскан включён')end
 end
 function N.scanHeader()
  if N.stage=='ready' and N.data and imgui.GetContentRegionAvail().x>=620 then
   imgui.TextColored(C(.36,.90,.70,1),'Синхронизировано');imgui.SameLine(0,12);imgui.TextDisabled(dt(N.data.invAt))
   imgui.SameLine(0,18)
   if imgui.Button('Обновить##brooksFullScan',V(132,25))then N.request()end
  else
   if imgui.Button('Обновить данные##brooksFullScan',V(math.min(190,imgui.GetContentRegionAvail().x),28))and N.stage~='reading'then N.request()end
   scanStatus()
  end
  imgui.Spacing()
 end
 local nodes={
  {'Мой сет',34,'◆',{1,.32,.73},-90},
  {'Транспорт',35,'car',{1,.77,.25},-30},
  {'Имущество',36,'house',{.25,1,.65},30},
  {'Инвентарь',37,'bag',{.22,.69,1},90},
  {'Цены',8,'tag',{.9,.31,1},150},
  {'Статистика',38,'chart',{.12,.87,1},210}
 }
 local function centerText(d,label,x,y,col)
  local size=imgui.CalcTextSize(label);d:AddText(V(x-size.x/2,y),col,label)
 end
 local function icon(d,key,x,y,col,s)
  local function p(a,b)return V(x+a*s,y+b*s)end
  local function line(a,b,c,e,t)d:AddLine(p(a,b),p(c,e),col,t or 2)end
  local function rect(a,b,c,e,r)d:AddRect(p(a,b),p(c,e),col,r or 3,15,2)end
  if key=='car'then rect(-18,-3,18,10,4);line(-12,-3,-7,-12);line(-7,-12,8,-12);line(8,-12,12,-3);d:AddCircleFilled(p(-11,11),4*s,col,12);d:AddCircleFilled(p(11,11),4*s,col,12)
  elseif key=='house'then line(-19,0,0,-17,3);line(0,-17,19,0,3);rect(-13,0,13,16);rect(-4,6,4,16,0)
  elseif key=='bag'then rect(-15,-8,15,17,4);rect(-7,-17,7,-7,4);line(-14,2,14,2);line(0,2,0,7)
  elseif key=='tag'then line(-17,-4,-4,-17);line(-4,-17,18,5);line(18,5,5,18);line(5,18,-17,-4);d:AddCircle(p(-5,-7),3*s,col,12,2)
  elseif key=='chart'then line(-19,17,19,17);line(-19,17,-19,-17);line(-13,10,-13,1,5);line(-4,10,-4,-6,5);line(5,10,5,2,5);line(14,10,14,-15,5)
  else line(-15,-11,0,-20);line(0,-20,15,-11);line(15,-11,11,13);line(11,13,0,19);line(0,19,-11,13);line(-11,13,-15,-11);line(-7,-1,-1,6);line(-1,6,9,-4,3)end
 end
 local function hex(d,x,y,r,clr,hover)
  local c=rgba(clr[1],clr[2],clr[3],1);local glow=rgba(clr[1],clr[2],clr[3],.15);local fill=rgba(.035+clr[1]*.065,.035+clr[2]*.065,.065+clr[3]*.10,hover and .97 or .88)
  local function pts(rr)local t={};for i=0,5 do local a=(60*i-90)*math.pi/180;t[#t+1]=V(x+math.cos(a)*rr,y+math.sin(a)*rr)end;return t end
  local a=pts(r);local g=pts(r+5);for i=1,6 do local j=i%6+1;d:AddTriangleFilled(V(x,y),a[i],a[j],fill);d:AddLine(g[i],g[j],glow,6);d:AddLine(a[i],a[j],c,hover and 3 or 2)end
  return c
 end
 function N.hub()
  local p=imgui.GetCursorScreenPos();local avail=imgui.GetContentRegionAvail();local w,h=avail.x,math.max(240,avail.y-4)
  local d=imgui.GetWindowDrawList();local x,y=p.x+w/2,p.y+(h-65)*.5;local r=math.max(25,math.min(82,(h-90)*.135,w*.106));local orbit=math.min((h-90)*.30,w*.30)
  d:AddRectFilled(p,V(p.x+w,p.y+h),rgba(.035,.027,.092,1),14)
  if N.asset==nil then
   local path=getWorkingDirectory()..'/config/Cripto_Shewa/winter-scenes-v1/grove.jpg'
   local ok,tex=pcall(imgui.CreateTextureFromFile,path);N.asset=ok and tex or false
  end
  if N.asset then d:AddImage(N.asset,p,V(p.x+w,p.y+h),V(0,0),V(1,1),rgba(1,1,1,1))end
  d:AddRectFilledMultiColor(p,V(p.x+w,p.y+h),rgba(.01,.02,.07,.67),rgba(.13,.01,.16,.53),rgba(.02,.01,.07,.85),rgba(.025,.025,.12,.8))
  -- Snow stays inside the helper window; no changes to the game.
  for i=1,math.min(55,math.floor(w/20))do local clock=cfg.animation and clockSeconds()or 0;local sx=p.x+((i*83+clock*(i%4+1))%w);local sy=p.y+((i*57+clock*(10+i%5))%h);d:AddCircleFilled(V(sx,sy),1+i%3*.5,rgba(.84,.93,1,.38+i%3*.15),10)end
  d:AddCircle(V(x,y),orbit,rgba(.76,.28,1,.25),96,1.8);d:AddCircle(V(x,y),orbit+7,rgba(.13,.81,1,.13),96,1)
  local core=math.min(r*.88,orbit-r-14);core=math.max(core,22)
  d:AddCircleFilled(V(x,y),core+7,rgba(1,.12,.63,.12),52);d:AddCircleFilled(V(x,y),core,rgba(.075,.06,.14,.98),52);d:AddCircle(V(x,y),core,rgba(1,.34,.72,1),52,3)
  local profile=N.data and N.data.nick or 'Профиль'
  local ink=rgba(.98,.51,.83,1);d:AddCircleFilled(V(x,y-core*.32),core*.28,ink,24);d:AddTriangleFilled(V(x-core*.48,y+core*.24),V(x,y-core*.06),V(x+core*.48,y+core*.24),ink);d:AddRectFilled(V(x-core*.44,y+core*.11),V(x+core*.44,y+core*.32),ink,5)
  centerText(d,profile,x,y+core*.42,rgba(.96,.98,1,1))
  imgui.SetCursorScreenPos(V(x-core,y-core));if imgui.InvisibleButton('##viceProfile',V(core*2,core*2))then tab=39 end
  for _,v in ipairs(nodes)do
   local a=v[5]*math.pi/180;local xx=x+math.cos(a)*orbit;local yy=y+math.sin(a)*orbit
   d:AddLine(V(x+math.cos(a)*(core+9),y+math.sin(a)*(core+9)),V(xx,yy),rgba(v[4][1],v[4][2],v[4][3],.48),2)
  end
  for i,v in ipairs(nodes)do
   local a=v[5]*math.pi/180;local xx=x+math.cos(a)*orbit;local yy=y+math.sin(a)*orbit
   local hw=r*.80;local hh=r*.80
   imgui.SetCursorScreenPos(V(xx-hw,yy-hh));local hit=imgui.InvisibleButton('##viceHex'..i,V(hw*2,hh*2));local hover=imgui.IsItemHovered()
   local col=hex(d,xx,yy,r,v[4],hover);icon(d,v[3],xx,yy-r*.18,col,math.min(1.25,r/55))
   centerText(d,v[1],xx,yy+r*.29,rgba(.95,.97,1,1))
   if hit then tab=v[2]end
  end
  if uiSkins.winterNavFont then imgui.PushFont(uiSkins.winterNavFont)end
  centerText(d,'NEON VICE  /  WINTER',p.x+math.min(w*.17,160),p.y+10,rgba(1,.45,.8,1))
  if uiSkins.winterNavFont then imgui.PopFont()end
  imgui.SetCursorScreenPos(V(p.x+18,p.y+h-64))
  if imgui.Button('Сканировать##vice',V(math.min(180,w*.27),33))and N.stage~='reading'then N.request()end
  imgui.SameLine();imgui.TextWrapped(N.note)
  if N.stage=='reading'or N.stage=='ready'or N.stage=='partial'then imgui.SetCursorScreenPos(V(p.x+18,p.y+h-24));imgui.ProgressBar(N.step/4,V(w-36,14),N.step..' / 4 этапа чтения')end
  imgui.SetCursorScreenPos(p);imgui.Dummy(V(w,h))
 end
 local function row(title,value)
  imgui.TextColored(C(.58,.81,1,1),title);imgui.SameLine();imgui.TextWrapped(tostring(value or'—'))
 end
 local function separator()imgui.Spacing();imgui.Separator();imgui.Spacing()end
 local icons,iconRetry={},{}
 local function getIcon(id)
  id=tonumber(id)
  if not id or id%1~=0 or not num(id,1,2000000) then return end
  if icons[id] then return icons[id] end
  local now=os.time()
  if iconRetry[id] and now<iconRetry[id] then return end
  local base=getWorkingDirectory()..'/config/Cripto_Shewa/'
  local files={'scan-icons-v1/'..id..'.png','craft-icons-v1/'..id..'.png','payday-thumbs-v2/'..id..'.jpg'}
  for _,file in ipairs(files)do
   local path=base..file
   if type(doesFileExist)~='function' or doesFileExist(path)then
    local ok,tex=pcall(imgui.CreateTextureFromFile,path)
    if ok and tex then icons[id]=tex;iconRetry[id]=nil;return tex end
   end
  end
  iconRetry[id]=now+15
 end
 local function datum(lines,label,value)
  if value~=nil and value~='' then lines[#lines+1]={label=label,value=tostring(value)} end
 end
 -- Flat cards share a single scrollable parent; no nested child windows.
 -- All entries occupy consecutive rows; only visible cards load textures and draw details.
 do
 local function paletteFor(key)
  local seed=0;for i=1,#key do seed=(seed*31+key:byte(i))%997 end
  local shades={{.34,.60,.80},{.65,.43,.29},{.39,.70,.53},{.65,.52,.77},{.80,.58,.34}}
  return shades[seed%#shades+1],seed
 end
 function N.cardHeight(width,title,lines,kind)
  local img=(kind=='chart'or kind=='profile')and 0 or math.min(72,math.max(48,width*.19))
  local textW=math.max(70,width-(img>0 and img+25 or 22))
  local nameFont=headingFont
  if nameFont then imgui.PushFont(nameFont)end
  local nameHeight=math.max(21,imgui.CalcTextSize(title,nil,false,textW).y+4)
  if nameFont then imgui.PopFont()end
  local detailHeight=0
  for _,v in ipairs(lines)do detailHeight=detailHeight+math.max(22,imgui.CalcTextSize(v.label..': '..v.value,nil,false,textW).y+6)end
  local height=math.max(img+23,nameHeight+detailHeight+(img>0 and 22 or 0)+23)
  return height,img,textW,nameFont
 end
 local function artwork(d,p,img,kind,key,title)
  local shades,seed=paletteFor(key..title)
  local function xy(x,y)return V(p.x+img*x,p.y+img*y)end
  local function col(r,g,b,a)return rgba(r,g,b,a or 1)end
  local bright=col(shades[1],shades[2],shades[3],1)
  d:AddRectFilledMultiColor(p,xy(1,1),col(.09,.17,.25),col(.13,.24,.34),col(.055,.11,.16),col(.075,.14,.22))
  d:AddCircleFilled(xy(.81,.19),img*.086,col(.95,.78,.43,.8),16)
  if kind=='house'then
   d:AddRectFilled(xy(.05,.72),xy(.95,.94),col(.14,.28,.23),3)
   local roof=.26+(seed%3)*.035
   d:AddTriangleFilled(xy(.12,.45),xy(.50,roof-.13),xy(.88,.45),col(.19,.26,.37))
   d:AddTriangleFilled(xy(.19,.44),xy(.50,roof-.07),xy(.82,.44),bright)
   d:AddRectFilled(xy(.21,.44),xy(.79,.80),bright,2)
   d:AddRectFilled(xy(.27,.51),xy(.40,.65),col(.12,.25,.36),2)
   d:AddRectFilled(xy(.60,.51),xy(.73,.65),col(.12,.25,.36),2)
   d:AddLine(xy(.335,.51),xy(.335,.65),col(.74,.89,.98),1)
   d:AddLine(xy(.665,.51),xy(.665,.65),col(.74,.89,.98),1)
   d:AddRectFilled(xy(.44,.58),xy(.56,.80),col(.12,.14,.19),2)
   d:AddCircleFilled(xy(.54,.70),img*.018,col(.98,.83,.49),12)
   d:AddLine(xy(.13,.81),xy(.88,.81),col(.70,.79,.72),2)
  elseif kind=='car'then
   local low=title:lower()
   d:AddRectFilled(xy(.06,.76),xy(.94,.84),col(.14,.20,.25),4)
   if low:find('boat',1,true)then
    d:AddTriangleFilled(xy(.12,.48),xy(.88,.48),xy(.70,.75),bright)
    d:AddTriangleFilled(xy(.12,.48),xy(.70,.75),xy(.29,.75),bright)
    d:AddRectFilled(xy(.37,.35),xy(.62,.49),col(.28,.50,.68),3)
   else
    d:AddRectFilled(xy(.12,.48),xy(.88,.72),bright,6)
    d:AddTriangleFilled(xy(.25,.49),xy(.38,.31),xy(.73,.49),bright)
    d:AddTriangleFilled(xy(.38,.31),xy(.65,.31),xy(.73,.49),bright)
    d:AddRectFilled(xy(.40,.36),xy(.60,.48),col(.10,.22,.34),2)
    d:AddCircleFilled(xy(.30,.73),img*.092,col(.055,.07,.09),20);d:AddCircleFilled(xy(.72,.73),img*.092,col(.055,.07,.09),20)
    d:AddCircleFilled(xy(.30,.73),img*.044,col(.65,.73,.80),14);d:AddCircleFilled(xy(.72,.73),img*.044,col(.65,.73,.80),14)
    d:AddRectFilled(xy(.79,.51),xy(.86,.56),col(.98,.84,.42),2)
   end
  else
   d:AddRectFilled(xy(.19,.35),xy(.81,.77),bright,6)
   d:AddRectFilled(xy(.24,.40),xy(.76,.50),col(.18,.32,.42),3)
   d:AddRectFilled(xy(.43,.31),xy(.57,.79),col(.90,.74,.43),3)
   d:AddRectFilled(xy(.28,.55),xy(.39,.65),col(.70,.86,.97),2)
   d:AddRectFilled(xy(.61,.55),xy(.72,.65),col(.70,.86,.97),2)
  end
  d:AddRect(p,xy(1,1),col(.37,.57,.72,.8),9,15,1)
 end
 local function card(key,title,kind,id,lines)
  local w=math.max(100,imgui.GetContentRegionAvail().x-2);local height,img,textW,nameFont=N.cardHeight(w,title,lines,kind)
  local p=imgui.GetCursorScreenPos();local wp=imgui.GetWindowPos();local wh=imgui.GetWindowSize().y
  if p.y+height>=wp.y-20 and p.y<=wp.y+wh+20 then
   local d=imgui.GetWindowDrawList()
   d:AddRectFilled(p,V(p.x+w,p.y+height),rgba(.085,.103,.132,1),9)
   d:AddRect(p,V(p.x+w,p.y+height),rgba(.20,.27,.35,.82),9,15,1)
   if kind=='profile' then d:AddRectFilled(V(p.x+1,p.y+10),V(p.x+4,p.y+height-10),rgba(.32,.85,.72,1),2)end
   local textX=p.x+12
   local texture
   if img>0 then
    local thumb=V(p.x+9,p.y+10);texture=getIcon(id)
    if texture then d:AddImage(texture,thumb,V(thumb.x+img,thumb.y+img),V(0,0),V(1,1),rgba(1,1,1,1))
    else artwork(d,thumb,img,kind,key,title)end
    textX=p.x+img+18
   end
   imgui.SetCursorScreenPos(V(textX,p.y+10));imgui.BeginGroup()
   uiSkins.reliefText(title,C(.95,.97,1,1),nameFont,textW,0)
   if img>0 and not texture then imgui.TextDisabled(kind=='house'and'Условный вид' or 'Иллюстрация')end
   for _,v in ipairs(lines)do imgui.TextWrapped(v.label..': '..v.value)end
   imgui.EndGroup()
  end
  imgui.SetCursorScreenPos(p);imgui.Dummy(V(w,height));imgui.Spacing()
 end
 N.drawCard=card;N.icon=getIcon
 end
 local function card(...)return N.drawCard(...)end
 function N.listRange(list)return 1,type(list)=='table'and #list or 0 end
 function N.wardrobe(a)
  local w=math.max(260,imgui.GetContentRegionAvail().x-2)
  local p=imgui.GetCursorScreenPos();local d=imgui.GetWindowDrawList()
  local list=a.set or {};local count=math.min(#list,60)
  local function zone(v)
   local s=v.name or '';local slot=tonumber(v.slot)
   if v.typ==22 then return .50,.12 end
   if v.typ==17 and slot==0 then return .50,.36 end
   if v.typ==17 and slot==1 then return .73,.53 end
   local z={ [0]={.50,.13},[1]={.50,.05},[2]={.28,.53},[3]={.50,.23},[4]={.69,.31},[5]={.68,.40},[6]={.43,.91},[7]={.57,.91},[8]={.77,.58} }
   local q=z[slot];if q then return q[1],q[2]end
   return .5,.52
  end
  local h=math.max(400,math.ceil(count/2)*84+40)
  local narrow=w<610;local center=w*.5;local bodyW=math.min(205,w*.32);local bodyH=math.min(380,h-55)
  local bodyX=p.x+center-bodyW/2;local bodyY=p.y+28+(h-bodyH-40)/2
  local border=rgba(.30,.58,.80,.9)
  d:AddRectFilled(p,V(p.x+w,p.y+h),rgba(.035,.075,.13,.99),12)
  d:AddRect(p,V(p.x+w,p.y+h),border,12,15,1)
  d:AddRectFilledMultiColor(V(bodyX,bodyY),V(bodyX+bodyW,bodyY+bodyH),rgba(.12,.25,.38,1),rgba(.055,.10,.19,1),rgba(.035,.075,.14,1),rgba(.08,.16,.25,1))
  local key=tostring(a.server)..'-'..tostring(a.nick)..'-'..tostring(a.profile.skin or 'unknown')
  local portraitPath=getWorkingDirectory()..'/config/Cripto_Shewa/portraits/'..key..'.png'
  N.portraitCache=N.portraitCache or {}
  local portrait=N.portraitCache[key]
  if portrait==nil then
   local ok,tex=pcall(imgui.CreateTextureFromFile,portraitPath);portrait=ok and tex or false;N.portraitCache[key]=portrait
  end
  local x=bodyX+bodyW*.5;local function pt(fx,fy)return V(bodyX+bodyW*fx,bodyY+bodyH*fy)end
  if portrait then
   d:AddImage(portrait,V(bodyX,bodyY),V(bodyX+bodyW,bodyY+bodyH),V(0,0),V(1,1),rgba(1,1,1,1))
  else
   -- A deliberately schematic empty stand; never impersonates the player's actual model.
   local body=rgba(.60,.79,.94,.95);local shade=rgba(.37,.59,.76,1)
    d:AddCircleFilled(pt(.50,.11),bodyW*.115,body,32)
    d:AddRectFilled(pt(.455,.16),pt(.545,.24),shade,4)
    d:AddTriangleFilled(pt(.31,.27),pt(.69,.27),pt(.60,.53),body)
    d:AddTriangleFilled(pt(.31,.27),pt(.60,.53),pt(.40,.53),body)
    d:AddRectFilled(pt(.39,.50),pt(.61,.59),body,7)
    d:AddLine(pt(.34,.28),pt(.24,.43),body,bodyW*.089)
    d:AddLine(pt(.24,.43),pt(.20,.55),shade,bodyW*.075)
    d:AddCircleFilled(pt(.20,.55),bodyW*.048,body,18)
    d:AddLine(pt(.66,.28),pt(.76,.43),body,bodyW*.089)
    d:AddLine(pt(.76,.43),pt(.80,.55),shade,bodyW*.075)
    d:AddCircleFilled(pt(.80,.55),bodyW*.048,body,18)
    d:AddLine(pt(.445,.57),pt(.41,.77),body,bodyW*.12)
    d:AddLine(pt(.41,.77),pt(.38,.94),shade,bodyW*.09)
    d:AddLine(pt(.555,.57),pt(.59,.77),body,bodyW*.12)
    d:AddLine(pt(.59,.77),pt(.62,.94),shade,bodyW*.09)
    d:AddRectFilled(pt(.30,.92),pt(.44,.97),body,5)
    d:AddRectFilled(pt(.56,.92),pt(.70,.97),body,5)
    local t='СХЕМА СЕТА';local s=imgui.CalcTextSize(t);d:AddText(V(x-s.x/2,bodyY+bodyH+4),rgba(.75,.84,.92,1),t)
  end
  local cw=math.max(68,(w-bodyW)/2-27)
  for i=1,count do
   local v=list[i];local left=i%2==1;local ix=math.floor((i-1)/2)
   local cy=p.y+18+ix*84;local cx=left and(p.x+9)or(p.x+w-cw-9)
   local fx,fy=zone(v);local anchor=pt(fx,fy);local edge=V(left and cx+cw or cx,cy+40)
   local lc=rgba(.42,.78,.96,.78)
   d:AddLine(anchor,V(left and bodyX-7 or bodyX+bodyW+7,cy+40),lc,1);d:AddLine(V(left and bodyX-7 or bodyX+bodyW+7,cy+40),edge,lc,1)
   d:AddCircleFilled(anchor,3.3,lc,12)
   d:AddRectFilled(V(cx,cy),V(cx+cw,cy+76),rgba(.07,.15,.22,.98),7);d:AddRect(V(cx,cy),V(cx+cw,cy+76),border,7,15,1)
   local size=narrow and 30 or 45;local tex=N.icon(v.id)
   if tex then d:AddImage(tex,V(cx+5,cy+10),V(cx+5+size,cy+10+size),V(0,0),V(1,1),rgba(1,1,1,1))else d:AddRectFilled(V(cx+5,cy+10),V(cx+5+size,cy+10+size),rgba(.18,.30,.43,1),6)end
   local title=v.name or 'Предмет';local limit=math.max(20,cw-size-15);local short=title;while #short>0 and imgui.CalcTextSize(short..'…').x>limit do local j=#short;while j>1 and short:byte(j)>=128 and short:byte(j)<=191 do j=j-1 end;short=short:sub(1,j-1) end;d:AddText(V(cx+size+9,cy+12),rgba(.88,.96,1,1),short==title and title or short..'…')
   if v.rating then d:AddText(V(cx+7,cy+57),rgba(.48,.95,.66,1),tostring(v.rating))elseif v.enchant then d:AddText(V(cx+7,cy+57),rgba(.48,.95,.66,1),'+'..v.enchant)end
  end
  imgui.SetCursorScreenPos(p);imgui.Dummy(V(w,h));imgui.Spacing()
  if not portrait then
   imgui.TextWrapped('Манекен экипировки • точки крепления и реальные значки. Модель: '..tostring(a.profile.skin or '?'))
  else imgui.TextDisabled('Снимок персонажа • схема точек крепления');end
  if imgui.Button('Обновить снимок##wardrobe')then N.portraitCache[key]=nil end
  imgui.TextWrapped('Далее — полные характеристики каждого надетого предмета.')
 end

 function N.dashboardData(stats,a,nick,now)
  local result={profile={},stash={rows={},drops={},total=0,today=0,owned=0,types=0},set={slots={},bonuses={}},income={}}
  local p=result.profile;local pass=asTable(a.pass)
  if type(pass.premVip)=='boolean' then p.premium=pass.premVip end
  p.premiumLevel=num(pass.premLevel,0,100);if type(pass.addVip)=='boolean' then p.addVip=pass.addVip end
  if type(pass.medHas)=='boolean' then p.med=pass.medHas end;if type(pass.milHas)=='boolean' then p.mil=pass.milHas end
  if type(a.hotel)=='boolean' then p.hotel=a.hotel end;p.passAt=num(pass.at,1577836800,4102444800)
  p.mafia=num(a.mafia,0,1000000);p.divPerm=num(a.divPerm,0,1000000);p.divTemp=num(a.divTemp,0,1000000)
  p.nftKnown=type(a.items)=='table';p.nft=0
  p.nftTypes={}
  for i,k in ipairs({'nft1','nft2','nft3'})do local v=asTable(asTable(a.items)[k]);if v.has==true then p.nft=p.nft+1 elseif v.has~=false then p.nftKnown=false end;p.nftTypes[i]={id=k,has=type(v.has)=='boolean'and v.has or nil};if v.has==false then p.nftTypes[i].has=false end end
  if not p.nftKnown then p.nft=nil end
  local set=result.set;local equipped=asTable(a.set)
  set.name=txt(equipped.preset,140);set.count=num(a.setTotal,1,10);set.current=num(a.setPage,1,10)
  if set.count then for i=1,set.count do set.slots[i]={number=i,active=i==set.current,name=i==set.current and set.name or nil}end end
  local worn=asTable(asTable(a.wornInfo).items)
  local function percent(s)if type(s)~='string' then return end;local q=s:match('^%s*([%+%-]?%d+[%,%.]?%d*)%%%s*$');return q and tonumber((q:gsub(',','.')))end
  local wanted={['Шанс кейса Anarchy в PayDay']='anarchy',['Скорость крафта']='craft',['КД тайников']='stash'}
  set.color=nil
  local mixed=false;local earliest=nil;local at=num(asTable(a.wornInfo).at,1577836800,4102444800)
  for _,v in ipairs(worn)do
   if type(v)=='table'then
    if type(v.color)=='string' and v.color~='' then if set.color and set.color~=v.color then mixed=true else set.color=v.color end end
    if type(v.burn)=='string' and at and at<=now then
     local d=tonumber(v.burn:match('(%d+)%s*д%.'))or 0;local h=tonumber(v.burn:match('(%d+)%s*ч%.'))or 0;local m=tonumber(v.burn:match('(%d+)%s*мин%.'))or 0
     if d+h+m>0 then local untilAt=at+d*86400+h*3600+m*60;if not earliest or untilAt<earliest then earliest=untilAt end end
    end
    for _,list in ipairs({asTable(v.bonuses),asTable(v.special)})do
     for _,pair in ipairs(list)do if type(pair)=='table'then local key=wanted[pair[1]];local val=percent(pair[2]);if key and val and math.abs(val)<=100 then set.bonuses[key]=(set.bonuses[key]or 0)+val end end end
    end
   end
  end
  if mixed then set.color='Разные' end;set.burnAt=earliest
  local day=os.date('%Y-%m-%d',now);local today=asTable(asTable(asTable(stats.days)[day])[nick]);local opens=asTable(today.open);local sources=asTable(asTable(stats.src)[nick])
  local st=result.stash;local names={{'vc','Тайник Vice City'},{'ls','Тайник Лос Сантоса'},{'elon','Тайник Илона Маска'},{'plat','Сундук платиновой рулетки'},{'rould','Сундук рулетки (донат)'},{'roul','Сундук рулетки'}}
  local rewards={};st.known=type(a.items)=='table';st.historyKnown=false;st.todayKnown=type(today.open)=='table'
  for _,pair in ipairs(names)do
   local k,name=pair[1],pair[2];local v=asTable(asTable(a.items)[k]);local h=asTable(sources[name]);local cnt=num(v.cnt,0,10000);if cnt==nil and v.has==false then cnt=0 end
   local n=nil
   for date,by in pairs(asTable(stats.days))do if type(date)=='string' and date:match('^%d%d%d%d%-%d%d%-%d%d$') and date<=day then
    local rec=asTable(asTable(by)[nick]);if type(rec.open)=='table' then local q=num(rec.open[k],0,100000000);if q then n=(n or 0)+q elseif n==nil then n=0 end end
   end end
   local t=num(opens[k],0,100000000);if st.todayKnown and opens[k]==nil then t=0 end
   if cnt and cnt>0 or n and n>0 or t and t>0 then
    local row={name=name,count=cnt,today=t,total=n,ready=0,nextAt=nil,timerAt=num(v.timesAt,1577836800,4102444800)}
    for _,x in ipairs(asTable(v.times))do local ts=num(x,1577836800,4102444800);if ts then if ts<=now then row.ready=row.ready+1 elseif not row.nextAt or ts<row.nextAt then row.nextAt=ts end end end
    row.timerKnown=cnt~=nil and #asTable(v.times)==cnt and row.timerAt~=nil and row.timerAt<=now
    if not row.timerKnown then row.ready=nil;row.nextAt=nil end
    if cnt and cnt>0 then st.owned=st.owned+cnt;st.types=st.types+1 end
    if t then st.today=st.today+t end;if n~=nil then st.total=st.total+n;st.historyKnown=true end
    for name2,q in pairs(asTable(h.cnt))do local qty=num(q,1,100000000);if qty and txt(name2,220)then rewards[name2]=(rewards[name2]or 0)+qty end end
    st.rows[#st.rows+1]=row
   end
  end
  for name,q in pairs(rewards)do st.drops[#st.drops+1]={name=name,qty=q} end
  table.sort(st.drops,function(x,y)return x.qty>y.qty or x.qty==y.qty and x.name<y.name end)
  result.income.sources={};local incomeNames={salary='Зарплата',div='Дивиденды',deposit='Депозит',stash='Тайники',bonus='Бонусы',cont='Контейнеры',skin='Скин',mafia='Мафия',item='Предметы',donate='Донат'}
  for key,label in pairs(incomeNames)do local v=asTable(asTable(today.k)[key]);local m=num(v.m,0,1e15);local az=num(v.az,0,1e15);if (m and m>0)or(az and az>0)then result.income.sources[#result.income.sources+1]={name=label,m=m,az=az}end end
  table.sort(result.income.sources,function(x,y)return (x.m or 0)>(y.m or 0)end)
  return result
 end
 function N.statsRange(dates,days,now)
  local cutoff=os.date('*t',now);cutoff.day=cutoff.day-days+1;cutoff.hour=0;cutoff.min=0;cutoff.sec=0;cutoff.isdst=nil
  local first=os.date('%Y-%m-%d',os.time(cutoff));local today=os.date('%Y-%m-%d',now);local r={money=0,online=0,moneyDays=0,onlineDays=0,rows={}}
  for _,v in ipairs(dates or{})do if v.day>=first and v.day<=today then
    if v.money~=nil then r.money=r.money+v.money;r.moneyDays=r.moneyDays+1 end
    if v.online~=nil then r.online=r.online+v.online;r.onlineDays=r.onlineDays+1 end
    r.rows[#r.rows+1]=v
  end end
  return r
 end
 function N.hourBins(rows,now,currency)
  local day=os.date('%Y-%m-%d',now);local h=tonumber(os.date('%H',now));local bins={};local count=0
  for i=0,h do bins[i+1]=0 end
  for _,e in ipairs(rows or{})do
   if type(e)=='table' and type(e.ts)=='number' and e.ts<=now and os.date('%Y-%m-%d',e.ts)==day and e.currency==currency and num(e.amount,0,1e12)and payday and payday:isPaydayCredit(e)then
    local k=tonumber(os.date('%H',e.ts))+1;if bins[k]~=nil then bins[k]=bins[k]+e.amount;count=count+1 end
   end
  end
  return bins,count
 end
 function N.iconByName(name)
  if not N.nameIcons then
   N.nameIcons={};local catalog=N.read(getWorkingDirectory()..'/config/Cripto_Shewa/my-stuff-catalog-v1.json')or{}
   for id,v in pairs(catalog)do if type(v)=='table'and type(v[1])=='string' and tonumber(id) then
    if N.nameIcons[v[1]]~=nil then N.nameIcons[v[1]]=false else N.nameIcons[v[1]]=tonumber(id)end
   end end
  end
  return N.nameIcons[name]or nil
 end
 local function status(v)if v==nil then return 'Нет данных' elseif v then return 'Есть' else return 'Нет' end end
 -- Compact metric tiles without fake item art.
 function N.kpiHeight(w,title,value,detail)
  local tw=math.max(52,w-24)
  local th=math.max(20,imgui.CalcTextSize(title,nil,false,tw).y)
  if headingFont then imgui.PushFont(headingFont)end
  local vh=math.max(24,imgui.CalcTextSize(value,nil,false,tw).y)
  if headingFont then imgui.PopFont()end
  local dh=detail and math.max(19,imgui.CalcTextSize(detail,nil,false,tw).y)or 0
  return math.max(86,th+vh+dh+35)
 end
 local function kpi(key,title,val,detail)
  local w=math.max(100,imgui.GetContentRegionAvail().x-2);local value=tostring(val==nil and '—'or val)
  local h=N.kpiHeight(w,title,value,detail)
  local p=imgui.GetCursorScreenPos();local d=imgui.GetWindowDrawList()
  local active=key=='stats-kpi1'or key=='stash-kpi1'or key=='money1'
  d:AddRectFilled(p,V(p.x+w,p.y+h),active and rgba(.105,.20,.205,1)or rgba(.085,.103,.132,1),9)
  d:AddRect(p,V(p.x+w,p.y+h),active and rgba(.33,.82,.70,.9)or rgba(.25,.32,.40,.75),9,15,1)
  if active then d:AddRectFilled(V(p.x+12,p.y+1),V(p.x+w-12,p.y+3),rgba(.33,.82,.70,1),2)end
  imgui.SetCursorScreenPos(V(p.x+11,p.y+9));imgui.BeginGroup()
  uiSkins.reliefText(title,C(.67,.76,.85,1),nil,math.max(52,w-24),0)
  uiSkins.reliefText(value,val==nil and C(.68,.72,.79,1)or C(.64,.98,.84,1),headingFont,math.max(52,w-24),0)
  if detail then imgui.TextWrapped(detail)end
  imgui.EndGroup()
  imgui.SetCursorScreenPos(p);imgui.Dummy(V(w,h));imgui.Spacing()
 end
 local function grid(n,rows,fn)
  if #rows==0 then return end
  local avail=imgui.GetContentRegionAvail().x
  local cols=avail>=780 and n or avail>=480 and math.min(n,2)or 1
  N.gridSerial=(N.gridSerial or 0)+1
  imgui.Columns(cols,'##dashboardGrid'..N.gridSerial,false)
  for i,v in ipairs(rows)do fn(v,i);imgui.NextColumn()end
  imgui.Columns(1)
 end
 N.grid=grid
 local function hours(v)if v==nil then return 'Нет данных' end;return math.floor(v/3600)..' ч '..math.floor(v%3600/60)..' мин' end
 function N.profileDashboard(a)
  local x=a.dashboard and a.dashboard.profile or {};local p=a.profile
  local l={};datum(l,'Сервер',a.serverName);datum(l,'Уровень',p.level);datum(l,'Работа',p.job);datum(l,'Организация',p.organization);datum(l,'Семья',p.family)
  datum(l,'VIP',p.vip);datum(l,'Premium уровень',x.premiumLevel);datum(l,'Скан',dt(a.profileAt))
  card('dash-profile',a.nick,'profile',nil,l)
  if p.exp and p.need and p.need>0 then imgui.ProgressBar(math.min(1,p.exp/p.need),V(-1,20),p.exp..' / '..p.need..' EXP')end
  grid(3,{{'AZ',p.az},{'BTC',p.btc},{'ASC',p.asc}},function(v,i)kpi('money'..i,v[1],v[2],p.coinsAt and dt(p.coinsAt)or 'Последний скан')end)
  imgui.Text('Документы и статусы')
  grid(3,{{'Военный билет',x.mil},{'Медкарта',x.med},{'Отель',x.hotel},{'ADD VIP',x.addVip},{'Premium',x.premium}},function(v,i)kpi('doc'..i,v[1],status(v[2]),x.passAt and dt(x.passAt)or nil)end)
  local l2={};datum(l2,'Монеты мафии в инвентаре',x.mafia);datum(l2,'Вечные договоры',x.divPerm);datum(l2,'Временные договоры',x.divTemp);datum(l2,'НФТ контейнеры',x.nft)
  card('profile-props','Награды, договоры и НФТ','chart',nil,l2)
  if a.dashboard then local rows=a.dashboard.stash.rows;if #rows>0 then imgui.Text('Тайники и сундуки');grid(2,rows,function(v,i)local l={};datum(l,'Количество',v.count);datum(l,'Готово по сохранённым таймерам',v.ready);datum(l,'Следующая готовность',v.nextAt and dt(v.nextAt));card('profile-stash'..i,v.name,'bag',N.iconByName(v.name),l)end) end end
  if imgui.Button('Все тайники##profileStash')then tab=44 end
 end
 function N.stashDashboard(a)
  local s=a.dashboard and a.dashboard.stash;if not s then imgui.TextWrapped('Нет подтверждённых данных тайников. Открой игровой инвентарь и просканируй профиль.');return end
  grid(3,{{'Тайники и сундуки',s.known and s.owned or nil,s.types..' видов'},{'Открыто сегодня',s.todayKnown and s.today or nil},{'За всё время',s.historyKnown and s.total or nil}},function(v,i)kpi('stash-kpi'..i,v[1],v[2],v[3])end)
  grid(3,s.rows,function(v,i)local l={};datum(l,'В наличии',v.count);datum(l,'Сегодня',v.today);datum(l,'Всего',v.total);if v.timerKnown then datum(l,'Готово',v.ready);datum(l,'Следующий',v.nextAt and dt(v.nextAt));datum(l,'Таймеры получены',dt(v.timerAt))end;card('stash-row'..i,v.name,'bag',N.iconByName(v.name),l)end)
  imgui.Text('Супер-призы • подтверждённые находки')
  local prizeList={{name='Набор реставрации для аксессуара'},{name='Платиновый ящик с секретной машиной'}}
  for _,p in ipairs(prizeList)do for _,v in ipairs(s.drops)do if v.name==p.name then p.qty=v.qty end end end
  grid(2,prizeList,function(v,i)local l={};datum(l,'Зафиксировано',v.qty or(s.historyKnown and 'Пока не выпадал' or 'Нет истории'));card('stash-super'..i,v.name,'bag',N.iconByName(v.name),l)end)
  imgui.Text('Выпавшие предметы • история персонажа')
  kpi('stash-drops','Разных предметов',#s.drops,'Цена не рассчитана без подтверждённых котировок')
  grid(3,s.drops,function(v,i)local l={};datum(l,'Получено',v.qty);card('drop'..i,v.name,'bag',N.iconByName(v.name),l)end)
 end
 function N.drawHourly(bins,currency)
  if type(bins)~='table'or #bins<1 then return false end
  local maxv=0
  for _,v in ipairs(bins)do if type(v)~='number'or v<0 or v~=v or v==math.huge then return false end;maxv=math.max(maxv,v)end
  local p=imgui.GetCursorScreenPos();local w=math.max(180,imgui.GetContentRegionAvail().x-2)
  local h=178;local d=imgui.GetWindowDrawList()
  d:AddRectFilled(p,V(p.x+w,p.y+h),rgba(.065,.087,.119,1),9)
  d:AddRect(p,V(p.x+w,p.y+h),rgba(.20,.29,.38,.9),9,15,1)
  local x1=p.x+70;local x2=p.x+w-18;local y1=p.y+16;local y2=p.y+h-28
  local scale=math.max(1,maxv)
  for i=0,4 do
   local y=y2-(y2-y1)*i/4
   d:AddLine(V(x1,y),V(x2,y),rgba(.29,.35,.45,.42),1)
   local label=string.format('%.0f',maxv*i/4)
   if #label>6 then label=string.format('%.1fM',maxv*i/4000000)end
   d:AddText(V(p.x+8,y-7),rgba(.62,.72,.81,1),label)
  end
  local function pt(i) return V(x1+(x2-x1)*(i-1)/math.max(1,#bins-1),y2-(y2-y1)*bins[i]/scale)end
  for i=1,#bins-1 do
   local u,v=pt(i),pt(i+1)
   d:AddTriangleFilled(u,v,V(v.x,y2),rgba(.27,.80,.64,.19))
   d:AddTriangleFilled(u,V(v.x,y2),V(u.x,y2),rgba(.27,.80,.64,.19))
   d:AddLine(u,v,rgba(.40,.95,.76,1),2)
  end
  for i=1,#bins do
   local q=pt(i);d:AddCircleFilled(q,2.5,rgba(.66,1,.88,1),10)
   if i==1 or i==#bins or ((i-1)%math.max(1,math.ceil(#bins/6)))==0 then
    d:AddText(V(math.min(q.x-7,x2-19),y2+7),rgba(.67,.76,.85,1),string.format('%02d',i-1))
   end
  end
  imgui.Dummy(V(w,h));imgui.Spacing();return true
 end
 function N.statsDashboard(a)
  N.period=N.period or 1
  for _,n in ipairs({1,7,14,30})do if imgui.Button((n==1 and 'Сегодня'or n..' дней')..'##statperiod'..n)then N.period=n end;if n~=30 then imgui.SameLine()end end
  local now=os.time();local r=N.statsRange(a.dates,N.period,now);local today=N.statsRange(a.dates,1,now);local yesterday=N.statsRange(a.dates,1,now-86400);local month=N.statsRange(a.dates,30,now)
  local function money(x)return x.moneyDays>0 and priceLabel(x.money,'sa')or 'Нет данных'end
  grid(4,{{'Сегодня',money(today)},{'Вчера',money(yesterday)},{'За период',money(r)},{'30 дней',money(month)}},function(v,i)kpi('stats-kpi'..i,v[1],v[2])end)
  grid(3,{{'Онлайн сегодня',hours(today.onlineDays>0 and today.online or nil)},{'Онлайн вчера',hours(yesterday.onlineDays>0 and yesterday.online or nil)},{'Доход за час',r.online>0 and r.moneyDays>0 and priceLabel(r.money*3600/r.online,'sa')or 'Нет данных'}},function(v,i)kpi('online-kpi'..i,v[1],v[2])end)
  imgui.Text('Доход по часам сегодня • собственный журнал BROOKS')
  local rows=payday and payday:rows('today')or{};local bins,count=N.hourBins(rows,now,a.server==0 and 'VC$'or '$')
  if count>0 and N.drawHourly(bins,a.server==0 and 'vc'or'sa')then
   imgui.TextDisabled('Только зафиксированные начисления; не весь доход. 00:00 — '..os.date('%H:00',now))
  else imgui.TextWrapped('Часовой график появится после реальных пейдеев BROOKS.')end
  local daily=a.dailyBreakdown
  if daily then
   imgui.Text('Монеты, кейсы и открытия • сохранённая статистика')
   grid(3,{{'AZ на счёт',daily.az},{'AZ талонами',daily.vouchers},{'Временные AZ',daily.tempAZ},{'Case Anarchy',daily.cases},{'Тайники открыты',daily.stash},{'Чаще получено',daily.top and (daily.top..' ×'..daily.topQty)or nil}},function(v,i)kpi('daily-extra'..i,v[1],v[2])end)
   if daily.delta then imgui.TextWrapped('Сегодня к среднему за 7 предыдущих записанных дней: '..(daily.delta>=0 and '+'or'')..daily.delta..'% (текущий день ещё не завершён).')end
   imgui.TextDisabled('Источник: локальная статистика текущего персонажа; не суммируется с журналом BROOKS.')
  end
  local sources=a.dashboard and a.dashboard.income.sources or {}
  if #sources>0 then imgui.Text('Источники дохода сегодня');grid(2,sources,function(v,i)local l={};datum(l,'Деньги',v.m and priceLabel(v.m,'sa'));datum(l,'AZ',v.az);card('stats-source'..i,v.name,'chart',nil,l)end)end
  imgui.Text('История по дням')
  for i,v in ipairs(r.rows)do local l={};datum(l,'Доход',v.money and priceLabel(v.money,'sa'));datum(l,'Онлайн',hours(v.online));card('statday'..i,v.day,'chart',nil,l)end
 end


 function N.rewardPrices(a)
  local T=uiSkins.toolsHub;local S=uiSkins.dailyStats
  local prices,server=S.rewardPriceBook()
  if not prices or server~=a.server then imgui.TextWrapped('Нет подтвержденного аккаунта или сервера.');return end
  local st=a.dashboard and a.dashboard.stash
  local drops=st and st.drops or {}
  local report=S.rewardPriceRows(drops,prices)
  local currency=server==0 and 'vc' or 'sa'
  imgui.Text('Цены наград из тайников')
  imgui.TextWrapped('История выпадений за всё время. Оценка по вашим ценам, не наличные деньги.')
  grid(3,{{'С ценой',report.priced,report.pricedQty..' шт.'},{'Без цены',report.unpriced,report.unpricedQty..' шт.'},{'Оценка',report.priced>0 and priceLabel(report.total,currency) or nil,'по назначенным ценам'}},function(v,i)kpi('reward-price-'..i,v[1],v[2],v[3])end)
  if imgui.Button('Все##rewardFilter')then N.rewardFilter='all'end
  imgui.SameLine();if imgui.Button('Без цены##rewardFilter')then N.rewardFilter='missing'end
  imgui.SameLine();if imgui.Button('С ценой##rewardFilter')then N.rewardFilter='priced'end
  local search=priceFold(T.input('rewardSearch','Поиск предмета',260))
  local filter=N.rewardFilter or 'all'
  local list={}
  for _,r in ipairs(report.rows)do
   if (filter=='all'or(filter=='missing'and not r.price)or(filter=='priced'and r.price)) and (search==''or priceFold(r.name):find(search,1,true)) then list[#list+1]=r end
  end
  if #list==0 then imgui.TextWrapped('Нет подходящих подтвержденных наград.');return end
  for _,r in ipairs(list)do
   local key='rewardPrice_'..sha256(r.name):sub(1,20)
   local detail=r.qty..' шт. | '..(r.price and ('Цена за шт.: '..priceLabel(r.price,currency)..' | Всего: '..priceLabel(r.value,currency))or'Цена не задана')
   T.row(r.name,detail,r.name)
   local input=T.input(key,'Цена за 1 шт.',160)
   imgui.SameLine()
   if imgui.SmallButton('Сохранить##'..key)then
    local v=S.parseRewardPrice(input)
    if v and S.setRewardPrice(r.name,v)then T.clear(key);N.rewardNote='Цена сохранена.'else N.rewardNote='Введите целую положительную цену.'end
   end
   if r.price then imgui.SameLine();if imgui.SmallButton('Убрать##'..key)then S.setRewardPrice(r.name,nil);T.clear(key);N.rewardNote='Цена удалена.'end end
  end
  if N.rewardNote then imgui.TextWrapped(N.rewardNote)end
 end
 function N.page(id)
  N.gridSerial=0
  N.scanHeader()
  local a=N.data
  if not a then imgui.TextWrapped('Нажми сканировать. Уже сохранённые профиль, вещи, сет, авто и дома загрузятся одной кнопкой.');return end
  if a.sourceLimited then imgui.TextWrapped('Самостоятельный режим BROOKS. Сет, транспорт и дома пока не получены из игры. Открой свой обычный инвентарь и повтори сканирование; неизвестные данные не означают ноль.')end
  local curr=a.server==0 and 'vc'or'sa'
  local function headline(s,value)uiSkins.reliefText(s..'  '..tostring(value or'—'),C(.40,.96,.66,1),uiSkins.winterNavFont or headingFont,nil,2);imgui.Spacing()end
  if id==39 then
   N.profileDashboard(a)
   separator()
   headline('Ежедневные задания',#(a.tasks or {}))
   if not a.tasksBound then imgui.TextWrapped('Список заданий из последнего сохранения. Личный прогресс пока не подтверждён для этого персонажа.')end
   if a.tasksAt then imgui.TextDisabled('Сохранено: '..dt(a.tasksAt))end
   if #(a.tasks or {})==0 then imgui.TextWrapped('Нет сохранённого списка заданий.')end
   for i,v in ipairs(a.tasks or{})do
    local details={};datum(details,'Цель',v.goal)
    if v.progress~=nil then datum(details,'Прогресс',v.progress..' / '..tostring(v.goal or '?'));datum(details,'Статус',v.completed and 'Выполнено' or 'В процессе')end
    card('task'..i,v.title,'bag',nil,details)
   end
  elseif id==34 then
   if imgui.Button('Справочник охранников и аур##knowledgeSet')then tab=32 end
   headline('Твой сет',#a.set..' элементов')
   local st=a.dashboard and a.dashboard.set
   if st then
    grid(3,st.slots,function(v,i)kpi('set-slot'..i,'Слот '..v.number,v.name or 'Не прочитан',v.active and 'Надет' or 'Не надет')end)
    local b=st.bonuses;grid(3,{{'Шанс Anarchy',b.anarchy},{'Скорость крафта',b.craft},{'КД тайников',b.stash}},function(v,i)kpi('set-bonus'..i,v[1],v[2]~=nil and (tostring(v[2])..'%')or nil,'Сумма наблюдаемых свойств')end)
    if st.color then row('Окрас',st.color)end;if st.burnAt then row('Выгорание',st.burnAt<=os.time()and 'По сохранённому таймеру уже выгорает' or dt(st.burnAt))end
   end
   N.wardrobe(a)
   row('Среднее качество',a.setQuality);row('Модель скина',a.profile.skin);row('Данные сета',dt(a.setAt))
   local lo,hi=N.listRange(a.set)
   grid(2,a.set,function(v,i)local l={}
    datum(l,'Класс',v.class);datum(l,'Заточка',v.enchant and '+'..v.enchant);datum(l,'Качество',v.rating);datum(l,'Прочность',v.strength);datum(l,'Сила',v.power);datum(l,'Цвет',v.color);datum(l,'Окраска',v.paint);datum(l,'Набор',v.setTag)
    if v.setHave and v.setAll then datum(l,'Собрано',v.setHave..' / '..v.setAll)end
    datum(l,'Время действия',v.burn);datum(l,'Перенос',v.transferLabel or (type(v.transfer)=='string'and v.transfer or nil))
    for _,b in ipairs(v.bonuses or{})do datum(l,b.label,b.value)end
    for _,b in ipairs(v.special or{})do datum(l,b.label,b.value)end
    if #(v.bonuses or{})==0 and #(v.special or{})==0 then datum(l,'Бонусы','В сохранении не указаны')end
    card('set'..i,v.name,'bag',v.id,l)
   end)
   imgui.TextDisabled('Эффекты указаны по каждой вещи, без выдуманного суммирования.')
  elseif id==35 then
   headline('Транспорт',#a.cars..' машин')
   row('Сохранено',dt(a.carsAt));local lo,hi=N.listRange(a.cars)
   grid(2,a.cars,function(v,i)local l={}
    datum(l,'Статус',v.status or'Не указан');datum(l,'Модель в каталоге',v.iconId);datum(l,'Пробег',v.mileage);datum(l,'Номер',v.plate);datum(l,'Тюнинг',v.upgrades or'В сохранении нет');datum(l,'Характеристики',v.details or'В сохранении нет')
    card('car'..i,v.name,'car',v.iconId,l)
   end)
  elseif id==36 then
   headline('Недвижимость',#a.houses..' домов');row('Сохранено',dt(a.housesAt))
   for i,v in ipairs(a.houses)do local l={};datum(l,'Номер',v.number);datum(l,'Статус',v.status);datum(l,'Название',v.title);datum(l,'Сведения',v.details)
    card('house'..i,v.name,'house',nil,l)
   end
   headline('Другое имущество',#a.props)
   imgui.TextDisabled('Бизнесы: отдельная статистика пока не подтверждена.')
   for i,v in ipairs(a.props)do local l={};datum(l,'Описание',v.details or'Нет сохранённых сведений');card('prop'..i,v.name,'house',nil,l)end
  elseif id==37 then
   headline('Инвентарь',#a.inventory..' позиций');row('Количество подтверждено',a.knownQty..' / '..#a.inventory);row('Источник',a.invSource)
   local val=a.valuation or {rows={},known=0}
   row('Подтверждённые цены',val.known..' / '..#a.inventory)
   if val.known>0 then row('Рыночная сумма известных позиций',priceLabel(val.mid,curr))end
   local lo,hi=N.listRange(val.rows)
   grid(2,val.rows,function(entry,i)local v,q=entry.v,entry.q;local l={}
    datum(l,'ID',v.id);datum(l,'Слот',v.slot);datum(l,'Количество',v.qty or'Не подтверждено');datum(l,'Заточка',v.enchant and '+'..v.enchant);datum(l,'Качество',v.quality);datum(l,'Прочность',v.condition)
    if q and type(q.mid)=='number' then datum(l,'Рыночная цена партии',priceLabel(q.mid,curr));if v.qty and v.qty>0 then datum(l,'За одну штуку',priceLabel(q.mid/v.qty,curr))end
    else datum(l,'Цена','Нет подтверждённой цены')end
    card('inv'..i,v.name,'bag',v.id,l)
   end)
  elseif id==38 then
   N.statsDashboard(a)
  elseif id==50 then
   N.rewardPrices(a)
  elseif id==44 then
   N.stashDashboard(a)
  end
 end
end

-- BROOKS PENTHOUSE: only the presentation shell and a manual price calculator.
do
 local P={background=nil,calc=nil}
 uiSkins.penthouse=P
 local V,C=imgui.ImVec2,imgui.ImVec4
 local function rgba(r,g,b,a)return imgui.GetColorU32Vec4(C(r,g,b,a or 1))end
 local groups={
  {name='STATS',label='Аккаунт',home=39,items={{'Мой профиль',39,'person'},{'Статистика',38,'stats'},{'Мой сет',34,'set'},{'Тайники',44,'bag'},{'Бизнесы',47,'house'},{'НФТ',48,'bag'},{'Аренда',49,'house'},{'Имущество',36,'house'},{'Транспорт',35,'car'},{'Инвентарь',37,'bag'},{'Аксессуары',23,'set'},{'Пейдей',13,'stats'}}},
  {name='TRADER',label='Торговля',home=8,items={{'Цены наград',50,'price'},{'Рыночные цены',8,'price'},{'Скупка',43,'price'},{'Лавка',27,'price'},{'Склад',26,'bag'},{'Продажи',31,'price'},{'Логи',28,'stats'},{'История цен',12,'stats'},{'Оценка обмена',29,'price'},{'Калькулятор',41,'calc'},{'Умный рынок',21,'price'},{'Сканер лавок',20,'bag'},{'Оценка инвентаря',33,'bag'},{'АвтоБазар',18,'car'},{'Донат-скидки',25,'price'}}},
  {name='MINING',label='Майнинг',home=45,items={{'Майнинг',45,'stats'},{'База знаний',32,'all'}}},
  {name='CRAFTER',label='Крафт',home=46,items={{'Крафты и попытки',46,'set'},{'Инвентарь',37,'bag'},{'Склад',26,'bag'}}},
  {name='TOOLS',label='Инструменты',home=40,items={{'Все функции',40,'all'},{'Карта подарков',42,'bag'},{'Серверы и очереди',11,'stats'},{'Telegram',24,'gear'},{'Настройки',10,'gear'},{'База знаний',32,'all'}}}
 }
 local function groupOf(id,preferred)
  if groups[preferred or 0]then for _,v in ipairs(groups[preferred].items)do if v[2]==id then return preferred end end end
  for i,g in ipairs(groups)do for _,v in ipairs(g.items)do if v[2]==id then return i end end end
  return 5
 end
 P.groups=groups;P.groupOf=groupOf;P.activeGroup=1
 local actions={{'Профиль',39},{'Мой сет',34},{'Транспорт',35},{'Имущество',36},{'Инвентарь',37},{'Статистика',38},{'Тайники',44},{'Пейдей',13},{'Telegram',24},{'Средние цены',8},{'История цен',12},{'Умный рынок',21},{'Сканер лавок',20},{'Оценка обмена',29},{'Склад',26},{'Скупка',43},{'Лавка',27},{'Логи',28},{'История продаж',31},{'АвтоБазар',18},{'Донат-скидки',25},{'Аксессуары',23},{'Очереди серверов',11},{'Прямой скан инвентаря',33},{'База знаний',32},{'Карта подарков',42},{'Калькулятор',41}}
 local titles={[50]='Цены наград',[10]='Настройки',[13]='Пейдей',[24]='Telegram',[21]='Умный рынок',[20]='Сканер лавок',[8]='Цены',[12]='История цен',[11]='Серверы и очереди',[18]='АвтоБазар',[23]='Аксессуары и бонусы',[25]='Донат-скидки',[26]='Склад',[27]='Лавка',[28]='Логи',[29]='Обмен',[30]='Инвентарь',[31]='История продаж',[32]='База знаний',[33]='Оценка инвентаря',[34]='Мой сет',[35]='Транспорт',[36]='Имущество',[37]='Инвентарь',[38]='Статистика',[39]='Профиль',[40]='Все функции',[41]='Калькулятор цен',[42]='Карта подарков',[43]='Скупка',[44]='Тайники',[45]='Майнинг',[46]='Крафты',[47]='Бизнесы',[48]='НФТ',[49]='Аренда',[9]='Мой сет'}
 function P.layout(w,h,active)
  local gap=12;local top=91;local bottom=28
  local side=math.max(144,math.min(198,math.floor(w*.175)))
  local bodyX=gap+side+gap;local bodyW=math.max(100,w-bodyX-gap);local bodyH=math.max(100,h-top-bottom)
  return {side=side,top=top,bodyX=bodyX,bodyW=bodyW,bodyH=bodyH,calc=false,mainH=bodyH,gap=gap}
 end
 function P.backgroundDraw(p,w,h)
  local d=imgui.GetWindowDrawList()
  d:AddRectFilled(p,V(p.x+w,p.y+h),rgba(.039,.052,.073,1),12)
  d:AddRectFilled(p,V(p.x+w,p.y+43),rgba(.064,.088,.121,1),12)
  d:AddRectFilled(V(p.x+12,p.y+12),V(p.x+16,p.y+32),rgba(.33,.88,.73,1),2)
  d:AddLine(V(p.x+12,p.y+85),V(p.x+w-12,p.y+85),rgba(.19,.28,.39,1),1)
 end
 function P.moduleBar(p,w)
  local group=groupOf(tab,P.activeGroup);P.activeGroup=group
  imgui.SetCursorScreenPos(V(p.x+12,p.y+46))
  local gap=7;local ww=math.max(66,math.floor((w-24-gap*4)/5))
  for i,g in ipairs(groups)do
   if i>1 then imgui.SameLine(0,gap)end
   if i==group then imgui.PushStyleColor(imgui.Col.Button,C(.15,.36,.34,1));imgui.PushStyleColor(imgui.Col.Text,C(.69,1,.87,1))end
   local hit=imgui.Button(g.name..'##suiteModule'..i,V(ww,31))
   if i==group then imgui.PopStyleColor(2)end
   if imgui.IsItemHovered() then imgui.SetTooltip('%s',g.label)end
   if hit then P.activeGroup=i;tab=g.home end
  end
 end
 local function icon(d,k,x,y,col)
  local function p(a,b)return V(x+a,y+b)end
  local function l(a,b,c,e)d:AddLine(p(a,b),p(c,e),col,1.7)end
  local function r(a,b,c,e)d:AddRect(p(a,b),p(c,e),col,2,15,1.6)end
  if k=='bag'then r(-8,-6,8,9);r(-4,-10,4,-5);l(-8,0,8,0)
  elseif k=='set'then l(-10,7,0,-2);l(0,-2,10,7);l(-10,7,10,7);l(0,-2,0,-6);d:AddCircle(p(0,-7),3,col,10,1.4)
  elseif k=='house'then l(-10,-1,0,-10);l(0,-10,10,-1);r(-7,-1,7,9);r(-2,4,2,9)
  elseif k=='car'then r(-10,-2,10,6);l(-7,-2,-4,-7);l(-4,-7,4,-7);l(4,-7,7,-2);d:AddCircleFilled(p(-6,8),2.6,col,8);d:AddCircleFilled(p(6,8),2.6,col,8)
  elseif k=='price'then d:AddCircle(p(0,0),9,col,20,1.7);l(0,-6,0,6);l(-4,-3,4,-3);l(-4,3,4,3)
  elseif k=='stats'then l(-9,8,9,8);l(-9,8,-9,-9);l(-5,5,-5,1);l(0,5,0,-3);l(5,5,5,-8)
  elseif k=='person'then d:AddCircle(p(0,-5),4,col,16,1.7);r(-7,1,7,9)
  elseif k=='gear'then d:AddCircle(p(0,0),8,col,18,1.6);d:AddCircle(p(0,0),3,col,12,1.4);for i=0,7 do local a=i*math.pi/4;l(math.cos(a)*8,math.sin(a)*8,math.cos(a)*11,math.sin(a)*11)end
  elseif k=='calc'then r(-7,-10,7,10);r(-4,-7,4,-3);for i=0,1 do for j=0,2 do d:AddCircleFilled(p(-3+i*6,j*3),1,col,8)end end
  else for i=0,1 do for j=0,1 do r(-9+i*10,-9+j*10,-2+i*10,-2+j*10)end end end
 end
 function P.navButton(v,w,h)
  local p=imgui.GetCursorScreenPos();local d=imgui.GetWindowDrawList()
  local hit=imgui.InvisibleButton('##penthouseNav'..v[2],V(w,h))
  local selected=tab==v[2];local hover=imgui.IsItemHovered()
  local fg=selected and rgba(.66,1,.87,1)or rgba(.79,.86,.94,1)
  if selected or hover then d:AddRectFilled(p,V(p.x+w,p.y+h),selected and rgba(.12,.29,.29,1)or rgba(.16,.22,.30,1),7)end
  if selected then d:AddRectFilled(V(p.x+1,p.y+5),V(p.x+4,p.y+h-5),rgba(.37,.94,.77,1),2) end
  icon(d,v[3],p.x+17,p.y+h/2,fg)
   local ts=imgui.CalcTextSize(v[1]);d:PushClipRect(V(p.x+30,p.y),V(p.x+w-3,p.y+h),true)
   uiSkins.reliefAt(d,p.x+32,p.y+(h-ts.y)/2,v[1],fg,selected and 0 or 1)
   d:PopClipRect()
  -- Flat nav rows.
  if hit then tab=v[2]end
 end
 function P.sidebar(pos,L)
  local g=groups[groupOf(tab,P.activeGroup)]
  imgui.SetCursorScreenPos(V(pos.x+L.gap,pos.y+L.top))
  if imgui.BeginChild('##penthouseSide',V(L.side,L.bodyH),true,0)then
   imgui.TextColored(C(.67,.77,.89,1),g.label)
   imgui.Separator()
   local row=math.max(26,math.min(32,math.floor((L.bodyH-46)/#g.items)-4))
   local w=imgui.GetContentRegionAvail().x
   for _,v in ipairs(g.items)do P.navButton(v,w,row)end
  end;imgui.EndChild()
 end
 function P.calculate(qty,unit)
  local M=uiSkins.marketParser
  local q=M.dealNumber(tostring(qty or ''),1000000)
  local u=M.dealNumber(tostring(unit or ''),1e15)
  if not q or not u then return nil end
  return M.lotTotals(q,u,nil)
 end
 function P.calculator(full)
  if not P.calc then P.calc={item=imgui.new.char[112](),quantity=imgui.new.char[24](),unit=imgui.new.char[48](),currency='sa'};ffi.copy(P.calc.quantity,'1')end
  local a=P.calc
  local W=imgui.GetContentRegionAvail().x
  imgui.TextColored(C(.93,.97,1,1),'Калькулятор цен')
  if full then imgui.TextWrapped('Введи цену одной штуки и количество. Сумма рассчитывается вручную, без покупки.')end
  imgui.PushItemWidth(math.max(110,W-116))
  imgui.InputText('Предмет##pentItem',a.item,ffi.sizeof(a.item),0)
  imgui.PopItemWidth()
  local N=uiSkins.vice
  local snapshot=N.data
  if full and snapshot and snapshot.inventoryMatching and os.time()-(snapshot.invAt or 0)<=120 then
   if imgui.BeginCombo('Из инвентаря##pentPick',ffi.string(a.item)~=''and ffi.string(a.item)or'Выбрать предмет')then
    for i,v in ipairs(snapshot.inventory)do
     if imgui.Selectable(v.name..' × '..v.qty..'##pentItem'..i,false)then ffi.fill(a.item,ffi.sizeof(a.item),0);ffi.copy(a.item,v.name,math.min(#v.name,ffi.sizeof(a.item)-1));ffi.fill(a.quantity,ffi.sizeof(a.quantity),0);ffi.copy(a.quantity,tostring(v.qty))end
    end
    imgui.EndCombo()
   end
  end
  local q=uiSkins.marketParser.dealNumber(ffi.string(a.quantity),1000000)or 1
  local function setQ(n)ffi.fill(a.quantity,ffi.sizeof(a.quantity),0);ffi.copy(a.quantity,tostring(math.max(1,math.min(1000000,n))))end
  if imgui.SmallButton('-##pentMinus')then setQ(q-1)end;imgui.SameLine()
  imgui.PushItemWidth(math.max(65,math.min(100,W*.22)));imgui.InputText('##pentQty',a.quantity,ffi.sizeof(a.quantity),0);imgui.PopItemWidth()
  imgui.SameLine();if imgui.SmallButton('+##pentPlus')then setQ(q+1)end;imgui.SameLine();imgui.TextDisabled('Кол-во')
  imgui.PushItemWidth(math.max(110,W-116));imgui.InputText('Цена / шт.##pentUnit',a.unit,ffi.sizeof(a.unit),0);imgui.PopItemWidth()
  local total=P.calculate(ffi.string(a.quantity),ffi.string(a.unit))
  imgui.Separator()
  imgui.TextColored(C(.79,1,.92,1),'Итого: '..(total and priceLabel(total.total,a.currency)or '—'))
  imgui.SameLine();if imgui.SmallButton(a.currency=='sa'and '$##pentCur'or'VC$##pentCur')then a.currency=a.currency=='sa'and'vc'or'sa'end
  if full and imgui.Button('Проверка сделки и Умный рынок##pentFullCalc',V(-1,34))then tab=21 end
 end
 function P.modulePage(id)
  local N=uiSkins.vice;local a=N.data
  local function value(v)return v~=nil and tostring(v)or'Нет данных' end
  local function tile(key,title,rows,kind,iconId)
   local l={};for _,v in ipairs(rows)do l[#l+1]={label=v[1],value=value(v[2])}end
   N.drawCard(key,title,kind or'bag',iconId,l)
  end
  if id==46 then
   local J=uiSkins.craftJournal;local T=uiSkins.toolsHub
   local rows=J and J.liveRows()or{}
   local U=T and T.recipeTools
   if not U then imgui.TextWrapped('Журнал крафта недоступен.');return end
   local list,total,yes,no=U.recordedCrafts(rows)
   tile('craft-summary','Результаты крафта',{{'Попытки',total},{'Успешно',yes},{'Неудачно',no},{'Фактический успех',total>0 and string.format('%.1f%%',yes*100/total)or nil}},'chart')
   imgui.TextDisabled('Личный журнал BROOKS. Фактическая доля успеха, не шанс рецепта.')
   for i,v in ipairs(list)do tile('craft'..i,v.name,{{'Удачи',v.yes},{'Неудачи',v.no},{'Последняя попытка',v.ts and os.date('%d.%m %H:%M',v.ts)}},'bag',N.iconByName(v.name))end
   if #list==0 then imgui.TextWrapped('Попытки появятся после игровых уведомлений о крафте.')end
   if T.views and T.views[1]and imgui.CollapsingHeader('Материалы и планы##suiteCraft')then T.views[1]()end
   return
  end
  N.scanHeader()
  if not a then imgui.TextWrapped('После определения персонажа здесь появятся его данные.');return end
  local profile=a.profile or{};local d=a.dashboard and a.dashboard.profile or{}
  if id==45 then
   tile('mining-bal','Криптовалюта персонажа',{{'BTC',profile.btc},{'ASC',profile.asc},{'Сохранено',profile.coinsAt and os.date('%d.%m %H:%M',profile.coinsAt)}},'chart')
   local M=uiSkins.suiteModules;local st=M and M.current(a)
   if st then
    local q=M.balanceSummary(st.coins,os.time())
    tile('coin-deltas','Изменение баланса за последние 24 часа',{{'BTC',q.btc},{'ASC',q.asc},{'Начало наблюдения',q.first and os.date('%d.%m %H:%M',q.first.at)},{'Последний замер',q.last and os.date('%d.%m %H:%M',q.last.at)}},'chart')
    imgui.TextDisabled('Это изменение баланса, включая покупки, переводы и траты. Не доход майнинга.')
    if imgui.CollapsingHeader('История замеров валют##suiteCoinSamples')then
     for i=#st.coins,math.max(1,#st.coins-29),-1 do local v=st.coins[i];if type(v)=='table'and type(v.at)=='number' then tile('coin'..i,os.date('%d.%m %H:%M',v.at),{{'BTC',v.btc},{'ASC',v.asc}},'chart')end end
    end
   end
   imgui.TextWrapped('Оборудование, охлаждение и фактическая добыча пока не получены из подтверждённого снимка.')
   if imgui.Button('Имущество##suiteMiningProperty',V(-1,34))then tab=36 end
  elseif id==47 then
   imgui.TextWrapped('Имущество и подтверждённые сведения о бизнесах.')
   local count=0
   for i,v in ipairs(a.props or{})do
    local name=v.name or'';local m=name:lower()
    if m:find('бизнес',1,true)or name:find('Бизнес',1,true)then count=count+1;tile('biz'..i,name,{{'Сведения',v.details}},'house')end
   end
   if count==0 then imgui.TextWrapped('Подтверждённых записей о бизнесах в снимке нет. Это не означает, что бизнесов нет.')end
   if imgui.Button('Открыть имущество##suiteBiz',V(-1,34))then tab=36 end
  elseif id==48 then
   tile('nft-count','НФТ-контейнеры',{{'Подтверждённое количество видов',d.nft}},'bag',5787)
   if d.nft==0 then
    imgui.TextColored(C(.58,.81,1,1),'По сохранению нет НФТ-контейнеров.')
   else
    for i,v in ipairs(d.nftTypes or{})do
     local present='Не подтверждено';if v.has==true then present='Есть'elseif v.has==false then present='Нет' end
     imgui.TextWrapped('Слот '..i..': '..present)
    end
   end
   imgui.Separator()
   imgui.Text('НФТ • Изображения из игрового каталога')
   imgui.TextDisabled('Каталог не означает наличие предмета у персонажа.')
   N.gridSerial=0
   N.grid(3,{{5787,'НФТ контейнер (обычный)'},{5788,'НФТ контейнер (средний)'},{5789,'НФТ контейнер (премиум)'},{7375,'Гоблинский НФТ контейнер'},{9176,'Космический NFT Контейнер'},{9333,'Супер НФТ контейнер'}},function(v)
    tile('nft-catalog'..v[1],v[2],{{'ID',v[1]}},'bag',v[1])
   end)
   imgui.TextWrapped('Состав, доход и таймеры отдельных контейнеров пока не подтверждены.')
  elseif id==49 then
   local M=uiSkins.suiteModules;local st=M and M.current(a)
   if st and type(st.rent)=='table'and type(st.rent.rows)=='table' then
    imgui.TextWrapped('Снимок из игрового окна аренды. '..os.date('%d.%m %H:%M',st.rent.at))
    local used,max,published=0,0,0
    for _,v in ipairs(st.rent.rows)do used=used+v.current;max=max+v.max;if v.published then published=published+1 end end
    tile('rent-summary','Сводка по аренде',{{'Объекты',#st.rent.rows},{'Комнаты (текущее / максимум)',used..' / '..max},{'Опубликовано',published}},'house')
    for i,v in ipairs(st.rent.rows)do tile('rent-item'..i,v.title,{{'ID',v.id},{'Текущее число комнат',v.current},{'Лимит комнат',v.max},{'Публикация',v.published and 'Да'or'Нет'},{'Апартаменты',v.apartment and 'Да'or'Нет'}},'house')end
   else
    imgui.TextWrapped('Открой обычное игровое окно аренды. BROOKS автоматически сохранит полученный список. Наличие дома само по себе не означает сдачу в аренду.')
   end
   if st and type(st.limits)=='table'and type(st.limits.values)=='table'then
    local v=st.limits.values
    tile('rent-limits','Лимиты из игры',{{'Цена комнаты',tostring(v.roomCostMin)..' – '..tostring(v.roomCostMax)},{'Цена целиком',tostring(v.fullCostMin)..' – '..tostring(v.fullCostMax)},{'Срок комнаты (единицы игры)',tostring(v.roomValueMin)..' – '..tostring(v.roomValueMax)},{'Срок целиком (единицы игры)',tostring(v.fullValueMin)..' – '..tostring(v.fullValueMax)}},'chart')
   end
   if imgui.Button('Дома и имущество##suiteRent',V(-1,34))then tab=36 end
  end
 end
 function P.content()
  local N=uiSkins.vice
  if tab>=45 and tab<=49 then P.modulePage(tab)
  elseif tab==50 then N.page(tab)
  elseif (tab>=34 and tab<=39) or tab==44 then
   N.page(tab)
   elseif tab==43 then uiSkins.trader.buyDraw()
   elseif tab==42 then uiSkins.trader.presentDraw()
   elseif tab==41 then P.calculator(true)
  elseif tab==40 then
   local columns=math.max(1,math.min(3,math.floor(imgui.GetContentRegionAvail().x/185)))
   local cw=(imgui.GetContentRegionAvail().x-(columns-1)*12)/columns
   for i,v in ipairs(actions)do if (i-1)%columns~=0 then imgui.SameLine()end;if imgui.Button(v[1]..'##pentAction'..i,V(cw,37))then tab=v[2]end end
  else
   if tab==8 or tab==20 or tab==21 or tab==23 or tab==33 then N.scanHeader() end
   if uiSkins.autoSourceNotes[tab]then imgui.TextWrapped(uiSkins.autoSourceNotes[tab]);imgui.Spacing()end
   if tab==26 then uiSkins.trader.stock()elseif tab==27 then uiSkins.marketParser.smartDraw()elseif tab==28 then uiSkins.trader.logs()elseif tab==29 then uiSkins.trader.exchange()elseif tab==33 then uiSkins.trader.inventoryValue()elseif tab==30 then uiSkins.trader.inventory()elseif tab==31 then uiSkins.trader.sales()elseif tab==32 then uiSkins.trader.faq()elseif tab==8 then drawMarket()elseif tab==9 then drawSets()elseif tab==11 then drawServers()elseif tab==12 then drawArzTable()elseif tab==13 then if imgui.Button('Telegram: подключение##paydayTg')then tab=24 end;drawPayday()elseif tab==24 then drawTelegramSettings()elseif tab==25 then uiSkins.donateDeals.draw()elseif tab==18 then uiSkins.autoMarket.draw()elseif tab==20 then uiSkins.marketParser.draw()elseif tab==21 then uiSkins.marketParser.smartDraw()elseif tab==23 then uiSkins.selectedTools.accessoryDraw()else drawSettings()end
  end
 end
 imgui.OnFrame(function()
  if not opened[0]then boot.center=true;boot.textInputActive=false end
  return opened[0]
 end,function(player)
  player.HideCursor=false;player.LockPlayer=true
  if tab==0 then tab=39 end
  boot.guiStage='suite-'..tostring(tab)
  theme();themeDirty=false
  local sw,sh=getScreenResolution()
  local width,height=math.min(1280,sw-32),math.min(820,sh-32)
  local colors={{'WindowBg',.052,.064,.085,1},{'ChildBg',.082,.100,.125,1},{'Border',.26,.31,.39,.75},{'Text',.94,.95,.97,1},{'TextDisabled',.67,.72,.80,1},{'Button',.145,.19,.25,1},{'ButtonHovered',.24,.33,.44,1},{'ButtonActive',.31,.41,.54,1},{'FrameBg',.105,.14,.19,1},{'FrameBgHovered',.17,.23,.32,1},{'FrameBgActive',.24,.33,.45,1},{'Header',.16,.21,.29,1},{'HeaderHovered',.23,.31,.42,1},{'HeaderActive',.30,.39,.51,1},{'Separator',.26,.33,.42,.7},{'ScrollbarBg',.06,.08,.11,1},{'ScrollbarGrab',.36,.45,.56,.9}}
  for _,v in ipairs(colors)do imgui.PushStyleColor(imgui.Col[v[1]],C(v[2],v[3],v[4],v[5]))end
  if boot.center or boot.screenW~=sw or boot.screenH~=sh then
   imgui.SetNextWindowPos(V((sw-width)/2,(sh-height)/2),imgui.Cond.Always)
   imgui.SetNextWindowSize(V(width,height),imgui.Cond.Always);boot.center=false;boot.screenW=sw;boot.screenH=sh
  else imgui.SetNextWindowSize(V(width,height),imgui.Cond.FirstUseEver)end
  if imgui.Begin(cfg.name..'###CriptoShewaMain',opened,imgui.WindowFlags.NoCollapse+imgui.WindowFlags.NoTitleBar+(imgui.WindowFlags.NoScrollbar or 0)+(imgui.WindowFlags.NoScrollWithMouse or 0))then
   local N=uiSkins.vice
   local p=imgui.GetWindowPos();local size=imgui.GetWindowSize()
   P.backgroundDraw(p,size.x,size.y)
   imgui.SetCursorScreenPos(V(p.x+24,p.y+8))
   if headingFont then imgui.PushFont(headingFont)end
   imgui.TextColored(C(.95,.97,1,1),'BROOKS  /  SUITE')
   if headingFont then imgui.PopFont()end
   local a=N.data
   if a then imgui.SameLine();imgui.TextColored(C(.66,.81,.94,1),'   '..tostring(a.nick or '')..'  •  '..tostring(a.serverName or ''))end
   imgui.SetCursorScreenPos(V(p.x+size.x-52,p.y+5));if imgui.Button('X##pentClose',V(37,34))then opened[0]=false end
   P.moduleBar(p,size.x)
   local L=P.layout(size.x,size.y,tab)
   P.sidebar(p,L)
   L=P.layout(size.x,size.y,tab)
   imgui.SetCursorScreenPos(V(p.x+L.bodyX,p.y+L.top))
   if imgui.BeginChild('##penthouseContent'..tostring(tab),V(L.bodyW,L.mainH),true,imgui.WindowFlags.AlwaysVerticalScrollbar or 0)then
     if headingFont then imgui.PushFont(headingFont)end;imgui.TextWrapped(titles[tab]or'Настройки');if headingFont then imgui.PopFont()end
    imgui.Separator()

    P.content()

   end;imgui.EndChild()
   if L.calc then
    local cw=math.min(L.bodyW,450)
    imgui.SetCursorScreenPos(V(p.x+L.bodyX+L.bodyW-cw,p.y+L.top+L.mainH+12))
    if imgui.BeginChild('##penthouseCalc',V(cw,L.calcH),true,0)then P.calculator(false)end;imgui.EndChild()
   end
   imgui.SetCursorScreenPos(V(p.x+14,p.y+size.y-24))
   imgui.TextColored(C(.76,.87,1,1),feedback~=''and feedback or(keyName()..'   /   BROOKS SUITE   /   '..releaseVersion))
   boot.textInputActive=imgui.GetIO().WantTextInput==true or imgui.IsAnyItemActive()==true
   if not boot.menuDrawn then boot.menuDrawn=true;boot:record('menu-drawn','Suite window completed first draw')end
  end
  imgui.End();imgui.PopStyleColor(#colors)
 end)
end
-- END BROOKS PENTHOUSE

-- Replace only the in-game item toast; other notifications retain their layout.
do
 local function clean(value)
  if type(value)~='string'then return ''end
  value=value:gsub(':[uU]%x%x%x%x%x?%x?:',''):gsub('{%x%x%x%x%x%x}',''):gsub('[%c]',' '):gsub('%s+',' ')
  value=uiSkins.resolveItems(value)
  return value:match('^%s*(.-)%s*$')
 end
 function uiSkins.itemToastLabels(e)
  local name=clean(e.vehicle or e.item)
  if name==''then name='Предмет получен' end
  if e.quantity and e.quantity>1 and name~='Предмет получен'then name=name..' ×'..tostring(e.quantity) end
  local where=e.destination
  if not where or where=='unspecified'then
   local raw=priceFold(e.raw or '')
   local inv=raw:find('в инвентарь добавлен предмет',1,true)or raw:find('добавлен в инвентарь',1,true)
   local storage=raw:find('отправлен в хранилище',1,true)or raw:find('отправлен в пункт выдачи',1,true)or raw:find('помещён в хранилище',1,true)
   if inv and not storage then where='inventory'
   elseif storage and not inv then where='storage' end
  end
  if where=='inventory'then return name,'В инвентаре','green' end
  if where=='storage'then return name,'Забрать в /storage','blue' end
  return name,'Куда зачислен, не указано','muted'
 end
 function uiSkins.drawItemToast(t,sw,sh)
  local title,status,kind=uiSkins.itemToastLabels(t.event or{})
  local V,C=imgui.ImVec2,imgui.ImVec4
  local width=math.min(sw-32,340)
  if width<160 then return end
  local tight=width<260
  local left=tight and 61 or 83
  local room=width-left-14
  local bold=headingFont or uiSkins.winterNavFont
  local small=uiSkins.winterSmallFont
  if bold then imgui.PushFont(bold)end
  local th=imgui.CalcTextSize(title,nil,false,room).y
  if bold then imgui.PopFont()end
  if small then imgui.PushFont(small)end
  local swrap=room-17
  local shText=imgui.CalcTextSize(status,nil,false,swrap).y
  if small then imgui.PopFont()end
  local height=math.max(88,th+shText+42)
  imgui.SetNextWindowPos(V(sw-width-20,math.max(18,math.floor(sh*.24))),imgui.Cond.Always)
  imgui.SetNextWindowSize(V(width,height),imgui.Cond.Always)
  local F=imgui.WindowFlags
  local flags=F.NoTitleBar+F.NoResize+F.NoMove+F.NoInputs+F.NoFocusOnAppearing+F.NoCollapse+(F.NoBackground or 0)+(F.NoScrollbar or 0)+(F.NoSavedSettings or 0)
  if imgui.Begin('BROOKS Helper###TeslaItemToast',nil,flags)then
   local p=imgui.GetWindowPos()
   local d=imgui.GetWindowDrawList()
   local function pt(x,y)return V(p.x+x,p.y+y)end
   local function c(r,g,b,a)return imgui.GetColorU32Vec4(C(r,g,b,a))end
   local cyan=c(.25,.83,.95,1)
   local function line(x,y,a,b,col,w)d:AddLine(pt(x,y),pt(a,b),col,w or 1)end
   d:PushClipRect(pt(0,0),pt(width,height),false)
   d:AddRectFilled(pt(1,1),pt(width-1,height-1),c(.042,.075,.105,.985),12)
   d:AddRect(pt(1,1),pt(width-1,height-1),c(.22,.69,.79,.85),12)
   d:PopClipRect()
   local box=math.floor((height-8-48)*.5)
   local inset=tight and 8 or 15
   d:AddRectFilled(pt(inset,box),pt(inset+48,box+48),c(.07,.15,.20,1),8)
   d:AddRect(pt(inset,box),pt(inset+48,box+48),c(.21,.61,.72,.90),8)
   local function cube(x,y)
    line(x,y,x+7,y-4,cyan,1.4);line(x+7,y-4,x+14,y,cyan,1.4)
    line(x,y,x+7,y+4,cyan,1.4);line(x+7,y+4,x+14,y,cyan,1.4)
    line(x,y,x,y+8,cyan,1.4);line(x+14,y,x+14,y+8,cyan,1.4);line(x+7,y+4,x+7,y+12,cyan,1.4)
    line(x,y+8,x+7,y+12,cyan,1.4);line(x+7,y+12,x+14,y+8,cyan,1.4)
   end
   cube(inset+17,box+13);cube(inset+9,box+24);cube(inset+25,box+24)
   if not tight then line(73,15,73,height-20,c(.43,.62,.69,.42))end
   local top=math.max(12,math.floor((height-11-th-shText-4)*.5))
   local function textAt(x,y,value,col,max,font)
    if font then imgui.PushFont(font)end
    imgui.SetCursorScreenPos(pt(x,y))
    imgui.PushStyleColor(imgui.Col.Text,col)
    imgui.PushTextWrapPos(imgui.GetCursorPosX()+max)
    imgui.TextWrapped(value)
    imgui.PopTextWrapPos();imgui.PopStyleColor()
    if font then imgui.PopFont()end
   end
   textAt(left,top,title,C(.96,.98,1,1),room,bold)
   local y=top+th+4
   local tint=kind=='green'and C(.23,.96,.66,1)or kind=='blue'and C(.39,.83,1,1)or C(.73,.82,.87,1)
   local ink=imgui.GetColorU32Vec4(tint)
   if kind=='green'then line(left,y+9,left+4,y+13,ink,2);line(left+4,y+13,left+12,y+5,ink,2)
   else d:AddRectFilled(pt(left+3,y+7),pt(left+9,y+13),ink,1)end
   textAt(left+17,y,status,tint,swrap,small)
   local now=imgui.GetTime and imgui.GetTime()or os.time()
   t.uiStart=t.uiStart or now
   local leftTime=math.min(1,math.max(0,1-(now-t.uiStart)/6))
   d:AddRectFilled(pt(14,height-9),pt(width-14,height-6),c(.14,.27,.30,1),2)
   if leftTime>0 then d:AddRectFilled(pt(14,height-9),pt(14+(width-28)*leftTime,height-6),ink,2)end
  end
  imgui.End()
 end
end

local function paydayToast()
 if not cfg.paydayNotifications or not payday.current then payday.toasts={};return end
 local now=os.time()
 while payday.toasts[1]do
  local t=payday.toasts[1]
  if t.owner~=payday.current.owner or now-t.ts>20 or(t.shown and now-t.shown>=6)then table.remove(payday.toasts,1)
  else t.shown=t.shown or now;return t end
 end
end
imgui.OnFrame(function()return not opened[0]and paydayToast()~=nil end,function(player)
 local t=paydayToast();if not t then return end
 player.HideCursor=true;player.LockPlayer=false;theme()
 local sw,sh=getScreenResolution()
 if t.kind=='item'then uiSkins.drawItemToast(t,sw,sh);return end
 local width=math.max(220,math.min(390,sw-32))
 imgui.SetNextWindowPos(imgui.ImVec2(math.max(16,sw-width-20),math.max(20,math.floor(sh*0.24))),imgui.Cond.Always)
 imgui.SetNextWindowSize(imgui.ImVec2(width,0),imgui.Cond.Always)
 local flags=imgui.WindowFlags.NoTitleBar+imgui.WindowFlags.NoResize+imgui.WindowFlags.NoMove+imgui.WindowFlags.NoInputs+imgui.WindowFlags.NoFocusOnAppearing+imgui.WindowFlags.NoCollapse
 if imgui.Begin('BROOKS Helper###PaydayToast',nil,flags)then
  local label=t.kind=='sale'and ((t.event and t.event.venue=='market')and 'Продажа · Центральный рынок'or 'Продажа')or(t.kind=='purchase'and ((t.event and t.event.venue=='market')and 'Покупка · Центральный рынок'or 'Покупка')or 'Начисление')
   imgui.TextColored(accent,label);imgui.Separator();imgui.TextWrapped((uiSkins.resolveItems(t.text):gsub(':[uU]%x+:',''):gsub(':CASHV:', 'VC$'):gsub(':CASH:', '$')))
 end
 imgui.End()
end)
imgui.OnFrame(uiSkins.miniPanel.visible,uiSkins.miniPanel.draw)
local function runMain()
    if not doesDirectoryExist(root)then createDirectory(root)end
    boot:run('update-prequeue',pollUpdates)
    boot:waitForSamp()
    local function requestMenu()
        if boot.mainError then boot:chat('Основной цикл остановлен. Пришли SHEVA_Helper-startup.log и перезапусти игру после исправления.');return end
        if boot.initFailed then boot:chat('Ошибка инициализации mimgui. Пришли SHEVA_Helper-startup.log.');return end
        boot.guiError=nil;opened[0]=true;tab=0
        boot:record('menu-requested','/sheva requested root menu')
        boot:chat('Открываю меню BROOKS Helper.')
    end
    local menuCommand
    if boot:command('sh',requestMenu)then menuCommand='sh'end
    if boot:command('brooks',requestMenu)then menuCommand='brooks' end
    if boot:command('sheva',requestMenu)then menuCommand=menuCommand or'sheva'
    elseif boot:command('shevahelper',requestMenu)then menuCommand='shevahelper'end
    local diagCommand=boot:command('shevadiag',function()
        boot:record('diagnostic','GUI initialized='..tostring(initialized)..'; GUI error='..tostring(boot.guiError)..'; main error='..tostring(boot.mainError))
        exportDiagnostics()
        boot:chat(feedback)
    end)
    registerArzAlias()
    boot:command('ab',uiSkins.autoMarket.command)
    boot:command('mparser',uiSkins.marketParser.open);boot:command('invprice',function()tab=33;opened[0]=true end)
    boot:command('brooksmap',function()tab=42;opened[0]=true end)
    boot:command('open',function()tab=0;opened[0]=true end)
    boot:chat('Скрипт загружен. Меню: '..(menuCommand and'/'..menuCommand..' или 'or'')..keyName()..'. Диагностика: '..(diagCommand and'/shevadiag'or'SHEVA_Helper-startup.log')..'.')
    boot:record('startup-settings','Loading saved data')
    if not doesDirectoryExist(root)then createDirectory(root)end
    load();save();loadServerCache();loadLocalPrices();loadPlans();log('BROOKS Helper '..releaseVersion..' startup');updateAccent();themeDirty=true
    boot:run('payday-load',function()payday:poll()end)
    boot:run('payday-hooks',installPaydayHooks)
    boot:run('update-check',checkUpdates)
    for _,m in ipairs(modules)do if m.id~='dialog-plus'and m.id~='auto-spawn'and cfg.enabled[m.id]~=false then boot:run('module-start-'..m.id,startModule,m)end end
    local started=0;for _,m in ipairs(modules)do if findModule(m)then started=started+1 end end
    say('Запущено потоков модулей: '..started..'/'..#modules..'. Меню: '..keyName()..'.')
    boot:record('main-ready','Main loop ready; modules '..started..'/'..#modules)
    local welcomePath=root..'/show_after_install.flag'
    local welcomeFile=io.open(welcomePath,'rb')
    local welcomeRequested=welcomeFile~=nil
    if welcomeFile then welcomeFile:close()end
    local welcomeStarted=os.time()
    local last=false
    while true do
        wait(0)
        priceArchive:poll();boot:run("market-auto",uiSkins.avgMarket.tick);gathering.poll();boot:run('my-stuff-trunk',uiSkins.myStuff.trunkTick);boot:run('tools-hub',uiSkins.toolsHub.tick);boot:run('auto-market',uiSkins.autoMarket.tick);boot:run('market-parser',uiSkins.marketParser.tick);boot:run('central-pickup',uiSkins.pickupPrices.tick)
        boot:run('inventory-progress',uiSkins.trader.inventoryTick,os.time())
        boot:run('profile-auto-scan',uiSkins.vice.tick)
        pollServers()
        if uiSkins.donateDeals then boot:run('donate-deals',uiSkins.donateDeals.tick)end
        pollUpdates()
        if not payday.lastPoll or os.time()~=payday.lastPoll then payday.lastPoll=os.time();boot:run('payday-poll',function()payday:poll()end)end
        boot:run('daily-stats',uiSkins.dailyStats.tick)
        boot:run('daily-report',uiSkins.dailyReport.tick)
        boot:run('telegram-poll',function()telegram:poll();remoteReceiver:poll();remoteIntents:poll()end)
        boot:run('connection-observe',function()telegram:connectionTick(remoteReady())end)
        if host then
            if opened[0] and modules.byTab[tab] then host:prepare(modules.byTab[tab].id)
            elseif host.selected then host:hide()end
        end
        local pending=deferred;deferred={}
        for _,fn in ipairs(pending)do local ok,err=pcall(fn);if not ok then feedback='Ошибка действия: '..tostring(err);log(feedback)end end
        local busy=sampIsChatInputActive()or sampIsDialogActive()or isPauseMenuActive()
        local typing=opened[0]and (boot.textInputActive or (tab==24 and telegram.setup))
        if welcomeRequested and not busy and os.time()-welcomeStarted>=5 then
            local ready,playing=false,false
            if type(isPlayerPlaying)=='function'and PLAYER_HANDLE~=nil then ready,playing=pcall(isPlayerPlaying,PLAYER_HANDLE)end
            if ready and playing then
                opened[0]=true;welcomeRequested=false;os.remove(welcomePath)
            end
        end
        if opened[0]and not binding and not busy and not typing and isKeyJustPressed(27)then opened[0]=false end
        if binding and not busy then
            if isKeyJustPressed(27)then binding=false else
                for key=32,254 do
                    if not(key>=112 and key<=123)and key~=160 and key~=161 and key~=162 and key~=163 and key~=164 and key~=165 and isKeyJustPressed(key)then
                        local ctrl,shift,alt=isKeyDown(17),isKeyDown(16),isKeyDown(18)
                        if ctrl or shift or alt then cfg.key=key;cfg.ctrl=ctrl;cfg.shift=shift;cfg.alt=alt;save();feedback='Сочетание сохранено: '..keyName();binding=false;last=true;break end
                    end
                end
            end
        else
            local held=isKeyDown(cfg.key)and(not cfg.ctrl or isKeyDown(17))and(not cfg.shift or isKeyDown(16))and(not cfg.alt or isKeyDown(18))
            if held and not last and not busy and not typing then opened[0]=not opened[0]end
            last=held
        end
    end
end

function main()
    local ok,err=boot:run('main',runMain)
    if not ok then
        boot.mainError=err;opened[0]=false
        boot:chat('Ошибка запуска BROOKS Helper. Команда /shevadiag и журнал помогут определить причину.')
        while true do wait(1000)end
    end
end
boot:record('source-ready','Source initialized; waiting for main')
