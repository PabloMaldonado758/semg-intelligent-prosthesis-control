function report=agent_lmstudio_prepare(c)
% Prepara LM Studio desde MATLAB para respuestas rapidas (API REST v1,
% LM Studio 0.4 o posterior):
%   1. Comprueba que el modelo de c.llm_model este descargado y sea un LLM.
%   2. Descarga los demas LLM cargados para liberar la GPU
%      (c.llm_unload_other_models).
%   3. Si el modelo ya esta cargado con contexto corto, Flash Attention y la
%      cache KV en GPU, no hace nada; si no, lo recarga con esos parametros.
% Las capas del modelo en GPU (GPU offload) no se pueden fijar por esta API:
% se guardan una vez en LM Studio como configuracion por defecto del modelo.
server=regexprep(regexprep(char(c.llm_url),'/chat/completions/?$',''),'/v1/?$','');
contextLength=2048; if isfield(c,'llm_context_length'), contextLength=c.llm_context_length; end
unloadOthers=~isfield(c,'llm_unload_other_models') || c.llm_unload_other_models;
loadTimeout=120; if isfield(c,'llm_warmup_timeout_s'), loadTimeout=max(60,2*c.llm_warmup_timeout_s); end
report=struct('ok',false,'model',char(c.llm_model),'action','','unloaded',{{}},...
    'load_seconds',NaN,'config',struct(),'tool_use',NaN,'message','');

listing=webread([server '/api/v1/models'],options(c,5));
models=as_cell(listing.models);
target=[];
for k=1:numel(models)
    if strcmp(char(models{k}.key),report.model), target=models{k}; break; end
end
if isempty(target)
    error('LMStudio:ModelNotFound',['El modelo %s no esta descargado en LM Studio. ' ...
        'Elija otro en la lista o descarguelo desde LM Studio.'],report.model);
end
if ~strcmp(char(target.type),'llm')
    error('LMStudio:NotLlm','%s no es un modelo de chat (tipo %s).',report.model,char(target.type));
end
if isfield(target,'capabilities') && isfield(target.capabilities,'trained_for_tool_use')
    report.tool_use=logical(target.capabilities.trained_for_tool_use);
end

% 2. Liberar la GPU de otros LLM.
if unloadOthers
    for k=1:numel(models)
        model=models{k};
        if strcmp(char(model.key),report.model) || ~strcmp(char(model.type),'llm'), continue; end
        instances=loaded(model);
        for j=1:numel(instances)
            unload(server,c,char(instances{j}.id));
            report.unloaded{end+1}=char(instances{j}.id);
        end
    end
end

% 3. Revisar la instancia del modelo elegido.
keep=false;
instances=loaded(target);
for j=1:numel(instances)
    config=instances{j}.config;
    if ~keep && is_fast(config,contextLength)
        keep=true; report.config=config;
    else
        unload(server,c,char(instances{j}.id));
        report.unloaded{end+1}=[char(instances{j}.id) ' (configuracion lenta)'];
    end
end
if keep
    report.action='ya estaba cargado con parametros rapidos';
else
    body=struct('model',report.model,'context_length',contextLength,...
        'flash_attention',true,'offload_kv_cache_to_gpu',true,'echo_load_config',true);
    reply=webwrite([server '/api/v1/models/load'],body,options(c,loadTimeout));
    report.action='cargado con parametros rapidos';
    if isfield(reply,'load_time_seconds'), report.load_seconds=double(reply.load_time_seconds); end
    if isfield(reply,'load_config'), report.config=reply.load_config; end
end
report.ok=true;
report.message=summary(report,contextLength);
end

function ok=is_fast(config,contextLength)
ok=isfield(config,'context_length') && double(config.context_length)<=2*contextLength;
if isfield(config,'flash_attention'), ok=ok && logical(config.flash_attention); end
if isfield(config,'offload_kv_cache_to_gpu'), ok=ok && logical(config.offload_kv_cache_to_gpu); end
end

function instances=loaded(model)
instances={};
if isfield(model,'loaded_instances'), instances=as_cell(model.loaded_instances); end
end

function unload(server,c,instanceId)
webwrite([server '/api/v1/models/unload'],struct('instance_id',instanceId),options(c,30));
end

function opts=options(c,timeout)
token=''; if isfield(c,'llm_api_token'), token=char(c.llm_api_token); end
if isempty(token), token=strtrim(getenv('LM_API_TOKEN')); end
if isempty(token)
    opts=weboptions('Timeout',timeout,'MediaType','application/json');
else
    opts=weboptions('Timeout',timeout,'MediaType','application/json',...
        'HeaderFields',{'Authorization',['Bearer ' token]});
end
end

function text=summary(report,contextLength)
text=sprintf('LM Studio: %s %s',report.model,report.action);
if isfinite(report.load_seconds), text=sprintf('%s en %.1f s',text,report.load_seconds); end
config=report.config;
parts={};
if isfield(config,'context_length'), parts{end+1}=sprintf('contexto %d',config.context_length); end
if isfield(config,'flash_attention'), parts{end+1}=sprintf('Flash Attention %s',onoff(config.flash_attention)); end
if isfield(config,'offload_kv_cache_to_gpu'), parts{end+1}=sprintf('KV en GPU %s',onoff(config.offload_kv_cache_to_gpu)); end
if isempty(parts), parts{end+1}=sprintf('contexto pedido %d',contextLength); end
text=sprintf('%s (%s).',text,strjoin(parts,', '));
if ~isempty(report.unloaded)
    text=sprintf('%s Descargados: %s.',text,strjoin(report.unloaded,', '));
end
if isequal(report.tool_use,false)
    text=[text ' Aviso: LM Studio indica que este modelo no fue entrenado para tool calling.'];
end
end

function value=onoff(flag)
if logical(flag), value='si'; else, value='no'; end
end

function items=as_cell(data)
if isempty(data), items={};
elseif iscell(data), items=data;
else, items=num2cell(data); end
end
