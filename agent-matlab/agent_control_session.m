function session=agent_control_session(c)
% Sesion incremental: una llamada a step procesa como maximo una ventana.
base=fileparts(mfilename('fullpath'));
addpath(base,fullfile(base,'analysis'),fullfile(base,'acquisition'));
assert(ismember(c.target,{'simulator','hardware'}),'Destino desconocido.');
assert(ismember(c.source,{'csv','myo_mex'}),'Fuente desconocida.');
assert(strcmp(c.model_mode,'time_llm'),'Solo el clasificador Time-LLM esta disponible.');
if strcmp(c.target,'hardware')
    agent_hardware_preflight(c);
end
mm=[]; m=[]; trials=[]; cursor=0;
% Clave del servidor LLM (remoto): se resuelve aqui, no en el trabajador.
if strcmp(c.planner_mode,'llm'), c.llm_api_token=agent_llm_api_key(c); end
modelFile=c.model_file;
assert(isfile(modelFile),'Falta checkpoint Time-LLM: %s',modelFile);
try
    usb=strcmp(c.target,'hardware') && strcmp(c.hardware_mode,'serial');
    if usb
        predict_direction_time_llm(zeros(c.window_samples,8),modelFile);
        [~,~,warmMs]=predict_direction_time_llm(zeros(c.window_samples,8),modelFile);
        budgetMs=800*min(c.max_decision_age_s,0.5);
        assert(warmMs<=budgetMs,...
            'Inferencia USB lenta (%.0f ms; presupuesto %.0f ms). Revise rendimiento.',...
            warmMs,budgetMs);
    end
    if strcmp(c.source,'csv')
        trials=load_replay_trials(c.csv_file,c.window_samples);
        total=min(c.max_cycles,sum([trials.windows]));
    else
        setup_myo_mex(dataset_config());
        mm=connect_myo_mex(); m=mm.myoData(1);
        m.clearLogs(); m.startStreaming();
        total=c.max_cycles;
    end
    assert(total>=1,'No hay ventanas suficientes para ejecutar.');
    if strcmp(c.planner_mode,'llm'), warm_llm(c); end
    if usb, agent_usb_transport('connect',[],c); end
    assert_state(agent_read_state(c));
    if usb, agent_usb_transport('arm',[],c); end
catch err
    if exist('usb','var')&&usb, agent_usb_transport('close',[],c); end
    release_myo();
    rethrow(err);
end
% Columnas del registro (una fila por ciclo). Se guarda cada
% c.autosave_every_cycles ciclos y al terminar, aunque haya errores.
columnNames={'cycle','prediction','confidence','applied_direction',...
    'tool','reason','arguments_json','frame','inference_ms',...
    'cycle_ms','positions_before_json','positions_after_json',...
    'mean_abs_delta_counts','expected_direction','trial_id',...
    'trial_cycle','emg_mav','llm_ms','llm_http_ms','llm_payload_bytes',...
    'llm_prompt_tokens','llm_completion_tokens',...
    'acquisition_ms','state_ms','planner_ms','validation_ms',...
    'send_ms','feedback_ms','model_load_ms',...
    'time_s','votes','latched','closure_before_pct','closure_after_pct',...
    'target_pct','tool_call'};
numColumns=numel(columnNames);
autosaveEvery=25;
if isfield(c,'autosave_every_cycles'), autosaveEvery=max(1,c.autosave_every_cycles); end
saveWarned=false; sessionClock=tic; currentTarget=NaN;
lastOutcome=[]; % resultado medido de la ultima decision del LLM (retroalimentacion)
rows=cell(min(total,1000),numColumns); used=0; pending=0; votes=0;
trialIndex=1; trialCycle=0; finished=false; result=[];
lastDataTick=tic;
remoteFuture=[]; remoteCycle=[]; remoteRetryClock=[]; remoteObservedCursor=0;
idleClock=[];
% Modo LLM contextual: un objetivo de nivel por gesto (ver agent_gesture_latch).
useLatch=strcmp(c.planner_mode,'llm') && ...
    (~isfield(c,'llm_latch_per_gesture') || c.llm_latch_per_gesture);
