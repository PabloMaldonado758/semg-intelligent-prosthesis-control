function verificar_usb_diagnostico()
% Pruebas sin abrir un puerto ni enviar comandos a hardware.
root=fileparts(fileparts(mfilename('fullpath')));
addpath(fullfile(root,'agent-matlab','hardware'));
reply=struct('protocol','HANDI_USB_DIAG_V1','id',1,'command','STATUS',...
    'ok',true,'enabled',false,'calibrated',false,'servo_feedback',false,...
    'shields_ok',true,'uptime_ms',100,...
    'positions',struct('A',0,'B',-2,'C',10,'D',12,'F',3));
decoded=decode_usb_diagnostic(jsonencode(reply),1,'STATUS');
assert(decoded.positions.B==-2); % diagnostico permite comprobar signos
bad=reply; bad.enabled=true; rejects(bad);
bad=reply; bad.id=2; rejects(bad);
bad=reply; bad.protocol='OLD'; rejects(bad);
bad=reply; bad.command='DISARM'; rejects(bad);
bad=reply; bad.ok=false; rejects(bad);
bad=reply; bad.shields_ok=false; rejects(bad);
bad=reply; bad.positions=rmfield(bad.positions,'F'); rejects(bad);
bad=reply; bad.positions.A=0.5; rejects(bad);
bad=reply; bad.positions.A='100'; rejects(bad);
bad=reply; bad.uptime_ms=-1; rejects(bad);
files={fullfile(root,'agent-matlab','hardware','usb_diagnostic_session.m'),...
    fullfile(root,'scripts','probar_usb_diagnostico.m')};
for i=1:numel(files)
    issues=checkcode(files{i},'-id');
    assert(~any(strcmp({issues.id},'SYNER')),'Error de sintaxis MATLAB.');
end
fprintf('USB_DIAGNOSTIC_TESTS_OK: respuesta valida y 10 casos rechazados.\n');
end

function rejects(reply)
rejected=false;
try
    decode_usb_diagnostic(jsonencode(reply),1,'STATUS');
catch
    rejected=true;
end
assert(rejected,'Se acepto una respuesta USB invalida.');
end
