function startjetballgui(varargin)
% Open this project copy; visualStimGUI checks paths before opening its window.
projectRoot = fileparts(mfilename('fullpath'));
cd(projectRoot);
addpath(projectRoot,'-begin');
visualStimGUI(varargin{:});
end