latch=agent_gesture_latch('empty');
pollPeriod=c.period_s;
if strcmp(c.planner_mode,'llm'), pollPeriod=min(c.period_s,0.02); end
session=struct('step',@step,'finish',@finish,'total_cycles',total,...
    'myo_status',@myo_status,'poll_period_s',pollPeriod);

    function connected=myo_status()
        connected=strcmp(c.source,'myo_mex') && ~finished && ...
            ~isempty(mm) && isvalid(mm) && ~isempty(m) && isvalid(m);
    end

    function [snapshot,done]=step()
        snapshot=[]; done=finished || used>=total;
        if done, return; end
        if ~isempty(remoteFuture)
            if ~strcmp(remoteFuture.State,'finished')
                if usb, agent_read_state(c); end
                if toc(remoteCycle.clock)>c.llm_decision_timeout_s
                    cancel(remoteFuture); remoteFuture=[];
                    cycle=remoteCycle; remoteCycle=[]; remoteRetryClock=tic;
                    cycle.llm_metrics.total_ms=1000*toc(cycle.clock);
                    cycle.plannerMs=1000*toc(cycle.plannerClock);
                    hold=struct('name','hold_position','arguments',struct());
                    [snapshot,done]=complete_cycle(cycle,hold,'LLM excedio plazo; respuesta descartada, sin cola adicional');
                    return
                end
                if strcmp(c.source,'myo_mex') && isvalid(m)
                    count=size(m.emg_log,1);
                    if count>=remoteObservedCursor+c.window_samples
                        [confirmed,detail]=confirm_latest_intent(remoteCycle.applied,remoteObservedCursor);
                        remoteObservedCursor=count; lastDataTick=tic;
                        if ~confirmed
                            % Cambio real de intencion: no es un fallo del LLM,
                            % por eso no se activa la pausa de reintento.
                            cancel(remoteFuture); remoteFuture=[];
                            cycle=remoteCycle; remoteCycle=[];
                            cycle.llm_metrics.total_ms=1000*toc(cycle.clock);
                            cycle.plannerMs=1000*toc(cycle.plannerClock);
                            pending=0; votes=0; latch=agent_gesture_latch('empty');
                            hold=struct('name','hold_position','arguments',struct());
                            [snapshot,done]=complete_cycle(cycle,hold,['Intencion cambio durante consulta LLM: ' detail]);
                            return
                        end
                    end
                end
                return
            end
            cycle=remoteCycle; future=remoteFuture;
            remoteFuture=[]; remoteCycle=[];
            try
                [call,reason,cycle.llm_metrics]=fetchOutputs(future);
                cycle.plannerMs=1000*toc(cycle.plannerClock);
                if contains(reason,'no disponible')||contains(reason,'invalida'), remoteRetryClock=tic; end
                if useLatch && ~contains(reason,'no disponible')
                    latch=agent_gesture_latch('store',latch,cycle.applied,call,reason);
                end
            catch err
                remoteRetryClock=tic;
                cycle.llm_metrics.total_ms=1000*toc(cycle.clock);
                cycle.plannerMs=1000*toc(cycle.plannerClock);
                call=struct('name','hold_position','arguments',struct());
                reason=['LLM no disponible: ' err.message];
            end
            [snapshot,done]=complete_cycle(cycle,call,reason);
            return
        end
        % Revisar futuros mas rapido no debe multiplicar la frecuencia de pasos.
        % Conservar el intervalo completo entre ciclos, tambien en replay CSV.
        if strcmp(c.planner_mode,'llm') && ~isempty(idleClock) && toc(idleClock)<c.period_s
            return
        end
        cycleClock=tic;
        if strcmp(c.source,'csv')
            if trialCycle>=trials(trialIndex).windows
                agent_send_frame('S',c);
                trialIndex=trialIndex+1; trialCycle=0;
                pending=0; votes=0; latch=agent_gesture_latch('empty');
            end
            trialCycle=trialCycle+1;
            idx=(trialCycle-1)*c.window_samples+(1:c.window_samples);
            raw=trials(trialIndex).raw(idx,:);
            expectedDirection=mode(trials(trialIndex).direction(idx));
            trialId=trials(trialIndex).id;
        else
            assert(isvalid(mm) && isvalid(m),'Myo desconectado.');
            count=size(m.emg_log,1);
            if count<cursor+c.window_samples
                if usb&&toc(lastDataTick)>c.serial_emg_timeout_s
                    agent_send_frame('S',c);
                    error('No llegan muestras Myo recientes. Se intento S; no hay ACK ni watchdog remoto.');
                end
                assert(toc(lastDataTick)<3,...
                    'No llegaron muestras sEMG durante 3 s. Revisa Myo Connect.');
                return
            end
            raw=double(m.emg_log(count-c.window_samples+1:count,:));
            cursor=count; lastDataTick=tic;
            expectedDirection=NaN;
            trialId='MyoMex en vivo'; trialCycle=used+1;
        end
        assert(size(raw,1)==c.window_samples && size(raw,2)==8,...
            'Ventana sEMG invalida.');
        acquisitionMs=1000*toc(cycleClock);
        emgMav=mean(abs(raw(:)));
        [direction,confidence,inferenceMs,modelLoadMs]=predict_direction_time_llm(raw,modelFile);
        stateClock=tic;
        state=agent_read_state(c); assert_state(state);
        stateMs=1000*toc(stateClock);
        candidate=direction;
        if confidence<c.min_confidence, candidate=0; end
        if candidate==pending, votes=votes+1;
        else, pending=candidate; votes=1; end
        applied=0;
        if candidate~=0 && votes>=c.required_votes, applied=candidate; end
        cycle=struct('clock',cycleClock,'raw',raw,'direction',direction,...
            'confidence',confidence,'inferenceMs',inferenceMs,'state',state,...
            'applied',applied,'expectedDirection',expectedDirection,...
            'trialId',trialId,'trialCycle',trialCycle,'emgMav',emgMav,...
            'cursor',cursor,'votes',votes,'llm_metrics',empty_llm_metrics(),...
            'acquisitionMs',acquisitionMs,'stateMs',stateMs,'plannerMs',0,...
            'modelLoadMs',modelLoadMs,'latched',false);
        if useLatch
            latch=agent_gesture_latch('update',latch,pending,votes,applied,c);
            if agent_gesture_latch('applies',latch,applied)
                % Mismo gesto: se reutiliza el objetivo sin consultar al LLM.
                cycle.latched=true;
                [snapshot,done]=complete_cycle(cycle,latch.call,...
                    ['Objetivo del gesto, sin nueva consulta: ' latch.reason]);
                return
            end
        end
        if strcmp(c.planner_mode,'llm') && applied~=0
            if ~isempty(remoteRetryClock)&&toc(remoteRetryClock)<max(c.llm_timeout_s,c.llm_retry_cooldown_s)
                hold=struct('name','hold_position','arguments',struct());
                [snapshot,done]=complete_cycle(cycle,hold,'Pausa LLM tras descarte/fallo; sin solicitudes acumuladas');
                return
            end
            if usb, agent_send_frame('S',c); end % no dejar un objetivo previo mientras espera al LLM
            cycle.plannerClock=tic;
            remoteCycle=cycle;
            remoteObservedCursor=cursor;
            request=c;
            if ~isempty(lastOutcome), request.llm_feedback=lastOutcome; end
            remoteFuture=parfeval(backgroundPool,@agent_select_tool,3,...
                applied,confidence,state,request);
            return
        end
        plannerClock=tic;
        [call,reason,cycle.llm_metrics]=agent_select_tool(applied,confidence,state,c);
        cycle.plannerMs=1000*toc(plannerClock);
        [snapshot,done]=complete_cycle(cycle,call,reason);
    end

    function [snapshot,done]=complete_cycle(cycle,call,reason)
        requestedCall=call; requestedArgs=struct();
        if isfield(call,'arguments') && isstruct(call.arguments), requestedArgs=call.arguments; end
        cycleClock=cycle.clock; raw=cycle.raw;
        direction=cycle.direction; confidence=cycle.confidence;
        inferenceMs=cycle.inferenceMs; state=cycle.state;
        applied=cycle.applied; expectedDirection=cycle.expectedDirection;
        trialId=cycle.trialId; trialCycle=cycle.trialCycle;
        emgMav=cycle.emgMav;
        if applied==0
            if direction==0
                reason='Reposo detectado';
            elseif confidence<c.min_confidence
                reason=sprintf('Confianza %.2f inferior al minimo %.2f',...
                    confidence,c.min_confidence);
            else
                reason=sprintf('Esperando estabilidad: %d de %d votos',...
                    cycle.votes,c.required_votes);
            end
        end
        decisionLimit=c.max_decision_age_s;
        if strcmp(c.planner_mode,'llm'), decisionLimit=c.llm_decision_timeout_s; end
        if toc(cycleClock)>decisionLimit && ...
                ~strcmp(call.name,'hold_position')
            call=struct('name','hold_position','arguments',struct());
            reason='Decision obsoleta: se supero el plazo del ciclo';
        end
        if strcmp(c.source,'myo_mex') && strcmp(c.planner_mode,'llm') && ...
                ~cycle.latched && any(strcmp(call.name,{'move_hand','set_flexion'}))
            confirmationClock=tic;
            [currentIntent,detail]=confirm_latest_intent(applied,cycle.cursor);
            cycle.plannerMs=cycle.plannerMs+1000*toc(confirmationClock);
            if ~currentIntent
                call=struct('name','hold_position','arguments',struct());
                reason=['LLM respondio, pero ' detail];
            end
        end
        if strcmp(c.planner_mode,'llm') && any(strcmp(call.name,{'move_hand','set_flexion'}))
            stateClock=tic;
            state=agent_read_state(c); assert_state(state);
            cycle.stateMs=cycle.stateMs+1000*toc(stateClock);
        end
        validationClock=tic;
        try
            [frame,arguments]=agent_validate_tool(call,state,c);
            if usb, frame=agent_usb_filter_frame(frame,c); end
        catch err
            reason=['Llamada rechazada: ' err.message];
            call=struct('name','hold_position','arguments',struct());
            frame='S'; arguments=struct();
        end
        validationMs=1000*toc(validationClock);
        if any(strcmp(call.name,{'move_hand','set_flexion'})) && strcmp(frame,'S')
            previousTool=call.name;
            call=struct('name','hold_position','arguments',struct());
            arguments=struct(); applied=0;
            if strcmp(previousTool,'set_flexion')
                reason='Grado de flexion pedido ya alcanzado';
                if useLatch, latch=agent_gesture_latch('reached',latch); end
            elseif direction<0
                reason='Limite de apertura alcanzado; la mano ya esta abierta';
            else
                reason='Tope de cierre configurado o limite fisico alcanzado';
            end
        end
        sendClock=tic;
        agent_send_frame(frame,c);
        sendMs=1000*toc(sendClock);
        feedbackClock=tic;
        after=agent_read_state(c); assert_state(after);
        feedbackMs=1000*toc(feedbackClock);
        used=used+1;
        if used>size(rows,1), rows=[rows;cell(min(1000,total-used+1),numColumns)]; end %#ok<AGROW>
        currentTarget=target_from_call(call.name,arguments,currentTarget);
        closureAfter=closure_percent(after,c);
        % Retroalimentacion para la siguiente consulta: resultado medido de la
        % ultima decision del LLM que se ejecuto (no las descartadas).
        if startsWith(char(reason),'LLM selecciono')
            goal=min(target_from_call(requestedCall.name,requestedArgs,NaN),c.max_closure_percent);
            lastOutcome=struct('decision',describe_call(requestedCall.name,requestedArgs),...
                'target_pct',goal,'closure_pct',closureAfter,'reached',false);
        end
        if ~isempty(lastOutcome) && isfinite(lastOutcome.target_pct)
            lastOutcome.closure_pct=closureAfter;
            lastOutcome.reached=abs(closureAfter-lastOutcome.target_pct)<=3;
        end
        beforeCounts=position_vector(state);
        afterCounts=position_vector(after);
        rows(used,:)={used,direction,confidence,applied,string(call.name),...
            string(reason),string(jsonencode(arguments)),string(frame),...
            inferenceMs,1000*toc(cycleClock),...
            string(jsonencode(state.actuator_positions)),...
            string(jsonencode(after.actuator_positions)),...
            mean(abs(afterCounts-beforeCounts)),expectedDirection,...
            string(trialId),trialCycle,emgMav,...
            cycle.llm_metrics.total_ms,cycle.llm_metrics.http_ms,...
            cycle.llm_metrics.payload_bytes,cycle.llm_metrics.prompt_tokens,...
            cycle.llm_metrics.completion_tokens,...
            cycle.acquisitionMs,cycle.stateMs,cycle.plannerMs,...
            validationMs,sendMs,feedbackMs,cycle.modelLoadMs,...
            toc(sessionClock),cycle.votes,cycle.latched,...
            closure_percent(state,c),closure_percent(after,c),currentTarget,...
            string(describe_call(call.name,arguments))};
        if mod(used,autosaveEvery)==0, save_rows(); end
        snapshot=struct('cycle',used,'prediction',direction,...
            'expected_direction',expectedDirection,'trial_id',trialId,...
            'trial_cycle',trialCycle,'emg_mav',emgMav,'raw',raw,...
            'confidence',confidence,'tool',call.name,'reason',reason,...
            'frame',frame,'inference_ms',inferenceMs,...
            'cycle_ms',1000*toc(cycleClock),'llm_ms',cycle.llm_metrics.total_ms,...
            'acquisition_ms',cycle.acquisitionMs,'state_ms',cycle.stateMs,...
            'planner_ms',cycle.plannerMs,'validation_ms',validationMs,...
            'send_ms',sendMs,'feedback_ms',feedbackMs,...
            'model_load_ms',cycle.modelLoadMs,...
            'applied',applied,'arguments',arguments,'votes',cycle.votes,...
            'latched',cycle.latched,...
            'positions',after.actuator_positions,'limits',after.limits);
        done=used>=total;
        idleClock=tic;
    end

    function [confirmed,detail]=confirm_latest_intent(expected,previousCursor)
        confirmed=false;
        if ~isvalid(m)
            detail='Myo se desconecto durante la consulta'; return
        end
        count=size(m.emg_log,1);
        if count<previousCursor+c.window_samples
            detail=sprintf('solo llegaron %d de %d muestras nuevas',...
                max(0,count-previousCursor),c.window_samples); return
        end
        latest=double(m.emg_log(count-c.window_samples+1:count,:));
        [actual,certainty]=predict_direction_time_llm(latest,modelFile);
        % Solo se cancela si el clasificador lee con confianza otra intencion;
        % una lectura contraria con confianza baja se trata como ruido.
        confirmed=actual==expected || certainty<c.min_confidence;
        if confirmed, detail='intencion confirmada';
        else
            detail=sprintf('la intencion reciente es %d (confianza %.2f)',...
                actual,certainty);
        end
    end

    function results=finish()
        if finished, results=result; return; end
        finished=true;
        if ~isempty(remoteFuture)
            try, cancel(remoteFuture); catch, end
            remoteFuture=[]; remoteCycle=[];
        end
        try, agent_send_frame('S',c); catch, end
        if strcmp(c.target,'hardware')&&strcmp(c.hardware_mode,'serial')
            try
                agent_usb_transport('close',[],c);
            catch err
                warning('Agente:UsbClose','No se pudo cerrar USB: %s',err.message);
            end
        end
        release_myo();
        result=save_rows();
        % Resumen con veredicto junto al CSV (mismo nombre + _resumen.json).
        try
            summary=agent_session_summary(result,c);
            summaryFile=regexprep(c.output_csv,'\.csv$','_resumen.json');
            fid=fopen(summaryFile,'w','n','UTF-8');
            fwrite(fid,jsonencode(summary,'PrettyPrint',true),'char'); fclose(fid);
            fprintf('Registro: %s\nResumen: %s\nVeredicto: %s\n',...
                c.output_csv,summaryFile,summary.veredicto);
        catch err
            warning('Agente:Resumen','No se pudo escribir el resumen: %s',err.message);
        end
        results=result;
    end

    function logTable=save_rows()
        % Escribe el CSV completo hasta el ciclo actual. Si falla (p. ej. el
        % archivo esta abierto en Excel), avisa una vez y lo intenta despues.
        logTable=cell2table(rows(1:used,:),'VariableNames',columnNames);
        try
            folder=fileparts(c.output_csv);
            if ~isfolder(folder), mkdir(folder); end
            writetable(logTable,c.output_csv);
        catch err
            if ~saveWarned
                warning('Agente:Guardado',['No se pudo guardar %s (%s). Si esta abierto ' ...
                    'en Excel, cierrelo; se reintenta en el siguiente guardado.'],...
                    c.output_csv,err.message);
                saveWarned=true;
            end
        end
    end

    function release_myo()
        if ~isempty(mm) && isvalid(mm)
            try, delete(mm); catch, end
        end
        mm=[]; m=[];
    end
