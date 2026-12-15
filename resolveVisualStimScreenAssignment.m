function [assignment,guiIndex,stimulusIndex,changed] = resolveVisualStimScreenAssignment(assignment,nScreens)
% Validate display roles before using them to index available screen rectangles.
validateattributes(nScreens,{'numeric'},{'scalar','integer','nonnegative'});
assert(nScreens > 0,'VisualStim:NoScreens','Psychtoolbox did not find an available screen.');
assert(isnumeric(assignment) && isvector(assignment) && ~isempty(assignment) && ...
    all(ismember(assignment,[1 2 3])),'VisualStim:ScreenAssignment', ...
    'Screen roles must be 1 (unused), 2 (GUI), or 3 (stimulus).');
original = assignment(:)';
assignment = original;
if numel(assignment) > nScreens
    assignment = ones(1,nScreens);
    assignment(1) = 3;
    if nScreens >= 2, assignment(2) = 2; end
elseif numel(assignment) < nScreens
    assignment(end+1:nScreens) = 1;
end
guiIndices = find(assignment == 2);
if isempty(guiIndices)
    guiIndex = 1;
else
    guiIndex = guiIndices(1);
    assignment(guiIndices(2:end)) = 1;
end
stimulusIndex = find(assignment == 3,1,'first');
assert(~isempty(stimulusIndex),'VisualStim:NoStimScreen', ...
    'No screen is assigned to visual stimulation. Set one screen role to 3 in GUIConfig.txt.');
changed = ~isequal(original,assignment);
end
