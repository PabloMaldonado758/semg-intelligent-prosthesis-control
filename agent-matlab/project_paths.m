function paths = project_paths(action)
% Rutas locales de Python y de la cache de Hugging Face (DistilGPT-2).
%
%   p = project_paths();          % p.python, p.hf_home
%   m = project_paths('myo');     % m.sdk_root, m.mex_file (Myo SDK y MyoMex)
%   project_paths('reset');       % olvida las rutas guardadas y vuelve a detectar
%
% La primera vez busca automaticamente un Python con torch y transformers y
% una cache que contenga distilgpt2. Guarda el resultado en config_local.json
% (raiz del repositorio, ignorado por Git); las sesiones siguientes solo lo leen.
% Las variables TIME_LLM_PYTHON y TIME_LLM_HF_HOME, si existen, tienen prioridad.
persistent cached
root = fileparts(fileparts(mfilename('fullpath')));
configFile = fullfile(root,'config_local.json');
if nargin>0 && strcmpi(action,'reset')
    cached = [];
    if isfile(configFile), delete(configFile); end
    fprintf('Rutas locales olvidadas. Se detectaran de nuevo en el proximo uso.\n');
    if nargout==0, clear paths; return; end
end
if nargin>0 && strcmpi(action,'myo')
    paths = myo_paths(root,configFile); return
end
if ~isempty(cached) && isfile(cached.python) && is_hf_cache(cached.hf_home)
    paths = cached; return
end
saved = read_config(configFile);
python = first_text(getenv('TIME_LLM_PYTHON'));
hfHome = first_text(getenv('TIME_LLM_HF_HOME'));
if isempty(python) && ~isempty(saved.python) && isfile(saved.python), python = saved.python; end
if isempty(hfHome) && ~isempty(saved.hf_home) && is_hf_cache(saved.hf_home), hfHome = saved.hf_home; end
changed = false;
if isempty(python) || ~isfile(python)
    python = find_python(root); changed = true;
end
if isempty(hfHome) || ~is_hf_cache(hfHome)
    hfHome = find_hf_cache(root,python); changed = true;
end
paths = struct('python',python,'hf_home',hfHome);
if changed && isempty(getenv('TIME_LLM_PYTHON')) && isempty(getenv('TIME_LLM_HF_HOME'))
    write_config(configFile,paths);
end
cached = paths;
end

% --------------------------------------------------------- Myo SDK/MyoMex
function paths = myo_paths(root,configFile)
raw = read_raw(configFile);
sdk = '';
if isfield(raw,'myo_sdk') && is_myo_sdk(raw.myo_sdk), sdk = char(raw.myo_sdk); end
local = fullfile(root,'vendor','myo-sdk-win-0.9.0');
if isempty(sdk) && is_myo_sdk(local), sdk = local; end
anchors = install_anchors(root,raw);
if isempty(sdk)
    fprintf('Buscando el Myo SDK (solo la primera vez)...\n');
    candidates = {first_text(getenv('MYO_SDK_ROOT'))};
    for drive = {'C:','D:'}
        candidates = [candidates, glob_dirs(fullfile([drive{1} filesep],'myo-sdk*'))]; %#ok<AGROW>
    end
    home = first_text(getenv('USERPROFILE'));
    if ~isempty(home)
        candidates = [candidates, glob_dirs(fullfile(home,'myo-sdk*')), ...
            glob_dirs(fullfile(home,'Downloads','myo-sdk*')), ...
            glob_dirs(fullfile(home,'Documents','myo-sdk*'))];
    end
    for k = 1:numel(anchors)
        candidates = [candidates, glob_dirs(fullfile(anchors{k},'vendor','myo-sdk*')), ...
            glob_dirs(fullfile(anchors{k},'*','vendor','myo-sdk*')), ...
            glob_dirs(fullfile(anchors{k},'myo-sdk*'))]; %#ok<AGROW>
    end
    candidates = [candidates, env_values_matching(@is_myo_sdk)];
    candidates = unique_paths(candidates);
    for k = 1:numel(candidates)
        if is_myo_sdk(candidates{k}), sdk = candidates{k}; break; end
    end
    if isempty(sdk), sdk = ask_myo_sdk(); end
    fprintf('  Myo SDK: %s\n', sdk);
    raw.myo_sdk = sdk; write_raw(configFile,raw);
