function verificar_herramientas_flexion()
% Pruebas del modo contextual: apertura(), cierre(), flexion(grado),
% mantener_posicion() y leer_codificadores(). Respuestas LLM simuladas.
% No usa red, Myo, simulador ni hardware.
root=fileparts(fileparts(mfilename('fullpath'))); addpath(fullfile(root,'agent-matlab'));
c=time_llm_config(); c.planner_mode='llm';
continuousLevels=c.context_prompt; % por defecto: 0 y 100 (movimiento continuo)
c.context_prompt='Niveles de la mano: abierta 0 %, media 50 %, cerrada 100 %.';
c.target='simulator'; c.endpoint='http://127.0.0.1:9'; % puerto cerrado: sin feedback real
c.llm_request_fcn=@fake;
replies={}; payloads={};

% 1) Peticion: herramientas del plan, contexto de tarea y % de cierre.
state=make_state(c,0);
replies={reply_tool('flexion','{"grado":45}')};
[call,reason,metrics]=agent_select_tool(1,0.9,state,c);
check(numel(payloads)==1,'Debe hacerse una sola consulta.');
replies={reply_tool('cierre','{}')}; payloads2=payloads; payloads={};
agent_select_tool(1,0.9,make_state(c,50),c);
check(strcmp(payloads{1}.messages{1}.content,payloads2{1}.messages{1}.content),...
    'Las instrucciones deben ser identicas entre consultas (cache del prefijo).');
payloads=payloads2;
names=tool_names(payloads{1});
check(isequal(names,{'cierre','flexion','mantener_posicion'}),...
    'Con intencion de cierre no se ofrece apertura().');
context=jsondecode(payloads{1}.messages{2}.content);
check(strcmp(context.intent,'close') && contains(context.task,'media 50') && ...
    context.closure_mean==0 && ~isfield(context,'closure_percent'),...
    'El mensaje debe traer intencion, cierre medio, niveles y tarea (sin detalle por dedo).');
systemPrompt=payloads{1}.messages{1}.content;
check(contains(systemPrompt,'## Rules') && contains(systemPrompt,'## Examples') && ...
    contains(systemPrompt,'-> flexion(grado=50)'),'Prompt estructurado con reglas y ejemplos.');
check(isequal(context.next_levels(:)',[50 100]),'next_levels desde 0 %% al cerrar: [50 100].');
check(payloads{1}.max_tokens==c.llm_max_tokens,'max_tokens del agente.');
check(strcmp(call.name,'set_flexion') && call.arguments.grado==45 && ...
    call.arguments.direction==1,'flexion(45) debe mapearse a set_flexion.');
check(contains(reason,'flexion(45)') && metrics.http_ms>=0,'Motivo de flexion.');

% 1b) Al abrir desde 75 %%: se ofrece apertura() y los niveles hacia abajo.
replies={reply_tool('flexion','{"grado":50}')}; payloads={};
agent_select_tool(-1,0.9,make_state(c,75),c);
check(isequal(tool_names(payloads{1}),{'apertura','flexion','mantener_posicion'}),'Herramientas al abrir.');
ctxOpen=jsondecode(payloads{1}.messages{2}.content);
check(isequal(ctxOpen.next_levels(:)',[50 0]),'next_levels al abrir desde 75 %%: [50 0].');
replies={reply_tool('mantener_posicion','{}')}; payloads={};
agent_select_tool(1,0.9,make_state(c,98),c);
ctxTop=jsondecode(payloads{1}.messages{2}.content);
check(isempty(ctxTop.next_levels),'Sin niveles por encima de 98 %% (tolerancia 5).');
check(~agent_gesture_latch('applies',agent_gesture_latch('store',agent_gesture_latch('empty'),...
    1,struct('name','hold_position','arguments',struct()),'LLM propuso apertura() contra la intencion de cierre'),1),...
    'Una respuesta invalida no debe fijarse para el gesto.');

% 2) La flexion avanza en pasos acotados y se detiene en el 45 %.
s=state; steps=0;
while true
    frame=agent_validate_tool(call,s,c);
    if strcmp(frame,'S'), break; end
    s=apply_frame(s,frame); steps=steps+1;
    check(steps<50,'La flexion no converge.');
end
for key='ABCDEF'
    lim=s.limits.(key); goal=round(lim.min+0.45*(lim.max-lim.min));
    check(s.actuator_positions.(key)==goal,'Eje %s no llego al 45 %%.',key);
end
check(steps==ceil(45/(100*c.speed_fraction_per_second*c.period_s)),...
    'Numero de pasos inesperado: %d.',steps);

% 3) Grado ya superado con intencion de cierre: no abre, mantiene.
frame=agent_validate_tool(call,make_state(c,60),c);
check(strcmp(frame,'S'),'Con 60 %% y flexion(45) de cierre debe mantener.');

% 4) Apertura parcial: flexion(20) con intencion de abrir desde 80 %.
open=struct('name','set_flexion','arguments',struct('direction',-1,'grado',20,...
    'speed_fraction_per_second',c.speed_fraction_per_second));
