function [body,possible,closure]=agent_llm_request(direction,confidence,state,c)
% Construye la peticion de tool calling. MATLAB valida localmente siempre.
%   Herramientas: apertura() o cierre() segun la intencion, flexion(grado),
%   mantener_posicion() y leer_codificadores() si el estado no va en el prompt.
% closure: struct con el % de cierre (0 abierto, 100 cerrado) de cada eje habilitado.
possible=false; enabled=''; maxClosure=c.max_closure_percent; closure=struct();
for key='ABCDEF'
    if ~agent_actuator_enabled(c,key), continue; end
    enabled(end+1)=key; %#ok<AGROW>
    lim=state.limits.(key); current=double(state.actuator_positions.(key));
    span=double(lim.max-lim.min);
    softMax=floor(double(lim.min)+maxClosure/100*span);
    possible=possible||(direction>0&&current<softMax)||(direction<0&&current>lim.min);
    closure.(key)=round(100*(current-double(lim.min))/max(span,1));
end
emptySchema=struct('type','object','properties',struct());
intentNames={'open','rest','close'};
candidates=NaN; closureMean=NaN;
values=struct2cell(closure);
if c.llm_state_in_prompt && ~isempty(values)
    closureMean=round(mean([values{:}]));
    % Niveles del contexto en la direccion de la intencion, el mas
    % cercano primero. El LLM elige la herramienta; MATLAB ordena candidatos.
    candidates=next_levels(c,closureMean,direction);
end
if ~any(isnan(candidates))
    % Prompt estructurado: instrucciones fijas (cacheables) y un mensaje
    % de usuario corto con solo los datos de este gesto.
    context=struct('intent',intentNames{direction+2},'closure_mean',closureMean,...
        'next_levels',{num2cell(candidates)});
    context=add_feedback(context,c);
    context.task=char(c.context_prompt);
    system=structured_prompt();
else
    % Sin niveles legibles en el texto (o con leer_codificadores): el LLM
    % debe deducir el siguiente nivel a partir de la tarea.
    context=struct('intent',intentNames{direction+2},...
        'confidence',round(confidence,3),'task',char(c.context_prompt),...
        'max_closure_percent',maxClosure,'movement_possible',possible);
    if c.llm_state_in_prompt
        context.closure_percent=closure;
        if isfinite(closureMean), context.closure_mean=closureMean; end
    end
    system=['Prosthetic hand planner. intent comes from a sEMG classifier; never contradict it. ' ...
        'Closure %: 0 open, 100 closed; task lists the allowed levels. ' ...
        'Pick the NEXT allowed level in the intent direction from closure_mean ' ...
        '(close: nearest above, open: nearest below; within ' num2str(level_tolerance(c)) ...
        ' points = reached). One tool call, no text: flexion(grado) for an intermediate level, ' ...
        'cierre() for 100, apertura() for 0, mantener_posicion() if no level remains.'];
end
if ~c.llm_state_in_prompt
    system=[system ' Call leer_codificadores() first to get closure_mean.'];
end
gradeSchema=struct('type','object','properties',struct('grado',struct(...
    'type','integer','minimum',0,'maximum',100)),...
    'required',{{'grado'}});
% Solo se ofrecen herramientas compatibles con la intencion: el LLM no
% puede elegir abrir cuando el sEMG indica cerrar (ni al reves).
if direction>0
    tools={tool('cierre','Go to 100 % (closed)',emptySchema)};
else
    tools={tool('apertura','Go to 0 % (open)',emptySchema)};
end
tools=[tools,{tool('flexion','Go to closure level grado %',gradeSchema),...
    tool('mantener_posicion','Hold',emptySchema)}];
if ~c.llm_state_in_prompt
    tools{end+1}=tool('leer_codificadores','Read finger closure % from encoders',emptySchema);
end
maxTokens=c.llm_max_tokens;
% Servidor remoto: otros modelos (p. ej. Gemma) escriben la llamada a la
% herramienta con mas tokens; el limite propio evita cortar la respuesta.
if isfield(c,'llm_provider') && strcmp(c.llm_provider,'remote') && isfield(c,'llm_remote_max_tokens')
    maxTokens=max(maxTokens,c.llm_remote_max_tokens);
end
body=struct('model',c.llm_model,'temperature',0,'max_tokens',maxTokens,...
    'stream',false,'messages',{{struct('role','system','content',system),...
    struct('role','user','content',jsonencode(context))}},...
    'tools',{tools},'tool_choice','auto');
