function verificar_validacion_myo()
% No usa Myo Connect ni MEX, USB de protesis o motores.
root=fileparts(fileparts(mfilename('fullpath')));
addpath(fullfile(root,'agent-matlab'));
support=fullfile(root,'scripts','testsupport'); addpath(support);
cleanup=onCleanup(@() rmpath(support)); %#ok<NASGU>
fake=MyoValidationFake(8,false);
result=validate_myo_connection(@() fake,@() []);
assert(result.channels==8&&result.new_samples>=40&&~result.session_kept_open);
assert(~isvalid(fake),'La conexion temporal no se libero.');
fake=MyoValidationFake(7,false); rejected=false;
try, validate_myo_connection(@() fake,@() []); catch, rejected=true; end
assert(rejected&&~isvalid(fake),'No se rechazaron canales incorrectos o no se libero el recurso.');
fake=MyoValidationFake(8,true); rejected=false;
try, validate_myo_connection(@() fake,@() []); catch, rejected=true; end
assert(rejected&&~isvalid(fake),'No se rechazo EMG invalido o no se libero el recurso.');
fprintf('MYO_VALIDATION_TESTS_OK: muestras nuevas, canales, errores y liberacion.\n');
end
