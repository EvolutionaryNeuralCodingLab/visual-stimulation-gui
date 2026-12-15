function tests = testJetBall
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
root = fileparts(fileparts(mfilename('fullpath')));
testCase.applyFixture(matlab.unittest.fixtures.PathFixture(root));
end

function testSignedValuesAndMarkerBytes(testCase)
raw = uint8([88 255 127 89 0 128; 88 88 0 89 89 0; 88 248 255 89 255 255]');
s = JetBallRecorder.decodeChunks(raw, [10 11 12]);
verifyEqual(testCase, s.dx, int16([32767; 88; -8]));
verifyEqual(testCase, s.dy, int16([-32768; 89; -1]));
verifyEqual(testCase, s.tGetSecs, [10; 11; 12]);
verifyEqual(testCase, s.discardedBytes, 0);
end

function testRecoveryFromMisalignedStream(testCase)
% Packet crosses the native six-byte chunk boundary.
raw = reshape(uint8([1 2 3 88 248 255 89 1 0 4 5 6]), 6, []);
s = JetBallRecorder.decodeChunks(raw, [20 21]);
verifyEqual(testCase, s.dx, int16(-8));
verifyEqual(testCase, s.dy, int16(1));
verifyEqual(testCase, s.tGetSecs, 21);
verifyEqual(testCase, s.packetEndByte, 9);
verifyEqual(testCase, s.discardedBytes, 3);
verifyEqual(testCase, s.trailingBytes, 3);
verifyEqual(testCase, s.leadingBytes, 3);
verifyEqual(testCase, s.discardedBytesAfterFirstPacket, 0);
end

function testStartupTextAndInStreamDiscardedBytesAreReportedSeparately(testCase)
% A real device emits a text banner before the first motion packet.
prefix = repmat(uint8(' '),1,254);
banner = uint8(sprintf('Uploading firmware...\n'));
prefix(1:numel(banner)) = banner;
packet = uint8([88 248 255 89 1 0]);
raw = reshape([prefix packet uint8([1 2 3 4]) packet],6,[]);
sensor = JetBallRecorder.decodeChunks(raw,1:size(raw,2));
verifyEqual(testCase,sensor.decodedPacketCount,2);
verifyEqual(testCase,sensor.leadingBytes,254);
verifyEqual(testCase,sensor.discardedBytesAfterFirstPacket,4);
verifyEqual(testCase,sensor.discardedBytes,258);
verifyEqual(testCase,sensor.dx,int16([-8;-8]));
end

function testManufacturersWorkedYExample(testCase)
% Manual page 10: Y bytes 248,255 -> 0xFFF8 -> -8 counts.
raw = uint8([88; 0; 0; 89; 248; 255]);
s = JetBallRecorder.decodeChunks(raw, 10);
verifyEqual(testCase, s.dx, int16(0));
verifyEqual(testCase, s.dy, int16(-8));
end

function testNoMotionIsAnEmptyStream(testCase)
s = JetBallRecorder.decodeChunks(zeros(6,0,'uint8'), []);
verifyEmpty(testCase, s.dx);
verifyEmpty(testCase, s.tGetSecs);
verifyEqual(testCase, s.trailingBytes, 0);
end

function testIdentityFollowsRenumberedCOMPorts(testCase)
[config, devices] = exampleMapping();
devices(1).port = 'COM17';
devices(2).port = 'COM9';
resolved = JetBallRecorder.resolvePorts(config, devices([2 1]));
verifyEqual(testCase, resolved.sensors(1).port, 'COM17');
verifyEqual(testCase, resolved.sensors(1).role, 'left');
verifyEqual(testCase, resolved.sensors(2).port, 'COM9');
end

function testMissingIdentityDoesNotFallBackToReusedCOM(testCase)
[config, devices] = exampleMapping();
devices(1).instanceId = 'DIFFERENT_DEVICE';
verifyError(testCase, @() JetBallRecorder.resolvePorts(config, devices), 'JetBall:IdentityMissing');
end

function testDuplicateDeviceIdentityIsRejected(testCase)
[config, devices] = exampleMapping();
devices(2).instanceId = devices(1).instanceId;
verifyError(testCase, @() JetBallRecorder.resolvePorts(config, devices), 'JetBall:IdentityMissing');
end

function testUnknownSidesAreAllowedButDuplicateKnownSidesAreNot(testCase)
[config, ~] = exampleMapping();
config.sensors(1).role = 'unknown';
config.sensors(2).role = 'unknown';
JetBallRecorder.validateConfig(config);
config.sensors(1).role = 'left';
config.sensors(2).role = 'left';
verifyError(testCase, @() JetBallRecorder.validateConfig(config), 'JetBall:DuplicateRole');
end

function testPiecewiseAlignmentPreservesRawTimeAndRejectsExtrapolation(testCase)
ball.sensors = repmat(struct('tGetSecs', [99; 100; 105; 110; 115; 120; 121]), 1, 2);
[aligned, stats] = alignJetBall(ball, [100 110 120], [2 12.01 22.04], 'imec0_seconds');
verifyEqual(testCase, aligned.sensors(1).tGetSecs, ball.sensors(1).tGetSecs);
verifyEqual(testCase, aligned.sensors(1).tReference(2:6), ...
    [2; 7.005; 12.01; 17.025; 22.04], 'AbsTol', 1e-10);
verifyTrue(testCase, isnan(aligned.sensors(1).tReference(1)));
verifyTrue(testCase, isnan(aligned.sensors(1).tReference(end)));
verifyEqual(testCase, stats.referenceTimebase, 'imec0_seconds');
end

function testAlignmentRequiresOrderedExplicitPairs(testCase)
ball.sensors = repmat(struct('tGetSecs', [1; 2]), 1, 2);
verifyError(testCase, @() alignJetBall(ball, [1 2], [10 11]), 'JetBall:Anchors');
verifyError(testCase, @() alignJetBall(ball, [1 1 2], [10 11 12]), 'JetBall:AnchorOrder');
end

function testNativeReaderLifecycleAndTTLJournal(testCase)
fixture = testCase.applyFixture(matlab.unittest.fixtures.PathFixture( ...
    fileparts(mfilename('fullpath')))); %#ok<NASGU>
folder = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
state = struct('nextHandle', 0, 'ports', {{}}, 'closed', [], 'failSecondOpen', false);
state.raw = {uint8([88; 248; 255; 89; 1; 0]), uint8([88; 2; 0; 89; 3; 0])};
setappdata(0, 'JetBallTestIO', state);
cleanup = onCleanup(@() cleanTestIO()); %#ok<NASGU>
obj = JetBallRecorder(folder.Folder, @jetballtest.IOPort, @jetballtest.GetSecs);
objectCleanup = onCleanup(@() delete(obj)); %#ok<NASGU>
[~, devices] = exampleMapping();
obj.start('example.mat', devices);
verifyTrue(testCase, obj.IsRecording);
verifyTrue(testCase, isappdata(0, 'VisualStimJetBallRecorder'));
obj.recordTTL([1 2], [true false], 100, 100.001, 'parallelPort-Win');
obj.recordTTL(2, true, 101, 101.001, 'onScreen');
obj.recordTTL(3, true, 102, 102.001, 'parallelPort-legacy');
data = obj.finish('stimulus_error', 'test interrupted stimulus');
verifyFalse(testCase, obj.IsRecording);
verifyFalse(testCase, isappdata(0, 'VisualStimJetBallRecorder'));
verifyEqual(testCase, data.sensors(1).dx, int16(-8));
verifyEqual(testCase, data.sensors(2).dy, int16(3));
verifyEqual(testCase, data.ttl.channel, [1; 2; 2; 3]);
verifyEqual(testCase, data.ttl.transaction, [1; 1; 2; 3]);
verifyEqual(testCase, data.ttl.isHardwareRequest, [true; true; false; true]);
verifyEqual(testCase, data.stimulusError, 'test interrupted stimulus');
state = getappdata(0, 'JetBallTestIO');
verifyEqual(testCase, sort(state.closed), [1 2]);
end

function testSecondPortFailureClosesFirstPort(testCase)
testCase.applyFixture(matlab.unittest.fixtures.PathFixture( ...
    fileparts(mfilename('fullpath'))));
folder = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
state = struct('nextHandle', 0, 'ports', {{}}, 'closed', [], 'failSecondOpen', true);
state.raw = {zeros(6,0,'uint8'), zeros(6,0,'uint8')};
setappdata(0, 'JetBallTestIO', state);
cleanup = onCleanup(@() cleanTestIO()); %#ok<NASGU>
obj = JetBallRecorder(folder.Folder, @jetballtest.IOPort, @jetballtest.GetSecs);
objectCleanup = onCleanup(@() delete(obj)); %#ok<NASGU>
[~, devices] = exampleMapping();
verifyError(testCase, @() obj.start('example.mat', devices), 'JetBallTest:Open');
verifyFalse(testCase, obj.IsRecording);
verifyFalse(testCase, isappdata(0, 'VisualStimJetBallRecorder'));
state = getappdata(0, 'JetBallTestIO');
verifyEqual(testCase, state.closed, 1);
end

function testNativeReadErrorIsReportedAndOtherSensorIsPreserved(testCase)
testCase.applyFixture(matlab.unittest.fixtures.PathFixture(fileparts(mfilename('fullpath'))));
folder = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
state = struct('nextHandle', 0, 'ports', {{}}, 'closed', [], 'failSecondOpen', false);
state.raw = {zeros(6,0,'uint8'), uint8([88; 2; 0; 89; 3; 0])};
state.readErrors = {'Buffer overrun', ''};
setappdata(0, 'JetBallTestIO', state);
cleanup = onCleanup(@() cleanTestIO()); %#ok<NASGU>
obj = JetBallRecorder(folder.Folder, @jetballtest.IOPort, @jetballtest.GetSecs);
objectCleanup = onCleanup(@() delete(obj)); %#ok<NASGU>
[~, devices] = exampleMapping();
obj.start('example.mat', devices);
obj.recordTTL(1, true, 100, 100.001, 'parallelPort-Win');
warnState = warning('off', 'JetBall:Incomplete');
warnCleanup = onCleanup(@() warning(warnState)); %#ok<NASGU>
data = obj.finish('run_returned');
verifyNotEmpty(testCase, data.quality.acquisitionErrors);
verifyEqual(testCase, data.sensors(1).acquisitionError, 'Buffer overrun');
verifyEqual(testCase, data.sensors(2).dy, int16(3));
state = getappdata(0, 'JetBallTestIO');
verifyEqual(testCase, sort(state.closed), [1 2]);
end

function testRecoveryAlsoSavesAnAlreadyFinalizedCapture(testCase)
testCase.applyFixture(matlab.unittest.fixtures.PathFixture(fileparts(mfilename('fullpath'))));
folder = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
state = struct('nextHandle', 0, 'ports', {{}}, 'closed', [], 'failSecondOpen', false);
state.raw = {uint8([88; 7; 0; 89; 3; 0]), zeros(6,0,'uint8')};
setappdata(0, 'JetBallTestIO', state);
cleanup = onCleanup(@() cleanTestIO()); %#ok<NASGU>
obj = JetBallRecorder(folder.Folder, @jetballtest.IOPort, @jetballtest.GetSecs);
objectCleanup = onCleanup(@() delete(obj)); %#ok<NASGU>
[~, devices] = exampleMapping();
target = fullfile(folder.Folder, 'capture.mat');
obj.start(target, devices);
obj.recordTTL(1, true, 100, 100.001, 'parallelPort-Win');
obj.finish('run_returned');
warnState = warning('off', 'JetBall:Recovery');
warnCleanup = onCleanup(@() warning(warnState)); %#ok<NASGU>
obj.saveRecovery(target);
saved = load([target '.ball-recovery.mat']);
verifyEqual(testCase, saved.BallData.sensors(1).dx, int16(7));
end

function [config, devices] = exampleMapping()
devices = struct('port', {'COM4', 'COM5'}, 'instanceId', {'DEVICE_A', 'DEVICE_B'}, ...
    'description', {'Sensor A', 'Sensor B'});
config = struct('bufferMinutes', 120, 'sensors', devices);
config.sensors(1).role = 'left';
config.sensors(2).role = 'right';
end

function cleanTestIO()
if isappdata(0, 'JetBallTestIO'), rmappdata(0, 'JetBallTestIO'); end
if isappdata(0, 'VisualStimJetBallRecorder'), rmappdata(0, 'VisualStimJetBallRecorder'); end
end
