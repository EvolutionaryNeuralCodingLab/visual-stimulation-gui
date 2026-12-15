function varargout = IOPort(operation, varargin)
% Explicitly injected package-scoped stand-in; cannot shadow Psychtoolbox.
assert(isappdata(0,'JetBallTestIO'), 'JetBallTest:Fixture', ...
    'This test-only function requires an isolated test state.');
state = getappdata(0, 'JetBallTestIO');
if ~isfield(state,'operations'), state.operations = {}; end
state.operations{end+1} = operation;
switch operation
    case 'OpenSerialPort'
        if state.failSecondOpen && state.nextHandle == 1
            error('JetBallTest:Open', 'Injected second-port failure');
        end
        state.nextHandle = state.nextHandle+1;
        state.ports{state.nextHandle} = varargin{1};
        state.openSettings{state.nextHandle} = varargin{2};
        state.readCounts(state.nextHandle) = 0;
        varargout{1} = state.nextHandle;
    case {'Purge', 'ConfigureSerialPort'}
        % Capture is already queued for the test.
    case 'BytesAvailable'
        varargout{1} = numel(state.raw{varargin{1}});
    case 'Read'
        handle = varargin{1};
        assert(varargin{2} == 0 && varargin{3} == 6, ...
            'JetBallTest:BlockingRead','Only nonblocking six-byte reads are permitted.');
        if isfield(state, 'readErrors') && ~isempty(state.readErrors{handle})
            varargout = {[], [], state.readErrors{handle}};
        elseif isempty(state.raw{handle})
            varargout = {[], [], ''};
        else
            state.readCounts(handle) = state.readCounts(handle)+1;
            varargout = {state.raw{handle}(:,1)', 100+handle+state.readCounts(handle)/1000, ''};
            state.raw{handle}(:,1) = [];
            if isfield(state,'incomingOnRead') && ~isempty(state.incomingOnRead{handle})
                state.raw{handle}(:,end+1) = state.incomingOnRead{handle};
            end
        end
    case 'Close'
        state.closed(end+1) = varargin{1};
    otherwise
        error('JetBallTest:Operation', 'Unexpected IOPort operation: %s', operation);
end
setappdata(0, 'JetBallTestIO', state);
end
