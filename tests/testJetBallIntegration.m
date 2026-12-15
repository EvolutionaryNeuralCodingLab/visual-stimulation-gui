function tests = testJetBallIntegration
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
root = fileparts(fileparts(mfilename('fullpath')));
previousPath = path;
addpath(root,fullfile(root,'tests'));
addpath(genpath(fullfile(root,'VStim')));
testCase.addTeardown(@() path(previousPath));
testCase.TestData.Root = root;
end

function testEveryProtocolClassLoadsAndInheritsRecordingData(testCase)
files = dir(fullfile(testCase.TestData.Root,'VStim','**','VS_*.m'));
verifyGreaterThanOrEqual(testCase,numel(files),43);
for k = 1:numel(files)
    [~,name] = fileparts(files(k).name);
    metadata = meta.class.fromName(name);
    assertNotEmpty(testCase,metadata,['Cannot load ' name]);
    verifyTrue(testCase,any(strcmp({metadata.PropertyList.Name},'ballData')),name);
    verifyTrue(testCase,any(strcmp({metadata.MethodList.Name},'collectBallData')),name);
end
end

function testSuccessfulRunSavesBothSensorsInsideMetadata(testCase)
[recorder,folder] = fixture(testCase);
protocol = jetballtest.Protocol;
target = fullfile(folder,'capture.mat');
[result,metadata] = recorder.runAndSave(protocol,target,true);
verifyEqual(testCase,result.RunCount,1);
saved = load(target);
verifyEqual(testCase,fieldnames(saved),{'VSMetaData'});
ball = saved.VSMetaData.allPropVal{strcmp(saved.VSMetaData.allPropName,'ballData')};
verifyEqual(testCase,ball.sensors(1).dx,int16(-8));
verifyEqual(testCase,ball.sensors(2).dy,int16(3));
verifyEqual(testCase,metadata.allPropVal{1},ball);
verifyFalse(testCase,recorder.IsRecording);
verifyFalse(testCase,recorder.hasUnsavedData());
verifyEmpty(testCase,JetBallRecorder.active());
end

function testReturnBeforeNormalEndStillFinalizesAndSaves(testCase)
[recorder,folder] = fixture(testCase);
protocol = jetballtest.Protocol;
protocol.ReturnEarly = true;
target = fullfile(folder,'early-return.mat');
recorder.runAndSave(protocol,target,true);
saved = load(target);
ball = saved.VSMetaData.allPropVal{1};
verifyEqual(testCase,ball.sensors(1).dx,int16(-8));
verifyFalse(testCase,recorder.IsRecording);
state = getappdata(0,'JetBallTestIO');
verifyEqual(testCase,state.closed,[1 2]);
end

function testStimulusErrorSavesPartialDataBeforeRethrowing(testCase)
[recorder,folder] = fixture(testCase);
protocol = jetballtest.Protocol;
protocol.Fail = true;
target = fullfile(folder,'failed-stimulus.mat');
verifyError(testCase,@() recorder.runAndSave(protocol,target,true),'JetBallTest:Stimulus');
saved = load(target);
ball = saved.VSMetaData.allPropVal{1};
verifyEqual(testCase,ball.outcome,'stimulus_error');
verifyEqual(testCase,ball.sensors(1).dx,int16(-8));
verifyFalse(testCase,recorder.IsRecording);
verifyEmpty(testCase,JetBallRecorder.active());
end

function testDisabledRecordingDoesNotQueryOrOpenSerialPorts(testCase)
[recorder,folder] = fixture(testCase);
protocol = jetballtest.Protocol;
protocol.ballData = struct('previousRun',true);
target = fullfile(folder,'no-ball.mat');
recorder.runAndSave(protocol,target,false);
saved = load(target);
verifyEmpty(testCase,saved.VSMetaData.allPropVal{1});
state = getappdata(0,'JetBallTestIO');
verifyEqual(testCase,state.nextHandle,0);
verifyFalse(testCase,isfield(state,'inventoryCalls'));
verifyEqual(testCase,protocol.RunCount,1);
end

