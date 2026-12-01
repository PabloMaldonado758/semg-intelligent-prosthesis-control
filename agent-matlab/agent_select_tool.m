function [call,reason,metrics]=agent_select_tool(direction,confidence,state,c)
% El agente selecciona una herramienta estructurada; nunca expone comandos
% de firmware al modelo. Modo llm: seleccion mediante LM Studio compatible.
call=struct('name','hold_position','arguments',struct());
totalClock=tic;
metrics=struct('total_ms',0,'http_ms',0,'payload_bytes',0,...
    'prompt_tokens',NaN,'completion_tokens',NaN);
reason='reposo, baja confianza o votos insuficientes';
if direction==0||confidence<c.min_confidence, return; end
if strcmp(c.planner_mode,'validated')
    call=struct('name','move_hand','arguments',struct('direction',direction,...
        'speed_fraction_per_second',c.speed_fraction_per_second));
    if strcmp(c.model_mode,'baseline')
        reason='Linea base + planificador validado';
    elseif strcmp(c.model_mode,'time_llm_v1')
        reason='Time-LLM original + planificador validado';
    else
        reason='Time-LLM mejorado + planificador validado';
    end
    return
end
assert(strcmp(c.planner_mode,'llm'),'Modo de planificador desconocido.');
try
    [body,possible]=agent_llm_request(direction,confidence,state,c);
    if ~possible
        reason='Sin recorrido disponible; retencion local sin consulta LLM';
        metrics.total_ms=1000*toc(totalClock); return
    end
    metrics.payload_bytes=numel(unicode2native(jsonencode(body),'UTF-8'));
    requestClock=tic;
    if isfield(c,'llm_request_fcn')
        reply=c.llm_request_fcn(body);
    else
        reply=webwrite(c.llm_url,jsonencode(body),...
        weboptions('MediaType','application/json','ContentType','json',...
        'Timeout',c.llm_timeout_s));
    end
    metrics.http_ms=1000*toc(requestClock);
    metrics.total_ms=1000*toc(totalClock);
    if isfield(reply,'usage')
        if isfield(reply.usage,'prompt_tokens'), metrics.prompt_tokens=reply.usage.prompt_tokens; end
        if isfield(reply.usage,'completion_tokens'), metrics.completion_tokens=reply.usage.completion_tokens; end
    end
    message=reply.choices(1).message;
    if isfield(message,'tool_calls') && ~isempty(message.tool_calls)
        if numel(message.tool_calls)~=1
            reason='LLM devolvio varias herramientas; respuesta invalida'; return
        end
        item=message.tool_calls;
        if iscell(item), item=item{1}; else, item=item(1); end
        name=char(item.function.name);
        args=jsondecode(char(item.function.arguments));
    else
        parsed=jsondecode(char(message.content));
        name=char(parsed.name); args=parsed.arguments;
    end
    if strcmp(name,'hold_position')
        reason='LLM solicito retencion'; return
    end
    if strcmp(name,'move_hand')&&c.llm_compact_tool_args&&isstruct(args)&&isscalar(args)&&isempty(fieldnames(args))
        args=struct('direction',direction,'speed_fraction_per_second',c.speed_fraction_per_second);
    end
    if ~strcmp(name,'move_hand') || ~isstruct(args) || ...
            ~isfield(args,'direction')
        reason='LLM devolvio una herramienta o direccion no permitida'; return
    end
    proposed=scalar_number(args.direction);
    if ~isfinite(proposed) || proposed~=direction
        reason='LLM propuso una direccion distinta a la estimada'; return
    end
    args.direction=proposed;
    if ~isfield(args,'speed_fraction_per_second')
        reason='LLM omitio la velocidad'; return
    end
    speed=scalar_number(args.speed_fraction_per_second);
    if ~isfinite(speed) || speed<=0 || speed>c.speed_fraction_per_second
        reason='LLM propuso velocidad fuera de limite'; return
    end
    args.speed_fraction_per_second=speed;
    call=struct('name',name,'arguments',args);
    reason='LLM selecciono move_hand';
catch err
    metrics.total_ms=1000*toc(totalClock);
    if exist('requestClock','var'), metrics.http_ms=1000*toc(requestClock); end
    reason=['LLM no disponible o respuesta invalida: ' err.message];
end
end

function value=scalar_number(input)
value=NaN;
if isnumeric(input) && isscalar(input), value=double(input); end
if (ischar(input) || isstring(input)) && isscalar(string(input))
    value=str2double(string(input));
end
end