s=make_state(c,80);
for k=1:20
    frame=agent_validate_tool(open,s,c); if strcmp(frame,'S'), break; end
    s=apply_frame(s,frame);
end
check(s.actuator_positions.A==round(0.20*600),'La apertura parcial debe parar en 20 %%.');

% 5) El tope de cierre configurado manda sobre el grado del LLM.
capped=c; capped.max_closure_percent=70;
high=struct('name','set_flexion','arguments',struct('direction',1,'grado',95,...
    'speed_fraction_per_second',c.speed_fraction_per_second));
s=make_state(capped,0);
for k=1:30
    frame=agent_validate_tool(high,s,capped); if strcmp(frame,'S'), break; end
    s=apply_frame(s,frame);
end
check(s.actuator_positions.A==floor(0.70*600),'El tope de 70 %% no se respeto.');

% 6) Respuestas invalidas o contrarias a la intencion -> mantener posicion.
cases={ {'cierre','{}',-1,'contra la intencion'},...
        {'apertura','{}',1,'contra la intencion'},...
        {'flexion','{"grado":150}',1,'fuera de 0-100'},...
        {'flexion','{}',1,'omitio el grado'},...
        {'mover_dedo','{}',1,'no permitida'},...
        {'mantener_posicion','{}',1,'mantener_posicion'} };
for i=1:numel(cases)
    item=cases{i}; replies={reply_tool(item{1},item{2})}; payloads={};
    [call,reason]=agent_select_tool(item{3},0.9,make_state(c,50),c);
    check(strcmp(call.name,'hold_position') && contains(reason,item{4}),...
        'Caso %s: se esperaba retencion (%s).',item{1},reason);
end

% 7) cierre()/apertura() validos.
replies={reply_tool('cierre','{}')}; call=agent_select_tool(1,0.9,state,c);
check(strcmp(call.name,'move_hand') && call.arguments.direction==1,'cierre() valido.');
replies={reply_tool('apertura','')}; call=agent_select_tool(-1,0.9,make_state(c,50),c);
check(strcmp(call.name,'move_hand') && call.arguments.direction==-1,'apertura() valida.');

% 8) Argumentos como objeto (Ollama) y grado decimal.
replies={reply_tool('flexion',struct('grado',62.4))};
call=agent_select_tool(1,0.9,state,c);
check(strcmp(call.name,'set_flexion') && call.arguments.grado==62,'Argumentos objeto.');

% 9) Varias herramientas a la vez -> invalido.
r=reply_tool('cierre','{}'); r.choices.message.tool_calls=[r.choices.message.tool_calls r.choices.message.tool_calls];
replies={r}; [call,reason]=agent_select_tool(1,0.9,state,c);
check(strcmp(call.name,'hold_position') && contains(reason,'varias'),'Varias herramientas.');

