local LrApplicationView = import 'LrApplicationView'
local LrDialogs = import 'LrDialogs'
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrTasks = import 'LrTasks'
local M = {}
local collectionKey = 'finishedPhotosCollection'

-- Keep masters with the catalogue, independently of a camera card's writable
-- DCIM folder. Older recovery records retain their already reserved paths.
function M.destination(catalog)
    local folder=LrPathUtils.child(LrPathUtils.parent(catalog:getPath()),'Dunkelkammer')
    local made=LrFileUtils.createAllDirectories(folder)
    if made and LrFileUtils.isWritable(folder) then return folder end
    local folders=LrDialogs.runOpenPanel {
        title='Choose a folder for Analogue Atelier TIFFs',
        canChooseFiles=false,canChooseDirectories=true,allowsMultipleSelection=false,
    }
    if not folders then return nil end
    if not LrFileUtils.isWritable(folders[1]) then error('The selected folder is not writable. Choose another folder for the finished photos.') end
    return folders[1]
end

-- Read collection information outside the gate that creates it: Lightroom
-- permits addPhotos in that gate, but forbids new-collection metadata getters.
local function collection(catalog)
    local id=catalog:getPropertyForPlugin(_PLUGIN,collectionKey)
    local result=id and catalog:getCollectionByLocalIdentifier(tonumber(id))
    if result and result:type()=='LrCollection' and not result:isSmartCollection() then return result end
    local names={}
    for _,candidate in ipairs(catalog:getChildCollections()) do names[candidate:getName()]=candidate end
    local index,name=1,'Dunkelkammer'
    while names[name] do
        if not names[name]:isSmartCollection() then return names[name] end
        index=index+1;name='Dunkelkammer '..index
    end
    local wrote=catalog:withWriteAccessDo('Create results collection',function()
        result=catalog:createCollection(name,nil,false)
    end,{timeout=30})
    if wrote~='executed' or not result then error('Lightroom could not create the results collection. Try again when the catalogue is available.') end
    return result
end

function M.add(catalog,item,output)
    if not LrFileUtils.exists(output) then error('The finished TIFF could not be found.') end
    local target=collection(catalog)
    local added=catalog:findPhotoByPath(output)
    local wrote=catalog:withWriteAccessDo('Add Analogue Atelier photo',function()
        if not added then
            if LrPathUtils.parent(output)==LrPathUtils.parent(item.source) then added=catalog:addPhoto(output,item.photo,'above')
            else added=catalog:addPhoto(output) end
            local rating=item.photo:getRawMetadata('rating')
            if rating then added:setRawMetadata('rating',rating) end
        end
        catalog:setPropertyForPlugin(_PLUGIN,collectionKey,target.localIdentifier)
        target:addPhotos{added}
    end,{timeout=30})
    if wrote~='executed' or not added then error('TIFF saved, but Lightroom was busy. Use Resume Unfinished Work to retry the import:\n'..output) end
    return added
end

function M.reveal(catalog,photos)
    if #photos==0 then return end
    local target=collection(catalog)
    local wrote=catalog:withWriteAccessDo('Collect Analogue Atelier photos',function()
        catalog:setPropertyForPlugin(_PLUGIN,collectionKey,target.localIdentifier)
        target:addPhotos(photos)
    end,{timeout=30})
    if wrote~='executed' or not target then error('Lightroom is busy. The finished TIFFs have been kept.') end
    LrApplicationView.switchToModule('library')
    catalog:setActiveSources{target}
    -- A Previous Import source, a flag filter or a filename search can hide
    -- successful imports. Disable the destination view's filter before selection.
    local filter=catalog:getCurrentViewFilter()
    filter.filtersActive=false
    catalog:setViewFilter(filter)
    for attempt=1,3 do
        catalog:setSelectedPhotos(photos[#photos],photos)
        local selected=catalog:getTargetPhotos()
        local wanted={};for _,photo in ipairs(photos) do wanted[photo]=true end
        local matches=#selected==#photos
        for _,photo in ipairs(selected) do if not wanted[photo] then matches=false end end
        if matches then return end
        LrTasks.sleep(0.1)
    end
    error('The finished selection could not be confirmed. Select the photos in the results collection before exporting.')
end

function M.showExisting(catalog)
    local all=catalog:getAllPhotos()
    local metadata=catalog:batchGetRawMetadata(all,{'path','fileFormat'})
    local photos={}
    for _,photo in ipairs(all) do
        local data=metadata[photo]
        local path=data and data.path
        if data and data.fileFormat=='TIFF' and path and
            (LrFileUtils.exists(path..'.dunkelkammer.json') or LrFileUtils.exists(path..'.prismfx.json')) then
            photos[#photos+1]=photo
        end
    end
    if #photos==0 then
        LrDialogs.message('Analogue Atelier','There are no Analogue Atelier results with saved recipes in this catalogue yet. Apply an edit or finish a batch first.','info')
        return
    end
    M.reveal(catalog,photos)
    LrDialogs.showBezel(#photos..' Analogue Atelier photos selected · Ready for Lightroom Export')
end
return M