if isfield(c,'llm_provider')&&strcmp(c.llm_provider,'ollama')
    body=rmfield(body,'tool_choice');
end
end

function text=structured_prompt()
% Instrucciones del agente: rol, entradas, herramientas, reglas y ejemplos.
% Son identicas en cada consulta para que LM Studio reutilice su cache.
lines={
'## Role'
['You are the decision layer of a myoelectric prosthetic hand. A sEMG classifier has ' ...
 'already detected and validated the user''s intent. You choose the target level for ' ...
 'this gesture by calling exactly one tool.']
''
'## Input (JSON in the user message)'
'- intent: "close" or "open". Always follow it.'
'- closure_mean: current hand closure in percent (0 = fully open, 100 = fully closed).'
'- next_levels: allowed target levels in the intent direction, nearest first, already within the safety limits.'
'- previous (optional): measured result of your last decision: decision, target_pct, closure_pct read from the hand encoders, reached (true or false). It is feedback only; the rules below still decide.'
'- task: the user''s description of the hand levels.'
''
'## Tools'
'- flexion(grado): go to an intermediate level.'
'- cierre(): go to 100 (fully closed). Offered only when intent is close.'
'- apertura(): go to 0 (fully open). Offered only when intent is open.'
'- mantener_posicion(): keep the current position.'
''
'## Rules'
'1. target = the first number in next_levels.'
'2. If target is 100, call cierre(). If target is 0, call apertura().'
'3. Otherwise call flexion with grado = target.'
'4. If next_levels is empty, call mantener_posicion().'
'5. Call exactly one tool. Do not write any text.'
''
'## Examples'
'{"intent":"close","closure_mean":0,"next_levels":[50,100]} -> flexion(grado=50)'
'{"intent":"close","closure_mean":50,"next_levels":[100]} -> cierre()'
'{"intent":"open","closure_mean":100,"next_levels":[50,0]} -> flexion(grado=50)'
'{"intent":"open","closure_mean":50,"next_levels":[0]} -> apertura()'
'{"intent":"close","closure_mean":48,"next_levels":[100],"previous":{"decision":"cierre()","target_pct":100,"closure_pct":48,"reached":false}} -> cierre()'
'{"intent":"close","closure_mean":100,"next_levels":[]} -> mantener_posicion()'
};
text=strjoin(lines,newline);
end

function context=add_feedback(context,c)
% Resultado medido de la decision anterior del LLM (lo arma la sesion con la
% posicion leida de los encoders o del simulador). Cierra el bucle del plan.
if ~isfield(c,'llm_feedback') || isempty(c.llm_feedback) || ~isstruct(c.llm_feedback), return; end
feedback=c.llm_feedback;
context.previous=struct('decision',char(feedback.decision),...
    'target_pct',round(double(feedback.target_pct)),...
    'closure_pct',round(double(feedback.closure_pct)),...
    'reached',logical(feedback.reached));
end

function levels=next_levels(c,closureMean,direction)
% Niveles escritos en el contexto ("... 0 %, 50 %, 100 %") en la direccion
% de la intencion, el mas cercano primero. NaN si el texto no trae niveles.
tokens=regexp(char(c.context_prompt),'(\d+(?:\.\d+)?)\s*%','tokens');
if isempty(tokens), levels=NaN; return; end
levelsAll=unique(cellfun(@(x) str2double(x{1}),tokens));
levelsAll=levelsAll(levelsAll>=0);
% Con un tope de cierre menor a 100 %, los niveles superiores se convierten en
% el tope (p. ej. "cerrada 100 %" con tope 80 -> 80). Antes se descartaban y,
% al cerrar, el LLM recibia next_levels vacio e improvisaba un nivel.
levelsAll=unique(min(levelsAll,c.max_closure_percent));
tolerance=level_tolerance(c);
if direction>0
    levels=sort(levelsAll(levelsAll>closureMean+tolerance),'ascend');
else
    levels=sort(levelsAll(levelsAll<closureMean-tolerance),'descend');
end
levels=reshape(levels,1,[]);
end

function value=level_tolerance(c)
value=5;
if isfield(c,'level_tolerance_percent'), value=c.level_tolerance_percent; end
end

function item=tool(name,description,parameters)
item=struct('type','function','function',struct('name',name,...
    'description',description,'parameters',parameters));
end
