classdef JetBallRecorder < handle
    % Two PhenoSys USB sensors, acquired by Psychtoolbox's native reader threads.
    % Recording is buffered during VSO.run and saved with VSMetaData afterwards.
    % Receive timestamps are NOT sensor measurement timestamps.
    properties (SetAccess=private)
        Config
        IsRecording = false
        LastData = []
        LastRecoveryFile = ''
    end
    properties (Access=private)
        ConfigFile
        Handles = []
        SettingsFigure = []
        Controls = struct()
        PreviewTimer = []
        PreviewTotals = zeros(2, 2)
        PreviewPending = {zeros(6,0,'uint8'), zeros(6,0,'uint8')}
        PreviewTimes = {zeros(1,0), zeros(1,0)}
        SessionConfig
        StartTime
        TTLRequests = zeros(65536, 6)
        TTLCount = 0
        Transaction = 0
        NeedsSave = false
        RawParts = {{}, {}}
        TimeParts = {{}, {}}
        ReadErrors = {{}, {}}
        LastCollectionTime = [NaN NaN]
        MaxCollectionGapSeconds = [0 0]
        PortIO = @IOPort
        Clock = @GetSecs
        Inventory = @JetBallRecorder.listPorts
    end
    methods
        function obj = JetBallRecorder(projectDirectory, portIO, clock, inventory)
            if nargin >= 2, obj.PortIO = portIO; end
            if nargin >= 3, obj.Clock = clock; end
            if nargin >= 4, obj.Inventory = inventory; end
            obj.ConfigFile = fullfile(projectDirectory, 'PCspecificFiles', 'JetBallConfig.json');
            sensor = struct('port', '', 'role', 'unknown', 'instanceId', '', 'description', '');
            obj.Config = struct('bufferMinutes', 120, 'sensors', repmat(sensor, 1, 2));
            obj.Config.sensors(1).port = 'COM4';
            obj.Config.sensors(2).port = 'COM5';
            if exist(obj.ConfigFile, 'file')
                try
                    loaded = jsondecode(fileread(obj.ConfigFile));
                    JetBallRecorder.validateConfig(loaded);
                    obj.Config = loaded;
                catch err
                    warning('JetBall:Config', 'Could not load JetBall configuration: %s', err.message);
                end
            end
        end

        function [vso, metadata] = runAndSave(obj, vso, saveFile, enabled)
            % Called once per GUI run. Only plain results enter getProperties.
            if obj.IsRecording
                error('JetBall:Busy', 'A stimulation recording is already running.');
            end
            obj.stopPreview();
            if ~isprop(vso,'ballData')
                error('JetBall:StaleStimulusClass', ...
                    'The loaded %s class is from an older project version. Close the GUI and run startjetballgui.',class(vso));
            end
            vso.ballData = [];
            if ~enabled
                vso = vso.run;
                metadata = vso.getProperties;
                VSMetaData = metadata; %#ok<NASGU>
                save(saveFile, 'VSMetaData');
                return;
            end
            obj.start(saveFile);
            cleanup = onCleanup(@() obj.saveRecovery(saveFile)); %#ok<NASGU>
            runError = [];
            try
                vso = vso.run;
            catch err
                runError = err;
            end
            if isempty(runError)
                vso.ballData = obj.finish('run_returned');
            else
                vso.ballData = obj.finish('stimulus_error', runError.message);
            end
            metadata = vso.getProperties;
            VSMetaData = metadata; %#ok<NASGU>
            try
                save(saveFile, 'VSMetaData', '-v7.3');
            catch saveError
                % Preserve capture if the selected destination is unavailable.
                BallData = vso.ballData; %#ok<NASGU>
                recoveryFile = [tempname '.ball-recovery.mat'];
                save(recoveryFile, 'BallData', '-v7.3');
                obj.LastRecoveryFile = recoveryFile;
                obj.markSaved();
                warning('JetBall:Recovery', 'JetBall data recovered to %s.', recoveryFile);
                rethrow(saveError);
            end
            obj.markSaved();
            clear cleanup;
            if ~isempty(runError), rethrow(runError); end
        end

        function showSettings(obj)
            if ~isempty(obj.SettingsFigure) && isgraphics(obj.SettingsFigure)
                figure(obj.SettingsFigure);
                return;
            end
            obj.SettingsFigure = figure('Name', 'JetBall sensors', 'NumberTitle', 'off', ...
                'MenuBar', 'none', 'ToolBar', 'none', 'Position', [200 200 660 410], ...
                'Resize', 'off', 'CloseRequestFcn', @(~,~) obj.closeSettings());
            parent = obj.SettingsFigure;
            obj.Controls.port = gobjects(1,2);
            obj.Controls.role = gobjects(1,2);
            uicontrol(parent, 'Style', 'text', 'Position', [15 365 630 30], ...
                'HorizontalAlignment', 'left', 'String', ...
                'A/B identify the saved streams. Left/right are relative to the animal.');
            roles = {'unknown', 'left', 'right'};
            for k = 1:2
                y = 325 - (k-1)*45;
                uicontrol(parent, 'Style', 'text', 'Position', [15 y 70 22], ...
                    'HorizontalAlignment', 'left', 'String', sprintf('Sensor %c', 'A'+k-1));
                obj.Controls.port(k) = uicontrol(parent, 'Style', 'edit', ...
                    'Position', [90 y 100 25], 'String', obj.Config.sensors(k).port);
                value = find(strcmp(roles, obj.Config.sensors(k).role), 1);
                obj.Controls.role(k) = uicontrol(parent, 'Style', 'popupmenu', ...
                    'Position', [205 y 110 25], 'String', roles, 'Value', value);
            end
            uicontrol(parent, 'Style', 'text', 'Position', [335 325 180 22], ...
                'HorizontalAlignment', 'left', 'String', 'Maximum buffered minutes:');
            obj.Controls.minutes = uicontrol(parent, 'Style', 'edit', ...
                'Position', [530 325 90 25], 'String', num2str(obj.Config.bufferMinutes));
            uicontrol(parent, 'Style', 'pushbutton', 'Position', [335 280 130 28], ...
                'String', 'Refresh ports', 'Callback', @(~,~) obj.refreshPorts());
            uicontrol(parent, 'Style', 'pushbutton', 'Position', [480 280 140 28], ...
                'String', 'Save mapping', 'Callback', @(~,~) obj.saveSettings());
            obj.Controls.inventory = uicontrol(parent, 'Style', 'edit', 'Max', 10, ...
                'Min', 0, 'Enable', 'inactive', 'HorizontalAlignment', 'left', ...
                'Position', [15 135 620 130], 'String', 'Click Refresh ports.');
            uicontrol(parent, 'Style', 'pushbutton', 'Position', [15 95 150 28], ...
                'String', 'Preview both sensors', 'Callback', @(~,~) obj.startPreview());
            uicontrol(parent, 'Style', 'pushbutton', 'Position', [180 95 100 28], ...
                'String', 'Stop preview', 'Callback', @(~,~) obj.stopPreview());
            obj.Controls.status = uicontrol(parent, 'Style', 'text', ...
                'Position', [15 45 620 40], 'HorizontalAlignment', 'left', ...
                'String', 'Stop preview before identifying a sensor by unplugging its USB cable.');
            uicontrol(parent, 'Style', 'text', 'Position', [15 10 630 28], ...
                'HorizontalAlignment', 'left', 'String', ...
                'Unknown roles are allowed. Buffering does not write data to disk during the stimulus.');
        end

        function refreshPorts(obj)
            if obj.IsRecording
                return;
            end
            devices = obj.Inventory();
            lines = cell(1, numel(devices));
            for k = 1:numel(devices)
                lines{k} = sprintf('%s: %s\n  Windows ID: %s', ...
                    devices(k).port, devices(k).description, devices(k).instanceId);
            end
            if isempty(lines)
                lines = {'No serial ports found. Check Windows Device Manager.'};
            end
            set(obj.Controls.inventory, 'String', strjoin(lines, sprintf('\n')));
        end

        function saveSettings(obj)
            if obj.IsRecording
                error('JetBall:Busy', 'Stop recording before changing sensor assignments.');
            end
            obj.stopPreview();
            proposed = obj.Config;
            roles = {'unknown', 'left', 'right'};
            for k = 1:2
                proposed.sensors(k).port = upper(strtrim(get(obj.Controls.port(k), 'String')));
                proposed.sensors(k).role = roles{get(obj.Controls.role(k), 'Value')};
            end
            proposed.bufferMinutes = str2double(get(obj.Controls.minutes, 'String'));
            JetBallRecorder.validateConfig(proposed);
            devices = obj.Inventory();
            for k = 1:2
                p = find(strcmpi({devices.port}, proposed.sensors(k).port));
                if numel(p) ~= 1
                    error('JetBall:MissingPort', 'Sensor %c: %s is not present.', ...
                        'A'+k-1, proposed.sensors(k).port);
                end
                proposed.sensors(k).instanceId = devices(p).instanceId;
                proposed.sensors(k).description = devices(p).description;
            end
            obj.Config = proposed;
            obj.writeConfig();
            obj.setStatus('Mapping saved. Windows IDs can identify USB sockets when a device has no serial number.');
        end

        function start(obj, saveFile, devices)
            % Optional explicit inventory also permits tests without real hardware.
            if obj.IsRecording, error('JetBall:Busy', 'JetBall is already recording.'); end
            if obj.NeedsSave
                error('JetBall:UnsavedCapture', ...
                    'The previous capture is not saved. Call saveRecovery before starting again.');
            end
            if isappdata(0, 'VisualStimJetBallRecorder')
                error('JetBall:Busy', 'Another GUI already owns the active JetBall TTL journal.');
            end
            obj.stopPreview();
            if nargin < 3, devices = obj.Inventory(); end
            obj.SessionConfig = JetBallRecorder.resolvePorts(obj.Config, devices);
            obj.Config = obj.SessionConfig;
            obj.writeConfig();
            obj.StartTime = obj.Clock();
            obj.TTLCount = 0;
            obj.Transaction = 0;
            obj.RawParts = {{}, {}};
            obj.TimeParts = {{}, {}};
            obj.ReadErrors = {{}, {}};
            obj.LastCollectionTime = [obj.StartTime obj.StartTime];
            obj.MaxCollectionGapSeconds = [0 0];
            obj.LastData = [];
            obj.LastRecoveryFile = '';
            obj.openPorts(obj.SessionConfig);
            obj.IsRecording = true;
            setappdata(0, 'VisualStimJetBallRecorder', obj);
            obj.LastData = struct('stimulusFile', saveFile);
            obj.NeedsSave = true;
            obj.setStatus('Recording in native background threads. Data will be saved when the stimulus returns.');
        end

        function collect(obj, minimumIntervalSeconds)
            if ~obj.IsRecording, return; end
            if nargin < 2, minimumIntervalSeconds = 0; end
            if minimumIntervalSeconds > 0 && ...
                    obj.Clock()-min(obj.LastCollectionTime) < minimumIntervalSeconds
                return;
            end
            for k = 1:2
                now = obj.Clock();
                obj.MaxCollectionGapSeconds(k) = max( ...
                    obj.MaxCollectionGapSeconds(k), ...
                    now-obj.LastCollectionTime(k));
                [raw, times, message] = obj.drain(k);
                if ~isempty(raw)
                    obj.RawParts{k}{end+1} = raw;
                    obj.TimeParts{k}{end+1} = times;
                end
                if ~isempty(message) && ~any(strcmp(obj.ReadErrors{k}, message))
                    obj.ReadErrors{k}{end+1} = message;
                end
                obj.LastCollectionTime(k) = now;
            end
        end

        function recordTTL(obj, channels, values, before, after, backend)
            % Called after a successful software write. This is not electrical readback.
            if ~obj.IsRecording, return; end
            channels = channels(:);
            values = values(:);
            if isscalar(values), values = repmat(values, size(channels)); end
            backends = {'parallelPort-Win', 'parallelPort-Linux', 'LabJack-Win', 'onScreen', 'parallelPort-legacy'};
            code = find(strcmp(backends, backend), 1);
            if isempty(code), code = 0; end
            obj.Transaction = obj.Transaction + 1;
            n = numel(channels);
            needed = obj.TTLCount + n;
            if needed > size(obj.TTLRequests, 1)
                obj.TTLRequests(max(needed, 2*size(obj.TTLRequests,1)), 6) = 0;
            end
            obj.TTLRequests(obj.TTLCount+(1:n), :) = [double(channels), double(values), ...
                repmat([before after obj.Transaction code], n, 1)];
            obj.TTLCount = needed;
        end

        function data = finish(obj, outcome, stimulusError)
            if nargin < 3, stimulusError = ''; end
            if ~obj.IsRecording
                data = obj.LastData;
                return;
            end
            stopRequested = obj.Clock();
            obj.collect();
            obj.unregister();
            closeErrors = obj.closePorts();
            obj.IsRecording = false;
            data = obj.LastData;
            data.schemaVersion = 1;
            data.timebase = 'Psychtoolbox GetSecs, seconds';
            data.timestampMeaning = 'Host read-completion time of the chunk containing the final packet byte; not measurement time';
            data.startGetSecs = obj.StartTime;
            data.stopRequestedGetSecs = stopRequested;
            data.outcome = outcome;
            data.stimulusError = stimulusError;
            data.config = obj.SessionConfig;
            data.nominalMotionPacketRateHz = 100;
            data.bufferCapacityPacketsPerSensor = obj.capacity(obj.SessionConfig);
            data.quality.acquisitionErrors = closeErrors;
            data.quality.transportLossCanBeExcluded = false;
            for k = 1:2
                rawParts = obj.RawParts{k};
                timeParts = obj.TimeParts{k};
                raw = zeros(6,0,'uint8');
                times = [];
                if ~isempty(rawParts)
                    raw = [rawParts{:}];
                    times = [timeParts{:}];
                end
                message = strjoin(obj.ReadErrors{k}, '; ');
                sensor = JetBallRecorder.decodeChunks(raw, times);
                sensor.port = obj.SessionConfig.sensors(k).port;
                sensor.role = obj.SessionConfig.sensors(k).role;
                sensor.instanceId = obj.SessionConfig.sensors(k).instanceId;
                sensor.description = obj.SessionConfig.sensors(k).description;
                sensor.stream = char('A'+k-1);
                sensor.tRelative = sensor.tGetSecs - obj.StartTime;
                sensor.acquisitionError = message;
                data.sensors(k) = sensor;
                if ~isempty(message)
                    data.quality.acquisitionErrors{end+1} = sprintf('Sensor %c: %s', 'A'+k-1, message);
                end
            end
            data.endGetSecs = obj.Clock();
            data.quality.maxIntervalBetweenCollectionsSeconds = obj.MaxCollectionGapSeconds;
            data.quality.bufferTimeLimitExceeded = any( ...
                obj.MaxCollectionGapSeconds > obj.SessionConfig.bufferMinutes*60);
            data.quality.leadingNonPacketBytes = [data.sensors.leadingBytes];
            data.quality.discardedBytesAfterFirstPacket = [data.sensors.discardedBytesAfterFirstPacket];
            data.quality.incompleteTailBytes = [data.sensors.trailingBytes];
            ttl = obj.TTLRequests(1:obj.TTLCount, :);
            data.ttl = struct('channel', ttl(:,1), 'value', logical(ttl(:,2)), ...
                'beforeGetSecs', ttl(:,3), 'afterGetSecs', ttl(:,4), ...
                'transaction', ttl(:,5), 'backendCode', ttl(:,6));
            data.ttl.backendNames = {'unknown', 'parallelPort-Win', 'parallelPort-Linux', 'LabJack-Win', 'onScreen', 'parallelPort-legacy'};
            data.ttl.isHardwareRequest = (ttl(:,6) >= 1 & ttl(:,6) <= 3) | ttl(:,6) == 5;
            data.ttl.timestampMeaning = 'Times bracketing the software write, not measured electrical edges';
            data.quality.hardwareTTLRequestCount = nnz(data.ttl.isHardwareRequest);
            data.synchronizationStatus = 'Not aligned: pair logged TTL writes with recorded DAQ edges first';
            obj.LastData = data;
            obj.IsRecording = false;
            obj.setStatus(sprintf('Capture ready: A=%d packets, B=%d packets.', ...
                numel(data.sensors(1).dx), numel(data.sensors(2).dx)));
            if ~isempty(data.quality.acquisitionErrors) || data.quality.bufferTimeLimitExceeded || ...
                    any(data.quality.discardedBytesAfterFirstPacket > 0)
                warning('JetBall:Incomplete', 'JetBall capture may be incomplete; inspect the saved ballData.quality.');
            end
            if data.quality.hardwareTTLRequestCount == 0
                warning('JetBall:NoHardwareTTL', 'No hardware TTL writes were journaled. USB data are saved, but no DAQ clock anchors are available.');
            end
        end

        function saved = saveRecovery(obj, saveFile)
            % Recoverable exits save a separate MAT-file, never the stimulus file.
            saved = ~obj.NeedsSave;
            if saved, return; end
            try
                if obj.IsRecording
                    BallData = obj.finish('interrupted', 'Run callback exited unexpectedly');
                else
                    BallData = obj.LastData;
                end
            catch err
                obj.unregister();
                obj.closePorts();
                obj.IsRecording = false;
                warning('JetBall:Recovery', 'Could not finalize capture: %s', err.message);
                return;
            end
            candidates = {[saveFile '.ball-recovery.mat'], [tempname '.ball-recovery.mat']};
            for k = 1:numel(candidates)
                try
                    save(candidates{k}, 'BallData', '-v7.3');
                    obj.LastRecoveryFile = candidates{k};
                    obj.NeedsSave = false;
                    saved = true;
                    warning('JetBall:Recovery', 'Partial JetBall data saved to %s.', candidates{k});
                    return;
                catch
                    % Try the temporary folder if the selected disk is unavailable.
                end
            end
            warning('JetBall:Recovery', ...
                'Could not write capture. LastData remains in memory; save it before starting again.');
        end

        function tf = hasUnsavedData(obj)
            tf = obj.NeedsSave;
        end

        function markSaved(obj)
            obj.NeedsSave = false;
        end

        function startPreview(obj)
            if obj.IsRecording, error('JetBall:Busy', 'Recording is already running.'); end
            obj.saveSettings();
            obj.openPorts(obj.Config);
            obj.PreviewTotals = zeros(2, 2);
            obj.PreviewPending = {zeros(6,0,'uint8'), zeros(6,0,'uint8')};
            obj.PreviewTimes = {zeros(1,0), zeros(1,0)};
            try
                obj.PreviewTimer = timer('ExecutionMode', 'fixedSpacing', 'Period', 0.1, ...
                    'BusyMode', 'drop', 'TimerFcn', @(~,~) obj.updatePreview(), ...
                    'ErrorFcn', @(~,~) obj.stopPreview());
                start(obj.PreviewTimer);
            catch err
                obj.stopPreview();
                rethrow(err);
            end
        end

        function stopPreview(obj)
            if ~isempty(obj.PreviewTimer)
                t = obj.PreviewTimer;
                obj.PreviewTimer = [];
                if isvalid(t), stop(t); delete(t); end
            end
            if ~obj.IsRecording, obj.closePorts(); end
        end

        function delete(obj)
            obj.stopPreview();
            obj.unregister();
            obj.closePorts();
            if ~isempty(obj.SettingsFigure) && isgraphics(obj.SettingsFigure)
                delete(obj.SettingsFigure);
            end
        end
    end

    methods (Access=private)
        function writeConfig(obj)
            folder = fileparts(obj.ConfigFile);
            if ~isfolder(folder), mkdir(folder); end
            fid = fopen(obj.ConfigFile, 'w');
            if fid < 0, error('JetBall:ConfigWrite', 'Cannot write %s.', obj.ConfigFile); end
            cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
            fprintf(fid, '%s', jsonencode(obj.Config));
        end

        function count = capacity(~, config)
            % Twice the documented nominal rate. Duration remains an explicit bound.
            count = ceil(config.bufferMinutes * 60 * 200);
        end

        function openPorts(obj, config)
            if strcmp(func2str(obj.PortIO), 'IOPort') && exist('IOPort', 'file') == 0
                error('JetBall:IOPort', 'Psychtoolbox IOPort is required for native background acquisition.');
            end
            obj.closePorts();
            obj.Handles = nan(1, 2);
            try
                for k = 1:2
                    settings = sprintf(['BaudRate=57600 DataBits=8 Parity=None StopBits=1 ' ...
                        'FlowControl=None InputBufferSize=%d ReceiveTimeout=1 ' ...
                        'ReadFilterFlags=0 Terminator=-1'], 6*obj.capacity(config));
                    obj.Handles(k) = obj.PortIO('OpenSerialPort', config.sensors(k).port, settings);
                    obj.PortIO('Purge', obj.Handles(k));
                    obj.PortIO('ConfigureSerialPort', obj.Handles(k), 'StartBackgroundRead=6');
                end
            catch err
                obj.closePorts();
                rethrow(err);
            end
        end

        function [raw, times, message] = drain(obj, k)
            raw = zeros(6,0,'uint8');
            times = [];
            message = '';
            count = 0;
            try
                available = obj.PortIO('BytesAvailable', obj.Handles(k));
                % Snapshot the queue. New arrivals stay for the next collection.
                % One empty read also lets IOPort report an acquisition error.
                nChunks = max(1, floor(double(available)/6));
                raw = zeros(6,nChunks,'uint8');
                times = zeros(1,nChunks);
                for n = 1:nChunks
                    [bytes, when, err] = obj.PortIO('Read', obj.Handles(k), 0, 6);
                    if ~isempty(err), message = err; break; end
                    if isempty(bytes), break; end
                    if numel(bytes) ~= 6
                        message = 'Native reader returned a partial chunk; capture truncated.';
                        break;
                    end
                    count = count+1;
                    raw(:,count) = uint8(bytes(:));
                    times(count) = when;
                end
            catch err
                message = err.message;
            end
            raw = raw(:,1:count);
            times = times(1:count);
        end

        function messages = closePorts(obj)
            messages = {};
            for k = 1:numel(obj.Handles)
                if isfinite(obj.Handles(k))
                    try
                        obj.PortIO('Close', obj.Handles(k));
                    catch err
                        messages{end+1} = sprintf('Close sensor %c: %s', 'A'+k-1, err.message); %#ok<AGROW>
                        warning('JetBall:Close', '%s', messages{end});
                    end
                end
            end
            obj.Handles = [];
        end

        function unregister(obj)
            if isappdata(0, 'VisualStimJetBallRecorder') && ...
                    isequal(getappdata(0, 'VisualStimJetBallRecorder'), obj)
                rmappdata(0, 'VisualStimJetBallRecorder');
            end
        end

        function updatePreview(obj)
            for k = 1:2
                [raw, times, message] = obj.drain(k);
                if ~isempty(message), error('JetBall:Preview', '%s', message); end
                raw = [obj.PreviewPending{k} raw];
                times = [obj.PreviewTimes{k} times];
                sensor = JetBallRecorder.decodeChunks(raw, times);
                if sensor.trailingBytes > 0
                    obj.PreviewPending{k} = raw(:,end);
                    obj.PreviewTimes{k} = times(end);
                else
                    obj.PreviewPending{k} = zeros(6,0,'uint8');
                    obj.PreviewTimes{k} = zeros(1,0);
                end
                obj.PreviewTotals(k,:) = obj.PreviewTotals(k,:) + ...
                    [sum(double(sensor.dx)) sum(double(sensor.dy))];
            end
            obj.setStatus(sprintf('Cumulative counts: A X=%g Y=%g; B X=%g Y=%g. No packets at rest is normal.', ...
                obj.PreviewTotals(1,:), obj.PreviewTotals(2,:)));
        end

        function setStatus(obj, message)
            if isfield(obj.Controls, 'status') && isgraphics(obj.Controls.status)
                set(obj.Controls.status, 'String', message);
            end
        end

        function closeSettings(obj)
            obj.stopPreview();
            delete(obj.SettingsFigure);
            obj.SettingsFigure = [];
            obj.Controls = struct();
        end
    end

    methods (Static)
        function recorder = active()
            recorder = [];
            if ~isappdata(0, 'VisualStimJetBallRecorder'), return; end
            candidate = getappdata(0, 'VisualStimJetBallRecorder');
            if isa(candidate, 'JetBallRecorder') && isvalid(candidate) && candidate.IsRecording
                recorder = candidate;
            end
        end

        function sensor = decodeChunks(raw, times)
            % Public, hardware-independent decoder, also used by offline tests.
            assert(size(raw,1) == 6 && size(raw,2) == numel(times), ...
                'JetBall:Chunks', 'Expected 6-by-N bytes and N chunk timestamps.');
            bytes = uint8(raw(:));
            capacity = floor(numel(bytes)/6);
            dx = zeros(capacity, 1, 'int16');
            dy = dx;
            t = zeros(capacity, 1);
            ends = zeros(capacity, 1);
            index = 1;
            count = 0;
            discarded = 0;
            leading = 0;
            while index+5 <= numel(bytes)
                if bytes(index) == 88 && bytes(index+3) == 89
                    if count == 0, leading = discarded; end
                    count = count + 1;
                    x = double(bytes(index+1)) + 256*double(bytes(index+2));
                    y = double(bytes(index+4)) + 256*double(bytes(index+5));
                    dx(count) = int16(mod(x+32768, 65536)-32768);
                    dy(count) = int16(mod(y+32768, 65536)-32768);
                    ends(count) = index+5;
                    t(count) = times(ceil((index+5)/6));
                    index = index+6;
                else
                    discarded = discarded+1;
                    index = index+1;
                end
            end
            if count == 0, leading = discarded; end
            sensor = struct('rawChunks', uint8(raw), 'rawChunkGetSecs', times(:), ...
                'dx', dx(1:count), 'dy', dy(1:count), 'tGetSecs', t(1:count), ...
                'packetEndByte', ends(1:count), 'discardedBytes', discarded, ...
                'decodedPacketCount', count, 'leadingBytes', leading, ...
                'discardedBytesAfterFirstPacket', discarded-leading, ...
                'trailingBytes', numel(bytes)-index+1);
        end

        function validateConfig(config)
            assert(isfield(config, 'bufferMinutes') && isnumeric(config.bufferMinutes) && ...
                isscalar(config.bufferMinutes) && isfinite(config.bufferMinutes) && ...
                config.bufferMinutes >= 1 && config.bufferMinutes <= 1440, ...
                'JetBall:Buffer', 'Buffer duration must be between 1 and 1440 minutes.');
            assert(isfield(config, 'sensors') && numel(config.sensors) == 2, ...
                'JetBall:Sensors', 'Exactly two sensor assignments are required.');
            for k = 1:2
                s = config.sensors(k);
                assert(isfield(s, 'port') && ischar(s.port) && ...
                    ~isempty(regexp(s.port, '^COM[1-9][0-9]*$', 'once')), ...
                    'JetBall:Port', 'Select a Windows COM port such as COM4.');
                assert(isfield(s, 'role') && any(strcmp(s.role, {'unknown','left','right'})), ...
                    'JetBall:Role', 'Sensor role must be unknown, left or right.');
                assert(isfield(s, 'instanceId') && ischar(s.instanceId) && ...
                    isfield(s, 'description') && ischar(s.description), ...
                    'JetBall:Identity', 'Each sensor needs identity and description fields.');
            end
            assert(~strcmpi(config.sensors(1).port, config.sensors(2).port), ...
                'JetBall:DuplicatePort', 'A and B must use different COM ports.');
            roles = {config.sensors.role};
            assert(strcmp(roles{1}, 'unknown') || ~strcmp(roles{1}, roles{2}), ...
                'JetBall:DuplicateRole', 'Both sensors cannot be assigned to the same physical side.');
        end

        function config = resolvePorts(config, devices)
            JetBallRecorder.validateConfig(config);
            for k = 1:2
                sensor = config.sensors(k);
                if ~isempty(sensor.instanceId)
                    matches = find(strcmpi({devices.instanceId}, sensor.instanceId));
                    assert(numel(matches) == 1, 'JetBall:IdentityMissing', ...
                        'Saved identity for sensor %c was not uniquely found. Recheck the physical mapping in JetBall settings.', 'A'+k-1);
                else
                    matches = find(strcmpi({devices.port}, sensor.port));
                    assert(numel(matches) == 1, 'JetBall:MissingPort', ...
                        'Sensor %c: %s is not present.', 'A'+k-1, sensor.port);
                end
                config.sensors(k).port = devices(matches).port;
                config.sensors(k).instanceId = devices(matches).instanceId;
                config.sensors(k).description = devices(matches).description;
            end
            JetBallRecorder.validateConfig(config);
        end

        function [devices, info] = listPorts()
            devices = struct('port', {}, 'instanceId', {}, 'description', {});
            info = struct('source','none','identityAvailable',false,'message','');
            if ispc
                try
                    % Read-only WMI through .NET; no shell or PowerShell process.
                    NET.addAssembly('System.Management');
                    searcher = System.Management.ManagementObjectSearcher( ...
                        'SELECT Name, PNPDeviceID FROM Win32_PnPEntity WHERE ConfigManagerErrorCode = 0');
                    searchCleanup = onCleanup(@() searcher.Dispose()); %#ok<NASGU>
                    collection = searcher.Get();
                    collectionCleanup = onCleanup(@() collection.Dispose()); %#ok<NASGU>
                    entries = collection.GetEnumerator();
                    while entries.MoveNext()
                        item = entries.Current;
                        rawName = item.GetPropertyValue('Name');
                        if isempty(rawName), continue; end
                        description = char(rawName);
                        token = regexp(description, '\((COM[0-9]+)\)', 'tokens', 'once');
                        if isempty(token), continue; end
                        rawId = item.GetPropertyValue('PNPDeviceID');
                        id = '';
                        if ~isempty(rawId), id = char(rawId); end
                        devices(end+1) = struct('port', token{1}, ... %#ok<AGROW>
                            'instanceId', id, 'description', description);
                    end
                    info.source = 'windows-wmi';
                    info.identityAvailable = true;
                    return;
                catch err
                    info.message = err.message;
                    devices = struct('port', {}, 'instanceId', {}, 'description', {});
                    % Port-only fallback remains usable, with no identity claim.
                end
            end
            if exist('serialportlist', 'file') ~= 0
                ports = cellstr(serialportlist('all'));
                info.source = 'serialportlist';
                for k = 1:numel(ports)
                    devices(k) = struct('port', ports{k}, 'instanceId', '', ...
                        'description', 'Serial port; identity unavailable');
                end
            end
        end
    end
end
