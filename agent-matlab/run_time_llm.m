function results = run_time_llm(c)
% Agente MATLAB: sEMG -> Time-LLM -> tool call -> encoders -> siguiente ciclo.
if nargin==0, c=time_llm_config(); end
base=fileparts(mfilename('fullpath'));
addpath(base,fullfile(base,'analysis'),fullfile(base,'acquisition'));
if strcmp(c.target,'hardware')&&strcmp(c.hardware_mode,'serial')
    runtime=agent_control_session(c);
    cleanup=onCleanup(@() runtime.finish()); %#ok<NASGU>
    done=false;
    while ~done && ~stop_requested(c)
        [~,done]=runtime.step();
        if ~done, pause(runtime.poll_period_s); end
    end
    results=runtime.finish(); return
end
assert(ismember(c.target,{'simulator','hardware'}),'Destino desconocido.');
assert(ismember(c.source,{'csv','myo_mex'}),'Fuente desconocida.');
assert(strcmp(c.model_mode,'time_llm'),'Solo el clasificador Time-LLM esta disponible.');
if strcmp(c.target,'hardware')
    agent_hardware_preflight(c);
end
modelFile=c.model_file;
assert(isfile(modelFile),'Falta checkpoint Time-LLM: %s',modelFile);
if strcmp(c.source,'csv')
    trials=load_replay_trials(c.csv_file,c.window_samples);
    cycles=min(c.max_cycles,sum([trials.windows]));
else
    setup_myo_mex(dataset_config());
    mm=connect_myo_mex();
    myoCleanup=onCleanup(@() delete_myo(mm)); %#ok<NASGU>
    m=mm.myoData(1);
    m.clearLogs(); m.startStreaming();
    cycles=c.max_cycles;
end
assert(cycles>=1,'No hay ventanas suficientes para ejecutar.');
state=agent_read_state(c);
assert_state(state);
stopCleanup=onCleanup(@() agent_send_frame('S',c)); %#ok<NASGU>
rows=cell(cycles,24); used=0; pending=0; votes=0; cursor=0;
trialIndex=1; trialCycle=0;
useLatch=strcmp(c.planner_mode,'llm') && ...
    (~isfield(c,'llm_latch_per_gesture') || c.llm_latch_per_gesture);
