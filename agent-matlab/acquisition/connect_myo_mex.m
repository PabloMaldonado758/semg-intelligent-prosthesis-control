function mm=connect_myo_mex()
% Traduce el fallo de conexion del MEX a una instruccion util para la GUI.
% Antes de llamar al MEX se comprueba que Myo Connect este abierto: si no lo
% esta, el SDK del Myo lanza una excepcion C++ dentro de myo_mex que MATLAB no
% puede capturar y MATLAB se cierra (crash 0x20474343 en myo_mex.mexw64).
assert_myo_connect_running();
try
    mm=MyoMex(1);
catch err
    message=string(err.message);
    if contains(lower(message),'myo connect') || ...
            contains(lower(message),'myo_mex')
        error('Myo:ConnectFailed',...
            ['MyoMex no pudo conectarse. Abre Myo Connect, comprueba que ' ...
             'el brazalete figure como conectado y vuelve a pulsar Iniciar. ' ...
             'Para reproducir datos ya guardados, elige "CSV o sesion grabada". ' ...
             'Detalle original: %s'],err.message);
    end
    rethrow(err);
end
end

function assert_myo_connect_running()
if ~ispc, return; end
[status,out]=system('tasklist /FI "IMAGENAME eq Myo Connect.exe" /NH');
if status~=0, return; end % si tasklist falla, no bloquear la conexion
if ~contains(lower(out),'myo connect.exe')
    error('Myo:ConnectNotRunning',...
        ['Myo Connect no esta abierto. Abrelo, espera a que el brazalete aparezca ' ...
         'como conectado (y sincronizado) y vuelve a intentar. No se llamo al MEX ' ...
         'para evitar que MATLAB se cierre.']);
end
end
