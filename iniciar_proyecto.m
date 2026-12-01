function fig=iniciar_proyecto()
% Punto de entrada de ProyectoTitulacion en MATLAB.
root=fileparts(mfilename('fullpath'));
agent=fullfile(root,'agent-matlab');
addpath(agent,fullfile(agent,'acquisition'),fullfile(agent,'analysis'),'-begin');
expectedPython=project_python();
environment=pyenv;
if environment.Status~="NotLoaded" && ...
        ~strcmpi(char(environment.Executable),expectedPython)
    error('ProyectoTitulacion:PythonAnterior',...
        ['MATLAB ya cargo otro entorno Python. Reinicie MATLAB y ejecute ' ...
         'iniciar_proyecto desde ProyectoTitulacion.']);
end
fig=start_integrated_gui();
end
