function ids=agent_list_llm_models(chatUrl)
% Lista los modelos expuestos por una API OpenAI compatible (LM Studio/Ollama).
root=regexprep(char(chatUrl),'/chat/completions/?$','');
reply=webread([root '/models'],weboptions('Timeout',3));
ids=string({reply.data.id});
ids=ids(strlength(ids)>0);
end