latch=agent_gesture_latch('empty');
for k=1:cycles
    if isfield(c,'should_stop'), drawnow; end
    if stop_requested(c), break; end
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
        [raw,cursor,stopped]=read_myo_window(mm,m,cursor,c.window_samples,c);
        if stopped, break; end
        expectedDirection=NaN;
        trialId='MyoMex en vivo'; trialCycle=k;
    end
    assert(size(raw,1)==c.window_samples && size(raw,2)==8,...
        'Ventana sEMG invalida.');
    acquisitionMs=1000*toc(cycleClock);
    emgMav=mean(abs(raw(:)));
    [direction,confidence,inferenceMs,modelLoadMs]=predict_direction_time_llm(raw,modelFile);
    if isfield(c,'should_stop'), drawnow; end
    if stop_requested(c), break; end
    stateClock=tic;
    state=agent_read_state(c);
    assert_state(state);
    stateMs=1000*toc(stateClock);
    candidate=direction;
    if confidence<c.min_confidence, candidate=0; end
    if candidate==pending, votes=votes+1;
    else, pending=candidate; votes=1; end
    applied=0;
    if candidate~=0 && votes>=c.required_votes, applied=candidate; end
    plannerClock=tic;
    latched=false;
    if useLatch
        latch=agent_gesture_latch('update',latch,pending,votes,applied,c);
        latched=agent_gesture_latch('applies',latch,applied);
    end
    if latched
        % Mismo gesto: se reutiliza el objetivo elegido por el LLM.
        call=latch.call; reason=['Objetivo del gesto, sin nueva consulta: ' latch.reason];
    else
        [call,reason]=agent_select_tool(applied,confidence,state,c);
        if useLatch && ~contains(reason,'no disponible')
            latch=agent_gesture_latch('store',latch,applied,call,reason);
        end
    end
    plannerMs=1000*toc(plannerClock);
    if applied==0
        if direction==0
            reason='Reposo detectado';
        elseif confidence<c.min_confidence
            reason=sprintf('Confianza %.2f inferior al minimo %.2f',confidence,c.min_confidence);
        else
            reason=sprintf('Esperando estabilidad: %d de %d votos',votes,c.required_votes);
        end
    end
    if isfield(c,'should_stop'), drawnow; end
    decisionLimit=c.max_decision_age_s;
    if strcmp(c.planner_mode,'llm'), decisionLimit=c.llm_decision_timeout_s; end
    if toc(cycleClock)>decisionLimit && ...
            ~strcmp(call.name,'hold_position')
        call=struct('name','hold_position','arguments',struct());
        reason='Decision obsoleta: se supero el plazo del ciclo';
    end
    if strcmp(c.source,'myo_mex') && strcmp(c.planner_mode,'llm') && ...
            ~latched && any(strcmp(call.name,{'move_hand','set_flexion'}))
        confirmationClock=tic;
        [currentIntent,detail]=agent_confirm_live_intent(...
            m,c,modelFile,applied,cursor);
        plannerMs=plannerMs+1000*toc(confirmationClock);
        if ~currentIntent
            call=struct('name','hold_position','arguments',struct());
            reason=['LLM respondio, pero ' detail];
        end
    end
    if strcmp(c.planner_mode,'llm') && any(strcmp(call.name,{'move_hand','set_flexion'}))
        stateClock=tic;
        state=agent_read_state(c);
        assert_state(state);
        stateMs=stateMs+1000*toc(stateClock);
    end
    if isfield(c,'should_stop'), drawnow; end
    if stop_requested(c), break; end
    validationClock=tic;
    try
        [frame,arguments]=agent_validate_tool(call,state,c);
    catch err
        reason=['Llamada rechazada: ' err.message];
        call=struct('name','hold_position','arguments',struct());
        frame='S'; arguments=struct();
    end
    validationMs=1000*toc(validationClock);
    if any(strcmp(call.name,{'move_hand','set_flexion'})) && strcmp(frame,'S')
        previousTool=call.name;
        call=struct('name','hold_position','arguments',struct());
        arguments=struct();
        applied=0;
        if strcmp(previousTool,'set_flexion')
            reason='Grado de flexion pedido ya alcanzado';
            if useLatch, latch=agent_gesture_latch('reached',latch); end
        elseif direction<0
            reason='Limite de apertura alcanzado; la mano ya esta abierta';
        else
            reason='Tope de cierre configurado o limite fisico alcanzado';
        end
    end
    if stop_requested(c), break; end
    sendClock=tic;
    agent_send_frame(frame,c);
    sendMs=1000*toc(sendClock);
    feedbackClock=tic;
    after=agent_read_state(c);
    assert_state(after);
    feedbackMs=1000*toc(feedbackClock);
    beforeCounts=position_vector(state);
    afterCounts=position_vector(after);
    used=used+1;
    rows(used,:)={k,direction,confidence,applied,string(call.name),...
        string(reason),string(jsonencode(arguments)),string(frame),...
        inferenceMs,1000*toc(cycleClock),...
        string(jsonencode(state.actuator_positions)),...
        string(jsonencode(after.actuator_positions)),...
        mean(abs(afterCounts-beforeCounts)),expectedDirection,...
        string(trialId),trialCycle,emgMav,...
        acquisitionMs,stateMs,plannerMs,validationMs,sendMs,feedbackMs,modelLoadMs};
    if isfield(c,'on_cycle')
        snapshot=struct('cycle',k,'prediction',direction,...
            'expected_direction',expectedDirection,...
            'trial_id',trialId,'trial_cycle',trialCycle,...
            'emg_mav',emgMav,'raw',raw,...
            'confidence',confidence,'tool',call.name,'reason',reason,...
            'frame',frame,'inference_ms',inferenceMs,...
            'cycle_ms',1000*toc(cycleClock),...
            'acquisition_ms',acquisitionMs,'state_ms',stateMs,...
            'planner_ms',plannerMs,'validation_ms',validationMs,...
            'send_ms',sendMs,'feedback_ms',feedbackMs,...
            'model_load_ms',modelLoadMs,...
            'positions',after.actuator_positions,'limits',after.limits);
        c.on_cycle(snapshot);
        drawnow;
    end
    pause(max(0,c.period_s-toc(cycleClock)));
end
results=cell2table(rows(1:used,:),'VariableNames',...
    {'cycle','prediction','confidence','applied_direction','tool','reason',...
    'arguments_json','frame','inference_ms','cycle_ms',...
    'positions_before_json','positions_after_json','mean_abs_delta_counts',...
    'expected_direction','trial_id','trial_cycle','emg_mav',...
    'acquisition_ms','state_ms','planner_ms','validation_ms',...
    'send_ms','feedback_ms','model_load_ms'});
folder=fileparts(c.output_csv);
if ~isfolder(folder), mkdir(folder); end
writetable(results,c.output_csv);
end

function counts=position_vector(state)
letters='ABCDEF'; counts=zeros(1,6);
for j=1:6, counts(j)=double(state.actuator_positions.(letters(j))); end
end

function [raw,cursor,stopped]=read_myo_window(mm,m,cursor,n,c)
deadline=tic;
raw=[]; stopped=false;
while true
    drawnow; % permite ejecutar el temporizador MyoMex y el boton Detener
    if stop_requested(c), stopped=true; return; end
    assert(isvalid(mm) && isvalid(m),'Myo desconectado.');
    count=size(m.emg_log,1);
    if count>=cursor+n
        % Para control en vivo se toma la ventana mas reciente. Si una
        % inferencia tarda demasiado, se omiten muestras antiguas.
        raw=double(m.emg_log(count-n+1:count,:));
        cursor=count;
        return
    end
    assert(toc(deadline)<3,...
        'No llegaron 40 muestras sEMG del Myo en 3 s. Comprueba Myo Connect y la conexion del brazalete.');
    pause(0.02);
end
end

function stopped=stop_requested(c)
stopped=false;
if isfield(c,'should_stop')
    stopped=logical(c.should_stop());
end
end

function delete_myo(mm)
if isvalid(mm)
    try, delete(mm); catch, end
end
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
