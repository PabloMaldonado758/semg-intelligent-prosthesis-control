function reply=agent_usb_transport(action,payload,c)
% Firmware ORIGINAL: texto entrante; S o posiciones salientes. Sin ACK remoto.
persistent device port authorized parser buffer latest sampleTick origin selected lastDrain
persistent trace receivedBytes receivedSamples lastTx droppedBytes
reply=[];
if strcmp(action,'close'), closePort(); return; end
try
    if strcmp(action,'connect')
        if ~isempty(device)&&isvalid(device)
            assert(strcmpi(port,c.serial_port),'Cierre el COM anterior antes de cambiar puerto.');
            reply=freshState(2); return
        end
        trace={}; receivedBytes=0; receivedSamples=0; lastTx=''; droppedBytes=0;
        if isfield(c,'usb_serial_factory')
            device=c.usb_serial_factory(c.serial_port,115200,'Timeout',0.1);
        else
            device=serialport(c.serial_port,115200,'Timeout',0.1);
        end
        configureTerminator(device,'LF');
        port=c.serial_port; authorized=false; parser=[]; buffer=''; latest=[];
        sampleTick=[]; origin=tic; selected=[]; lastDrain=0;
        flush(device,'input');
        reply=freshState(4); % Escucha pasiva: ninguna sonda ni comando.
        return
    end
    assert(~isempty(device)&&isvalid(device)&&strcmpi(port,c.serial_port),'HandiUSB:Closed',...
        'USB cerrado. Conecte explicitamente; no hay reconexion automatica.');
    switch action
        case 'state'
            reply=freshState(c.serial_feedback_wait_s);
        case 'arm'
            % ARM es SOLO autorizacion local. No se transmite esa palabra.
            agent_hardware_preflight(c);
            state=freshState(c.serial_feedback_wait_s);
            for key='ABCDF'
                if agent_actuator_enabled(c,key)
                    bounds=c.hardware_limits.(key); value=state.positions.(key);
                    assert(value>=bounds(1)&&value<=bounds(2),...
                        'Encoder %s fuera de rango: revisar referencia fisica. No se enviara X automaticamente.',key);
                end
            end
            authorized=true; selected=c.enabled_actuators;
            writeline(device,'S'); % cancelar objetivos previos globalmente
            lastTx='S';
            reply=struct('host_authorized',true,'acknowledged',false);
        case 'send'
            assert(authorized&&c.enabled_hardware,'Salida USB no autorizada en el PC.');
            assert(isequal(selected,c.enabled_actuators),...
                'Detenga la sesion antes de cambiar los dedos seleccionados.');
            if strcmp(payload,'S'), transmitted='S';
            else
                freshState(0); % Nunca esperar feedback despues de autorizar una decision.
                transmitted=agent_usb_filter_frame(payload,c);
            end
            writeline(device,transmitted);
            lastTx=transmitted;
            reply=struct('transmitted_frame',transmitted,...
                'host_authorized',authorized,'acknowledged',false);
        case 'disarm'
            if authorized, writeline(device,'S'); end
            authorized=false;
            reply=struct('host_authorized',false,'acknowledged',false);
        otherwise
            error('Operacion no disponible con firmware original. No se enviaron ZERO/MASK/ARM/CLEAR.');
    end
catch err
    diagnostic=saveDiagnostic(err);
    closePort();
    if ~isempty(diagnostic)
        annotated=MException(err.identifier,'%s\nDiagnostico USB: %s',err.message,diagnostic);
        annotated=addCause(annotated,err);
        throwAsCaller(annotated);
    end
    rethrow(err);