end
% MEX compilado de MyoMex: primero el del repositorio, despues uno existente
% en la instalacion original (se copia una vez; *.mex* esta fuera de Git).
mexName = ['myo_mex.' mexext];
mexFile = fullfile(root,'vendor','MyoMex','MyoMex','myo_mex',mexName);
if ~isfile(mexFile)
    for k = 1:numel(anchors)
        hits = [dir(fullfile(anchors{k},'vendor','MyoMex','MyoMex','myo_mex',mexName)); ...
            dir(fullfile(anchors{k},'*','vendor','MyoMex','MyoMex','myo_mex',mexName))];
        if ~isempty(hits)
            source = fullfile(hits(1).folder,hits(1).name);
            try
                copyfile(source,mexFile);
                fprintf('  MEX de MyoMex copiado desde %s\n', source);
            catch err
                warning('ProyectoTitulacion:MyoMex','No se pudo copiar %s: %s',source,err.message);
                mexFile = source;
            end
            break
        end
    end
end
if ~isfile(mexFile), mexFile = ''; end
paths = struct('sdk_root',sdk,'mex_file',mexFile);
end

function anchors = install_anchors(root,raw)
% Carpetas donde puede estar una instalacion anterior del proyecto.
anchors = parent_folders(root,3);
if isfield(raw,'python') && ~isempty(raw.python)
    anchors = [parent_folders(fileparts(char(raw.python)),5), anchors];
end
anchors = unique_paths(anchors);
end

function list = glob_dirs(pattern)
list = {};
items = dir(pattern);
for k = 1:numel(items)
    if items(k).isdir && ~any(strcmp(items(k).name,{'.','..'}))
        list{end+1} = fullfile(items(k).folder,items(k).name); %#ok<AGROW>
    end
end
end

function ok = is_myo_sdk(folder)
folder = first_text(folder);
ok = ~isempty(folder) && isfile(fullfile(folder,'bin','myo64.dll'));
end

function sdk = ask_myo_sdk()
message = ['No se encontro el Myo SDK (carpeta con bin\myo64.dll, p. ej. myo-sdk-win-0.9.0). ' ...
    'Seleccione esa carpeta.'];
if ~usejava('desktop')
    error('ProyectoTitulacion:SinMyoSdk',['%s Tambien puede copiarla en ' ...
        'vendor\\myo-sdk-win-0.9.0 o definir MYO_SDK_ROOT.'],message);
end
uiwait(msgbox(message,'Configurar Myo SDK','modal'));
folder = uigetdir('','Seleccione la carpeta del Myo SDK');
if isequal(folder,0), error('ProyectoTitulacion:SinMyoSdk','Configuracion del Myo SDK cancelada.'); end
if ~is_myo_sdk(folder)
    inner = glob_dirs(fullfile(folder,'myo-sdk*'));
    if ~isempty(inner) && is_myo_sdk(inner{1}), folder = inner{1}; end
end
if ~is_myo_sdk(folder)
    error('ProyectoTitulacion:SinMyoSdk','La carpeta no contiene bin\\myo64.dll: %s',folder);
end
sdk = folder;
end

% ---------------------------------------------------------------- Python
function python = find_python(root)
fprintf('Buscando un Python con torch y transformers (solo la primera vez)...\n');
candidates = {};
for name = {'.venv-time-llm','.venv-matlab','.venv'}
    candidates{end+1} = venv_python(fullfile(root,name{1})); %#ok<AGROW>
end
candidates = [candidates, pyenv_python(), env_values_matching(@is_python_path)];
for parent = parent_folders(root,3)
    candidates = [candidates, glob_files(fullfile(parent{1},'.venv*')), ...
        glob_files(fullfile(parent{1},'*','.venv*'))]; %#ok<AGROW>