end

function value=closure_percent(state,c)
% Cierre medio (%) de los dedos que el agente puede mover.
values=[];
for key='ABCDEF'
    if ~agent_actuator_enabled(c,key), continue; end
    lim=state.limits.(key);
    values(end+1)=100*(double(state.actuator_positions.(key))-double(lim.min))/...
        max(1,double(lim.max-lim.min)); %#ok<AGROW>
end
if isempty(values), value=NaN; else, value=mean(values); end
end

function target=target_from_call(tool,args,previous)
% Nivel objetivo (%) de la herramienta; las retenciones conservan el anterior.
target=previous;
if strcmp(tool,'set_flexion') && isstruct(args) && isfield(args,'grado')
    target=double(args.grado);
elseif strcmp(tool,'move_hand') && isstruct(args) && isfield(args,'direction')
    if double(args.direction)>0, target=100; else, target=0; end
end
end

function text=describe_call(tool,args)
switch tool
    case 'set_flexion'
        text=sprintf('flexion(grado=%g)',double(args.grado));
    case 'move_hand'
        if double(args.direction)>0, text='cierre()'; else, text='apertura()'; end
    otherwise
        text='mantener_posicion()';
end
end

function warm_llm(c)
% Primera consulta fuera del bucle de control, en el mismo trabajador que se
% usara despues. Absorbe la carga del modelo y el arranque de backgroundPool;
% si el LLM no responde, la sesion no empieza.
warm=c; warm.target='simulator';
if isfield(c,'llm_warmup_timeout_s'), warm.llm_timeout_s=max(c.llm_timeout_s,c.llm_warmup_timeout_s); end
state=struct();
for key='ABCDEF'
    bound=c.hardware_limits.(key);
    state.limits.(key)=struct('min',bound(1),'max',bound(2));
    state.actuator_positions.(key)=bound(1);
