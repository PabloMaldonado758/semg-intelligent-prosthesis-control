function [call,reason,metrics]=agent_select_tool(direction,confidence,state,c)
% El agente selecciona una herramienta estructurada; nunca expone comandos
% de firmware al modelo. Modo llm: seleccion mediante una API compatible
% con OpenAI (LM Studio u Ollama).
%
% Herramientas internas que valida agent_validate_tool:
%   hold_position()                                   -> trama S
%   move_hand(direction, speed_fraction_per_second)   -> paso hacia abierto/tope
%   set_flexion(direction, grado, speed_fraction_per_second)
%                                                     -> paso hacia un % de cierre
% Herramientas que ve el LLM en modo contextual: cierre(), apertura(),
% flexion(grado), mantener_posicion() y, si el estado no va en el prompt,
% leer_codificadores().
call=hold();
totalClock=tic;
metrics=struct('total_ms',0,'http_ms',0,'payload_bytes',0,...
    'prompt_tokens',NaN,'completion_tokens',NaN);
reason='reposo, baja confianza o votos insuficientes';
if direction==0||confidence<c.min_confidence, return; end
if strcmp(c.planner_mode,'validated')
    call=move(direction,c);
    reason='Time-LLM + planificador validado';
    return
end
assert(strcmp(c.planner_mode,'llm'),'Modo de planificador desconocido.');
try
    [body,possible]=agent_llm_request(direction,confidence,state,c);
    if ~possible
        reason='Sin recorrido disponible; retencion local sin consulta LLM';
        metrics.total_ms=1000*toc(totalClock); return
    end
    rounds=1;
    if isfield(c,'llm_max_tool_rounds'), rounds=max(1,c.llm_max_tool_rounds); end
    readEncoders=false;
    for attempt=1:rounds
        [reply,metrics]=send_request(body,c,metrics);
        [name,args,item,count]=parse_reply(reply);
        if count>1
            reason='LLM devolvio varias herramientas; respuesta invalida';
            metrics.total_ms=1000*toc(totalClock); return
        end
        if ~strcmp(name,'leer_codificadores'), break; end
        if c.llm_state_in_prompt
            reason='LLM pidio leer_codificadores, que no esta disponible en este modo';
            metrics.total_ms=1000*toc(totalClock); return
        end
        if attempt==rounds
            reason='LLM agoto las consultas sin elegir una accion';
            metrics.total_ms=1000*toc(totalClock); return
        end
        readEncoders=true;
        fresh=read_encoders(state,c);
        [~,~,closure]=agent_llm_request(direction,confidence,fresh,c);
        body=append_tool_result(body,item,closure);
    end
    metrics.total_ms=1000*toc(totalClock);
    [call,reason]=map_contextual(name,args,direction,c);
    [call,reason]=check_flexion_direction(call,reason,direction,state,c);
    if readEncoders, reason=[reason ' (tras leer_codificadores)']; end
catch err
    metrics.total_ms=1000*toc(totalClock);
    call=hold();
    reason=['LLM no disponible o respuesta invalida: ' err.message];
end
end

function [reply,metrics]=send_request(body,c,metrics)
metrics.payload_bytes=metrics.payload_bytes+...
    numel(unicode2native(jsonencode(body),'UTF-8'));
requestClock=tic;
try
    if isfield(c,'llm_request_fcn')
        reply=c.llm_request_fcn(body);
    else
        reply=webwrite(c.llm_url,jsonencode(body),agent_llm_weboptions(c,...
            c.llm_timeout_s,'MediaType','application/json','ContentType','json'));
    end
catch err
    metrics.http_ms=metrics.http_ms+1000*toc(requestClock);
    rethrow(err);
end
metrics.http_ms=metrics.http_ms+1000*toc(requestClock);
if isfield(reply,'usage')
    metrics.prompt_tokens=add_tokens(metrics.prompt_tokens,reply.usage,'prompt_tokens');
    metrics.completion_tokens=add_tokens(metrics.completion_tokens,reply.usage,'completion_tokens');
end
end

function total=add_tokens(total,usage,field)
if ~isfield(usage,field) || isempty(usage.(field)), return; end
value=double(usage.(field));
if isnan(total), total=value; else, total=total+value; end
end

function [name,args,item,count]=parse_reply(reply)
message=reply.choices(1).message;
if iscell(message), message=message{1}; end
item=[];
if isfield(message,'tool_calls') && ~isempty(message.tool_calls)
    count=numel(message.tool_calls);
    item=message.tool_calls;
    if iscell(item), item=item{1}; else, item=item(1); end
    name=char(item.function.name);
    raw=[];
    if isfield(item.function,'arguments'), raw=item.function.arguments; end
    args=decode_args(raw);