end
candidates = [candidates, launcher_pythons()];
candidates = unique_paths(candidates);
for k = 1:numel(candidates)
    if has_ml_stack(candidates{k})
        python = candidates{k};
        fprintf('  Python encontrado: %s\n', python);
        return
    end
end
python = ask_python();
end

function exe = venv_python(folder)
if ispc, exe = fullfile(folder,'Scripts','python.exe');
else, exe = fullfile(folder,'bin','python'); end
end

function list = glob_files(pattern)
% pattern apunta a carpetas de entorno virtual; devuelve sus ejecutables.
list = {};
items = dir(pattern);
for k = 1:numel(items)
    if items(k).isdir
        exe = venv_python(fullfile(items(k).folder,items(k).name));
        if isfile(exe), list{end+1} = exe; end %#ok<AGROW>
    end
end
end

function list = pyenv_python()
% MATLAB recuerda entre sesiones el ultimo Python configurado con pyenv.
list = {};
try
    exe = char(pyenv().Executable);
    if ~isempty(exe) && isfile(exe), list = {exe}; end
catch
end
end

function list = launcher_pythons()
list = {};
if ~ispc, return; end
for version = {'3.11','3.10','3.9'}
    [status,out] = system(['py -' version{1} ' -c "import sys; print(sys.executable)"']);
    exe = last_line(out);
    if status==0 && isfile(exe), list{end+1} = exe; end %#ok<AGROW>
end
[status,out] = system('where python');
if status==0
    lines = splitlines(strtrim(out));
    for k = 1:numel(lines)
        exe = strtrim(lines{k});
        if isfile(exe) && ~contains(lower(exe),'windowsapps'), list{end+1} = exe; end %#ok<AGROW>
    end
end
end

function ok = has_ml_stack(exe)
ok = false;
if isempty(exe) || ~isfile(exe), return; end
code = 'import torch, transformers, numpy; print(42)';
if ispc
    command = ['call "' exe '" -c "' code '"']; % "call" conserva las comillas en cmd.exe
else
    command = ['"' exe '" -c "' code '"'];
end
[status,out] = system(command);
ok = status==0 && strcmp(last_line(out),'42');
end

function ok = is_python_path(value)
[~,name,ext] = fileparts(value);
ok = any(strcmpi([name ext],{'python.exe','python','python3'})) && isfile(value);
end

function python = ask_python()
message = ['No se encontro un Python con torch y transformers. ' ...
    'Seleccione el python.exe del entorno usado para el clasificador Time-LLM.'];
if ~usejava('desktop')
    error('ProyectoTitulacion:SinPython',['%s Tambien puede definir TIME_LLM_PYTHON ' ...
        'o crear .venv-time-llm en la raiz del repositorio.'],message);
end
uiwait(msgbox(message,'Configurar Python','modal'));
[file,folder] = uigetfile({'python*.exe;python*','Python'},'Seleccione python.exe');
if isequal(file,0), error('ProyectoTitulacion:SinPython','Configuracion de Python cancelada.'); end
python = fullfile(folder,file);
if ~has_ml_stack(python)
    error('ProyectoTitulacion:SinPython',...
        'El Python seleccionado no importa torch y transformers: %s',python);
end
end

% ------------------------------------------------------ Hugging Face cache
function hfHome = find_hf_cache(root,python)
candidates = {fullfile(root,'models','hf_cache'), first_text(getenv('HF_HOME'))};
candidates = [candidates, env_values_matching(@is_hf_cache)];
for parent = parent_folders(fileparts(python),5)
    candidates = [candidates, {fullfile(parent{1},'models','hf_cache'), ...
        fullfile(parent{1},'hf_cache')}]; %#ok<AGROW>
end
for parent = parent_folders(root,3)
    items = dir(fullfile(parent{1},'*','models','hf_cache'));
    for k = 1:numel(items)
        candidates{end+1} = items(k).folder; %#ok<AGROW>
    end
