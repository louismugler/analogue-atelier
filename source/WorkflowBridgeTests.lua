-- Stateful SDK harness: restart Bridge.lua while retaining only durable files
-- and the catalogue. Runs with the same Lua 5.1 grammar used by Lightroom.
local plugin=assert(arg[1]);package.path=plugin..'/?.lua;'..package.path
local JSON=require 'JSON'
local appPath=plugin..(plugin:match('/Analogue Atelier%.lrplugin$') and '/Analogue Atelier.app' or '/Dunkelkammer.app')
local source='/photos/Portrait John\'s "café" $(ignored).tif'
local source2='/photos/Second.tif'
local processed='/photos/Previous-Dunkelkammer.tif'
local allowProcessed=false
local finished='/photos/Previous-Dunkelkammer-Finish.tif'
local state,files,messages,added,jobs,exported,deleted,commands,inCatalog,seq,checkpointFailed
local writeDepth=0
local current,selection,chosen,activeSource,filter,collections,props,collectionPhotos,libraryModule,folderChoice
local root='/support/Workflows'
local function photo(path,uuid)
 return {getRawMetadata=function(_,k)
  if k=='path' then return path elseif k=='uuid' then return uuid elseif k=='fileFormat' then return 'TIFF' elseif k=='rating' then return 4 end
 end}