end
if strcmp(c.llm_provider,'lmstudio') && (~isfield(c,'llm_auto_prepare') || c.llm_auto_prepare)
    try
        prep=agent_lmstudio_prepare(c);
        fprintf('%s\n',prep.message);
    catch err
        warning('Agente:LmStudioPrepare',['No se pudo configurar LM Studio desde MATLAB (%s). ' ...
            'Se usa el modelo tal como esta cargado.'],err.message);
    end
end
fprintf('Calentando LLM %s (hasta %.0f s)...\n',c.llm_model,warm.llm_timeout_s);
clock=tic;
future=parfeval(backgroundPool,@agent_select_tool,3,1,1,state,warm);
if ~wait(future,'finished',warm.llm_timeout_s+10)
    cancel(future);
    if isfield(c,'llm_provider') && strcmp(c.llm_provider,'remote')
        error('Agente:LlmWarmup',['El servidor LLM remoto (%s) no respondio en %.0f s. ' ...
            'Compruebe la URL, la red/VPN, la clave (LLM_API_KEY) y que el modelo %s este cargado.'],...
            c.llm_url,warm.llm_timeout_s,c.llm_model);
    end
    error('Agente:LlmWarmup',['LM Studio no respondio en %.0f s. Cargue el modelo %s ' ...
        'en LM Studio (pestana Developer, Status: Running) y pulse Medir / preparar LLM.'],...
        warm.llm_timeout_s,c.llm_model);
