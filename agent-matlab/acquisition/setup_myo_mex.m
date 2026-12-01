function setup_myo_mex(c)
% Configura rutas y compila MyoMex si el compilador esta disponible.
if nargin==0, c=dataset_config(); end
vendor = fullfile(c.myo_mex_root,'MyoMex');
addpath(vendor,fullfile(vendor,'myo_mex'));
assert(isfolder(c.sdk_root),'Configure c.sdk_root con la carpeta del Myo SDK.');
assert(isfile(fullfile(c.sdk_root,'bin','myo64.dll')),'Falta myo64.dll.');
setenv('PATH',[fullfile(c.sdk_root,'bin') pathsep getenv('PATH')]);
if exist('myo_mex','file')==3
    fprintf('MyoMex MEX ya esta disponible.\n'); return
end
build_myo_mex(c.sdk_root);
assert(exist('myo_mex','file')==3,'No se genero myo_mex.');
end