% 10) Sin estado en el prompt: el LLM consulta leer_codificadores().
c2=c; c2.llm_state_in_prompt=false;
replies={reply_tool('leer_codificadores','{}'),reply_tool('flexion','{"grado":70}')}; payloads={};
[call,reason,metrics]=agent_select_tool(1,0.9,make_state(c2,30),c2);
check(numel(payloads)==2,'Debe haber dos consultas.');
check(any(strcmp(tool_names(payloads{1}),'leer_codificadores')),'Falta leer_codificadores.');
first=jsondecode(payloads{1}.messages{2}.content);
check(~isfield(first,'closure_percent'),'El primer prompt no debe incluir posiciones.');
msgs=payloads{2}.messages;
check(numel(msgs)==4 && strcmp(msgs{4}.role,'tool') && ...
    strcmp(msgs{4}.tool_call_id,'call_1'),'Resultado de herramienta mal formado.');
result=jsondecode(msgs{4}.content);
check(result.closure_percent.A==30 && result.closure_mean==30,'leer_codificadores debe devolver 30 %%.');
check(strcmp(call.name,'set_flexion') && call.arguments.grado==70 && ...
    contains(reason,'tras leer_codificadores'),'Flexion tras leer codificadores.');
check(metrics.prompt_tokens==400,'Los tokens deben sumarse entre consultas.');

% 11) leer_codificadores sin fin -> retencion. Con estado en prompt -> invalido.
replies={reply_tool('leer_codificadores','{}'),reply_tool('leer_codificadores','{}')};
[call,reason]=agent_select_tool(1,0.9,make_state(c2,30),c2);
check(strcmp(call.name,'hold_position') && contains(reason,'agoto'),'Consultas agotadas.');
replies={reply_tool('leer_codificadores','{}')};
[call,reason]=agent_select_tool(1,0.9,state,c);
check(strcmp(call.name,'hold_position') && contains(reason,'no esta disponible'),...
    'leer_codificadores no ofrecido.');

% 12) Reposo/baja confianza/sin recorrido: no se consulta al LLM.
payloads={}; replies={reply_tool('cierre','{}')};
agent_select_tool(0,0.9,state,c); agent_select_tool(1,0.1,state,c);
call=agent_select_tool(1,0.9,make_state(c,100),c);
check(isempty(payloads) && strcmp(call.name,'hold_position'),'No debe consultar al LLM.');

% 13) move_hand conserva exactamente el comportamiento anterior.
rng(7);
for k=1:400
    cc=c; cc.max_closure_percent=randi([0 100]);
    s=make_state(cc,0);
    for key='ABCDEF'
        lim=s.limits.(key); s.actuator_positions.(key)=randi([lim.min lim.max]);
    end
    mv=struct('name','move_hand','arguments',struct('direction',2*randi([0 1])-1,...
        'speed_fraction_per_second',cc.speed_fraction_per_second*(0.01+0.99*rand())));
    check(strcmp(agent_validate_tool(mv,s,cc),legacy_move(mv,s,cc)),...
        'move_hand difiere del validador anterior.');
end
% 14) Objetivo por gesto: cerrar hasta media, relajar, cerrar del todo,
% abrir hasta media, relajar y volver a abrir. El LLM simulado elige el
% siguiente nivel {0,50,100}; solo debe consultarse una vez por gesto.
cg=c; cg.llm_request_fcn=@level_llm; llmCalls=0;
s=make_state(cg,0); latch=agent_gesture_latch('empty'); pending=0; votes=0;
plan={ {1,15,50}, {0,4,50}, {1,15,100}, {0,4,100}, {-1,15,50}, {0,4,50}, {-1,15,0} };
for p=1:numel(plan)
    [intent,count,expected]=plan{p}{:};
    for k=1:count
        if intent==pending, votes=votes+1; else, pending=intent; votes=1; end
        applied=0; if intent~=0 && votes>=cg.required_votes, applied=intent; end
        latch=agent_gesture_latch('update',latch,pending,votes,applied,cg);
        if agent_gesture_latch('applies',latch,applied)
            call=latch.call;
        else
            [call,reason]=agent_select_tool(applied,0.9,s,cg);
            latch=agent_gesture_latch('store',latch,applied,call,reason);
        end
        frame=agent_validate_tool(call,s,cg);
        if ~strcmp(frame,'S'), s=apply_frame(s,frame); end
    end
    level=mean_closure(s);
    check(abs(level-expected)<=1,'Tramo %d: se esperaba %d %%, hay %.1f %%.',p,expected,level);
