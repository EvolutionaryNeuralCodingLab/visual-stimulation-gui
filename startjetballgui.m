function startjetballgui(varargin)
% Optional immediate launcher. Use setupjetballpaths for manual screen setup.
projectRoot = fileparts(mfilename('fullpath'));
cd(projectRoot);
addpath(projectRoot,'-begin');
preparejetballgui(projectRoot);
visualStimGUI(varargin{:});
end
