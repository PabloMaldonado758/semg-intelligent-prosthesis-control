function session=usb_diagnostic_session(port)
% Solo STATUS, S y DISARM. No conectar este transporte al agente de movimiento.
validateattributes(port,{'char','string'},{'scalartext'});
device=serialport(port,115200,'Timeout',1);
configureTerminator(device,'LF');
sequence=0; closed=false; initialized=false;
guard=onCleanup(@close_on_failure);
% Abrir el puerto puede reiniciar el ESP32. Se requiere alimentacion de motores
% desconectada y firmware de diagnostico ya cargado antes de llamar aqui.
pause(2);
flush(device,'input');
request('STATUS');
request('DISARM');
session=struct('status',@() request('STATUS'),'stop',@() request('S'),...
    'disarm',@() request('DISARM'),'close',@close_session);
% El objeto se conserva en los closures devueltos; el guard solo cubre fallos.
initialized=true;
clear guard;

    function reply=request(command)
        assert(~closed,'La sesion USB esta cerrada.');
        assert(any(strcmp(command,{'STATUS','S','DISARM'})),'Comando USB no permitido.');
        sequence=mod(sequence,1000000)+1;
        writeline(device,sprintf('%s %d',command,sequence));
        deadline=tic;
        while toc(deadline)<2
            line=readline(device);
            if isempty(line), continue; end
            % Ignorar mensajes de arranque; nunca aceptarlos como confirmacion.
            if ~startsWith(strtrim(line),'{'), continue; end
            reply=decode_usb_diagnostic(line,sequence,command);
            return
        end
        error('Handi:USBTimeout','No se recibio confirmacion USB valida.');
    end

    function close_session()
        if closed, return; end
        try, request('DISARM'); catch, end
        closed=true;
        delete(device);
    end

    function close_on_failure()
        if ~initialized
            close_session();
        end
    end
end
