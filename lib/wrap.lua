-- Wrap owner[key], replacing this mod's own previous wrap if it is still the
-- current function: reloading the mod must not stack two. Anything another mod
-- put on top since then is left alone and wrapped in turn.
return function(owner, key, stamp, make)
  if owner[stamp] and owner[key] == owner[stamp] and owner.runningShoesInner then
    owner[key] = owner.runningShoesInner
  end
  local inner = owner[key]
  local wrapper = make(inner)
  owner[key] = wrapper
  owner[stamp], owner.runningShoesInner = wrapper, inner
  return wrapper
end
