-- table.insert and table.remove move the array part as one block, and one by one
-- where a metatable might watch. The two do the same, holes and hash part included.
math.randomseed(7)
local function dump(t) local r={} for k,v in pairs(t) do r[#r+1]=tostring(k)..'='..tostring(v) end table.sort(r) return table.concat(r,',')..'#'..#t end
for round=1,3000 do
  local a,b={},setmetatable({},{})
  -- (a long table that has become short: what is left of it stands before much that is empty)
  if round%3==0 then for i=1,120 do a[i]=i b[i]=i end for i=120,math.random(0,12)+1,-1 do a[i]=nil b[i]=nil end end
  for s=1,math.random(1,25) do
    local op,n=math.random(1,8),#a
    assert(#a==#b, 'len')
    if op<=3 then local p,v=math.random(1,n+1),math.random(100); table.insert(a,p,v) table.insert(b,p,v)
    elseif op<=5 and n>0 then local p=math.random(1,n+1); local x,y=table.remove(a,p),table.remove(b,p); assert(x==y,'removed')
    elseif op==6 then local k,v=math.random(1,n+3),math.random(3)>1 and math.random(100) or nil; if v or k==n then a[k]=v b[k]=v end
    elseif op==7 then table.insert(a,s) table.insert(b,s)
    elseif op==8 and n>0 then table.remove(a) table.remove(b) end
    if dump(a)~=dump(b) then error(round..': '..dump(a)..' | '..dump(b)) end
  end
end
print('ok')
