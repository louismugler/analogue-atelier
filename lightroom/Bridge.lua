local LrApplication = import 'LrApplication'
local LrDialogs = import 'LrDialogs'
local LrExportSession = import 'LrExportSession'
local LrFileUtils = import 'LrFileUtils'
local LrFunctionContext = import 'LrFunctionContext'
local LrPathUtils = import 'LrPathUtils'
local LrProgressScope = import 'LrProgressScope'
local LrTasks = import 'LrTasks'
local LrUUID = import 'LrUUID'
local LrView = import 'LrView'
local LrBinding = import 'LrBinding'
local JSON = require 'JSON'
local Results = require 'ResultLibrary'

local M = {}
local running = false
local pauseRequested,activeKind=false,nil
local function errorText(value)
    local text=tostring(value)
    while true do
        local clean,count=text:gsub('^%[string ".-"%]:%d+:%s*','')
        if count==0 then clean,count=text:gsub('^.-%.lua:%d+:%s*','') end
        if count==0 then return text end
        text=clean
    end
end
local function quote(value) return "'" .. string.gsub(value, "'", "'\\''") .. "'" end
local jsonString=JSON.quote
local function writeJob(path, values)
    local parts = {}
    for _, key in ipairs { 'input', 'output', 'response', 'original', 'originalUUID', 'settingsPath', 'batchSettings', 'batchCount', 'batchPhotosPath', 'recoveryPath', 'finalSettingsPath', 'artifactID', 'sourceMode' } do
        if values[key] ~= nil then parts[#parts + 1] = jsonString(key) .. ':' .. jsonString(values[key]) end
    end
    local f, message = io.open(path, 'wb')
    if not f then error('Could not prepare Analogue Atelier: ' .. tostring(message)) end
    local ok, err = f:write('{' .. table.concat(parts, ',') .. '}'); f:close()
    if not ok then error('Could not write the editor job: ' .. tostring(err)) end
end
local function appPath()
    if not MAC_ENV then error('This build requires an Apple Silicon Mac.') end
    local path = LrPathUtils.child(_PLUGIN.path, 'Analogue Atelier.app')
    if not LrFileUtils.exists(path) then
        path = LrPathUtils.child(_PLUGIN.path, 'Dunkelkammer.app')
    end
    if not LrFileUtils.exists(LrPathUtils.child(path, 'Contents/MacOS/Dunkelkammer')) then
        error('Analogue Atelier.app is missing. Keep the complete plugin folder together.')
    end
    return path
end
local function uniqueOutput(folder, stem, reserved)
    local n = 0
    while true do
        local suffix = n == 0 and '' or ('-' .. tostring(n))
        local path = LrPathUtils.child(folder, stem .. '-Dunkelkammer' .. suffix .. '.tif')
        if not LrFileUtils.exists(path) and not LrFileUtils.exists(path .. '.dunkelkammer.json')
            and not LrFileUtils.exists(path .. '.prismfx.json') and not (reserved and reserved[path]) then return path end
        n = n + 1
    end
end
local function sidecar(path)
    for _, suffix in ipairs { '.dunkelkammer.json', '.prismfx.json' } do
        if LrFileUtils.exists(path .. suffix) then return path .. suffix end
    end
end
local function invoke(app, mode, path, job)
    if LrFileUtils.exists(job.response) then LrFileUtils.delete(job.response) end
    writeJob(path, job)
    local command
    if mode == '--job' then command = '/usr/bin/open -n -W -a ' .. quote(app) .. ' --args --job ' .. quote(path)
    else command = quote(LrPathUtils.child(app, 'Contents/MacOS/Dunkelkammer')) .. ' ' .. mode .. ' ' .. quote(path) end
    local code = LrTasks.execute(command)
    local status = LrFileUtils.exists(job.response) and LrFileUtils.readFile(job.response) or ''
    if status == 'cancel' then return false end
    if status ~= 'ok' then
        if status:sub(1, 6) == 'error\n' then error(status:sub(7)) end
        error('Analogue Atelier did not confirm completion (exit ' .. tostring(code) .. ').')
    end
    return true
end
local function resolve(catalog, selected, app, scratch, index, requireRecipe, allowOffline, finishing)
    local path = selected:getRawMetadata('path')
    local recipe = not finishing and path and sidecar(path)
    if requireRecipe and not recipe then error('No saved settings were found beside this TIFF. Keep its .dunkelkammer.json file beside it.') end
    local photo, settings = selected, nil
    local sourceMode = finishing and 'finish' or 'original'
    if recipe then
        local response = LrPathUtils.child(scratch, 'inspect-' .. index .. '.txt')
        settings = LrPathUtils.child(scratch, 'settings-' .. index .. '.json')
        invoke(app, '--inspect-recipe', response .. '.json', { input=recipe, output=settings, response=response, original='' })
        local modeFile=response..'.source-mode'
        sourceMode=LrFileUtils.exists(modeFile) and LrFileUtils.readFile(modeFile) or 'original'
        if sourceMode~='original' and sourceMode~='finish' then error('Unsupported source mode in the saved settings.') end
        local original = LrFileUtils.readFile(response .. '.original')
        local uuid = LrFileUtils.readFile(response .. '.uuid')
        if uuid and uuid ~= '' then
            photo = catalog:findPhotoByUuid(uuid)
            if not photo then error('The original Lightroom photo or virtual copy is not in this catalogue. Open the catalogue used for this edit.') end
        else
            photo = catalog:findPhotoByPath(original)
            if not photo then error('The original is not in this catalogue at its saved location:\n' .. original) end
        end
        path = photo:getRawMetadata('path')
        if sourceMode~='finish' and path and sidecar(path) then error('The saved source is itself an Analogue Atelier result. Select the original photograph to avoid applying effects twice.') end
    end
    if photo:getRawMetadata('fileFormat') == 'VIDEO' then error('Please select still photographs.') end
    if not path or (not allowOffline and not LrFileUtils.exists(path)) then error('The original photo is offline. Reconnect its drive before using Analogue Atelier.') end
    return { photo=photo, source=path, settings=settings, uuid=photo:getRawMetadata('uuid'), sourceMode=sourceMode }
end
local function prepare(item, scratch, progress)
    local made, why = LrFileUtils.createAllDirectories(scratch)
    if not made then error('Could not create a temporary image folder: ' .. tostring(why)) end
    local session = LrExportSession {
        photosToExport = { item.photo },
        exportSettings = {
            LR_exportServiceProvider='com.adobe.ag.export.file', LR_export_destinationType='specificFolder',
            LR_export_destinationPathPrefix=scratch, LR_export_useSubfolder=false,
            LR_format='TIFF', LR_export_bitDepth=16, LR_export_colorSpace='ProPhotoRGB',
            LR_tiff_compressionMethod='compressionMethod_None', LR_size_doConstrain=false,
            LR_outputSharpeningOn=false, LR_useWatermark=false, LR_reimportExportedPhoto=false,
            LR_minimizeEmbeddedMetadata=false, LR_collisionHandling='rename', LR_renamingTokensOn=false,
        },
    }
    local input
    for _, rendition in session:renditions { stopIfCanceled=true, progressScope=progress } do
        local success, path = rendition:waitForRender()
        if not success then
            if progress:isCanceled() then return nil end
            error('Lightroom could not render this photo: ' .. tostring(path))
        end
        input = path
    end
    if progress:isCanceled() then return nil end
    if not input then error('Lightroom did not produce an image.') end
    return input
end

function M.demo()
    LrTasks.startAsyncTask(function()
        local ok, err=LrTasks.pcall(function()
            if LrTasks.execute('/usr/bin/open -n -a ' .. quote(appPath())) ~= 0 then error('macOS could not open Analogue Atelier.') end
        end)
        if not ok then LrDialogs.message('Analogue Atelier',errorText(err),'critical') end
    end)
end

local function countComplete(state)
    local count=0;for _,item in ipairs(state.items) do if item.status=='complete' then count=count+1 end end
    return count
end
local function readState(path)
    local state=JSON.decode(LrFileUtils.readFile(path))
    assert(state.version==1 and (state.kind=='edit' or state.kind=='batch' or state.kind=='finish') and type(state.items)=='table' and #state.items>0,'Unsupported recovery record')
    return state
end
local function reservedOutputs(root)
    local result={}
    for dir in LrFileUtils.directoryEntries(root) do
        local path=LrPathUtils.child(dir,'manifest.json')
        if LrFileUtils.exists(path) then
            local ok,state=LrTasks.pcall(function()return readState(path)end)
            if ok and state.phase~='complete' then
                for _,item in ipairs(state.items) do result[item.output]=true end
            end
        end
    end
    return result
end
local function chooseRecovery(root,catalog,context)
    local choices,records={},{}
    local damaged=0
    for dir in LrFileUtils.directoryEntries(root) do
        local manifest=LrPathUtils.child(dir,'manifest.json')
        if LrFileUtils.exists(manifest) then
            local ok,state=LrTasks.pcall(function()return readState(manifest)end)
            if not ok then damaged=damaged+1
            elseif state.catalog==catalog:getPath() and state.phase~='complete' then
                records[#records+1]={dir=dir,state=state}
            end
        end
    end
    table.sort(records,function(a,b)return a.state.created>b.state.created end)
    if #records==0 then
        LrDialogs.message('Analogue Atelier',damaged>0 and 'Some saved work could not be read. Recovery files have been kept at:\n'..root or 'There is no unfinished work for this catalogue.','info')
        return nil
    end
    for index,record in ipairs(records) do
        local s=record.state
        choices[#choices+1]={value=index,title=s.created..' · '..(s.kind=='finish' and 'Finish' or s.kind=='batch' and 'Batch' or 'Edit')..' · '..countComplete(s)..'/'..#s.items..' completed · '..LrPathUtils.leafName(s.items[1].source)}
    end
    local f,props=LrView.osFactory(),nil
    props=LrBinding.makePropertyTable(context);props.selected=1
    local action=LrDialogs.presentModalDialog {
        title='Resume Unfinished Work',actionVerb='Resume',cancelVerb='Cancel',otherVerb='Discard Saved Work',
        contents=f:column { bind_to_object=props,spacing=f:control_spacing(),
            f:static_text { title='Choose an unfinished edit or batch from this catalogue.' },
            f:popup_menu { value=LrView.bind('selected'),items=choices,width_in_chars=80 },
            f:static_text { title='Completed TIFFs are kept. Pending photos use their current Lightroom adjustments.\nSaved effects and imported borders are restored.' },
        },
    }
    local record=records[props.selected]
    if action=='other' then
        if LrDialogs.confirm('Discard Saved Work?','This removes the saved queue and unfinished adjustments. Any TIFFs already created stay on disk and in Lightroom.','Discard','Keep')=='ok' then
            LrFileUtils.delete(record.dir)
        end
        return nil
    end
    if action~='ok' then return nil end
    return record.state,record.dir
end

local function run(mode)
    if running then LrDialogs.message('Analogue Atelier','Finish or close the current Analogue Atelier session first.','info');return end
    running=true;pauseRequested=false;activeKind=(mode=='batch' or mode=='finish') and 'batch' or nil
    LrTasks.startAsyncTask(function()
        LrFunctionContext.callWithContext('Analogue Atelier',function(context)
            local scratch,progress,currentOutput,state,dir
            local ok,err=LrTasks.pcall(function()
                local app,catalog=appPath(),LrApplication.activeCatalog()
                scratch=LrPathUtils.child(LrPathUtils.getStandardFilePath('temp'),'Dunkelkammer-'..LrUUID.generateUUID())
                local made,why=LrFileUtils.createAllDirectories(scratch)
                if not made then error('Could not create a temporary folder: '..tostring(why)) end
                local serial=0
                local function call(command,job)
                    serial=serial+1
                    job.response=LrPathUtils.child(scratch,'reply-'..serial..'.txt')
                    return invoke(app,command,LrPathUtils.child(scratch,'job-'..serial..'.json'),job),job.response
                end
                local rootFile=LrPathUtils.child(scratch,'storage.txt')
                call('--workflow-home',{input='',output=rootFile,original=''})
                local root=LrFileUtils.readFile(rootFile)
                local function checkpoint()
                    local temp=LrPathUtils.child(scratch,'state-next.json')
                    local file,message=io.open(temp,'wb');if not file then error(message) end
                    local wrote,reason=file:write(JSON.encode(state));local closed=file:close()
                    if not wrote or not closed then error(reason or 'Could not save recovery data.') end
                    call('--commit-state',{input=temp,output=LrPathUtils.child(dir,'manifest.json'),original=''})
                end
                local failures,duplicates={},0
                if mode=='resume' then
                    state,dir=chooseRecovery(root,catalog,context)
                    if not state then return end
                    -- Validate again with the typed native reader before trusting paths.
                    checkpoint()
                else
                    local selected,batch=catalog:getTargetPhotos(),nil
                    batch=mode=='batch' or mode=='finish'
                    if #selected==0 or (not batch and #selected~=1) then
                        LrDialogs.message('Analogue Atelier',batch and 'Select the photographs to process.' or 'Select one photo. Use Batch Process for a selection of photos.','info');return
                    end
                    progress=LrProgressScope {title='Analogue Atelier: checking photos',functionContext=context};progress:setCancelable(true)
                    local items,seen,reserved={},{},reservedOutputs(root)
                    for index,photo in ipairs(selected) do
                        if progress:isCanceled() then return end
                        progress:setPortionComplete(index-1,#selected)
                        local success,item=LrTasks.pcall(function()return resolve(catalog,photo,app,scratch,index,mode=='reedit',batch,mode=='finish')end)
                        if success then
                            local identity=item.uuid or item.source
                            if seen[identity] then duplicates=duplicates+1 else seen[identity]=true;items[#items+1]=item end
                        elseif not batch then error(item)
                        else failures[#failures+1]=(photo:getRawMetadata('path') or 'Photo')..'\n'..errorText(item) end
                    end
                    if #items==0 then error('No photos could be prepared.\n\n'..table.concat(failures,'\n\n')) end
                    local folder=Results.destination(catalog)
                    if not folder then return end
                    for _,item in ipairs(items) do
                        item.output=uniqueOutput(folder,LrPathUtils.removeExtension(LrPathUtils.leafName(item.source)),reserved)
                        reserved[item.output]=true
                    end
                    state={version=1,id=LrUUID.generateUUID(),kind=mode=='finish' and 'finish' or batch and 'batch' or 'edit',catalog=catalog:getPath(),created=os.date('%Y-%m-%d %H:%M:%S'),phase='editing',items={}}
                    dir=LrPathUtils.child(root,state.id)
                    local success,message=LrFileUtils.createAllDirectories(dir);if not success then error(message) end
                    if items[1].settings then call('--copy-settings',{input=items[1].settings,output=LrPathUtils.child(dir,'initial.json'),original=''}) end
                    for _,item in ipairs(items) do state.items[#state.items+1]={source=item.source,uuid=item.uuid,output=item.output,status='pending',sourceMode=item.sourceMode} end
                    checkpoint();progress:done();progress=nil
                end
                local batch=state.kind~='edit';activeKind=batch and 'batch' or 'edit'
                local look=LrPathUtils.child(dir,'look.json')
                local function sourceFor(record)
                    local photo=record.uuid and catalog:findPhotoByUuid(record.uuid) or nil
                    if not record.uuid then photo=catalog:findPhotoByPath(record.source) end
                    if not photo then error('The original photo or virtual copy is not in this catalogue.') end
                    local source=photo:getRawMetadata('path')
                    if not source or not LrFileUtils.exists(source) then error('The original photo is offline. Reconnect its drive, then resume.') end
                    if record.sourceMode~='finish' and sidecar(source) then error('The source is itself an Analogue Atelier result. Effects will not be applied twice.') end
                    return {photo=photo,source=source,uuid=record.uuid}
                end
                local function jobFor(index,source)
                    local record=state.items[index]
                    return {input=source or '',output=record.output,original=record.source,originalUUID=record.uuid,
                            settingsPath=look,artifactID=state.id..':'..index,sourceMode=record.sourceMode}
                end
                local function outputReady(index)
                    if not LrFileUtils.exists(look) then return false end
                    local _,response=call('--check-output',jobFor(index))
                    return LrFileUtils.readFile(response..'.state')=='ready'
                end
                local firstInput,firstItem
                local previewInputs={}
                local singleReady=not batch and outputReady(1)
                if not singleReady and (not batch or not LrFileUtils.exists(look)) then
                    progress=LrProgressScope {title='Analogue Atelier: preparing preview',functionContext=context};progress:setCancelable(true)
                    firstItem=sourceFor(state.items[1])
                    state.items[1].source=firstItem.source;checkpoint()
                    firstInput=prepare(firstItem,LrPathUtils.child(scratch,'photo-1'),progress)
                    if not firstInput then return end
                    previewInputs[1]=firstInput
                    local batchPhotos={}
                    if batch then
                        for index,record in ipairs(state.items) do
                            progress:setCaption('Preparing filmstrip · '..index..' of '..#state.items)
                            progress:setPortionComplete(index-1,#state.items)
                            local ok,source=LrTasks.pcall(function()
                                if index==1 then return firstInput end
                                return prepare(sourceFor(record),LrPathUtils.child(scratch,'photo-'..index),progress)
                            end)
                            if progress:isCanceled() then return end
                            if ok then previewInputs[index]=source end
                            -- Unavailable later photos must not prevent editing or processing healthy items.
                            batchPhotos[#batchPhotos+1]={input=ok and source or '',original=record.source,originalUUID=record.uuid}
                        end
                    end
                    progress:done();progress=nil
                    local job=jobFor(1,firstInput)
                    job.recoveryPath=LrPathUtils.child(dir,'draft.json')
                    job.finalSettingsPath=look
                    if not LrFileUtils.exists(look) then
                        local initial=LrPathUtils.child(dir,'initial.json')
                        job.settingsPath=LrFileUtils.exists(initial) and initial or nil
                    end
                    if batch then
                        job.batchSettings=look;job.batchCount=tostring(#state.items)
                        job.batchPhotosPath=LrPathUtils.child(scratch,'batch-photos.json')
                        local file=assert(io.open(job.batchPhotosPath,'wb'))
                        assert(file:write(JSON.encode(batchPhotos)));file:close()
                    end
                    currentOutput=job.output
                    if not call('--job',job) then
                        state.phase='paused';checkpoint()
                        LrDialogs.showBezel('Edit saved · Use Resume Unfinished Work to continue')
                        return
                    end
                end
                state.phase='ready';checkpoint()
                progress=LrProgressScope {title=batch and 'Analogue Atelier: batch processing' or 'Analogue Atelier: finishing edit',functionContext=context}
                progress:setCancelable(true)
                local added={}
                for index,record in ipairs(state.items) do
                    if progress:isCanceled() or pauseRequested then break end
                    if record.status~='complete' then
                        progress:setPortionComplete(countComplete(state),#state.items)
                        progress:setCaption(index..' of '..#state.items..' · '..LrPathUtils.leafName(record.source)..'\nCancel pauses after the current photo. Resume Unfinished Work continues later.')
                        currentOutput=record.output
                        local success,message=LrTasks.pcall(function()
                            -- Reconcile a committed TIFF before exporting another input.
                            local ready=outputReady(index)
                            local item
                            if ready then
                                local photo=record.uuid and catalog:findPhotoByUuid(record.uuid) or nil
                                if not record.uuid then photo=catalog:findPhotoByPath(record.source) end
                                if not photo then error('The original is missing from this catalogue. The saved TIFF has been kept.') end
                                item={photo=photo,source=photo:getRawMetadata('path'),uuid=record.uuid}
                            else
                                item=sourceFor(record);record.source=item.source
                                local source=previewInputs[index] or (index==1 and firstInput) or prepare(item,LrPathUtils.child(scratch,'photo-'..index),progress)
                                if not source or progress:isCanceled() or pauseRequested then return end
                                call('--render-job',jobFor(index,source))
                                if not outputReady(index) then error('The saved TIFF could not be verified.') end
                            end
                            added[#added+1]=Results.add(catalog,item,record.output)
                            record.status='complete';record.message=nil
                        end)
                        if not success then
                            record.status='failed';record.message=errorText(message)
                            failures[#failures+1]=record.source..'\n'..record.message
                        end
                        -- Stop if checkpointing fails. A later resume reconciles any TIFF
                        -- committed before the failed checkpoint, without rendering again.
                        checkpoint()
                        LrFileUtils.delete(LrPathUtils.child(scratch,'photo-'..index))
                    end
                end
                local completed,canceled=countComplete(state),nil
                canceled=progress:isCanceled() or pauseRequested;progress:done();progress=nil
                state.phase=completed==#state.items and 'complete' or 'paused';checkpoint()
                -- Include earlier completed photos when resuming a batch. Export must
                -- receive the complete finished selection, not just this run's tail.
                local finished={}
                for _,record in ipairs(state.items) do
                    if record.status=='complete' then
                        local photo=catalog:findPhotoByPath(record.output)
                        if photo then finished[#finished+1]=photo end
                    end
                end
                local shown,showError=true,nil
                if #finished>0 then shown,showError=LrTasks.pcall(function()Results.reveal(catalog,finished)end) end
                if not shown then failures[#failures+1]='Your TIFFs are saved and imported, but Lightroom could not show them: '..errorText(showError)..'\nChoose Show Analogue Atelier Photos to select them for export.' end
                if state.phase=='complete' then LrFileUtils.delete(dir) end
                if batch or state.phase~='complete' or #failures>0 then
                    local summary=completed..' of '..#state.items..' photos completed. '..#added..' added this time.'
                    if state.phase~='complete' then summary=summary..'\n'..(canceled and 'Batch paused.' or 'Unfinished photos have been saved.')..' Use Resume Unfinished Work to continue; completed photos will be skipped.' end
                    if shown and #finished>0 then summary=summary..'\nFinished photos selected. Use Lightroom’s Export button to choose format, size and destination.' end
                    if duplicates>0 then summary=summary..'\n'..duplicates..' duplicate source selection(s) skipped.' end
                    if #failures>0 then summary=summary..'\n\n'..table.concat(failures,'\n\n') end
                    LrDialogs.message('Analogue Atelier',summary,#failures>0 and 'warning' or 'info')
                else LrDialogs.showBezel('Analogue Atelier photo selected · Ready for Lightroom Export') end
            end)
            if progress then progress:done() end
            if scratch then LrTasks.pcall(function()LrFileUtils.delete(scratch)end) end
            running=false;activeKind=nil;pauseRequested=false
            if not ok then
                local note=state and '\n\nYour unfinished work has been kept. Choose Resume Unfinished Work to retry.' or ''
                if currentOutput and LrFileUtils.exists(currentOutput) then note=note..'\nTIFF saved at: '..currentOutput end
                LrDialogs.message('Analogue Atelier',errorText(err)..note,'critical')
            end
        end)
    end)
end
function M.showResults()
    if running then LrDialogs.message('Analogue Atelier','Finish or pause the current session first.','info');return end
    LrTasks.startAsyncTask(function()
        local ok,err=LrTasks.pcall(function()Results.showExisting(LrApplication.activeCatalog())end)
        if not ok then LrDialogs.message('Analogue Atelier',errorText(err),'warning') end
    end)
end
function M.edit() run('edit') end
function M.reedit() run('reedit') end
function M.batch() run('batch') end
function M.finish() run('finish') end
function M.resume() run('resume') end
function M.pause()
    if running and activeKind=='batch' then
        pauseRequested=true;LrDialogs.showBezel('Analogue Atelier will pause after the current photo')
    else LrDialogs.message('Analogue Atelier','There is no batch running. Use Resume Unfinished Work to continue a saved batch.','info') end
end
return M
