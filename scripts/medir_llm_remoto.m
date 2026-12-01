function report=medir_llm_remoto(model)
% Solo inferencia remota sintetica. No abre Myo, COM ni simulador.
root=fileparts(fileparts(mfilename('fullpath'))); addpath(fullfile(root,'agent-matlab'));
c=time_llm_config();
if nargin>0, c.llm_model=char(model); end
report=agent_llm_probe(c);
disp(report); disp(report.metrics);
out=fullfile(root,'resultados','validacion');
if ~isfolder(out), mkdir(out); end
writecell({jsonencode(report)},fullfile(out,'llm_probe.json'),'FileType','text','QuoteStrings',false);
end
