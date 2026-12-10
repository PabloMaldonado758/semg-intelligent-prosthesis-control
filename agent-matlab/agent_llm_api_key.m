function key=agent_llm_api_key(c)
% Clave (token) para un servidor LLM que exige autenticacion.
% Orden: c.llm_api_token, variable LLM_API_KEY, variable LM_API_TOKEN y
% campo "llm_api_key" de config_local.json (fuera de git). Devuelve '' si no hay.
% La clave nunca se escribe en los registros ni en los resumenes.
key='';
if nargin>0 && isfield(c,'llm_api_token'), key=strtrim(char(c.llm_api_token)); end
if isempty(key), key=strtrim(getenv('LLM_API_KEY')); end
if isempty(key), key=strtrim(getenv('LM_API_TOKEN')); end
if isempty(key)
    file=fullfile(fileparts(fileparts(mfilename('fullpath'))),'config_local.json');
    if isfile(file)
        try
            local=jsondecode(fileread(file));
            if isfield(local,'llm_api_key'), key=strtrim(char(local.llm_api_key)); end
        catch
        end
    end
end
end
