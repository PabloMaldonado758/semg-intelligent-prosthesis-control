function executable = project_python()
% Selecciona el entorno local compatible con la version de MATLAB.
override=strtrim(getenv('ATIM_PYTHON'));
if ~isempty(override)
    assert(isfile(override),'ATIM_PYTHON no existe: %s',override);
    executable=override;
    return
end
root = fileparts(fileparts(mfilename('fullpath')));
if isfolder(fullfile(root,'.venv-matlab')) || verLessThan('matlab','9.15')
    environment = '.venv-matlab'; % Entorno local Python 3.10
else
    environment = '.venv-time-llm'; % Python 3.11
end
executable = fullfile(root,environment,'Scripts','python.exe');
assert(isfile(executable),'Falta el entorno Python local: %s',executable);
end
