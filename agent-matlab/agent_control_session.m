function session=agent_control_session(c)
% Sesion incremental: una llamada a step procesa como maximo una ventana.
base=fileparts(mfilename('fullpath'));
addpath(base,fullfile(base,'analysis'),fullfile(base,'acquisition'));
assert(ismember(c.target,{'simulator','hardware'}),'Destino desconocido.');
assert(ismember(c.source,{'csv','myo_mex'}),'Fuente desconocida.');
assert(strcmp(c.model_mode,'time_llm'),'Solo ATIM-v2 esta disponible.');
if strcmp(c.target,'hardware')
    agent_hardware_preflight(c);
end
mm=[]; m=[]; trials=[]; cursor=0;
modelFile=c.model_file;
assert(isfile(modelFile),'Falta checkpoint ATIM-v2: %s',modelFile);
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
    if usb, agent_usb_transport('connect',[],c); end
    assert_state(agent_read_state(c));
    if usb, agent_usb_transport('arm',[],c); end
catch err
    if exist('usb','var')&&usb, agent_usb_transport('close',[],c); end
    release_myo();
    rethrow(err);
end
rows=cell(min(total,1000),29); used=0; pending=0; votes=0;
trialIndex=1; trialCycle=0; finished=false; result=[];
lastDataTick=tic;
remoteFuture=[]; remoteCycle=[]; remoteRetryClock=[]; remoteObservedCursor=0;
idleClock=[];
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
                            cancel(remoteFuture); remoteFuture=[];
                            cycle=remoteCycle; remoteCycle=[]; remoteRetryClock=tic;
                            cycle.llm_metrics.total_ms=1000*toc(cycle.clock);
                            cycle.plannerMs=1000*toc(cycle.plannerClock);
                            pending=0; votes=0;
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
                pending=0; votes=0;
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
            'modelLoadMs',modelLoadMs);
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
            remoteFuture=parfeval(backgroundPool,@agent_select_tool,3,...
                applied,confidence,state,c);
            return
        end
        plannerClock=tic;
        [call,reason,cycle.llm_metrics]=agent_select_tool(applied,confidence,state,c);
        cycle.plannerMs=1000*toc(plannerClock);
        [snapshot,done]=complete_cycle(cycle,call,reason);
    end

    function [snapshot,done]=complete_cycle(cycle,call,reason)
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
                strcmp(call.name,'move_hand')
            confirmationClock=tic;
            [currentIntent,detail]=confirm_latest_intent(applied,cycle.cursor);
            cycle.plannerMs=cycle.plannerMs+1000*toc(confirmationClock);
            if ~currentIntent
                call=struct('name','hold_position','arguments',struct());
                reason=['LLM respondio, pero ' detail];
            end
        end
        if strcmp(c.planner_mode,'llm') && strcmp(call.name,'move_hand')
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
        if strcmp(call.name,'move_hand') && strcmp(frame,'S')
            call=struct('name','hold_position','arguments',struct());
            arguments=struct(); applied=0;
            if direction<0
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
        if used>size(rows,1), rows=[rows;cell(min(1000,total-used+1),29)]; end %#ok<AGROW>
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
            validationMs,sendMs,feedbackMs,cycle.modelLoadMs};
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
        confirmed=actual==expected && certainty>=c.min_confidence;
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
            agent_usb_transport('close',[],c);
        end
        release_myo();
        result=cell2table(rows(1:used,:),'VariableNames',...
            {'cycle','prediction','confidence','applied_direction',...
            'tool','reason','arguments_json','frame','inference_ms',...
            'cycle_ms','positions_before_json','positions_after_json',...
            'mean_abs_delta_counts','expected_direction','trial_id',...
            'trial_cycle','emg_mav','llm_ms','llm_http_ms','llm_payload_bytes',...
            'llm_prompt_tokens','llm_completion_tokens',...
            'acquisition_ms','state_ms','planner_ms','validation_ms',...
            'send_ms','feedback_ms','model_load_ms'});
        folder=fileparts(c.output_csv);
        if ~isfolder(folder), mkdir(folder); end
        writetable(result,c.output_csv);
        results=result;
    end

    function release_myo()
        if ~isempty(mm) && isvalid(mm)
            try, delete(mm); catch, end
        end
        mm=[]; m=[];
    end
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