end
check(llmCalls==4,'Debe consultarse al LLM una vez por gesto (hubo %d).',llmCalls);
check(~agent_gesture_latch('applies',agent_gesture_latch('update',...
    agent_gesture_latch('store',agent_gesture_latch('empty'),1,call,'LLM selecciono cierre()'),-1,3,-1,cg),-1),...
    'Invertir la direccion debe liberar el objetivo.');

% 15) Contraccion sostenida: llega a 50, espera level_dwell_cycles y sigue a 100.
cg=c; cg.llm_request_fcn=@level_llm; llmCalls=0; cg.level_dwell_cycles=5;
s=make_state(cg,0); latch=agent_gesture_latch('empty'); pending=0; votes=0; trace=[];
for k=1:40
    if pending==1, votes=votes+1; else, pending=1; votes=1; end
    applied=0; if votes>=cg.required_votes, applied=1; end
    latch=agent_gesture_latch('update',latch,pending,votes,applied,cg);
    if agent_gesture_latch('applies',latch,applied)
        call=latch.call;
    else
        [call,reason]=agent_select_tool(applied,0.9,s,cg);
        latch=agent_gesture_latch('store',latch,applied,call,reason);
    end
    frame=agent_validate_tool(call,s,cg);
    if strcmp(frame,'S') && strcmp(call.name,'set_flexion')
        latch=agent_gesture_latch('reached',latch);
    elseif ~strcmp(frame,'S')
        s=apply_frame(s,frame);
    end
    trace(end+1)=mean_closure(s); %#ok<AGROW>
end
firstHalf=find(abs(trace-50)<=1,1); firstFull=find(abs(trace-100)<=1,1);
check(~isempty(firstHalf) && ~isempty(firstFull) && firstFull>firstHalf+cg.level_dwell_cycles,...
    'Con la contraccion sostenida debe parar en 50 y luego seguir a 100.');
check(llmCalls==2 && abs(trace(end)-100)<=1,'Dos consultas (50 y 100) y la mano queda en 100 (hubo %d).',llmCalls);

% 16) Por defecto (0 y 100): movimiento continuo como el validado. Se detiene
% donde el usuario relaja y la siguiente contraccion continua hasta 100.
cg=c; cg.context_prompt=continuousLevels; cg.llm_request_fcn=@level_llm; llmCalls=0;
s=make_state(cg,0); latch=agent_gesture_latch('empty'); pending=0; votes=0;
plan={ {1,6}, {0,4}, {1,15} }; levelsAfter=[];
for p=1:numel(plan)
    [intent,count]=plan{p}{:};
    for k=1:count
        if intent==pending, votes=votes+1; else, pending=intent; votes=1; end
        applied=0; if intent~=0 && votes>=cg.required_votes, applied=intent; end
        latch=agent_gesture_latch('update',latch,pending,votes,applied,cg);
        if agent_gesture_latch('applies',latch,applied), call=latch.call;
        else
            [call,reason]=agent_select_tool(applied,0.9,s,cg);
            latch=agent_gesture_latch('store',latch,applied,call,reason);
        end
        frame=agent_validate_tool(call,s,cg);
        if ~strcmp(frame,'S'), s=apply_frame(s,frame); end
    end
    levelsAfter(end+1)=mean_closure(s); %#ok<AGROW>
end
check(levelsAfter(1)>5 && levelsAfter(1)<95 && abs(levelsAfter(2)-levelsAfter(1))<1e-6 && ...
    abs(levelsAfter(3)-100)<=1,'Continuo: parar al relajar en un punto intermedio y luego llegar a 100.');
check(llmCalls==2,'Continuo: una consulta por gesto (hubo %d).',llmCalls);

