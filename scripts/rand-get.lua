math.randomseed(os.time() + tonumber(tostring({}):sub(8), 16) % 100000)
request = function() return wrk.format("GET", "/pub/o" .. math.random(0, 999)) end