else
    count=1;
    content='';
    if isfield(message,'content') && ~isempty(message.content), content=strtrim(char(message.content)); end
    if isempty(content) || content(1)~='{'
        finish='';
        if isfield(reply.choices(1),'finish_reason'), finish=char(reply.choices(1).finish_reason); end
        if strcmp(finish,'length')
            error(['El modelo no completo la llamada: se agotaron los max_tokens. ' ...
                'Suba llm_max_tokens en time_llm_config.']);
        end
        error('El modelo respondio sin llamar a una herramienta (texto: "%s", fin: %s).',...
            content(1:min(end,60)),finish);
    end
    parsed=jsondecode(content);
    name=char(parsed.name);
    raw=[];
    if isfield(parsed,'arguments'), raw=parsed.arguments; end
    args=decode_args(raw);
end
end

function args=decode_args(raw)
% OpenAI envia los argumentos como texto JSON; Ollama puede enviar un objeto.
if isstruct(raw), args=raw; return; end
if isempty(raw), args=struct(); return; end
text=strtrim(char(raw));
if isempty(text), args=struct(); return; end
args=jsondecode(text);
if isempty(args), args=struct(); end
end

function state=read_encoders(state,c)
% Telemetria nueva cuando el destino responde por HTTP. Con USB serie el
% puerto pertenece al cliente MATLAB: se usa la lectura del inicio del ciclo.
if strcmp(c.target,'hardware') && strcmp(c.hardware_mode,'serial'), return; end
try
    fresh=agent_read_state(c);
    if isfield(fresh,'actuator_positions') && isfield(fresh,'limits'), state=fresh; end
catch
end
end

function body=append_tool_result(body,item,closure)
callId='call_leer_codificadores';
if isstruct(item) && isfield(item,'id') && ~isempty(item.id), callId=char(item.id); end
if ~isstruct(item)
    item=struct('id',callId,'type','function','function',...
        struct('name','leer_codificadores','arguments','{}'));
end
body.messages{end+1}=struct('role','assistant','content','',...
    'tool_calls',{{item}});
body.messages{end+1}=struct('role','tool','tool_call_id',callId,...
    'name','leer_codificadores',...
    'content',jsonencode(closure_summary(closure)));
end

function summary=closure_summary(closure)
summary=struct('closure_percent',closure);
values=struct2cell(closure);
if ~isempty(values), summary.closure_mean=round(mean([values{:}])); end
end

function [call,reason]=map_contextual(name,args,direction,c)
call=hold();
switch name
    case {'mantener_posicion','hold_position'}
        reason='LLM solicito mantener_posicion';
    case 'cierre'
        if direction~=1
            reason='LLM propuso cierre() contra la intencion de apertura'; return
        end
        call=move(1,c); reason='LLM selecciono cierre()';
    case 'apertura'
        if direction~=-1
            reason='LLM propuso apertura() contra la intencion de cierre'; return
        end
        call=move(-1,c); reason='LLM selecciono apertura()';
    case 'flexion'
        if ~isstruct(args) || ~isfield(args,'grado')
            reason='LLM omitio el grado de flexion'; return
        end
        grado=scalar_number(args.grado);
        if ~isfinite(grado) || grado<0 || grado>100
            reason='LLM propuso un grado de flexion fuera de 0-100'; return
        end
        grado=round(grado);
        call=struct('name','set_flexion','arguments',struct('direction',direction,...
            'grado',grado,'speed_fraction_per_second',c.speed_fraction_per_second));
        reason=sprintf('LLM selecciono flexion(%d)',grado);
    otherwise
        reason=sprintf('LLM devolvio una herramienta no permitida: %s',name);
end
end

function call=hold()
call=struct('name','hold_position','arguments',struct());
end

function [call,reason]=check_flexion_direction(call,reason,direction,state,c)
% flexion(grado) debe ir en la direccion de la intencion: al abrir, un grado
% menor que el cierre actual; al cerrar, uno mayor. Si no, se rechaza (la
% decision no se fija y el ciclo siguiente vuelve a consultar).
if ~strcmp(call.name,'set_flexion'), return; end
closure=[];
for key='ABCDEF'
    if ~agent_actuator_enabled(c,key), continue; end
    lim=state.limits.(key); span=max(double(lim.max-lim.min),1);
    closure(end+1)=100*(double(state.actuator_positions.(key))-double(lim.min))/span; %#ok<AGROW>
end
if isempty(closure), return; end
current=mean(closure); grado=call.arguments.grado;
tolerance=5; if isfield(c,'level_tolerance_percent'), tolerance=c.level_tolerance_percent; end
if (direction<0 && grado>=current-tolerance) || (direction>0 && grado<=current+tolerance)
    names={'apertura','','cierre'};
    reason=sprintf('LLM propuso flexion(%d) contra la intencion de %s (cierre actual %.0f %%)',...
        round(grado),names{direction+2},current);
    call=hold();
end
end

function call=move(direction,c)
call=struct('name','move_hand','arguments',struct('direction',direction,...
    'speed_fraction_per_second',c.speed_fraction_per_second));
end

function value=scalar_number(input)
value=NaN;
if isnumeric(input) && isscalar(input), value=double(input); end
if (ischar(input) || isstring(input)) && isscalar(string(input))
    value=str2double(string(input));
end
end