end
[~,reason,metrics]=fetchOutputs(future);
if contains(reason,'no disponible')
    error('Agente:LlmWarmup',['El LLM no esta listo: %s. Compruebe en LM Studio que %s ' ...
        'este cargado y que el identificador coincida.'],reason,c.llm_model);
end
fprintf('LLM cargado en %.0f ms. Midiendo una consulta normal...\n',1000*toc(clock));
% Segunda consulta con los plazos reales del control: si no cabe en el plazo
% de decision, todas las ordenes se descartarian y la mano no se moveria.
clock=tic;
future=parfeval(backgroundPool,@agent_select_tool,3,1,0.9,state,c); % mano abierta: cerrar es posible
limit=c.llm_decision_timeout_s;
finished=wait(future,'finished',max(limit,c.llm_timeout_s)+1);
elapsed=1000*toc(clock);
if finished, [~,reason,metrics]=fetchOutputs(future); else, cancel(future); reason='sin respuesta'; end
if ~finished || contains(reason,'no disponible') || elapsed>1000*limit
    error('Agente:LlmLento',['El LLM %s tarda %.0f ms por consulta (%s) y el plazo de decision ' ...
        'es %.0f ms: todas las ordenes se descartarian. Opciones: cargar en LM Studio un modelo ' ...
        'pequeno (3-8B, sin razonamiento) con GPU offload maximo; subir "Decision (s)" en la ' ...
        'pestana Servidor.'],...
        c.llm_model,elapsed,reason,1000*limit);
end
fprintf('LLM listo: consulta normal en %.0f ms (HTTP %.0f ms, plazo %.0f ms).\n',...
    elapsed,metrics.http_ms,1000*limit);
end

function metrics=empty_llm_metrics()
metrics=struct('total_ms',0,'http_ms',0,'payload_bytes',0,...
    'prompt_tokens',NaN,'completion_tokens',NaN);
end

function counts=position_vector(state)
letters='ABCDEF'; counts=zeros(1,6);
for j=1:6, counts(j)=double(state.actuator_positions.(letters(j))); end
end

function assert_state(state)
letters='ABCDEF';
assert(isfield(state,'actuator_positions') && isfield(state,'limits'),...
    'No hay telemetria completa de posiciones y limites.');
for j=1:6
    key=letters(j);
    assert(isfield(state.actuator_positions,key) && isfield(state.limits,key),...
        'Falta telemetria de %s.',key);
end
end
