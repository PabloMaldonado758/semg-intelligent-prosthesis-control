function fig = start_dataset_capture()
% Abre la interfaz de captura manual desde agent-matlab.
addpath(fullfile(fileparts(mfilename('fullpath')),'acquisition'));
fig = dataset_gui();
end