function testAcquisitionFailurePreventsStimulusStart(testCase)
[recorder,folder] = fixture(testCase);
state = getappdata(0,'JetBallTestIO');
state.failSecondOpen = true;
setappdata(0,'JetBallTestIO',state);
protocol = jetballtest.Protocol;
verifyError(testCase,@() recorder.runAndSave(protocol,fullfile(folder,'failed.mat'),true), ...
    'JetBallTest:Open');
verifyEqual(testCase,protocol.RunCount,0);
verifyFalse(testCase,recorder.IsRecording);
end

function testPacketAcrossCollectionsRetainsNativeReceiveTimestamp(testCase)
[recorder,~] = fixture(testCase);
state = getappdata(0,'JetBallTestIO');
state.raw = {uint8([1;2;3;88;248;255]),zeros(6,0,'uint8')};
setappdata(0,'JetBallTestIO',state);
recorder.start('split.mat');
recorder.collect();
state = getappdata(0,'JetBallTestIO');
state.raw{1} = uint8([89;1;0;4;5;6]);
setappdata(0,'JetBallTestIO',state);
recorder.recordTTL(1,true,100,100.001,'parallelPort-Win');
ball = recorder.finish('run_returned');
verifyEqual(testCase,ball.sensors(1).dx,int16(-8));
verifyEqual(testCase,ball.sensors(1).dy,int16(1));
verifyEqual(testCase,ball.sensors(1).tGetSecs,101.002,'AbsTol',1e-10);
verifyEqual(testCase,size(ball.sensors(1).rawChunks),[6 2]);
verifyEqual(testCase,ball.sensors(1).discardedBytes,3);
end

function testContinuingArrivalsDoNotMakeCollectionUnbounded(testCase)
[recorder,~] = fixture(testCase);
state = getappdata(0,'JetBallTestIO');
state.incomingOnRead = {state.raw{1},state.raw{2}};
setappdata(0,'JetBallTestIO',state);
recorder.start('streaming.mat');
recorder.collect();
state = getappdata(0,'JetBallTestIO');
verifyEqual(testCase,state.readCounts,[1 1]);
verifyEqual(testCase,size(state.raw{1}),[6 1]);
recorder.recordTTL(1,true,100,100.001,'parallelPort-Win');
ball = recorder.finish('run_returned');
verifyEqual(testCase,numel(ball.sensors(1).dx),2);
state = getappdata(0,'JetBallTestIO');
verifyEqual(testCase,state.closed,[1 2]);
end

function testReceiveSettingsMatchBinarySensorProtocol(testCase)
[recorder,~] = fixture(testCase);
recorder.start('settings.mat');
state = getappdata(0,'JetBallTestIO');
verifyTrue(testCase,contains(state.openSettings{1},'BaudRate=57600'));
verifyTrue(testCase,contains(state.openSettings{1},'DataBits=8 Parity=None StopBits=1'));
verifyTrue(testCase,contains(state.openSettings{1},'ReadFilterFlags=0'));
verifyTrue(testCase,contains(state.openSettings{1},'FlowControl=None'));
recorder.recordTTL(1,true,100,100.001,'parallelPort-Win');
recorder.finish('run_returned');
end

function testRealPortInventoryReturnsAConsistentStructure(testCase)
[devices,info] = JetBallRecorder.listPorts();
verifyTrue(testCase,isstruct(devices));
verifyTrue(testCase,all(isfield(devices,{'port','instanceId','description'})));
if ispc
    verifyEqual(testCase,info.source,'windows-wmi',info.message);
end
end

function [recorder,folder] = fixture(testCase)
temp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
folder = temp.Folder;
state = struct('nextHandle',0,'ports',{{}},'closed',[],'failSecondOpen',false);
state.raw = {uint8([88;248;255;89;1;0]),uint8([88;2;0;89;3;0])};
setappdata(0,'JetBallTestIO',state);
testCase.addTeardown(@() cleanupState());
recorder = JetBallRecorder(folder,@jetballtest.IOPort,@jetballtest.GetSecs,@jetballtest.Inventory);
testCase.addTeardown(@() delete(recorder));
end

function cleanupState()
if isappdata(0,'JetBallTestIO'), rmappdata(0,'JetBallTestIO'); end
if isappdata(0,'VisualStimJetBallRecorder'), rmappdata(0,'VisualStimJetBallRecorder'); end
end
