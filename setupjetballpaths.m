% Run before configuring screens in MATLAB R2022a, then call visualStimGUI.
% This script prepares project paths and classes without opening the GUI,
% calling Screen/PsychTweak, changing display preferences, or sending TTL.
jetballSetupProjectRoot = fileparts(mfilename('fullpath'));
addpath(jetballSetupProjectRoot,'-begin');
preparejetballgui(jetballSetupProjectRoot);
clear jetballSetupProjectRoot;
disp('Project paths are ready. Configure your screens, then run visualStimGUI.');
