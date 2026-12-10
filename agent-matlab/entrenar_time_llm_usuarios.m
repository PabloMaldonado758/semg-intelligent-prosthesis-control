function outDir = entrenar_time_llm_usuarios(varargin)
% Entrena y evalua el clasificador Time-LLM con todos los participantes.
%
%   entrenar_time_llm_usuarios()                       % modo automatico
%   entrenar_time_llm_usuarios('Variantes','combinado') % solo el modelo de la GUI
%   entrenar_time_llm_usuarios('Modo','fijo','Validacion','P008',...
%       'Prueba','P009,P010','ModeloFinal',true)        % evaluacion final
%
% Opciones (nombre, valor):
%   Modo        'auto' (defecto), 'loso', 'sesiones', 'fijo' o 'interna'
%   Prueba      participantes de prueba en modo fijo, p. ej. 'P009,P010'
%   Validacion  participantes de validacion en modo fijo
%   Variantes   'combinado,solo_time_llm,solo_caracteristicas' (defecto)
%   Excluir     participantes o sesiones a excluir, separados por coma
%   IncluirProtocoloAnterior  true para usar sesiones sin session_info.json
%   ModeloFinal true para guardar un modelo entrenado con todas las sesiones
%   Epocas      maximo de epocas por pliegue (defecto 16)
%
% Los resultados quedan en resultados/time_llm_usuarios/<fecha>/ (resumen.md,
% pliegues.csv, predicciones.csv). El modelo final NO reemplaza el de la GUI:
% para usarlo, cambie c.model_file en time_llm_config.m.
p = inputParser;
p.addParameter('Modo','auto');
p.addParameter('Prueba','');
p.addParameter('Validacion','');
p.addParameter('Variantes','combinado,solo_time_llm,solo_caracteristicas');
p.addParameter('Excluir','');
p.addParameter('IncluirProtocoloAnterior',false);
p.addParameter('ModeloFinal',false);
p.addParameter('Epocas',16);
p.parse(varargin{:});
o = p.Results;

here = fileparts(mfilename('fullpath'));
script = fullfile(here,'python','train_time_llm_usuarios.py');
paths = project_paths();
setenv('HF_HOME',paths.hf_home);
setenv('TRANSFORMERS_OFFLINE','0'); % permite descargar distilgpt2 si falta en la cache
setenv('PYTHONIOENCODING','utf-8');
setenv('PYTHONUNBUFFERED','1');

args = sprintf(' --modo %s --variantes %s --epocas %d',char(o.Modo),...
    char(o.Variantes),round(o.Epocas));
args = [args option('--prueba',o.Prueba) option('--validacion',o.Validacion) ...
    option('--excluir',o.Excluir)];
if o.IncluirProtocoloAnterior, args = [args ' --incluir-protocolo-anterior']; end
if o.ModeloFinal, args = [args ' --modelo-final']; end

command = sprintf('"%s" "%s"%s',paths.python,script,args);
if ispc, command = ['"' command '"']; end   % cmd /c conserva las comillas internas
fprintf('Entrenando con n usuarios. Puede tardar varios minutos por pliegue.\n%s\n\n',command);
[status,output] = system(command,'-echo');
if status ~= 0
    error('Entrenamiento:Fallo','El entrenamiento termino con error (codigo %d). Revise el texto anterior.',status);
end
found = regexp(output,'Resultados en ([^\r\n]+)','tokens');
outDir = '';
if ~isempty(found), outDir = strtrim(found{end}{1}); end
if ~isempty(outDir)
    fprintf('\nResultados: %s\n',outDir);
    if o.ModeloFinal
        fprintf(['Modelo final: %s\nPara usarlo en la GUI, cambie c.model_file en ' ...
            'time_llm_config.m a esa ruta.\n'],fullfile(outDir,'time_llm_direction.pt'));
    end
end
end

function text = option(name,value)
value = strtrim(char(value));
if isempty(value), text = ''; else, text = sprintf(' %s %s',name,value); end
end
