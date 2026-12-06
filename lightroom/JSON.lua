-- Small data-only JSON codec for workflow manifests. No loadstring/eval.
local M={}
function M.quote(s)
    return '"'..s:gsub('[%z\1-\31\\"]',function(c)
        if c=='\\' then return '\\\\' elseif c=='"' then return '\\"' end
        return string.format('\\u%04x',c:byte())
    end)..'"'
end
function M.encode(value,depth)
    depth=depth or 0;assert(depth<32,'JSON nesting is too deep')
    local t=type(value)
    if t=='string' then return M.quote(value)
    elseif t=='boolean' then return tostring(value)
    elseif t=='number' then assert(value==value and math.abs(value)<math.huge,'Invalid number');return tostring(value)
    elseif t=='table' then
        local out={}
        if #value>0 then
            for _,v in ipairs(value) do out[#out+1]=M.encode(v,depth+1) end
            return '['..table.concat(out,',')..']'
        end
        for k,v in pairs(value) do assert(type(k)=='string');out[#out+1]=M.quote(k)..':'..M.encode(v,depth+1) end
        table.sort(out);return '{'..table.concat(out,',')..'}'
    end
    error('Unsupported JSON value')
end
function M.decode(s)
    assert(type(s)=='string' and #s<=16*1024*1024,'Invalid JSON record')
    local p,n=1,#s
    local function ws() local _,last=s:find('^[ \t\r\n]*',p);p=(last or p-1)+1 end
    local function utf8(c)
        if c<128 then return string.char(c)
        elseif c<2048 then return string.char(192+math.floor(c/64),128+c%64)
        elseif c<65536 then return string.char(224+math.floor(c/4096),128+math.floor(c/64)%64,128+c%64)
        else return string.char(240+math.floor(c/262144),128+math.floor(c/4096)%64,128+math.floor(c/64)%64,128+c%64) end
    end
    local function hex()
        local h=s:sub(p,p+3);assert(#h==4 and h:match('^%x%x%x%x$'),'Invalid Unicode escape');p=p+4;return tonumber(h,16)
    end
    local function str()
        assert(s:sub(p,p)=='"');p=p+1;local out={}
        while p<=n do
            local c=s:sub(p,p);p=p+1
            if c=='"' then return table.concat(out) end
            if c=='\\' then
                c=s:sub(p,p);p=p+1
                local escapes={['"']='"',['\\']='\\',['/']='/',b='\b',f='\f',n='\n',r='\r',t='\t'}
                if c=='u' then
                    local code=hex()
                    if code>=0xD800 and code<=0xDBFF then
                        assert(s:sub(p,p+1)=='\\u','Missing Unicode surrogate');p=p+2
                        local low=hex();assert(low>=0xDC00 and low<=0xDFFF,'Invalid Unicode surrogate')
                        code=0x10000+(code-0xD800)*1024+low-0xDC00
                    else assert(code<0xDC00 or code>0xDFFF,'Invalid Unicode surrogate') end
                    out[#out+1]=utf8(code)
                else assert(escapes[c],'Invalid JSON escape');out[#out+1]=escapes[c] end
            else assert(c:byte()>=32,'Invalid JSON control');out[#out+1]=c end
        end
        error('Unterminated JSON string')
    end
    local parse
    parse=function(depth)
        assert(depth<32,'JSON nesting is too deep');ws();local c=s:sub(p,p)
        if c=='"' then return str()
        elseif c=='{' or c=='[' then
            local object=c=='{';p=p+1;ws();local out={};local close=object and '}' or ']'
            if s:sub(p,p)==close then p=p+1;return out end
            while true do
                ws();local key
                if object then key=str();assert(out[key]==nil,'Duplicate JSON key');ws();assert(s:sub(p,p)==':');p=p+1 end
                local value=parse(depth+1);out[key or #out+1]=value
                ws();c=s:sub(p,p);p=p+1
                if c==close then return out end
                assert(c==',','Invalid JSON separator')
            end
        elseif s:sub(p,p+3)=='true' then p=p+4;return true
        elseif s:sub(p,p+4)=='false' then p=p+5;return false
        else
            -- Manifests deliberately omit optional fields instead of using null.
            local token=s:match('^-?%d+%.?%d*[eE]?[+-]?%d*',p)
            assert(token and not token:match('^-?0%d'),'Invalid JSON value')
            local value=tonumber(token);assert(value and value==value and math.abs(value)<math.huge,'Invalid number')
            p=p+#token;return value
        end
    end
    local result=parse(0);ws();assert(p>n,'Trailing JSON data');return result
end
return M
