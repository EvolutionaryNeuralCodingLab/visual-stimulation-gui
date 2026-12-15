function value = GetSecs
% Only used by hardware-isolated tests, never for acquisition.
assert(isappdata(0,'JetBallTestIO'), 'JetBallTest:Fixture', ...
    'This test-only function requires an isolated test state.');
state = getappdata(0, 'JetBallTestIO');
if ~isfield(state, 'clockTime'), state.clockTime = 100; end
value = state.clockTime;
state.clockTime = state.clockTime+10;
setappdata(0, 'JetBallTestIO', state);
end