end
local first,second,previous=photo(source,'uuid-source'),photo(source2,'uuid-second'),photo(processed,'uuid-output')
local virtual=photo(source,'uuid-virtual')
local finishPhoto=photo(finished,'uuid-finish')
local catalog={
 getPath=function()return state=='wrong-catalog' and '/other/catalog.lrcat' or '/test/catalog.lrcat'end,
 getTargetPhotos=function()return chosen or selection end,
 findPhotoByUuid=function(_,id)
  if state=='missing-uuid' then return nil end
  return ({['uuid-source']=first,['uuid-second']=second,['uuid-virtual']=virtual,['uuid-output']=previous,['uuid-finish']=finishPhoto})[id]
 end,
 findPhotoByPath=function(_,path)
  if inCatalog[path] then return inCatalog[path] end
  if state=='missing-original' then return nil end
  return path==source and first or path==source2 and second or nil
 end,
 withWriteAccessDo=function(_,_,fn)if state=='catalog-busy' then return 'aborted' end;writeDepth=writeDepth+1;fn();writeDepth=writeDepth-1;return 'executed'end,
 addPhoto=function(_,path,p,position)
  assert(files[path]=='tiff');assert(not inCatalog[path],'Do not import a duplicate')
  if p then assert(p==first or p==second or p==virtual or p==previous);assert(position=='above') else assert(path:find('/test/Dunkelkammer/',1,true) or path:find('/fallback/',1,true),'save beside catalogue, not source') end
  added[#added+1]=path;local entry=photo(path,'added-'..#added);entry.setRawMetadata=function(_,k,v)assert(k=='rating' and v==4)end;inCatalog[path]=entry;return entry
 end,
 getChildCollections=function()return collections end,
 getPropertyForPlugin=function(_,_,key)return props[key]end,
 setPropertyForPlugin=function(_,_,key,value)props[key]=value end,
 getCollectionByLocalIdentifier=function(_,id)return collections[id]end,
 createCollection=function(_,name,parent,reuse)
  assert(not parent)
  for _,c in ipairs(collections)do if c.name==name then return reuse and c or nil end end
  local c={name=name,localIdentifier=#collections+1,type=function()return'LrCollection'end,isSmartCollection=function()assert(writeDepth==0,'no new-collection metadata inside write gate');return false end,
   getName=function(self)return self.name end,
   addPhotos=function(_,photos)for _,p in ipairs(photos)do collectionPhotos[p]=true end end}
  collections[#collections+1]=c;return c
 end,
 getCurrentViewFilter=function()return filter end,
 setViewFilter=function(_,value)filter=value end,
 setActiveSources=function(_,sources)activeSource=sources[1]end,
 setSelectedPhotos=function(_,main,photos)
  assert(activeSource and not filter.filtersActive,'switch source and disable filters before selecting')
  for _,p in ipairs(photos)do assert(collectionPhotos[p],'select only collection members')end
  if state=='selection-fail'then return end
  chosen=photos
 end,
 getAllPhotos=function()local a={first,second,previous,finishPhoto};for _,p in pairs(inCatalog)do a[#a+1]=p end;return a end,
 batchGetRawMetadata=function(_,photos) local m={};for _,p in ipairs(photos)do m[p]={path=p:getRawMetadata('path'),fileFormat=p:getRawMetadata('fileFormat')}end;return m end,
}
local function removeTree(p)
 local keys={};for path in pairs(files)do if path==p or path:sub(1,#p+1)==p..'/' then keys[#keys+1]=path end end
 for _,path in ipairs(keys)do files[path]=nil end
end
local function native(j,mode)
 if mode=='--workflow-home' then files[j.output]=root
 elseif mode=='--commit-state' then
  if state=='checkpoint-failure' and #added>=1 and not checkpointFailed then checkpointFailed=true;error('Disk full while saving progress')end
  local data=JSON.decode(files[j.input]);assert(data.catalog and #data.items>0);files[j.output]=files[j.input]
 elseif mode=='--copy-settings' then files[j.output]=assert(files[j.input])
 elseif mode=='--inspect-recipe' then
  if state=='bad-recipe' then error('Invalid recipe')end
  files[j.output]='settings';files[j.response..'.original']=source
  files[j.response..'.source-mode']='original'
  files[j.response..'.uuid']=(state=='legacy' or state=='missing-original') and '' or state=='virtual' and 'uuid-virtual' or 'uuid-source'
   if j.input==finished..'.dunkelkammer.json' or state=='bad-parent' then
   files[j.response..'.original']=processed;files[j.response..'.uuid']='uuid-output'
   files[j.response..'.source-mode']=state=='bad-parent' and 'original' or 'finish'
  end
 elseif mode=='--check-output' then
  local side=files[j.output..'.dunkelkammer.json']
  if files[j.output] or side then
   assert(side and JSON.decode(side).artifactID==j.artifactID,'Foreign output collision')
   if files[j.output] then files[j.response..'.state']='ready'
   else files[j.output..'.dunkelkammer.json']=nil;files[j.response..'.state']='missing'end
  else files[j.response..'.state']='missing'end
 else
  if mode=='--job' then
   if state=='editor-cancel' then files[j.recoveryPath]='draft';files[j.response]='cancel';return end
   if state=='no-response' then return end
   if j.batchSettings then
    local photos=JSON.decode(assert(files[j.batchPhotosPath],'filmstrip manifest missing'))
    assert(#photos==tonumber(j.batchCount) and photos[1].input==j.input,'ordered batch manifest')
    assert(photos[1].original==j.original and photos[1].originalUUID==j.originalUUID,'reference identity')
    if state=='batch' then
     assert(#photos==2 and photos[2].original==source2 and photos[2].originalUUID=='uuid-second')
     assert(#exported==2,'prepare each source once, before editing')
    end
    files[j.batchSettings]='shared-settings';files[j.response]='ok';return
   end
   files[j.finalSettingsPath]='single-settings'
  end
  if state=='batch-failure' and j.original==source then error('Simulated renderer failure')end
  assert(j.input:find('/photo-',1,true),'fresh full-resolution Lightroom export')
  if j.settingsPath then assert(files[j.settingsPath],'settings exist')end
  assert(not files[j.output],'never overwrite')
  files[j.output]='tiff';files[j.output..'.dunkelkammer.json']=JSON.encode{artifactID=j.artifactID}
  if state=='commit-before-response' then error('Renderer interrupted after TIFF commit')end
 end
 files[j.response]='ok'
end
local mocks={
 LrApplicationView={switchToModule=function(m)assert(m=='library');libraryModule=m end},
 LrApplication={activeCatalog=function()return catalog end},
 LrDialogs={message=function(title,msg)messages[#messages+1]=title..': '..msg end,showBezel=function()end,runOpenPanel=function()return folderChoice end,
  presentModalDialog=function()return state=='discard' and 'other' or 'ok'end,confirm=function()return'ok'end},
 LrBinding={makePropertyTable=function()return{}end},
 LrView={bind=function(name)return name end,osFactory=function()return{column=function(_,a)return a end,static_text=function(_,a)return a end,popup_menu=function(_,a)return a end,control_spacing=function()return 8 end}end},
 LrFileUtils={exists=function(p)if p==appPath or p==appPath..'/Contents/MacOS/Dunkelkammer' then return true end;return files[p]~=nil end,
  isWritable=function(p)return state~='readonly-folder' or p=='/fallback'end,createAllDirectories=function(p)if state=='readonly-folder' and p=='/test/Dunkelkammer'then return false end;files[p]='directory';return true end,
  readFile=function(p)return assert(files[p],p)end,
  delete=function(p)assert(p:sub(1,5)=='/tmp/' or p:sub(1,#root)==root,'delete only owned work');deleted[#deleted+1]=p;removeTree(p);return true end,
  directoryEntries=function(p)
   local dirs={};for path,value in pairs(files)do if value=='directory' and path:match('^(.*)/[^/]+$')==p then dirs[#dirs+1]=path end end
   table.sort(dirs);local i=0;return function()i=i+1;return dirs[i]end
  end},
 LrPathUtils={child=function(a,b)return a..'/'..b end,parent=function(p)return p:match('^(.*)/[^/]*$')end,
  leafName=function(p)return p:match('[^/]*$')end,removeExtension=function(p)return p:gsub('%.[^.]+$','')end,getStandardFilePath=function()return'/tmp'end},
 LrUUID={generateUUID=function()seq=seq+1;return string.format('00000000-0000-4000-8000-%012d',seq)end},
 LrFunctionContext={callWithContext=function(_,fn)fn({})end},
 LrProgressScope=function(a)
  local batch=a.title:find('batch processing',1,true)
  return {setCancelable=function()end,setPortionComplete=function()end,setCaption=function()end,
   isCanceled=function()return state=='cancel-export' or (state=='batch-cancel' and batch and #added>=1)end,done=function()end}
 end,
 LrTasks={sleep=function()end,startAsyncTask=function(fn)fn()end,pcall=pcall,execute=function(cmd)
  commands[#commands+1]=cmd;local j=current;jobs[#jobs+1]=j
  local mode
  for _,candidate in ipairs{'--workflow-home','--commit-state','--copy-settings','--inspect-recipe','--check-output','--render-job','--job'}do
   if cmd:find(' '..candidate..' ',1,true)then mode=candidate;break end
  end
  assert(mode,cmd);local ok,err=pcall(native,j,mode)
  if not ok then files[j.response]='error\n'..tostring(err);return 1 end
  return state=='no-response' and mode=='--job' and 1 or 0
 end},
 LrExportSession=function(args)
  local s=args.exportSettings
  assert(s.LR_export_bitDepth==16 and s.LR_export_colorSpace=='ProPhotoRGB' and s.LR_format=='TIFF' and not s.LR_size_doConstrain and not s.LR_useWatermark)
  local p=args.photosToExport[1];assert(p~=previous or allowProcessed,'do not export processed TIFF outside a finishing pass');exported[#exported+1]=p
  return {renditions=function()
   local once=false;return function()
    if once then return nil end;once=true
    return 1,{waitForRender=function()if state=='export-fail'then return false,'failed'end;return true,s.LR_export_destinationPathPrefix..'/source.tif'end}
   end
  end}
 end,
}
function import(n)return assert(mocks[n],n)end
MAC_ENV=true;_PLUGIN={path=plugin}
local realOpen=io.open
io.open=function(path,mode)
 assert(path:sub(1,5)=='/tmp/' and mode=='wb')
 return {write=function(_,text)files[path]=text;if path:find('/job-',1,true) or path:find('/inspect-',1,true) then current=JSON.decode(text)end;return true end,close=function()return true end}
end
local function reset(mode)
 chosen=nil;activeSource=nil;filter={filtersActive=true,searchString='RAW',rating=5};collections={};props={};collectionPhotos={};libraryModule=nil;folderChoice=nil
 allowProcessed=false;state=mode;files={[source]='original',[source2]='original',[processed]='old-result',[processed..'.dunkelkammer.json']='recipe',[finished]='finished-result',[finished..'.dunkelkammer.json']='finish-recipe',[root]='directory'}
 messages={};added={};jobs={};exported={};deleted={};commands={};inCatalog={};seq=0;checkpointFailed=false;selection={first}
end
local function run(mode) chosen=nil;local bridge=dofile(plugin..'/Bridge.lua');bridge[mode]()end
local function pending()
 local found={};for path in pairs(files)do if path:sub(-14)=='/manifest.json' then found[#found+1]=JSON.decode(files[path])end end;return found
end
local modes={'edit','reedit','legacy','virtual','missing-uuid','missing-original','bad-recipe','missing-sidecar','offline','empty','multiple','editor-cancel','cancel-export','export-fail','no-response','catalog-busy','collision','batch','batch-failure','batch-cancel','batch-duplicate','batch-offline','batch-virtual'}
for _,mode in ipairs(modes)do
 reset(mode)
 if mode=='reedit' or mode=='legacy' or mode=='virtual' or mode:find('missing') or mode=='bad-recipe' then selection={previous}end
 if mode=='missing-sidecar'then files[processed..'.dunkelkammer.json']=nil end
 if mode=='offline'then files[source]=nil end
 if mode=='empty'then selection={}end
 if mode=='multiple'then selection={first,second}end
 if mode:find('batch')then selection={first,second}end
 if mode=='batch-duplicate'then selection={first,previous,second}end
 if mode=='batch-virtual'then selection={first,virtual}end
 if mode=='batch-offline'then files[source2]=nil end
 local expected='/test/Dunkelkammer/Portrait John\'s "café" $(ignored)-Dunkelkammer.tif'
 if mode=='collision'then files[expected]='existing'end
 run(mode:find('batch') and 'batch' or (mode=='reedit' or mode=='missing-sidecar') and 'reedit' or 'edit')
 local normal=mode=='edit' or mode=='reedit' or mode=='legacy' or mode=='virtual' or mode=='collision'
 if normal then assert(#added==1 and #messages==0,mode..': '..table.concat(messages,';'))
 elseif mode=='batch' or mode=='batch-duplicate' or mode=='batch-virtual'then assert(#added==2,table.concat(messages,';'))
 elseif mode=='batch-failure' or mode=='batch-cancel' or mode=='batch-offline'then assert(#added==1,table.concat(messages,';'))
 else assert(#added==0,mode..' unexpectedly imported')end
 if mode=='batch-cancel'then assert(#exported==2 and #pending()==1 and pending()[1].items[1].status=='complete')end
 if mode=='batch-offline'then assert(pending()[1].items[2].status=='failed')end
 if mode=='batch'then assert(#exported==2,'reuse prepared TIFFs during rendering')end
 if mode=='batch-virtual'then assert(added[1]~=added[2],'reserve separate output for virtual copies')end
 if normal then assert(#pending()==0,'completed state cleaned up');assert(chosen and #chosen==1 and activeSource and libraryModule=='library','result must be selected for export')end
 assert(files[processed]=='old-result');assert(mode=='offline' or files[source]=='original')
 print('PASS: '..mode)
end
for _,failure in ipairs{'batch-cancel','batch-failure','batch-offline','catalog-busy','commit-before-response','checkpoint-failure'}do
 reset(failure);selection={first,second}
 if failure=='batch-offline'then files[source2]=nil end
 run('batch');assert(#pending()==1,failure..' lost its queue')
 local beforeExports,beforeAdded=#exported,#added
 local saved={};for path,data in pairs(files)do if data=='tiff'then saved[path]=data end end
 chosen=nil;state='resume';files[source2]='original';run('resume')
 assert(#added==2,failure..': '..table.concat(messages,';'));assert(chosen and #chosen==2,'resume must select entire completed batch')
 assert(#pending()==0,'complete queue not cleaned')
 if failure=='catalog-busy' or failure=='commit-before-response'then assert(#exported==beforeExports,'must reuse committed TIFFs')end
 if failure=='checkpoint-failure' or failure=='batch-cancel'then assert(#exported==beforeExports+1,'must skip completed first photo')end
 for path,data in pairs(saved)do assert(files[path]==data,'committed TIFF changed')end
 print('PASS: resume after '..failure..' skips/reconciles committed outputs')
end
reset('editor-cancel');run('edit');assert(#pending()==1)
state='resume';run('resume');assert(#added==1 and #pending()==0);print('PASS: single session survives editor cancellation and plugin reload')
reset('batch-cancel');selection={first,second};run('batch');state='wrong-catalog';run('resume');assert(#pending()==1 and #added==1);print('PASS: another catalogue cannot resume the queue')
state='discard';run('resume');assert(#pending()==0 and #added==1 and files[added[1]]=='tiff');print('PASS: discard keeps completed TIFFs')
reset('editor-cancel');run('edit');local firstReserved=pending()[1].items[1].output
run('edit');local records=pending();assert(#records==2 and records[1].items[1].output~=records[2].items[1].output,'paused jobs must reserve distinct output paths')
print('PASS: a new edit cannot take a paused job output name')
local text='John\'s "café"\n\\ $(unchanged) 😎'
assert(JSON.decode(JSON.encode{text=text,items={1,true,false}}).text==text)
assert(JSON.decode('"\\uD83D\\uDE0E"')=='😎')
for _,bad in ipairs{'{broken','{"x":1,"x":2}','"\\uDE0E"','[1,]','{"code":os.execute("no")}'}do assert(not pcall(JSON.decode,bad))end
print('PASS: JSON quoting, Unicode and malformed input rejection')
-- A finish deliberately uses each selected catalogue instance, including prior
-- results and virtual copies. No old look or parent resolution may leak in.
for _,single in ipairs{true,false}do
 reset('finish');allowProcessed=true;selection=single and {previous} or {previous,first,second,virtual}
 run('finish')
 assert(#added==#selection and #pending()==0,table.concat(messages,';'))
 assert(exported[1]==previous,'finish must export the selected result including its Lightroom adjustments')
 for _,j in ipairs(jobs)do
  assert(not j.input:find('inspect-',1,true))
  if j.batchSettings then assert(j.settingsPath==nil and j.sourceMode=='finish','fresh finish must start neutral')end
  if j.artifactID then assert(j.sourceMode=='finish','mode lost before output verification/render')end
 end
 for _,cmd in ipairs(commands)do assert(not cmd:find('--inspect-recipe',1,true),'finish must ignore previous recipes')end
 assert(files[processed]=='old-result' and files[source]=='original')
 print('PASS: neutral finish uses selected appearance, retains separate originals/results/virtual copies; selection count '..#selection)
end
reset('bad-recipe');allowProcessed=true;selection={previous};run('finish')
assert(#added==1,'finish must not need an old recipe');print('PASS: finish accepts a result even with an unreadable earlier sidecar')
reset('batch-cancel');allowProcessed=true;selection={previous,second};run('finish')
assert(#added==1 and #pending()==1 and pending()[1].kind=='finish')
assert(pending()[1].items[1].source==processed and pending()[1].items[1].sourceMode=='finish')
local before=#exported;state='resume';run('resume')
assert(#added==2 and #pending()==0 and #exported==before+1,'resume lost finish source or repeated completed work')
print('PASS: paused finish survives plugin reload, skips completed photos, retains selected base and mode')
reset('reedit-finish');allowProcessed=true;selection={finishPhoto};run('reedit')
assert(#added==1 and exported[1]==previous,table.concat(messages,';'))
local found=false
for _,j in ipairs(jobs)do if j.recoveryPath then
 assert(j.original==processed and j.originalUUID=='uuid-output' and j.sourceMode=='finish' and j.settingsPath~=nil)
 found=true
end end
assert(found);print('PASS: re-edit restores only the finish on its saved base, without reverting to the RAW or rebaking the finish')
reset('bad-parent');selection={previous};run('reedit');assert(#added==0 and #exported==0)
print('PASS: ordinary recipes still reject processed parents')
reset('editor-cancel');allowProcessed=true;selection={previous};run('finish')
assert(#pending()==1 and pending()[1].kind=='finish' and pending()[1].items[1].sourceMode=='finish')
state='resume';run('resume');assert(#added==1 and #pending()==0 and exported[2]==previous)
print('PASS: finish editor cancellation preserves the correct base through session recovery')
reset('readonly-folder');folderChoice={'/fallback'};run('edit');assert(#added==1 and added[1]:find('/fallback/',1,true))
print('PASS: unavailable catalogue folder asks for a writable destination')
reset('readonly-folder');run('edit');assert(#added==0 and #jobs==1 and #pending()==0)
print('PASS: cancelling destination selection does not start an edit or create a queue')
reset('selection-fail');run('edit');assert(#added==1 and #pending()==0)
assert(table.concat(messages,';'):find('Show Analogue Atelier Photos',1,true),'selection failure must be visible, never misreported as success')
print('PASS: UI selection failure preserves completed result and reports how to find it')
reset('edit');run('showResults');assert(chosen and #chosen==2 and #added==0,'show old catalogue results without reimport or render')
assert(chosen[1]==previous and chosen[2]==finishPhoto and libraryModule=='library' and not filter.filtersActive)
local count=#collections;collections[1].name='My finished photos';run('showResults');assert(#collections==count,'retain renamed collection')
print('PASS: old results become visible and exportable; renamed collection retains identity')
collections={};run('showResults');assert(#collections==1 and #chosen==2)
print('PASS: deleted results collection is recreated without losing photos')
reset('edit');collections={{name='Dunkelkammer',getName=function(self)return self.name end,localIdentifier=1,type=function()return'LrCollection'end,isSmartCollection=function()return true end}}
run('edit');assert(#added==1 and #collections==2 and activeSource.name=='Dunkelkammer 2')
print('PASS: existing smart collection is preserved and does not block results')
print('ALL 47 WORKFLOW, RECOVERY AND LIBRARY EXPORT BRIDGE TESTS PASSED')
