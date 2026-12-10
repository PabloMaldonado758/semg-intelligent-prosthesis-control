function url=agent_llm_chat_url(url)
% Normaliza la URL del servidor LLM al endpoint de chat de la API OpenAI.
% Acepta "IP:puerto", "http://IP:puerto", ".../v1", ".../v1/models" o
% ".../v1/chat/completions" y devuelve siempre ".../v1/chat/completions".
% Con http:// y sin puerto se asume 1234 (LM Studio); https:// usa el 443.
url=strtrim(char(url));
if isempty(url), return; end
if isempty(regexp(url,'^\w+://','once')), url=['http://' url]; end
url=regexprep(url,'/+$','');
if ~isempty(regexp(url,'^http://[^/:]+(/|$)','once'))
    url=regexprep(url,'^(http://[^/:]+)','$1:1234');
end
if ~isempty(regexp(url,'/chat/completions$','once')), return; end
url=regexprep(url,'/models$','');
if isempty(regexp(url,'/v1$','once')), url=[url '/v1']; end
url=[url '/chat/completions'];
end
