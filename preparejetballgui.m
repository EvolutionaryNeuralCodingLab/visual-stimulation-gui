function report = preparejetballgui(projectRoot)
% Select one project copy and refresh its class definitions before opening PTB.
% No display settings, user workspace variables, or saved paths are changed.
if nargin < 1, projectRoot = fileparts(mfilename('fullpath')); end
assert(isfolder(projectRoot) && isfile(fullfile(projectRoot,'visualStimGUI.m')), ...
    'JetBall:ProjectFolder','Select the project folder containing visualStimGUI.m.');
if ~isempty(findall(0,'Type','figure','Name','Visual Stimulation GUI')) || ...
        ~isempty(findall(0,'Type','figure','Tag','VisualStimGUI'))
    error('JetBall:GUIAlreadyOpen', ...
        'Close the visual stimulation GUI before switching or restarting its project version.');
end
if isappdata(0,'VisualStimJetBallRecorder')
    error('JetBall:Busy','Finish and save the active JetBall recording before switching versions.');
end

candidateRoots = {};
files = which('visualStimGUI','-all');
if ischar(files), files = cellstr(files); end
for k = 1:numel(files), candidateRoots{end+1} = fileparts(files{k}); end %#ok<AGROW>
files = which('VStim','-all');
if ischar(files), files = cellstr(files); end
for k = 1:numel(files), candidateRoots{end+1} = fileparts(fileparts(files{k})); end %#ok<AGROW>
candidateRoots = unique(candidateRoots,'stable');
entries = strsplit(path,pathsep);
remove = false(size(entries));
removedRoots = {};
for k = 1:numel(candidateRoots)
    other = candidateRoots{k};
    if samePath(other,projectRoot) || ...
            ~isfile(fullfile(other,'visualStimGUI.m')) || ...
            ~isfile(fullfile(other,'VStim','VStim.m'))
        continue;
    end
    for j = 1:numel(entries)
        entry = normalizePath(entries{j});
        root = normalizePath(other);
        remove(j) = remove(j) || strcmp(entry,root) || startsWith(entry,[root '/']);
    end
    removedRoots{end+1} = other; %#ok<AGROW>
end
if any(remove), rmpath(entries{remove}); end
cd(projectRoot);
sourcePaths = {projectRoot};
for folder = {'VStim','accessories','io64'}
    sourcePaths = [sourcePaths strsplit(genpath(fullfile(projectRoot,folder{1})),pathsep)]; %#ok<AGROW>
end
sourcePaths(cellfun(@isempty,sourcePaths)) = [];
addpath(sourcePaths{:},'-begin');

% Before R2024b, classes in ordinary path folders need an explicit refresh
% when switching between definitions. Clear only project classes, never all.
protocols = dir(fullfile(projectRoot,'VStim','**','VS_*.m'));
names = cell(1,numel(protocols)+1);
for k = 1:numel(protocols), [~,names{k}] = fileparts(protocols(k).name); end
names{end} = 'VStim';
clear(names{:});
rehash;

baseFile = which('VStim');
movieFile = which('VS_movie');
assert(samePath(baseFile,fullfile(projectRoot,'VStim','VStim.m')) && ...
    samePath(movieFile,fullfile(projectRoot,'VStim','SheinIdelsonStims','VS_movie.m')), ...
    'JetBall:MixedProjectVersions','MATLAB is still resolving stimulus files from another project copy.');
base = meta.class.fromName('VStim');
movie = meta.class.fromName('VS_movie');
assert(~isempty(base) && ~isempty(movie) && ...
    any(strcmp({base.PropertyList.Name},'ballData')) && ...
    any(strcmp({movie.PropertyList.Name},'ballData')) && ...
    any(strcmp({base.MethodList.Name},'collectBallData')), ...
    'JetBall:StaleClasses', ...
    'An older stimulus class is still in memory. Close MATLAB, reopen R2022a, and run setupjetballpaths from this project.');
report = struct('projectRoot',projectRoot,'removedProjectRoots',{removedRoots}, ...
    'baseClassFile',baseFile,'movieFile',movieFile,'hasBallData',true);
fprintf('Visual stimulation project: %s\nMovie class: %s\n',projectRoot,movieFile);
end

function tf = samePath(a,b)
tf = strcmp(normalizePath(a),normalizePath(b));
end

function value = normalizePath(value)
value = strrep(char(value),'\','/');
value = regexprep(value,'/+$','');
if ispc, value = lower(value); end
end
