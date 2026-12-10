function [ids,info]=agent_list_llm_models(chatUrl,c)
% Lista los modelos de chat de una API OpenAI compatible (LM Studio/Ollama/remota).
% c (opcional): configuracion con llm_provider y clave/certificado del servidor.
% Con un servidor remoto se consulta solo /v1/models, con un plazo mayor.
% info(k): id, loaded (true/false/NaN si el servidor no lo informa),
% reasoning (modelo de razonamiento) y size_b (miles de millones de parametros).
% Orden: aptos (sin razonamiento, <=8B) primero y, entre ellos, los cargados.
root=regexprep(agent_llm_chat_url(chatUrl),'/chat/completions$','');
server=regexprep(root,'/v1/?$','');
info=struct('id',{},'loaded',{},'reasoning',{},'size_b',{});
if nargin<2, c=struct(); end
remote=isfield(c,'llm_provider') && strcmp(c.llm_provider,'remote');
opts=agent_llm_weboptions(c,3+5*remote);
try
    if remote, error('LLM:Remoto','Servidor remoto: solo /v1/models'); end
    % API REST v1 de LM Studio (0.4+): modelos descargados y sus instancias cargadas.
    reply=webread([server '/api/v1/models'],opts);
    items=as_cell(reply.models);
    for k=1:numel(items)
        item=items{k};
        if ~strcmp(char(item.type),'llm'), continue; end
        instances={};
        if isfield(item,'loaded_instances'), instances=as_cell(item.loaded_instances); end
        info(end+1)=describe(char(item.key),~isempty(instances)); %#ok<AGROW>
    end
    if isempty(info), error('LMStudio:EmptyV1','Sin modelos en v1'); end
catch
info=info([]); % descartar resultados parciales de v1
try
    if remote, error('LLM:Remoto','Servidor remoto: solo /v1/models'); end
    % API nativa anterior de LM Studio (v0).
    reply=webread([server '/api/v0/models'],opts);
    items=as_cell(reply.data);
    for k=1:numel(items)
        item=items{k};
        if isfield(item,'type') && contains(char(item.type),'embedding'), continue; end
        loaded=isfield(item,'state') && strcmpi(char(item.state),'loaded');
        info(end+1)=describe(char(item.id),loaded); %#ok<AGROW>
    end
catch
    reply=webread([root '/models'],opts);
    items=as_cell(reply.data);
    for k=1:numel(items)
        id=char(items{k}.id);
        if isempty(id) || contains(lower(id),'embed'), continue; end
        info(end+1)=describe(id,NaN); %#ok<AGROW>
    end
end
end
if isempty(info), ids=strings(0,1); return; end
loadedRank=arrayfun(@(m) double(~(isequal(m.loaded,true))),info);
penalty=arrayfun(@(m) double(m.reasoning)+double(m.size_b>8),info);
[~,order]=sortrows([penalty(:) loadedRank(:) (1:numel(info))']); % aptos primero, luego cargados
info=info(order);
ids=string({info.id});
end

function m=describe(id,loaded)
lower_id=lower(id);
reasoning=~isempty(regexp(lower_id,'qwen3|deepseek-r1|-r1|reason|think|gpt-oss|magistral|qwq','once'));
size_b=NaN;
token=regexp(lower_id,'(\d+(\.\d+)?)b(?![a-z])','tokens','once');
if ~isempty(token), size_b=str2double(token{1}); end
m=struct('id',id,'loaded',loaded,'reasoning',reasoning,'size_b',size_b);
end

function items=as_cell(data)
if isempty(data), items={};
elseif iscell(data), items=data;
else, items=num2cell(data); end
end