end

    function state=freshState(waitSeconds)
        deadline=tic;
        while true
            drain();
            if ~isempty(latest)
                age=toc(origin)-sampleTick;
                if age<=c.serial_max_feedback_age_s
                    state=struct('positions',latest,'feedback_age_s',age,...
                        'host_authorized',authorized,'acknowledged',false);
                    return
                end
            end
            if toc(deadline)>=waitSeconds
                error('HandiUSB:FeedbackTimeout','No hay feedback USB completo y reciente. El firmware original no confirma comandos.');
            end
            pause(0.01);
        end
    end

    function drain()
        if toc(origin)-lastDrain>c.serial_max_feedback_age_s
            traceLine('PC: lectura retrasada; se descarta el buffer para no aceptar feedback antiguo.');
            flush(device,'input'); latest=[]; sampleTick=[]; parser=[]; buffer='';
        end
        lastDrain=toc(origin);
        budget=32768;
        while device.NumBytesAvailable>0 && budget>0
            count=min([device.NumBytesAvailable 4096 budget]);
            bytes=read(device,count,'uint8'); budget=budget-count;
            receivedBytes=receivedBytes+numel(bytes);
            for byte=reshape(bytes,1,[])
                if byte==10
                    line=buffer; buffer='';
                    traceLine(line);
                    if any(contains(string(line),["rst:" "ESP-ROM" "boot:"]))
                        latest=[]; parser=[]; sampleTick=[];
                        assert(~authorized,'HandiUSB:Restart','Reinicio del ESP32 detectado. Sesion interrumpida.');
                    end
                    [sample,parser]=agent_usb_parse_line(line,parser,toc(origin));
                    if ~isempty(sample)
                        latest=sample; sampleTick=toc(origin); receivedSamples=receivedSamples+1;
                    end
                elseif byte==0 || byte>127
                    buffer=char(1); parser=[];
                elseif isempty(buffer)||buffer(1)~=char(1)
                    if numel(buffer)>=2048, buffer=char(1); parser=[];
                    else, buffer(end+1)=char(byte); end %#ok<AGROW>
                end
            end
        end
        % Solo es atraso real si se agoto el presupuesto de lectura. Los bytes que
        % llegan mientras MATLAB procesa este bloque son la telemetria siguiente:
        % antes se descartaban junto con la muestra recien leida y, con ciclos
        % mas lentos (modo LLM), nunca se completaba una muestra (FeedbackTimeout).
        if budget<=0 && device.NumBytesAvailable>0
            droppedBytes=droppedBytes+device.NumBytesAvailable;
            traceLine('PC: exceso de datos pendientes; se descarta el buffer.');
            latest=[]; parser=[]; buffer=''; sampleTick=[];
            flush(device,'input'); % No atribuir frescura a un backlog excesivo.
        end
    end

    function closePort()
        if ~isempty(device)&&isvalid(device)
            if ~isempty(authorized)&&authorized
                try, writeline(device,'S'); catch, end
            end
            try, delete(device); catch, end % No ocultar el fallo original si Windows retiro el USB.
        end
        device=[]; port=''; authorized=false; parser=[]; buffer='';
        latest=[]; sampleTick=[]; selected=[]; lastDrain=[];
    end

    function traceLine(line)
        trace{end+1}=struct('elapsed_s',toc(origin),'line',char(line));
        if numel(trace)>60, trace=trace(end-59:end); end
    end

    function path=saveDiagnostic(err)
        path='';
        try
            folder=fullfile(fileparts(mfilename('fullpath')),'logs');
            if isfield(c,'output_csv'), folder=fileparts(c.output_csv); end
            if isempty(folder), folder=pwd; end
            if ~isfolder(folder), mkdir(folder); end
            path=fullfile(folder,['usb_error_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS')) '.json']);
            age=[];
            if ~isempty(sampleTick)&&~isempty(origin), age=toc(origin)-sampleTick; end
            report=struct('port',c.serial_port,'simulated_transport',isfield(c,'usb_serial_factory'),'identifier',err.identifier,...
                'message',err.message,'stack',getReport(err,'extended','hyperlinks','off'),...
                'authorized',authorized,'feedback_age_s',age,'received_bytes',receivedBytes,...
                'complete_samples',receivedSamples,'dropped_bytes',droppedBytes,...
                'last_transmitted_frame',lastTx,'recent_lines',{trace});
            fid=fopen(path,'w','n','UTF-8'); assert(fid>=0);
            cleanup=onCleanup(@() fclose(fid)); %#ok<NASGU>
            fprintf(fid,'%s',jsonencode(report));
        catch
            path=''; % El diagnostico nunca impide el intento de S ni el cierre.
        end
    end
end
