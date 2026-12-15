function tests = testProjectVersion
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
root = fileparts(fileparts(mfilename('fullpath')));
testCase.TestData.Root = root;
testCase.applyFixture(matlab.unittest.fixtures.PathFixture(root));
end

function testPreparationSelectsThisCopyAndPreservesWorkspaceData(testCase)
oldPath = path;
oldFolder = pwd;
testCase.addTeardown(@() path(oldPath));
testCase.addTeardown(@() cd(oldFolder));
sentinel = magic(3);
report = preparejetballgui(testCase.TestData.Root);
verifyTrue(testCase,report.hasBallData);
verifyEqual(testCase,report.baseClassFile,fullfile(testCase.TestData.Root,'VStim','VStim.m'));
verifyEqual(testCase,sentinel,magic(3));
end

function testOldClassDefinitionsAreReplacedWithoutOpeningScreens(testCase)
temp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
oldRoot = fullfile(temp.Folder,'old-project');
mkdir(fullfile(oldRoot,'VStim','SheinIdelsonStims'));
writeText(fullfile(oldRoot,'visualStimGUI.m'),'function visualStimGUI; end');
writeText(fullfile(oldRoot,'VStim','VStim.m'),'classdef VStim < handle; properties; oldOnly = 1; end; end');
writeText(fullfile(oldRoot,'VStim','SheinIdelsonStims','VS_movie.m'),'classdef VS_movie < VStim; end');
oldPath = path;
oldFolder = pwd;
testCase.addTeardown(@() path(oldPath));
testCase.addTeardown(@() cd(oldFolder));
addpath(genpath(oldRoot),'-begin');
clear VS_movie VStim;
metadata = meta.class.fromName('VS_movie');
assertFalse(testCase,any(strcmp({metadata.PropertyList.Name},'ballData')));
clear metadata;
report = preparejetballgui(testCase.TestData.Root);
verifyTrue(testCase,report.hasBallData);
verifyTrue(testCase,any(strcmp(report.removedProjectRoots,oldRoot)));
verifyFalse(testCase,contains(path,[oldRoot filesep 'VStim']));
end

function testAnOpenGUIIsNotDiscardedDuringVersionSwitch(testCase)
figureHandle = figure('Visible','off','Name','Visual Stimulation GUI');
testCase.addTeardown(@() delete(figureHandle));
oldPath = path;
verifyError(testCase,@() preparejetballgui(testCase.TestData.Root),'JetBall:GUIAlreadyOpen');
verifyEqual(testCase,path,oldPath);
verifyTrue(testCase,isgraphics(figureHandle));
end

function testManualSetupFromAnotherFolderDoesNotTouchScreens(testCase)
temp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
writeText(fullfile(temp.Folder,'Screen.m'), ...
    'function varargout=Screen(varargin); error(''Test:ScreenTouched'',''Screen was called during path setup.''); end');
writeText(fullfile(temp.Folder,'PsychTweak.m'), ...
    'function PsychTweak(varargin); error(''Test:ScreenTouched'',''PsychTweak was called during path setup.''); end');
oldPath = path;
oldFolder = pwd;
testCase.addTeardown(@() path(oldPath));
testCase.addTeardown(@() cd(oldFolder));
addpath(temp.Folder,'-begin');
cd(temp.Folder);
sentinel = magic(3);
figuresBefore = findall(0,'Type','figure');
run(fullfile(testCase.TestData.Root,'setupjetballpaths.m'));
verifyEqual(testCase,sentinel,magic(3));
verifyEqual(testCase,which('visualStimGUI'),fullfile(testCase.TestData.Root,'visualStimGUI.m'));
verifyEqual(testCase,which('Screen'),fullfile(temp.Folder,'Screen.m'));
verifyEqual(testCase,findall(0,'Type','figure'),figuresBefore);
end

function writeText(file,value)
fid = fopen(file,'w');
assert(fid >= 0);
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',value);
end
