function setup_myo_mex(c)
% Configura rutas del Myo SDK y de MyoMex; compila MyoMex solo si no hay MEX.
% Si el SDK o el MEX no estan en vendor/, project_paths('myo') los busca una
% vez (instalacion original del proyecto, C:\myo-sdk*, carpeta personal),
% copia el MEX existente y recuerda la ruta del SDK en config_local.json.
if nargin==0, c=dataset_config(); end
vendor = fullfile(c.myo_mex_root,'MyoMex');
addpath(vendor,fullfile(vendor,'myo_mex'));
dll = @(root) fullfile(root,'bin','myo64.dll');
if ~isfile(dll(c.sdk_root)) || exist('myo_mex','file')~=3
    myo = project_paths('myo');
    if ~isfile(dll(c.sdk_root)), c.sdk_root = myo.sdk_root; end
    if ~isempty(myo.mex_file)
        addpath(fileparts(myo.mex_file),'-begin');
        rehash path;
    end
end
assert(isfile(dll(c.sdk_root)),'Falta myo64.dll en %s.',fullfile(c.sdk_root,'bin'));
binFolder = fullfile(c.sdk_root,'bin');
if ~contains(lower(getenv('PATH')),lower(binFolder))
    setenv('PATH',[binFolder pathsep getenv('PATH')]);
end
if exist('myo_mex','file')==3
    fprintf('MyoMex MEX disponible. Myo SDK: %s\n',c.sdk_root); return
end
fprintf('No hay MEX de MyoMex; se intentara compilar con el SDK %s\n',c.sdk_root);
build_myo_mex(c.sdk_root);
rehash path;
assert(exist('myo_mex','file')==3,['No se genero myo_mex. Instale un compilador C++ ' ...
    'compatible (mex -setup C++) o copie myo_mex.%s de la instalacion original en ' ...
    'vendor\\MyoMex\\MyoMex\\myo_mex.'],mexext);
end
