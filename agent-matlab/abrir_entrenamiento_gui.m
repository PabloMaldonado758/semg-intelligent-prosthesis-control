function abrir_entrenamiento_gui()
% Abre la GUI de Python para preparar, lanzar y revisar el entrenamiento
% Time-LLM con n participantes (python/gui_entrenamiento.py).
% La ventana es independiente: MATLAB queda libre mientras se entrena.
here = fileparts(mfilename('fullpath'));
gui = fullfile(here,'python','gui_entrenamiento.py');
paths = project_paths();
python = paths.python;
windowed = fullfile(fileparts(python),'pythonw.exe');
if ispc && isfile(windowed), python = windowed; end   % sin ventana de consola
setenv('HF_HOME',paths.hf_home);
setenv('TIME_LLM_HF_HOME',paths.hf_home);
setenv('TIME_LLM_PYTHON',paths.python);
if ispc
    status = system(sprintf('start "" "%s" "%s"',python,gui));
else
    status = system(sprintf('"%s" "%s" &',python,gui));
end
if status ~= 0
    error('Entrenamiento:GUI','No se pudo abrir la GUI de entrenamiento con %s.',python);
end
fprintf('GUI de entrenamiento abierta en una ventana aparte.\n');
end
