function tests = testScreenAssignment
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
root = fileparts(fileparts(mfilename('fullpath')));
testCase.applyFixture(matlab.unittest.fixtures.PathFixture(root));
end

function testThreeScreenDefaultWithOnlyOneAvailableDisplay(testCase)
[roles,gui,stim,changed] = resolveVisualStimScreenAssignment([3 2 3],1);
verifyEqual(testCase,roles,3);
verifyEqual(testCase,gui,1);
verifyEqual(testCase,stim,1);
verifyTrue(testCase,changed);
end

function testValidSetupKeepsItsStimulusAndGUIAssignments(testCase)
[roles,gui,stim,changed] = resolveVisualStimScreenAssignment([1 2 3],3);
verifyEqual(testCase,roles,[1 2 3]);
verifyEqual(testCase,gui,2);
verifyEqual(testCase,stim,3);
verifyFalse(testCase,changed);
end

function testTwoPhysicalDisplaysKeepTheConfiguredRoles(testCase)
[roles,gui,stim,changed] = resolveVisualStimScreenAssignment([2 3],2);
verifyEqual(testCase,roles,[2 3]);
verifyEqual(testCase,gui,1);
verifyEqual(testCase,stim,2);
verifyFalse(testCase,changed);
end

function testUnconfiguredExtraDisplaysAreUnused(testCase)
[roles,gui,stim,changed] = resolveVisualStimScreenAssignment([3 2],4);
verifyEqual(testCase,roles,[3 2 1 1]);
verifyEqual(testCase,gui,2);
verifyEqual(testCase,stim,1);
verifyTrue(testCase,changed);
end

function testGUIIndexIsAlwaysScalarWhenSeveralAreConfigured(testCase)
[roles,gui,stim] = resolveVisualStimScreenAssignment([2 2 3],3);
verifyEqual(testCase,roles,[2 1 3]);
verifyEqual(testCase,gui,1);
verifyEqual(testCase,stim,3);
end

function testMissingStimulusDisplayIsReportedClearly(testCase)
verifyError(testCase,@() resolveVisualStimScreenAssignment([2 1],2), ...
    'VisualStim:NoStimScreen');
end

function testMissingDisplayIsReportedClearly(testCase)
verifyError(testCase,@() resolveVisualStimScreenAssignment([3 2 3],0), ...
    'VisualStim:NoScreens');
end

function testInvalidRoleIsRejected(testCase)
verifyError(testCase,@() resolveVisualStimScreenAssignment([3 4],2), ...
    'VisualStim:ScreenAssignment');
end
