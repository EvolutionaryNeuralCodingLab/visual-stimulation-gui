function devices = Inventory
state = getappdata(0,'JetBallTestIO');
if ~isfield(state,'inventoryCalls'), state.inventoryCalls = 0; end
state.inventoryCalls = state.inventoryCalls+1;
setappdata(0,'JetBallTestIO',state);
devices = struct('port',{'COM4','COM5'}, ...
    'instanceId',{'DEVICE_A','DEVICE_B'}, ...
    'description',{'Sensor A','Sensor B'});
end