% 17) Retroalimentacion: el resultado medido de la decision anterior va en el mensaje.
cf=c; cf.llm_feedback=struct('decision','cierre()','target_pct',100,'closure_pct',48.4,'reached',false);
replies={reply_tool('apertura','{}')}; payloads={};
agent_select_tool(-1,0.9,make_state(cf,48),cf);
ctxFeedback=jsondecode(payloads{1}.messages{2}.content);
check(isfield(ctxFeedback,'previous') && strcmp(ctxFeedback.previous.decision,'cierre()') && ...
    ctxFeedback.previous.closure_pct==48 && ~ctxFeedback.previous.reached,...
    'El mensaje debe incluir previous con la posicion medida.');
check(contains(payloads{1}.messages{1}.content,'previous (optional)'),'El prompt explica previous.');

fprintf('FLEXION_TOOLS_OK: herramientas, flexion(grado), limites, leer_codificadores e invalidos.\n');

    function reply=level_llm(body)
        % LLM simulado que sigue las reglas del prompt: primer valor de next_levels.
        llmCalls=llmCalls+1;
        ctx=jsondecode(body.messages{2}.content);
        nextLevel=[]; if ~isempty(ctx.next_levels), nextLevel=ctx.next_levels(1); end
        if isempty(nextLevel), reply=reply_tool('mantener_posicion','{}');
        elseif nextLevel==100, reply=reply_tool('cierre','{}');
        elseif nextLevel==0, reply=reply_tool('apertura','{}');
        else, reply=reply_tool('flexion',sprintf('{"grado":%d}',nextLevel));
        end
    end

    function reply=fake(body)
        payloads{end+1}=body;
        check(~isempty(replies),'No quedan respuestas simuladas.');
        reply=replies{1}; replies(1)=[];
    end
end

function r=reply_tool(name,args)
fn=struct('name',name,'arguments',args);
r=struct('choices',struct('message',struct('role','assistant',...
    'tool_calls',struct('id','call_1','type','function','function',fn))),...
    'usage',struct('prompt_tokens',200,'completion_tokens',12));
end

function value=mean_closure(state)
values=zeros(1,6); letters='ABCDEF';
for j=1:6
    lim=state.limits.(letters(j));
    values(j)=100*(state.actuator_positions.(letters(j))-lim.min)/(lim.max-lim.min);
end
value=mean(values);
end

function names=tool_names(body)
names=cellfun(@(t) t.function.name,body.tools,'UniformOutput',false);
end

function state=make_state(c,percent)
state=struct();
for key='ABCDEF'
    bound=c.hardware_limits.(key);
    state.limits.(key)=struct('min',bound(1),'max',bound(2));
    state.actuator_positions.(key)=round(bound(1)+percent/100*(bound(2)-bound(1)));
end
end

function state=apply_frame(state,frame)
parts=strsplit(frame,',');
for i=1:numel(parts)
    state.actuator_positions.(parts{i}(1))=str2double(parts{i}(2:end));
end
end

function check(condition,message,varargin)
if ~condition, error('verificar:flexion',message,varargin{:}); end
end

function frame=legacy_move(call,state,c)
% Copia del validador previo a set_flexion (solo move_hand) para regresion.
frame='S'; args=call.arguments;
direction=double(args.direction); speed=double(args.speed_fraction_per_second);
closure=double(c.max_closure_percent);
letters='ABCDEF'; tokens=cell(1,6); changed=false;
for j=1:6
    key=letters(j); lim=state.limits.(key);
    current=double(state.actuator_positions.(key));
    span=double(lim.max-lim.min);
    delta=floor(speed*c.period_s*span+1e-9);
    target=round(min(lim.max,max(lim.min,current+direction*delta)));
    softMax=floor(double(lim.min)+closure/100*span);
    if direction>0
        if current>=softMax, target=round(current); else, target=min(target,softMax); end
    end
    changed=changed || target~=round(current);
    tokens{j}=sprintf('%c%d',key,target);
end
if changed, frame=strjoin(tokens,','); end
end
