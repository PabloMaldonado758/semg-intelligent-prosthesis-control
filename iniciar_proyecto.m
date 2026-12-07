function fig=iniciar_proyecto()
% Punto de entrada de ProyectoTitulacion en MATLAB.
root=fileparts(mfilename('fullpath'));
agent=fullfile(root,'agent-matlab');
addpath(agent,fullfile(agent,'acquisition'),fullfile(agent,'analysis'),'-begin');
% La primera vez detecta Python y la cache de DistilGPT-2 y las guarda en
% config_local.json; despues solo las lee. Para volver a detectar:
% project_paths('reset').
paths=project_paths();
setenv('HF_HOME',paths.hf_home);
environment=pyenv;
if environment.Status=="NotLoaded"
    if ~strcmpi(char(environment.Executable),paths.python)
        pyenv('Version',paths.python); % MATLAB lo recuerda entre sesiones
    end
elseif ~strcmpi(char(environment.Executable),paths.python)
    error('ProyectoTitulacion:PythonAnterior',...
        ['MATLAB ya cargo otro Python en esta sesion (%s). Reinicie MATLAB y ' ...
         'ejecute iniciar_proyecto antes de usar Python.'],char(environment.Executable));
end
fig=start_integrated_gui();
end
