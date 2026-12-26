-- For another AOP script, change Config.Aop, or replace the body of Aop.get.
Aop = {}

local settings = Config.Aop

function Aop.get()
    if not settings.enabled then
        return nil
    end
    local ok, value = pcall(function()
        return GetResourceState(settings.resource) == 'started' and exports[settings.resource]:getAop()
    end)
    if not ok or type(value) ~= 'string' or value == '' then
        return settings.unavailable
    end
    return value
end

function Aop.onChange(fn)
    if not settings.enabled then
        return
    end
    AddEventHandler(settings.changedEvent, function(aop)
        fn(type(aop) == 'string' and aop ~= '' and aop or Aop.get())
    end)
    AddEventHandler('onClientResourceStart', function(resource)
        if resource == settings.resource then
            fn(Aop.get())
        end
    end)
    AddEventHandler('onClientResourceStop', function(resource)
        if resource == settings.resource then
            fn(settings.unavailable)
        end
    end)
end
