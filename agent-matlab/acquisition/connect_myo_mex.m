function mm=connect_myo_mex()
% Traduce el fallo de conexion del MEX a una instruccion util para la GUI.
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