end
home = first_text(getenv('USERPROFILE'));
if isempty(home), home = first_text(getenv('HOME')); end
if ~isempty(home), candidates{end+1} = fullfile(home,'.cache','huggingface'); end
candidates = unique_paths(candidates);
for k = 1:numel(candidates)
    if is_hf_cache(candidates{k})
        hfHome = candidates{k};
        fprintf('  Cache de DistilGPT-2 encontrada: %s\n', hfHome);
        return
    end
end
hfHome = ask_hf_cache();
end

function ok = is_hf_cache(folder)
ok = ~isempty(folder) && isfolder(folder) && ...
    (isfolder(fullfile(folder,'hub','models--distilgpt2')) || ...
     isfolder(fullfile(folder,'models--distilgpt2')));
end

function hfHome = ask_hf_cache()
message = ['No se encontro la cache de DistilGPT-2 (carpeta con hub\models--distilgpt2). ' ...
    'Seleccione la carpeta hf_cache del proyecto original.'];
if ~usejava('desktop')
    error('ProyectoTitulacion:SinCache',['%s Tambien puede definir TIME_LLM_HF_HOME ' ...
        'o copiarla en models\\hf_cache.'],message);
end
uiwait(msgbox(message,'Configurar cache del modelo','modal'));
folder = uigetdir('','Seleccione la carpeta hf_cache');
if isequal(folder,0), error('ProyectoTitulacion:SinCache','Configuracion de cache cancelada.'); end
if ~is_hf_cache(folder) && is_hf_cache(fullfile(folder,'hf_cache'))
    folder = fullfile(folder,'hf_cache');
end
if ~is_hf_cache(folder)
    error('ProyectoTitulacion:SinCache','La carpeta no contiene models--distilgpt2: %s',folder);
end
hfHome = folder;
end

% ------------------------------------------------------------- Utilidades
function list = env_values_matching(test)
% Revisa los valores de todas las variables de entorno (p. ej. rutas
% configuradas para versiones anteriores del proyecto).
list = {};
try
    allVariables = getenv();
    if isa(allVariables,'dictionary'), allVariables = values(allVariables); end
    envValues = cellstr(string(allVariables));
catch
    return
end
for k = 1:numel(envValues)
    value = strtrim(envValues{k});
    if isempty(value) || numel(value)>400 || contains(value,pathsep), continue; end
    try
        if test(value), list{end+1} = value; end %#ok<AGROW>
    catch
    end
end
end

function list = parent_folders(folder,levels)
list = {};
current = folder;
for k = 1:levels
    parent = fileparts(current);
    if isempty(parent) || strcmp(parent,current), break; end
    list{end+1} = parent; %#ok<AGROW>
    current = parent;
end
end

function list = unique_paths(list)
list = list(~cellfun(@isempty,list));
[~,index] = unique(lower(list),'stable');
list = list(index);
end

function value = first_text(value)
value = strtrim(char(value));
end

function line = last_line(text)
lines = splitlines(strtrim(char(text)));
line = strtrim(lines{end});
end

function saved = read_config(file)
saved = struct('python','','hf_home','');
if ~isfile(file), return; end
try
    data = jsondecode(fileread(file));
    if isfield(data,'python'), saved.python = char(data.python); end
    if isfield(data,'hf_home'), saved.hf_home = char(data.hf_home); end
catch
    warning('ProyectoTitulacion:ConfigLocal','No se pudo leer %s; se detectara de nuevo.',file);
end
end

function raw = read_raw(file)
raw = struct();
if ~isfile(file), return; end
try
    raw = jsondecode(fileread(file));
catch
end
end

function write_config(file,paths)
data = read_raw(file);
data.python = paths.python; data.hf_home = paths.hf_home;
write_raw(file,data);
end

function write_raw(file,data)
data.nota = 'Generado por project_paths. Para volver a detectar: project_paths(''reset'').';
try
    fid = fopen(file,'w','n','UTF-8');
    fwrite(fid,jsonencode(data,'PrettyPrint',true),'char');
    fclose(fid);
    fprintf('  Rutas guardadas en %s\n', file);
catch err
    warning('ProyectoTitulacion:ConfigLocal','No se pudo guardar %s: %s',file,err.message);
end
end
