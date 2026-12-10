function opts=agent_llm_weboptions(c,timeout,varargin)
% Opciones HTTP para el servidor LLM (local o remoto).
% Agrega "Authorization: Bearer <clave>" si hay clave (agent_llm_api_key) y,
% si c.llm_verify_certificate es false, acepta certificados HTTPS autofirmados.
args=[{'Timeout',timeout},varargin];
key=agent_llm_api_key(c);
if ~isempty(key)
    args=[args,{'HeaderFields',{'Authorization',['Bearer ' key]}}];
end
if isfield(c,'llm_verify_certificate') && ~c.llm_verify_certificate
    args=[args,{'CertificateFilename',''}];
end
opts=weboptions(args{:});
end
