function fig = iniciar_captura()
% Aplicacion independiente de captura. No carga Python, LLM ni simulador.
root=fileparts(mfilename('fullpath'));
agent=fullfile(root,'agent-matlab');
addpath(agent,fullfile(agent,'acquisition'),'-begin');
fig=start_dataset_capture();
end
